import 'dart:typed_data';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/net/offline_detection.dart';
import '../../clinician/upload/data/upload_repository.dart'
    show UploadRepository;
import '../domain/lab_order_detail.dart';
import '../domain/lab_result_draft.dart';

/// The distinct server/connectivity failures the result-entry flow maps to a
/// localized message (the SCREEN localizes each [kind], mirroring
/// [UploadRepository]'s `UploadErrorKind`): a pre-claim / non-holding caller is
/// [notAuthorized]; a publish with a wrong/absent password is [reauthRequired]
/// (AUTH-07); a publish of a blank report is [emptyReport] (D5-20); a file over the
/// cap is [tooLarge]; a bad extension is [badExtension]; a reserve/object integrity
/// rejection is [integrity]; a connectivity failure is [offline].
enum LabResultErrorKind {
  offline,
  notAuthorized,
  reauthRequired,
  emptyReport,
  incompletePanel,
  tooLarge,
  badExtension,
  integrity,
  generic,
}

/// A typed result-entry failure carrying the [LabResultErrorKind] the screen
/// localizes (mirrors `UploadException`).
class LabResultException implements Exception {
  const LabResultException(this.kind);

  final LabResultErrorKind kind;

  @override
  String toString() => 'LabResultException(${kind.name})';
}

/// The outcome of a [LabResultRepository.publish] — the `publish_report` jsonb
/// (…0085). [published] is false ONLY for the idempotent already-final no-op (C9);
/// a real failure throws a [LabResultException] instead. [critical] drives the
/// success copy (critical vs ready); [recipients] names how many were notified.
class LabPublishResult {
  const LabPublishResult({
    required this.published,
    this.alreadyFinal = false,
    this.critical = false,
    this.recipients = 0,
  });

  final bool published;
  final bool alreadyFinal;
  final bool critical;
  final int recipients;

  factory LabPublishResult.fromJson(Map<String, dynamic> json) =>
      LabPublishResult(
        published: json['published'] == true,
        alreadyFinal: json['reason'] == 'already_final',
        critical: json['critical'] == true,
        recipients: switch (json['recipients']) {
          final int i => i,
          final num n => n.toInt(),
          _ => 0,
        },
      );
}

/// Thin wrapper over the LAB-03 result-entry RPCs (…0078/…0082/…0083/…0084/…0085) —
/// the ONLY draft/publish/attach path (NO business logic, NO Riverpod; mirrors
/// [LabInboxRepository] / [UploadRepository]). Every clinical write goes through the
/// SECURITY DEFINER RPCs — the order is the patient-link (D5-36), so the DB is the
/// boundary (UI gating cosmetic). This is a **keepAlive** surface: the grid's row +
/// sheet writes (upsert / amend / attach / soft-remove / publish) route through it
/// directly, never an autoDispose notifier method from a transient sheet (the
/// DF-56/DF-63 disposed-`Ref` foot-gun, T-05-33).
///
/// The attach leg REUSES the [UploadRepository] reserve→verify pipeline VERBATIM
/// (compress → cap → sha256 → reserve → signed upload → save) but re-points the
/// RESERVE + SAVE at the LAB order-scoped RPCs `api_lab_create_upload_target` +
/// `api_lab_save_report_attachment` (C7 — NOT the Phase-4 `api_create_upload_target`
/// / `api_save_attachment`, which gate `has_patient_access` a lab fails).
class LabResultRepository {
  LabResultRepository(this._supabase);

  final SupabaseClient _supabase;

  /// The private bucket the report bytes live in (…0053). Never public.
  static const String _bucket = 'reports';

  // ── (1) LOAD DRAFT — the C4 bootstrap ───────────────────────────────────────

