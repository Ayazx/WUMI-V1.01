import 'dart:typed_data';

/// The attachment category (D4-30) the clinician tags an upload with — maps to the
/// `api_create_upload_target` / `api_save_attachment` `p_category` wire value and the
/// composition ⑨ category chip. A patient PHOTO is a separate identity concern (it
/// updates the canonical `photo_path` pointer, not the attachments list), so it is
/// NOT one of these list categories.
enum UploadCategory {
  report('report'),
  scan('scan'),
  referral('referral'),
  other('other');

  const UploadCategory(this.wire);

  /// The value passed to the upload RPCs (`p_category => …`).
  final String wire;
}

/// The lifecycle of one file in the unified attachments list (composition ⑨): it
/// starts [compressing] (images only, brief), then [uploading] (a live progress
/// bar), then either [done] (a ✓) or [failed] (a retry affordance).
enum UploadStatus { compressing, uploading, done, failed }

/// One file the clinician is uploading to the encounter — a single row in the
/// composition ⑨ unified list. Completed files show ✓; in-progress files show a
/// live progress bar. Immutable plain DTO (the 04-03/04-04 codegen-compat
/// precedent — no `@freezed`/`.g.dart`).
class AttachmentUpload {
  const AttachmentUpload({
    required this.id,
    required this.fileName,
    required this.category,
    required this.status,
    this.sizeBytes,
    this.wasCompressed = false,
    this.progress = 0,
    this.attachmentId,
    this.errorKind,
    this.sha256,
    this.createdAt,
  });

  /// A client-local id for the list row (a fresh uuid/millis key per pick).
  final String id;

  /// The picked file's display name (e.g. `cbc-report.pdf`).
  final String fileName;

  /// The category chip this file was tagged with when added.
  final UploadCategory category;

  /// The current lifecycle step.
  final UploadStatus status;

  /// The uploaded byte length (post-compression for images); null while unknown.
  final int? sizeBytes;

  /// True for an image that was client-compressed before upload (drives the
  /// "compressed …" metadata line).
  final bool wasCompressed;

  /// The upload progress in [0, 1] while [status] is [UploadStatus.uploading].
  final double progress;

  /// The server attachment id once [UploadStatus.done] (null otherwise).
  final String? attachmentId;

  /// The localizable failure reason when [UploadStatus.failed] (null otherwise).
  final String? errorKind;

  /// The lower-cased sha256 hex of the STORED bytes (raw for PDFs, post-compression
  /// for images) — the content fingerprint the duplicate classifier content-matches a
  /// freshly-picked file against. Null for a legacy/loaded row whose digest is unknown
  /// (such a row can only trigger a name collision, never a content match).
  final String? sha256;

  /// When this file was added (DF-58) — drives the relative "added …" tag. For a loaded
  /// row it is the persisted `created_at` (`api_list_encounter_attachments`); for a row
  /// uploaded this session it is the client clock at add time (the save RPC returns no
  /// timestamp). Null when unknown → the row shows no time tag.
  final DateTime? createdAt;

  bool get isDone => status == UploadStatus.done;
  bool get isFailed => status == UploadStatus.failed;
  bool get isInFlight =>
      status == UploadStatus.compressing || status == UploadStatus.uploading;

  AttachmentUpload copyWith({
    UploadStatus? status,
    int? sizeBytes,
    bool? wasCompressed,
    double? progress,
    String? attachmentId,
    String? errorKind,
    String? sha256,
    DateTime? createdAt,
    bool clearError = false,
  }) =>
      AttachmentUpload(
        id: id,
        fileName: fileName,
        category: category,
        status: status ?? this.status,
        sizeBytes: sizeBytes ?? this.sizeBytes,
        wasCompressed: wasCompressed ?? this.wasCompressed,
        progress: progress ?? this.progress,
        attachmentId: attachmentId ?? this.attachmentId,
        errorKind: clearError ? null : (errorKind ?? this.errorKind),
        sha256: sha256 ?? this.sha256,
        createdAt: createdAt ?? this.createdAt,
      );
}

/// A picked file that has been PREPARED for upload — compressed (images) and hashed —
/// so its exact stored bytes + their sha256 are known BEFORE the duplicate check runs.
/// The rename loop swaps only the display name ([fileName]); the bytes/sha stay fixed.
class PreparedUpload {
  const PreparedUpload({
    required this.bytes,
    required this.sha256,
    required this.fileName,
    required this.mime,
    required this.ext,
    required this.wasCompressed,
    required this.category,
  });

  /// The exact bytes the server will store (post-compression for images).
  final Uint8List bytes;

  /// The lower-cased sha256 hex of [bytes] — the content identity used to de-dupe.
  final String sha256;

  /// The display name (the only field the rename loop changes).
  final String fileName;

  /// The stored mime (image/jpeg after compression; the source mime for a PDF).
  final String mime;

  /// The stored extension (jpg after compression; the source ext for a PDF).
  final String ext;

  /// True when the bytes were image-compressed before hashing.
  final bool wasCompressed;

  /// The category chip selected when the file was picked.
  final UploadCategory category;

  PreparedUpload copyWith({String? fileName}) => PreparedUpload(
        bytes: bytes,
        sha256: sha256,
        fileName: fileName ?? this.fileName,
        mime: mime,
        ext: ext,
        wasCompressed: wasCompressed,
        category: category,
      );
}

/// A picked file ready for the upload pipeline: the raw bytes + its display name +
/// mime + lower-cased extension. Images are compressed by the repository before
/// upload; PDFs pass through. Not persisted — a transient hand-off from the picker.
class PickedUpload {
  const PickedUpload({
    required this.bytes,
    required this.fileName,
    required this.mime,
    required this.ext,
    required this.isImage,
  });

  final Uint8List bytes;
  final String fileName;
  final String mime;
  final String ext;
  final bool isImage;
}
