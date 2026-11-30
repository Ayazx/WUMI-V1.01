import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/l10n/app_date_format.dart';
import '../../../../core/phone/pk_phone.dart';
import '../../../../core/routing/route_names.dart';
import '../../../../core/theme/app_theme_extension.dart';
import '../../../../core/widgets/status_pill.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../patient/domain/cnic_value_object.dart';
import '../../upload/providers/pending_patient_photo_provider.dart';
import '../providers/clinician_lookup_provider.dart';
import 'widgets/patient_photo_capture.dart';

/// Register a new (unclaimed) patient (UI-SPEC §3 · A Calm Clinical · ENC-01/D4-07).
/// Minimal capture (CNIC / name / DoB / gender / phone + optional email) submitted
/// through the EXPLICIT provider-registration RPC; the email-vs-no-email note shows
/// the auto-selected D2-05 claim path (the provider does not choose). A duplicate
/// UNCLAIMED CNIC routes to clinician patient LOOKUP, exactly as a duplicate
/// CLAIMED CNIC does -- the two branches differ only in their copy. Neither
/// routes to the patient's claim probe: that is the PATIENT's own journey and
/// needs a claim code the patient holds, and `/patient/*` is a prefix every
/// clinician is bounced off anyway, so the old link was a dead tap (S3).
/// A clinician-driven claim is wanted, and is DF-138 / Phase 7.1. An optional photo captures +
/// compresses (upload seamed to Plan 07).
class RegisterPatientScreen extends ConsumerStatefulWidget {
  const RegisterPatientScreen({super.key});

  @override
  ConsumerState<RegisterPatientScreen> createState() =>
      _RegisterPatientScreenState();
}

class _RegisterPatientScreenState extends ConsumerState<RegisterPatientScreen> {
  final _formKey = GlobalKey<FormState>();
  final _given = TextEditingController();
  final _family = TextEditingController();
  final _cnic = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  DateTime? _dob;
  String? _gender;
  Uint8List?
  _photoBytes; // SEAM (Plan 07): uploaded via api_create_upload_target.
  bool _pendingSyncLocked = false;

  @override
  void dispose() {
    _given.dispose();
    _family.dispose();
    _cnic.dispose();
    _phone.dispose();
    _email.dispose();
    super.dispose();
  }

  String get _initials {
    final g = _given.text.trim();
    final f = _family.text.trim();
    final b = StringBuffer();
    if (g.isNotEmpty) b.write(g[0].toUpperCase());
    if (f.isNotEmpty) b.write(f[0].toUpperCase());
    return b.isEmpty ? '?' : b.toString();
  }

