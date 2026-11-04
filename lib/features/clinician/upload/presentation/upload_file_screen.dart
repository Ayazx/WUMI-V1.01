import '../../../../core/l10n/app_date_format.dart';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/theme/app_theme_extension.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../reports/data/reports_repository.dart';
import '../../../reports/domain/report_attachment.dart';
import '../../../reports/presentation/report_viewer_screen.dart';
import '../../../reports/providers/reports_provider.dart';
import '../data/upload_repository.dart';
import '../domain/attachment_upload.dart';
import '../domain/relative_time.dart';
import '../domain/upload_duplicate.dart';
import '../providers/upload_provider.dart';

/// The file-upload screen (FILE-01/02, approved composition ⑨) — a **B + A hybrid**:
/// a Calm-Clinical category selector + "Add file" action above **one unified
/// attachments list** where completed files show a ✓ and in-progress files show a
/// live progress bar — add several, seen together. Compress (~1600/q75) → cap
/// (~10 MB) → sha256 de-dupe → server-generated path (never client-trusted); viewing
/// reuses the Phase-3 signed-URL viewer. Tokens-only, light + dark AA.
class UploadFileScreen extends ConsumerWidget {
  const UploadFileScreen({
    super.key,
    required this.encounterId,
    required this.patientId,
  });

  /// The in-progress encounter the files attach to (the server derives ownership
  /// FROM it + asserts it is in-progress).
  final String encounterId;

  /// The patient the server verifies the minted path against (path root = this id).
  final String patientId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final args = (encounterId: encounterId, patientId: patientId);
    final state = ref.watch(uploadProvider(args));
    final notifier = ref.read(uploadProvider(args).notifier);

