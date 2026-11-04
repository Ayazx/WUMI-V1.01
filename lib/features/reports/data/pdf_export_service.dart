import '../../../core/l10n/app_date_format.dart';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../patient/domain/patient_identity.dart';

/// Composes + shares the two DF-42 PDF exports (UI-SPEC §3):
///   • [exportHealthCard]     — the patient's digital health card as a printable
///                              PDF (identity + App ID + QR-token line).
///   • [exportRecordSummary]  — a record-summary PDF (identity + a medical-info /
///                              timeline summary).
/// Both are REAL documents composed with `pdf` and handed to the OS share/print
/// sheet via `printing`. The CORPORATE logo (`assets/brand/wumi-health-corporate.png`)
/// is drawn on the document/letterhead surface (DESIGN-SYSTEM §1.2); the in-app
/// default logo stays `wumi-health-primary.png`. The logo is NEVER redrawn,
/// recolored, or substituted (ENGINEERING.md §6).
class PdfExportService {
  const PdfExportService();

  /// The corporate wordmark used ONLY on legal/document surfaces (the PDF).
  static const String _corporateLogoAsset =
      'assets/brand/wumi-health-corporate.png';

  /// The deep-teal brand primary (Sky Clinical `#126E84`) — used sparingly on the
  /// PDF as a header accent. This is a PRINT surface (not a themed Flutter
  /// widget), so it references the brand hex directly rather than a runtime
  /// `context.wumiColors` token (there is no BuildContext / ThemeExtension inside
  /// a `pdf` document); the value mirrors DESIGN-SYSTEM §2 Sky Clinical primary.
  static const PdfColor _brandPrimary = PdfColor.fromInt(0xFF126E84);
  static const PdfColor _ink = PdfColor.fromInt(0xFF0B2A33);
  static const PdfColor _muted = PdfColor.fromInt(0xFF5A6B70);

  // Reused const text styles (const so the composed document is cheap to build).
  static const pw.TextStyle _mutedCaption = pw.TextStyle(fontSize: 10, color: _muted);
  static const pw.TextStyle _mutedSmall = pw.TextStyle(fontSize: 11, color: _muted);
  static const pw.TextStyle _mutedTiny = pw.TextStyle(fontSize: 8, color: _muted);
  static const pw.TextStyle _dobStyle = pw.TextStyle(fontSize: 12, color: _muted);
  static const pw.TextStyle _bulletInk = pw.TextStyle(fontSize: 11, color: _ink);

  /// Exports the health-card PDF (DF-42) and opens the OS share/print sheet.
  /// [identity] is the caller's own cached identity (no network needed).
  Future<void> exportHealthCard(PatientIdentity identity) async {
    final doc = await _composeHealthCard(identity);
    await Printing.sharePdf(
      bytes: await doc.save(),
      filename: 'wumi-health-card-${identity.appId}.pdf',
    );
  }

  /// Exports the record-summary PDF (DF-42) and opens the OS share/print sheet.
  /// [summaryLines] are already-localized, already-decrypted summary rows (the
  /// caller assembles them from the patient's medical-info / timeline so this
  /// service stays a pure composer — no data access, no decryption here).
  Future<void> exportRecordSummary(
    PatientIdentity identity, {
    required String title,
    required String generatedOnLabel,
    required List<PdfSummarySection> sections,
    required String footerNote,
  }) async {
    final doc = await _composeRecordSummary(
      identity,
      title: title,
      generatedOnLabel: generatedOnLabel,
      sections: sections,
      footerNote: footerNote,
    );
    await Printing.sharePdf(
      bytes: await doc.save(),
      filename: 'wumi-record-summary-${identity.appId}.pdf',
    );
  }

  /// Renders the health-card PDF to raw bytes (exposed for the widget test / a
  /// preview surface, so composition can be asserted without the OS share sheet).
  Future<Uint8List> renderHealthCardBytes(PatientIdentity identity) async =>
      (await _composeHealthCard(identity)).save();

  // ── Composition ───────────────────────────────────────────────────────────

