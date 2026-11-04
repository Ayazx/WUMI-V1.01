import '../../../../core/l10n/app_date_format.dart';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

/// Composes + shares the RX-01 **e-prescription PDF** (composition ⑧ / UI-SPEC §8) —
/// a real, printable/shareable document the patient can take to any pharmacy today.
/// It carries the prescribed medication, the STRUCTURED dosage, the instructions,
/// the patient identity, the prescriber, and the **CORPORATE** brand logo
/// (`assets/brand/wumi-health-corporate.png` — DESIGN-SYSTEM §1.2, the legal/document
/// surface; the in-app screen uses the primary mark). The logo is NEVER redrawn,
/// recolored, or substituted (ENGINEERING.md §6).
///
/// This is a PURE composer of ALREADY-AUTHORIZED data (the screen assembles
/// [EprescriptionData]) — no data access, no decryption here. It mirrors
/// `PdfExportService` (the DF-42 exports). NOTE — a `pdf` document has no
/// BuildContext / ThemeExtension, so brand colours are referenced as `PdfColor` hex
/// (the sanctioned print-surface pattern, exactly like `PdfExportService`); the
/// values mirror DESIGN-SYSTEM §2 Sky Clinical. The tokens-only rule governs Flutter
/// widgets, not this document composer.
class EprescriptionPdfService {
  const EprescriptionPdfService();

  /// The corporate wordmark — ONLY on legal/document surfaces (this PDF).
  static const String _corporateLogoAsset =
      'assets/brand/wumi-health-corporate.png';

  static const PdfColor _brandPrimary = PdfColor.fromInt(0xFF126E84);
  static const PdfColor _ink = PdfColor.fromInt(0xFF0B2A33);
  static const PdfColor _muted = PdfColor.fromInt(0xFF5A6B70);
  static const PdfColor _hair = PdfColor.fromInt(0xFFE2EEF0);

  static const pw.TextStyle _mutedCaption =
      pw.TextStyle(fontSize: 10, color: _muted);
  static const pw.TextStyle _mutedSmall =
      pw.TextStyle(fontSize: 11, color: _muted);
  static const pw.TextStyle _mutedTiny = pw.TextStyle(fontSize: 8, color: _muted);

  /// Composes the e-prescription PDF and opens the OS share/print sheet (the "Print /
  /// Share e-prescription" affordance is that native sheet — it doubles as the preview).
  Future<void> shareEprescription(EprescriptionData data) async {
    final doc = await _compose(data);
    final safeId = (data.patientAppId ?? 'patient').replaceAll(RegExp(r'\s+'), '');
    await Printing.sharePdf(
      bytes: await doc.save(),
      filename: 'wumi-eprescription-$safeId.pdf',
    );
  }

  /// Renders the e-prescription to raw bytes (exposed for a preview surface / test —
  /// composition can be asserted without the OS share sheet).
  Future<Uint8List> renderBytes(EprescriptionData data) async =>
      (await _compose(data)).save();

  // ── Composition ─────────────────────────────────────────────────────────────