  Future<void> _pickDob() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dob ?? DateTime(now.year - 30),
      firstDate: DateTime(1900),
      lastDate: now,
    );
    if (!mounted) return;
    if (picked != null) setState(() => _dob = picked);
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context)!;
    final okForm = _formKey.currentState?.validate() ?? false;
    if (!okForm || _dob == null || _gender == null) {
      setState(() {}); // surface the DoB/gender inline errors
      return;
    }
    FocusScope.of(context).unfocus();
    final email = _email.text.trim();
    await ref
        .read(clinicianRegisterProvider.notifier)
        .register(
          cnic: CnicValueObject.parse(_cnic.text).raw,
          givenName: _given.text.trim(),
          familyName: _family.text.trim(),
          birthDate: _dob!,
          gender: _gender!,
          phone: _phone.text.trim(),
          email: email.isEmpty ? null : email,
          errorMessage: l10n.clinicianRegisterError,
          cnicMatchesExistingRecordMessage: l10n.clinicianRegisterDuplicateBody,
        );
    // The photo-upload seam (Plan 07) runs from the success outcome (_onOutcome),
    // where the new patient id is known.
  }

  void _onOutcome(BuildContext context, ClinicianRegisterState state) {
    final l10n = AppLocalizations.of(context)!;
    switch (state.outcome) {
      case RegisterOutcome.success:
        final r = state.result!;
        if (_photoBytes != null) {
          // Plan-02 seam CLOSED (Plan 07): a freshly-registered patient gives the
          // provider NO has_patient_access grant yet, so the compressed photo is
          // STAGED for r.patientId; the clinician record screen uploads it via the
          // server-reserved photo pipeline (api_create_upload_target → signed
          // upload → api_save_attachment) the moment the provider opens the patient
          // under a treatment grant. No client-trusted path is ever invented.
          ref
              .read(pendingPatientPhotosProvider.notifier)
              .stage(r.patientId, _photoBytes!);
        }
        final body = r.isEmailPath
            ? l10n.clinicianRegisterSuccessEmail(r.claimCode ?? '')
            : l10n.clinicianRegisterSuccessPrinted(r.claimCode ?? '');
        showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(l10n.clinicianRegisterSuccessTitle),
            content: Text(body),
            actions: [
              FilledButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  ref.read(clinicianRegisterProvider.notifier).reset();
                  // GUARDED. `/clinician/register` is a TOP-LEVEL route the debug
                  // jump menu enters with `context.go`, so the stack can be ONE
                  // page deep — and in go_router 17.3.0 `context.pop()` on an
                  // empty back stack THROWS `GoError('There is nothing to pop')`.
                  // This runs inside a SYNC gesture handler, so that throw
                  // surfaces as an error screen rather than a swallowed async
                  // failure. The patient is registered by this point; fall back to
                  // the lookup surface, exactly as the sibling outcomes below do.
                  if (!context.mounted) return;
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go(RouteNames.clinicianPatientLookup);
                  }
                },
                child: Text(l10n.clinicianRegisterDone),
              ),
            ],
          ),
        );
      case RegisterOutcome.alreadyActive:
        showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(l10n.clinicianRegisterAlreadyActiveTitle),
            content: Text(l10n.clinicianRegisterAlreadyActiveBody),
            actions: [
              FilledButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  ref.read(clinicianRegisterProvider.notifier).reset();
                  // Reuse the lookup/open path — the clinician resolves + opens the
                  // existing record (never re-claims it).
                  if (context.mounted) {
                    context.go(RouteNames.clinicianPatientLookup);
                  }
                },
                child: Text(l10n.clinicianRegisterOpenExisting),
              ),
            ],
          ),
        );
      case RegisterOutcome.duplicateUnclaimed:
        showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(l10n.clinicianRegisterDuplicateTitle),
            content: Text(l10n.clinicianRegisterDuplicateBody),
            actions: [
              FilledButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  ref.read(clinicianRegisterProvider.notifier).reset();
                  // S3 — this used to `push(RouteNames.claimProbe)`, i.e.
                  // `/patient/claim-probe`, and it was a DEAD TAP: `_redirect`
                  // case (f) bounces every clinician off the `/patient` prefix,
                  // so the button did nothing at all (DF-134's shape).
                  //
                  // Sending them there was also wrong on its own terms. The
                  // claim probe is the PATIENT's self-service journey — masked
                  // match, "Yes, this is me", then a claim code the patient
                  // holds — so no clinician can complete it.
                  //
                  // The sibling `duplicateClaimed` branch above already had the
                  // right answer and even states the rule: "the clinician
                  // resolves + opens the existing record (never re-claims it)".
                  // This is the same destination, so the two branches now
                  // differ only in their copy, which is the only thing that
                  // should have differed.
                  //
                  // Letting a clinician DRIVE a claim is real, wanted, and out
                  // of scope here: founder-scoped to Phase 7.1 as DF-138.
                  if (context.mounted) {
                    context.go(RouteNames.clinicianPatientLookup);
                  }
                },
                child: Text(l10n.clinicianRegisterDuplicateProbe),
              ),
            ],
          ),
        );
      case RegisterOutcome.error:
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(state.errorMessage ?? l10n.clinicianRegisterError),
          ),
        );
      case RegisterOutcome.pendingSync:
        // P-12: captured offline durably; NOT server-confirmed. No patient merge; no fake success.
        setState(() => _pendingSyncLocked = true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _photoBytes != null
                  ? l10n.clinicianRegisterPendingSyncWithPhoto
                  : l10n.clinicianRegisterPendingSync,
            ),
          ),
        );
      case RegisterOutcome.idle:
      case RegisterOutcome.submitting:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final state = ref.watch(clinicianRegisterProvider);

    ref.listen<ClinicianRegisterState>(clinicianRegisterProvider, (prev, next) {
      if (prev?.outcome != next.outcome) _onOutcome(context, next);
    });

    final hasEmail = _email.text.trim().isNotEmpty;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.clinicianRegisterTitle)),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: EdgeInsetsDirectional.all(dimens.md),
            children: [
              PatientPhotoCapture(
                initials: _initials,
                onChanged: (bytes) => setState(() => _photoBytes = bytes),
              ),
              SizedBox(height: dimens.lg),
              TextFormField(
                controller: _given,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: l10n.clinicianRegisterGivenName,
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? l10n.clinicianRegisterRequired
                    : null,
              ),
              SizedBox(height: dimens.md),
              TextFormField(
                controller: _family,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: l10n.clinicianRegisterFamilyName,
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? l10n.clinicianRegisterRequired
                    : null,
              ),
              SizedBox(height: dimens.md),
              TextFormField(
                controller: _cnic,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9-]')),
                  LengthLimitingTextInputFormatter(15),
                ],
                decoration: InputDecoration(
                  // Approved comp ③: an honest "unverified" chip sits on the
                  // CNIC label (the CNIC is captured raw but NOT e-KYC/NADRA
                  // verified at registration — never faked).
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(l10n.clinicianLookupCnicLabel),
                      SizedBox(width: dimens.xs),
                      const _UnverifiedChip(),
                    ],
                  ),
                  helperText: l10n.clinicianLookupCnicHelper,
                ),
                validator: (v) =>
                    CnicValueObject.isValidRaw(
                      CnicValueObject.parse(v ?? '').raw,
                    )
                    ? null
                    : l10n.clinicianLookupCnicInvalid,
              ),
              SizedBox(height: dimens.md),
              // DoB
              InkWell(
                onTap: _pickDob,
                borderRadius: BorderRadius.circular(dimens.radiusMd),
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: l10n.clinicianRegisterDob,
                    prefixIcon: const Icon(Symbols.calendar_month),
                    errorText:
                        _dob == null && state.outcome != RegisterOutcome.idle
                        ? l10n.clinicianRegisterRequired
                        : null,
                  ),
                  child: Text(
                    _dob == null ? '' : AppDateFormat.of('d MMM yyyy').format(_dob!),
                  ),
                ),
              ),
              SizedBox(height: dimens.md),
              DropdownButtonFormField<String>(
                initialValue: _gender,
                decoration: InputDecoration(
                  labelText: l10n.clinicianRegisterGender,
                ),
                items: [
                  DropdownMenuItem(
                    value: 'male',
                    child: Text(l10n.clinicianGenderMale),
                  ),
                  DropdownMenuItem(
                    value: 'female',
                    child: Text(l10n.clinicianGenderFemale),
                  ),
                  DropdownMenuItem(
                    value: 'other',
                    child: Text(l10n.clinicianGenderOther),
                  ),
                ],
                onChanged: (v) => setState(() => _gender = v),
                validator: (v) =>
                    v == null ? l10n.clinicianRegisterRequired : null,
              ),
              SizedBox(height: dimens.md),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: l10n.clinicianRegisterPhone,
                ),
                validator: (v) => PkPhone.tryParse(v ?? '') == null
                    ? l10n.clinicianRegisterPhoneInvalid
                    : null,
              ),
              SizedBox(height: dimens.md),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: l10n.clinicianRegisterEmail,
                ),
                onChanged: (_) => setState(() {}),
              ),
              SizedBox(height: dimens.sm),
              Row(
                children: [
                  Icon(Symbols.info, size: 16, color: colors.textSecondary),
                  SizedBox(width: dimens.xs),
                  Expanded(
                    child: Text(
                      hasEmail
                          ? l10n.clinicianRegisterEmailPathNote
                          : l10n.clinicianRegisterEmailNote,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: dimens.lg),
              SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed:
                      (state.submitting || _pendingSyncLocked) ? null : _submit,
                  child: state.submitting
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(l10n.clinicianRegisterTitle),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small, honest "unverified" pill on the CNIC field label (approved comp ③).
/// The CNIC is captured raw but NOT e-KYC/NADRA verified at registration, so it
/// uses the neutral `pending` token (never an error/scary hue); the text label
/// carries the meaning (not color-only).
class _UnverifiedChip extends StatelessWidget {
  const _UnverifiedChip();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    return StatusPill(
      label: l10n.clinicianRegisterUnverifiedChip,
      fg: colors.pending,
      lightTint: colors.pendingBg,
    );
  }
}
