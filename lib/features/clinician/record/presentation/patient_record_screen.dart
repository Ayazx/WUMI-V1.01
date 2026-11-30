import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/auth/active_facility_provider.dart';
import '../../../../core/l10n/app_date_format.dart';
import '../../../../core/routing/route_names.dart';
import '../../../../core/theme/app_theme_extension.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../patient/presentation/widgets/patient_photo_manager.dart';
import '../../../timeline/domain/timeline_entry.dart';
import '../../prescribe/providers/prescribe_provider.dart';
import '../../upload/providers/pending_patient_photo_provider.dart';
import '../domain/clinician_summary.dart';
import '../providers/clinician_record_provider.dart';
import 'widgets/clinician_summary_header.dart';

/// The clinician POINT-OF-CARE record (ENC-03, UI-SPEC §5) — Treatment
/// **B · Warm Depth**, the **dense** clinician tier (`md` rhythm). Reached AFTER
/// the treatment bootstrap (via GoRouter `extra` carrying the identity projection
/// + the open's correlation id) or as a deep-link (the debug jump-menu).
///
/// Renders a [ClinicianSummaryHeader] (allergies flagged highest) ABOVE the
/// REUSED, denser cross-facility timeline feed. Both come from the consent-scoped,
/// audited `api_get_clinician_summary` (…0059) — NEVER a direct cross-actor
/// `.select()`. The P2 states (loading skeleton / empty / error+Retry) are all
/// rendered; a non-consented category surfaces the quiet "Restricted — request
/// access" state inside the header (D4-13).
class PatientRecordScreen extends ConsumerWidget {
  const PatientRecordScreen({
    super.key,
    required this.patientId,
    this.correlationId,
    this.identity,
    this.encounterId,
  });

  final String patientId;

  /// The open's correlation id (from the bootstrap) — threaded so the summary
  /// read reuses the open's single audited READ (D4-10). Null on a deep-link.
  final String? correlationId;

  /// The identity projection from the bootstrap (`extra`). Null on a deep-link,
  /// where it is resolved via [clinicianIdentityProvider].
  final Map<String, dynamic>? identity;

  /// The bootstrap's in-progress encounter id (Plan 04-04) — the "Document
  /// encounter" action opens THIS encounter to document it (the UPDATE path
  /// derives the org from it, so no org needs threading). Null on a deep-link.
  final String? encounterId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final async = ref.watch(clinicianRecordProvider(patientId, correlationId));

    // Identity: the bootstrap's projection, else resolved (deep-link only) via the
    // audited api_get_patient_record — never re-fetched when it arrived with the
    // open (the `??=` only reads the provider when no identity was passed).
    Map<String, dynamic>? id = identity;
    id ??= ref.watch(clinicianIdentityProvider(patientId)).value;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.clinicianRecordTitle)),
      body: SafeArea(
        child: async.when(
          loading: () => const _RecordSkeleton(),
          error: (_, __) =>
              _RecordError(patientId: patientId, correlationId: correlationId),
          data: (summary) {
            final orgId = summary.access.activeFacility ??
                ref.watch(activeFacilityProvider)?.organizationId ??
                '';
            return _RecordBody(
              identity: id,
              summary: summary,
              patientId: patientId,
              encounterId: encounterId,
              organizationId: orgId,
              correlationId: correlationId,
            );
          },
        ),
      ),
    );
  }
}

class _RecordBody extends StatelessWidget {
  const _RecordBody({
    required this.identity,
    required this.summary,
    required this.patientId,
    required this.encounterId,
    required this.organizationId,
    required this.correlationId,
  });