  /// Assembles the draftable [LabResultDraft] for an accepted [orderId]:
  ///   1. the AUDITED order-detail read (`api_get_lab_order_detail`) → header
  ///      (panel code · priority · App-ID · age/sex · decrypted reason);
  ///   2. **FIRST** `api_get_or_create_lab_diagnostic_report` to resolve the
  ///      `diagnostic_report_id` every subsequent upsert/attach/publish keys off
  ///      (C4 — the report id is resolved BEFORE any row seed / upsert);
  ///   3. seed the analyte rows from `panel_components` for the order's panel +
  ///      their resolved displays (`codes`) + range prefill (`analyte_reference_
  ///      catalog`) + the coded-answer options from `analyte_value_sets` (C15).
  ///
  /// The reference tables are non-PHI, SELECT-granted to any active user (…0081), so
  /// they read directly (mirroring `encounter_repository.loadReferenceRanges`).
  /// Orders without a component map start without a structured analyte.
  Future<LabResultDraft> loadDraft(String orderId) async {
    try {
      // (1) Audited header read (accepted-branch only, …0078). A pre-claim / non-
      //     holding caller 403s here → notAuthorized (the screen only reaches this
      //     route post-accept).
      final headerJson = await _supabase.rpc('api_get_lab_order_detail',
          params: {'p_order_id': orderId}) as Map<String, dynamic>;
      final header = LabOrderDetail.fromJson(headerJson);

      // (2) C4 — resolve the draft report id FIRST (idempotent get-or-create), before
      //     seeding rows or any upsert. Specimen fields are captured later via the
      //     same RPC (nulls here never wipe an existing draft — …0082 COALESCE).
      final reportId = await _supabase.rpc(
        'api_get_or_create_lab_diagnostic_report',
        params: {'p_service_request_id': orderId},
      ) as String;

      // (2b) W-7 / D5-13 — re-hydrate the persisted specimen (collected date / type / decrypted
      //      note) so a reopened draft doesn't show "Not collected" after a restart. Best-effort:
      //      a specimen-read failure returns an empty specimen and never blanks the grid.
      final (specimen, rows, report) = await (
        _loadSpecimen(orderId),
        _seedRows(header),
        _loadReportContent(reportId: reportId, serviceRequestId: orderId),
      ).wait;
      if (!const {'registered', 'partial', 'preliminary'}.contains(report.status)) {
        throw const LabResultException(LabResultErrorKind.integrity);
      }

      return LabResultDraft(
        orderId: orderId,
        diagnosticReportId: reportId,
        serviceRequestId: orderId,
        testLabel: header.testLabel,
        panelSystem: header.codeSystem,
        panelCode: header.codeCode,
        priority: header.priority,
        patientAppId: header.patientAppId,
        patientAge: header.patientAge,
        patientSex: header.patientSex,
        reason: header.reasonOrNull,
        rows: rows,
        specimen: specimen,
        attachments: report.attachments.map((file) => LabAttachment(
          id: file.id,
          fileName: file.title ?? '',
          mime: file.mime,
        )).toList(growable: false),
      );
    } on PostgrestException catch (e) {
      throw LabResultException(_kindFor(e.message));
    } catch (e) {
      if (looksOffline(e)) throw const LabResultException(LabResultErrorKind.offline);
      rethrow;
    }
  }

  /// Seeds the analyte grid from the ordered panel's `panel_components` (auto-expand,
  /// D5-06), resolving each component's display (`codes`), prefilled range
  /// (`analyte_reference_catalog`, sex-aware), and coded-answer options
  /// (`analyte_value_sets`, C15). A single-test order needs an explicit self-map.
  /// An unknown order must never be assumed to be its own analyte.
  Future<List<AnalyteRow>> _seedRows(LabOrderDetail header) async {
    final panelSystem = header.codeSystem;
    final panelCode = header.codeCode;
    if (panelSystem == null || panelCode == null) return const [];

    final componentRows = (await _supabase
            .from('panel_components')
            .select('component_system, component_code, default_unit, display_order, required_for_structured_release')
            .eq('panel_system', panelSystem)
            .eq('panel_code', panelCode)
            .order('display_order') as List<dynamic>)
        .cast<Map<String, dynamic>>();

    if (componentRows.isEmpty) return const [];

    final codes = componentRows
        .map((r) => r['component_code'] as String?)
        .whereType<String>()
        .toList(growable: false);

    final displays = await _loadCodeDisplays(codes);
    final usesRequiredCatalog = componentRows.any(
      (row) => row['required_for_structured_release'] == true,
    );
    final ranges = usesRequiredCatalog
        ? <String, _RangeBand>{}
        : await _loadRangePrefill(codes, header.patientSex);
    final valueSets = await _loadValueSets(codes);

    return componentRows.map((r) {
      final system = r['component_system'] as String? ?? panelSystem;
      final code = r['component_code'] as String? ?? '';
      final defaultUnit = r['default_unit'] as String?;
      final band = ranges[code];
      return AnalyteRow.seed(
        system: system,
        code: code,
        display: displays['$system|$code'] ?? (code.isEmpty ? header.testLabel : code),
        defaultUnit: defaultUnit,
        rangeLow: band?.unit == defaultUnit ? band?.low : null,
        rangeHigh: band?.unit == defaultUnit ? band?.high : null,
        rangeUnit: defaultUnit,
        codedOptions: valueSets[code] ?? const [],
      );
    }).toList(growable: false);
  }

