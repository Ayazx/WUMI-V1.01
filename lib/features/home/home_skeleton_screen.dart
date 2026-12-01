import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/outbox/base_version.dart';
import '../../core/outbox/outbox_entries.dart';
import '../../core/outbox/outbox_provider.dart';
import '../../core/theme/app_theme_extension.dart';
import '../../core/widgets/wumi_logo.dart';
import '../../l10n/app_localizations.dart';
import '../analytics/widgets/patient_health_insights_card.dart';
import '../patient/providers/patient_identity_provider.dart';

/// Phase 0 home screen skeleton.
///
/// Serves as the landing screen for all roles before Phase 1 adds real auth
/// and role-based routing. Hosts the Phase 0 outbox demonstrator (SC#5 / D-16).
///
/// The outbox demonstrator provides:
///   (a) A live pending-count badge (ref.watch(outboxPendingCountProvider))
///   (b) An enqueue-test-action button
///   (c) A simulate-offline switch calling
///       ref.read(outboxReplayServiceProvider.notifier).simulateOffline(val)
class HomeSkeletonScreen extends ConsumerStatefulWidget {
  const HomeSkeletonScreen({super.key});

  @override
  ConsumerState<HomeSkeletonScreen> createState() =>
      _HomeSkeletonScreenState();
}

class _HomeSkeletonScreenState extends ConsumerState<HomeSkeletonScreen> {
  bool _simulatedOffline = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    // Reactive pending count from the outbox stream provider.
    final pendingCountAsync = ref.watch(outboxPendingCountProvider);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const WumiLogo.mark(height: 24),
            SizedBox(width: dimens.sm),
            Flexible(child: Text(l10n.homeTitle)),
          ],
        ),
      ),
      body: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: ListView(
          children: [
            Text(
              l10n.homeTitle,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            SizedBox(height: dimens.md),

            // ── Outbox Demonstrator (SC#5 / D-16) ───────────────────────
            Card(
              child: Padding(
                padding: EdgeInsetsDirectional.all(dimens.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.outboxDemoTitle,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    SizedBox(height: dimens.sm),

                    // (a) Live pending-count badge
                    pendingCountAsync.when(
                      data: (count) => Text(
                        l10n.outboxPendingCount(count),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      loading: () => const CircularProgressIndicator.adaptive(),
                      error: (err, _) => Text(
                        'Error: $err',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    SizedBox(height: dimens.sm),

                    // (b) Enqueue a test action
                    ElevatedButton(
                      onPressed: () async {
                        final db = ref.read(outboxDatabaseProvider);
                        final now = DateTime.now();
                        final patientId = ref
                                .read(patientIdentityProvider)
                                .value
                                ?.identity
                                ?.id ?? '';
                        // DF-02/D2-25: enqueue() is now the only insertion
                        // path and requires an OutboxEligibleOp marker — the
                        // Phase-0 demo action stands in for a real
                        // identity-edit-shaped write (it never reaches a real
                        // server; the Phase-0 replayCallback always succeeds).
                        await db.enqueue(
                          op: OutboxEligibleOp.identityEdit,
                          idempotencyKey: 'demo-${now.millisecondsSinceEpoch}',
                          operation: 'demo_action',
                          payload: '{"source":"home_skeleton"}',
                          baseVersion: ref
                              .read(patientBaseVersionProvider.notifier)
                              .forPatient(patientId),
                          patientId: patientId,
                        );
                      },
                      child: Text(l10n.outboxEnqueueAction),
                    ),
                    SizedBox(height: dimens.sm),

                    // (c) Simulate-offline switch
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.outboxSimulateOffline,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                        Switch.adaptive(
                          value: _simulatedOffline,
                          onChanged: (val) {
                            setState(() => _simulatedOffline = val);
                            // .notifier is defined on class-based Notifier providers
                            ref
                                .read(outboxReplayServiceProvider.notifier)
                                .simulateOffline(val);
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(height: dimens.md),
            const PatientHealthInsightsCard(silentOnError: true),
          ],
        ),
      ),
    );
  }
}
