import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/motion/wumi_motion.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/wumi_logo.dart';
import '../certificate_models.dart';
import '../certificate_providers.dart';

/// Patient-facing Digital Medical Certificates Wallet card backed by
/// `api_list_patient_certificates` (migration `0219`).
///
/// Features:
/// - Official [WumiLogo.mark] crest (`height: 20`).
/// - Copyable `WMC-` verification code chip.
/// - Expandable [QrImageView] rendered on a high-contrast solid white quiet
///   zone (`T-03`) for reliable employer/clinic optical scanning in all themes.
/// - Validity window, revoked/expired status pills, [WumiAnimatedEntrance],
///   and `silentOnError: true` support for calm embedding on `PatientHomeScreen`.
class PatientCertificatesWalletCard extends ConsumerStatefulWidget {
  const PatientCertificatesWalletCard({
    super.key,
    this.patientId,
    this.facilityId,
    this.silentOnError = false,
    this.maxVisible = 4,
    this.margin = EdgeInsetsDirectional.zero,
  });

  /// When `null`, reads [myCertificatesProvider] for the signed-in patient.
  final String? patientId;

  /// Optional facility scope when viewed by a clinician.
  final String? facilityId;

  /// When true, collapses quietly on loading, error, or empty certificate list.
  final bool silentOnError;

  /// Maximum certificates shown before offering an inline expand toggle.
  final int maxVisible;

  /// Outer margin applied only when visible content renders.
  final EdgeInsetsGeometry margin;

  @override
  ConsumerState<PatientCertificatesWalletCard> createState() =>
      _PatientCertificatesWalletCardState();
}

class _PatientCertificatesWalletCardState
    extends ConsumerState<PatientCertificatesWalletCard> {
  final Set<String> _expandedQrIds = <String>{};
  bool _showAll = false;

  void _toggleQr(String certId) {
    setState(() {
      if (_expandedQrIds.contains(certId)) {
        _expandedQrIds.remove(certId);
      } else {
        _expandedQrIds.add(certId);
      }
    });
  }

  Future<void> _copyCode(BuildContext context, String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text('Verification code $code copied'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final patientId = widget.patientId;
    final asyncCertificates = patientId == null
        ? ref.watch(myCertificatesProvider)
        : ref.watch(
            patientCertificatesProvider(
              (patientId: patientId, facilityId: widget.facilityId),
            ),
          );

    return asyncCertificates.when(
      loading: () => widget.silentOnError
          ? const SizedBox.shrink()
          : Padding(
              padding: widget.margin,
              child: const _CertificatesSkeletonCard(),
            ),
      error: (_, __) => widget.silentOnError
          ? const SizedBox.shrink()
          : Padding(
              padding: widget.margin,
              child: _CertificatesErrorCard(
                onRetry: () {
                  if (patientId == null) {
                    ref.invalidate(myCertificatesProvider);
                  } else {
                    ref.invalidate(
                      patientCertificatesProvider(
                        (patientId: patientId, facilityId: widget.facilityId),
                      ),
                    );
                  }
                },
              ),
            ),
      data: (certificates) {
        if (certificates.isEmpty && widget.silentOnError) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: widget.margin,
          child: WumiAnimatedEntrance(
            child: _CertificatesWalletBody(
              certificates: certificates,
              maxVisible: widget.maxVisible,
              showAll: _showAll,
              expandedQrIds: _expandedQrIds,
              onToggleShowAll: () => setState(() => _showAll = !_showAll),
              onToggleQr: _toggleQr,
              onCopyCode: (code) => _copyCode(context, code),
            ),
          ),
        );
      },
    );
  }
}

class _CertificatesWalletBody extends StatelessWidget {
  const _CertificatesWalletBody({
    required this.certificates,
    required this.maxVisible,
    required this.showAll,
    required this.expandedQrIds,
    required this.onToggleShowAll,
    required this.onToggleQr,
    required this.onCopyCode,
  });

  final List<MedicalCertificate> certificates;
  final int maxVisible;
  final bool showAll;
  final Set<String> expandedQrIds;
  final VoidCallback onToggleShowAll;
  final ValueChanged<String> onToggleQr;
  final ValueChanged<String> onCopyCode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final wumi = theme.extension<WumiColors>();
    final border = wumi?.border ?? scheme.outlineVariant;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;

