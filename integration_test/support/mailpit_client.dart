// In-test Mailpit REST client (DF-40 / D2-22, Plan 02-08).
//
// The local Supabase CLI stack's mail catcher is **Mailpit** (RESEARCH.md A1
// probed and confirmed 2026-07-02: `GET http://localhost:64324/api/v1/messages`
// returns `{"total":0,...,"messages":[]}` against a fresh stack — the
// config section in `supabase/config.toml` (`[local_smtp]`; `[inbucket]` before CLI 3.x) is a legacy label; the CLI has
// shipped Mailpit under that config key for several releases, and `supabase
// status` prints BOTH `INBUCKET_URL` and `MAILPIT_URL` pointing at the SAME
// port 64324. This client uses the real Mailpit REST shape, not Inbucket's.
//
// From the Android EMULATOR the host's localhost is reached via the special
// alias `10.0.2.2` (see `config/dev.json` — the app's own SUPABASE_URL uses
// the same alias). Patrol tests run ON the emulator (inside the instrumented
// app process), so this client must use `10.0.2.2`, not `localhost`/`127.0.0.1`.
library;

import 'dart:convert';
import 'dart:io';

/// Base URL for the local Mailpit REST API, reached from the Android emulator.
const String kMailpitBaseUrl = 'http://10.0.2.2:64324';

/// Thrown when no matching email arrives within the polling window.
class MailpitTimeoutException implements Exception {
  const MailpitTimeoutException(this.message);
  final String message;
  @override
  String toString() => 'MailpitTimeoutException: $message';
}

/// Polls Mailpit for the latest message (optionally addressed [toEmail]) and
/// extracts the 6-digit OTP/verification code from its body.
///
/// GoTrue's OTP emails render the code as a bare 6-digit run (the project's
/// `{{ .Token }}` email template — DF-35's recovery template + the default
/// signup-confirmation template both do this). We fetch the message list,
/// find the newest message matching [toEmail] (if given), fetch its full
/// body (`GET /api/v1/message/{ID}`), and regex out the first standalone
/// 6-digit number.
///
/// Retries every [pollInterval] until [timeout] elapses.
Future<String> latestMailpitOtp({
  String? toEmail,
  Duration timeout = const Duration(seconds: 30),
  Duration pollInterval = const Duration(seconds: 1),
}) async {
  final client = HttpClient();
  try {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final listUri = Uri.parse('$kMailpitBaseUrl/api/v1/messages?limit=25');
      final listReq = await client.getUrl(listUri);
      final listRes = await listReq.close();
      final listBody = await listRes.transform(utf8.decoder).join();

      if (listRes.statusCode == 200) {
        final decoded = jsonDecode(listBody) as Map<String, dynamic>;
        final messages = (decoded['messages'] as List<dynamic>? ?? [])
            .cast<Map<String, dynamic>>();

        for (final msg in messages) {
          if (toEmail != null && !_matchesRecipient(msg, toEmail)) continue;

          final id = msg['ID'] as String?;
          if (id == null) continue;

          final code = await _fetchCodeFromMessage(client, id);
          if (code != null) return code;
        }
      }

      await Future<void>.delayed(pollInterval);
    }
    throw MailpitTimeoutException(
      'No OTP email arrived for '
      '${toEmail ?? "(any recipient)"} within $timeout',
    );
  } finally {
    client.close(force: true);
  }
}

bool _matchesRecipient(Map<String, dynamic> msg, String toEmail) {
  final to = msg['To'] as List<dynamic>? ?? [];
  return to.any((entry) {
    final address = (entry as Map<String, dynamic>)['Address'] as String?;
    return address?.toLowerCase() == toEmail.toLowerCase();
  });
}

Future<String?> _fetchCodeFromMessage(HttpClient client, String id) async {
  final uri = Uri.parse('$kMailpitBaseUrl/api/v1/message/$id');
  final req = await client.getUrl(uri);
  final res = await req.close();
  final body = await res.transform(utf8.decoder).join();
  if (res.statusCode != 200) return null;

  final decoded = jsonDecode(body) as Map<String, dynamic>;
  final text = (decoded['Text'] as String?) ?? '';
  final html = (decoded['HTML'] as String?) ?? '';
  final haystack = '$text\n$html';

  // GoTrue's {{ .Token }} is a standalone 6-digit run — match on a word
  // boundary so we don't accidentally grab 6 digits out of a longer number
  // (e.g. a tracking id).
  final match = RegExp(r'(?<!\d)(\d{6})(?!\d)').firstMatch(haystack);
  return match?.group(1);
}
