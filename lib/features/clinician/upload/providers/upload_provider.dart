import 'dart:typed_data';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/auth/supabase_provider.dart';
import '../data/upload_repository.dart';
import '../domain/attachment_upload.dart';

part 'upload_provider.g.dart';

/// The identifying argument for one upload surface (the family key): the in-progress
/// [encounterId] the files attach to + the [patientId] the server verifies the path
/// against (both are threaded from the record action row / debug menu).
typedef UploadArgs = ({String encounterId, String patientId});

/// The injectable [UploadRepository]. keepAlive — the shared convention.
@Riverpod(keepAlive: true)
UploadRepository uploadRepository(Ref ref) =>
    UploadRepository(ref.watch(supabaseClientProvider));

/// The immutable state of the composition ⑨ unified attachments list: the currently
/// selected category chip + the ordered list of uploads (each with its own ✓/progress
/// status). [lastError] pulses the last localizable failure kind for a SnackBar.
class UploadListState {
  const UploadListState({
    this.category = UploadCategory.report,
    this.uploads = const [],
    this.lastError,
  });

  final UploadCategory category;
  final List<AttachmentUpload> uploads;
  final UploadErrorKind? lastError;

  int get doneCount => uploads.where((u) => u.isDone).length;

  UploadListState copyWith({
    UploadCategory? category,
    List<AttachmentUpload>? uploads,
    UploadErrorKind? lastError,
    bool clearError = false,
  }) =>
      UploadListState(
        category: category ?? this.category,
        uploads: uploads ?? this.uploads,
        lastError: clearError ? null : (lastError ?? this.lastError),
      );
}

/// Drives the composition ⑨ unified attachments list (FILE-01/02). Online-only (a
/// clinical upload needs a connection, D4-32). Each picked file runs the server-
/// reserved, server-verified pipeline: (optional) compress → cap → reserve → sign →
/// upload → save; the list row transitions compressing → uploading → done/failed and
/// the whole list is seen together. The compressed bytes are held for a retry.
@riverpod
class UploadNotifier extends _$UploadNotifier {
  late UploadArgs _args;

  /// The compressed, cap-checked bytes per row id — kept so a failed upload can be
  /// retried without re-picking (cleared on success).
  final Map<String, _RowPayload> _payloads = {};

  @override
  UploadListState build(UploadArgs args) {
    _args = args;
    ref.onDispose(_payloads.clear);
    // Load the encounter's already-saved attachments (the View-files read path,
    // …0070) as done (✓) rows — one-shot, off the synchronous build frame. A
    // failure surfaces via lastError and leaves the list empty (never throws).
    Future.microtask(_loadExisting);
    return const UploadListState();
  }

