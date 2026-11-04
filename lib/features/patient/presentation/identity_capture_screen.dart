import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/identity/cnic_verification_service.dart';
import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../l10n/app_localizations.dart';
import '../../auth/presentation/widgets/auth_atoms.dart';
import '../domain/cnic_value_object.dart';
import '../providers/patient_identity_provider.dart';
import 'widgets/complete_missing_info_form.dart';

/// The typed-identifier picker segments (D2-02) — mirrors
/// `patient_identifiers.type` PLUS a "None yet" case the DB models as the
/// absence of any row (no sentinel value).
enum _IdentifierSegment { cnic, bform, passport, none }

/// The identity-capture screen (Plan 05 §A1, D2-19/D2-21/D2-02/D2-06) —
/// Treatment A · Calm Clinical, Pattern P3, the LOCKED "compact one-screen"
/// composition (02-UI-SPEC.md Locked Compositions): a flat, no-scroll-forced
/// form composing the segmented ID-type picker, the shared
/// [CompleteMissingInfoForm] (DoB+Gender paired on one row), the honest
/// e-KYC "Verification pending" chip on its own line under the CNIC field
/// (it was inside the field as a `suffixIcon` and starved the input — see
/// the comment at that call site), and a full-width "Save identity" primary CTA.
///
/// Reached from the D2-21 dismissible soft-prompt on the patient home AND
/// directly from the debug jump-menu (FND-06).
class IdentityCaptureScreen extends ConsumerStatefulWidget {
  const IdentityCaptureScreen({super.key});

  @override
  ConsumerState<IdentityCaptureScreen> createState() =>
      _IdentityCaptureScreenState();
}

class _IdentityCaptureScreenState extends ConsumerState<IdentityCaptureScreen> {
  final _formKey = GlobalKey<FormState>();
  final _cnicController = TextEditingController();
  final _bformController = TextEditingController();
  final _passportController = TextEditingController();
  final _givenNameController = TextEditingController();
  final _familyNameController = TextEditingController();
  final _cnicFocusNode = FocusNode();

  _IdentifierSegment _segment = _IdentifierSegment.cnic;
  String? _cnicError;
  CompleteMissingInfoValue _missingInfo = const CompleteMissingInfoValue();
  CnicVerificationResult _ekycResult = CnicVerificationResult.unverified;

  static const CnicVerificationService _verificationService =
      UnverifiedCnicVerificationService();

  @override
  void initState() {
    super.initState();
    _cnicFocusNode.addListener(_onCnicFocusChange);
  }

  @override
  void dispose() {
    _cnicController.dispose();
    _bformController.dispose();
    _passportController.dispose();
    _givenNameController.dispose();
    _familyNameController.dispose();
    _cnicFocusNode.removeListener(_onCnicFocusChange);
    _cnicFocusNode.dispose();
    super.dispose();
  }

  /// Display-formats the CNIC to `XXXXX-XXXXXXX-X` on blur (UI-CONVENTIONS
  /// §3.3) and, when well-formed, kicks off the honest e-KYC seam check.
  void _onCnicFocusChange() {
    if (_cnicFocusNode.hasFocus) return;
    final stripped = _cnicController.text.replaceAll(RegExp(r'\D'), '');
    if (CnicValueObject.isValidRaw(stripped)) {
      final cnic = CnicValueObject(stripped);
      setState(() {
        _cnicController.text = cnic.format();
        _cnicError = null;
      });
      _checkEkyc(cnic);
    } else if (stripped.isNotEmpty) {
      setState(() {
        _cnicError = AppLocalizations.of(context)!.identityCnicError;
      });
    }
  }

  Future<void> _checkEkyc(CnicValueObject cnic) async {
    final result = await _verificationService.verify(cnic);
    if (!mounted) return;
    setState(() => _ekycResult = result);
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context)!;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    String? identifierType;
    String? cnic;
    String? bform;
    String? passport;

    switch (_segment) {
      case _IdentifierSegment.cnic:
        final stripped = _cnicController.text.replaceAll(RegExp(r'\D'), '');
        if (!CnicValueObject.isValidRaw(stripped)) {
          setState(() => _cnicError = l10n.identityCnicError);
          return;
        }
        identifierType = 'cnic';
        cnic = stripped;
      case _IdentifierSegment.bform:
        final trimmed = _bformController.text.trim();
        if (trimmed.isEmpty) {
          // The Form's own validator (below) already surfaces the inline
          // "This field is required." error and blocks validate() from
          // returning true — this defensive return mirrors the CNIC
          // branch's own guard so an empty B-Form value can NEVER reach
          // saveIdentity(), even if a future edit accidentally removes the
          // validator (WR-01, 02-REVIEW.md).
          return;
        }
        identifierType = 'bform';
        bform = trimmed;
      case _IdentifierSegment.passport:
        final trimmed = _passportController.text.trim();
        if (trimmed.isEmpty) {
          return;
        }
        identifierType = 'passport';
        passport = trimmed;
      case _IdentifierSegment.none:
        identifierType = null; // D2-02 "None yet" — never blocks Save.
    }

