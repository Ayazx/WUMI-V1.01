import 'dart:io';

import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/net/offline_detection.dart';
import '../domain/report_attachment.dart';

/// A typed failure for the report-file read/open flows (PAT-04). Carries a
/// user-safe, already-localized message; mirrors [TrendsException]'s shape
/// (`lib/features/trends/data/trends_repository.dart`).
class ReportsException implements Exception {
  const ReportsException(this.message);

  /// User-facing, localized message (the caller passes the localized string).
  final String message;

  @override
  String toString() => 'ReportsException: $message';
}

/// The outcome of an "open report" attempt (UI-SPEC §3 / D3-27): the OS viewer
/// either opened the file, or reported it has NO app to open that type — in which
/// case the caller renders the in-app viewer fallback for the downloaded [file].
enum ReportOpenOutcome {
  /// The OS handed the file to a platform viewer — nothing more to do.
  openedInOsViewer,

  /// The OS has no viewer for this type → the caller must render the in-app
  /// PDF/image fallback for [ReportOpenResult.file].
  needsInAppViewer,
}

/// The result of [ReportsRepository.openReport]: the [outcome] plus the local
/// [file] (a temp copy of the downloaded bytes) so the in-app fallback can render
/// it when the OS lacks a viewer.
class ReportOpenResult {
  const ReportOpenResult(this.outcome, this.file);

  final ReportOpenOutcome outcome;
  final File file;
}

/// Thin wrapper over the READ-only report-file access path (PAT-04, …0053):
///   • [loadReports] — a direct RLS-scoped read of the caller's OWN attachment
///     metadata (`public.attachments`; self-or-bypass SELECT admits only the
///     owner's rows — RESEARCH Pitfall 1 allows direct selects for NON-encrypted
///     columns, and attachments has none). NO patient-id parameter to trust.
///   • [signedUrl] — the ownership chokepoint `api_get_report_signed_url` returns
///     the caller's OWN attachment's storage_path; this then mints a ~60s signed
///     URL for it via the Storage API (`createSignedUrl`, which the storage.objects
///     RLS independently re-gates). A non-owner is DENIED at the RPC (not_authorized).
///   • [openReport] — signed URL → download to a `path_provider` temp file →
///     `open_filex`; inspects the [OpenResult] and reports [needsInAppViewer] ONLY
///     on a "no app to open" result (D3-27), never otherwise.
///   • [downloadForOffline] — writes a PERSISTENT app-doc copy that opens without
///     a connection.
///
/// NO business logic, NO Riverpod — mirrors [TrendsRepository]'s shape. Upload is
/// Phase 4; there is no write path here.
class ReportsRepository {
  ReportsRepository(this._supabase);

  final SupabaseClient _supabase;

  /// The private bucket the report bytes live in (…0053). Never public.
  static const String _bucket = 'reports';

  /// The signed-URL TTL (~60s) applied at mint time (Pitfall 6 — short-lived).
  static const int _signedUrlTtlSeconds = 60;

  /// Loads the caller's OWN report-file metadata rows (PAT-04). A direct
  /// RLS-scoped select of the non-encrypted `public.attachments` columns; the
  /// self-or-bypass SELECT policy returns only the owner's rows (verified: a
  /// different user gets 0). [errorMessage] is surfaced on a Postgrest/offline
  /// failure. Newest first.
  Future<List<ReportAttachment>> loadReports({
    required String errorMessage,
  }) async {
    try {
      final rows = await _supabase
          .from('attachments')
          .select(
            'id, title, mime, size_bytes, diagnostic_report_id, created_at',
          )
          .order('created_at', ascending: false) as List<dynamic>;
      return rows
          .cast<Map<String, dynamic>>()
          .map(ReportAttachment.fromJson)
          .toList(growable: false);
    } on PostgrestException {
      throw ReportsException(errorMessage);
    } catch (e) {
      // WR-03: a connectivity failure mid-call (bare ClientException/
      // SocketException, NOT a PostgrestException) must not escape the
      // repository boundary uncaught — mirrors TrendsRepository's shared
      // offline branch (ENGINEERING.md §2 principle 8). Non-network unknowns rethrow.
      if (looksOffline(e)) {
        throw ReportsException(errorMessage);
      }
      rethrow;
    }
  }

