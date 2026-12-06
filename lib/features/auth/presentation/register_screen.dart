import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/specialty_multi_select.dart';
import '../../../core/widgets/wumi_logo.dart';
import '../../../l10n/app_localizations.dart';
import '../data/auth_repository.dart'
    show EmailAlreadyRegisteredException, RegistrationCodeRejectedException;
import '../data/registration_code_repository.dart';
import '../domain/password_policy.dart';
import '../providers/auth_actions_provider.dart';
import 'widgets/auth_atoms.dart';
import 'widgets/consent_checkbox.dart';
import 'widgets/password_requirements_checklist.dart';
import 'widgets/password_strength_indicator.dart';

/// The roles a user may self-select at registration (D-25 refinement — founder
/// 2026-06-23). The role is a request/claim only; authority stays server-side
/// (verified against the code, or approved by an admin). **Super Admin is
/// deliberately omitted** (invite/bootstrap only). 'other' requires a written
/// explanation the admin reviews.
const List<String> kSelectableSignupRoles = <String>[
  'patient',
  'doctor',
  kSoloDoctorChoice,
  kSoloDentistChoice,
  'nurse',
  'lab_technician',
  'lab_admin',
  'pharmacist',
  'clinic_admin',
  'hospital_admin',
  'other',
];

/// Wave 13 (T3/T7): a doctor or dentist opening their own practice. Both request
/// the `doctor` role with `role_request_reason = 'solo_practice:<type>'`, no
/// registration code and no specialties at sign-up; the PMDC credential flow
/// (`/practice/setup`) collects those after email verification.
const String kSoloDoctorChoice = 'solo_doctor';
const String kSoloDentistChoice = 'solo_dentist';

/// The staff roles (everything except patient + other) — these show the
/// "Do you have a registration code?" question.
const Set<String> _staffSignupRoles = <String>{
  'doctor',
  'nurse',
  'lab_technician',
  'lab_admin',
  'pharmacist',
  'clinic_admin',
  'hospital_admin',
};

String _roleLabel(AppLocalizations l, String role) {
  switch (role) {
    case 'patient':
      return l.roleLabPatient;
    case 'doctor':
      return l.roleLabDoctor;
    case 'nurse':
      return l.roleLabNurse;
    case 'lab_technician':
      return l.roleLabLabTechnician;
    case 'lab_admin':
      return l.roleLabLabAdmin;
    case 'pharmacist':
      return l.roleLabPharmacist;
    case 'clinic_admin':
      return l.roleLabClinicAdmin;
    case 'hospital_admin':
      return l.roleLabHospitalAdmin;
    case kSoloDoctorChoice:
      return l.w13RegDoctorSolo;
    case kSoloDentistChoice:
      return l.w13RegDentistSolo;
    case 'other':
      return l.authRoleOther;
    default:
      return role;
  }
}