  final Map<String, dynamic>? identity;
  final ClinicianSummary summary;
  final String patientId;
  final String? encounterId;
  final String organizationId;
  final String? correlationId;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        if (identity != null) ...[
          _IdentityHeader(
            identity: identity!,
            patientId: patientId,
            // A live in-progress encounter = the treatment grant is active, so the
            // provider may set/change the patient photo here (D4-09 provider source).
            canEditPhoto: encounterId != null,
          ),
          SizedBox(height: dimens.md),
        ],
        const _PostureBadge(),
        SizedBox(height: dimens.sm),
        ClinicianSummaryHeader(summary: summary),
        SizedBox(height: dimens.md),
        // Clinical action row (comp ⑤ seam) — now COMPLETE. "Document encounter"
        // (Plan 04-04) + "Order test" (Plan 04-05) + "Prescribe" (Plan 04-06,
        // doctor-only, gated by a live permission check) + "Upload file" (Plan
        // 04-07), each shown only when a live in-progress encounter is threaded (the
        // writes attach to it).
        _DocumentEncounterAction(
          patientId: patientId,
          encounterId: encounterId,
          organizationId: organizationId,
          patientName: _patientName(identity),
        ),
        if (encounterId != null) ...[
          SizedBox(height: dimens.sm),
          _OrderTestAction(encounterId: encounterId!),
          SizedBox(height: dimens.sm),
          _PrescribeAction(
            patientId: patientId,
            encounterId: encounterId!,
            correlationId: correlationId,
          ),
          SizedBox(height: dimens.sm),
          _UploadFileAction(patientId: patientId, encounterId: encounterId!),
        ],
        SizedBox(height: dimens.md),
        // The reused, denser cross-facility timeline (empty → the calm empty copy).
        Text(l10n.clinicianSummarySectionHistory,
            style: Theme.of(context).textTheme.titleMedium),
        SizedBox(height: dimens.sm),
        if (summary.timeline.isEmpty)
          _EmptyHistory()
        else
          for (final e in summary.timeline)
            Padding(
              padding: EdgeInsetsDirectional.only(bottom: dimens.xs),
              child: _TimelineRow(entry: e),
            ),
      ],
    );
  }
}

String? _patientName(Map<String, dynamic>? identity) {
  if (identity == null) return null;
  final given = (identity['given_name'] as String?) ?? '';
  final family = (identity['family_name'] as String?) ?? '';
  final name = [given, family].where((s) => s.isNotEmpty).join(' ').trim();
  return name.isEmpty ? null : name;
}

/// The "Document encounter" action (comp ⑤ action-row seam, Plan 04-04). Opens
/// the encounter documentation form for THIS patient — the bootstrap's in-progress
/// encounter when threaded (the UPDATE path derives the org), else a fresh one.
class _DocumentEncounterAction extends StatelessWidget {
  const _DocumentEncounterAction({
    required this.patientId,
    required this.encounterId,
    required this.organizationId,
    required this.patientName,
  });

  final String patientId;
  final String? encounterId;
  final String organizationId;
  final String? patientName;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: () => context.push(RouteNames.clinicianEncounterPath(
          encounterId: encounterId,
          patientId: patientId,
          organizationId: organizationId,
          patientName: patientName,
        )),
        icon: const Icon(Symbols.stethoscope),
        label: Text(l10n.recordDocumentEncounterCta),
      ),
    );
  }
}

/// The "Order test" action (Plan 04-05, LAB-01, comp ⑤ action-row seam). Opens the
/// order-tests form for the record's live in-progress encounter (the RPC derives
/// the patient/facility FROM it). Shown only when an in-progress encounter is
/// threaded — an order lives inside an encounter (D4-19 mandatory container).
class _OrderTestAction extends StatelessWidget {
  const _OrderTestAction({required this.encounterId});

  final String encounterId;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: () =>
            context.push(RouteNames.clinicianOrderTestPath(encounterId)),
        icon: const Icon(Symbols.labs),
        label: Text(l10n.recordOrderTestCta),
      ),
    );
  }
}

/// The "Prescribe" action (Plan 04-06, RX-01, comp ⑤/⑧ action-row seam). Opens the
/// e-prescribe form for the record's live in-progress encounter, threading the
/// patient (for the D4-26 allergy match) + the open's correlation id (so the
/// prescribe screen REUSES the record's already-loaded summary — no extra READ).
/// DOCTOR-ONLY: gated by the live `canPrescribeProvider` so a nurse never sees a
/// button that leads to a denied screen (the DB is still the boundary).
class _PrescribeAction extends ConsumerWidget {
  const _PrescribeAction({
    required this.patientId,
    required this.encounterId,
    required this.correlationId,
  });

  final String patientId;
  final String encounterId;
  final String? correlationId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final allowed = ref.watch(canPrescribeProvider).value ?? false;
    if (!allowed) return const SizedBox.shrink();
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: () => context.push(RouteNames.clinicianPrescribePath(
          encounterId: encounterId,
          patientId: patientId,
          correlationId: correlationId,
        )),
        icon: const Icon(Symbols.prescriptions),
        label: Text(l10n.recordPrescribeCta),
      ),
    );
  }
}

