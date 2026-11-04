import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/app_theme_extension.dart';

/// **THROWAWAY realtime subscribe spike (Plan 06-09 Task 1 — Wave-0 de-risk of the
/// pharmacy `postgres_changes` feed on the emulator).** Debug-only (reached ONLY
/// from the `kDebugMode`-gated `/debug/pharmacy-realtime-spike` route, so it is
/// tree-shaken from release APKs). Deliberately isolated from the real inbox path —
/// it uses its OWN channel topic (`pharmacy-inbox-spike`) and
/// `Supabase.instance.client` directly (no coupling), and NEVER ships in
/// `pharmacist_home_screen.dart`.
///
/// It confirms — BEFORE the real notifier is built (06-PATTERNS "No Analog Found":
/// the socket layer over the FEED is net-new) — the two things the masked-projection
/// design (D6-39) turns on:
///   1. **Delivery** — a change to an inbox-eligible prescription (INSERT/UPDATE the
///      `…0100` DEFINER trigger materializes into the masked feed row) arrives on the
///      `public.pharmacy_inbox_feed` channel while signed in as the seed pharmacist
///      (`pharmacist@wumihealth.dev`).
///   2. **The payload IS the masked set (D6-28)** — the received row carries
///      `pharmacy_display_category` + `patient_app_id` and does **NOT** carry
///      `medication_code_display` / `medication_code_code` / any cipher. This is not a
///      mask-or-fallback decision: per D6-39 the base `medication_requests` carries no
///      pharmacy visibility and the feed has no drug column BY CONSTRUCTION, so a leak
///      is structurally impossible — the spike is a positive confirmation the wiring
///      works and the shape is what the projection promises.
///
/// Each realtime event + subscribe-status transition is appended to the on-screen log
/// (and `debugPrint`ed) so the tester's on-device UAT can read them. The
/// per-payload PASS/FAIL verdict makes the masked-shape assertion visible on device.
class PharmacyRealtimeSpikeScreen extends StatefulWidget {
  const PharmacyRealtimeSpikeScreen({super.key});

  @override
  State<PharmacyRealtimeSpikeScreen> createState() =>
      _PharmacyRealtimeSpikeScreenState();
}

class _PharmacyRealtimeSpikeScreenState
    extends State<PharmacyRealtimeSpikeScreen> {
  final List<String> _log = <String>[];
  RealtimeChannel? _channel;
  bool _subscribed = false;

  /// The columns that MUST be present in a masked feed payload (D6-28).
  static const List<String> _expectedMasked = [
    'patient_app_id',
    'pharmacy_display_category',
  ];

  /// The sensitive columns that must NEVER appear in a feed payload — the feed has
  /// no such column BY CONSTRUCTION (…0099), so their absence is the D6-28 mask.
  static const List<String> _forbidden = [
    'medication_code_display',
    'medication_code_code',
    'medication_code_system',
    'dosage_instruction_narrative_cipher',
  ];

  SupabaseClient get _supabase => Supabase.instance.client;

  void _append(String line) {
    if (!mounted) return;
    final stamped = '${TimeOfDay.now().format(context)}  $line';
    debugPrint('[pharmacy-realtime-spike] $stamped');
    setState(() => _log.insert(0, stamped));
  }

  void _start() {
    if (_channel != null) return;
    final session = _supabase.auth.currentSession;
    _append(session == null
        ? 'subscribe (NO session — expect 0 deliveries until sign-in)'
        : 'subscribe as ${session.user.email ?? session.user.id}');

    _channel = _supabase
        .channel('pharmacy-inbox-spike')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'pharmacy_inbox_feed',
          callback: (payload) {
            final row = payload.newRecord;
            final keys = row.keys.toList();
            // The masked-shape verdict: every expected column present, every
            // forbidden (drug-identity/cipher) column absent.
            final missing =
                _expectedMasked.where((k) => !row.containsKey(k)).toList();
            final leaked =
                _forbidden.where((k) => row.containsKey(k)).toList();
            final masked = missing.isEmpty && leaked.isEmpty;
            _append(
              'EVENT ${payload.eventType.name} · '
              'app_id=${row['patient_app_id'] ?? '—'} '
              'category=${row['pharmacy_display_category'] ?? '—'} '
              'priority=${row['priority']} status=${row['status']}',
            );
            _append(
              '${masked ? 'PASS' : 'FAIL'} masked-shape · keys=$keys'
              '${leaked.isEmpty ? '' : ' · LEAKED=$leaked'}'
              '${missing.isEmpty ? '' : ' · MISSING=$missing'}',
            );
          },
        )
        .subscribe((status, error) {
          if (mounted) {
            setState(() =>
                _subscribed = status == RealtimeSubscribeStatus.subscribed);
          }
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
      appBar: AppBar(title: const Text('Pharmacy realtime spike (debug)')),
      body: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              session == null
                  ? 'No session — sign in as pharmacist@wumihealth.dev first, then Start.'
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
            // Expanded-wrapped: the app button themes set a FULL-WIDTH minimumSize,
            // which forces infinite width inside a bare Row and crashes layout
            // (found at the 06-13 close — the blank-spike-body mystery).
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: _channel == null ? _start : null,
                    child: const Text('Start'),
                  ),
                ),
                SizedBox(width: dimens.sm),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _channel != null ? _stop : null,
                    child: const Text('Stop'),
                  ),
                ),
              ],
            ),
            SizedBox(height: dimens.sm),
            Text(
              'Trigger a feed change via MCP execute_sql (api_create_medication_request '
              'as the dev doctor, or UPDATE an inbox-eligible script) → watch the masked '
              'row arrive. Each event prints a PASS/FAIL masked-shape verdict.',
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