    // Surface the last write failure as a SnackBar (the row keeps its retry state).
    ref.listen(uploadProvider(args), (prev, next) {
      if (next.lastError != null && next.lastError != prev?.lastError) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(_errorMessage(l10n, next.lastError!))),
          );
      }
    });

    return Scaffold(
      appBar: AppBar(title: Text(l10n.uploadTitle)),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsetsDirectional.all(context.wumiDimens.md),
          children: [
            // ── Category selector "What is this?" (Calm Clinical) ────────────
            Text(
              l10n.uploadCategoryQuestion,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: context.wumiColors.textSecondary,
              ),
            ),
            SizedBox(height: context.wumiDimens.xs),
            Wrap(
              spacing: context.wumiDimens.sm,
              runSpacing: context.wumiDimens.xs,
              children: [
                for (final c in UploadCategory.values)
                  _CategoryChip(
                    label: _categoryLabel(l10n, c),
                    selected: state.category == c,
                    onTap: () => notifier.setCategory(c),
                  ),
              ],
            ),
            SizedBox(height: context.wumiDimens.md),

            // ── Add file (primary CTA) ───────────────────────────────────────
            _AddFileButton(
              onPickPdf: () => _pickPdf(context, ref, args),
              onPickCamera: () =>
                  _pickImage(context, ref, args, ImageSource.camera),
              onPickGallery: () =>
                  _pickImage(context, ref, args, ImageSource.gallery),
            ),
            SizedBox(height: context.wumiDimens.md),

            // ── The unified attachments list (✓ done / live progress) ────────
            if (state.uploads.isEmpty)
              _EmptyState()
            else ...[
              Row(
                children: [
                  Icon(
                    Symbols.attach_file,
                    size: 16,
                    color: context.wumiColors.textSecondary,
                  ),
                  SizedBox(width: context.wumiDimens.xs),
                  Text(
                    l10n.uploadOnEncounter(state.uploads.length),
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: context.wumiColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              SizedBox(height: context.wumiDimens.sm),
              for (final u in state.uploads)
                Padding(
                  padding: EdgeInsetsDirectional.only(
                    bottom: context.wumiDimens.sm,
                  ),
                  child: _UploadRow(
                    upload: u,
                    onRetry: () => notifier.retry(u.id),
                    // A done row with a server attachment id is tappable → opens via
                    // the reused reports viewer flow (signed URL → OS viewer → in-app
                    // fallback). In-flight/failed rows stay non-tappable.
                    onOpen: (u.isDone && u.attachmentId != null)
                        ? () => _openAttachment(context, ref, u)
                        : null,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  // ── Pickers ────────────────────────────────────────────────────────────────

  Future<void> _pickPdf(
    BuildContext context,
    WidgetRef ref,
    UploadArgs args,
  ) async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.first;
    final bytes = file.bytes;
    if (bytes == null) return;
    if (!context.mounted) return;
    await _prepareThenClassify(
      context,
      ref,
      args,
      PickedUpload(
        bytes: bytes,
        fileName: file.name,
        mime: 'application/pdf',
        ext: 'pdf',
        isImage: false,
      ),
    );
  }

  Future<void> _pickImage(
    BuildContext context,
    WidgetRef ref,
    UploadArgs args,
    ImageSource source,
  ) async {
    final picked = await ImagePicker().pickImage(
      source: source,
      maxWidth: 2400,
    );
    if (picked == null) return;
    final Uint8List bytes = await picked.readAsBytes();
    final ext = _extOf(picked.name);
    if (!context.mounted) return;
    await _prepareThenClassify(
      context,
      ref,
      args,
      PickedUpload(
        bytes: bytes,
        fileName: picked.name,
        // Compression normalizes to JPEG; the pre-compress mime is indicative.
        mime: ext == 'png' ? 'image/png' : 'image/jpeg',
        ext: ext,
        isImage: true,
      ),
    );
  }

  /// Shared entry: PREPARE the picked file (compress + hash → its exact stored bytes
  /// and sha256), SnackBar any pre-upload failure (a too-large / unreadable image adds
  /// no phantom row), then classify it against the files already on this visit.
  Future<void> _prepareThenClassify(
    BuildContext context,
    WidgetRef ref,
    UploadArgs args,
    PickedUpload picked,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final notifier = ref.read(uploadProvider(args).notifier);
    final PreparedUpload prepared;
    try {
      prepared = await notifier.prepareUpload(picked);
    } on UploadException catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(_errorMessage(l10n, e.kind))));
      return;
    }
    if (!context.mounted) return;
    await _classifyAndHandle(context, ref, args, prepared);
  }

  /// Classifies [prepared] against the visit's existing DONE rows and applies the three
  /// duplicate rules BEFORE uploading (composition ⑨, standard Material AlertDialogs,
  /// tokens-only, light + dark AA):
  ///   • none            → upload normally.
  ///   • exactDuplicate  → info dialog, no upload.
  ///   • contentDuplicate → warn; "Add anyway" uploads a genuine second copy.
  ///   • nameCollision   → prompt to rename, then RE-RUN the check with the new name.
  Future<void> _classifyAndHandle(
    BuildContext context,
    WidgetRef ref,
    UploadArgs args,
    PreparedUpload prepared,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final notifier = ref.read(uploadProvider(args).notifier);
    final verdict = classifyUpload(
      sha256: prepared.sha256,
      fileName: prepared.fileName,
      existing: ref.read(uploadProvider(args)).uploads,
    );

    switch (verdict.kind) {
      case UploadDuplicateKind.none:
        await notifier.addPrepared(prepared);

      case UploadDuplicateKind.exactDuplicate:
        await showDialog<void>(
          context: context,
          builder: (dctx) => AlertDialog(
            title: Text(l10n.uploadDuplicateExactTitle),
            content: Text(l10n.uploadDuplicateExactBody),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dctx).pop(),
                child: Text(l10n.uploadDialogOk),
              ),
            ],
          ),
        );

      case UploadDuplicateKind.contentDuplicate:
        final addAnyway = await showDialog<bool>(
          context: context,
          builder: (dctx) => AlertDialog(
            title: Text(l10n.uploadDuplicateContentTitle),
            content: Text(
              l10n.uploadDuplicateContentBody(verdict.match!.fileName),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dctx).pop(false),
                child: Text(l10n.commonCancel),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dctx).pop(true),
                child: Text(l10n.uploadDuplicateAddAnyway),
              ),
            ],
          ),
        );
        if (addAnyway == true) {
          if (!context.mounted) return;
          await notifier.addPrepared(prepared, allowDuplicate: true);
        }

      case UploadDuplicateKind.nameCollision:
        final rename = await showDialog<bool>(
          context: context,
          builder: (dctx) => AlertDialog(
            title: Text(l10n.uploadDuplicateNameTitle),
            content: Text(l10n.uploadDuplicateNameBody(prepared.fileName)),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dctx).pop(false),
                child: Text(l10n.commonCancel),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dctx).pop(true),
                child: Text(l10n.uploadRename),
              ),
            ],
          ),
        );
        if (rename != true) return;
        if (!context.mounted) return;
        final newName = await _promptRename(context, prepared.fileName);
        if (newName == null) return;
        if (!context.mounted) return;
        // Re-run the SAME classification with the new name (a unique name → uploads;
        // a fresh collision → re-dialogs). Preserve the extension for the viewer.
        await _classifyAndHandle(
          context,
          ref,
          args,
          prepared.copyWith(fileName: _ensureExt(newName, prepared.ext)),
        );
    }
  }

  /// A single-field rename dialog pre-filled with [currentName]. Returns the trimmed new
  /// name, or null on cancel / a blank entry (which keeps the original file untouched).
  ///
  /// The controller lives inside [_RenameDialog] (a StatefulWidget) so it is disposed when
  /// the dialog route unmounts — NOT synchronously here. Disposing it here right after
  /// `showDialog` returns races the dialog's exit animation: the caller immediately
  /// re-classifies + uploads → a frame is drawn while the rename dialog is still
  /// transitioning out, the animating TextField re-listens to the disposed controller, and
  /// `debugAssertNotDisposed` trips (the red-screen "_dependents.isEmpty" cascade).
  Future<String?> _promptRename(
    BuildContext context,
    String currentName,
  ) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(initialName: currentName),
    );
    if (result == null) return null;
    final trimmed = result.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// Re-appends `.ext` when a rename dropped it, so the stored title keeps a sensible
  /// extension for the reused viewer's mime inference. No-op when [ext] is empty.
  static String _ensureExt(String name, String ext) {
    if (ext.isEmpty) return name;
    return name.toLowerCase().endsWith('.${ext.toLowerCase()}')
        ? name
        : '$name.$ext';
  }

  static String _extOf(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return 'jpg';
    return name.substring(dot + 1).toLowerCase();
  }

  static String _categoryLabel(AppLocalizations l10n, UploadCategory c) =>
      switch (c) {
        UploadCategory.report => l10n.uploadCategoryReport,
        UploadCategory.scan => l10n.uploadCategoryScan,
        UploadCategory.referral => l10n.uploadCategoryReferral,
        UploadCategory.other => l10n.uploadCategoryOther,
      };

  static String _errorMessage(AppLocalizations l10n, UploadErrorKind kind) =>
      switch (kind) {
        UploadErrorKind.tooLarge => l10n.uploadErrorTooLarge,
        UploadErrorKind.offline => l10n.uploadErrorOffline,
        UploadErrorKind.locked => l10n.uploadErrorLocked,
        UploadErrorKind.notFound => l10n.uploadErrorGeneric,
        UploadErrorKind.permissionDenied => l10n.uploadErrorPermission,
        UploadErrorKind.integrity => l10n.uploadErrorIntegrity,
        UploadErrorKind.generic => l10n.uploadErrorGeneric,
      };

  /// Opens a saved (done) file — REUSES [ReportsRepository.openReport] verbatim (the
  /// cross-actor signed-URL mint is now gated by the …0070 storage SELECT policy). On
  /// a `needsInAppViewer` outcome it pushes the shared [ReportViewerScreen]; a failure
  /// surfaces the localized reports-open error as a SnackBar. No reinvented viewer.
  Future<void> _openAttachment(
    BuildContext context,
    WidgetRef ref,
    AttachmentUpload upload,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final report = ReportAttachment(
      id: upload.attachmentId!,
      title: upload.fileName,
      mime: _mimeForName(upload.fileName),
      sizeBytes: upload.sizeBytes,
    );
    try {
      final result = await ref
          .read(reportsRepositoryProvider)
          .openReport(report, errorMessage: l10n.reportsOpenError);
      if (!context.mounted) return;
      if (result.outcome == ReportOpenOutcome.needsInAppViewer) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                ReportViewerScreen(file: result.file, report: report),
          ),
        );
      }
    } on ReportsException catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// The IANA mime implied by a file name's extension (drives the viewer's
  /// image/PDF branch + the temp-file key). Null when unknown.
  static String? _mimeForName(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    return null;
  }
}

