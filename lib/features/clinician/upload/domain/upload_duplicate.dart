import 'attachment_upload.dart';

/// The verdict kind of the pre-upload duplicate check (quick task 260709-bs2). A
/// freshly-picked file is compared against the files ALREADY ON THIS VISIT (the
/// current encounter's DONE rows), and one of four outcomes applies:
///   • [none] — matches neither an existing name nor existing content → upload normally.
///   • [exactDuplicate] — SAME name AND SAME content → info dialog, no upload.
///   • [contentDuplicate] — SAME content, DIFFERENT name → warn (Add anyway = 2nd copy).
///   • [nameCollision] — SAME name, DIFFERENT content → prompt to rename, then re-check.
enum UploadDuplicateKind { none, exactDuplicate, contentDuplicate, nameCollision }

/// The result of [classifyUpload]: the [kind] and, when a match was found, the existing
/// DONE row it matched ([match]) — used by the dialog copy (e.g. the other file's name).
class UploadDuplicateVerdict {
  const UploadDuplicateVerdict(this.kind, [this.match]);

  final UploadDuplicateKind kind;

  /// The already-on-this-visit row that triggered the verdict; null for [none].
  final AttachmentUpload? match;
}

/// Normalizes a file name for comparison: trimmed, lower-cased (a rename that differs
/// only in case/whitespace is still "the same name" for collision purposes).
String _normName(String name) => name.trim().toLowerCase();

/// Classifies a freshly-picked file (its stored-bytes [sha256] + display [fileName])
/// against the files already on this visit ([existing]). PURE — no Flutter / Supabase
/// imports, fully unit-testable.
///
/// Content identity = the sha256 of the STORED bytes (raw for PDFs, post-compression
/// for images), so it matches exactly the bytes the server would store and de-dupe by.
///
/// Only DONE rows count (an in-flight/failed row is not yet "on the visit"). A row with
/// a null sha256 (a legacy/loaded row of unknown digest) can only trigger a name
/// collision — never a false content match. Precedence is deterministic:
///   (a) same content AND same name → [exactDuplicate];
///   (b) same content (any name)    → [contentDuplicate];
///   (c) same name (any content)    → [nameCollision];
///   (d) otherwise                  → [none].
UploadDuplicateVerdict classifyUpload({
  required String sha256,
  required String fileName,
  required Iterable<AttachmentUpload> existing,
}) {
  final pickedName = _normName(fileName);
  final done = existing.where((u) => u.isDone);

  AttachmentUpload? contentMatch;
  AttachmentUpload? nameMatch;

  for (final u in done) {
    final sameContent = u.sha256 != null && u.sha256 == sha256;
    final sameName = _normName(u.fileName) == pickedName;

    if (sameContent && sameName) {
      return UploadDuplicateVerdict(UploadDuplicateKind.exactDuplicate, u);
    }
    contentMatch ??= sameContent ? u : null;
    nameMatch ??= sameName ? u : null;
  }

  if (contentMatch != null) {
    return UploadDuplicateVerdict(UploadDuplicateKind.contentDuplicate, contentMatch);
  }
  if (nameMatch != null) {
    return UploadDuplicateVerdict(UploadDuplicateKind.nameCollision, nameMatch);
  }
  return const UploadDuplicateVerdict(UploadDuplicateKind.none);
}
