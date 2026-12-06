import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/l10n/app_date_format.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../../auth/presentation/widgets/auth_atoms.dart';
import '../../patient/domain/cnic_value_object.dart';
import '../providers/profile_provider.dart';
import 'email_phone_change_sheet.dart';

/// The **tiered profile-edit** screen (UI-SPEC §7 — Treatment **A · Calm
/// Clinical**, PAT-02 / D3-13). Four tiers, honestly enforced:
///  1. **FREE** — emergency contact (name + phone; normalized/validated) saves
///     directly (online → self-UPDATE of `fhir_extensions`; offline → outbox).
///  2. **OTP-verified** — email / phone open the [EmailPhoneChangeSheet] (GoTrue
///     `updateUser` verify old + new).
///  3. **READ-ONLY / document-verified-deferred (DF-47 / Phase 8)** — name / DoB
///     / gender / address / blood group render read-only with a `lock` hint + the
///     verbatim "Changing this needs document verification — coming in a later
///     update." line. NO change flow (an honest deferral, not a fake edit).
///  4. **NEVER editable** — CNIC, shown formatted `XXXXX-XXXXXXX-X`, read-only,
///     with a call/request note.
class ProfileEditScreen extends ConsumerWidget {
  const ProfileEditScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final asyncState = ref.watch(profileProvider);

    // One-shot feedback (saved / queued-offline) for the FREE emergency-contact save.
    ref.listen(profileProvider, (prev, next) {
      final state = next.value;
      if (state == null) return;
      if (state.queuedOffline) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(l10n.profileEditQueuedOffline)));
      } else if (state.saved) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(l10n.profileEditSaved)));
      }
    });

    return Scaffold(
      appBar: AppBar(title: Text(l10n.profileEditTitle)),
      body: SafeArea(
        // hasValue → hasError → loading dispatch (the robust P2-state pattern for
        // a static skeleton, mirrors access_history_screen.dart).
        child: asyncState.hasValue
            ? _ProfileEditBody(state: asyncState.requireValue)
            : asyncState.hasError
                ? _ProfileEditError(l10n: l10n, ref: ref)
                : const Center(child: CircularProgressIndicator()),
      ),
    );
  }
}

class _ProfileEditError extends StatelessWidget {
  const _ProfileEditError({required this.l10n, required this.ref});

  final AppLocalizations l10n;
  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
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
            Text(
              l10n.profileEditLoadError,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            SizedBox(height: dimens.lg),
            FilledButton.icon(
              onPressed: () => ref.invalidate(profileProvider),
              icon: const Icon(Symbols.refresh),
              label: Text(l10n.profileEditRetry),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileEditBody extends ConsumerStatefulWidget {
  const _ProfileEditBody({required this.state});

  final ProfileState state;

  @override
  ConsumerState<_ProfileEditBody> createState() => _ProfileEditBodyState();
}

class _ProfileEditBodyState extends ConsumerState<_ProfileEditBody> {
  late final TextEditingController _ecNameCtrl;
  late final TextEditingController _ecPhoneCtrl;
  String? _ecNameError;
  String? _ecPhoneError;

  @override
  void initState() {
    super.initState();
    _ecNameCtrl =
        TextEditingController(text: widget.state.profile.emergencyContactName ?? '');
    _ecPhoneCtrl =
        TextEditingController(text: widget.state.profile.emergencyContactPhone ?? '');
  }

  @override
  void dispose() {
    _ecNameCtrl.dispose();
    _ecPhoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveEmergencyContact() async {
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _ecNameError = null;
      _ecPhoneError = null;
    });

    final name = _ecNameCtrl.text.trim();
    final phone = _ecPhoneCtrl.text.trim();
    // If a phone is provided it must be a valid PK mobile; a name-only or empty
    // contact is allowed (a partial emergency contact is better than none).
    var valid = true;
    if (phone.isNotEmpty && !_isValidPkPhone(phone)) {
      setState(() => _ecPhoneError = l10n.profileEditPhoneInvalid);
      valid = false;
    }
    if (name.isEmpty && phone.isNotEmpty) {
      setState(() => _ecNameError = l10n.profileEditEcNameRequired);
      valid = false;
    }
    if (!valid) return;

    await ref.read(profileProvider.notifier).saveEmergencyContact(
          name: name,
          phone: phone,
          errorMessage: l10n.profileEditSaveError,
        );

    if (!mounted) return;
    final err = ref.read(profileProvider).value?.actionError;
    if (err != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(err)));
    }
  }