/// One selectable category chip (never color-only — the label carries the meaning).
class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final scheme = Theme.of(context).colorScheme;
    final dimens = context.wumiDimens;
    return Material(
      color: selected ? colors.primary : scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(color: selected ? colors.primary : colors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsetsDirectional.symmetric(
            horizontal: dimens.md,
            vertical: dimens.sm,
          ),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: selected ? scheme.onPrimary : colors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

/// The primary "Add file (PDF or photo)" action — opens a source sheet.
class _AddFileButton extends StatelessWidget {
  const _AddFileButton({
    required this.onPickPdf,
    required this.onPickCamera,
    required this.onPickGallery,
  });

  final VoidCallback onPickPdf;
  final VoidCallback onPickCamera;
  final VoidCallback onPickGallery;

  void _showSourceSheet(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Symbols.picture_as_pdf),
              title: Text(l10n.uploadSourcePdf),
              onTap: () {
                Navigator.of(sheetContext).pop();
                onPickPdf();
              },
            ),
            ListTile(
              leading: const Icon(Symbols.photo_camera),
              title: Text(l10n.uploadSourceCamera),
              onTap: () {
                Navigator.of(sheetContext).pop();
                onPickCamera();
              },
            ),
            ListTile(
              leading: const Icon(Symbols.photo_library),
              title: Text(l10n.uploadSourceGallery),
              onTap: () {
                Navigator.of(sheetContext).pop();
                onPickGallery();
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: FilledButton.icon(
        onPressed: () => _showSourceSheet(context),
        icon: const Icon(Symbols.add),
        label: Text(l10n.uploadAddFile),
      ),
    );
  }
}

/// One row in the unified list: an icon tile + file name + a metadata line that
/// doubles as the status (compressed size / "patient can see it" / "Uploading" /
/// error), and a trailing ✓ (done) · spinner/bar (in-flight) · retry (failed).
class _UploadRow extends StatelessWidget {
  const _UploadRow({required this.upload, required this.onRetry, this.onOpen});

  final AttachmentUpload upload;
  final VoidCallback onRetry;

  /// Tap-to-open for a saved (done) row; null → the row is inert (in-flight/failed).
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final scheme = Theme.of(context).colorScheme;
    final dimens = context.wumiDimens;
    final isPdf = upload.fileName.toLowerCase().endsWith('.pdf');

    // Material provides the surface fill + ink target; the inner Container carries the
    // (transparent-fill) border so the InkWell splash shows on a done, tappable row.
    return Material(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(dimens.radiusMd),
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        child: Container(
          padding: EdgeInsetsDirectional.all(dimens.sm + dimens.xs),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(dimens.radiusMd),
            border: Border.all(color: colors.border),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: colors.accentSoft,
                  borderRadius: BorderRadius.circular(dimens.radiusSm),
                ),
                child: Icon(
                  isPdf ? Symbols.picture_as_pdf : Symbols.image,
                  size: 20,
                  color: colors.primary,
                ),
              ),
              SizedBox(width: dimens.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // NO maxLines, NO ellipsis — the file name WRAPS. It is what
                    // identifies the attachment, and the row's ~204-228dp content
                    // column fits ~27-30 characters on a 360dp phone, so a real
                    // clinical name ('Ultrasound-Abdomen-Report-July-2026.pdf')
                    // lost exactly the trailing date/qualifier that tells two
                    // uploads on the same visit apart, while the generic prefix
                    // survived. Truncating a free-text NOTE preview is fine;
                    // truncating the thing the screen exists to list is not.
                    Text(
                      upload.fileName,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: dimens.xs),
                    Text(
                      _metaLine(l10n),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: upload.isFailed
                            ? scheme.error
                            : colors.textSecondary,
                      ),
                    ),
                    // The relative "added …" tag (DF-58) — shown once the file is saved;
                    // tap it to reveal the exact date + time. Only for a done row that
                    // carries a known add-time.
                    if (upload.isDone && upload.createdAt != null) ...[
                      SizedBox(height: dimens.xs),
                      _AddedTag(createdAt: upload.createdAt!),
                    ],
                    if (upload.status == UploadStatus.uploading ||
                        upload.status == UploadStatus.compressing) ...[
                      SizedBox(height: dimens.xs),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(dimens.radiusSm),
                        child: LinearProgressIndicator(
                          minHeight: 5,
                          backgroundColor: colors.border,
                          valueColor: AlwaysStoppedAnimation(colors.primary),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              SizedBox(width: dimens.sm),
              _Trailing(upload: upload, onRetry: onRetry),
            ],
          ),
        ),
      ),
    );
  }

  String _metaLine(AppLocalizations l10n) {
    final cat = switch (upload.category) {
      UploadCategory.report => l10n.uploadCategoryReport,
      UploadCategory.scan => l10n.uploadCategoryScan,
      UploadCategory.referral => l10n.uploadCategoryReferral,
      UploadCategory.other => l10n.uploadCategoryOther,
    };
    final size = _fmtSize(upload.sizeBytes);
    return switch (upload.status) {
      UploadStatus.compressing => l10n.uploadStatusCompressing,
      UploadStatus.uploading => l10n.uploadStatusUploading(size),
      UploadStatus.done =>
        upload.wasCompressed
            ? '$cat · ${l10n.uploadStatusCompressed(size)} · ${l10n.uploadStatusPatientCanSee}'
            : '$cat · $size · ${l10n.uploadStatusPatientCanSee}',
      UploadStatus.failed => l10n.uploadStatusFailed,
    };
  }

  static String _fmtSize(int? bytes) {
    if (bytes == null) return '';
    // A sub-1 KB file renders in bytes (e.g. "729 B") — never a misleading "0 KB".
    if (bytes < 1024) return '$bytes B';
    final mb = bytes / (1024 * 1024);
    if (mb >= 0.1) return '${mb.toStringAsFixed(1)} MB';
    final kb = bytes / 1024;
    return '${kb.toStringAsFixed(0)} KB';
  }
}