  /// Resolves analyte displays from `public.codes` (SELECT-granted reference data,
  /// …0028) keyed by `system|code`.
  Future<Map<String, String>> _loadCodeDisplays(List<String> codes) async {
    if (codes.isEmpty) return const {};
    final rows = (await _supabase
            .from('codes')
            .select('system, code, display')
            .inFilter('code', codes) as List<dynamic>)
        .cast<Map<String, dynamic>>();
    final out = <String, String>{};
    for (final r in rows) {
      final system = r['system'] as String?;
      final code = r['code'] as String?;
      final display = r['display'] as String?;
      if (system != null && code != null && display != null) {
        out['$system|$code'] = display;
      }
    }
    return out;
  }

  /// Loads the sex-aware range PREFILL from `analyte_reference_catalog` (DF-48,
  /// non-authoritative — the lab confirms per observation). Picks the sex-matching
  /// band, else `both`. Absent ⇒ no prefill (the lab enters the range).
  Future<Map<String, _RangeBand>> _loadRangePrefill(
      List<String> codes, String? patientSex) async {
    if (codes.isEmpty) return const {};
    final sex = (patientSex ?? '').trim().toLowerCase();
    final rows = (await _supabase
            .from('analyte_reference_catalog')
            .select('loinc_code, unit, sex, normal_low, normal_high')
            .inFilter('loinc_code', codes) as List<dynamic>)
        .cast<Map<String, dynamic>>();
    final byCode = <String, List<Map<String, dynamic>>>{};
    for (final r in rows) {
      final code = r['loinc_code'] as String?;
      if (code == null) continue;
      (byCode[code] ??= []).add(r);
    }
    final out = <String, _RangeBand>{};
    byCode.forEach((code, candidates) {
      // Only use a matching or population-neutral prefill.
      Map<String, dynamic>? pick;
      for (final c in candidates) {
        if ((c['sex'] as String?) == sex) {
          pick = c;
          break;
        }
      }
      if (pick == null) {
        for (final candidate in candidates) {
          if (candidate['sex'] == 'both') {
            pick = candidate;
            break;
          }
        }
      }
      if (pick == null) return;
      out[code] = _RangeBand(
        low: (pick['normal_low'] as num?),
        high: (pick['normal_high'] as num?),
        unit: pick['unit'] as String?,
      );
    });
    return out;
  }

  /// Loads the coded-answer value sets (C15) from `analyte_value_sets` for the coded
  /// analytes among [codes], keyed by analyte LOINC and ordered by `display_order`.
  Future<Map<String, List<CodedAnswer>>> _loadValueSets(
      List<String> codes) async {
    if (codes.isEmpty) return const {};
    final rows = (await _supabase
            .from('analyte_value_sets')
            .select(
                'loinc_code, answer_system, answer_code, answer_display, display_order')
            .inFilter('loinc_code', codes)
            .order('display_order') as List<dynamic>)
        .cast<Map<String, dynamic>>();
    final out = <String, List<CodedAnswer>>{};
    for (final r in rows) {
      final code = r['loinc_code'] as String?;
      if (code == null) continue;
      (out[code] ??= []).add(CodedAnswer.fromValueSetRow(r));
    }
    return out;
  }