  Future<pw.Document> _compose(EprescriptionData data) async {
    final logo = await _corporateLogo();
    final doc = pw.Document(title: 'Wumi Health e-Prescription');
    final issued = AppDateFormat.of('d MMM yyyy · h:mm a').format(data.issuedAt);

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _letterhead(logo),
            pw.SizedBox(height: 20),
            pw.Text('e-Prescription',
                style: pw.TextStyle(
                    fontSize: 20, fontWeight: pw.FontWeight.bold, color: _ink)),
            pw.SizedBox(height: 2),
            pw.Text('Issued $issued', style: _mutedCaption),
            pw.SizedBox(height: 16),

            // Patient
            _sectionHeading('Patient'),
            if (data.patientName.isNotEmpty)
              pw.Text(data.patientName,
                  style: pw.TextStyle(
                      fontSize: 14, fontWeight: pw.FontWeight.bold, color: _ink)),
            if (data.patientMeta.isNotEmpty)
              pw.Text(data.patientMeta, style: _mutedSmall),
            if (data.patientAppId != null) _kv('App ID', data.patientAppId!),
            pw.SizedBox(height: 14),

            // Medication + structured dosage (the "Rx")
            _sectionHeading('Medication'),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('Rx  ',
                    style: pw.TextStyle(
                        fontSize: 16,
                        fontWeight: pw.FontWeight.bold,
                        color: _brandPrimary)),
                pw.Expanded(
                  child: pw.Text(data.medication,
                      style: pw.TextStyle(
                          fontSize: 14,
                          fontWeight: pw.FontWeight.bold,
                          color: _ink)),
                ),
              ],
            ),
            pw.SizedBox(height: 8),
            if (data.doseText != null) _kv('Dose', data.doseText!),
            if (data.route != null) _kv('Route', data.route!),
            if (data.frequency != null) _kv('Frequency', data.frequency!),
            if (data.durationDays != null)
              _kv('Duration', '${data.durationDays} day(s)'),
            if (data.quantity != null) _kv('Quantity to dispense', data.quantity!),
            if (data.refills != null) _kv('Refills', data.refills!),
            if (data.instructions != null &&
                data.instructions!.trim().isNotEmpty) ...[
              pw.SizedBox(height: 8),
              _kv('Instructions', data.instructions!.trim()),
            ],
            if (data.allergyOverrideNote != null) ...[
              pw.SizedBox(height: 8),
              pw.Text(data.allergyOverrideNote!,
                  style: const pw.TextStyle(
                      fontSize: 10, color: PdfColor.fromInt(0xFFB91C1C))),
            ],
            pw.SizedBox(height: 18),

            // Prescriber
            _sectionHeading('Prescribed by'),
            pw.Text(data.prescriberName,
                style: pw.TextStyle(
                    fontSize: 13, fontWeight: pw.FontWeight.bold, color: _ink)),
            if (data.facilityName != null && data.facilityName!.isNotEmpty)
              pw.Text(data.facilityName!, style: _mutedSmall),

            pw.Spacer(),
            _footer(
              'Generated by Wumi Health. This e-prescription is issued by the named '
              'prescriber; verify identity at dispensing. Wumi Health (Private) Limited.',
            ),
          ],
        ),
      ),
    );
    return doc;
  }

  pw.Widget _sectionHeading(String text) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 6),
        child: pw.Text(text.toUpperCase(),
            style: pw.TextStyle(
                fontSize: 11,
                fontWeight: pw.FontWeight.bold,
                color: _brandPrimary)),
      );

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
          border: pw.Border(top: pw.BorderSide(color: _hair)),
        ),
        child: pw.Text(note, style: _mutedTiny),
      );

  pw.Widget _kv(String key, String value) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 4),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(
                width: 96, child: pw.Text(key, style: _mutedCaption)),
            pw.Expanded(
              child: pw.Text(value,
                  style: pw.TextStyle(
                      fontSize: 12,
                      fontWeight: pw.FontWeight.bold,
                      color: _ink)),
            ),
          ],
        ),
      );

  Future<pw.ImageProvider> _corporateLogo() async {
    final bytes = await rootBundle.load(_corporateLogoAsset);
    return pw.MemoryImage(bytes.buffer.asUint8List());
  }
}

/// The already-assembled, already-authorized data the [EprescriptionPdfService]
/// renders — the screen builds this from the prescribe draft + the fetched patient
/// identity + the signed-in prescriber, so the service stays a pure composer.
class EprescriptionData {
  const EprescriptionData({
    required this.patientName,
    this.patientMeta = '',
    this.patientAppId,
    required this.medication,
    this.doseText,
    this.route,
    this.frequency,
    this.durationDays,
    this.quantity,
    this.refills,
    this.instructions,
    this.allergyOverrideNote,
    required this.prescriberName,
    this.facilityName,
    required this.issuedAt,
  });

  final String patientName;

  /// A compact "DoB · gender · CNIC" line (already formatted by the screen).
  final String patientMeta;
  final String? patientAppId;
  final String medication;

  /// The structured dosage, already stringified by the screen (e.g. '500 mg').
  final String? doseText;
  final String? route;
  final String? frequency;
  final String? durationDays;
  final String? quantity;
  final String? refills;
  final String? instructions;

  /// An honest note when this prescription was made over a recorded allergy override.
  final String? allergyOverrideNote;
  final String prescriberName;
  final String? facilityName;
  final DateTime issuedAt;
}