  bool _isValidPkPhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    return digits.length == 11 && digits.startsWith('03');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final profile = widget.state.profile;
    final busy = widget.state.submitting;

    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.lg),
      children: [
        // ── Tier 1: FREE — emergency contact ─────────────────────────────────
        _SectionHeader(label: l10n.profileEditEmergencyContact),
        SizedBox(height: dimens.sm),
        Text(
          l10n.profileEditEmergencyContactHelp,
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: context.wumiColors.textSecondary),
        ),
        SizedBox(height: dimens.md),
        TextField(
          controller: _ecNameCtrl,
          enabled: !busy,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            labelText: l10n.profileEditEcNameLabel,
            prefixIcon: const Icon(Symbols.contact_emergency),
            errorText: _ecNameError,
            errorMaxLines: 3,
          ),
        ),
        SizedBox(height: dimens.md),
        TextField(
          controller: _ecPhoneCtrl,
          enabled: !busy,
          keyboardType: TextInputType.phone,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9-]')),
            LengthLimitingTextInputFormatter(12),
          ],
          decoration: InputDecoration(
            labelText: l10n.profileEditEcPhoneLabel,
            hintText: '03XX-XXXXXXX',
            prefixIcon: const Icon(Symbols.phone),
            errorText: _ecPhoneError,
            errorMaxLines: 3,
          ),
        ),
        SizedBox(height: dimens.lg),
        ElevatedButton(
          onPressed: busy ? null : _saveEmergencyContact,
          child: busy
              ? const AuthButtonSpinner()
              : Text(l10n.profileEditSaveChanges),
        ),
        SizedBox(height: dimens.xl),

        // ── Tier 2: OTP-verified — email / phone ─────────────────────────────
        _SectionHeader(label: l10n.profileEditContactMethods),
        SizedBox(height: dimens.md),
        _ChangeableRow(
          icon: Symbols.mail,
          label: l10n.profileEditEmailLabel,
          value: profile.email ?? l10n.profileEditNotSet,
          onChange: () => EmailPhoneChangeSheet.show(
            context,
            kind: IdentityChangeKind.email,
            currentValue: profile.email,
          ),
        ),
        SizedBox(height: dimens.md),
        _ChangeableRow(
          icon: Symbols.phone_iphone,
          label: l10n.profileEditPhoneLabel,
          value: ref.watch(profileRepositoryProvider).accountPhone ?? l10n.profileEditNotSet,
          onChange: () => EmailPhoneChangeSheet.show(
            context,
            kind: IdentityChangeKind.phone,
            currentValue: ref.read(profileRepositoryProvider).accountPhone,
          ),
        ),
        SizedBox(height: dimens.xl),

        // ── Tier 3: READ-ONLY / document-verified-deferred (DF-47) ───────────
        _SectionHeader(label: l10n.profileEditVerifiedDetails),
        SizedBox(height: dimens.md),
        _DeferredRow(
          icon: Symbols.badge,
          label: l10n.profileEditNameLabel,
          value: profile.displayName.isEmpty
              ? l10n.profileEditNotSet
              : profile.displayName,
        ),
        _DeferredRow(
          icon: Symbols.cake,
          label: l10n.profileEditDobLabel,
          value: profile.birthDate == null
              ? l10n.profileEditNotSet
              : AppDateFormat.of('d MMM yyyy').format(profile.birthDate!),
        ),
        _DeferredRow(
          icon: Symbols.wc,
          label: l10n.profileEditGenderLabel,
          value: (profile.gender == null || profile.gender!.isEmpty)
              ? l10n.profileEditNotSet
              : profile.gender!,
        ),
        _DeferredRow(
          icon: Symbols.home,
          label: l10n.profileEditAddressLabel,
          value: l10n.profileEditNotSet,
        ),
        _DeferredRow(
          icon: Symbols.bloodtype,
          label: l10n.profileEditBloodGroupLabel,
          value: l10n.profileEditNotSet,
          isLast: true,
        ),
        SizedBox(height: dimens.xl),

        // ── Tier 4: NEVER editable — CNIC ────────────────────────────────────
        _SectionHeader(label: l10n.profileEditIdentityDocument),
        SizedBox(height: dimens.md),
        _CnicRow(cnic: profile.cnic),
      ],
    );
  }
}

/// A section header (`titleMedium`, UI-SPEC typography).
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(label, style: Theme.of(context).textTheme.titleMedium);
  }
}

