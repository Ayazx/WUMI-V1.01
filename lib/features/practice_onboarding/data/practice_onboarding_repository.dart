import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../onboarding/data/w13_rpc.dart';

/// The applicant's credential review, as `api_get_my_practitioner_onboarding` returns it.
class PractitionerOnboarding {
  const PractitionerOnboarding({
    required this.status,
    required this.eligible,
    required this.practiceType,
    required this.decisionReason,
    required this.setupChecklist,
    required this.profilePublishStatus,
  });

  factory PractitionerOnboarding.fromJson(Map<String, dynamic> j) => PractitionerOnboarding(
        status: j['status'] as String? ?? 'not_started',
        eligible: j['eligible'] == true,
        practiceType: j['practice_type'] as String?,
        decisionReason: j['decision_reason'] as String?,
        setupChecklist: [
          for (final c in w13List(j['setup_checklist'])) (c['key'] as String? ?? '', c['done'] == true),
        ],
        profilePublishStatus: j['profile_publish_status'] as String?,
      );

  /// not_started | submitted | in_review | needs_info | approved | rejected | suspended | expired
  final String status;
  final bool eligible;
  final String? practiceType;
  final String? decisionReason;

  /// (key, done) for practice, hours, fee_and_modes, services, profile, publish.
  final List<(String, bool)> setupChecklist;
  final String? profilePublishStatus;

  /// The form is open before the first submission and when the reviewer asks for more.
  bool get canSubmit => eligible && (status == 'not_started' || status == 'needs_info');
}

/// Credential document kinds `api_create_credential_upload_target` accepts.
const List<String> kCredentialKinds = [
  'pmdc_certificate', 'degree', 'specialty_certificate', 'cnic_front', 'cnic_back', 'practice_photo',
];

/// MIME type by file extension, for the types the bucket accepts (else null).
String? credentialMime(String fileName) => switch (fileName.split('.').last.toLowerCase()) {
      'pdf' => 'application/pdf',
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => null,
    };

const int kCredentialMaxBytes = 10 * 1024 * 1024;

/// Writes bytes to `bucket/path` (the path the server minted).
typedef StorageUpload = Future<void> Function(String bucket, String path, Uint8List bytes, String mime);

class PracticeOnboardingRepository {
  PracticeOnboardingRepository(this._call, this._upload);

  final RpcCaller _call;
  final StorageUpload _upload;

  Future<PractitionerOnboarding> load() async =>
      PractitionerOnboarding.fromJson(await w13Rpc(_call, 'api_get_my_practitioner_onboarding'));

  /// Uploads one credential file and returns its document id. Size and type are
  /// checked here first so the applicant hears about them before any upload.
  Future<String> uploadCredential({
    required String kind,
    required String fileName,
    required Uint8List bytes,
  }) async {
    final mime = credentialMime(fileName);
    if (mime == null) throw const W13Failure('unsupported_mime');
    if (bytes.length > kCredentialMaxBytes) throw const W13Failure('file_too_large');
    final target = await w13Rpc(_call, 'api_create_credential_upload_target', {
      'p_kind': kind,
      'p_mime': mime,
      'p_size_bytes': bytes.length,
      'p_request_id': newRequestId(),
    });
    try {
      await _upload(target['bucket'] as String, target['path'] as String, bytes, mime);
    } on StorageException {
      throw const W13Failure('request_failed');
    }
    return target['document_id'] as String;
  }

  Future<void> submit(Map<String, dynamic> payload, String requestId) =>
      w13Rpc(_call, 'api_submit_practitioner_verification', {
        'p_payload': payload,
        'p_request_id': requestId,
      });
}

final practiceOnboardingRepositoryProvider = Provider<PracticeOnboardingRepository>((ref) {
  return PracticeOnboardingRepository(
    ref.watch(w13RpcCallerProvider),
    (bucket, path, bytes, mime) => ref
        .read(supabaseClientProvider)
        .storage
        .from(bucket)
        .uploadBinary(path, bytes, fileOptions: FileOptions(contentType: mime)),
  );
});

final practitionerOnboardingProvider = FutureProvider.autoDispose<PractitionerOnboarding>(
  (ref) => ref.watch(practiceOnboardingRepositoryProvider).load(),
);

/// PMDC number as the server normalises it (trim, upper case, no spaces),
/// or null when it cannot be one.
String? normalizePmdcNumber(String raw) {
  final v = raw.trim().toUpperCase().replaceAll(RegExp(r'\s'), '');
  return RegExp(r'^[0-9]{3,7}(-[0-9A-Z]{1,3}){0,2}$').hasMatch(v) ? v : null;
}
