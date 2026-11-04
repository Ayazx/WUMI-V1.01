import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/routing/route_names.dart';
import '../../../../core/theme/app_theme_extension.dart';
import '../../../../core/widgets/inline_banner.dart';
import '../../../../core/widgets/status_pill.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../patient/domain/cnic_value_object.dart';
import '../data/clinician_lookup_repository.dart' show ClinicianLookupException;
import '../domain/patient_lookup_result.dart';
import '../providers/clinician_lookup_provider.dart';

/// Patient lookup (UI-SPEC §2, ENC-01, P10). A prominent **Scan health card** CTA
/// (C Glass Sky sub-surface) + a **CNIC** fallback field (raw-13, display-formatted
/// on blur) resolve the SAME identity-only lookup; a found patient opens through the
/// non-circular treatment bootstrap after a purpose-of-use is captured (D4-10). A
/// not-found offers **Register new**. Warm-Depth result card; Calm-Clinical field.
class PatientLookupScreen extends ConsumerStatefulWidget {
  const PatientLookupScreen({super.key});

  @override
  ConsumerState<PatientLookupScreen> createState() =>
      _PatientLookupScreenState();
}

class _PatientLookupScreenState extends ConsumerState<PatientLookupScreen> {
  final _cnicController = TextEditingController();
  final _cnicFocus = FocusNode();
  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    // Format the CNIC to XXXXX-XXXXXXX-X on blur (raw-13 stays the compared form).
    _cnicFocus.addListener(() {
      if (!_cnicFocus.hasFocus) {
        final raw = CnicValueObject.parse(_cnicController.text).raw;
        if (CnicValueObject.isValidRaw(raw)) {
          _cnicController.text = CnicValueObject(raw).format();
        }
      }
    });
  }

  @override
  void dispose() {
    _cnicController.dispose();
    _cnicFocus.dispose();
    super.dispose();
  }

  Future<void> _lookupByCnic() async {
    final l10n = AppLocalizations.of(context)!;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    final raw = CnicValueObject.parse(_cnicController.text).raw;
    await ref
        .read(clinicianLookupProvider.notifier)
        .lookupByCnic(raw, errorMessage: l10n.clinicianLookupError);
  }

  Future<void> _openScan() async {
    final l10n = AppLocalizations.of(context)!;
    final token = await context.push<String>(
      RouteNames.clinicianPatientLookupScan,
    );
    if (token == null || token.isEmpty || !mounted) return;
    await ref
        .read(clinicianLookupProvider.notifier)
        .lookupByCardToken(token, errorMessage: l10n.clinicianLookupError);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final state = ref.watch(clinicianLookupProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.clinicianLookupTitle)),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsetsDirectional.all(dimens.md),
          children: [
            // ── Scan CTA (primary) ─────────────────────────────────────────
            _ScanCta(onTap: _openScan),
            SizedBox(height: dimens.lg),
            Row(
              children: [
                Expanded(child: Divider(color: colors.border)),
                Padding(
                  padding: EdgeInsetsDirectional.symmetric(
                    horizontal: dimens.md,
                  ),
                  child: Text(
                    l10n.clinicianLookupOr,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                Expanded(child: Divider(color: colors.border)),
              ],
            ),
            SizedBox(height: dimens.lg),
            // ── CNIC fallback field (Calm Clinical) ────────────────────────
            Form(
              key: _formKey,
              child: TextFormField(
                controller: _cnicController,
                focusNode: _cnicFocus,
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
                onFieldSubmitted: (_) => _lookupByCnic(),
              ),
            ),
            SizedBox(height: dimens.md),
            // Scan is the primary hero; the CNIC fallback submits via a
            // secondary (outlined) button so there's a single filled primary.
            SizedBox(
              height: 52,
              child: OutlinedButton.icon(
                onPressed: state.status == LookupStatus.loading
                    ? null
                    : _lookupByCnic,
                icon: const Icon(Symbols.search),
                label: Text(l10n.clinicianLookupLookUp),
              ),
            ),
            SizedBox(height: dimens.sm),
            // Always-visible register-new link (approved comp ②), not only in
            // the not-found state.
            Center(
              child: TextButton(
                onPressed: () =>
                    context.push(RouteNames.clinicianRegisterPatient),
                child: Text(l10n.clinicianLookupRegisterPrompt),
              ),
            ),
            SizedBox(height: dimens.md),
            // ── Result / states ────────────────────────────────────────────
            _LookupResultArea(state: state),
          ],
        ),
      ),
    );
  }
}

