import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/role_chip.dart';
import '../../../core/widgets/specialty_multi_select.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../l10n/app_localizations.dart';
import '../domain/admin_user.dart';
import '../providers/admin_authz_provider.dart';
import 'widgets/role_label.dart';
import 'widgets/step_up_dialog.dart';

/// Admin User-detail + per-user permission overrides (UI-SPEC 7.2 — Treatment A;
/// toggle rows stay flat-legible per the floor rule).
///
/// CRITICAL (D-39 / T-01-30): the step-up re-auth gate is enforced BEFORE the
/// override toggle UI is reachable. On entry, if there is no fresh step-up
/// (recentStepUpProvider, ~5-min window), the toggle UI is NOT rendered — a
/// re-auth prompt is shown first; only after it passes do the toggles appear.
/// The DB (api_admin_set_override → can_admin_user + subset-of-own) re-enforces
/// authority regardless, so the gate is defence-in-depth on a cosmetic surface.
///
/// Each permission row is a 3-state control (Inherited / Granted / Denied,
/// deny-wins D-30). A row is READ-ONLY when the acting admin doesn't hold that
/// permission (subset-of-own, D-47). A deny is a confirmed destructive action.
/// "Approve" is shown only for pending users (D-34). On a successful save we also
/// record a step_up_granted security event (audit).
class AdminUserDetailScreen extends ConsumerStatefulWidget {
  const AdminUserDetailScreen({super.key, required this.userId});

  final String userId;

  @override
  ConsumerState<AdminUserDetailScreen> createState() =>
      _AdminUserDetailScreenState();
}

