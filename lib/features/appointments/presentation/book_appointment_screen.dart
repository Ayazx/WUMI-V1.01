import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/inline_banner.dart';
import '../../../l10n/app_localizations.dart';
import '../../clinician/lookup/domain/patient_lookup_result.dart';
import '../../clinician/lookup/providers/clinician_lookup_provider.dart';
import '../../patient/domain/cnic_value_object.dart';
import '../data/appointment_repository.dart';
import '../data/availability_repository.dart';
import '../domain/appointment.dart';
import '../domain/appointment_status.dart';
import '../domain/appointment_time_format.dart';
import '../domain/free_slot.dart';
import '../domain/provider_search.dart';
import '../providers/appointment_today_provider.dart';
import '../providers/available_slots_provider.dart';
import '../providers/manage_availability_provider.dart';
import '../providers/patient_appointments_provider.dart';
import '../providers/provider_schedule_provider.dart';
import 'widgets/booking_for_selector.dart';
import 'widgets/date_strip.dart';
import 'widgets/overbook_reason_sheet.dart';
import 'widgets/slot_taken_recovery_card.dart';

/// The patient booking flow — UI-SPEC surfaces 3, 4, 5, 6 and 7.
///
/// Three steps, in the founder-approved compositions (07-DESIGN-GATE):
///
/// 1. **Discovery** — the SEGMENTED control `By specialty · By doctor · By
///    clinic`, specialty default. The founder explicitly DECLINED the single
///    blended search field, so the segments are the affordance.
/// 2. **Time** — the 14-day date strip over a **two-column chip grid** grouped
///    Morning / Afternoon / Evening. The founder chose the grid over one time per
///    row for density; every chip is still ≥48dp.
/// 3. **Confirm** — a bottom sheet carrying the self-overlap warning and, on a
///    lost race, the recovery card IN PLACE (the sheet does not dismiss to an
///    empty screen).
///
/// ## The two ledger traps this screen sits exactly on top of
///
/// * **M-012.** The booking write is fired from a bottom sheet that is popped
///   before the RPC settles. Every call therefore goes through the **keepAlive**
///   [appointmentRepositoryProvider], never through an autoDispose notifier
///   method — whose `Ref` would already be disposed, so the RPC silently never
///   runs or its success is discarded.
/// * **M-032.** The sheet is popped BEFORE any provider is invalidated, and the
///   navigator/messenger handles are captured BEFORE the awaits.
///
/// ## Reschedule mode
///
/// Entered as `?rescheduleOf=<id>` from the appointment detail.
/// `api_reschedule_appointment` re-inserts with the ORIGINAL row's practitioner
/// and organization (`…0119:209`), so letting the patient pick a different doctor
/// here would silently ignore that choice. The flow therefore resolves the
/// original from the patient's own list and goes STRAIGHT to its time step —
/// discovery is skipped rather than offered and overruled.
/// ## STAFF mode (07-14, UI-SPEC surface 12) — the SAME screen, two routes
///
/// A receptionist, nurse or doctor booking ON BEHALF of a patient enters at
/// `/clinician/appointment/new`. Everything below the entry point is shared:
/// the date strip, the two-column chip grid, the confirm sheet, the D7-13
/// recovery, the zone-correct formatting. What staff mode CHANGES is only:
///
/// * a **patient-select step in front** (step 0), reusing the shipped Phase-4
///   lookup seams — the QR scan route, the CNIC lookup RPC and the register-new
///   route — rather than a second identity search;
/// * a **practitioner step** that defaults to the acting doctor's own calendar
///   and lets a nurse/receptionist pick from the facility;
/// * the **force-overbook affordance**, which a patient never sees. Not
///   disabled for them — ABSENT. `…0117` refuses a non-staff caller anyway, so
///   rendering a control they cannot use would only invite the attempt;
/// * the **"Booking for…" selector is absent**, because it lists the CALLER's
///   own dependents and staff are booking for someone else entirely.
class BookAppointmentScreen extends ConsumerStatefulWidget {
  const BookAppointmentScreen({
    super.key,
    this.rescheduleOf,
    this.staffMode = false,
    this.initialPractitionerId,
    this.initialOrganizationId,
    this.initialStart,
    this.initialEnd,
    this.initialPractitionerLabel,
    this.initialFacilityLabel,
  });

  /// The appointment being MOVED, when the flow was entered from a detail's
  /// Reschedule action (D7-16). In STAFF mode this is the staff twin of the
  /// same handoff (DF-116) — the server call is identical.
  final String? rescheduleOf;

  /// Staff mode (UI-SPEC surface 12). See the class doc.
  final bool staffMode;

  /// Pre-fill: whose calendar, when the flow was entered from a schedule row
  /// rather than from the tab (DF-116).
  final String? initialPractitionerId;
  final String? initialOrganizationId;

  /// Pre-fill: the exact window a tapped FREE-WINDOW row was showing. These are
  /// INSTANTS — the row rendered them through the facility's zone, and they are
  /// carried as instants so nothing has to re-derive a zone.
  final DateTime? initialStart;
  final DateTime? initialEnd;

  /// Wave 13 (T7): PATIENT-mode pre-fill from a public directory profile's
  /// "Book" — the doctor and facility the patient already chose, by the
  /// regulated names the directory showed. Opens straight on the time step.
  final String? initialPractitionerLabel;
  final String? initialFacilityLabel;

  @override
  ConsumerState<BookAppointmentScreen> createState() =>
      _BookAppointmentScreenState();
}

enum _BookStep { patient, practitioner, discovery, time }

class _BookAppointmentScreenState extends ConsumerState<BookAppointmentScreen> {
  /// The COMMITTED discovery query. It is not the text field's value — see
  /// [_onQueryChanged]: `api_search_providers` charges its 120-calls-per-hour
  /// budget BEFORE matching, so a per-keystroke fire would burn the patient's
  /// hour in seconds.
  ProviderSearchQuery _query = const ProviderSearchQuery(
    mode: ProviderSearchMode.specialty,
  );

  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;

  /// The label of whatever narrowed the provider list, so the empty state can
  /// name it ("No doctors are taking appointments in Pediatrics yet").
  String? _narrowedSpecialtyLabel;
  String? _narrowedFacilityLabel;

  late _BookStep _step = widget.staffMode
      ? _BookStep.patient
      : _BookStep.discovery;
  ProviderResult? _provider;
  FacilityRef? _facility;
  DateTime? _selectedDay;

  BookingSubject? _subject;
  bool _subjectsFailed = false;

  /// STAFF mode — the patient being booked FOR, resolved through the shipped
  /// Phase-4 identity lookup. Null until step 0 completes.
  PatientLookupResult? _staffPatient;

  /// True once the pre-fill query params have been consumed, so a rebuild does
  /// not keep dragging the flow back to the window the caller arrived from
  /// after they have navigated away from it.
  bool _prefillApplied = false;