/// The "Upload file" action (Plan 04-07, FILE-01/02, comp ⑤/⑨ action-row seam).
/// Opens the file-upload surface for the record's live in-progress encounter (the
/// server derives ownership FROM it + verifies the reserved path root against the
/// patient). Shown only when an in-progress encounter is threaded — an upload lives
/// inside an encounter (D4-19 mandatory container).
class _UploadFileAction extends StatelessWidget {
  const _UploadFileAction({required this.patientId, required this.encounterId});

  final String patientId;
  final String encounterId;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: () => context.push(RouteNames.clinicianUploadFilePath(
          encounterId: encounterId,
          patientId: patientId,
        )),
        icon: const Icon(Symbols.folder_open),
        label: Text(l10n.recordUploadFileCta),
      ),
    );
  }
}

/// The compact identity header (photo + name + App ID + DoB · gender · CNIC). The
/// avatar is the D4-09 patient-photo manager — under a live treatment grant the
/// provider may set/change the patient's photo (and any register-staged photo
/// auto-uploads here, closing the Plan-02 seam). Cross-actor photo READ follows the
/// staged cross-actor-viewing plan, so it falls back to initials until then.
class _IdentityHeader extends ConsumerWidget {
  const _IdentityHeader({
    required this.identity,
    required this.patientId,
    required this.canEditPhoto,
  });

  final Map<String, dynamic> identity;
  final String patientId;
  final bool canEditPhoto;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    final given = (identity['given_name'] as String?) ?? '';
    final family = (identity['family_name'] as String?) ?? '';
    final name = [given, family].where((s) => s.isNotEmpty).join(' ').trim();
    final appId = identity['app_id'] as String?;
    final gender = identity['gender'] as String?;
    final birth = identity['birth_date'] as String?;
    final cnic = _firstIdentifier(identity, 'cnic');
    final photoPath = identity['photo_path'] as String?;
    final pending = ref.watch(pendingPatientPhotosProvider)[patientId];

    final initials = _initials(given, family);
    final meta = [
      if (birth != null) _fmtDate(birth),
      if (gender != null && gender.isNotEmpty) gender,
      if (cnic != null) cnic,
    ].join(' · ');

    return Card(
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Row(
          children: [
            PatientPhotoManager(
              patientId: patientId,
              initials: initials,
              photoPath: photoPath,
              canEdit: canEditPhoto,
              radius: 24,
              autoUploadBytes: pending,
              onPhotoSet: () => ref
                  .read(pendingPatientPhotosProvider.notifier)
                  .clear(patientId),
            ),
            SizedBox(width: dimens.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name.isEmpty ? '—' : name,
                      style: Theme.of(context).textTheme.titleMedium),
                  if (appId != null) ...[
                    SizedBox(height: dimens.xs),
                    Text(l10n.clinicianLookupAppId(appId),
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: colors.textSecondary)),
                  ],
                  if (meta.isNotEmpty) ...[
                    SizedBox(height: dimens.xs),
                    Text(meta,
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: colors.textSecondary)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _fmtDate(String iso) {
    final d = DateTime.tryParse(iso);
    return d == null ? iso : AppDateFormat.of('d MMM yyyy').format(d);
  }

  static String _initials(String g, String f) {
    final b = StringBuffer();
    if (g.isNotEmpty) b.write(g[0].toUpperCase());
    if (f.isNotEmpty) b.write(f[0].toUpperCase());
    final s = b.toString();
    return s.isEmpty ? '?' : s;
  }

  static String? _firstIdentifier(Map<String, dynamic> record, String type) {
    final ids = record['identifiers'];
    if (ids is! List) return null;
    for (final item in ids) {
      if (item is Map && item['type'] == type) return item['value'] as String?;
    }
    return null;
  }
}

/// The Private-posture chip (Wave-2 default; the Open posture lands in Plan 09).
class _PostureBadge extends StatelessWidget {
  const _PostureBadge();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        padding: EdgeInsetsDirectional.symmetric(
            horizontal: dimens.sm, vertical: dimens.xs),
        decoration: BoxDecoration(
          color: colors.accentSoft,
          borderRadius: BorderRadius.circular(dimens.radiusSm),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.lock, size: 14, color: colors.primary),
            SizedBox(width: dimens.xs),
            Text(l10n.clinicianRecordPrivateBadge,
                style: Theme.of(context)
                    .textTheme
                    .labelSmall
                    ?.copyWith(color: colors.primary, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

/// A compact timeline row (reused [TimelineEntry]) — icon by type + title + date.
class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.entry});

  final TimelineEntry entry;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final date = entry.occurredAt == null
        ? null
        : AppDateFormat.of('d MMM yyyy').format(entry.occurredAt!);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.sm),
        child: Row(
          children: [
            Container(
              padding: EdgeInsetsDirectional.all(dimens.xs),
              decoration: BoxDecoration(
                color: colors.accentSoft,
                borderRadius: BorderRadius.circular(dimens.radiusSm),
              ),
              child: Icon(_iconFor(entry.entryType),
                  size: 18, color: colors.primary),
            ),
            SizedBox(width: dimens.sm),
            Expanded(
              child: Text(
                entry.title.isEmpty ? '—' : entry.title,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            if (date != null) ...[
              SizedBox(width: dimens.sm),
              Text(date,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: colors.textSecondary)),
            ],
          ],
        ),
      ),
    );
  }