  /// Loads the coded-answer value set (C15) for a SINGLE analyte LOINC — the
  /// Add-analyte path, so a manually-added coded test (e.g. HBsAg) gets its
  /// Reactive/Non-reactive options (matching the panel seed). Empty when the
  /// analyte is not coded. Reuses [_loadValueSets] (the batched panel loader).
  Future<List<CodedAnswer>> loadValueSet(String code) async {
    final byCode = await _loadValueSets([code]);
    return byCode[code] ?? const [];
  }

  /// Reads the persisted specimen (collected date / type / DECRYPTED note) back for
  /// [serviceRequestId] via `api_get_lab_specimen` (…0094), so a reopened draft
  /// re-hydrates its specimen block instead of showing "Not collected" (W-7 / D5-13 —
  /// the specimen is otherwise write-only). Best-effort by design: any failure (a
  /// transient error, a non-holding read) returns an empty [LabSpecimen] rather than
  /// failing the whole draft load — a specimen hiccup must never blank the grid.
  Future<LabSpecimen> _loadSpecimen(String serviceRequestId) async {
    try {
      final json = await _supabase.rpc('api_get_lab_specimen',
          params: {'p_service_request_id': serviceRequestId}) as Map<String, dynamic>;
      final collectedRaw = json['collected_at'] as String?;
      return LabSpecimen(
        collectedAt: (collectedRaw != null && collectedRaw.isNotEmpty)
            ? DateTime.tryParse(collectedRaw)?.toLocal()
            : null,
        specimenType: json['specimen_type'] as String?,
        note: json['specimen_note'] as String?,
      );
    } catch (_) {
      // Non-fatal: a specimen-read failure never blanks the grid (W-7 defensive).
      return const LabSpecimen();
    }
  }

  /// Reads every observation the holding lab has ALREADY entered for a draft
  /// [diagnosticReportId] via `api_get_lab_result_draft` (…0090) — the READ side of
  /// result entry, so a re-opened draft survives a full app restart (D5-13). Each row
  /// already write-throughs on entry (…0082); this only re-reads them so the grid can
  /// re-hydrate values / units / ranges / interpretations / notes AND any manually-added
  /// (non-panel) analytes. The holding-lab authz mirrors the upsert (a non-holding lab
  /// 403s → notAuthorized). Returns `[]` for a fresh draft (no observations yet).
  Future<List<DraftObservation>> loadDraftObservations(
      String diagnosticReportId) async {
    try {
      final rows = (await _supabase.rpc('api_get_lab_result_draft', params: {
        'p_diagnostic_report_id': diagnosticReportId,
      }) as List<dynamic>)
          .cast<Map<String, dynamic>>();
      return rows.map(DraftObservation.fromJson).toList(growable: false);
    } on PostgrestException catch (e) {
      throw LabResultException(_kindFor(e.message));
    } catch (e) {
      if (looksOffline(e)) throw const LabResultException(LabResultErrorKind.offline);
      rethrow;
    }
  }

  // ── (2) DRAFT UPSERT — per-analyte write-through (C12) ───────────────────────

  /// Upserts one draft result line via `api_upsert_result_observation` (…0082),
  /// passing the resolved `p_diagnostic_report_id` + `p_service_request_id` + the
  /// full typed value set + the per-observation range + the per-analyte note through
  /// `p_note` (C12). The server recomputes the interpretation (unit-guarded) and
  /// returns the observation id (kept for a later [amend]).
  Future<String> upsertObservation({
    required String serviceRequestId,
    required String diagnosticReportId,
    required AnalyteRow row,
  }) async {
    try {
      final id = await _supabase.rpc('api_upsert_result_observation', params: {
        'p_service_request_id': serviceRequestId,
        'p_diagnostic_report_id': diagnosticReportId,
        'p_code_system': row.codeSystem,
        'p_code': row.codeCode,
        'p_code_display': row.display,
        'p_value_type': row.valueType.wire,
        'p_value_quantity': row.valueQuantity,
        'p_value_string': row.valueString,
        'p_value_boolean': row.valueBoolean,
        'p_value_integer': row.valueInteger,
        'p_value_codeable_system': row.valueCodeableSystem,
        'p_value_codeable_code': row.valueCodeableCode,
        'p_value_codeable_display': row.valueCodeableDisplay,
        'p_unit': row.unit,
        'p_range_low': row.rangeLow,
        'p_range_high': row.rangeHigh,
        'p_range_unit': row.rangeUnit,
        // The manual-critical path is expressed via an explicit override chip (below);
        // this write never sets p_manual_critical (the server default false).
        'p_interpretation_override':
            row.interpretationOverridden ? row.interpretation : null,
        'p_note': row.note,
      }) as String;
      return id;
    } on PostgrestException catch (e) {
      throw LabResultException(_kindFor(e.message));
    } catch (e) {
      if (looksOffline(e)) throw const LabResultException(LabResultErrorKind.offline);
      rethrow;
    }
  }