class _AdminUserDetailScreenState extends ConsumerState<AdminUserDetailScreen> {
  bool _gateChecked = false;
  bool _gatePassed = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // Enforce the step-up gate on entry, BEFORE the override UI is reachable.
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureStepUp());
  }

  Future<void> _ensureStepUp() async {
    if (!mounted || _gateChecked) return;
    final l10n = AppLocalizations.of(context)!;

    // If a recent step-up is still fresh (~5 min, D-39), skip the prompt.
    if (ref.read(recentStepUpProvider.notifier).isFresh) {
      setState(() {
        _gateChecked = true;
        _gatePassed = true;
      });
      return;
    }

    final result = await showStepUpDialog(
      context,
      ref,
      reason: l10n.stepUpReasonOverride,
    );
    if (!mounted) return;
    setState(() {
      _gateChecked = true;
      _gatePassed = result == StepUpResult.verified;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final usersAsync = ref.watch(adminAuthzProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.adminManageAccess)),
      body: usersAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => Center(child: Text(l10n.adminGenericError)),
        data: (users) {
          final user = users.where((u) => u.id == widget.userId).firstOrNull;
          if (user == null) {
            return Center(child: Text(l10n.adminGenericError));
          }
          return _Body(
            user: user,
            gateChecked: _gateChecked,
            gatePassed: _gatePassed,
            saving: _saving,
            onRetryGate: () {
              setState(() => _gateChecked = false);
              _ensureStepUp();
            },
            onSetOverride: (perm, effect) => _saveOverride(user, perm, effect),
            onApprove: (role, codes, primary) =>
                _approve(user, role, codes, primary),
          );
        },
      ),
    );
  }

  Future<void> _saveOverride(
    AdminUser user,
    String permission,
    OverrideEffect effect,
  ) async {
    final l10n = AppLocalizations.of(context)!;

    // A deny is a confirmed destructive action (per-user suspend of a capability).
    if (effect == OverrideEffect.deny) {
      final confirmed = await _confirm(
        title: l10n.adminPermDenied,
        message: l10n.adminDenyConfirm(
          permission,
          user.displayName ?? user.email,
        ),
      );
      if (confirmed != true) return;
    }

    setState(() => _saving = true);
    try {
      final notifier = ref.read(adminAuthzProvider.notifier);
      // 'Inherited' CLEARS the override (reverts to the role default); grant/deny
      // write an override row. Both re-enforce can_admin_user() at the DB (D-47).
      if (effect == OverrideEffect.inherited) {
        await notifier.clearOverride(
          userId: user.id,
          permission: permission,
          facilityId: null,
        );
      } else {
        await notifier.setOverride(
          userId: user.id,
          permission: permission,
          effect: effect == OverrideEffect.grant ? 'grant' : 'deny',
          facilityId: null,
        );
      }
      // Audit the privileged change (step-up granted → override applied/cleared).
      await _recordSecurityEvent(permission, effect);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.adminAccessUpdated)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.adminSaveRejected)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _recordSecurityEvent(
    String permission,
    OverrideEffect effect,
  ) async {
    final supabase = ref.read(supabaseClientProvider);
    try {
      await supabase.rpc(
        'api_record_security_event',
        params: {
          'p_event_type': 'step_up_granted',
          'p_metadata': {
            'action': 'admin_override',
            'permission': permission,
            'effect': switch (effect) {
              OverrideEffect.grant => 'grant',
              OverrideEffect.deny => 'deny',
              OverrideEffect.inherited => 'clear',
            },
            'target_user_id': widget.userId,
          },
        },
      );
    } catch (_) {
      // Audit write is best-effort from the client; the override already saved.
    }
  }

  Future<void> _approve(
    AdminUser user,
    String role,
    List<String> specialtyCodes,
    String? primarySpecialty,
  ) async {
    final l10n = AppLocalizations.of(context)!;

    // Approve + assign-role is a privileged mutation → require a fresh step-up
    // (D-39), the same re-auth bar the override toggles sit behind.
    if (!ref.read(recentStepUpProvider.notifier).isFresh) {
      final r = await showStepUpDialog(
        context,
        ref,
        reason: l10n.stepUpReasonOverride,
      );
      if (!mounted || r != StepUpResult.verified) return;
    }

    final confirmed = await _confirm(
      title: l10n.adminApproveAssign,
      message: l10n.adminApproveAssignConfirm(roleLabel(l10n, role)),
    );
    if (confirmed != true) return;

    setState(() => _saving = true);
    try {
      await ref.read(adminAuthzProvider.notifier).approveStaff(user.id, role);
      // D7-10: the specialty write is SEPARATE from the approval and happens
      // AFTER it, because api_set_practitioner_specialties requires the target
      // to be a doctor — which is exactly what the approval just made them. The
      // two are reported separately below rather than wrapped in one message,
      // so a half-success is never announced as a whole one.
      var specialtiesSaved = true;
      if (role == 'doctor' && specialtyCodes.isNotEmpty) {
        try {
          await ref
              .read(adminAuthzProvider.notifier)
              .setSpecialties(
                userId: user.id,
                codes: specialtyCodes,
                primaryCode: primarySpecialty,
              );
        } catch (_) {
          specialtiesSaved = false;
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              specialtiesSaved
                  ? l10n.adminApproved
                  : l10n.adminSpecialtiesFailed,
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.adminSaveRejected)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<bool?> _confirm({required String title, required String message}) {
    final l10n = AppLocalizations.of(context)!;
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.adminCancel),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(minimumSize: const Size(96, 48)),
            child: Text(l10n.adminConfirm),
          ),
        ],
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({
    required this.user,
    required this.gateChecked,
    required this.gatePassed,
    required this.saving,
    required this.onRetryGate,
    required this.onSetOverride,
    required this.onApprove,
  });

  final AdminUser user;
  final bool gateChecked;
  final bool gatePassed;
  final bool saving;
  final VoidCallback onRetryGate;
  final void Function(String permission, OverrideEffect effect) onSetOverride;
  final void Function(
    String role,
    List<String> specialtyCodes,
    String? primarySpecialty,
  )
  onApprove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;

    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        // ── User summary ──────────────────────────────────────────────────
        Text(
          user.displayName?.isNotEmpty == true ? user.displayName! : user.email,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        SizedBox(height: dimens.xs),
        Text(user.email, style: Theme.of(context).textTheme.bodyMedium),
        SizedBox(height: dimens.sm),
        // Role + status through the SHARED widgets (DF-71/DF-90). Both badges
        // used to be anonymous inline `Chip`s here — invisible to a name-based
        // grep, and rendered at a different size from the same two badges on the
        // users LIST, because that copy set `labelMedium` + `visualDensity
        // .compact` and this one set neither. Pending also painted `accent`, the
        // BRAND slot, rather than the D3-33 neutral status pair.
        Wrap(
          spacing: dimens.sm,
          runSpacing: dimens.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            RoleChip(label: roleLabel(l10n, user.role)),
            StatusPill(
              label: user.isPending
                  ? l10n.adminStatusPending
                  : l10n.adminStatusActive,
              // `consentGranted` mirrors `labNormal` (DESIGN-SYSTEM §2.6), so
              // `labNormalBg` is its matching light tint — there is no
              // `consentGrantedBg` token.
              fg: user.isPending ? colors.pending : colors.consentGranted,
              lightTint: user.isPending ? colors.pendingBg : colors.labNormalBg,
              icon: user.isPending
                  ? Icons.schedule
                  : Icons.check_circle_outline,
            ),
          ],
        ),
        if (user.specialties.isNotEmpty) ...[
          SizedBox(height: dimens.sm),
          Text(
            l10n.adminRecordedSpecialties,
            style: Theme.of(context).textTheme.labelLarge,
          ),
          SizedBox(height: dimens.xs),
          Wrap(
            spacing: dimens.sm,
            runSpacing: dimens.xs,
            children: [
              for (final sp in user.specialties)
                Chip(
                  avatar: sp.isPrimary
                      ? Icon(Icons.star, size: 16, color: colors.accent)
                      : null,
                  label: Text(sp.display),
                  backgroundColor: colors.accentSoft,
                  side: BorderSide.none,
                ),
            ],
          ),
        ],
        if (user.isPending) ...[
          SizedBox(height: dimens.md),
          _PendingApprovalCard(
            user: user,
            saving: saving,
            onApprove: onApprove,
          ),
        ],
        const Divider(height: 32),

        // ── Step-up gate (D-39): NO toggles until the gate passes ──────────
        if (!gateChecked)
          _GatePending()
        else if (!gatePassed)
          _GateBlocked(onRetry: onRetryGate)
        else
          _PermissionSection(
            user: user,
            saving: saving,
            onSetOverride: onSetOverride,
          ),
      ],
    );
  }
}

