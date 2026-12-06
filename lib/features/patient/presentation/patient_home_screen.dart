import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/l10n/app_date_format.dart';
import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../../analytics/widgets/patient_health_insights_card.dart';
import '../../auth/providers/auth_state_provider.dart';
import '../../care_plans/widgets/care_plans_card.dart';
import '../../certificates/widgets/certificates_wallet_card.dart';
import '../../family/widgets/family_care_card.dart';
import '../../immunizations/widgets/immunization_passport_card.dart';
import '../../messaging/widgets/care_messages_thread_card.dart';
import '../../onboarding/presentation/onboarding_home_card.dart';
import '../../referrals/widgets/referrals_panel.dart';
import '../../refills/widgets/adherence_and_refills_card.dart';
import '../../shell/widgets/shell_widgets.dart';
import '../../timeline/domain/timeline_entry.dart';
import '../../timeline/providers/timeline_provider.dart';
import '../../trends/domain/trend_series.dart';
import '../../trends/presentation/trend_chart.dart';
import '../../trends/providers/trends_provider.dart';

/// Quick actions, recent activity and optional patient care tools.
class PatientHomeScreen extends ConsumerWidget {
  const PatientHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    final email = ref.watch(authStateProvider).value?.email ?? '';
    final displayName = shellDisplayNameFromEmail(
      email,
      fallback: l10n.rolePatient,
    );