  /// STAFF mode step 0 — the CNIC form. Uses the same `CnicValueObject`
  /// validator/parser as the Phase-4 lookup screen, so raw-13 stays the
  /// compared form on both surfaces.
  final GlobalKey<FormState> _staffCnicFormKey = GlobalKey<FormState>();
  final TextEditingController _staffCnicController = TextEditingController();

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _staffCnicController.dispose();
    super.dispose();
  }

  bool get _isReschedule =>
      widget.rescheduleOf != null && widget.rescheduleOf!.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    // The subject list drives the "Booking for…" control AND supplies the
    // caller's own patients.id, which api_book_appointment needs as
    // p_patient_id. It is READ here and passed down rather than watched in the
    // sheet, so the sheet holds no provider subscription of its own.
    //
    // STAFF mode does not read it at all: it lists the CALLER's own dependents,
    // and a receptionist is booking for someone who is not one of them. Watching
    // it anyway would burn an audited round-trip on a control that is absent.
    final subjectsAsync = widget.staffMode
        ? const AsyncValue<List<BookingSubject>>.data(<BookingSubject>[])
        : ref.watch(bookingSubjectsProvider);
    final subjects = widget.staffMode ? null : subjectsAsync.value;
    _subjectsFailed = !widget.staffMode && asyncReadFailed(subjectsAsync);
    if (!widget.staffMode &&
        _subject == null &&
        subjects != null &&
        subjects.isNotEmpty) {
      _subject = subjects.firstWhere(
        (s) => s.isSelf,
        orElse: () => subjects.first,
      );
    }

    if (widget.staffMode) {
      _applyStaffPrefill();
      _resolveStaffPrefillIdentity();
    } else {
      _applyPatientPrefill();
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isReschedule
              ? l10n.bookRescheduleTitle
              : widget.staffMode
              ? l10n.staffBookTitle
              : l10n.bookAppointmentTitle,
        ),
      ),
      body: SafeArea(
        child: _isReschedule
            ? _rescheduleBody(subjects)
            : switch (_step) {
                _BookStep.patient => _patientStep(),
                _BookStep.practitioner => _practitionerStep(),
                _BookStep.discovery => _discoveryStep(subjects),
                _BookStep.time => _timeStep(),
              },
      ),
    );
  }

  /// Wave 13 (T7): consumes a directory profile's `?practitionerId=&facilityId=`
  /// hand-off once, landing on the time step for that doctor at that facility.
  /// Every write still travels on the ids; the server re-checks bookability.
  void _applyPatientPrefill() {
    if (_prefillApplied || _isReschedule) return;
    _prefillApplied = true;
    final practitionerId = widget.initialPractitionerId;
    final organizationId = widget.initialOrganizationId;
    if (practitionerId == null ||
        practitionerId.isEmpty ||
        organizationId == null ||
        organizationId.isEmpty) {
      return;
    }
    final facility = FacilityRef(
      id: organizationId,
      name: widget.initialFacilityLabel ?? '',
    );
    _provider = ProviderResult(
      practitionerId: practitionerId,
      label: widget.initialPractitionerLabel ?? '',
      specialties: const [],
      organizations: [facility],
      takingAppointments: true,
    );
    _facility = facility;
    _step = _BookStep.time;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // STAFF MODE — the pre-fill, step 0 (patient) and step 1 (practitioner)
  // ══════════════════════════════════════════════════════════════════════════

  /// Consumes the `?practitionerId=&organizationId=&start=&end=` pre-fill once.
  ///
  /// It seeds only WHOSE calendar and WHICH day — never the patient, who cannot
  /// be inferred from a free window and must still be chosen at step 0.
  void _applyStaffPrefill() {
    if (_prefillApplied) return;
    _prefillApplied = true;
    final practitionerId = widget.initialPractitionerId;
    final organizationId = widget.initialOrganizationId;
    if (practitionerId == null || practitionerId.isEmpty) return;
    _provider = ProviderResult(
      practitionerId: practitionerId,
      // Filled from `facilityPractitionersProvider` at step 1 when the acting
      // user browses; a pre-filled entry carries no invented name.
      label: '',
      specialties: const [],
      organizations: const [],
      takingAppointments: true,
    );
    _facility = FacilityRef(id: organizationId ?? '', name: '');
    final start = widget.initialStart;
    if (start != null) {
      // A DAY KEY, derived from the instant through the facility's own zone
      // once the horizon reports it. Until then the strip picks its own first
      // free day, which is the honest fallback rather than a device-zone guess.
      _selectedDay = null;
    }
  }

  /// F6 — put the doctor's NAME back on a PRE-FILLED staff booking.
  ///
  /// [_applyStaffPrefill] can only build a placeholder: the query string carries
  /// ids, and inventing a name from one is exactly what ENGINEERING.md §2.1 forbids.
  /// Its comment said the blank would be "filled from `facilityPractitioners` at
  /// step 1 when the acting user browses" — and that is true of the path that
  /// browses, which a pre-filled entry never walks: [_useStaffPatient] sends a
  /// resolved pre-fill straight to [_BookStep.time], SKIPPING step 1 entirely.
  /// So the blank survived to the Pick-a-time header and to the confirm sheet's
  /// summary, and the header rendered its "we do not know" fallback: **"Doctor
  /// not named"**, on a booking launched from that very doctor's own schedule.
  ///
  /// The name was never missing — `facilityPractitioners` already holds it, and
  /// this fills from THAT, the same read step 1 uses. A second source for the
  /// same fact is how two surfaces end up naming different doctors.
  ///
  /// Display only. Every write still travels on the ids the pre-fill carried
  /// (`…0117` re-checks authority server-side regardless), so a read that never
  /// lands leaves the flow fully usable and merely unnamed — which is what it
  /// does today.
  ///
  /// The guards are the state itself rather than a parallel "needs filling"
  /// flag, so there is nothing to get out of step: it fires only while the
  /// selection is still the pre-fill's OWN nameless placeholder. Once the user
  /// backs out to step 1 and picks somebody, `label` is non-empty and this stops
  /// — it can never drag a deliberate choice back to the pre-filled doctor.
  void _resolveStaffPrefillIdentity() {
    if (_isReschedule) return; // Its header's source is the DF-111 label read.
    final prefillId = widget.initialPractitionerId;
    final placeholder = _provider;
    if (prefillId == null ||
        prefillId.isEmpty ||
        placeholder == null ||
        placeholder.practitionerId != prefillId ||
        placeholder.label.isNotEmpty) {
      return;
    }

    // keepAlive and fetched once per session (its own doc): watching it here
    // costs at most one call of a 120-per-hour budget, and the staff flow
    // already spends that call the moment anyone opens step 1.
    final practitioners = ref.watch(facilityPractitionersProvider).value;
    if (practitioners == null) return; // Not landed yet — keep the placeholder.

    for (final result in practitioners) {
      if (result.practitionerId == prefillId) {
        // Assigned during build, like the pre-fill above it: the watch that
        // produced this value is what rebuilt us, so there is no second frame
        // to schedule and `setState` here would be a build-phase error.
        _provider = result;
        break;
      }
    }

    // The facility NAME degrades on the same entry for the same reason, and the
    // header joins it to the specialty line. Only when the acting facility IS
    // the pre-filled one — a name copied across facilities would be a false
    // statement about where the visit happens.
    final facility = _facility;
    final scheduleContext = ref.watch(scheduleContextProvider).value;
    final facilityName = scheduleContext?.facilityName;
    if (facility != null &&
        facility.name.isEmpty &&
        facilityName != null &&
        facilityName.isNotEmpty &&
        scheduleContext?.organizationId == facility.id) {
      _facility = FacilityRef(id: facility.id, name: facilityName);
    }
  }

  /// Step 0 — WHICH PATIENT. Reuses the shipped Phase-4 identity seams rather
  /// than a second search: the QR scan ROUTE (`clinicianPatientLookupScan`), the
  /// CNIC lookup RPC (through `clinicianLookupProvider`) and the register-new
  /// ROUTE. Nothing here is a new identity path.
  ///
  /// **Name search is deliberately absent.** UI-SPEC surface 12 names
  /// "CNIC/name search"; no shipped read path resolves a patient by NAME for a
  /// clinician — `api_lookup_patient` takes a CNIC or a card token, and inventing
  /// a name search would mean a new patient-enumeration surface, which is
  /// exactly the oracle `api_search_consent_grantees` was written to avoid.
  /// Registered as DF-121 rather than stubbed.
  Widget _patientStep() {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    final state = ref.watch(clinicianLookupProvider);

    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        Text(l10n.staffBookPatientHeader, style: theme.textTheme.titleMedium),
        SizedBox(height: dimens.sm),
        SizedBox(
          height: 52,
          child: OutlinedButton.icon(
            onPressed: _scanForPatient,
            icon: const Icon(Symbols.qr_code_scanner),
            label: Text(l10n.staffBookScanCta),
          ),
        ),
        SizedBox(height: dimens.md),
        Form(
          key: _staffCnicFormKey,
          child: TextFormField(
            controller: _staffCnicController,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9-]')),
              LengthLimitingTextInputFormatter(15),
            ],
            decoration: InputDecoration(
              labelText: l10n.clinicianLookupCnicLabel,
              helperText: l10n.clinicianLookupCnicHelper,
              prefixIcon: const Icon(Symbols.badge),
            ),
            validator: (v) {
              final raw = CnicValueObject.parse(v ?? '').raw;
              return CnicValueObject.isValidRaw(raw)
                  ? null
                  : l10n.clinicianLookupCnicInvalid;
            },
            onFieldSubmitted: (_) => unawaited(_lookupPatientByCnic()),
          ),
        ),
        SizedBox(height: dimens.sm),
        SizedBox(
          height: 48,
          child: FilledButton.icon(
            onPressed: state.status == LookupStatus.loading
                ? null
                : () => unawaited(_lookupPatientByCnic()),
            icon: const Icon(Symbols.search),
            label: Text(l10n.clinicianLookupLookUp),
          ),
        ),
        SizedBox(height: dimens.sm),
        Center(
          child: TextButton(
            onPressed: () => context.push(RouteNames.clinicianRegisterPatient),
            child: Text(l10n.staffBookRegisterCta),
          ),
        ),
        SizedBox(height: dimens.md),
        switch (state.status) {
          LookupStatus.loading => const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ),
          ),
          LookupStatus.notFound => EmptyState(
            icon: Symbols.person_search,
            title: l10n.staffBookPatientNotFound,
            action: (
              label: l10n.staffBookRegisterCta,
              onPressed: () =>
                  context.push(RouteNames.clinicianRegisterPatient),
            ),
          ),
          LookupStatus.error => _ErrorState(
            title: l10n.staffBookLookupErrorTitle,
            body: state.errorMessage ?? l10n.staffBookLookupErrorTitle,
            onRetry: () => unawaited(_lookupPatientByCnic()),
          ),
          LookupStatus.found => _StaffPatientCard(
            result: state.result!,
            onUse: () => _useStaffPatient(state.result!),
          ),
          LookupStatus.idle => const SizedBox.shrink(),
        },
      ],
    );
  }

  Future<void> _scanForPatient() async {
    final l10n = AppLocalizations.of(context)!;
    final token = await context.push<String>(
      RouteNames.clinicianPatientLookupScan,
    );
    if (token == null || token.isEmpty || !mounted) return;
    await ref
        .read(clinicianLookupProvider.notifier)
        .lookupByCardToken(token, errorMessage: l10n.clinicianLookupError);
  }

  Future<void> _lookupPatientByCnic() async {
    final l10n = AppLocalizations.of(context)!;
    if (!(_staffCnicFormKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    final raw = CnicValueObject.parse(_staffCnicController.text).raw;
    await ref
        .read(clinicianLookupProvider.notifier)
        .lookupByCnic(raw, errorMessage: l10n.clinicianLookupError);
  }

  void _useStaffPatient(PatientLookupResult result) {
    setState(() {
      _staffPatient = result;
      // A pre-filled practitioner skips straight to the times; otherwise the
      // acting user still has to say whose calendar.
      _step =
          (_provider != null && _facility != null && _facility!.id.isNotEmpty)
          ? _BookStep.time
          : _BookStep.practitioner;
    });
  }

  /// Step 1 — WHOSE calendar.
  ///
  /// A DOCTOR defaults to their own practitioner row and the list is a
  /// convenience; a NURSE / receptionist has no practitioner row of their own
  /// (`…0066` mints one only for a provider who issues a badge), so for them the
  /// subject is a genuine choice. Both read the SAME
  /// `facilityPractitionersProvider` 07-13 already publishes — the facility's
  /// doctors who publish active hours — rather than a second directory call.
  Widget _practitionerStep() {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    final contextAsync = ref.watch(scheduleContextProvider);
    final async = ref.watch(facilityPractitionersProvider);
    final results = async.value;

    if (results == null) {
      return _ScrollBody(
        child: asyncReadFailed(async)
            ? _ErrorState(
                title: l10n.bookDiscoveryErrorTitle,
                body: l10n.bookDiscoveryErrorBody,
                onRetry: () => ref.invalidate(facilityPractitionersProvider),
              )
            : const _DiscoverySkeleton(),
      );
    }

    final organizationId = contextAsync.value?.organizationId ?? '';
    final facilityName = contextAsync.value?.facilityName ?? '';

    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        Text(
          l10n.staffBookPractitionerHeader,
          style: theme.textTheme.titleMedium,
        ),
        SizedBox(height: dimens.sm),
        if (results.isEmpty)
          EmptyState(
            icon: Symbols.person_off,
            title: l10n.staffBookNoPractitioners,
            body: l10n.staffBookNoPractitionersBody,
          )
        else
          for (final result in results)
            _Row(
              icon: Symbols.stethoscope,
              title: result.label,
              subtitle: result.specialtyLine,
              onTap: () => setState(() {
                _provider = result;
                _facility = FacilityRef(id: organizationId, name: facilityName);
                _selectedDay = null;
                _step = _BookStep.time;
              }),
            ),
      ],
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // RESCHEDULE — resolve the original, then jump to ITS time step.
  // ══════════════════════════════════════════════════════════════════════════

  Widget _rescheduleBody(List<BookingSubject>? subjects) {
    final l10n = AppLocalizations.of(context)!;
    final async = ref.watch(patientAppointmentsProvider);
    final rows = async.value;

    if (rows == null) {
      return _ScrollBody(
        child: asyncReadFailed(async)
            ? _ErrorState(
                title: l10n.appointmentDetailErrorTitle,
                body: l10n.appointmentDetailErrorBody,
                onRetry: () => ref.invalidate(patientAppointmentsProvider),
              )
            : const _TimeSkeleton(),
      );
    }

    Appointment? original;
    for (final row in rows) {
      if (row.id == widget.rescheduleOf) original = row;
    }

    if (original == null ||
        original.practitionerId == null ||
        original.practitionerId!.isEmpty) {
      // Honest rather than clever: without the original we cannot know WHICH
      // practitioner the server will re-insert against, and offering a doctor
      // picker whose answer the RPC ignores would be worse than saying so.
      return _ScrollBody(
        child: _ErrorState(
          title: l10n.appointmentDetailErrorTitle,
          body: l10n.appointmentDetailErrorBody,
          onRetry: () => ref.invalidate(patientAppointmentsProvider),
        ),
      );
    }

    _provider ??= ProviderResult(
      practitionerId: original.practitionerId!,
      // The reschedule header is filled from the DF-111 label read below; the
      // placeholder carries no invented name.
      label: '',
      specialties: const [],
      organizations: const [],
      takingAppointments: true,
    );
    _facility ??= FacilityRef(id: original.organizationId, name: '');

    return _timeStep(
      rescheduleSubjectId: original.patientId,
      subjects: subjects,
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // STEP 1 — DISCOVERY (surface 3)
  // ══════════════════════════════════════════════════════════════════════════

  Widget _discoveryStep(List<BookingSubject>? subjects) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    final async = ref.watch(providerSearchProvider(_query));
    final results = async.value;
    final failed = asyncReadFailed(async);

    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        BookingForSelector(
          subjects: subjects,
          selected: _subject,
          failed: _subjectsFailed,
          onRetry: () => ref.invalidate(bookingSubjectsProvider),
          onSelected: (s) => setState(() => _subject = s),
        ),
        if (subjects != null && !subjects.any((s) => s.isSelf)) ...[
          SizedBox(height: dimens.xs),
          Text(
            l10n.bookingForMissingSelf,
            style: theme.textTheme.bodySmall?.copyWith(
              color: context.wumiColors.textSecondary,
            ),
          ),
        ],
        SizedBox(height: dimens.lg),
        Text(l10n.bookDiscoveryHeader, style: theme.textTheme.titleMedium),
        SizedBox(height: dimens.sm),
        // The founder-approved SEGMENTED control. The single blended search
        // field was shown and DECLINED (07-DESIGN-GATE surface 5).
        SegmentedButton<ProviderSearchMode>(
          segments: [
            ButtonSegment(
              value: ProviderSearchMode.specialty,
              label: Text(l10n.bookModeSpecialty),
            ),
            ButtonSegment(
              value: ProviderSearchMode.provider,
              label: Text(l10n.bookModeProvider),
            ),
            ButtonSegment(
              value: ProviderSearchMode.facility,
              label: Text(l10n.bookModeFacility),
            ),
          ],
          selected: {_query.mode},
          showSelectedIcon: false,
          onSelectionChanged: (modes) => _onModeChanged(modes.first),
        ),
        SizedBox(height: dimens.md),
        TextField(
          controller: _searchController,
          textInputAction: TextInputAction.search,
          onChanged: _onQueryChanged,
          onSubmitted: (value) => _commitQuery(value),
          decoration: InputDecoration(
            // The label is ALWAYS VISIBLE above the field, never placeholder-only
            // — the 07-DESIGN-GATE finding raised on surface 1 and binding on
            // every field this phase ships.
            labelText: switch (_query.mode) {
              ProviderSearchMode.specialty => l10n.bookSearchLabelSpecialty,
              ProviderSearchMode.provider => l10n.bookSearchLabelProvider,
              ProviderSearchMode.facility => l10n.bookSearchLabelFacility,
            },
            hintText: switch (_query.mode) {
              ProviderSearchMode.specialty => l10n.bookSearchHintSpecialty,
              ProviderSearchMode.provider => l10n.bookSearchHintProvider,
              ProviderSearchMode.facility => l10n.bookSearchHintFacility,
            },
            prefixIcon: const Icon(Symbols.search),
          ),
        ),
        SizedBox(height: dimens.md),
        if (results == null)
          failed
              ? _ErrorState(
                  title: l10n.bookDiscoveryErrorTitle,
                  body: _searchErrorBody(async.error, l10n),
                  onRetry: () => ref.invalidate(providerSearchProvider(_query)),
                )
              : const _DiscoverySkeleton()
        else if (results.isEmpty)
          _discoveryEmpty(l10n)
        else
          for (final result in results) ...[
            _resultRow(result),
            SizedBox(height: dimens.sm),
          ],
      ],
    );
  }

  /// THREE DISTINCT step-1 empties (M-007) — nothing yet · no match · a real
  /// specialty/clinic with no bookable doctor. One shared "nothing here" would
  /// make two of them unverifiable and tell the patient nothing to do next.
  Widget _discoveryEmpty(AppLocalizations l10n) {
    if (_query.specialtyCode != null && _narrowedSpecialtyLabel != null) {
      return EmptyState(
        icon: Symbols.person_search,
        title: l10n.bookSpecialtyNoDoctors(_narrowedSpecialtyLabel!),
        body: l10n.bookSpecialtyNoDoctorsBody,
      );
    }
    if (_query.organizationId != null && _narrowedFacilityLabel != null) {
      return EmptyState(
        icon: Symbols.person_search,
        title: l10n.bookFacilityNoDoctors(_narrowedFacilityLabel!),
        body: l10n.bookSpecialtyNoDoctorsBody,
      );
    }
    if (_query.query.isEmpty) {
      return EmptyState(
        icon: Symbols.search_off,
        title: l10n.bookDiscoveryEmptyTitle,
        body: l10n.bookDiscoveryEmptyBody,
      );
    }
    return EmptyState(
      icon: Symbols.search_off,
      title: switch (_query.mode) {
        ProviderSearchMode.specialty => l10n.bookNoMatchSpecialty(_query.query),
        ProviderSearchMode.provider => l10n.bookNoMatchProvider(_query.query),
        ProviderSearchMode.facility => l10n.bookNoMatchFacility(_query.query),
      },
      action: _query.mode == ProviderSearchMode.specialty
          ? (
              label: l10n.bookSearchDoctorsCta,
              onPressed: () =>
                  _onModeChanged(ProviderSearchMode.provider, keepQuery: true),
            )
          : null,
    );
  }

  /// The discovery doctor row's second line: specialties · clinic.
  ///
  /// Branches on the facility COUNT the same way [_chooseProvider] does, and
  /// for the same reason — which clinic is not guessable when there are
  /// several, so the row states how many rather than picking one. Parts that
  /// are absent are omitted rather than rendered as a stray separator, which
  /// is what [ProviderResult.specialtyLine] already does for specialties.
  String? _providerSubtitle(ProviderResult result) {
    final l10n = AppLocalizations.of(context)!;
    final clinics = result.organizations;
    // `FacilityRef.name` decodes to '' when the row carries none, so a blank
    // name is a real case and must not become a trailing separator.
    final soleName = clinics.length == 1 ? clinics.single.name.trim() : '';
    final parts = <String>[
      if (result.specialtyLine != null) result.specialtyLine!,
      if (soleName.isNotEmpty)
        soleName
      else if (clinics.length > 1)
        l10n.bookProviderClinicCount(clinics.length),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  Widget _resultRow(ProviderSearchResult result) => switch (result) {
    SpecialtyResult() => _Row(
      icon: Symbols.stethoscope,
      title: result.display,
      subtitle: result.aliasHint == null
          ? null
          : AppLocalizations.of(context)!.bookAliasSubline(result.aliasHint!),
      trailingText: AppLocalizations.of(
        context,
      )!.bookDoctorCount(result.doctorCount),
      onTap: () => _narrowToSpecialty(result),
    ),
    ProviderResult() => _Row(
      icon: Symbols.person,
      title: result.label,
      // UI-SPEC surface 3: "name · specialties (comma-joined) · clinic".
      subtitle: _providerSubtitle(result),
      trailingText: result.takingAppointments
          ? AppLocalizations.of(context)!.bookProviderTakingAppointments
          : AppLocalizations.of(context)!.bookProviderNoOpenTimes,
      // The row stays TAPPABLE even with no published hours: the time step
      // owns that empty, and a dead row explains nothing (UI-SPEC surface 3).
      onTap: () => _chooseProvider(result),
    ),
    FacilityResult() => _Row(
      icon: Symbols.local_hospital,
      title: result.label,
      subtitle: result.sublabel,
      trailingText: AppLocalizations.of(
        context,
      )!.bookDoctorCount(result.doctorCount),
      onTap: () => _narrowToFacility(result),
    ),
  };

  // ── discovery interactions ────────────────────────────────────────────────

  void _onModeChanged(ProviderSearchMode mode, {bool keepQuery = false}) {
    final text = keepQuery ? _query.query : '';
    _searchController.text = text;
    setState(() {
      _narrowedSpecialtyLabel = null;
      _narrowedFacilityLabel = null;
      _query = ProviderSearchQuery(mode: mode, query: text);
    });
  }

  /// Debounced. The RPC's budget is charged before matching, so the committed
  /// query only changes once the patient pauses.
  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 450),
      () => _commitQuery(value),
    );
  }

  void _commitQuery(String value) {
    final trimmed = value.trim();
    if (!mounted || trimmed == _query.query) return;
    setState(() => _query = _query.copyWith(query: trimmed));
  }

  void _narrowToSpecialty(SpecialtyResult specialty) {
    _searchController.clear();
    setState(() {
      _narrowedSpecialtyLabel = specialty.display;
      _narrowedFacilityLabel = null;
      _query = ProviderSearchQuery(
        mode: ProviderSearchMode.provider,
        specialtyCode: specialty.code,
      );
    });
  }

  void _narrowToFacility(FacilityResult facility) {
    _searchController.clear();
    setState(() {
      _narrowedFacilityLabel = facility.label;
      _narrowedSpecialtyLabel = null;
      _query = ProviderSearchQuery(
        mode: ProviderSearchMode.provider,
        organizationId: facility.id,
      );
    });
  }

  Future<void> _chooseProvider(ProviderResult provider) async {
    FacilityRef? facility;
    if (provider.organizations.length == 1) {
      facility = provider.organizations.single;
    } else if (provider.organizations.length > 1) {
      // Which facility is NOT guessable: the free times, the appointment's zone
      // and the row's organization_id are all per-facility.
      facility = await _pickFacility(provider.organizations);
      if (facility == null) return;
    }
    if (!mounted) return;
    setState(() {
      _provider = provider;
      _facility =
          facility ??
          // No published facility at all — the time step renders the
          // horizon-empty state rather than a dead tap. The empty organization
          // id is never sent anywhere: _timeStep short-circuits on it.
          const FacilityRef(id: '', name: '');
      _selectedDay = null;
      _step = _BookStep.time;
    });
  }

  Future<FacilityRef?> _pickFacility(List<FacilityRef> options) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    return showModalBottomSheet<FacilityRef>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(dimens.radiusLg),
        ),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                dimens.md,
                0,
                dimens.md,
                dimens.sm,
              ),
              child: Text(
                l10n.bookPickClinicTitle,
                style: Theme.of(sheetContext).textTheme.titleMedium,
              ),
            ),
            for (final option in options)
              ListTile(
                minTileHeight: 48,
                leading: const Icon(Symbols.local_hospital),
                title: Text(option.name),
                subtitle: option.type == null ? null : Text(option.type!),
                onTap: () => Navigator.of(sheetContext).pop(option),
              ),
            SizedBox(height: dimens.md),
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // STEP 2 — TIME (surface 4): the date strip + the two-column chip grid
  // ══════════════════════════════════════════════════════════════════════════

  Widget _timeStep({
    String? rescheduleSubjectId,
    List<BookingSubject>? subjects,
  }) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final provider = _provider;
    final facility = _facility;

    if (provider == null || facility == null || facility.id.isEmpty) {
      return _ScrollBody(
        child: Column(
          children: [
            if (!_isReschedule) _backToDiscovery(l10n),
            EmptyState(
              icon: Symbols.event_busy,
              title: l10n.bookHorizonEmpty,
              body: l10n.bookHorizonEmptyBody,
            ),
          ],
        ),
      );
    }

    final query = SlotHorizonQuery(
      practitionerId: provider.practitionerId,
      organizationId: facility.id,
    );
    final async = ref.watch(slotHorizonProvider(query));
    final horizon = async.value;

    if (horizon == null) {
      return _ScrollBody(
        child: asyncReadFailed(async)
            ? _ErrorState(
                title: l10n.bookTimesErrorTitle,
                body: l10n.bookTimesErrorBody,
                onRetry: () => ref.invalidate(slotHorizonProvider(query)),
              )
            : const _TimeSkeleton(),
      );
    }

    final now = DateTime.now();
    final view = _HorizonView(horizon: horizon, now: now);

    if (view.days.isEmpty || !view.hasAnyFree) {
      return ListView(
        padding: EdgeInsetsDirectional.all(dimens.md),
        children: [
          if (!_isReschedule) _backToDiscovery(l10n),
          EmptyState(
            icon: Symbols.event_busy,
            title: l10n.bookHorizonEmpty,
            body: l10n.bookHorizonEmptyBody,
          ),
        ],
      );
    }

    final selectedDay = _selectedDay != null && view.days.contains(_selectedDay)
        ? _selectedDay!
        : view.firstDayWithFree ?? view.days.first;
    final day = view.dayFor(selectedDay);

    return ListView(
      padding: EdgeInsetsDirectional.only(bottom: dimens.xl),
      children: [
        Padding(
          padding: EdgeInsetsDirectional.all(dimens.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!_isReschedule) ...[
                _backToDiscovery(l10n),
                SizedBox(height: dimens.sm),
              ],
              _providerHeader(provider, facility),
              SizedBox(height: dimens.md),
              Text(
                l10n.bookPickTimeTitle,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
          ),
        ),
        DateStrip(
          days: view.days,
          selected: selectedDay,
          today: view.facilityToday,
          unavailable: view.unavailableDays,
          onSelected: (d) => setState(() => _selectedDay = d),
        ),
        // DF-113 — WHY a day in this strip is shut, said BESIDE the strip.
        //
        // It cannot live in the closed-day empty state, which is where the
        // UI-SPEC first put it: this same widget marks every day without free
        // times NON-selectable (`unavailable:` above, and `date_strip.dart`
        // passes `onTap: null` for them), so a patient can never open a closed
        // day and would never reach that empty. Founder-approved treatment
        // (2026-09-05), rendered with the shared InlineBanner rather than a new
        // widget so it inherits the announced live region and the contrast
        // already measured for that fill in both modes on all three themes.
        if (view.firstClosedWithReason != null) ...[
          SizedBox(height: dimens.md),
          Padding(
            padding: EdgeInsetsDirectional.symmetric(horizontal: dimens.md),
            child: InlineBanner(
              icon: Symbols.event_busy,
              message: l10n.bookStripClosedNotice(
                view.labelFor(view.firstClosedWithReason!),
                view.dayFor(view.firstClosedWithReason!).closedReason!,
              ),
            ),
          ),
        ],
        SizedBox(height: dimens.lg),
        Padding(
          padding: EdgeInsetsDirectional.symmetric(horizontal: dimens.md),
          child: _dayBody(
            l10n,
            view,
            day,
            selectedDay,
            rescheduleSubjectId: rescheduleSubjectId,
            subjects: subjects,
          ),
        ),
      ],
    );
  }

  Widget _backToDiscovery(AppLocalizations l10n) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: TextButton.icon(
      onPressed: () => setState(() => _step = _BookStep.discovery),
      icon: const Icon(Symbols.arrow_back, size: 18),
      label: Text(l10n.bookDiscoveryHeader),
    ),
  );

  /// `Dr Ayesha Khan · Pediatrics · Wumi Clinic` — the founder-approved header.
  ///
  /// Every part comes from what the discovery search ACTUALLY returned (or, in
  /// reschedule mode, from the DF-111 label read); a part that is missing is
  /// omitted rather than rendered as a stray separator.
  Widget _providerHeader(ProviderResult provider, FacilityRef facility) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final theme = Theme.of(context);

    var name = provider.label;
    var detailParts = <String>[
      if (provider.specialtyLine != null) provider.specialtyLine!,
      if (facility.name.isNotEmpty) facility.name,
    ];

    if (_isReschedule && widget.rescheduleOf != null) {
      // Reschedule skips discovery, so the header's only source is the label read.
      final label = ref
          .watch(appointmentLabelProvider(widget.rescheduleOf!))
          .value;
      if (label != null) {
        name = label.practitionerLabel ?? '';
        detailParts = <String>[
          if (label.practitionerSpecialty != null) label.practitionerSpecialty!,
          if (label.facilityLabel != null) label.facilityLabel!,
        ];
      }
    }

    if (name.isEmpty && detailParts.isEmpty) {
      return Text(
        l10n.appointmentUnknownProvider,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: colors.textSecondary,
        ),
      );
    }
    if (name.isEmpty) name = l10n.appointmentUnknownProvider;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name, style: theme.textTheme.titleMedium),
        if (detailParts.isNotEmpty)
          Text(
            detailParts.join(' · '),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.textSecondary,
            ),
          ),
      ],
    );
  }

  /// The selected day's free times, or one of the THREE distinct empties.
  Widget _dayBody(
    AppLocalizations l10n,
    _HorizonView view,
    DaySlots day,
    DateTime selectedDay, {
    String? rescheduleSubjectId,
    List<BookingSubject>? subjects,
  }) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final theme = Theme.of(context);
    final dayLabel = view.labelFor(selectedDay);

    if (day.isClosed) {
      // The clinic publishes nothing that day. DF-113 (`…0128`): the override's
      // recorded reason is now rendered when there IS one — the UI-SPEC has
      // always specified it, and until `api_get_closed_days` shipped no read
      // path returned it, so 07-12 left it out rather than fabricating one.
      //
      // Three distinct answers, deliberately, because they are three different
      // facts and only the first two were previously distinguishable:
      //   closed by an override, with a reason  -> say the reason
      //   closed by an override, none recorded  -> say it is a closure
      //   no template covers the day (a weekend) -> the original wording
      // A missing or failed closed-days read degrades to the third, which is
      // what shipped before, rather than asserting a closure it cannot see.
      final reason = day.closedReason;
      return EmptyState(
        icon: Symbols.event_busy,
        title: l10n.bookDayClosed(dayLabel),
        body: reason != null && reason.isNotEmpty
            ? l10n.bookDayClosedReason(reason)
            : l10n.bookDayClosedBody,
      );
    }

    if (!day.hasFree) {
      final next = view.nextFreeAfter(selectedDay);
      return EmptyState(
        icon: Symbols.event_busy,
        title: l10n.bookDayFull(dayLabel),
        action: next == null
            ? null
            : (
                label: l10n.bookDayFullNext(
                  l10n.bookSlotTakenAlternative(
                    AppointmentTimeFormat.shortDay(
                      l10n,
                      next.start,
                      next.timezone,
                      nowUtc: view.now.toUtc(),
                    ),
                    AppointmentTimeFormat.time(next.start, next.timezone),
                  ),
                ),
                onPressed: () => setState(() => _selectedDay = next.dayKey),
              ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final part in SlotPartOfDay.values)
          if (day.freeIn(part).isNotEmpty) ...[
            Padding(
              padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
              child: Text(switch (part) {
                SlotPartOfDay.morning => l10n.bookPartMorning,
                SlotPartOfDay.afternoon => l10n.bookPartAfternoon,
                SlotPartOfDay.evening => l10n.bookPartEvening,
              }, style: theme.textTheme.titleMedium),
            ),
            _SlotGrid(
              slots: day.freeIn(part),
              onTap: (slot) => _openConfirmSheet(
                slot,
                rescheduleSubjectId: rescheduleSubjectId,
                subjects: subjects,
              ),
            ),
            SizedBox(height: dimens.md),
          ],
        SizedBox(height: dimens.xs),
        // Said once, quietly. The list is advisory and the EXCLUDE constraint is
        // the authority — the patient hears it here rather than being surprised
        // by the recovery card.
        Text(
          l10n.bookTimesHonesty,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.textSecondary,
          ),
        ),
        // STAFF ONLY (D7-05). Absent for a patient, never disabled — `…0117`
        // refuses a non-staff `p_is_overbook` outright, so offering the control
        // would only invite an attempt the server rejects.
        if (widget.staffMode) ...[
          SizedBox(height: dimens.md),
          _staffOverbookAffordances(l10n, day, selectedDay),
        ],
      ],
    );
  }

  /// The two staff routes into an overbook, on the day currently on screen.
  ///
  /// * **A window another patient already holds** — the taken slots the
  ///   advisory list already reports. Tapping one is the `slotOccupied` case.
  /// * **"Book outside open times"** — a window the published grid does not
  ///   offer at all (a closed day, a holiday override, or simply after hours).
  ///   That is the `outsideOpenTimes` case, and the staff member names the wall
  ///   time themselves.
  Widget _staffOverbookAffordances(
    AppLocalizations l10n,
    DaySlots day,
    DateTime selectedDay,
  ) {
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    final taken = day.slots.where((s) => s.taken).toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (taken.isNotEmpty) ...[
          Text(l10n.staffBookTakenHeader, style: theme.textTheme.titleMedium),
          SizedBox(height: dimens.sm),
          for (final slot in taken)
            _TakenSlotRow(
              slot: slot,
              onTap: () =>
                  unawaited(_openOverbook(slot, OverbookCase.slotOccupied)),
            ),
          SizedBox(height: dimens.sm),
        ],
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => unawaited(_bookOutsideOpenTimes(selectedDay, day)),
            icon: const Icon(Symbols.more_time, size: 18),
            label: Text(l10n.staffBookOutsideCta),
          ),
        ),
      ],
    );
  }

  /// "Book outside open times" — the staff member names a wall time on the
  /// selected day, and it is resolved into an INSTANT through the FACILITY's
  /// zone, never the device's.
  ///
  /// The zone comes from the day's own payload when there is one, and from the
  /// provider-schedule zone read otherwise (a fully closed day emits no slot to
  /// take it from). If neither is available the affordance says so rather than
  /// guessing — a booking placed an hour or five out is worse than a refusal.
  Future<void> _bookOutsideOpenTimes(DateTime selectedDay, DaySlots day) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);

    final zone = day.slots.isNotEmpty
        ? day.slots.first.timezone
        : ref.read(scheduleZoneProvider).value;
    if (zone == null || zone.isEmpty) {
      _sayTop(messenger, l10n.staffBookZoneUnknown);
      return;
    }

    final picked = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 9, minute: 0),
    );
    if (picked == null || !mounted) return;

    // WALL time + the facility's calendar date → an INSTANT, resolved through
    // the zone. `dayStartInstant` is the shared client twin of
    // `authz.facility_day_start`; adding the picked minutes to it is duration
    // arithmetic on an instant, which is the only correct form (contract § 3
    // rule 2 — never `+ const Duration(hours: 5)`, never a hard-coded offset).
    final dayStart = AppointmentTimeFormat.dayStartInstant(selectedDay, zone);
    final start = dayStart.add(
      Duration(hours: picked.hour, minutes: picked.minute),
    );
    final slotMinutes = day.slots.isNotEmpty
        ? day.slots.first.slotMinutes
        : kStaffFallbackSlot;
    final slot = FreeSlot(
      start: start,
      end: start.add(Duration(minutes: slotMinutes)),
      timezone: zone,
      slotMinutes: slotMinutes,
      taken: false,
      source: 'staff_overbook',
    );

    await _openOverbook(slot, OverbookCase.outsideOpenTimes);
  }

  /// Captures the coded reason, then books with `p_is_overbook`.
  Future<void> _openOverbook(FreeSlot slot, OverbookCase overbookCase) async {
    final l10n = AppLocalizations.of(context)!;
    final decision = await showOverbookReasonSheet(
      context: context,
      overbookCase: overbookCase,
      whenLine: AppointmentTimeFormat.rangeWithZone(
        l10n,
        slot.start,
        slot.end,
        slot.timezone,
      ),
    );
    if (decision == null || !mounted) return;
    await _openConfirmSheet(slot, overbook: decision);
  }

  void _sayTop(ScaffoldMessengerState messenger, String message) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  String _searchErrorBody(
    Object? error,
    AppLocalizations l10n,
  ) => switch (error) {
    // Offline first: the request never reached the server, so there is no
    // `reason` token to match and the generic body would be actively wrong
    // (it tells the user to retry a search that cannot leave the device).
    AvailabilityException(isOffline: true) => l10n.appointmentsOfflineBanner,
    AppointmentException(isOffline: true) => l10n.appointmentsOfflineBanner,
    AvailabilityException(reason: 'rate_limited') => l10n.bookSearchRateLimited,
    AvailabilityException(reason: 'query_too_short') => l10n.bookSearchTooShort,
    _ => l10n.bookDiscoveryErrorBody,
  };

  // ══════════════════════════════════════════════════════════════════════════
  // STEP 3 — CONFIRM (surfaces 6 + 7), in a sheet
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> _openConfirmSheet(
    FreeSlot slot, {
    String? rescheduleSubjectId,
    List<BookingSubject>? subjects,
    OverbookDecision? overbook,
  }) async {
    final dimens = context.wumiDimens;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(dimens.radiusLg),
        ),
      ),
      builder: (sheetContext) => _ConfirmSheet(
        slot: slot,
        subject: _subject,
        staffMode: widget.staffMode,
        staffPatient: _staffPatient,
        overbook: overbook,
        rescheduleOf: _isReschedule ? widget.rescheduleOf : null,
        rescheduleSubjectId: rescheduleSubjectId,
        provider: _provider!,
        facility: _facility!,
        // The screen's `ref` — deliberately NOT a ConsumerWidget inside the
        // sheet. Everything it calls is the keepAlive repository (M-012), and
        // the screen outlives the sheet.
        ref: ref,
        onSeeAllTimes: () => Navigator.of(sheetContext).pop(),
        onPickedAnother: (next) {
          setState(() => _selectedDay = next.dayKey);
        },
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
// The horizon, turned into everything the strip and the day body need.
// ════════════════════════════════════════════════════════════════════════════

/// Pure, widget-free derivation of the date-strip window from a raw horizon.
///
/// It lives here rather than in the screen's `build` so the rules — which days
/// are shown, which are unavailable, which slots are still in the future — are
/// stated once and are testable without a widget tree.
class _HorizonView {
  _HorizonView({required List<DaySlots> horizon, required this.now})
    : _byDay = {
        for (final day in horizon)
          day.day: DaySlots(
            day: day.day,
            // A slot whose start has already passed is DROPPED.
            //
            // This used to be the ONLY thing standing between a patient and a
            // booking in the past: `authz.is_bookable_window` answers only "is
            // this window on the published grid", so this morning's 09:00 was
            // still emitted at 5pm and would still BOOK. That server-side gap
            // is now closed (DF-112 / `…0127`) — `api_get_available_slots`
            // drops passed windows and both writers refuse them outright.
            //
            // The filter STAYS, and is no longer belt-and-braces: the horizon
            // is fetched once and then sits on screen. A slot that was future
            // when it arrived becomes past while the patient is still reading,
            // and only the client knows that. It keeps the same boundary the
            // server uses — dropped when `start <= now`, kept when after — so
            // the two layers agree on the instant rather than merely in spirit.
            slots: day.slots
                .where((s) => s.start.toUtc().isAfter(now.toUtc()))
                .toList(growable: false),
            // CARRIED THROUGH, not defaulted. This constructor rebuilds every
            // day of the horizon, so anything not named here is silently reset
            // — and DF-113's closure reason would have been dropped on the one
            // path that renders it.
            closedByOverride: day.closedByOverride,
            closedReason: day.closedReason,
          ),
      },
      facilityToday = horizonFrom(horizon, now: now) {
    final start = facilityToday;
    for (var i = 0; i < AvailabilityRepository.horizonDays; i++) {
      final candidate = DateTime.utc(start.year, start.month, start.day + i);
      if (_byDay.containsKey(candidate)) days.add(candidate);
    }
  }

  final DateTime now;
  final DateTime facilityToday;
  final Map<DateTime, DaySlots> _byDay;

  /// The strip's window: the facility's today, forward.
  final List<DateTime> days = <DateTime>[];

  DaySlots dayFor(DateTime day) =>
      _byDay[day] ?? DaySlots(day: day, slots: const []);

  Set<DateTime> get unavailableDays =>
      days.where((d) => !dayFor(d).hasFree).toSet();

  bool get hasAnyFree => days.any((d) => dayFor(d).hasFree);

  DateTime? get firstDayWithFree {
    for (final day in days) {
      if (dayFor(day).hasFree) return day;
    }
    return null;
  }

  /// DF-113 — the SOONEST day in the strip that an override closed AND that
  /// recorded a reason.
  ///
  /// Only days with a reason qualify. A closure with no reason recorded says
  /// nothing the dimmed square has not already said, and announcing "closed"
  /// twice would be noise; that case deliberately renders no notice at all,
  /// which is also what a failed `api_get_closed_days` read degrades to.
  ///
  /// ONE day, not all of them: the approved treatment is a single filled strip,
  /// and a banner per closure would out-weigh the date strip it sits under. The
  /// soonest is the one a patient choosing a date is about to run into.
  DateTime? get firstClosedWithReason {
    for (final day in days) {
      final slots = dayFor(day);
      final reason = slots.closedReason;
      if (slots.closedByOverride && reason != null && reason.isNotEmpty) {
        return day;
      }
    }
    return null;
  }

  /// The next free slot strictly AFTER [day] — the "next opening" jump.
  FreeSlot? nextFreeAfter(DateTime day) {
    for (final candidate in days) {
      if (!candidate.isAfter(day)) continue;
      final free = dayFor(candidate).free;
      if (free.isNotEmpty) return free.first;
    }
    return null;
  }

  /// A day's rendered label. Built from the identity token's y/m/d directly —
  /// a date is not an instant and is never converted through a zone.
  String labelFor(DateTime day) => AppointmentTimeFormat.calendarDate(
    DateTime(day.year, day.month, day.day),
  );
}

// ════════════════════════════════════════════════════════════════════════════
// The two-column chip grid (the founder's choice over one time per row).
// ════════════════════════════════════════════════════════════════════════════

class _SlotGrid extends StatelessWidget {
  const _SlotGrid({required this.slots, required this.onTap});

  final List<FreeSlot> slots;
  final ValueChanged<FreeSlot> onTap;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final rows = <Widget>[];
    for (var i = 0; i < slots.length; i += 2) {
      final left = slots[i];
      final right = i + 1 < slots.length ? slots[i + 1] : null;
      rows.add(
        Padding(
          padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
          // NOT CrossAxisAlignment.stretch: a stretching Row inside a Column
          // that is itself inside a scroll view is handed an infinite height and
          // throws at layout. Both chips are one line of text over the same
          // 48dp minimum, so they match without it.
          child: Row(
            children: [
              Expanded(
                child: _SlotChip(slot: left, onTap: () => onTap(left)),
              ),
              SizedBox(width: dimens.sm),
              Expanded(
                child: right == null
                    // The odd trailing cell is held open so the last chip keeps
                    // the same width as every other one.
                    ? const SizedBox.shrink()
                    : _SlotChip(slot: right, onTap: () => onTap(right)),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

class _SlotChip extends StatelessWidget {
  const _SlotChip({required this.slot, required this.onTap});

  final FreeSlot slot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);

    final label = AppointmentTimeFormat.rangeWithZone(
      l10n,
      slot.start,
      slot.end,
      slot.timezone,
    );

    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(dimens.radiusSm),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(dimens.radiusSm),
          child: Container(
            // ≥48dp — UI-SPEC Spacing names every free-time chip explicitly.
            constraints: const BoxConstraints(minHeight: 48),
            alignment: AlignmentDirectional.center,
            padding: EdgeInsetsDirectional.symmetric(horizontal: dimens.sm),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(dimens.radiusSm),
              border: Border.all(color: colors.border),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
// The confirm sheet — overlap warning, the write, and the recovery IN PLACE.
// ════════════════════════════════════════════════════════════════════════════

class _ConfirmSheet extends StatefulWidget {
  const _ConfirmSheet({
    required this.slot,
    required this.subject,
    required this.rescheduleOf,
    required this.rescheduleSubjectId,
    required this.provider,
    required this.facility,
    required this.ref,
    required this.onSeeAllTimes,
    required this.onPickedAnother,
    this.staffMode = false,
    this.staffPatient,
    this.overbook,
  });

  final FreeSlot slot;
  final BookingSubject? subject;
  final String? rescheduleOf;
  final String? rescheduleSubjectId;
  final ProviderResult provider;
  final FacilityRef facility;
  final WidgetRef ref;
  final VoidCallback onSeeAllTimes;
  final ValueChanged<FreeSlot> onPickedAnother;

  final bool staffMode;

  /// STAFF mode — the patient being booked FOR. `patients.id` from it is what
  /// reaches `p_patient_id`.
  final PatientLookupResult? staffPatient;

  /// The captured force-overbook reason, when this confirm is an overbook.
  /// Null on every ordinary booking, including every staff booking of a FREE
  /// window.
  final OverbookDecision? overbook;

  @override
  State<_ConfirmSheet> createState() => _ConfirmSheetState();
}

class _ConfirmSheetState extends State<_ConfirmSheet> {
  /// null while the overlap check is in flight.
  List<Appointment>? _overlaps;

  /// True when the overlap check FAILED. Confirm stays enabled — fail OPEN.
  bool _overlapCheckFailed = false;

  bool _submitting = false;

  /// DF-137. The server's REFUSAL, said in the sheet rather than behind it.
  ///
  /// Every refusal below leaves the sheet OPEN — only success pops it — and a
  /// SnackBar is drawn into the Scaffold underneath, so the modal covering the
  /// bottom of the screen hid the message completely. The user tapped Confirm
  /// and nothing happened at all. Found on-device 2026-09-05: the `day_closed`
  /// copy was only visible after the sheet was dismissed by hand.
  ///
  /// `slot_taken` was already exempt from this because it becomes a first-class
  /// card in place ([_slotTaken]) rather than a SnackBar — this makes the OTHER
  /// refusals behave the way that one already did.
  String? _refusal;

  /// Set when the server said `slot_taken`: the sheet's body becomes the D7-13
  /// recovery card in place, and the sheet does NOT dismiss.
  BookingResult? _slotTaken;
  DateTime? _retryingSlotStart;

  /// The slot currently being confirmed — swapped when the patient takes an
  /// alternative from the recovery card.
  late FreeSlot _slot = widget.slot;

  @override
  void initState() {
    super.initState();
    unawaited(_checkOverlap());
  }

  /// The D7-04 courtesy check, run against the CALLER's own appointments.
  ///
  /// It reads the keepAlive repository directly (M-012) rather than a notifier,
  /// and it **fails OPEN**: a failure sets [_overlapCheckFailed], shows one
  /// honest line and leaves Confirm enabled. Blocking a booking because a
  /// courtesy check errored would be the wrong trade — the deliberate inverse of
  /// the Phase-6 fail-CLOSED dispense gate.
  Future<void> _checkOverlap() async {
    // STAFF mode books for SOMEONE ELSE, and `listMine()` returns the CALLER's
    // own appointments — checking them would warn a receptionist about their
    // own dentist. No shipped read gives staff another patient's appointment
    // list for a courtesy check, so the check is SKIPPED rather than run
    // against the wrong person's calendar. Registered as DF-122.
    if (widget.staffMode) {
      if (!mounted) return;
      setState(() => _overlaps = const []);
      return;
    }
    try {
      final rows = await widget.ref
          .read(appointmentRepositoryProvider)
          .listMine();
      if (!mounted) return;
      setState(() {
        _overlaps = rows
            .where((a) {
              final start = a.startTime;
              final end = a.endTime;
              if (start == null || end == null) return false;
              if (a.status != AppointmentStatus.booked &&
                  a.status != AppointmentStatus.arrived &&
                  a.status != AppointmentStatus.pending) {
                return false;
              }
              // The appointment being MOVED is not a clash with itself.
              if (a.id == widget.rescheduleOf) return false;
              // Half-open [) — exactly the server's own range operator, so a
              // back-to-back pair never warns.
              return start.toUtc().isBefore(_slot.end.toUtc()) &&
                  _slot.start.toUtc().isBefore(end.toUtc());
            })
            .toList(growable: false);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _overlapCheckFailed = true;
        _overlaps = const [];
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);

    final taken = _slotTaken;
    final overlaps = _overlaps ?? const <Appointment>[];
    final hasOverlap = overlaps.isNotEmpty;

    // The first opening AFTER the lost day, for the recovery card's rollover
    // empty. The SERVER cannot supply this — `authz.advisory_next_free` derives
    // one facility date (`…0117:162`) and never leaves it — so without this the
    // card told a patient whose day merely filled up that there was nothing at
    // all. Read, not watched: the sheet is transient and this is advisory, so a
    // horizon that has not landed simply degrades to the honest "nothing"
    // wording rather than blocking the recovery.
    FreeSlot? nextBeyondDay;
    if (taken != null) {
      final horizon = widget.ref
          .read(
            slotHorizonProvider(
              SlotHorizonQuery(
                practitionerId: widget.provider.practitionerId,
                organizationId: widget.facility.id,
              ),
            ),
          )
          .value;
      if (horizon != null) {
        nextBeyondDay = _HorizonView(horizon: horizon, now: DateTime.now())
            .nextFreeAfter(_slot.dayKey);
      }
    }

    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        dimens.md,
        0,
        dimens.md,
        dimens.md + MediaQuery.viewInsetsOf(context).bottom,
      ),
      // Scrollable + isScrollControlled: the overlap card plus three recovery
      // rows exceeds a small viewport, and a clipped explanation is worse than
      // no explanation (the 07-11 reschedule-sheet overflow, avoided by
      // construction here).
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (taken != null) ...[
              SlotTakenRecoveryCard(
                takenSlotStart: _slot.start,
                timezone: _slot.timezone,
                alternatives: taken.nextFree,
                nextBeyondDay: nextBeyondDay,
                originalStillBooked: widget.rescheduleOf != null,
                busySlotStart: _retryingSlotStart,
                onPick: _retryWith,
                onSeeAllTimes: widget.onSeeAllTimes,
              ),
              SizedBox(height: dimens.md),
            ] else ...[
              Text(l10n.bookConfirmTitle, style: theme.textTheme.titleMedium),
              SizedBox(height: dimens.sm),
              _summaryLines(l10n, colors, theme),
              SizedBox(height: dimens.md),
              if (hasOverlap) ...[
                SelfOverlapWarning(
                  overlapCount: overlaps.length,
                  overlappingWhen: overlaps.length == 1
                      ? AppointmentTimeFormat.rangeWithZone(
                          l10n,
                          overlaps.single.startTime!,
                          overlaps.single.endTime,
                          overlaps.single.timezone,
                        )
                      : null,
                ),
                SizedBox(height: dimens.md),
              ],
              if (_overlapCheckFailed) ...[
                Text(
                  l10n.bookOverlapCheckFailed,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                SizedBox(height: dimens.md),
              ],
              // DF-137. The refusal is said HERE, directly above the button that
              // caused it, because this sheet stays open on every refusal and a
              // SnackBar goes behind it. InlineBanner rather than a bare Text:
              // it is a liveRegion, so the refusal is now ANNOUNCED as well as
              // shown — a SnackBar under a modal was announcing nothing either.
              if (_refusal != null) ...[
                InlineBanner(message: _refusal!, isError: true),
                SizedBox(height: dimens.md),
              ],
              SizedBox(
                height: 52,
                child: FilledButton(
                  // Confirm is disabled ONLY while a write is in flight or the
                  // check has not answered — never because of an overlap, and
                  // never because the check failed.
                  onPressed: _submitting || _overlaps == null ? null : _submit,
                  child: _submitting
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          widget.rescheduleOf != null
                              ? l10n.bookRescheduleCta
                              // "Book over this time" and "Book anyway" are both
                              // the NORMAL primary style — never errorRed.
                              // Neither is destructive: one is an authorised
                              // overbook, the other is a patient's own choice to
                              // double-book (UI-SPEC surfaces 6 and 12).
                              : widget.overbook != null
                              ? l10n.overbookConfirmCta
                              : hasOverlap
                              ? l10n.bookConfirmAnyway
                              : l10n.bookConfirmCta,
                        ),
                ),
              ),
              SizedBox(height: dimens.sm),
              TextButton(
                onPressed: _submitting ? null : widget.onSeeAllTimes,
                child: Text(l10n.bookConfirmDismiss),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _summaryLines(
    AppLocalizations l10n,
    WumiColors colors,
    ThemeData theme,
  ) {
    final subject = widget.subject;
    final who = <String>[
      if (widget.provider.label.isNotEmpty) widget.provider.label,
      if (widget.provider.specialtyLine != null) widget.provider.specialtyLine!,
      if (widget.facility.name.isNotEmpty) widget.facility.name,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (who.isNotEmpty)
          Text(who.join(' · '), style: theme.textTheme.bodyLarge),
        Text(
          AppointmentTimeFormat.whenLine(l10n, _slot.start, _slot.timezone),
          style: theme.textTheme.bodyLarge,
        ),
        Text(
          AppointmentTimeFormat.rangeWithZone(
            l10n,
            _slot.start,
            _slot.end,
            _slot.timezone,
          ),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.textSecondary,
          ),
        ),
        SizedBox(height: context.wumiDimens.xs),
        Text(
          l10n.bookConfirmFor(
            widget.staffMode
                // The patient the staff member looked up. `displayName` is
                // empty only when the identity projection carried no name at
                // all, and the neutral noun is used rather than inventing one.
                ? (widget.staffPatient?.displayName.isNotEmpty ?? false
                      ? widget.staffPatient!.displayName
                      : l10n.staffBookPatientUnnamed)
                : subject == null
                ? l10n.bookingForYou
                : BookingForSelector.labelFor(l10n, subject),
          ),
          style: theme.textTheme.bodyMedium,
        ),
        if (widget.overbook != null) ...[
          SizedBox(height: context.wumiDimens.xs),
          Text(
            l10n.overbookAuditNote,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.textSecondary,
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _retryWith(FreeSlot slot) async {
    setState(() {
      _retryingSlotStart = slot.start;
      _slot = slot;
    });
    await _submit(fromRecovery: true);
    if (!mounted) return;
    setState(() => _retryingSlotStart = null);
  }

  /// The one write path. Everything is captured BEFORE the awaits and the sheet
  /// is popped BEFORE any invalidate (M-032).
  Future<void> _submit({bool fromRecovery = false}) async {
    final l10n = AppLocalizations.of(context)!;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final repository = widget.ref.read(appointmentRepositoryProvider);
    // In STAFF mode the subject is the patient resolved at step 0, never the
    // caller's own `patients.id`. The RPC re-checks staff authority and the
    // proxy relationship server-side (T-07-38), so this choice is convenience
    // and never authority.
    final subjectId =
        widget.rescheduleSubjectId ??
        (widget.staffMode
            ? widget.staffPatient?.patientId
            : widget.subject?.patientId);

    // Any previous refusal belongs to the previous attempt. Cleared with the
    // same setState that starts this one, so a stale banner can never sit above
    // a spinner describing a request that is no longer running.
    if (!fromRecovery) {
      setState(() {
        _submitting = true;
        _refusal = null;
      });
    } else {
      setState(() => _refusal = null);
    }

    try {
      if (widget.rescheduleOf != null) {
        final result = await repository.reschedule(
          appointmentId: widget.rescheduleOf!,
          newStart: _slot.start,
          newEnd: _slot.end,
          errorMessage: l10n.bookRescheduleFailed,
        );
        if (!mounted) return;
        if (result.rescheduled) {
          _finish(
            navigator,
            messenger,
            l10n.bookRescheduleSuccess(
              AppointmentTimeFormat.whenLine(l10n, _slot.start, _slot.timezone),
            ),
          );
          return;
        }
        if (result.reason == 'slot_taken') {
          setState(() {
            _submitting = false;
            _slotTaken = BookingResult(
              booked: false,
              reason: 'slot_taken',
              nextFree: result.nextFreeSlots,
            );
          });
          return;
        }
        _refuse(
          _refusalCopy(result.reason, result.detail, l10n) ??
              l10n.bookRescheduleNotReschedulable,
        );
        return;
      }

      if (subjectId == null || subjectId.isEmpty) {
        _refuse(l10n.bookingForMissingSelf);
        return;
      }

      final overbook = widget.overbook;
      final result = await repository.book(
        patientId: subjectId,
        practitionerId: widget.provider.practitionerId,
        organizationId: widget.facility.id,
        start: _slot.start,
        end: _slot.end,
        // The coded token (+ the optional note) is what lands on the row and in
        // the audit log. `…0117` refuses a blank reason and a non-staff caller
        // on its own, so this pair is never the authority.
        isOverbook: overbook != null,
        overbookReason: overbook?.wireValue,
        errorMessage: l10n.bookFailed,
      );
      if (!mounted) return;

      if (result.booked) {
        _finish(
          navigator,
          messenger,
          overbook != null
              ? l10n.staffBookOverbookSuccess
              : l10n.bookSuccess(
                  AppointmentTimeFormat.date(_slot.start, _slot.timezone),
                  AppointmentTimeFormat.time(_slot.start, _slot.timezone),
                ),
        );
        return;
      }

      if (result.slotTaken) {
        // The D7-13 first-class state. NOT a snackbar, NOT a dismissal.
        setState(() {
          _submitting = false;
          _slotTaken = result;
        });
        return;
      }

      _refuse(_refusalMessage(result, l10n));
    } on AppointmentException catch (e) {
      if (!mounted) return;
      _refuse(e.message);
    }
  }

  /// DF-137. End a failed attempt: stop the spinner and say why, IN the sheet.
  ///
  /// Every caller is a path that leaves the sheet standing, which is exactly why
  /// a SnackBar was the wrong surface — it renders into the Scaffold beneath the
  /// modal and the patient saw nothing at all. `_finish` still uses [_say],
  /// correctly: by then the sheet has been popped and the SnackBar is visible.
  void _refuse(String message) => setState(() {
    _submitting = false;
    _refusal = message;
  });

  String _refusalMessage(BookingResult result, AppLocalizations l10n) =>
      _refusalCopy(result.reason, result.detail, l10n) ?? l10n.bookFailed;

  /// A server refusal token said in the caller's terms, or `null` when this
  /// refusal has no specific copy and the caller's own fallback should speak.
  ///
  /// SHARED BY BOTH WRITERS' RAILS on purpose. `api_book_appointment` and
  /// `api_reschedule_appointment` emit the SAME `(reason, detail)` vocabulary —
  /// they are deliberately kept in step, gate for gate — so a refusal that has
  /// a true sentence on one rail had no reason to become "this appointment
  /// can't be rescheduled" on the other, which is what the reschedule branch
  /// used to say for every non-`slot_taken` loss (M-006: one cause, one fix).
  String? _refusalCopy(
    String? reason,
    String? detail,
    AppLocalizations l10n,
  ) => switch ((reason, detail)) {
    // `…0117`'s own refusal tokens. The two overbook ones cannot be reached
    // from the patient rail (which never sends the pair) and are handled here
    // rather than falling into the generic failure, because "you are not
    // allowed to do that" and "the network is down" need different next steps.
    (_, 'overbook_staff_only') => l10n.overbookRefusedStaffOnly,
    ('overbook_reason_required', _) => l10n.overbookRefusedReasonRequired,
    ('not_bookable', 'day_closed') => l10n.bookRefusedDayClosed,
    // DF-112 (`…0127`). Distinct from `off_template` because the next step is
    // different: the time is not wrong, it has simply gone, and the answer is
    // "pick a later one" rather than "pick one on the published hours".
    ('not_bookable', 'in_the_past') => l10n.bookRefusedInThePast,
    ('not_bookable', _) => l10n.bookRefusedOffTemplate,
    ('not_authorized', _) => l10n.bookRefusedNotAuthorized,
    _ => null,
  };

  /// Pop the sheet, pop the flow, THEN invalidate. Reversing those two is how a
  /// modal ends up sitting over a route that has already rebuilt (M-032).
  void _finish(
    NavigatorState navigator,
    ScaffoldMessengerState messenger,
    String message,
  ) {
    navigator.pop();
    if (navigator.canPop()) navigator.pop();
    widget.ref.invalidate(patientAppointmentsProvider);
    // DF-131 — the ORIGINAL row's detail, on the screen this flow was opened
    // FROM. A reschedule puts the appointment's new state on a DIFFERENT id, so
    // the detail screen underneath is still bound to the original one and would
    // re-appear holding its pre-move snapshot: `Booked`, at the old time, with
    // live Reschedule and Cancel buttons, behind a SnackBar announcing the move.
    // Cancel never had this problem only because it mutates the very id the
    // screen is bound to and invalidates it there (`_confirmCancel` in
    // `appointment_detail_screen.dart`); this is that same re-read, for the id
    // this flow moved AWAY from. Nothing new has to be rendered — a cold open of
    // that row already shows the truth (`Cancelled` · "Moved to a new time" ·
    // Book again); it just has to be re-read.
    //
    // BOTH rails reschedule through this one `_finish` — the patient detail via
    // `patientAppointmentReschedulePath` and the staff detail via
    // `clinicianAppointmentReschedulePath` — so the fix lands on both rather
    // than on the one that was reported (ENGINEERING.md §2 principle 8).
    final rescheduledFrom = widget.rescheduleOf;
    if (rescheduledFrom != null) {
      widget.ref.invalidate(appointmentDetailProvider(rescheduledFrom));
    }
    widget.ref.invalidate(
      slotHorizonProvider(
        SlotHorizonQuery(
          practitionerId: widget.provider.practitionerId,
          organizationId: widget.facility.id,
        ),
      ),
    );
    // F2 — the availability editor counts THIS practitioner's still-standing
    // appointments (`…0124:225`, `status IN ('booked','arrived')`), so a
    // booking and a reschedule both move the number its close-with-bookings
    // advisory states. The entry re-read in `ManageAvailabilityScreen.didChangeDependencies`
    // carries the full rationale, including WHY an autoDispose provider was
    // surviving this screen at all. Family-wide: this flow knows the ids, but
    // not the `AvailabilityEditorTarget` the editor keyed its entry on, and a
    // cheaper-looking key guess would silently miss.
    widget.ref.invalidate(availabilityEditorProvider);
    _say(messenger, message);
  }

  void _say(ScaffoldMessengerState messenger, String message) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

// ════════════════════════════════════════════════════════════════════════════
// STAFF-mode pieces
// ════════════════════════════════════════════════════════════════════════════

/// The slot length used for an out-of-hours staff booking when the day
/// publishes NO window to take one from (a fully closed day).
///
/// 30 minutes — the project's own default consultation length, matching the dev
/// template and `kDefaultSlotMinutes` in the availability model. It is used only
/// where there is genuinely nothing to derive from; every other path takes the
/// practitioner's own published `slot_minutes`.
const int kStaffFallbackSlot = 30;

/// The looked-up patient, before the staff member commits to booking for them.
///
/// Identity-only — name, App ID, DoB — which is all `api_lookup_patient`
/// returns and all a booking needs. No clinical field appears here, and
/// resolving a patient writes no audit row (the audited READ fires when a
/// RECORD is opened, D4-10, which this flow does not do).
class _StaffPatientCard extends StatelessWidget {
  const _StaffPatientCard({required this.result, required this.onUse});

  final PatientLookupResult result;
  final VoidCallback onUse;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);

    final subtitle = <String>[
      if (result.appId != null) result.appId!,
      if (result.gender != null) result.gender!,
    ].join(' · ');

    return Card(
      margin: EdgeInsetsDirectional.zero,
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  // Initials, never a stock face (D4-09).
                  child: Text(result.initials),
                ),
                SizedBox(width: dimens.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        result.displayName.isEmpty
                            ? l10n.staffBookPatientUnnamed
                            : result.displayName,
                        style: theme.textTheme.titleMedium,
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: dimens.md),
            SizedBox(
              height: 48,
              child: FilledButton(
                onPressed: onUse,
                child: Text(l10n.staffBookUsePatientCta),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A window another patient already holds, offered to STAFF as the entry to a
/// force-overbook.
///
/// It is a full-width ROW rather than a chip, and it carries the word "Booked":
/// a chip in the free-times grid would read as available, which is the one
/// thing this row must not do.
class _TakenSlotRow extends StatelessWidget {
  const _TakenSlotRow({required this.slot, required this.onTap});

  final FreeSlot slot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    final range = AppointmentTimeFormat.rangeWithZone(
      l10n,
      slot.start,
      slot.end,
      slot.timezone,
    );

    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: dimens.xs),
      child: InkWell(
        borderRadius: BorderRadius.circular(dimens.radiusSm),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: EdgeInsetsDirectional.symmetric(
            horizontal: dimens.sm,
            vertical: dimens.xs,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(dimens.radiusSm),
            border: Border.all(color: colors.border),
          ),
          child: Row(
            children: [
              Expanded(child: Text(range, style: theme.textTheme.bodyMedium)),
              Text(
                l10n.staffBookTakenMarker,
                // The AA-guarded token, never an opacity (design-gate finding 2).
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              SizedBox(width: dimens.xs),
              Icon(
                Symbols.chevron_right,
                size: 18,
                color: colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
// Shared P2 pieces
// ════════════════════════════════════════════════════════════════════════════

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.trailingText,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? trailingText;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        side: BorderSide(color: colors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: EdgeInsetsDirectional.all(dimens.md),
          child: Row(
            children: [
              Icon(icon, size: 20, color: colors.textSecondary),
              SizedBox(width: dimens.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.bodyLarge),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    if (trailingText != null)
                      Text(
                        trailingText!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              Icon(
                Symbols.chevron_right,
                size: 20,
                color: colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({
    required this.title,
    required this.body,
    required this.onRetry,
  });

  final String title;
  final String body;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);

    return Padding(
      padding: EdgeInsetsDirectional.all(dimens.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Symbols.cloud_off, size: 48, color: colors.textSecondary),
          SizedBox(height: dimens.md),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          SizedBox(height: dimens.sm),
          Text(
            body,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.textSecondary,
            ),
          ),
          SizedBox(height: dimens.md),
          FilledButton.tonalIcon(
            onPressed: onRetry,
            icon: const Icon(Symbols.refresh),
            label: Text(l10n.appointmentsRetry),
          ),
        ],
      ),
    );
  }
}

/// The step-1 skeleton — the REAL layout's shape (a segment bar over rows), not
/// a spinner (UX-PATTERNS P2).
class _DiscoverySkeleton extends StatelessWidget {
  const _DiscoverySkeleton();

  @override
  Widget build(BuildContext context) =>
      const _SkeletonBars(heights: [64, 64, 64, 64, 64]);
}

/// The step-2 skeleton — a strip-shaped bar over chip-shaped pairs.
class _TimeSkeleton extends StatelessWidget {
  const _TimeSkeleton();

  @override
  Widget build(BuildContext context) =>
      const _SkeletonBars(heights: [76, 24, 48, 48, 48, 48]);
}

/// A COLUMN, deliberately — never a `ListView`.
///
/// Every P2 piece in this file is composed BOTH as a whole screen body and as a
/// child of the step's own `ListView`. A vertical scrollable nested inside
/// another vertical scrollable is given unbounded height and throws
/// `Vertical viewport was given unbounded height` at layout — which is exactly
/// what the first run of this plan's widget tests caught. [_ScrollBody] is the
/// one place a scroll view is added, at the whole-body call sites only.
class _SkeletonBars extends StatelessWidget {
  const _SkeletonBars({required this.heights});

  final List<double> heights;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Padding(
      padding: EdgeInsetsDirectional.all(dimens.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final height in heights)
            Container(
              height: height,
              margin: EdgeInsetsDirectional.only(bottom: dimens.sm),
              decoration: BoxDecoration(
                color: colors.accentSoft,
                borderRadius: BorderRadius.circular(dimens.radiusSm),
              ),
            ),
        ],
      ),
    );
  }
}

/// Makes a Column-based P2 piece safe to use as a WHOLE screen body: it scrolls
/// there, and stays a plain Column when it is a child of a step's own list.
class _ScrollBody extends StatelessWidget {
  const _ScrollBody({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(child: child);
}