  /// Records the minimal specimen metadata (D5-12) by re-calling the idempotent
  /// get-or-create-report RPC with the specimen fields (…0082 COALESCE-updates the
  /// same report; the note is encrypted server-side to `specimen_note_cipher`, C12).
  Future<void> saveSpecimen({
    required String serviceRequestId,
    required LabSpecimen specimen,
  }) async {
    try {
      await _supabase.rpc('api_get_or_create_lab_diagnostic_report', params: {
        'p_service_request_id': serviceRequestId,
        'p_collected_at': specimen.collectedAt?.toUtc().toIso8601String(),
        'p_specimen_type': specimen.specimenType,
        'p_specimen_note': specimen.note,
      });
    } on PostgrestException catch (e) {
      throw LabResultException(_kindFor(e.message));
    } catch (e) {
      if (looksOffline(e)) throw const LabResultException(LabResultErrorKind.offline);
      rethrow;
    }
  }

  /// Corrects a published value in place via `api_amend_observation` (…0082, D5-18):
  /// flips the SAME observation to `status='amended'` (never a new row / DELETE).
  Future<void> amend({
    required String observationId,
    required AnalyteRow row,
  }) async {
    try {
      await _supabase.rpc('api_amend_observation', params: {
        'p_observation_id': observationId,
        'p_value_quantity': row.valueQuantity,
        'p_value_string': row.valueString,
        'p_value_boolean': row.valueBoolean,
        'p_value_integer': row.valueInteger,
        'p_value_codeable_system': row.valueCodeableSystem,
        'p_value_codeable_code': row.valueCodeableCode,
        'p_value_codeable_display': row.valueCodeableDisplay,
      });
    } on PostgrestException catch (e) {
      throw LabResultException(_kindFor(e.message));
    } catch (e) {
      if (looksOffline(e)) throw const LabResultException(LabResultErrorKind.offline);
      rethrow;
    }
  }

  // ── (3) FILE ATTACH — the reserve→verify pipeline re-pointed at the LAB RPCs (C7) ─