/// The relative "added …" tag on a saved file row (DF-58): shows how long ago the file
/// was added ("added now" / "added 2 minutes ago" / "added 1 day ago"); tapping it
/// toggles to the EXACT day + time ("Added 9 Jul 2026, 8:17 AM") and back.
///
/// Styled as a link affordance — `primary` color + a DOTTED underline (the "tap to
/// reveal more" convention, distinct from a solid navigational underline) + a leading
/// clock icon — so it (a) reads as clearly tappable and (b) is the only non-neutral
/// element in the row, making the tap boundary obvious: the coloured tag reveals the
/// exact time; anywhere neutral opens the file. Its own (transparent) Material + InkWell
/// absorb the tap so it does NOT also open the file. Tokens-only; `primary` is AA on
/// surface in light + dark.
///
/// The tap BOUNDARY was reasoned about here from the start; the tap TARGET SIZE
/// was not, and that is the half that was wrong. A bare [InkWell] has no minimum
/// interactive dimension (unlike `ButtonStyleButton`, which pads to
/// `kMinInteractiveDimension`), so `xs` padding around a `labelSmall` row gave a
/// ~23dp-tall target — under half the QUAL-01 48dp floor. The escape "a near-miss
/// just no-ops" is INVERTED here: the ancestor InkWell handles a DIFFERENT action,
/// so a near-miss opened the attachment. The [ConstrainedBox] below raises the hit
/// box to 48dp while the glyph and label keep their size.
class _AddedTag extends StatefulWidget {
  const _AddedTag({required this.createdAt});