    final now = DateTime.now();
    final validity = certificates
        .map((certificate) => certificate.validityAt(now))
        .toList(growable: false);
    final activeCount = validity
        .where((state) => state == CertificateValidity.active)
        .length;
    final visible = showAll || certificates.length <= maxVisible
        ? certificates
        : certificates.take(maxVisible).toList(growable: false);

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: border),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const WumiLogo.mark(
                      height: 20,
                      semanticLabel: 'Wumi Health Medical Certificates',
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Medical Certificates',
                        style: theme.textTheme.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                if (certificates.isNotEmpty)
                  Text(
                    '$activeCount active · ${certificates.length} total',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (certificates.isEmpty)
              Text(
                'No digital medical certificates issued yet.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: textSecondary,
                ),
              )
            else ...[
              for (var i = 0; i < visible.length; i++) ...[
                if (i > 0) Divider(height: 24, color: border),
                _CertificateWalletItem(
                  certificate: visible[i],
                  validity: validity[i],
                  qrExpanded: expandedQrIds.contains(visible[i].id),
                  onToggleQr: () => onToggleQr(visible[i].id),
                  onCopyCode: () => onCopyCode(visible[i].verificationCode),
                ),
              ],
              if (certificates.length > maxVisible) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    onPressed: onToggleShowAll,
                    child: Text(
                      showAll
                          ? 'Show fewer'
                          : 'Show all ${certificates.length} certificates',
                    ),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _CertificateWalletItem extends StatelessWidget {
  const _CertificateWalletItem({
    required this.certificate,
    required this.validity,
    required this.qrExpanded,
    required this.onToggleQr,
    required this.onCopyCode,
  });

  final MedicalCertificate certificate;
  final CertificateValidity validity;
  final bool qrExpanded;
  final VoidCallback onToggleQr;
  final VoidCallback onCopyCode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final wumi = theme.extension<WumiColors>();
    final border = wumi?.border ?? scheme.outlineVariant;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;
    final isDark = theme.brightness == Brightness.dark;

    final Color statusFg;
    final Color statusBg;
    final IconData statusIcon;
    final String statusLabel;

    if (validity == CertificateValidity.revoked) {
      statusFg = wumi?.labCritical ?? scheme.error;
      statusBg = isDark
          ? scheme.surface
          : (wumi?.labCriticalBg ?? scheme.errorContainer);
      statusIcon = Symbols.cancel;
      statusLabel = 'Revoked';
    } else if (validity == CertificateValidity.expired) {
      statusFg = wumi?.labAbnormal ?? scheme.tertiary;
      statusBg = isDark
          ? scheme.surface
          : (wumi?.labAbnormalBg ?? scheme.tertiaryContainer);
      statusIcon = Symbols.schedule;
      statusLabel = 'Expired';
    } else if (validity == CertificateValidity.upcoming) {
      statusFg = textSecondary;
      statusBg = scheme.surface;
      statusIcon = Symbols.event;
      statusLabel = 'Not yet valid';
    } else {
      statusFg = wumi?.labNormal ?? scheme.primary;
      statusBg = isDark
          ? scheme.surface
          : (wumi?.labNormalBg ?? scheme.primaryContainer);
      statusIcon = Symbols.verified;
      statusLabel = 'Verified';
    }

    final validityLabel = certificate.validUntil == null
        ? 'Valid from ${_formatDate(certificate.validFrom)}'
        : '${_formatDate(certificate.validFrom)} – ${_formatDate(certificate.validUntil!)}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _StatusChip(
              icon: statusIcon,
              label: statusLabel,
              foreground: statusFg,
              background: statusBg,
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: border),
              ),
              child: Text(
                certificate.certificateType.label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          certificate.title,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          certificate.summaryText,
          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurface),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 4,
          children: [
            Text(
              validityLabel,
              style: theme.textTheme.labelSmall?.copyWith(
                color: textSecondary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              certificate.displayFacilityName,
              style: theme.textTheme.labelSmall?.copyWith(color: textSecondary),
            ),
            Text(
              certificate.displayIssuedBy,
              style: theme.textTheme.labelSmall?.copyWith(color: textSecondary),
            ),
          ],
        ),
        if (certificate.isRevoked && certificate.revocationReason != null) ...[
          const SizedBox(height: 6),
          Text(
            'Revocation note: ${certificate.revocationReason}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: wumi?.labCritical ?? scheme.error,
            ),
          ),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ActionChip(
              key: Key('cert_copy_code_${certificate.id}'),
              avatar: Icon(
                Symbols.content_copy,
                size: 15,
                color: scheme.onSecondaryContainer,
              ),
              label: Text(
                certificate.verificationCode,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              onPressed: onCopyCode,
            ),
            OutlinedButton.icon(
              key: Key('cert_toggle_qr_${certificate.id}'),
              onPressed: onToggleQr,
              icon: Icon(
                qrExpanded ? Symbols.expand_less : Symbols.qr_code_2,
                size: 16,
              ),
              label: Text(qrExpanded ? 'Hide QR' : 'Show QR'),
            ),
          ],
        ),
        if (qrExpanded) ...[
          const SizedBox(height: 12),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Constitution T-03: Solid white quiet zone with dark modules
                // in all 4 themes so optical scanners read on the first pass.
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: border),
                  ),
                  child: QrImageView(
                    key: Key('cert_qr_view_${certificate.id}'),
                    data: certificate.verificationQrPayload,
                    version: QrVersions.auto,
                    size: 164,
                    backgroundColor: Colors.white,
                    eyeStyle: const QrEyeStyle(
                      eyeShape: QrEyeShape.square,
                      color: Colors.black,
                    ),
                    dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: Colors.black,
                    ),
                    gapless: true,
                    semanticsLabel:
                        'Verification QR for ${certificate.verificationCode}',
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Zero-PHI scan · ${certificate.verificationCode}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.icon,
    required this.label,
    required this.foreground,
    required this.background,
  });

  final IconData icon;
  final String label;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: foreground.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: foreground),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ],
      ),
    );
  }
}