  Future<pw.Document> _composeHealthCard(PatientIdentity identity) async {
    final logo = await _corporateLogo();
    final doc = pw.Document(title: 'Wumi Health Card');
    final fullName = _fullName(identity);
    final dobGender = _dobGender(identity);

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _letterhead(logo),
            pw.SizedBox(height: 24),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(20),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: _brandPrimary, width: 1),
                borderRadius: pw.BorderRadius.circular(12),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  if (fullName.isNotEmpty)
                    pw.Text(
                      fullName,
                      style: pw.TextStyle(
                        fontSize: 22,
                        fontWeight: pw.FontWeight.bold,
                        color: _ink,
                      ),
                    ),
                  if (dobGender.isNotEmpty) ...[
                    pw.SizedBox(height: 4),
                    pw.Text(dobGender, style: _dobStyle),
                  ],
                  pw.SizedBox(height: 16),
                  _kv('App ID', identity.appId),
                  pw.SizedBox(height: 6),
                  _kv('Card token', identity.cardToken),
                  for (final id in identity.identifiers) ...[
                    pw.SizedBox(height: 6),
                    _kv(_identifierLabel(id.type), id.displayValue),
                  ],
                ],
              ),
            ),
            pw.Spacer(),
            _footer(
              'This card identifies the patient in Wumi Health. Present the App '
              'ID to an authorized provider to retrieve the consent-governed '
              'record.',
            ),
          ],
        ),
      ),
    );
    return doc;
  }

  Future<pw.Document> _composeRecordSummary(
    PatientIdentity identity, {
    required String title,
    required String generatedOnLabel,
    required List<PdfSummarySection> sections,
    required String footerNote,
  }) async {
    final logo = await _corporateLogo();
    final doc = pw.Document(title: title);
    final fullName = _fullName(identity);
    final dobGender = _dobGender(identity);

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        header: (context) =>
            context.pageNumber == 1 ? _letterhead(logo) : pw.SizedBox(),
        build: (context) => [
          pw.SizedBox(height: 16),
          pw.Text(title,
              style: pw.TextStyle(
                  fontSize: 20, fontWeight: pw.FontWeight.bold, color: _ink)),
          pw.SizedBox(height: 4),
          pw.Text(generatedOnLabel, style: _mutedCaption),
          pw.SizedBox(height: 16),
          if (fullName.isNotEmpty)
            pw.Text(fullName,
                style: pw.TextStyle(
                    fontSize: 14, fontWeight: pw.FontWeight.bold, color: _ink)),
          if (dobGender.isNotEmpty)
            pw.Text(dobGender, style: _mutedSmall),
          _kv('App ID', identity.appId),
          pw.SizedBox(height: 16),
          for (final section in sections) ...[
            pw.Text(section.heading,
                style: pw.TextStyle(
                    fontSize: 13,
                    fontWeight: pw.FontWeight.bold,
                    color: _brandPrimary)),
            pw.SizedBox(height: 6),
            if (section.rows.isEmpty)
              pw.Text(section.emptyLabel, style: _mutedSmall)
            else
              for (final row in section.rows)
                pw.Bullet(text: row, style: _bulletInk),
            pw.SizedBox(height: 14),
          ],
        ],
        footer: (context) => _footer(footerNote),
      ),
    );
    return doc;
  }

  // ── Shared pieces ───────────────────────────────────────────────────────────

  pw.Widget _letterhead(pw.ImageProvider logo) => pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Image(logo, height: 44),
          pw.Spacer(),
          pw.Text('Wumi Health (Private) Limited', style: _mutedCaption),
        ],
      );

  pw.Widget _footer(String note) => pw.Container(
        margin: const pw.EdgeInsets.only(top: 16),
        padding: const pw.EdgeInsets.only(top: 8),
        decoration: const pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(color: PdfColor.fromInt(0xFFE2EEF0))),
        ),
        child: pw.Text(note, style: _mutedTiny),
      );

  pw.Widget _kv(String key, String value) => pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 90,
            child: pw.Text(key, style: _mutedCaption),
          ),
          pw.Expanded(
            child: pw.Text(value,
                style: pw.TextStyle(
                    fontSize: 12,
                    fontWeight: pw.FontWeight.bold,
                    color: _ink)),
          ),
        ],
      );

  Future<pw.ImageProvider> _corporateLogo() async {
    final bytes = await rootBundle.load(_corporateLogoAsset);
    return pw.MemoryImage(bytes.buffer.asUint8List());
  }

  String _fullName(PatientIdentity identity) => [
        identity.givenName,
        identity.familyName,
      ].where((s) => s != null && s.isNotEmpty).join(' ');

  String _dobGender(PatientIdentity identity) {
    final parts = <String>[];
    if (identity.birthDate != null) {
      parts.add(AppDateFormat.of('d MMM yyyy').format(identity.birthDate!));
    }
    if (identity.gender != null && identity.gender!.isNotEmpty) {
      parts.add(identity.gender!);
    }
    return parts.join(' · ');
  }

  String _identifierLabel(PatientIdentifierType type) => switch (type) {
        PatientIdentifierType.cnic => 'CNIC',
        PatientIdentifierType.bform => 'B-Form',
        PatientIdentifierType.passport => 'Passport',
      };
}

/// One section of the record-summary PDF (a heading + already-localized,
/// already-decrypted rows). The screen assembles these so the service stays a
/// pure composer (no data access / decryption).
class PdfSummarySection {
  const PdfSummarySection({
    required this.heading,
    required this.rows,
    required this.emptyLabel,
  });

  final String heading;
  final List<String> rows;
  final String emptyLabel;
}