    return SingleChildScrollView(
      child: Column(
        children: [
          ShellGlassHeader(
            greeting: l10n.shellGreeting(displayName),
            roleLabel: l10n.rolePatient,
            trailing: HealthCardSummaryPanel(displayName: displayName),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Padding(
              padding: EdgeInsetsDirectional.all(dimens.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.shellQuickActions,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  SizedBox(height: dimens.md),
                  ShellQuickActionGrid(
                    cards: [
                      ShellQuickActionCard(
                        icon: Symbols.calendar_add_on,
                        label: l10n.patientActionAppointments,
                        onTap: () =>
                            context.push(RouteNames.patientAppointmentBook),
                      ),
                      ShellQuickActionCard(
                        icon: Symbols.folder_shared,
                        label: l10n.patientActionViewRecords,
                        onTap: () => context.go(RouteNames.patientRecords),
                      ),
                      ShellQuickActionCard(
                        icon: Symbols.lab_panel,
                        label: l10n.patientActionReports,
                        onTap: () => context.push(RouteNames.patientReports),
                      ),
                      ShellQuickActionCard(
                        icon: Symbols.qr_code_2,
                        label: l10n.patientActionHealthCard,
                        onTap: () => context.push(RouteNames.healthCard),
                      ),
                      // Wave 13: the symptom navigator + public directory
                      // replaces the wave-10 symptom check on the home grid.
                      ShellQuickActionCard(
                        icon: Symbols.stethoscope,
                        label: l10n.w13HomeFindCare,
                        onTap: () => context.push(RouteNames.findCare),
                      ),
                      ShellQuickActionCard(
                        icon: Symbols.history_edu,
                        label: l10n.w13HomeHealthHistory,
                        onTap: () => context.push(RouteNames.healthHistory),
                      ),
                      ShellQuickActionCard(
                        icon: Symbols.biotech,
                        label: l10n.w13HomeLabTests,
                        onTap: () => context.push(RouteNames.labSearch),
                      ),
                      ShellQuickActionCard(
                        icon: Symbols.rate_review,
                        label: 'Feedback',
                        onTap: () => context.push(RouteNames.patientFeedback),
                      ),
                    ],
                  ),
                  SizedBox(height: dimens.lg),
                  // Wave 13: onboarding progress; falls back to the identity
                  // soft prompt when the onboarding state cannot be read.
                  const OnboardingHomeCard(),
                  const _HomeActivitySection(),
                  SizedBox(height: dimens.lg),
                  const _HomeTrendsSection(),
                  _HomeSection(
                    title: l10n.homeCareTeam,
                    children: const [
                      CareMessagesThreadCard(),
                      PatientReferralsCard(),
                      PatientCarePlansCard(),
                    ],
                  ),
                  _HomeSection(
                    title: l10n.homeHealthDocuments,
                    children: const [
                      PatientHealthInsightsCard(),
                      PatientImmunizationPassportCard(),
                      PatientCertificatesWalletCard(),
                    ],
                  ),
                  _HomeSection(
                    title: l10n.homeFamilyMedicines,
                    children: const [
                      FamilyCareCard(),
                      AdherenceAndRefillsCard(),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Closed sections release their child widgets and their data subscriptions.
class _HomeSection extends StatelessWidget {
  const _HomeSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final spacing = context.wumiDimens.sm;
    return Card(
      margin: EdgeInsetsDirectional.only(bottom: spacing),
      child: ExpansionTile(
        title: Text(title),
        childrenPadding: EdgeInsetsDirectional.fromSTEB(
          spacing,
          0,
          spacing,
          spacing,
        ),
        children: [
          for (final child in children)
            Padding(
              padding: EdgeInsetsDirectional.only(top: spacing),
              child: child,
            ),
        ],
      ),
    );
  }
}

/// The Home stat tiles + recent-activity slice (UI-SPEC §1, D3-30). Both derive
/// from the SAME owner `api_get_my_timeline` projection (via [timelineProvider],
/// a DEFINER RPC — no cross-patient read, T-03-32): the 3 stat tiles count the
/// caller's own encounters / reports / prescriptions; the activity slice shows
/// the top 2–3 most-recent entries as tappable rows deep-linking into Records.
///
class _HomeActivitySection extends ConsumerWidget {
  const _HomeActivitySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final asyncState = ref.watch(timelineProvider);

    int visits = 0, reports = 0, meds = 0;
    final entries = asyncState.value?.entries ?? const <TimelineEntry>[];
    for (final e in entries) {
      switch (e.entryType) {
        case TimelineEntryType.encounter:
          visits++;
        case TimelineEntryType.report:
          reports++;
        case TimelineEntryType.prescription:
          meds++;
        case TimelineEntryType.vital:
        case TimelineEntryType.selfReported:
        case TimelineEntryType.orderRequest:
        // D6-21: a dispense is deliberately NOT counted as a medication. It is a
        // FILL of a prescription already counted above — and D6-12 allows many
        // partial fills per script, so counting them would report "3 meds" to a
        // patient taking one drug. The tile means "medications", not "pharmacy
        // visits".
        case TimelineEntryType.medicationDispense:
          break;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (asyncState.hasValue && !asyncState.hasError) ...[
          Text(
            l10n.homeRecentOverview,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: dimens.sm),
          ShellStatRow(
            tiles: [
              ShellStatTile(label: l10n.patientStatVisits, value: '$visits'),
              ShellStatTile(label: l10n.patientStatReports, value: '$reports'),
              ShellStatTile(label: l10n.patientStatMeds, value: '$meds'),
            ],
          ),
          SizedBox(height: dimens.lg),
        ],
        // Recent-activity slice.
        asyncState.when(
          loading: () => ShellPrimaryCard(
            title: l10n.homeRecentActivityHeading,
            helper: l10n.patientTimelineHelper,
          ),
          error: (_, __) => _ActivityCard(
            heading: l10n.homeRecentActivityHeading,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.homeRecentActivityError),
                TextButton(
                  onPressed: () => ref.invalidate(timelineProvider),
                  child: Text(l10n.timelineRetry),
                ),
              ],
            ),
          ),
          data: (state) {
            final recent = state.entries.take(3).toList(growable: false);
            return _ActivityCard(
              heading: l10n.homeRecentActivityHeading,
              onSeeAll: recent.isEmpty
                  ? null
                  : () => context.go(RouteNames.patientRecords),
              child: recent.isEmpty
                  ? _ActivityEmpty(l10n: l10n)
                  : Column(
                      children: [
                        for (var i = 0; i < recent.length; i++) ...[
                          if (i > 0)
                            Divider(
                              height: dimens.md,
                              color: context.wumiColors.border,
                            ),
                          _ActivityRow(entry: recent[i]),
                        ],
                      ],
                    ),
            );
          },
        ),
      ],
    );
  }
}

/// A titled Warm-Depth card wrapper for the recent-activity slice (heading +
/// optional "See all" → Records + body).
class _ActivityCard extends StatelessWidget {
  const _ActivityCard({
    required this.heading,
    required this.child,
    this.onSeeAll,
  });

  final String heading;
  final Widget child;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(color: colors.border),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    heading,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (onSeeAll != null)
                  TextButton(
                    onPressed: onSeeAll,
                    child: Text(l10n.homeRecentActivitySeeAll),
                  ),
              ],
            ),
            SizedBox(height: dimens.sm),
            child,
          ],
        ),
      ),
    );
  }
}