/// Clinician modal bottom sheet for issuing a tamper-evident medical
/// certificate (`api_issue_medical_certificate`).
class IssueCertificateSheet extends ConsumerStatefulWidget {
  const IssueCertificateSheet({
    super.key,
    required this.patientId,
    required this.facilityId,
    this.patientName = 'Patient',
    this.encounterId,
    this.onIssue,
    this.onIssued,
  });

  final String patientId;
  final String facilityId;
  final String patientName;
  final String? encounterId;

  /// Optional override callback for issuing (useful in tests). When omitted,
  /// calls [certificateRepositoryProvider].
  final Future<IssuedCertificateReceipt> Function(
    IssueCertificatePayload payload,
  )? onIssue;

  /// Called with the issued receipt after a successful save.
  final ValueChanged<IssuedCertificateReceipt>? onIssued;

  /// Opens [IssueCertificateSheet] as a modal bottom sheet.
  static Future<IssuedCertificateReceipt?> show(
    BuildContext context, {
    required String patientId,
    required String facilityId,
    String patientName = 'Patient',
    String? encounterId,
    Future<IssuedCertificateReceipt> Function(
      IssueCertificatePayload payload,
    )? onIssue,
  }) {
    return showModalBottomSheet<IssuedCertificateReceipt>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => IssueCertificateSheet(
        patientId: patientId,
        facilityId: facilityId,
        patientName: patientName,
        encounterId: encounterId,
        onIssue: onIssue,
        onIssued: (receipt) => Navigator.of(sheetContext).pop(receipt),
      ),
    );
  }

  @override
  ConsumerState<IssueCertificateSheet> createState() =>
      _IssueCertificateSheetState();
}

class _IssueCertificateSheetState extends ConsumerState<IssueCertificateSheet> {
  static DateTime _todayDateOnly() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  CertificateType _selectedType = CertificateType.medicalFitness;
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _summaryController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  DateTime _validFrom = _todayDateOnly();
  DateTime? _validUntil;
  bool _submitting = false;
  String? _errorMessage;