    await ref
        .read(patientIdentityProvider.notifier)
        .saveIdentity(
          identifierType: identifierType,
          cnic: cnic,
          bform: bform,
          passport: passport,
          givenName: _givenNameController.text.trim(),
          familyName: _familyNameController.text.trim(),
          gender: _missingInfo.gender,
          birthDate: _missingInfo.birthDate,
          errorMessage: l10n.identitySaveError,
          cnicMatchesExistingRecordMessage: l10n.identityCnicMatchesExisting,
        );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final asyncState = ref.watch(patientIdentityProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.identityCaptureTitle)),
      body: SafeArea(
        child: asyncState.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => Center(child: Text(l10n.identitySaveError)),
          data: (state) => _buildForm(context, state),
        ),
      ),
    );
  }

  Widget _buildForm(BuildContext context, PatientIdentityState state) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return SingleChildScrollView(
      padding: EdgeInsetsDirectional.all(dimens.lg),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (state.saveSuccess)
              AuthInfoRegion(message: l10n.identitySaveSuccess, success: true),
            if (state.queuedOffline)
              AuthInfoRegion(message: l10n.identityOfflineQueued),
            // S11 — the error PLUS the way out of it.
            //
            // The UI-SPEC has always said this branch "routes toward the §A4c
            // probe", and the copy shipped promising it — "If this is you, you
            // can claim that record." — but nothing ever navigated, so the
            // fully-built claim probe had NO production entry point on either
            // rail and the promise could not be kept. Phase 2 closed this row
            // green by testing the probe's internals (masked CNIC, the audited
            // admin-review escalation) rather than whether a patient could
            // reach it (M-045: a screen no client path opens is unbuilt).
            //
            // `push`, not `go`: the probe is a detour, and a patient who
            // decides it is NOT their record must land back on this form with
            // what they typed intact. Both routes are `/patient/*`, so the
            // actor owns the prefix and nothing is redirected (M-053).
            if (state.cnicMatchesExisting) ...[
              AuthErrorRegion(message: l10n.identityCnicMatchesExisting),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => context.push(RouteNames.claimProbe),
                  child: Text(l10n.identityClaimThatRecord),
                ),
              ),
            ],
            if (state.saveError != null)
              AuthErrorRegion(message: state.saveError!),
            SizedBox(height: dimens.sm),

            // ── Identity section: segmented ID-type picker ─────────────
            Text(
              l10n.identityIdTypeLabel,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SizedBox(height: dimens.xs),
            Text(
              l10n.identityIdTypeHint,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
            ),
            SizedBox(height: dimens.sm),
            SegmentedButton<_IdentifierSegment>(
              segments: [
                ButtonSegment(
                  value: _IdentifierSegment.cnic,
                  label: Text(l10n.identityIdTypeCnic),
                ),
                ButtonSegment(
                  value: _IdentifierSegment.bform,
                  label: Text(l10n.identityIdTypeBform),
                ),
                ButtonSegment(
                  value: _IdentifierSegment.passport,
                  label: Text(l10n.identityIdTypePassport),
                ),
                ButtonSegment(
                  value: _IdentifierSegment.none,
                  label: Text(l10n.identityIdTypeNone),
                ),
              ],
              selected: {_segment},
              onSelectionChanged: (selection) =>
                  setState(() => _segment = selection.first),
            ),
            SizedBox(height: dimens.lg),

            if (_segment == _IdentifierSegment.cnic) ...[
              TextFormField(
                controller: _cnicController,
                focusNode: _cnicFocusNode,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: l10n.identityCnicLabel,
                  helperText: l10n.identityCnicHelper,
                  errorText: _cnicError,
                ),
              ),
              // THE E-KYC CHIP IS ON ITS OWN LINE, not the field's `suffixIcon`.
              // `InputDecorator` lays the suffix out with loose, full-width
              // constraints and then subtracts its NATURAL width from the input
              // — its only bound is `minWidth: kMinInteractiveDimension`, a
              // floor, never a cap. "Verification pending" measured ~156dp of a
              // 312dp field, leaving ~132dp for a formatted CNIC that needs
              // ~130dp: the digits the patient is typing scrolled out of view at
              // any text scale above 1.0 and on any device ≤360dp. The chip is
              // also NOT interactive, so it never belonged in the 48dp tappable
              // suffix slot to begin with.
              SizedBox(height: dimens.sm),
              _EkycChip(result: _ekycResult),
              SizedBox(height: dimens.xs),
              Text(
                l10n.identityEkycExplainer,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
              ),
            ] else if (_segment == _IdentifierSegment.bform) ...[
              TextFormField(
                controller: _bformController,
                decoration: InputDecoration(labelText: l10n.identityBformLabel),
                validator: (value) => (value == null || value.trim().isEmpty)
                    ? l10n.identityNameRequiredError
                    : null,
              ),
            ] else if (_segment == _IdentifierSegment.passport) ...[
              TextFormField(
                controller: _passportController,
                decoration: InputDecoration(
                  labelText: l10n.identityPassportLabel,
                ),
                validator: (value) => (value == null || value.trim().isEmpty)
                    ? l10n.identityNameRequiredError
                    : null,
              ),
            ] else ...[
              Text(
                l10n.identityNoneYetNote,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
              ),
            ],
            SizedBox(height: dimens.lg),

            // ── Demographics section: name + shared DoB/gender form ────
            // Rule 2 fix (Plan 02-08 Task 2, DF-40 E2E authoring): the
            // _givenNameController/_familyNameController fields existed and
            // were already read by _submit() (passed to api_save_patient_
            // identity's p_given_name/p_family_name), but were never
            // actually bound to a visible TextFormField — a patient could
            // never type their name, and the health-card screen (Plan 06
            // §A2) renders that same given_name/family_name as the card's
            // headline identity text, so the health card would silently
            // show a BLANK name for every patient using this screen as
            // built. Both fields are optional at this step (a patient MAY
            // complete only DoB/gender/ID here and add a name later via a
            // future profile-edit surface), mirroring the "None yet" /
            // D2-02 no-blocking-Save principle already used for the
            // identifier segment.
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _givenNameController,
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(
                      labelText: l10n.identityGivenNameLabel,
                    ),
                  ),
                ),
                SizedBox(width: dimens.md),
                Expanded(
                  child: TextFormField(
                    controller: _familyNameController,
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(
                      labelText: l10n.identityFamilyNameLabel,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: dimens.lg),
            CompleteMissingInfoForm(
              onChanged: (value) => setState(() => _missingInfo = value),
            ),
            SizedBox(height: dimens.xl),

            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: state.saving ? null : _submit,
                child: state.saving
                    ? const AuthButtonSpinner()
                    : Text(l10n.identitySaveCta),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The honest NADRA e-KYC chip (D2-06/AUTH-09) — renders "Verification
/// pending" (color + icon + text, never color-only) tucked inside the CNIC
/// field. There is NO code path that renders a "Verified" state without a
/// real NADRA-backed [CnicVerificationService] implementation
/// (ENGINEERING.md §2.1) — [CnicVerificationResult.unverified] is the only value
/// [UnverifiedCnicVerificationService] can ever return.
///
/// It renders through the SHARED [StatusPill]. It used to hand-roll one — a
/// third body-identical copy of that widget, invisible to a name-based
/// `_StatusChip` / `_PriorityChip` sweep — and the copy's missing piece was
/// load-bearing, not cosmetic: with the label in a bare `Row(mainAxisSize: .min)`
/// and no `Flexible` + ellipsis, the chip took its natural "Verification pending"
/// width no matter how little room it had. That is precisely what starved the
/// CNIC input while it lived in the field's `suffixIcon`.
class _EkycChip extends StatelessWidget {
  const _EkycChip({required this.result});

  final CnicVerificationResult result;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;

    // Only the `unverified` (pending) state exists in this phase — see the
    // class doc. A future NADRA-backed implementation would add a distinct
    // verified/failed rendering; never fabricated here. `pending` + `pendingBg`
    // are the D3-33 fg / light-tint PAIR — never a lone colour.
    final label = l10n.identityEkycChipLabel;

    return Semantics(
      label: label,
      child: StatusPill(
        label: label,
        fg: colors.pending,
        lightTint: colors.pendingBg,
        icon: Symbols.pending,
      ),
    );
  }
}