/// One recent-activity row: a type icon tile + title + facility/date meta;
/// tapping deep-links into the Records tab.
class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.entry});

  final TimelineEntry entry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;

    // A vaulted record is masked here too (fix-everywhere, ENGINEERING §2.8): the Home
    // recent-activity slice must never leak a protected record's real title, even
    // while a live grant exists (founder Option 1, 2026-07-10). Tap → Records, where
    // it can be revealed with the PIN.
    final masked = entry.isVaultMember || entry.isVaulted;

    final (icon, typeLabel) = switch (entry.entryType) {
      TimelineEntryType.encounter => (
        Symbols.stethoscope,
        l10n.timelineTypeEncounter,
      ),
      TimelineEntryType.report => (Symbols.lab_panel, l10n.timelineTypeReport),
      TimelineEntryType.prescription => (
        Symbols.medication,
        l10n.timelineTypePrescription,
      ),
      TimelineEntryType.vital => (Symbols.monitoring, l10n.timelineTypeVital),
      TimelineEntryType.selfReported => (
        Symbols.person_edit,
        l10n.timelineTypeSelfReported,
      ),
      TimelineEntryType.orderRequest => (
        Symbols.science,
        l10n.timelineTypeOrderRequest,
      ),
      TimelineEntryType.medicationDispense => (
        Symbols.pill,
        l10n.timelineTypeMedicationDispense,
      ),
    };

    final date = entry.occurredAt != null
        ? AppDateFormat.of('d MMM yyyy').format(entry.occurredAt!)
        : typeLabel;

    return InkWell(
      borderRadius: BorderRadius.circular(dimens.radiusMd),
      onTap: () => context.go(RouteNames.patientRecords),
      child: Padding(
        padding: EdgeInsetsDirectional.symmetric(vertical: dimens.xs),
        child: Row(
          children: [
            Container(
              padding: EdgeInsetsDirectional.all(dimens.sm),
              decoration: BoxDecoration(
                color: colors.accentSoft,
                borderRadius: BorderRadius.circular(dimens.radiusSm),
              ),
              child: Icon(
                masked ? Symbols.lock : icon,
                size: 20,
                color: colors.primary,
              ),
            ),
            SizedBox(width: dimens.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    masked
                        ? l10n.timelineVaultLockedTitle
                        : (entry.title.isNotEmpty ? entry.title : typeLabel),
                    // TWO lines, not one. The icon tile + gap + chevron leave this
                    // column ~210dp (~28 characters at bodyMedium), and real seeded
                    // titles run longer than that ("CBC panel - Blood by Automated
                    // count", 36 ch) — one line clipped every one of them.
                    //
                    // An ellipsis is tolerable HERE, and only here, because this is
                    // an explicit PREVIEW slice: the top 3 entries with a "See all"
                    // into Records, and the canonical list it taps into renders the
                    // same `entry.title` with no maxLines and no overflow
                    // (timeline_screen.dart). The clinical identifier is therefore
                    // recoverable in full, unmodified, one tap away. These rows sit
                    // in a Column inside a Card — not a fixed-extent list — so the
                    // variable height costs nothing.
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: masked ? colors.primary : null,
                      fontWeight: masked ? FontWeight.w600 : null,
                    ),
                  ),
                  SizedBox(height: dimens.xs / 2),
                  Text(
                    masked ? l10n.timelineVaultLockedHint : date,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Symbols.chevron_right, size: 18, color: colors.textSecondary),
          ],
        ),
      ),
    );
  }
}