  final DateTime createdAt;

  @override
  State<_AddedTag> createState() => _AddedTagState();
}

class _AddedTagState extends State<_AddedTag> {
  bool _showExact = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final label = _showExact
        ? l10n.uploadAddedExact(
            AppDateFormat.of('d MMM y, h:mm a').format(widget.createdAt.toLocal()),
          )
        : _relativeLabel(
            l10n,
            relativeTimeAgo(widget.createdAt, now: DateTime.now()),
          );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(dimens.radiusSm),
        onTap: () => setState(() => _showExact = !_showExact),
        // Announce the toggle to assistive tech (the row itself is "open file").
        child: Semantics(
          button: true,
          label: label,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: EdgeInsetsDirectional.symmetric(
                horizontal: dimens.xs,
                vertical: dimens.xs,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Symbols.schedule, size: 13, color: colors.primary),
                  SizedBox(width: dimens.xs),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: colors.primary,
                        decoration: TextDecoration.underline,
                        decorationStyle: TextDecorationStyle.dotted,
                        decorationColor: colors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _relativeLabel(AppLocalizations l10n, RelativeTimeAgo r) =>
      switch (r.unit) {
        RelativeTimeUnit.justNow => l10n.uploadAddedNow,
        RelativeTimeUnit.minutes => l10n.uploadAddedMinutes(r.value),
        RelativeTimeUnit.hours => l10n.uploadAddedHours(r.value),
        RelativeTimeUnit.days => l10n.uploadAddedDays(r.value),
      };
}

/// The trailing affordance: ✓ (done) · a small spinner (in-flight) · a retry button
/// (failed). Never color-only — the ✓ pairs the done color with the check glyph.
class _Trailing extends StatelessWidget {
  const _Trailing({required this.upload, required this.onRetry});