  /// Attaches a report file via the [UploadRepository] reserve→verify pipeline
  /// re-pointed at the LAB order-scoped RPCs (C7): compress (images) → cap → sha256 →
  /// `api_lab_create_upload_target` (the server mints `<patient>/<report>/<uuid>.ext`)
  /// → `createSignedUploadUrl` → `uploadBinaryToSignedUrl` → `api_lab_save_report_
  /// attachment` (dual-links report + encounter, verifies the object vs the
  /// reservation). Returns the saved [LabAttachment]. Rejects a > ~10 MB payload
  /// client-side FIRST (belt to the server re-check).
  Future<LabAttachment> attach({
    required String serviceRequestId,
    required String diagnosticReportId,
    required Uint8List bytes,
    required String mime,
    required String ext,
    required String fileName,
    bool isImage = false,
  }) async {
    try {
      // Compress images to the mandated recipe (reuse the UploadRepository constants).
      var payload = bytes;
      if (isImage) {
        final out = await FlutterImageCompress.compressWithList(
          bytes,
          minWidth: UploadRepository.kCompressMaxDimension,
          minHeight: UploadRepository.kCompressMaxDimension,
          quality: UploadRepository.kCompressQuality,
        );
        if (out.isEmpty) throw const LabResultException(LabResultErrorKind.generic);
        payload = out;
      }
      if (UploadRepository.exceedsSizeCap(payload.length)) {
        throw const LabResultException(LabResultErrorKind.tooLarge);
      }
      final sha = UploadRepository.sha256Hex(payload);

      // (1) The LAB reserve RPC mints the report-scoped path (C7 — NOT the Phase-4
      //     api_create_upload_target, which gates has_patient_access a lab fails).
      final path = await _supabase.rpc('api_lab_create_upload_target', params: {
        'p_service_request_id': serviceRequestId,
        'p_diagnostic_report_id': diagnosticReportId,
        'p_ext': ext,
        'p_mime': mime,
        'p_size': payload.length,
        'p_sha256': sha,
      }) as String;

      // (2) Signed upload of the bytes; the order-scoped storage INSERT policy
      //     (p_reports_object_insert_lab) re-gates it independently.
      final signed =
          await _supabase.storage.from(_bucket).createSignedUploadUrl(path);
      await _supabase.storage.from(_bucket).uploadBinaryToSignedUrl(
            path,
            signed.token,
            payload,
            FileOptions(contentType: mime),
          );

      // (3) The LAB save RPC verifies the object vs the reservation + dual-links the
      //     report + encounter (D5-22), returning the attachment id.
      final id = await _supabase.rpc('api_lab_save_report_attachment', params: {
        'p_service_request_id': serviceRequestId,
        'p_diagnostic_report_id': diagnosticReportId,
        'p_path': path,
        'p_mime': mime,
        'p_size': payload.length,
        'p_sha256': sha,
        'p_title': fileName,
      }) as String;

      return LabAttachment.fromSaved(
        id: id,
        fileName: fileName,
        mime: mime,
        sizeBytes: payload.length,
      );
    } on PostgrestException catch (e) {
      throw LabResultException(_kindFor(e.message));
    } on StorageException {
      throw const LabResultException(LabResultErrorKind.integrity);
    } catch (e) {
      if (e is LabResultException) rethrow;
      if (looksOffline(e)) throw const LabResultException(LabResultErrorKind.offline);
      rethrow;
    }
  }

  /// Opens the exact released report referenced by the laboratory worklist.
  /// The backend independently authorizes the holding facility and filters PHI.
  Future<LabPublishedReport> loadPublishedReport({
    required String reportId,
    required String serviceRequestId,
  }) async {
    final report = await _loadReportContent(
      reportId: reportId,
      serviceRequestId: serviceRequestId,
    );
    if (!const {'final', 'amended', 'corrected', 'appended'}.contains(report.status)) {
      throw const LabResultException(LabResultErrorKind.integrity);
    }
    return report;
  }

  Future<LabPublishedReport> _loadReportContent({
    required String reportId,
    required String serviceRequestId,
  }) async {
    try {
      final data = await _supabase.rpc(
        'api_get_lab_report_content',
        params: {'p_diagnostic_report_id': reportId},
      );
      if (data is! Map<String, dynamic> ||
          data['id'] != reportId ||
          data['service_request_id'] != serviceRequestId) {
        throw const LabResultException(LabResultErrorKind.integrity);
      }
      return LabPublishedReport.fromJson(data);
    } on PostgrestException catch (e) {
      throw LabResultException(_kindFor(e.message));
    } catch (e) {
      if (looksOffline(e)) throw const LabResultException(LabResultErrorKind.offline);
      rethrow;
    }
  }

  /// Mints a short-TTL signed URL to preview an attached report file: the
  /// order-scoped read-back RPC (`api_lab_get_attachment_signed_url`, …0083 — audited)
  /// returns the ownership-verified path, then the client mints the URL (re-gated by
  /// the order-scoped storage SELECT policy).
  Future<String> attachmentSignedUrl(String attachmentId) async {
    try {
      final path = await _supabase.rpc('api_lab_get_attachment_signed_url',
          params: {'p_attachment_id': attachmentId}) as String;
      return await _supabase.storage.from(_bucket).createSignedUrl(path, 60);
    } on PostgrestException catch (e) {
      throw LabResultException(_kindFor(e.message));
    } on StorageException {
      throw const LabResultException(LabResultErrorKind.integrity);
    } catch (e) {
      if (looksOffline(e)) throw const LabResultException(LabResultErrorKind.offline);
      rethrow;
    }
  }