/// The fresh-account mini-empty inside the recent-activity slice (UI-SPEC §1).
class _ActivityEmpty extends StatelessWidget {
  const _ActivityEmpty({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.timelineEmptyTitle,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        SizedBox(height: dimens.xs),
        Text(
          l10n.homeRecentActivityEmptyBody,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
        ),
      ],
    );
  }
}

/// The Home "Your trends" section (UI-SPEC §1 / Plan 03-05): 1–2 featured
/// dot-free `TrendChart` sparklines over the patient's repeated vitals, each
/// deep-linking into the trends hub. Renders nothing when there are no chartable
/// metrics yet (a fresh account) — so it never shows an empty frame; offline/
/// error surface a calm one-line hint (online-first, D3-34), never a raw error.
class _HomeTrendsSection extends ConsumerWidget {
  const _HomeTrendsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final asyncState = ref.watch(trendsProvider);

    return asyncState.when(
      // While loading, stay quiet (the rest of Home is already visible).
      loading: () => const SizedBox.shrink(),
      // Online-first: a trends failure on Home is a calm one-liner, not a blocker.
      error: (_, __) => Padding(
        padding: EdgeInsetsDirectional.only(bottom: dimens.lg),
        child: Text(
          l10n.trendsOfflineHint,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
        ),
      ),
      data: (state) {
        if (!state.hasMetrics) return const SizedBox.shrink();
        // Feature up to 2 metrics (UI-SPEC: "1–2 featured sparklines").
        final featured = state.summaries.take(2).toList(growable: false);
        return Padding(
          padding: EdgeInsetsDirectional.only(bottom: dimens.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.homeTrendsHeading,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: () => context.go(RouteNames.patientHealth),
                    child: Text(l10n.homeTrendsSeeAll),
                  ),
                ],
              ),
              SizedBox(height: dimens.sm),
              for (final metric in featured)
                Padding(
                  padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
                  child: _HomeSparkCard(metric: metric),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// One Home sparkline card: label + latest value + a dot-free mini chart, tapping
/// deep-links to the metric's detail in the trends hub.
class _HomeSparkCard extends StatelessWidget {
  const _HomeSparkCard({required this.metric});

  final TrendSummary metric;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(color: colors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        onTap: () => context.go(
          RouteNames.patientTrendDetail.replaceFirst(
            ':metric',
            metric.codeCode,
          ),
        ),
        child: Padding(
          padding: EdgeInsetsDirectional.all(dimens.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The analyte NAME owns a full-width line of its own, above the
              // value/chart row, and WRAPS — no `maxLines`, no ellipsis.
              //
              // It used to share the row with the sparkline as `Expanded(flex: 2)`
              // against the chart's `flex: 3`, which left the card's only clinical
              // identifier ~106dp — about 14 characters at labelLarge — while a
              // decorative chart held 60% of the width. `codeDisplay` is the RAW
              // LOINC display, so real seeded metrics ("Systolic blood pressure",
              // "Creatinine [Mass/volume] in Serum or Plasma") truncated. Bound
              // the ACTION/decoration, never the clinical content: same rule the
              // founder-approved schedule row holds (appointment_action_row.dart).
              Text(
                metric.codeDisplay,
                style: Theme.of(context).textTheme.labelLarge,
              ),
              SizedBox(height: dimens.xs),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: Text(
                      '${_fmt(metric.latestValue)} ${metric.valueUnit}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                  SizedBox(width: dimens.md),
                  Expanded(
                    flex: 3,
                    child: TrendChart(
                      series: metric.sparkSeries,
                      dots: false,
                      height: 44,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
}
