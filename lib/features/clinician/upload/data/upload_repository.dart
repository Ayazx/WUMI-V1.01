import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/net/offline_detection.dart';
import '../domain/attachment_upload.dart';

/// The distinct server/connectivity failure the upload flow can hit — the screen
/// maps each to its own localized message (04-UI-SPEC §9): a file over the cap is
/// [tooLarge]; an upload on a finalized/other encounter is [locked]
/// (linked_encounter_locked_or_invalid); a missing encounter is [notFound]; a
/// capability/consent failure is [permissionDenied]; a server-integrity rejection
/// (path/reservation/object mismatch) is [integrity]; a connectivity failure is
/// [offline].
enum UploadErrorKind {
  offline,
  tooLarge,
  locked,
  notFound,
  permissionDenied,
  integrity,
  generic,
}

/// A typed upload failure carrying the [UploadErrorKind] the screen localizes.
class UploadException implements Exception {
  const UploadException(this.kind);

  final UploadErrorKind kind;

  @override
  String toString() => 'UploadException(${kind.name})';
}

/// Thin wrapper over the write-Storage flow (…0063, FILE-01/02) — NO business
/// logic, NO Riverpod (mirrors [OrderRepository]). Every upload is the SERVER-
/// RESERVED, SERVER-VERIFIED pipeline: compress (images) → cap → sha256 →
/// `api_create_upload_target` (the server MINTS the path) → `createSignedUploadUrl`
/// → `uploadBinaryToSignedUrl` → `api_save_attachment` (the server VERIFIES the
/// uploaded object against storage.objects + the reservation). The client NEVER
/// invents a Storage path. Viewing reuses the Phase-3 `ReportsRepository` verbatim.
class UploadRepository {
  UploadRepository(this._supabase);

  final SupabaseClient _supabase;

  /// The private bucket the object bytes live in (…0053). Never public.
  static const String _bucket = 'reports';

  /// The client-side size cap (~10 MB); re-validated server-side (belt, T-04-26).
  static const int kMaxUploadBytes = 10 * 1024 * 1024;

  /// The client compression recipe (RESEARCH Don't-Hand-Roll): longest side
  /// ~1600px, JPEG quality 75 — the mandated bandwidth win before every image
  /// upload. The real compress runs on-device; these are the locked recipe values.
  static const int kCompressMaxDimension = 1600;
  static const int kCompressQuality = 75;

  /// True iff [sizeBytes] exceeds the ~10 MB cap (rejected client-side).
  static bool exceedsSizeCap(int sizeBytes) => sizeBytes > kMaxUploadBytes;

  /// The lower-cased sha256 hex of [bytes] — the SAME digest the server de-dupes
  /// by (patient, sha256). Pure; used both for the RPC args and the widget test.
  static String sha256Hex(Uint8List bytes) => sha256.convert(bytes).toString();

  /// Compresses image [bytes] to ~1600px / q75 (the mandated recipe) before
  /// upload. Throws [UploadException] (generic) if the encoder yields nothing (an
  /// unreadable/unsupported image).
  Future<Uint8List> compressImage(Uint8List bytes) async {
    final out = await FlutterImageCompress.compressWithList(
      bytes,
      minWidth: kCompressMaxDimension,
      minHeight: kCompressMaxDimension,
      quality: kCompressQuality,
    );
    if (out.isEmpty) throw const UploadException(UploadErrorKind.generic);
    return out;
  }