  /// Soft-removes an attached file (DF-59, D5-23) via
  /// `api_mark_attachment_entered_in_error` (…0084): a status flip to
  /// `entered-in-error` (NEVER a hard DELETE) that instantly revokes its read + drops
  /// it from lists. Only the HOLDING lab may remove (server-enforced).
  Future<void> softRemove(String attachmentId, {String? reason}) async {
    try {
      await _supabase.rpc('api_mark_attachment_entered_in_error', params: {
        'p_attachment_id': attachmentId,
        'p_reason': reason,
      });
    } on PostgrestException catch (e) {
      throw LabResultException(_kindFor(e.message));
    } catch (e) {
      if (looksOffline(e)) throw const LabResultException(LabResultErrorKind.offline);
      rethrow;
    }
  }

  // ── (4) PUBLISH — the server-verified re-auth composition (C10/AUTH-07) ───────

  /// Publishes the draft report via `publish_report(p_diagnostic_report_id,
  /// p_stepup_password)` (…0085): the account password captured by the AUTH-07 re-auth
  /// confirm is SERVER-verified (bcrypt-vs-auth.users, C10) BEFORE any write; a
  /// wrong/absent password raises `reauth_required` → [LabResultErrorKind.reauthRequired]
  /// (never a silent success). A blank report raises `empty_report` (D5-20). On
  /// success the write+audit+notify compose and the result auto-flows into the
  /// patient timeline (D5-15). A double-publish returns `already_final` (no re-notify).
  Future<LabPublishResult> publish({
    required String diagnosticReportId,
    required String stepupPassword,
  }) async {
    try {
      final result = await _supabase.rpc('publish_report', params: {
        'p_diagnostic_report_id': diagnosticReportId,
        'p_stepup_password': stepupPassword,
      }) as Map<String, dynamic>;
      return LabPublishResult.fromJson(result);
    } on PostgrestException catch (e) {
      throw LabResultException(_kindFor(e.message));
    } catch (e) {
      if (looksOffline(e)) throw const LabResultException(LabResultErrorKind.offline);
      rethrow;
    }
  }

  /// Maps a server P0001 message onto the typed [LabResultErrorKind] (mirrors
  /// `UploadRepository._kindFor`).
  LabResultErrorKind _kindFor(String message) {
    if (message.contains('reauth_required')) {
      return LabResultErrorKind.reauthRequired;
    }
    if (message.contains('empty_report')) return LabResultErrorKind.emptyReport;
    if (message.contains('incomplete_lab_panel')) {
      return LabResultErrorKind.incompletePanel;
    }
    if (message.contains('file_too_large')) return LabResultErrorKind.tooLarge;
    if (message.contains('bad_extension')) return LabResultErrorKind.badExtension;
    if (message.contains('path_patient_mismatch') ||
        message.contains('path_report_mismatch') ||
        message.contains('unreserved_path') ||
        message.contains('object_not_found') ||
        message.contains('object_metadata_mismatch') ||
        message.contains('report_not_for_order')) {
      return LabResultErrorKind.integrity;
    }
    if (message.contains('not_authorized') ||
        message.contains('not_authenticated')) {
      return LabResultErrorKind.notAuthorized;
    }
    return LabResultErrorKind.generic;
  }
}

/// A prefilled reference band (`analyte_reference_catalog` row) — internal to the
/// seed assembly.
class _RangeBand {
  const _RangeBand({this.low, this.high, this.unit});
  final num? low;
  final num? high;
  final String? unit;
}

