import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/app_theme_extension.dart';

/// **THROWAWAY realtime subscribe spike (Plan 05-04 Task 1 — de-risk Assumption
/// A2 on the emulator).** Debug-only (reached ONLY from the kDebugMode-gated
/// `/debug/lab-realtime-spike` route, so it is tree-shaken from release APKs). It
/// is deliberately isolated from the real inbox path — it uses its OWN channel
/// topic (`lab-inbox-spike`) and `Supabase.instance.client` directly (no
/// coupling), and NEVER ships in `lab_home_screen.dart`.
///
/// It exists so the four A2 realtime behaviours can be empirically confirmed on
/// the Android emulator + local stack BEFORE trusting the notifier (RESEARCH §1c
/// "No Analog Found" — the socket layer is net-new):
///   1. **Delivery** — an order INSERTed from a SECOND session (via the Supabase
///      MCP `execute_sql` → `api_create_service_request` targeted at the lab's
///      facility) arrives on the channel while signed in as the seeded
///      `lab.tech@wumihealth.dev`.
///   2. **0 rows before auth (§1d)** — subscribing BEFORE sign-in delivers
///      nothing (the socket evaluates the RLS SELECT policy as `anon`).
///   3. **Survives a token refresh** — delivery continues after a refresh.
///   4. **Forced socket drop** — the `.subscribe((status,error))` callback reports
///      `channelError`/`timedOut`, and the rejoin refetches.
///
/// Each realtime event + subscribe-status transition is appended to the on-screen
/// log (and `debugPrint`ed) so the tester's on-device UAT can read them.
class LabRealtimeSpikeScreen extends StatefulWidget {
  const LabRealtimeSpikeScreen({super.key});

  @override
  State<LabRealtimeSpikeScreen> createState() => _LabRealtimeSpikeScreenState();
}

class _LabRealtimeSpikeScreenState extends State<LabRealtimeSpikeScreen> {
  final List<String> _log = <String>[];
  RealtimeChannel? _channel;
  bool _subscribed = false;

  SupabaseClient get _supabase => Supabase.instance.client;

  void _append(String line) {
    if (!mounted) return;
    final stamped = '${TimeOfDay.now().format(context)}  $line';
    debugPrint('[lab-realtime-spike] $stamped');
    setState(() => _log.insert(0, stamped));
  }

  void _start() {
    if (_channel != null) return;
    final session = _supabase.auth.currentSession;
    _append(session == null
        ? 'subscribe (NO session — expect 0 deliveries until sign-in, §1d)'
        : 'subscribe as ${session.user.email ?? session.user.id}');

    _channel = _supabase
        .channel('lab-inbox-spike')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'service_requests',
          callback: (payload) {
            final row = payload.newRecord;
            _append(
              'EVENT ${payload.eventType.name} · id=${_short(row['id'])} '
              'priority=${row['priority']} status=${row['status']} '
              'accepted_by=${_short(row['accepted_by'])}',
            );
          },
        )
        .subscribe((status, error) {
          if (mounted) setState(() => _subscribed = status == RealtimeSubscribeStatus.subscribed);
          _append('STATUS ${status.name}${error == null ? '' : ' · error=$error'}');
        });
  }

  Future<void> _stop() async {
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      await _supabase.removeChannel(channel);
      _append('removeChannel (torn down)');
    }
    if (mounted) setState(() => _subscribed = false);
  }

  String _short(Object? v) {
    final s = v?.toString();
    if (s == null || s.isEmpty) return '—';
    return s.length <= 8 ? s : '${s.substring(0, 8)}…';
  }

  @override
  void dispose() {
    final channel = _channel;
    _channel = null;
    if (channel != null) _supabase.removeChannel(channel);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final session = _supabase.auth.currentSession;

    return Scaffold(
      appBar: AppBar(title: const Text('Realtime spike (debug)')),
      body: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              session == null
                  ? 'No session — sign in as lab.tech@wumihealth.dev first, then Start.'
                  : 'Signed in: ${session.user.email ?? session.user.id}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            SizedBox(height: dimens.xs),
            Text(
              _subscribed ? 'Channel: subscribed' : 'Channel: not subscribed',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: _subscribed ? colors.labNormal : colors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
            SizedBox(height: dimens.sm),
            Row(
              children: [
                FilledButton(
                  onPressed: _channel == null ? _start : null,
                  child: const Text('Start'),
                ),
                SizedBox(width: dimens.sm),
                OutlinedButton(
                  onPressed: _channel != null ? _stop : null,
                  child: const Text('Stop'),
                ),
              ],
            ),
            SizedBox(height: dimens.sm),
            Text(
              'INSERT a 2nd-session order via MCP execute_sql '
              '(api_create_service_request, fulfillment_actor=lab) → watch it arrive.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                  ),
            ),
            Divider(height: dimens.lg, color: colors.border),
            Expanded(
              child: _log.isEmpty
                  ? Center(
                      child: Text(
                        'No events yet.',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: colors.textSecondary,
                            ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: _log.length,
                      itemBuilder: (context, i) => Padding(
                        padding: EdgeInsetsDirectional.symmetric(
                          vertical: dimens.xs / 2,
                        ),
                        child: Text(
                          _log[i],
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(fontFamily: 'monospace'),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
