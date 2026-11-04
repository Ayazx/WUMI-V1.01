import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/notifications/notification_service.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../data/appointment_repository.dart';
import '../domain/appointment_reminder.dart';
import '../providers/patient_appointments_provider.dart';

/// **Reminder preferences** — UI-SPEC surface 9 (D7-23 + the D7-39 permission
/// ladder). Pattern **P3 form** · Treatment **A · Calm Clinical**.
///
/// A DERIVED surface, not a novel one: `07-UI-SPEC.md` § "Genuinely NOVEL
/// surfaces" lists reminder preferences under *"Derived from already-approved
/// compositions (mirror, do not redesign): … the existing `/patient/settings/*`
/// screens"*. So this is `appearance_screen.dart`'s shape — `AppBar` + a
/// `ListView` of `titleMedium` sections at `dimens.lg` — with the controls
/// swapped. Nothing here re-decides a locked value.
///
/// Three things it must get right, all of them honesty rather than layout:
///
/// 1. **All-off is a legitimate choice, not an error.** The server agrees: an
///    empty `lead_minutes` array passes `authz.reminder_leads_valid` and means
///    "reminders off" (`…0121:173`). The copy says what the patient still gets.
/// 2. **The permission ladder never lies about what will happen.** A refused
///    exact-alarm permission is not an error state — reminders still fire, a few
///    minutes loose, and the card says so. A BLOCKED device is told plainly that
///    nothing can reach it.
/// 3. **The on-this-phone limitation is on screen**, not buried in a doc. D7-39
///    accepts that a device schedules only its own alarms; the patient is the
///    person who needs to know that, so they are told.
class ReminderPreferencesScreen extends ConsumerStatefulWidget {
  const ReminderPreferencesScreen({super.key});

  @override
  ConsumerState<ReminderPreferencesScreen> createState() =>
      _ReminderPreferencesScreenState();
}

class _ReminderPreferencesScreenState
    extends ConsumerState<ReminderPreferencesScreen>
    with WidgetsBindingObserver {
  /// True while the server write is in flight — the "Saved. Syncing…" line.
  bool _saving = false;

  /// The last write's outcome, so the screen can distinguish three cases the
  /// UI-SPEC gives distinct copy to instead of collapsing them into one
  /// "couldn't save".
  _SaveState _saveState = _SaveState.idle;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// F-R1 — re-read the permission when the patient comes back.
  ///
  /// Every rung of this ladder is fixed OUTSIDE the app, in system Settings,
  /// and the only re-check used to live in `_PermissionLadderCard._act()` —
  /// which fires on a button. The `blocked` rung deliberately has no button
  /// (Android will not re-prompt once notifications are denied), so its own
  /// instruction was a dead end: measured on-device 2026-09-06, a patient
  /// followed the card to Settings, granted notifications, came back to the
  /// same still-mounted screen, and was still told **"No reminder can reach
  /// you."** `dumpsys package` read `granted=true` throughout. Only killing
  /// the app cleared it.
  ///
  /// Resume is the right signal precisely because the change happens while we
  /// are backgrounded, and it covers every rung — `exactAlarmsRefused` is
  /// repaired on a different Settings page and had the same hole.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (!mounted) return;
    ref.invalidate(reminderPermissionProvider);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final theme = Theme.of(context);

    final async = ref.watch(reminderPreferencesProvider);
    final leads = async.value;
    // hasError BEFORE isLoading — Riverpod 3 parks a failed provider in
    // `AsyncLoading(error: …, retrying)`, so branching on isLoading first
    // renders the skeleton forever and the error branch is unreachable. Measured
    // by 07-11; `asyncReadFailed` is that finding, shared.
    final failed = asyncReadFailed(async);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.reminderPrefsTitle)),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsetsDirectional.all(dimens.lg),
          children: [
            Text(l10n.reminderPrefsIntro, style: theme.textTheme.bodyMedium),
            SizedBox(height: dimens.lg),

            Text(
              l10n.reminderPrefsLeadsHeading,
              style: theme.textTheme.titleMedium,
            ),
            SizedBox(height: dimens.md),

            if (leads == null && failed)
              _InlineError(
                message: l10n.reminderPrefsLoadFailed,
                retryLabel: l10n.reminderPrefsRetry,
                onRetry: () => ref.invalidate(reminderPreferencesProvider),
              )
            else if (leads == null)
              const _LeadChipsSkeleton()
            else ...[
              _LeadChips(
                selected: leads,
                enabled: !_saving,
                onToggle: (lead) => _toggle(l10n, leads, lead),
              ),
              SizedBox(height: dimens.md),
              if (leads.isEmpty)
                _Note(
                  icon: Symbols.notifications_off,
                  text: l10n.reminderPrefsAllOff,
                ),
              if (_saving)
                _Note(icon: Symbols.sync, text: l10n.reminderPrefsSaving)
              else
                switch (_saveState) {
                  _SaveState.idle => const SizedBox.shrink(),
                  _SaveState.saved => _Note(
                      icon: Symbols.check_circle,
                      text: l10n.reminderPrefsSaved,
                      color: colors.labNormal,
                    ),
                  _SaveState.refused => _InlineError(
                      message: l10n.reminderPrefsInvalidLeads,
                      retryLabel: l10n.reminderPrefsRetry,
                      onRetry: () => ref.invalidate(reminderPreferencesProvider),
                    ),
                  _SaveState.failed => _InlineError(
                      message: l10n.reminderPrefsSaveFailed,
                      retryLabel: l10n.reminderPrefsRetry,
                      onRetry: () => ref.invalidate(reminderPreferencesProvider),
                    ),
                },
            ],

            SizedBox(height: dimens.lg),
            const _PermissionLadderCard(),

            SizedBox(height: dimens.lg),
            // D7-39's accepted residual gap, stated where the patient can see
            // it rather than only in a decision record.
            _Note(
              icon: Symbols.smartphone,
              text: l10n.reminderPrefsOnThisPhoneNote,
            ),
          ],
        ),
      ),
    );
  }

  /// Toggles one lead and persists the whole resulting set.
  ///
  /// The whole set, not a delta: `api_set_reminder_preferences` takes the full
  /// array and stores the normalised version of it, so sending a delta would
  /// mean the client and the server were maintaining two different pictures of
  /// the same list.
  Future<void> _toggle(
    AppLocalizations l10n,
    List<int> current,
    int lead,
  ) async {
    final next = current.contains(lead)
        ? (current.where((l) => l != lead).toList()..sort())
        : ([...current, lead]..sort());

    setState(() {
      _saving = true;
      _saveState = _SaveState.idle;
    });
    try {
      final result = await ref
          .read(reminderPreferencesProvider.notifier)
          .save(next, l10n: l10n);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveState =
            result.saved ? _SaveState.saved : _SaveState.refused;
      });
    } on AppointmentException {
      if (!mounted) return;
      // A transport failure is DISTINCT from a typed refusal: one means "we do
      // not know", the other means "the server looked and said no, and wrote
      // nothing". Saying "couldn't save" for both would hide which.
      setState(() {
        _saving = false;
        _saveState = _SaveState.failed;
      });
    }
  }
}