/// One already-entered draft observation returned by `api_get_lab_result_draft`
/// (…0090) — the read side of result entry. Carries the persisted typed value + the
/// confirmed unit + the per-observation reference range + the interpretation (+ its
/// overridden marker) + the DECRYPTED per-analyte note + the observation id, so a
/// re-opened draft re-hydrates every entered row (and any manually-added non-panel
/// analyte) onto the grid after an app restart. A plain-immutable DTO with a defensive
/// [fromJson] (mirrors [AnalyteRow] / [CodedAnswer] — NOT `@freezed`). The JSON keys are
/// the client-facing names the RPC emits (`code` ← code_code, `unit` ← value_unit,
/// `range_*` ← reference_range_*, `note` ← decrypted note_cipher).
class DraftObservation {
  const DraftObservation({
    required this.id,
    required this.codeSystem,
    required this.codeCode,
    this.codeDisplay,
    this.valueType = LabValueType.quantity,
    this.valueQuantity,
    this.valueString,
    this.valueBoolean,
    this.valueInteger,
    this.valueCodeableSystem,
    this.valueCodeableCode,
    this.valueCodeableDisplay,
    this.unit,
    this.rangeLow,
    this.rangeHigh,
    this.rangeUnit,
    this.interpretation,
    this.interpretationOverridden = false,
    this.note,
    this.status,
  });

  final String id;
  final String codeSystem;
  final String codeCode;
  final String? codeDisplay;
  final LabValueType valueType;
  final num? valueQuantity;
  final String? valueString;
  final bool? valueBoolean;
  final int? valueInteger;
  final String? valueCodeableSystem;
  final String? valueCodeableCode;
  final String? valueCodeableDisplay;
  final String? unit;
  final num? rangeLow;
  final num? rangeHigh;
  final String? rangeUnit;
  final String? interpretation;
  final bool interpretationOverridden;
  final String? note;
  final String? status;

  /// The stable row identity (analyte LOINC) — matches [AnalyteRow.key].
  String get key => '$codeSystem|$codeCode';

  /// Defensive parse of one `api_get_lab_result_draft` element (an absent numeric/
  /// string field stays null; the value_type maps to the [LabValueType] discriminator).
  factory DraftObservation.fromJson(Map<String, dynamic> json) => DraftObservation(
        id: json['id'] as String,
        codeSystem: json['code_system'] as String? ?? '',
        codeCode: json['code'] as String? ?? '',
        codeDisplay: json['code_display'] as String?,
        valueType: LabValueType.fromWire(json['value_type'] as String?),
        valueQuantity: json['value_quantity'] as num?,
        valueString: json['value_string'] as String?,
        valueBoolean: json['value_boolean'] as bool?,
        valueInteger: (json['value_integer'] as num?)?.toInt(),
        valueCodeableSystem: json['value_codeable_system'] as String?,
        valueCodeableCode: json['value_codeable_code'] as String?,
        valueCodeableDisplay: json['value_codeable_display'] as String?,
        unit: json['unit'] as String?,
        rangeLow: json['range_low'] as num?,
        rangeHigh: json['range_high'] as num?,
        rangeUnit: json['range_unit'] as String?,
        interpretation: json['interpretation'] as String?,
        interpretationOverridden: json['interpretation_overridden'] == true,
        note: json['note'] as String?,
        status: json['status'] as String?,
      );
}


class LabPublishedReport {
  const LabPublishedReport({
    required this.status,
    required this.observations,
    required this.attachments,
    this.specimenType,
    this.collectedAt,
    this.issuedAt,
    this.conclusion,
  });

  final String status;
  final List<DraftObservation> observations;
  final List<LabPublishedAttachment> attachments;
  final String? specimenType;
  final DateTime? collectedAt;
  final DateTime? issuedAt;
  final String? conclusion;

  factory LabPublishedReport.fromJson(Map<String, dynamic> json) {
    return LabPublishedReport(
      status: json['status'] as String,
      observations: (json['observations'] as List)
          .map((row) => DraftObservation.fromJson((row as Map).cast<String, dynamic>()))
          .toList(growable: false),
      attachments: (json['attachments'] as List)
          .map((row) {
            final file = row as Map;
            return LabPublishedAttachment(
              id: file['id'] as String,
              title: file['title'] as String?,
              mime: file['mime'] as String?,
            );
          }).toList(growable: false),
      specimenType: json['specimen_type'] as String?,
      collectedAt: DateTime.tryParse(json['collected_at'] as String? ?? ''),
      issuedAt: DateTime.tryParse(json['issued_at'] as String? ?? ''),
      conclusion: json['conclusion'] as String?,
    );
  }
}

class LabPublishedAttachment {
  const LabPublishedAttachment({required this.id, this.title, this.mime});

  final String id;
  final String? title;
  final String? mime;
}