/// Shown while the step-up prompt is being resolved (before the user responds).
class _GatePending extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.all(24),
      child: Center(child: CircularProgressIndicator()),
    );
  }
}

/// Shown when the step-up was cancelled/failed — the toggle UI stays hidden.
class _GateBlocked extends StatelessWidget {
  const _GateBlocked({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Padding(
      padding: EdgeInsetsDirectional.all(dimens.lg),
      child: Column(
        children: [
          Icon(Icons.lock_outline, size: 40, color: colors.textSecondary),
          SizedBox(height: dimens.md),
          Text(
            l10n.stepUpReasonOverride,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          SizedBox(height: dimens.md),
          ElevatedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.verified_user_outlined),
            label: Text(l10n.stepUpTitle),
          ),
        ],
      ),
    );
  }
}

/// The permission override section — rendered ONLY after the step-up gate passes.
class _PermissionSection extends ConsumerWidget {
  const _PermissionSection({
    required this.user,
    required this.saving,
    required this.onSetOverride,
  });

  final AdminUser user;
  final bool saving;
  final void Function(String permission, OverrideEffect effect) onSetOverride;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final catalogAsync = ref.watch(permissionCatalogProvider);
    final heldAsync = ref.watch(callerHeldPermissionsProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.adminPermissionsSection,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        SizedBox(height: dimens.sm),
        catalogAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (_, __) => Text(l10n.adminGenericError),
          data: (catalog) {
            final held = heldAsync.value ?? const <String>{};
            return Column(
              children: [
                for (final p in catalog.permissions)
                  _PermissionRow(
                    permission: p.permission,
                    description: p.description,
                    // Subset-of-own (D-47): editable only if the acting admin
                    // holds the permission. heldAsync still loading → read-only
                    // (fail-safe) until it resolves.
                    editable:
                        !saving &&
                        heldAsync.hasValue &&
                        held.contains(p.permission),
                    current: user.effectFor(p.permission),
                    onChanged: (effect) => onSetOverride(p.permission, effect),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// One permission's 3-state control (Inherited / Granted / Denied). Each state is
/// labeled with text + icon (never color/position only). Read-only when the admin
/// doesn't hold the permission, with an explanatory helper (D-47).
class _PermissionRow extends StatelessWidget {
  const _PermissionRow({
    required this.permission,
    required this.description,
    required this.editable,
    required this.current,
    required this.onChanged,
  });

  final String permission;
  final String? description;
  final bool editable;
  final OverrideEffect current;
  final ValueChanged<OverrideEffect> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Padding(
      padding: EdgeInsetsDirectional.symmetric(vertical: dimens.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            permission,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(fontFamily: 'monospace'),
          ),
          if (description != null && description!.isNotEmpty)
            Text(
              description!,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
            ),
          SizedBox(height: dimens.xs),
          // A SegmentedButton, not ToggleButtons. `ToggleButtons` is an
          // `IntrinsicHeight > Row(mainAxisSize.min)`, so its three
          // `minWidth: 96` buttons measured ~296dp and RenderFlex-overflowed
          // inside this ListView's 288dp slot on a 320dp device — and ~351dp
          // against 328dp at textScale 1.5 on a 360dp one, a standard a11y
          // setting on a WCAG-AA product. A SegmentedButton lays out INSIDE the
          // incoming constraint (each segment is clamped to maxWidth ÷ 3) and
          // wraps its label rather than clipping it, so no state is ever cut
          // off; it is also the selector every other screen in this app uses.
          // Wrapping the label in a `Flexible` would NOT have fixed it: a
          // horizontal Flex lays its non-flex children out with an unbounded
          // maxWidth, so the min-size Row would still overflow. The ≥48dp tap
          // target (QUAL-01) is held by M3's `MaterialTapTargetSize.padded`
          // contract, which pads the 40dp visual to `kMinInteractiveDimension`.
          SegmentedButton<OverrideEffect>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: OverrideEffect.inherited,
                icon: const Icon(Icons.remove),
                label: Text(l10n.adminPermInherited),
              ),
              ButtonSegment(
                value: OverrideEffect.grant,
                icon: Icon(
                  Icons.check_circle_outline,
                  color: colors.consentGranted,
                ),
                label: Text(l10n.adminPermGranted),
              ),
              ButtonSegment(
                value: OverrideEffect.deny,
                icon: Icon(Icons.block, color: colors.labCritical),
                label: Text(l10n.adminPermDenied),
              ),
            ],
            selected: {current},
            // Null disables the whole control — the read-only (subset-of-own,
            // D-47) state, explained by the helper below.
            onSelectionChanged: editable ? (s) => onChanged(s.first) : null,
          ),
          if (!editable)
            Padding(
              padding: EdgeInsetsDirectional.only(top: dimens.xs),
              child: Text(
                l10n.adminPermDisabledHelper,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
              ),
            ),
        ],
      ),
    );
  }
}