  final AttachmentUpload upload;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    switch (upload.status) {
      case UploadStatus.done:
        return Icon(Symbols.check_circle, color: colors.labNormal, size: 22);
      case UploadStatus.failed:
        return IconButton(
          tooltip: AppLocalizations.of(context)!.uploadRetry,
          icon: Icon(Symbols.refresh, color: colors.primary),
          onPressed: onRetry,
        );
      case UploadStatus.compressing:
      case UploadStatus.uploading:
        return const SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        );
    }
  }
}

/// The calm empty state (composition ⑨ — nothing added yet).
class _EmptyState extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Padding(
      padding: EdgeInsetsDirectional.symmetric(vertical: dimens.xl),
      child: Column(
        children: [
          Icon(Symbols.folder_open, size: 40, color: colors.textSecondary),
          SizedBox(height: dimens.sm),
          Text(
            l10n.uploadEmpty,
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// The rename dialog for a name-collision file (Case 3). A StatefulWidget so it OWNS its
/// [TextEditingController] and disposes it in [dispose] — which the framework calls only
/// after the dialog route has fully unmounted (post exit-transition). This is why the
/// controller is NOT disposed by the caller: doing so synchronously after `showDialog`
/// returns races the exit animation and trips `debugAssertNotDisposed` (see [_promptRename]).
class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.initialName});

  final String initialName;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialName,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(l10n.uploadRenameTitle),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(labelText: l10n.uploadRenameLabel),
        onSubmitted: (v) => Navigator.of(context).pop(v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(l10n.commonDone),
        ),
      ],
    );
  }
}