  @override
  void dispose() {
    _titleController.dispose();
    _summaryController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _pickValidFrom() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _validFrom,
      firstDate: DateTime(2020),
      lastDate: DateTime(_validFrom.year + 5),
    );
    if (picked != null && mounted) {
      setState(() {
        _validFrom = picked;
        if (_validUntil != null && _validUntil!.isBefore(picked)) {
          _validUntil = null;
        }
      });
    }
  }

  Future<void> _pickValidUntil() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _validUntil ?? _validFrom.add(const Duration(days: 3)),
      firstDate: _validFrom,
      lastDate: DateTime(_validFrom.year + 10),
    );
    if (picked != null && mounted) {
      setState(() => _validUntil = picked);
    }
  }

  Future<void> _submit() async {
    final title = _titleController.text.trim();
    final summary = _summaryController.text.trim();

    if (title.length < 4 || title.length > 160) {
      setState(() {
        _errorMessage = 'Title must be between 4 and 160 characters.';
      });
      return;
    }
    if (summary.length < 10 || summary.length > 2000) {
      setState(() {
        _errorMessage =
            'Certificate attestation must be at least 10 characters.';
      });
      return;
    }
    if (_validUntil != null && _validUntil!.isBefore(_validFrom)) {
      setState(() {
        _errorMessage = 'Valid until date cannot be before valid from date.';
      });
      return;
    }

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    final payload = IssueCertificatePayload(
      patientId: widget.patientId,
      facilityId: widget.facilityId,
      certificateType: _selectedType,
      title: title,
      summaryText: summary,
      validFrom: _validFrom,
      validUntil: _validUntil,
      encounterId: widget.encounterId,
      clinicalNotes: _notesController.text.trim().isEmpty
          ? null
          : _notesController.text.trim(),
    );

    try {
      final receipt = widget.onIssue != null
          ? await widget.onIssue!(payload)
          : await ref.read(certificateRepositoryProvider).issueCertificate(
                patientId: payload.patientId,
                facilityId: payload.facilityId,
                certificateType: payload.certificateType,
                title: payload.title,
                summaryText: payload.summaryText,
                validFrom: payload.validFrom,
                validUntil: payload.validUntil,
                encounterId: payload.encounterId,
                clinicalNotes: payload.clinicalNotes,
              );
      if (!mounted) return;
      ref.invalidate(
        patientCertificatesProvider(
          (patientId: widget.patientId, facilityId: widget.facilityId),
        ),
      );
      ref.invalidate(myCertificatesProvider);
      setState(() => _submitting = false);
      widget.onIssued?.call(receipt);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = 'Unable to issue certificate right now. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final wumi = theme.extension<WumiColors>();
    final primary = wumi?.primary ?? scheme.primary;
    final border = wumi?.border ?? scheme.outlineVariant;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SingleChildScrollView(
      padding: EdgeInsetsDirectional.fromSTEB(16, 16, 16, 16 + bottomInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Symbols.description, size: 22, color: primary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Issue medical certificate',
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(
                      widget.patientName,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Symbols.close),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_errorMessage != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(
                    Symbols.error,
                    size: 16,
                    color: scheme.onErrorContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _errorMessage!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onErrorContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          InputDecorator(
            decoration: InputDecoration(
              labelText: 'Certificate type',
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: border),
              ),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<CertificateType>(
                key: const Key('certificate_type_dropdown'),
                isExpanded: true,
                isDense: true,
                value: _selectedType,
                items: CertificateType.values
                    .map(
                      (t) => DropdownMenuItem<CertificateType>(
                        value: t,
                        child: Text(t.label),
                      ),
                    )
                    .toList(growable: false),
                onChanged: _submitting
                    ? null
                    : (value) {
                        if (value != null) {
                          setState(() => _selectedType = value);
                        }
                      },
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('certificate_title_input'),
            controller: _titleController,
            enabled: !_submitting,
            maxLength: 160,
            decoration: const InputDecoration(
              labelText: 'Certificate title',
              hintText: 'e.g. Medical Fitness Certificate',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onChanged: (_) {
              if (_errorMessage != null) {
                setState(() => _errorMessage = null);
              }
            },
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('certificate_summary_input'),
            controller: _summaryController,
            enabled: !_submitting,
            minLines: 3,
            maxLines: 5,
            maxLength: 2000,
            decoration: const InputDecoration(
              labelText: 'Attestation summary (min 10 chars)',
              hintText:
                  'Patient examined and advised 3 days of medical rest…',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onChanged: (_) {
              if (_errorMessage != null) {
                setState(() => _errorMessage = null);
              }
            },
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              OutlinedButton.icon(
                onPressed: _submitting ? null : _pickValidFrom,
                icon: const Icon(Symbols.calendar_today, size: 16),
                label: Text('From: ${_formatDate(_validFrom)}'),
              ),
              OutlinedButton.icon(
                onPressed: _submitting ? null : _pickValidUntil,
                icon: const Icon(Symbols.schedule, size: 16),
                label: Text(
                  _validUntil == null
                      ? 'Valid until (optional)'
                      : 'Until: ${_formatDate(_validUntil!)}',
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('certificate_notes_input'),
            controller: _notesController,
            enabled: !_submitting,
            minLines: 2,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Private clinical notes (optional)',
              hintText: 'Never shared in zero-PHI QR verification',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const Key('certificate_submit_button'),
            onPressed: _submitting ? null : _submit,
            icon: _submitting
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: scheme.onPrimary,
                    ),
                  )
                : const Icon(Symbols.verified, size: 18),
            label: Text(_submitting ? 'Issuing…' : 'Issue certificate'),
          ),
        ],
      ),
    );
  }
}

class _CertificatesSkeletonCard extends StatelessWidget {
  const _CertificatesSkeletonCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wumi = theme.extension<WumiColors>();
    final border = wumi?.border ?? theme.colorScheme.outlineVariant;

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: border),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Row(
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Loading Medical Certificates…',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CertificatesErrorCard extends StatelessWidget {
  const _CertificatesErrorCard({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wumi = theme.extension<WumiColors>();
    final border = wumi?.border ?? theme.colorScheme.outlineVariant;

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: border),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Text(
              'Medical certificates are unavailable right now.',
              style: theme.textTheme.bodySmall,
            ),
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Symbols.refresh, size: 16),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatDate(DateTime dt) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
}