/// The pending-user approval card (D-25 refinement, founder 2026-06-23). Shows the
/// role the user requested at signup (+ any "Other" explanation) and lets the
/// admin confirm or override the role before approving. The "Approve & assign"
/// action is step-up gated in the parent (_approve).
class _PendingApprovalCard extends StatefulWidget {
  const _PendingApprovalCard({
    required this.user,
    required this.saving,
    required this.onApprove,
  });

  final AdminUser user;
  final bool saving;
  final void Function(
    String role,
    List<String> specialtyCodes,
    String? primarySpecialty,
  )
  onApprove;

  @override
  State<_PendingApprovalCard> createState() => _PendingApprovalCardState();
}

class _PendingApprovalCardState extends State<_PendingApprovalCard> {
  /// Assignable roles — matches the api_approve_staff_member allow-list
  /// (no patient / other / super_admin).
  static const List<String> _assignableRoles = [
    'doctor',
    'nurse',
    'lab_technician',
    'lab_admin',
    'pharmacist',
    'clinic_admin',
    'hospital_admin',
  ];

  late String _role;

  // D7-10 — the specialty selection the admin will commit. Seeded from what the
  // applicant DECLARED at sign-up, which is a claim the admin confirms or
  // changes; it is never treated as authority.
  late List<String> _specialtyCodes;
  String? _primarySpecialty;
  String? _specialtyError;

  bool get _isDoctor => _role == 'doctor';