/// The prominent scan action (accent-tinted card — the primary lookup entry).
class _ScanCta extends StatelessWidget {
  const _ScanCta({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    // Approved comp ②: the scan-hero CTA is the bold filled-`primary` card
    // (white-on-teal light / dark-text-on-cyan dark via `onPrimary`), with the
    // QR glyph in a translucent tile — NOT a soft accent card.
    final onPrimary = Theme.of(context).colorScheme.onPrimary;

    return Material(
      color: colors.primary,
      borderRadius: BorderRadius.circular(dimens.radiusMd),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        child: Padding(
          padding: EdgeInsetsDirectional.all(dimens.md),
          child: Row(
            children: [
              Container(
                padding: EdgeInsetsDirectional.all(dimens.sm),
                decoration: BoxDecoration(
                  color: onPrimary.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(dimens.radiusSm),
                ),
                child: Icon(
                  Symbols.qr_code_scanner,
                  size: 28,
                  color: onPrimary,
                ),
              ),
              SizedBox(width: dimens.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.clinicianLookupScanCta,
                      style: Theme.of(
                        context,
                      ).textTheme.titleMedium?.copyWith(color: onPrimary),
                    ),
                    SizedBox(height: dimens.xs),
                    Text(
                      l10n.clinicianLookupScanSubtitle,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: onPrimary.withValues(alpha: 0.9),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Renders the P2 canonical states of the lookup result (idle / loading / found /
/// not-found / error).
class _LookupResultArea extends ConsumerWidget {
  const _LookupResultArea({required this.state});

  final ClinicianLookupState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;

    switch (state.status) {
      case LookupStatus.idle:
        return const SizedBox.shrink();
      case LookupStatus.loading:
        return const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        );
      case LookupStatus.found:
        return LookupResultCard(result: state.result!);
      case LookupStatus.notFound:
        return _StateCard(
          icon: Symbols.person_search,
          title: l10n.clinicianLookupNotFoundTitle,
          body: l10n.clinicianLookupNotFoundBody,
          action: FilledButton.icon(
            onPressed: () => context.push(RouteNames.clinicianRegisterPatient),
            icon: const Icon(Symbols.person_add),
            label: Text(l10n.clinicianLookupRegisterNew),
          ),
        );
      case LookupStatus.error:
        return _StateCard(
          icon: Symbols.error,
          iconColor: colors.labCritical,
          title: l10n.clinicianLookupError,
          body: state.errorMessage ?? '',
          action: OutlinedButton.icon(
            onPressed: () => ref.read(clinicianLookupProvider.notifier).reset(),
            icon: const Icon(Symbols.refresh),
            label: Text(l10n.clinicianRetry),
          ),
        );
    }
  }
}

/// The Warm-Depth lookup-result card: honest initials avatar + name + age/sex +
/// App ID + a claim-state chip + the open CTA.
class LookupResultCard extends ConsumerWidget {
  const LookupResultCard({super.key, required this.result});

  final PatientLookupResult result;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final active = result.isAlreadyActive;

    return Card(
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: colors.accentSoft,
                  child: Text(
                    result.initials,
                    style: Theme.of(
                      context,
                    ).textTheme.titleMedium?.copyWith(color: colors.primary),
                  ),
                ),
                SizedBox(width: dimens.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        result.displayName,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      SizedBox(height: dimens.xs),
                      Text(
                        _metaLine(context, l10n),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: dimens.md),
            _ClaimStateChip(active: active),
            SizedBox(height: dimens.md),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton.icon(
                onPressed: () => showTreatmentOpenSheet(context, ref, result),
                icon: Icon(active ? Symbols.folder_open : Symbols.play_arrow),
                label: Text(
                  active
                      ? l10n.clinicianLookupOpenExisting
                      : l10n.clinicianLookupStartEncounter,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _metaLine(BuildContext context, AppLocalizations l10n) {
    final parts = <String>[];
    final age = _ageFrom(result.birthDate);
    if (age != null) parts.add('$age');
    if (result.gender != null && result.gender!.isNotEmpty)
      parts.add(result.gender!);
    if (result.appId != null)
      parts.add(l10n.clinicianLookupAppId(result.appId!));
    return parts.join(' · ');
  }
}

int? _ageFrom(DateTime? dob) {
  if (dob == null) return null;
  final now = DateTime.now();
  var age = now.year - dob.year;
  if (now.month < dob.month || (now.month == dob.month && now.day < dob.day))
    age--;
  return age < 0 ? null : age;
}

class _ClaimStateChip extends StatelessWidget {
  const _ClaimStateChip({required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;

    // DF-71 / "a reusable widget must be ONE shared widget": this used to
    // hand-roll the Container + Row pill itself — importing `statusTintBg` from
    // status_pill.dart while stopping one symbol short of the widget beside it —
    // and had drifted from the shared pill on icon size (16 vs 14), typography
    // (labelMedium/w500 vs labelSmall/w600) and vertical padding (xs vs xs/2), so
    // two status surfaces in the same clinician flow did not match. Delegating
    // also puts the mode-adaptive tint (opaque D3-33 light tint / faint dark
    // wash) in one audited place. Pass the fg + its MATCHING light tint as a pair.
    return StatusPill(
      label: active
          ? l10n.clinicianLookupChipActive
          : l10n.clinicianLookupChipUnclaimed,
      fg: active ? colors.primary : colors.pending,
      lightTint: active ? colors.accentSoft : colors.pendingBg,
      icon: active ? Symbols.verified_user : Symbols.hourglass_empty,
    );
  }
}

class _StateCard extends StatelessWidget {
  const _StateCard({
    required this.icon,
    required this.title,
    required this.body,
    required this.action,
    this.iconColor,
  });

  final IconData icon;
  final Color? iconColor;
  final String title;
  final String body;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Card(
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.lg),
        child: Column(
          children: [
            Icon(icon, size: 48, color: iconColor ?? colors.textSecondary),
            SizedBox(height: dimens.md),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SizedBox(height: dimens.sm),
            Text(
              body,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
            ),
            SizedBox(height: dimens.md),
            action,
          ],
        ),
      ),
    );
  }
}

/// Shared purpose-of-use → OPEN bottom sheet (used by the lookup AND scan
/// surfaces). Captures the purpose-of-use (D4-10) BEFORE calling
/// api_start_treatment_encounter, then navigates to the opened record (rendered
/// from the bootstrap's returned record — one correlated READ).
Future<void> showTreatmentOpenSheet(
  BuildContext context,
  WidgetRef ref,
  PatientLookupResult result,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => _PurposeSheet(result: result),
  );
}

class _PurposeSheet extends ConsumerStatefulWidget {
  const _PurposeSheet({required this.result});

  final PatientLookupResult result;

  @override
  ConsumerState<_PurposeSheet> createState() => _PurposeSheetState();
}

class _PurposeSheetState extends ConsumerState<_PurposeSheet> {
  String _purpose = 'treatment';

  /// The server's REFUSAL of an open, said IN the sheet (the DF-137 pattern).
  ///
  /// Only SUCCESS pops this sheet — a `ClinicianLookupException` leaves it
  /// standing — so a SnackBar rendered into the Scaffold BENEATH the modal and
  /// the clinician saw nothing at all. The shared banner rather than a bare Text:
  /// its contrast is already measured AA in both modes across all three themes
  /// and it is a liveRegion, so the refusal is ANNOUNCED as well as shown.
  String? _refusal;

  Future<void> _open() async {
    final l10n = AppLocalizations.of(context)!;
    final navigator = Navigator.of(context);
    // Any previous refusal belongs to the previous attempt — cleared as this one
    // starts, so a stale banner can never sit above a spinner describing a
    // request that is no longer running.
    setState(() => _refusal = null);
    try {
      final open = await ref
          .read(clinicianLookupProvider.notifier)
          .open(
            patientId: widget.result.patientId!,
            purpose: _purpose,
            errorMessage: l10n.clinicianOpenFailed,
          );
      if (!mounted) return;
      navigator.pop(); // close the sheet
      // Thread BOTH the identity projection AND the open's correlation id so the
      // point-of-care summary read reuses the open's single audited READ (D4-10).
      context.go(
        RouteNames.clinicianPatientRecordPath(widget.result.patientId!),
        extra: <String, dynamic>{
          'record': open.record,
          'correlation_id': open.correlationId,
          // Thread the bootstrap's in-progress encounter so the record's "Document
          // encounter" action documents THAT encounter (Plan 04-04, ENC-02).
          'encounter_id': open.encounterId,
        },
      );
    } on ClinicianLookupException catch (e) {
      if (!mounted) return;
      // The sheet is STILL standing — only success pops it — so the refusal is
      // said in the sheet, directly above the button that caused it (DF-137).
      _refuse(e.message);
    }
  }

  /// DF-137. Say why the open was refused, IN the sheet.
  ///
  /// The notifier already clears its own `submitting` flag on the error path, so
  /// this only has to make the message visible where the clinician is looking.
  void _refuse(String message) => setState(() => _refusal = message);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final submitting = ref.watch(clinicianLookupProvider).submitting;

    final purposes = <(String, String)>[
      ('treatment', l10n.clinicianPurposeTreatment),
      ('emergency', l10n.clinicianPurposeEmergency),
      ('administrative', l10n.clinicianPurposeAdministrative),
    ];

    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: dimens.md,
        end: dimens.md,
        bottom: MediaQuery.of(context).viewInsets.bottom + dimens.lg,
        top: dimens.sm,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.clinicianPurposeTitle,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: dimens.md),
          Wrap(
            spacing: dimens.sm,
            children: [
              for (final (value, label) in purposes)
                ChoiceChip(
                  label: Text(label),
                  selected: _purpose == value,
                  onSelected: (_) => setState(() => _purpose = value),
                ),
            ],
          ),
          // DF-137. The refusal is said HERE, directly above the button that
          // caused it, because this sheet stays open on every refusal and a
          // SnackBar goes behind it.
          if (_refusal != null) ...[
            SizedBox(height: dimens.md),
            InlineBanner(message: _refusal!, isError: true),
          ],
          SizedBox(height: dimens.lg),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton(
              onPressed: submitting ? null : _open,
              child: submitting
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l10n.clinicianPurposeContinue),
            ),
          ),
        ],
      ),
    );
  }
}