  /// One-shot loader: fetch the encounter's saved attachments and MERGE them into the
  /// list, deduped by attachmentId (a loaded row is added only when no current row
  /// already carries that attachmentId — so a just-uploaded file never doubles).
  Future<void> _loadExisting() async {
    if (!ref.mounted) return;
    try {
      final existing = await ref
          .read(uploadRepositoryProvider)
          .listEncounterAttachments(_args.encounterId);
      if (!ref.mounted) return;
      final currentIds = {
        for (final u in state.uploads)
          if (u.attachmentId != null) u.attachmentId,
      };
      state = state.copyWith(uploads: [
        ...state.uploads,
        for (final row in existing)
          if (!currentIds.contains(row.attachmentId)) row,
      ]);
    } on UploadException catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(lastError: e.kind);
    }
  }

  void setCategory(UploadCategory category) =>
      state = state.copyWith(category: category, clearError: true);

  /// Compresses (images) + hashes a picked file so its exact STORED bytes + their sha256
  /// are known BEFORE the duplicate check runs. A PDF passes through unchanged; an image
  /// is compressed to the ~1600/q75 recipe → JPEG (the bandwidth win, D4-29). Throws
  /// [UploadException] (tooLarge on a > ~10 MB payload after compression; generic on an
  /// unreadable image) — the screen SnackBars it and adds NO phantom row (nothing was
  /// committed to the list yet). Reuses the repository's compress + hash (no duplication).
  Future<PreparedUpload> prepareUpload(PickedUpload picked) async {
    final repo = ref.read(uploadRepositoryProvider);
    Uint8List bytes = picked.bytes;
    var mime = picked.mime;
    var ext = picked.ext;
    var wasCompressed = false;

    if (picked.isImage) {
      bytes = await repo.compressImage(picked.bytes); // may throw UploadException
      mime = 'image/jpeg';
      ext = 'jpg';
      wasCompressed = true;
    }

    // Cap AFTER compression (belt to the server, T-04-26).
    if (UploadRepository.exceedsSizeCap(bytes.length)) {
      throw const UploadException(UploadErrorKind.tooLarge);
    }

    return PreparedUpload(
      bytes: bytes,
      sha256: UploadRepository.sha256Hex(bytes),
      fileName: picked.fileName,
      mime: mime,
      ext: ext,
      wasCompressed: wasCompressed,
      category: state.category,
    );
  }

  /// Adds a PREPARED file to the list as an uploading row and runs the (reserve → sign →
  /// upload → save) pipeline for it — WITHOUT re-compressing or re-hashing (the digest was
  /// computed once in [prepareUpload]). [allowDuplicate] threads through to the save RPC so
  /// a deliberate second copy (Case 2 "Add anyway") is NOT de-duped on the server.
  Future<void> addPrepared(PreparedUpload p, {bool allowDuplicate = false}) async {
    final id = '${DateTime.now().microsecondsSinceEpoch}-${p.fileName}';
    final row = AttachmentUpload(
      id: id,
      fileName: p.fileName,
      category: p.category,
      status: UploadStatus.uploading,
      sizeBytes: p.bytes.length,
      wasCompressed: p.wasCompressed,
      sha256: p.sha256,
      // The save RPC returns no timestamp, so a row uploaded this session stamps the
      // client clock at add time for its relative "added …" tag (DF-58).
      createdAt: DateTime.now(),
    );
    final payload = _RowPayload(
      bytes: p.bytes,
      mime: p.mime,
      ext: p.ext,
      category: p.category,
      // Persist the (possibly renamed) display name so future View-files lists carry it.
      title: p.fileName,
      sha256: p.sha256,
      allowDuplicate: allowDuplicate,
    );
    _payloads[id] = payload;
    state = state.copyWith(uploads: [...state.uploads, row], clearError: true);
    await _upload(id, payload);
  }

  /// Adds a picked file to the list and runs the upload pipeline for it (prepare →
  /// upload). Retained as the provider-test entry point; the screen instead calls
  /// [prepareUpload] + [addPrepared] so it can classify BEFORE committing a row.
  Future<void> addAndUpload(PickedUpload picked) async {
    final p = await prepareUpload(picked);
    await addPrepared(p);
  }

  /// Retries a failed row from its stored (already-compressed) bytes.
  Future<void> retry(String id) async {
    final payload = _payloads[id];
    if (payload == null) return;
    _patch(id, (r) => r.copyWith(status: UploadStatus.uploading, clearError: true));
    await _upload(id, payload);
  }

  Future<void> _upload(String id, _RowPayload payload) async {
    final repo = ref.read(uploadRepositoryProvider);
    try {
      final attId = await repo.uploadAttachment(
        patientId: _args.patientId,
        encounterId: _args.encounterId,
        categoryWire: payload.category.wire,
        bytes: payload.bytes,
        mime: payload.mime,
        ext: payload.ext,
        title: payload.title,
        allowDuplicate: payload.allowDuplicate,
        precomputedSha256: payload.sha256,
      );
      if (!ref.mounted) return;
      _payloads.remove(id);
      // Mark this row done + carry the attachmentId (and its sha256, so an immediate
      // re-pick is detectable), AND collapse any OTHER row that already carries the same
      // attachmentId (a default re-upload of identical bytes returns the existing id via
      // the server sha256 de-dupe — keep the fresh row, drop the earlier loaded duplicate
      // so the list can never double). An allowDuplicate upload gets a NEW id → no collapse.
      final collapsed = <AttachmentUpload>[];
      for (final u in state.uploads) {
        if (u.id == id) {
          collapsed.add(u.copyWith(
              status: UploadStatus.done,
              attachmentId: attId,
              sha256: payload.sha256));
        } else if (u.attachmentId == attId) {
          continue; // drop the earlier row that shares this attachmentId
        } else {
          collapsed.add(u);
        }
      }
      state = state.copyWith(uploads: collapsed);
    } on UploadException catch (e) {
      if (!ref.mounted) return;
      _fail(id, e.kind);
    }
  }

  void _fail(String id, UploadErrorKind kind) {
    _patch(id, (r) => r.copyWith(status: UploadStatus.failed, errorKind: kind.name));
    state = state.copyWith(lastError: kind);
  }

  void _patch(String id, AttachmentUpload Function(AttachmentUpload) f) {
    state = state.copyWith(
      uploads: [
        for (final u in state.uploads) u.id == id ? f(u) : u,
      ],
    );
  }
}

/// The retained payload for a row (compressed bytes + resolved mime/ext/category) so
/// a failed upload can be retried without re-picking.
class _RowPayload {
  const _RowPayload({
    required this.bytes,
    required this.mime,
    required this.ext,
    required this.category,
    required this.title,
    required this.sha256,
    required this.allowDuplicate,
  });

  final Uint8List bytes;
  final String mime;
  final String ext;
  final UploadCategory category;

  /// The picked display name — threaded to `api_save_attachment`'s `p_title` so a
  /// future View-files list shows a real filename.
  final String title;

  /// The compute-once sha256 of the stored bytes — passed as `precomputedSha256` so the
  /// digest is never re-hashed (and carried onto the done row for immediate re-pick match).
  final String sha256;

  /// True for a deliberate "Add anyway" second copy (Case 2) — threaded to the save RPC's
  /// `p_allow_duplicate` so identical bytes are NOT de-duped on the server.
  final bool allowDuplicate;
}