  @override
  void initState() {
    super.initState();
    final req = widget.user.requestedRole;
    // Default the dropdown to the requested role when it's assignable, else the
    // first staff role (e.g. when the user picked "Other").
    _role = (req != null && _assignableRoles.contains(req)) ? req : 'doctor';
    // Prefer what is already RECORDED over what was merely requested — if an
    // admin already committed specialties, re-opening the card should show the
    // fact, not the older claim.
    final recorded = widget.user.specialties;
    _specialtyCodes = recorded.isNotEmpty
        ? recorded.map((sp) => sp.code).toList(growable: false)
        : List<String>.from(widget.user.requestedSpecialties);
    for (final sp in recorded) {
      if (sp.isPrimary) _primarySpecialty = sp.code;
    }
    _primarySpecialty ??= _specialtyCodes.isEmpty
        ? null
        : _specialtyCodes.first;
  }

  void _submit() {
    // Specialty is mandatory for a doctor (D7-10). The RPC refuses an empty set
    // too; this is the local half, so the admin is told before a round trip —
    // and before the approval it is paired with has already committed.
    if (_isDoctor && _specialtyCodes.isEmpty) {
      setState(
        () => _specialtyError = AppLocalizations.of(context)!.specialtyRequired,
      );
      return;
    }
    widget.onApprove(_role, _specialtyCodes, _primarySpecialty);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final req = widget.user.requestedRole;
    final reason = widget.user.roleRequestReason;

    return Card(
      color: colors.accentSoft,
      elevation: 0,
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (req != null && req.isNotEmpty)
              Text(
                '${l10n.adminRequestedRole}: '
                '${req == 'other' ? l10n.authRoleOther : roleLabel(l10n, req)}',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            if (reason != null && reason.isNotEmpty) ...[
              SizedBox(height: dimens.xs),
              // DF-124: this card's own fill is `accentSoft`, and
              // `textSecondary` on that measures 4.34 / 4.40 / 4.25 across the
              // three light themes — under the 4.5 AA floor. The default
              // TextTheme ink (`textPrimary`) measures 12.27 / 13.40 / 12.07
              // there, so the muted override is dropped rather than re-tinted.
              Text(
                '${l10n.adminRoleRequestReason}: $reason',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            SizedBox(height: dimens.md),
            DropdownButtonFormField<String>(
              initialValue: _role,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: l10n.adminAssignRoleLabel,
                prefixIcon: const Icon(Icons.badge_outlined),
              ),
              items: [
                for (final r in _assignableRoles)
                  DropdownMenuItem(value: r, child: Text(roleLabel(l10n, r))),
              ],
              onChanged: widget.saving
                  ? null
                  : (v) => setState(() {
                      _role = v ?? _role;
                      // Specialty belongs to the doctor role only.
                      if (!_isDoctor) _specialtyError = null;
                    }),
            ),
            // ── D7-10: the specialties the applicant declared, editable ──
            if (_isDoctor) ...[
              SizedBox(height: dimens.md),
              if (widget.user.requestedSpecialties.isNotEmpty) ...[
                Text(
                  l10n.adminRequestedSpecialties,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                Text(
                  l10n.adminRequestedSpecialtiesNote,
                  // Same `accentSoft` card fill as the reason line above
                  // (DF-124) — inherit the AA-clean `textPrimary` ink.
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                SizedBox(height: dimens.sm),
              ],
              // The SAME shared picker the registration screen uses — one
              // widget, one behaviour, one place to fix (DF-71/DF-90).
              SpecialtyMultiSelect(
                selected: _specialtyCodes,
                primaryCode: _primarySpecialty,
                enabled: !widget.saving,
                errorText: _specialtyError,
                onChanged: (codes, primary) => setState(() {
                  _specialtyCodes = codes;
                  _primarySpecialty = primary;
                  if (codes.isNotEmpty) _specialtyError = null;
                }),
              ),
            ],
            SizedBox(height: dimens.md),
            ElevatedButton.icon(
              onPressed: widget.saving ? null : _submit,
              icon: const Icon(Icons.how_to_reg),
              label: Text(l10n.adminApproveAssign),
            ),
          ],
        ),
      ),
    );
  }
}