  static IconData _iconFor(TimelineEntryType type) => switch (type) {
        TimelineEntryType.encounter => Symbols.stethoscope,
        TimelineEntryType.report => Symbols.description,
        TimelineEntryType.prescription => Symbols.medication,
        TimelineEntryType.vital => Symbols.monitor_heart,
        TimelineEntryType.selfReported => Symbols.person,
        // The clinician summary feed never emits an order request; mapped for
        // exhaustiveness (the patient-fulfillable projection is patient-side only).
        TimelineEntryType.orderRequest => Symbols.science,
        // Likewise a dispense: …0108 added the medication_dispense branch to
        // api_get_my_timeline (the PATIENT's own record) only — the clinician
        // summary is a different RPC and does not emit it. Mapped for
        // exhaustiveness; surfacing fills to clinicians is the Phase-10 centre.
        TimelineEntryType.medicationDispense => Symbols.pill,
      };
}

class _EmptyHistory extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Container(
      padding: EdgeInsetsDirectional.all(dimens.md),
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(dimens.radiusMd),
      ),
      // The default `onSurface` ink, NOT `textSecondary`. This panel paints its
      // text directly on an `accentSoft` fill, and that pair measures
      // 4.34 / 4.40 / 4.25 across the three LIGHT themes — below the 4.5 floor
      // in every one, which `scripts/wcag_audit.py` had recorded as a
      // composition to avoid while this site quietly shipped it. `onSurface` on
      // the same fill measures 11.58 at worst. Dropping the `copyWith` rather
      // than naming a colour is deliberate: `bodyMedium` already resolves to
      // `onSurface`, so there is no second place for the value to drift.
      // The panel keeps its quiet TINT; only the ink changes.
      child: Text(l10n.clinicianRecordEmpty,
          style: Theme.of(context).textTheme.bodyMedium),
    );
  }
}

/// Loading: a summary + timeline skeleton (UI-SPEC §5 loading state).
class _RecordSkeleton extends StatelessWidget {
  const _RecordSkeleton();

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    Widget bar(double h, double w) => Container(
          height: h,
          width: w,
          margin: EdgeInsetsDirectional.only(bottom: dimens.sm),
          decoration: BoxDecoration(
            color: colors.border,
            borderRadius: BorderRadius.circular(dimens.radiusSm),
          ),
        );
    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        Card(
          child: Padding(
            padding: EdgeInsetsDirectional.all(dimens.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [bar(20, 160), bar(16, 220), bar(16, 200), bar(16, 180)],
            ),
          ),
        ),
        SizedBox(height: dimens.md),
        for (var i = 0; i < 3; i++)
          Card(
            margin: EdgeInsetsDirectional.only(bottom: dimens.xs),
            child: Padding(
              padding: EdgeInsetsDirectional.all(dimens.sm),
              child: bar(16, double.infinity),
            ),
          ),
      ],
    );
  }
}

/// Error: the specific load-error copy + a Retry button (UI-SPEC §5 error state).
class _RecordError extends ConsumerWidget {
  const _RecordError({required this.patientId, required this.correlationId});

  final String patientId;
  final String? correlationId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsetsDirectional.all(dimens.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.cloud_off, size: 64, color: colors.textSecondary),
            SizedBox(height: dimens.lg),
            Text(l10n.clinicianRecordLoadError,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge),
            SizedBox(height: dimens.lg),
            FilledButton.icon(
              onPressed: () => ref
                  .read(clinicianRecordProvider(patientId, correlationId).notifier)
                  .refresh(),
              icon: const Icon(Symbols.refresh),
              label: Text(l10n.clinicianRecordRetry),
            ),
          ],
        ),
      ),
    );
  }
}
