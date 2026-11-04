import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../../core/theme/app_theme_extension.dart';
import '../../../../../l10n/app_localizations.dart';

/// Optional patient-photo capture (DF-41 / D4-09). Captures via `image_picker`
/// (camera or gallery), **client-compresses to ~1600px / q75** with
/// `flutter_image_compress`, and previews the result; an absent photo shows an
/// honest initials avatar (never a stock face). The compressed bytes are handed to
/// [onChanged].
///
/// SEAM (Plan 07): the actual UPLOAD is deferred — the private-bucket path is minted
/// server-side by `api_create_upload_target` (which does not exist until Plan 07),
/// then `createSignedUploadUrl` → `uploadToSignedUrl` → `api_save_attachment`. This
/// widget deliberately does NOT invent a client-trusted Storage path; it only stages
/// the capture + compression + the byte handoff.
class PatientPhotoCapture extends StatefulWidget {
  const PatientPhotoCapture({
    super.key,
    required this.initials,
    required this.onChanged,
  });

  /// The initials for the honest empty-state avatar.
  final String initials;

  /// Called with the compressed bytes each time a photo is captured or retaken.
  ///
  /// Never invoked with `null`: the only affordances are Add and Retake, so a
  /// staged photo is REPLACED, never detached. The parameter is nullable to
  /// match the caller's own optional `Uint8List?` staging field, not because
  /// this widget ever clears it.
  final ValueChanged<Uint8List?> onChanged;

  @override
  State<PatientPhotoCapture> createState() => _PatientPhotoCaptureState();
}

class _PatientPhotoCaptureState extends State<PatientPhotoCapture> {
  Uint8List? _bytes;
  bool _busy = false;

  Future<void> _pick(ImageSource source) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final picked = await ImagePicker().pickImage(source: source, maxWidth: 2400);
      if (picked == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      final compressed = await FlutterImageCompress.compressWithFile(
        picked.path,
        minWidth: 1600,
        minHeight: 1600,
        quality: 75,
      );
      if (!mounted) return;
      setState(() {
        _bytes = compressed;
        _busy = false;
      });
      widget.onChanged(compressed);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      messenger.showSnackBar(SnackBar(content: Text(l10n.clinicianPhotoFailed)));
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
              title: Text(l10n.clinicianPhotoCamera),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _pick(ImageSource.camera);
              },
            ),
            ListTile(
              leading: const Icon(Symbols.photo_library),
              title: Text(l10n.clinicianPhotoGallery),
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
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final hasPhoto = _bytes != null;

    return Row(
      children: [
        CircleAvatar(
          radius: 34,
          backgroundColor: colors.accentSoft,
          backgroundImage: hasPhoto ? MemoryImage(_bytes!) : null,
          child: hasPhoto
              ? null
              : Text(
                  widget.initials,
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(color: colors.primary),
                ),
        ),
        SizedBox(width: dimens.md),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _busy ? null : _showSourceSheet,
            icon: _busy
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(hasPhoto ? Symbols.refresh : Symbols.add_a_photo),
            label: Text(hasPhoto ? l10n.clinicianPhotoRetake : l10n.clinicianPhotoAdd),
          ),
        ),
      ],
    );
  }
}