  /// Uploads a clinical attachment ([category] report/scan/referral/other) for
  /// [patientId] within the in-progress [encounterId]. The full server-reserved,
  /// server-verified pipeline; returns the new attachment id (or the existing id
  /// on an sha256 de-dupe). Rejects a > ~10 MB payload client-side FIRST.
  ///
  /// [allowDuplicate] threads `p_allow_duplicate` to the save RPC — when true the
  /// server SKIPS the sha256 de-dupe so identical bytes create a genuine second copy
  /// (the "Add anyway" Case 2). [precomputedSha256] reuses a hash the caller already
  /// computed on the SAME (compressed) bytes — so the digest is never computed twice.
  Future<String> uploadAttachment({
    required String patientId,
    required String encounterId,
    required String categoryWire,
    required Uint8List bytes,
    required String mime,
    required String ext,
    String? title,
    bool allowDuplicate = false,
    String? precomputedSha256,
  }) async {
    if (exceedsSizeCap(bytes.length)) {
      throw const UploadException(UploadErrorKind.tooLarge);
    }
    final sha = precomputedSha256 ?? sha256Hex(bytes);
    try {
      // (1) The SERVER mints the path + reserves the expected metadata (never
      //     trust the client for <patient_id>/… — T-04-25).
      final path = await _supabase.rpc('api_create_upload_target', params: {
        'p_patient_id': patientId,
        'p_ext': ext,
        'p_mime': mime,
        'p_size': bytes.length,
        'p_sha256': sha,
        'p_encounter_id': encounterId,
        'p_category': categoryWire,
      }) as String;

      // (2) Mint a signed UPLOAD url for the reserved path + upload the bytes; the
      //     storage.objects INSERT policy re-gates foldername()[1] independently.
      final signed =
          await _supabase.storage.from(_bucket).createSignedUploadUrl(path);
      await _supabase.storage.from(_bucket).uploadBinaryToSignedUrl(
            path,
            signed.token,
            bytes,
            FileOptions(contentType: mime),
          );

      // (3) Record the metadata — the server VERIFIES the object against
      //     storage.objects + the reservation before writing the row (T-04-49).
      final id = await _supabase.rpc('api_save_attachment', params: {
        'p_patient_id': patientId,
        'p_path': path,
        'p_mime': mime,
        'p_size': bytes.length,
        'p_sha256': sha,
        'p_encounter_id': encounterId,
        'p_category': categoryWire,
        'p_title': title,
        'p_allow_duplicate': allowDuplicate,
      }) as String;
      return id;
    } on PostgrestException catch (e) {
      throw UploadException(_kindFor(e.message));
    } on StorageException {
      throw const UploadException(UploadErrorKind.generic);
    } catch (e) {
      if (looksOffline(e)) throw const UploadException(UploadErrorKind.offline);
      rethrow;
    }
  }

  /// Sets/changes the patient's canonical photo (D4-09) via the SAME reserved,
  /// verified pipeline (category `photo`, no encounter). Written identically by the
  /// provider (treatment grant) and the patient (self); the server updates the
  /// canonical `patients.fhir_extensions->>'photo_path'` pointer. Returns the
  /// server-minted object path (so the caller can render it via a signed URL).
  Future<String> setPatientPhoto({
    required String patientId,
    required Uint8List bytes,
    required String mime,
    required String ext,
  }) async {
    if (exceedsSizeCap(bytes.length)) {
      throw const UploadException(UploadErrorKind.tooLarge);
    }
    final sha = sha256Hex(bytes);
    try {
      final path = await _supabase.rpc('api_create_upload_target', params: {
        'p_patient_id': patientId,
        'p_ext': ext,
        'p_mime': mime,
        'p_size': bytes.length,
        'p_sha256': sha,
        'p_encounter_id': null,
        'p_category': 'photo',
      }) as String;

      final signed =
          await _supabase.storage.from(_bucket).createSignedUploadUrl(path);
      await _supabase.storage.from(_bucket).uploadBinaryToSignedUrl(
            path,
            signed.token,
            bytes,
            FileOptions(contentType: mime),
          );

      await _supabase.rpc('api_save_attachment', params: {
        'p_patient_id': patientId,
        'p_path': path,
        'p_mime': mime,
        'p_size': bytes.length,
        'p_sha256': sha,
        'p_encounter_id': null,
        'p_category': 'photo',
        'p_title': null,
      });
      return path;
    } on PostgrestException catch (e) {
      throw UploadException(_kindFor(e.message));
    } on StorageException {
      throw const UploadException(UploadErrorKind.generic);
    } catch (e) {
      if (looksOffline(e)) throw const UploadException(UploadErrorKind.offline);
      rethrow;
    }
  }

  /// Mints a short-TTL signed URL for a private-bucket [path] (viewing a photo /
  /// thumbnail). The storage.objects SELECT policy re-gates the mint on
  /// foldername()[1] = the caller's own patient id (a non-owner is denied).
  Future<String> signedUrlForPath(String path) async {
    try {
      return await _supabase.storage.from(_bucket).createSignedUrl(path, 60);
    } on StorageException {
      throw const UploadException(UploadErrorKind.generic);
    } catch (e) {
      if (looksOffline(e)) throw const UploadException(UploadErrorKind.offline);
      rethrow;
    }
  }

