import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../data/lab_result_repository.dart';
import '../domain/lab_results_list.dart';
import '../providers/lab_result_provider.dart';

/// Read-only view of the selected lab report. It never opens or creates a draft.
class LabPublishedReportScreen extends ConsumerStatefulWidget {
  const LabPublishedReportScreen({super.key, required this.report});

  final LabReportRow report;

  @override
  ConsumerState<LabPublishedReportScreen> createState() =>
      _LabPublishedReportScreenState();
}

class _LabPublishedReportScreenState
    extends ConsumerState<LabPublishedReportScreen> {
  late Future<LabPublishedReport> _report;
  String? _opening;

  @override
  void initState() {
    super.initState();
    _report = _load();
  }

  Future<LabPublishedReport> _load() {
    return ref
        .read(labResultRepositoryProvider)
        .loadPublishedReport(
          reportId: widget.report.id,
          serviceRequestId: widget.report.serviceRequestId!,
        );
  }

  Future<void> _openAttachment(LabPublishedAttachment attachment) async {
    setState(() => _opening = attachment.id);
    try {
      final url = await ref
          .read(labResultRepositoryProvider)
          .attachmentSignedUrl(attachment.id);
      final uri = Uri.tryParse(url);
      if (!mounted) return;
      if (uri == null ||
          uri.host.isEmpty ||
          (uri.scheme != 'https' && uri.scheme != 'http') ||
          !await launchUrl(uri, mode: LaunchMode.inAppBrowserView)) {
        throw const LabResultException(LabResultErrorKind.integrity);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.reportsOpenError),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.reportsViewerTitle)),
      body: FutureBuilder<LabPublishedReport>(
        future: _report,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final report = snapshot.data;
          if (report == null) {
            return Center(
              child: Padding(
                padding: EdgeInsets.all(dimens.md),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(l10n.reportsOpenError),
                    TextButton(
                      onPressed: () => setState(() => _report = _load()),
                      child: Text(l10n.reportsRetry),
                    ),
                  ],
                ),
              ),
            );
          }

          final text = Theme.of(context).textTheme;
          final date = MaterialLocalizations.of(context);
          String dateTime(DateTime value) {
            final local = value.toLocal();
            return '${date.formatMediumDate(local)} '
                '${date.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
          }

          final status = switch (report.status) {
            'amended' => l10n.labPublishedAmended,
            'corrected' => l10n.labPublishedCorrected,
            'appended' => l10n.labPublishedAppended,
            _ => l10n.labReportStatusFinal,
          };
          final hasConclusion = report.conclusion?.trim().isNotEmpty ?? false;

          return ListView(
            padding: EdgeInsets.all(dimens.md),
            children: [
              Text(widget.report.testLabel, style: text.titleLarge),
              Text(l10n.labResultsAppIdShort(widget.report.appIdLabel)),
              Text(status, style: text.labelLarge),
              if (report.specimenType?.isNotEmpty ?? false)
                Text('${l10n.labResultSpecimenType}: ${report.specimenType}'),
              if (report.collectedAt case final collected?)
                Text('${l10n.labPublishedCollected}: ${dateTime(collected)}'),
              if (report.issuedAt case final issued?)
                Text('${l10n.labPublishedIssued}: ${dateTime(issued)}'),
              SizedBox(height: dimens.md),
              if (hasConclusion) ...[
                Text(l10n.labPublishedConclusion, style: text.titleMedium),
                SelectableText(report.conclusion!),
                SizedBox(height: dimens.md),
              ],
              if (report.observations.isEmpty &&
                  report.attachments.isEmpty &&
                  !hasConclusion)
                Text(l10n.labPublishedMissingPayload),
              for (final observation in report.observations) ...[
                _Observation(observation: observation),
                const Divider(),
              ],
              if (report.attachments.isNotEmpty)
                Text(l10n.labResultAttachSection, style: text.titleMedium),
              for (final attachment in report.attachments)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.description_outlined),
                  title: Text(
                    attachment.title?.trim().isNotEmpty == true
                        ? attachment.title!
                        : l10n.labPublishedAttachment,
                  ),
                  trailing: _opening == attachment.id
                      ? const SizedBox.square(
                          dimension: 24,
                          child: CircularProgressIndicator(),
                        )
                      : const Icon(Icons.chevron_right),
                  enabled: _opening == null,
                  onTap: () => _openAttachment(attachment),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Observation extends StatelessWidget {
  const _Observation({required this.observation});

  final DraftObservation observation;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final value =
        observation.valueCodeableDisplay ??
        observation.valueCodeableCode ??
        observation.valueQuantity ??
        observation.valueInteger ??
        observation.valueBoolean ??
        observation.valueString;
    final valueLabel = [
      value?.toString() ?? l10n.labPublishedValueUnavailable,
      observation.unit,
      observation.interpretation,
    ].whereType<String>().where((item) => item.isNotEmpty).join(' · ');
    final (low, high) = (observation.rangeLow, observation.rangeHigh);
    final range = switch ((low, high)) {
      (final num a, final num b) => '$a–$b',
      (final num a, null) => '≥ $a',
      (null, final num b) => '≤ $b',
      _ => null,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          observation.codeDisplay?.trim().isNotEmpty == true
              ? observation.codeDisplay!
              : observation.codeCode,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        SelectableText(valueLabel),
        if (range != null)
          Text(
            l10n.labResultRangeLabel(
              [range, observation.rangeUnit].whereType<String>().join(' '),
            ),
          ),
        if (observation.note?.trim().isNotEmpty == true)
          SelectableText(observation.note!),
      ],
    );
  }
}
