import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/theme/app_theme_extension.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../clinician/upload/data/upload_repository.dart';
import '../../../clinician/upload/providers/upload_provider.dart'
    show uploadRepositoryProvider;

/// The reusable patient-photo avatar + set/change control (D4-09, DF-41). Renders
/// the patient's photo (a short-TTL signed URL over the canonical `photo_path`)
/// or an honest initials avatar when absent — NEVER a stock face. When [canEdit],
/// tapping opens a camera/gallery source sheet; the picked image is compressed
/// (~1600/q75) and uploaded via the SAME server-reserved pipeline
/// ([UploadRepository.setPatientPhoto]) the provider side uses, so BOTH sources
/// write the SAME canonical pointer.
///
/// Used by BOTH D4-09 sources against one canonical location:
///  * the PATIENT on their profile hub (self grant, branch 0 — read + write both work);
///  * the PROVIDER on the point-of-care record (treatment grant, branch 2 — write
///    works; the cross-actor photo READ follows the staged cross-actor-viewing plan,
///    so the provider view falls back to initials until then — never a fake image).
class PatientPhotoManager extends ConsumerStatefulWidget {
  const PatientPhotoManager({
    super.key,
    required this.patientId,
    required this.initials,
    this.photoPath,
    this.canEdit = false,
    this.radius = 34,
    this.autoUploadBytes,
    this.onPhotoSet,
  });

  /// The patient the photo is set against (the server verifies the reserved path
  /// root against this id).
  final String patientId;

  /// Initials for the honest empty-state avatar.
  final String initials;

  /// The current canonical photo path (null → no photo yet).
  final String? photoPath;

  /// Whether the current caller may set/change the photo (self, or a provider under
  /// a live treatment grant).
  final bool canEdit;

  /// The avatar radius.
  final double radius;

  /// Compressed bytes staged at registration (Plan-02 seam) to auto-upload once a
  /// grant exists (the record screen passes the pending photo here). Ignored when
  /// [canEdit] is false.
  final Uint8List? autoUploadBytes;

  /// Called after a photo is successfully set/changed (incl. an auto-upload) — the
  /// record screen wires this to clear the register-staged pending entry, keeping
  /// this widget decoupled from the clinician pending provider.
  final VoidCallback? onPhotoSet;

  @override
  ConsumerState<PatientPhotoManager> createState() =>
      _PatientPhotoManagerState();
}

class _PatientPhotoManagerState extends ConsumerState<PatientPhotoManager> {
  String? _path;
  String? _signedUrl;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _path = widget.photoPath;
    if (_path != null) _refreshUrl();
    // Drain the register-staged photo once a grant exists (Plan-02 seam close).
    final pending = widget.autoUploadBytes;
    if (pending != null && widget.canEdit) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _upload(pending);
      });
    }
  }

  Future<void> _refreshUrl() async {
    final path = _path;
    if (path == null) return;
    try {
      final url =
          await ref.read(uploadRepositoryProvider).signedUrlForPath(path);
      if (mounted) setState(() => _signedUrl = url);
    } on UploadException {
      // Cross-actor read not yet permitted (or offline) → fall back to initials.
      if (mounted) setState(() => _signedUrl = null);
    }
  }

  Future<void> _pick(ImageSource source) async {
    final picked =
        await ImagePicker().pickImage(source: source, maxWidth: 2400);
    if (picked == null) return;
    final Uint8List raw = await picked.readAsBytes();
    if (!mounted) return;
    await _upload(raw);
  }

  Future<void> _upload(Uint8List raw) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final repo = ref.read(uploadRepositoryProvider);
    try {
      final compressed = await repo.compressImage(raw);
      final path = await repo.setPatientPhoto(
        patientId: widget.patientId,
        bytes: compressed,
        mime: 'image/jpeg',
        ext: 'jpg',
      );
      if (!mounted) return;
      setState(() {
        _path = path;
        _busy = false;
      });
      await _refreshUrl();
      widget.onPhotoSet?.call();
      messenger.showSnackBar(SnackBar(content: Text(l10n.photoUpdated)));
    } on UploadException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      messenger.showSnackBar(SnackBar(content: Text(_photoError(l10n, e.kind))));
    }
  }

  void _showSourceSheet() {
    final l10n = AppLocalizations.of(context)!;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Symbols.photo_camera),
              title: Text(l10n.photoSourceCamera),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _pick(ImageSource.camera);
              },
            ),
            ListTile(
              leading: const Icon(Symbols.photo_library),
              title: Text(l10n.photoSourceGallery),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _pick(ImageSource.gallery);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final r = widget.radius;
    final hasImage = _signedUrl != null;

    final avatar = CircleAvatar(
      radius: r,
      backgroundColor: colors.accentSoft,
      backgroundImage: hasImage ? NetworkImage(_signedUrl!) : null,
      onBackgroundImageError: hasImage ? (_, __) {} : null,
      child: hasImage
          ? null
          : Text(
              widget.initials,
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(color: colors.primary),
            ),
    );

    if (!widget.canEdit) return avatar;

    return Semantics(
      button: true,
      label: AppLocalizations.of(context)!.photoChange,
      child: InkWell(
        borderRadius: BorderRadius.circular(r),
        onTap: _busy ? null : _showSourceSheet,
        child: Stack(
          children: [
            avatar,
            PositionedDirectional(
              end: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: colors.primary,
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: Theme.of(context).colorScheme.surface, width: 2),
                ),
                child: _busy
                    ? SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(
                              Theme.of(context).colorScheme.onPrimary),
                        ),
                      )
                    : Icon(
                        hasImage ? Symbols.edit : Symbols.add_a_photo,
                        size: 12,
                        color: Theme.of(context).colorScheme.onPrimary,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _photoError(AppLocalizations l10n, UploadErrorKind kind) =>
      switch (kind) {
        UploadErrorKind.tooLarge => l10n.uploadErrorTooLarge,
        UploadErrorKind.offline => l10n.uploadErrorOffline,
        UploadErrorKind.permissionDenied => l10n.photoErrorPermission,
        _ => l10n.photoErrorGeneric,
      };
}
