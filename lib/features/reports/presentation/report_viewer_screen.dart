import 'dart:io';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:printing/printing.dart';

import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../domain/report_attachment.dart';

/// The in-app report viewer fallback (UI-SPEC §3 / D3-27) — rendered ONLY when
/// `open_filex` reports the OS has no app to open the downloaded file (the OS
/// viewer is always preferred). Renders a PDF via `printing`'s [PdfPreview] and
/// an image via [Image.file]; anything else offers the share sheet.
///
/// This is a pushed detail surface (not a debug route on its own) — it needs the
/// already-downloaded local [file]. The debug jump-menu reaches the Reports list
/// (which drives the open flow); a dedicated debug entry opens this viewer with a
/// bundled sample so it is directly reviewable.
class ReportViewerScreen extends StatelessWidget {
  const ReportViewerScreen({
    super.key,
    required this.file,
    required this.report,
  });

  final File file;
  final ReportAttachment report;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      appBar: AppBar(
        title: Text(report.title.isEmpty ? l10n.reportsViewerTitle : report.title),
      ),
      body: SafeArea(child: _body(context, l10n)),
    );
  }

  Widget _body(BuildContext context, AppLocalizations l10n) {
    if (report.isImage) {
      return Center(
        child: InteractiveViewer(
          maxScale: 5,
          child: Image.file(
            file,
            fit: BoxFit.contain,
            errorBuilder: (context, _, __) => _Unsupported(l10n: l10n),
          ),
        ),
      );
    }
    if (report.isPdf) {
      // The in-app PDF fallback — `printing` rasterizes each page. Actions
      // (share/print) come free with the preview.
      return PdfPreview(
        build: (format) => file.readAsBytes(),
        canChangePageFormat: false,
        canChangeOrientation: false,
        canDebug: false,
        pdfFileName: '${report.title}.pdf',
      );
    }
    return _Unsupported(l10n: l10n);
  }
}

/// Shown for a type the in-app viewer cannot render — offers the OS share sheet
/// (never a dead end).
class _Unsupported extends StatelessWidget {
  const _Unsupported({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Center(
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.draft, size: 64, color: colors.textSecondary),
            SizedBox(height: dimens.lg),
            Text(
              l10n.reportsViewerUnsupported,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