  /// Loads the [encounterId]'s already-saved attachments (the View-files READ path,
  /// …0070 `api_list_encounter_attachments`) and maps each to a DONE
  /// [AttachmentUpload] carrying its server attachment id — so the screen shows
  /// existing files as ✓ rows and can open them. The RPC derives ownership FROM the
  /// encounter and gates the cross-actor read (the client never trusts a patient id);
  /// a not-authorized / offline failure surfaces as an [UploadException] (mirrors
  /// [uploadAttachment]'s convention). Newest-first (the RPC orders by created_at DESC).
  Future<List<AttachmentUpload>> listEncounterAttachments(
      String encounterId) async {
    try {
      final rows = await _supabase.rpc(
        'api_list_encounter_attachments',
        params: {'p_encounter_id': encounterId},
      ) as List<dynamic>;
      return rows
          .cast<Map<String, dynamic>>()
          .map(_attachmentFromRow)
          .toList(growable: false);
    } on PostgrestException catch (e) {
      throw UploadException(_kindFor(e.message));
    } catch (e) {
      if (looksOffline(e)) throw const UploadException(UploadErrorKind.offline);
      rethrow;
    }
  }

  /// Maps one `api_list_encounter_attachments` row → a DONE [AttachmentUpload]. The
  /// display name is the persisted `title` when present, else a synthesized
  /// `Category.ext` (legacy rows carried no filename — new uploads now persist one).
  static AttachmentUpload _attachmentFromRow(Map<String, dynamic> row) {
    final id = row['id'] as String;
    final category = _categoryFromWire(row['category'] as String?);
    final mime = row['mime'] as String?;
    final title = row['title'] as String?;
    final fileName = (title != null && title.trim().isNotEmpty)
        ? title
        : _synthesizedName(category, mime);
    return AttachmentUpload(
      id: id,
      fileName: fileName,
      category: category,
      status: UploadStatus.done,
      sizeBytes: (row['size_bytes'] as num?)?.toInt(),
      attachmentId: id,
      // The content fingerprint (…0071) so a loaded row can content-match a re-pick.
      sha256: row['sha256'] as String?,
      // The persisted add-time (…0070 `created_at`, an ISO-8601 timestamptz) → the
      // relative "added …" tag (DF-58). Tolerant of a null/absent value.
      createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
    );
  }

  /// Parses a `category` wire value back to its [UploadCategory] (unknown → other).
  static UploadCategory _categoryFromWire(String? wire) =>
      UploadCategory.values.firstWhere(
        (c) => c.wire == wire,
        orElse: () => UploadCategory.other,
      );

  /// A display name for a null-title row: `Category.ext` (ext derived from the mime).
  static String _synthesizedName(UploadCategory category, String? mime) {
    final label = switch (category) {
      UploadCategory.report => 'Report',
      UploadCategory.scan => 'Scan',
      UploadCategory.referral => 'Referral',
      UploadCategory.other => 'File',
    };
    return '$label.${_extFromMime(mime)}';
  }

  /// The file extension implied by [mime] (for the synthesized name + the OS-viewer
  /// temp-file key). `bin` when unknown.
  static String _extFromMime(String? mime) => switch (mime) {
        'application/pdf' => 'pdf',
        'image/jpeg' => 'jpg',
        'image/png' => 'png',
        'image/webp' => 'webp',
        'image/gif' => 'gif',
        _ => 'bin',
      };

  UploadErrorKind _kindFor(String message) {
    if (message.contains('file_too_large')) return UploadErrorKind.tooLarge;
    if (message.contains('linked_encounter_locked_or_invalid')) {
      return UploadErrorKind.locked;
    }
    if (message.contains('encounter_not_found')) return UploadErrorKind.notFound;
    if (message.contains('not_authorized')) {
      return UploadErrorKind.permissionDenied;
    }
    if (message.contains('path_patient_mismatch') ||
        message.contains('unreserved_path') ||
        message.contains('object_not_found') ||
        message.contains('object_metadata_mismatch')) {
      return UploadErrorKind.integrity;
    }
    return UploadErrorKind.generic;
  }
}
