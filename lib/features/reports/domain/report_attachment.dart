import 'package:freezed_annotation/freezed_annotation.dart';

part 'report_attachment.freezed.dart';

/// A single report-file row the patient can open (PAT-04, UI-SPEC §3), as
/// returned by one element of `public.api_get_my_record`'s `attachments` array
/// (Plan 02 …0048's owner-record read) — the metadata from the READ-only
/// `public.attachments` table (Plan 03-06 …0053). The BYTES live in the private
/// `reports` bucket and are reached ONLY via a short-TTL signed URL minted after
/// the ownership-checked `api_get_report_signed_url` RPC — never a public path.
///
/// This is a READ-ONLY projection (upload/write is Phase 4); there is no writable
/// model here.
@freezed
abstract class ReportAttachment with _$ReportAttachment {
  const ReportAttachment._();

  const factory ReportAttachment({
    /// The attachment row's primary key (`id`) — passed to
    /// `api_get_report_signed_url` to mint the signed URL, and used as the list
    /// key.
    required String id,

    /// The human title (`title`) — e.g. "HbA1c lab report". Never a raw path.
    required String title,

    /// The IANA media type (`mime`) — e.g. `application/pdf`, `image/png`.
    /// Drives the type icon + whether the in-app fallback renders a PDF or an
    /// image. Null when the source row carried no mime.
    String? mime,

    /// The file size in bytes (`size_bytes`) — shown in the row meta line
    /// ("1.2 MB"). Null when unknown.
    int? sizeBytes,

    /// The owning facility/organization id, if the RPC surfaces one
    /// (`facility_name`/`facility_id`) — shown as the source in the row. Null
    /// for a facility-less attachment. The RPC returns an id today; a
    /// name-resolution join is a later concern, so the UI shows a neutral label.
    String? facilityName,

    /// When the report was created (`created_at`). Nullable defensively (a row
    /// with a null timestamp sorts last rather than crashing the projection).
    DateTime? createdAt,

    /// The linked diagnostic report id (`diagnostic_report_id`), if any — the
    /// seam to open the report's structured detail later. Null when the
    /// attachment is standalone.
    String? diagnosticReportId,
  }) = _ReportAttachment;

  /// True iff this attachment is an image (drives the thumbnail + the image
  /// in-app fallback vs the PDF fallback).
  bool get isImage => (mime ?? '').startsWith('image/');

  /// True iff this attachment is a PDF.
  bool get isPdf => (mime ?? '') == 'application/pdf';

  /// The file extension implied by [mime] (for the temp-file name the OS viewer
  /// keys off). Defaults to `bin` when unknown.
  String get fileExtension => switch (mime) {
        'application/pdf' => 'pdf',
        'image/png' => 'png',
        'image/jpeg' => 'jpg',
        'image/webp' => 'webp',
        'image/gif' => 'gif',
        _ => 'bin',
      };

  /// Parses ONE element of the `attachments` array.
  ///
  /// Tolerance policy (WR-07, mirrors [ConsentGrant.fromJson] /
  /// [TimelineEntry.fromJson]): the REQUIRED [id]/[title] must be present — a
  /// malformed row missing them throws a [StateError] so contract drift fails
  /// loudly rather than rendering a broken, un-openable row; every other field
  /// stays tolerant (a safe default / null) because they are forward-compatible
  /// metadata. `id` uses `as String` (throws on a non-string), and `title`
  /// falls back to an empty string only when legitimately absent — a NON-string
  /// title is contract drift → `_requireString` throws.
  factory ReportAttachment.fromJson(Map<String, dynamic> json) {
    return ReportAttachment(
      id: _requireString(json, 'id'),
      title: (json['title'] as String?) ?? '',
      mime: json['mime'] as String?,
      sizeBytes: (json['size_bytes'] as num?)?.toInt(),
      facilityName: json['facility_name'] as String? ?? json['facility_id'] as String?,
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'] as String)
          : null,
      diagnosticReportId: json['diagnostic_report_id'] as String?,
    );
  }

  /// Reads a REQUIRED string field, throwing a [StateError] (never a silent
  /// null/mis-cast) when it is absent or the wrong type — a malformed
  /// attachment row must fail loudly (contract drift), not render broken.
  static String _requireString(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is String && value.isNotEmpty) return value;
    throw StateError(
      'Malformed attachment row: required field "$key" is missing or not a '
      'non-empty string (got: $value)',
    );
  }
}