enum _SaveState { idle, saved, refused, failed }

/// The five lead chips, plus any lead the account holds that the set does not
/// offer.
///
/// The extra chip is not defensive padding: the server accepts 5 minutes to 14
/// days, so an account really can carry a lead this screen has no chip for.
/// Rendering it (selected) is the honest answer — dropping it would silently
/// delete a setting the patient made, and the next save would write the
/// truncated list back.
class _LeadChips extends StatelessWidget {
  const _LeadChips({
    required this.selected,
    required this.enabled,
    required this.onToggle,
  });

  final List<int> selected;
  final bool enabled;
  final ValueChanged<int> onToggle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    final extras = selected.where((l) => !kReminderLeadChoices.contains(l));
    final all = <int>[...kReminderLeadChoices, ...extras];

    return Wrap(
      spacing: dimens.sm,
      runSpacing: dimens.sm,
      children: [
        for (final lead in all)
          ConstrainedBox(
            // ≥48dp — QUAL-01's affordance floor, the same constraint the
            // appointments filter rail uses.
            constraints: const BoxConstraints(minHeight: 48),
            child: FilterChip(
              label: Text(leadLabel(l10n, lead)),
              selected: selected.contains(lead),
              onSelected: enabled ? (_) => onToggle(lead) : null,
            ),
          ),
      ],
    );
  }

  /// The chip label for [lead]. Public so the debug entry and the tests can name
  /// a chip without re-deriving the mapping.
  static String leadLabel(AppLocalizations l10n, int lead) => switch (lead) {
        10080 => l10n.reminderPrefsLeadWeek,
        2880 => l10n.reminderPrefsLeadTwoDays,
        1440 => l10n.reminderPrefsLeadDay,
        180 => l10n.reminderPrefsLeadThreeHours,
        60 => l10n.reminderPrefsLeadHour,
        _ => l10n.reminderPrefsLeadCustom(lead),
      };
}

/// The cold-load skeleton — five chip-shaped placeholders, so the layout does
/// not jump when the real chips land.
class _LeadChipsSkeleton extends StatelessWidget {
  const _LeadChipsSkeleton();

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    return Wrap(
      spacing: dimens.sm,
      runSpacing: dimens.sm,
      children: [
        for (final width in const <double>[128, 116, 132, 124, 112])
          Container(
            width: width,
            height: 40,
            decoration: BoxDecoration(
              color: colors.accentSoft,
              borderRadius: BorderRadius.circular(dimens.radiusLg),
            ),
          ),
      ],
    );
  }
}