/// An OTP-verified row (email/phone): the current value + a "Change" affordance
/// that opens the [EmailPhoneChangeSheet].
///
/// **The value WRAPS; it is never truncated.** A Row serves its non-flex
/// children their intrinsic width FIRST and gives the `Expanded` only what is
/// left, so the ~73dp "Change" button leaves the value ~167dp at 360dp while an
/// address like `dev.patient@wumihealth.test` needs ~200dp at `bodyLarge`. With
/// `maxLines: 1` + ellipsis that rendered CUT OFF on the very screen where the
/// user confirms WHICH address they are about to change — and tapping through
/// does not recover it, because [EmailPhoneChangeSheet] shows the current value
/// MASKED.
///
/// The fix is to drop the truncation, not the label. Once the value may wrap to
/// a second line the button's width costs nothing (the row has free vertical
/// room), so the affordance stays a LABELLED "Change" button. An earlier pass
/// demoted it to an icon-only control, which fixed the same defect but paid for
/// it in discoverability — an unlabelled pencil beside an email row is a
/// guessing game, and the UI-SPEC §7 row names the affordance "Change".
/// Bound the action only when bounding it is what the content actually needs.
class _ChangeableRow extends StatelessWidget {
  const _ChangeableRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.onChange,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    return Container(
      padding: EdgeInsetsDirectional.all(dimens.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(dimens.radiusMd),
      ),
      child: Row(
        children: [
          Icon(icon, color: colors.primary),
          SizedBox(width: dimens.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: theme.textTheme.bodySmall
                    ?.copyWith(color: colors.textSecondary)),
                SizedBox(height: dimens.xs),
                // No maxLines/ellipsis: an email address is identity content —
                // it wraps onto a second line (the Container has free vertical
                // room) rather than being cut off.
                Text(value, style: theme.textTheme.bodyLarge),
              ],
            ),
          ),
          TextButton(
            onPressed: onChange,
            child: Text(AppLocalizations.of(context)!.profileEditChange),
          ),
        ],
      ),
    );
  }
}

/// A READ-ONLY document-verified-deferred row (DF-47 / Phase 8): the value + a
/// `lock` hint + the verbatim deferred-verification line. NO editable control.
class _DeferredRow extends StatelessWidget {
  const _DeferredRow({
    required this.icon,
    required this.label,
    required this.value,
    this.isLast = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: isLast ? 0 : dimens.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: colors.textSecondary, size: 22),
              SizedBox(width: dimens.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label, style: theme.textTheme.bodySmall
                        ?.copyWith(color: colors.textSecondary)),
                    SizedBox(height: dimens.xs),
                    Text(value, style: theme.textTheme.bodyLarge),
                  ],
                ),
              ),
              Icon(Symbols.lock, color: colors.textSecondary, size: 18),
            ],
          ),
          SizedBox(height: dimens.xs),
          Padding(
            // Align the hint under the value column (past the leading icon).
            padding: EdgeInsetsDirectional.only(start: dimens.xl + dimens.xs),
            child: Text(
              AppLocalizations.of(context)!.profileEditDeferredVerification,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

/// The NEVER-editable CNIC row: formatted `XXXXX-XXXXXXX-X`, read-only, with the
/// call/request note. No edit path exists.
class _CnicRow extends StatelessWidget {
  const _CnicRow({required this.cnic});

  final String? cnic;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);

    // Format the raw 13-digit CNIC for DISPLAY only (reuse the CNIC formatter);
    // fall back to "not set" if the identity read carried no CNIC.
    String display = l10n.profileEditNotSet;
    final raw = cnic;
    if (raw != null && CnicValueObject.isValidRaw(raw)) {
      display = CnicValueObject(raw).format();
    }

    return Container(
      padding: EdgeInsetsDirectional.all(dimens.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(dimens.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Symbols.badge, color: colors.textSecondary),
              SizedBox(width: dimens.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(l10n.profileEditCnicLabel,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: colors.textSecondary)),
                    SizedBox(height: dimens.xs),
                    Text(display, style: theme.textTheme.bodyLarge),
                  ],
                ),
              ),
              Icon(Symbols.lock, color: colors.textSecondary, size: 18),
            ],
          ),
          SizedBox(height: dimens.sm),
          Text(
            l10n.profileEditCnicNote,
            style:
                theme.textTheme.bodySmall?.copyWith(color: colors.textSecondary),
          ),
        ],
      ),
    );
  }
}