  /// Resolves the ownership-verified object path for the caller's OWN attachment
  /// [attachmentId] via `api_get_report_signed_url` (the DEFINER ownership
  /// chokepoint — returns the storage_path ONLY for an attachment the caller
  /// owns; a non-owner RAISEs not_authorized). Wrapped so a Postgrest/offline
  /// failure surfaces a localized [ReportsException].
  Future<String> _ownedPath(
    String attachmentId, {
    required String errorMessage,
  }) async {
    try {
      return await _supabase.rpc(
        'api_get_report_signed_url',
        params: {'p_attachment_id': attachmentId},
      ) as String;
    } on PostgrestException {
      throw ReportsException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw ReportsException(errorMessage);
      }
      rethrow;
    }
  }

  /// Mints a short-TTL (~60s) signed URL for the caller's OWN attachment
  /// [attachmentId]. Step 1: [_ownedPath] resolves the ownership-verified path.
  /// Step 2: mint the signed URL for it via the Storage API — the storage.objects
  /// RLS re-gates the mint on foldername()[1]=patient-id, so even the path alone
  /// is useless to a non-owner. [errorMessage] surfaces the report-open error
  /// copy (an expired/failed mint is a ReportsException, never a raw error).
  Future<String> signedUrl(
    String attachmentId, {
    required String errorMessage,
  }) async {
    final path = await _ownedPath(attachmentId, errorMessage: errorMessage);
    try {
      return await _supabase.storage.from(_bucket).createSignedUrl(
            path,
            _signedUrlTtlSeconds,
          );
    } on StorageException {
      throw ReportsException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw ReportsException(errorMessage);
      }
      rethrow;
    }
  }

  /// Opens a report file (UI-SPEC §3 / D3-27): mint the signed URL → download the
  /// bytes to a `path_provider` TEMP file → hand it to `open_filex`. Inspects the
  /// [OpenResult]: on a "no app to open" result it returns [needsInAppViewer] so
  /// the caller renders the in-app PDF/image fallback — and ONLY then (an OS
  /// viewer is always preferred). [errorMessage] surfaces the verbatim
  /// report-open error copy (expired link, etc.).
  Future<ReportOpenResult> openReport(
    ReportAttachment report, {
    required String errorMessage,
  }) async {
    final file = await _downloadTo(
      report,
      directory: await getTemporaryDirectory(),
      errorMessage: errorMessage,
    );

    final result = await OpenFilex.open(file.path);
    // `noAppToOpen` is the ONLY result that routes to the in-app fallback (D3-27);
    // `done` means the OS viewer took it; any real error (permission/error)
    // surfaces as the report-open error (the file downloaded, so it is not a
    // network failure — but we still show the calm copy rather than crash).
    switch (result.type) {
      case ResultType.done:
        return ReportOpenResult(ReportOpenOutcome.openedInOsViewer, file);
      case ResultType.noAppToOpen:
        return ReportOpenResult(ReportOpenOutcome.needsInAppViewer, file);
      case ResultType.fileNotFound:
      case ResultType.permissionDenied:
      case ResultType.error:
        // The bytes ARE on disk (download succeeded) but the OS could not open
        // them — fall back to the in-app viewer so the user still sees the file.
        return ReportOpenResult(ReportOpenOutcome.needsInAppViewer, file);
    }
  }

  /// "Download for offline" (UI-SPEC §3): writes a PERSISTENT copy into the
  /// app-documents dir (survives app restart / offline) and returns it. The same
  /// signed-URL → download path, but to a durable location rather than temp.
  Future<File> downloadForOffline(
    ReportAttachment report, {
    required String errorMessage,
  }) async {
    return _downloadTo(
      report,
      directory: await getApplicationDocumentsDirectory(),
      errorMessage: errorMessage,
    );
  }

  /// Shared download: resolve the ownership-verified path for [report], MINT a
  /// short-TTL signed URL for it (proving the ownership + mint path holds, and
  /// surfacing an expired/failed mint as the report-open error), then fetch the
  /// bytes and write them to `<directory>/report_<id>.<ext>`. The download uses
  /// the storage client scoped by the caller's JWT (the same storage.objects RLS
  /// that gates the signed URL), so the bytes are owner-gated end-to-end. Wraps
  /// every failure in a localized [ReportsException].
  Future<File> _downloadTo(
    ReportAttachment report, {
    required Directory directory,
    required String errorMessage,
  }) async {
    final path = await _ownedPath(report.id, errorMessage: errorMessage);
    try {
      // Mint the short-TTL signed URL (the UI-SPEC §3 flow; an expired/failed
      // mint throws → the verbatim report-open error copy).
      await _supabase.storage.from(_bucket).createSignedUrl(
            path,
            _signedUrlTtlSeconds,
          );
      final bytes = await _supabase.storage.from(_bucket).download(path);
      final file =
          File('${directory.path}/report_${report.id}.${report.fileExtension}');
      await file.writeAsBytes(bytes, flush: true);
      return file;
    } on StorageException {
      throw ReportsException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw ReportsException(errorMessage);
      }
      rethrow;
    }
  }
}