/// Registration screen (UI-SPEC 1.3 — Treatment A · Calm Clinical).
///
/// ROLE-FIRST (D-25 refinement, founder 2026-06-23): the user first picks a role.
///   • Patient → email + password only.
///   • A staff role → "Do you have a registration code?" — Yes reveals the code
///     field (server-verified against the code's email-binding + role, D-26); No
///     makes it a pending request an admin approves.
///   • Other → a mandatory explanation; also a pending request.
/// On success → verify-email (1.4); the router then routes by activation status
/// (active → role shell; pending → awaiting-approval).
///
/// DF-29 (founder decision): an already-registered email is surfaced as
/// "This email is already registered. Log in instead." (a deliberate departure
/// from D-45 enumeration-safety for the sign-up path only).
class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();
  final _codeRepo = const RegistrationCodeRepository();

  String? _selectedRole;
  // For staff roles: default to "I have a code" (the primary facility-staff path).
  bool _hasCode = true;
  bool _obscure = true;
  bool _consent = false;
  String? _errorText;
  bool _emailExists = false;

  // D7-10: specialty is a MANDATORY, MULTI-VALUED doctor attribute, captured
  // here at onboarding. The selection travels as signup metadata (a CLAIM, like
  // the requested role) because at sign-up there is no session and no
  // practitioners row to attach it to; the approving admin commits it.
  List<String> _specialtyCodes = const <String>[];
  String? _primarySpecialty;
  String? _specialtyError;

  bool get _isStaff =>
      _selectedRole != null && _staffSignupRoles.contains(_selectedRole);
  bool get _isOther => _selectedRole == 'other';
  bool get _isDoctor => _selectedRole == 'doctor';
  bool get _isSolo =>
      _selectedRole == kSoloDoctorChoice || _selectedRole == kSoloDentistChoice;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    _codeCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _errorText = null;
      _emailExists = false;
    });
    final l10n = AppLocalizations.of(context)!;

    if (!_formKey.currentState!.validate()) return;
    if (_selectedRole == null) {
      setState(() => _errorText = l10n.authRoleSelectRequired);
      return;
    }
    if (!_consent) {
      setState(() => _errorText = l10n.authConsentRequired);
      return;
    }
    // D7-10: "none" is not a valid answer for a doctor. The server refuses an
    // empty set too (`specialties_required`); this is the local half so the
    // applicant is told before a round trip.
    if (_isDoctor && _specialtyCodes.isEmpty) {
      setState(() => _specialtyError = l10n.specialtyRequired);
      return;
    }

    final role = _isSolo ? 'doctor' : _selectedRole!;
    // A code is sent only on the staff + "Yes, I have a code" path.
    final code = (_isStaff && _hasCode) ? _codeCtrl.text.trim() : null;
    // The explanation is sent only on the "Other" path; a solo applicant's
    // reason names the practice type the credential flow will ask about.
    final reason = _isOther
        ? _reasonCtrl.text.trim()
        : _isSolo
            ? 'solo_practice:${_selectedRole == kSoloDentistChoice ? 'dental' : 'medical'}'
            : null;

    await ref.read(authActionsProvider.notifier).signUp(
          email: _emailCtrl.text.trim(),
          password: _passwordCtrl.text,
          requestedRole: role,
          registrationCode: code,
          roleRequestReason: reason,
          // Sent only on the doctor path — specialty is a doctor attribute.
          requestedSpecialties: _isDoctor ? _specialtyCodes : null,
        );

    if (!mounted) return;
    final state = ref.read(authActionsProvider);
    if (state.hasError) {
      final err = state.error;
      setState(() {
        if (err is EmailAlreadyRegisteredException) {
          // DF-29: reveal email-exists on sign-up + offer "Log in instead".
          _emailExists = true;
          _errorText = l10n.authEmailAlreadyRegistered;
        } else if (err is RegistrationCodeRejectedException) {
          // The SERVER definitively rejected the code (unknown/expired/used, or
          // wrong email/role). Only a genuine rejection lands here — transient
          // 5xx, network drops, and 429 rate-limits fall through to the generic
          // retry copy below, so they no longer masquerade as "expired/already
          // used" (DF-29 fix, 2026-06-24).
          _errorText = l10n.authCodeRejected;
        } else {
          _errorText = l10n.authSignupFailedGeneric;
        }
      });
      return;
    }

    // Success → verify-email (1.4). With confirmation on there is no session yet,
    // so the router holds here; after verify it routes by activation status.
    context.go(
      '${RouteNames.verifyEmail}?email=${Uri.encodeComponent(_emailCtrl.text.trim())}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final busy = ref.watch(authActionsProvider).isLoading;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.authCreateAccountTitle)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsetsDirectional.all(dimens.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: WumiLogo(height: 56),
                    ),
                    SizedBox(height: dimens.lg),
                    // ── Role-first selector (≥48dp; required) ──────────────
                    DropdownButtonFormField<String>(
                      initialValue: _selectedRole,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: l10n.authRoleSelectLabel,
                        prefixIcon: const Icon(Icons.badge_outlined),
                      ),
                      hint: Text(l10n.authRoleSelectHint),
                      items: [
                        for (final r in kSelectableSignupRoles)
                          DropdownMenuItem(
                            value: r,
                            child: Text(_roleLabel(l10n, r)),
                          ),
                      ],
                      onChanged: busy
                          ? null
                          : (v) => setState(() {
                                _selectedRole = v;
                                _hasCode = true; // reset for the new role
                                // Specialty belongs to the doctor role only —
                                // clear it so switching away can never submit a
                                // stale selection the server would reject.
                                _specialtyCodes = const <String>[];
                                _primarySpecialty = null;
                                _specialtyError = null;
                              }),
                      validator: (v) =>
                          v == null ? l10n.authRoleSelectRequired : null,
                    ),
                    // ── Staff: do you have a code? ─────────────────────────
                    if (_isStaff) ...[
                      SizedBox(height: dimens.md),
                      Text(
                        l10n.authHaveCodeQuestion,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      SizedBox(height: dimens.sm),
                      SegmentedButton<bool>(
                        segments: [
                          ButtonSegment(
                            value: true,
                            label: Text(l10n.authHaveCodeYes),
                          ),
                          ButtonSegment(
                            value: false,
                            label: Text(l10n.authHaveCodeNo),
                          ),
                        ],
                        selected: {_hasCode},
                        onSelectionChanged: busy
                            ? null
                            : (s) => setState(() => _hasCode = s.first),
                      ),
                      if (_hasCode) ...[
                        SizedBox(height: dimens.md),
                        TextFormField(
                          controller: _codeCtrl,
                          textCapitalization: TextCapitalization.characters,
                          textInputAction: TextInputAction.next,
                          decoration: InputDecoration(
                            labelText: l10n.authStaffCodeField,
                            helperText: l10n.authStaffCodeHelperShort,
                            prefixIcon: const Icon(Icons.vpn_key_outlined),
                          ),
                          validator: (v) =>
                              _codeRepo.validateCodeFormat(v ?? '')
                                  ? null
                                  : l10n.authCodeFormatInvalid,
                        ),
                      ] else ...[
                        SizedBox(height: dimens.md),
                        AuthInfoRegion(
                          message: l10n.authStaffRequestNote,
                          icon: Icons.schedule,
                        ),
                      ],
                    ],
                    // ── Solo doctor/dentist: what happens after sign-up ────
                    if (_isSolo) ...[
                      SizedBox(height: dimens.md),
                      AuthInfoRegion(
                        message: l10n.w13RegSoloNote,
                        icon: Icons.verified_user_outlined,
                      ),
                    ],
                    // ── Doctor: mandatory, multi-valued specialty (D7-10) ──
                    // A field addition to this already-approved composition: it
                    // reads its tokens through the theme extension, keeps its
                    // label permanently visible, and reuses the ONE shared
                    // SpecialtyMultiSelect the admin approval card also uses.
                    if (_isDoctor) ...[
                      SizedBox(height: dimens.md),
                      SpecialtyMultiSelect(
                        selected: _specialtyCodes,
                        primaryCode: _primarySpecialty,
                        enabled: !busy,
                        errorText: _specialtyError,
                        onChanged: (codes, primary) => setState(() {
                          _specialtyCodes = codes;
                          _primarySpecialty = primary;
                          if (codes.isNotEmpty) _specialtyError = null;
                        }),
                      ),
                    ],
                    // ── Other: mandatory explanation ───────────────────────
                    if (_isOther) ...[
                      SizedBox(height: dimens.md),
                      TextFormField(
                        controller: _reasonCtrl,
                        textInputAction: TextInputAction.next,
                        maxLines: 2,
                        decoration: InputDecoration(
                          labelText: l10n.authOtherRoleLabel,
                          helperText: l10n.authOtherRoleHelper,
                          prefixIcon: const Icon(Icons.help_outline),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? l10n.authOtherRoleRequired
                            : null,
                      ),
                    ],
                    SizedBox(height: dimens.md),
                    // ── Email ──────────────────────────────────────────────
                    TextFormField(
                      controller: _emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: l10n.authEmailLabel,
                        prefixIcon: const Icon(Icons.mail_outline),
                      ),
                      validator: (v) => validateEmailFormat(
                        v,
                        requiredMessage: l10n.authEmailRequired,
                        invalidMessage: l10n.authEmailInvalid,
                      ),
                    ),
                    SizedBox(height: dimens.md),
                    // ── Password (+ strength meter) ────────────────────────
                    TextFormField(
                      controller: _passwordCtrl,
                      obscureText: _obscure,
                      autofillHints: const [AutofillHints.newPassword],
                      textInputAction: TextInputAction.next,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: l10n.authPasswordLabel,
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(_obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined),
                          tooltip: _obscure
                              ? l10n.authShowPassword
                              : l10n.authHidePassword,
                          onPressed: () =>
                              setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: (v) => _validatePassword(l10n, v),
                    ),
                    PasswordStrengthIndicator(password: _passwordCtrl.text),
                    // DF-30: live requirements checklist — the authoritative gate
                    // that mirrors the GoTrue server policy (client == server).
                    PasswordRequirementsChecklist(password: _passwordCtrl.text),
                    SizedBox(height: dimens.md),
                    // ── Confirm ────────────────────────────────────────────
                    TextFormField(
                      controller: _confirmCtrl,
                      obscureText: _obscure,
                      textInputAction: TextInputAction.done,
                      decoration: InputDecoration(
                        labelText: l10n.authConfirmPasswordLabel,
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(_obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined),
                          tooltip: _obscure
                              ? l10n.authShowPassword
                              : l10n.authHidePassword,
                          onPressed: () =>
                              setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: (v) => v != _passwordCtrl.text
                          ? l10n.authConfirmPasswordMismatch
                          : null,
                    ),
                    SizedBox(height: dimens.sm),
                    ConsentCheckbox(
                      value: _consent,
                      onChanged: (v) => setState(() => _consent = v),
                    ),
                    if (_errorText != null) ...[
                      SizedBox(height: dimens.sm),
                      AuthErrorRegion(message: _errorText!),
                      if (_emailExists)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton(
                            onPressed: busy
                                ? null
                                : () => context.go(RouteNames.login),
                            child: Text(l10n.authLogInInstead),
                          ),
                        ),
                    ],
                    SizedBox(height: dimens.lg),
                    ElevatedButton(
                      onPressed: (busy || !_consent) ? null : _submit,
                      child: busy
                          ? const AuthButtonSpinner()
                          : Text(l10n.authCreateAccount),
                    ),
                    SizedBox(height: dimens.sm),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed:
                            busy ? null : () => context.go(RouteNames.login),
                        child: Text(l10n.authSignIn),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String? _validatePassword(AppLocalizations l10n, String? v) {
    final value = v ?? '';
    if (value.isEmpty) return l10n.authPasswordRequired;
    // DF-30: gate on the ONE canonical policy (min 8 + lower + upper + digit +
    // symbol) that mirrors the GoTrue server EXACTLY, so the client never accepts
    // a password the server will reject. The live PasswordRequirementsChecklist
    // shows which rule is unmet; the 0–4 strength meter stays advisory only.
    if (!PasswordPolicy.isSatisfied(value)) return l10n.authPwReqNotMet;
    return null;
  }
}