/// The D7-39 permission ladder, as one card that always says which rung the
/// device is on.
///
/// **Always rendered, including when everything is fine.** A card that appears
/// only on trouble leaves the patient unable to tell "set up correctly" from
/// "not checked yet" — and this screen's entire job is telling them whether a
/// reminder will actually arrive.
///
/// The treatment is the **D6-45 form**: a plain `surface` card with a 1px
/// semantic border, never a tinted wash. The design gate measured a status pill
/// on a 0.14 wash at 4.19 (sub-AA in dark), and `07-DESIGN-GATE.md` finding 3
/// makes the plain-card form the house answer. The icon carries the semantic
/// hue on plain `surface`, which measures 4.99–8.87 across all three themes ×
/// both modes (`scripts/wcag_audit.py`, the "status fg on plain surface"
/// family) — comfortably over both the 3.0 graphic floor and the 4.5 text one.
class _PermissionLadderCard extends ConsumerWidget {
  const _PermissionLadderCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final theme = Theme.of(context);

    final async = ref.watch(reminderPermissionProvider);
    final permission = async.value;
    if (permission == null) {
      // No skeleton and no guess. A card that guessed "granted" while it was
      // still asking would be the one lie this screen cannot afford.
      return const SizedBox.shrink();
    }

    final (icon, tone, title, body, actionLabel) = switch (permission) {
      ReminderPermission.notRequested => (
          Symbols.notifications_active,
          colors.labAbnormal,
          l10n.reminderPermissionNotRequestedTitle,
          l10n.reminderPermissionNotRequestedBody,
          l10n.reminderPermissionNotRequestedAction,
        ),
      ReminderPermission.blocked => (
          Symbols.notifications_off,
          colors.labCritical,
          l10n.reminderPermissionBlockedTitle,
          // No button on this rung, deliberately: once Android's prompt is
          // spent, requesting again returns a refusal WITHOUT showing anything,
          // so a button here would be a dead tap. The body names the exact
          // settings path instead. Opening that screen directly needs a
          // dependency this plan may not add — DF-117.
          l10n.reminderPermissionBlockedBody,
          null,
        ),
      ReminderPermission.exactAlarmsRefused => (
          Symbols.schedule,
          colors.labAbnormal,
          l10n.reminderPermissionExactRefusedTitle,
          l10n.reminderPermissionExactRefusedBody,
          l10n.reminderPermissionExactRefusedAction,
        ),
      ReminderPermission.granted => (
          Symbols.check_circle,
          colors.labNormal,
          l10n.reminderPermissionGrantedTitle,
          l10n.reminderPermissionGrantedBody,
          null,
        ),
      ReminderPermission.unsupported => (
          Symbols.info,
          colors.textSecondary,
          l10n.reminderPermissionUnsupportedTitle,
          l10n.reminderPermissionUnsupportedBody,
          null,
        ),
    };

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(color: tone),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: tone, size: 24),
            SizedBox(width: dimens.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: theme.textTheme.titleSmall),
                  SizedBox(height: dimens.xs),
                  Text(
                    body,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: colors.textSecondary),
                  ),
                  if (actionLabel != null) ...[
                    SizedBox(height: dimens.sm),
                    SizedBox(
                      height: 48,
                      child: FilledButton.tonal(
                        onPressed: () => _act(ref, l10n, permission),
                        child: Text(actionLabel),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Runs the rung's prompt, then RE-READS the ladder.
  ///
  /// The exact-alarm "prompt" is a system settings SCREEN, so the answer changes
  /// while this app is in the background and cannot be inferred from the call
  /// that opened it — the service re-reads rather than assuming, and the
  /// provider is invalidated so the card reflects whatever really happened.
  Future<void> _act(
    WidgetRef ref,
    AppLocalizations l10n,
    ReminderPermission permission,
  ) async {
    final service = ref.read(notificationServiceProvider);
    switch (permission) {
      case ReminderPermission.notRequested:
        await service.requestNotifications(l10n);
      case ReminderPermission.exactAlarmsRefused:
        await service.requestExactAlarms(l10n);
      case ReminderPermission.blocked:
      case ReminderPermission.granted:
      case ReminderPermission.unsupported:
        return; // no action on these rungs
    }
    ref.invalidate(reminderPermissionProvider);
    // The leads have not changed, but what the device can DO with them has —
    // a freshly granted permission should not wait for the next list load.
    ref.invalidate(patientAppointmentsProvider);
  }
}

/// A quiet icon + caption line. One widget for the all-off state, the syncing
/// line, the saved confirmation and the on-this-phone note, because they are the
/// same thing four times and a per-case copy is how DF-90 happens.
class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text, this.color});

  final IconData icon;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final theme = Theme.of(context);
    final tone = color ?? colors.textSecondary;

    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: tone),
          SizedBox(width: dimens.sm),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

/// An inline failure: what went wrong + what to do + a retry (UX-PATTERNS P2).
class _InlineError extends StatelessWidget {
  const _InlineError({
    required this.message,
    required this.retryLabel,
    required this.onRetry,
  });

  final String message;
  final String retryLabel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Symbols.error, size: 18, color: colors.labCritical),
            SizedBox(width: dimens.sm),
            Expanded(
              child: Text(message, style: theme.textTheme.bodyMedium),
            ),
          ],
        ),
        SizedBox(height: dimens.sm),
        SizedBox(
          height: 48,
          child: OutlinedButton(onPressed: onRetry, child: Text(retryLabel)),
        ),
      ],
    );
  }
}
