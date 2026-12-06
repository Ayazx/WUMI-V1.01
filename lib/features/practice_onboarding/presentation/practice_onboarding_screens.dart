import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/inline_banner.dart';
import '../../../core/widgets/specialty_multi_select.dart';
import '../../appointments/data/specialty_repository.dart';
import '../../../l10n/app_localizations.dart';
import '../../onboarding/data/w13_rpc.dart';
import '../../onboarding/presentation/w13_widgets.dart';
import '../data/practice_onboarding_repository.dart';

/// The web app's origin, for the practice-setup hand-off (`--dart-define=WUMI_WEB_URL=https://…`).
/// Empty → the status screen tells the doctor where to go instead of linking.
// ignore: do_not_use_environment
const String kWumiWebUrl = String.fromEnvironment('WUMI_WEB_URL');

/// A pending solo doctor or dentist sends their PMDC registration, specialties,
/// qualifications and documents for review (`api_submit_practitioner_verification`).
/// Practice setup after approval (hours, fee, services, profile) stays on the web.
class PracticeOnboardingScreen extends ConsumerStatefulWidget {
  const PracticeOnboardingScreen({super.key, this.practiceType});

  /// 'medical' or 'dental' from the register screen (`?type=`); null = ask.
  final String? practiceType;

  @override
  ConsumerState<PracticeOnboardingScreen> createState() => _PracticeOnboardingScreenState();
}

class _SpecialtyEvidence {
  final degree = TextEditingController();
  final institution = TextEditingController();
  final year = TextEditingController();
  String? certificateId;
  String? certificateName;

  void dispose() {
    degree.dispose();
    institution.dispose();
    year.dispose();
  }
}

class _PracticeOnboardingScreenState extends ConsumerState<PracticeOnboardingScreen> {
  late String _type = widget.practiceType == 'dental' ? 'dental' : 'medical';
  final _pmdc = TextEditingController();
  final _name = TextEditingController();
  final _father = TextEditingController();
  final _cnic = TextEditingController();
  String? _category;
  List<String> _codes = const [];
  String? _primary;
  final Map<String, _SpecialtyEvidence> _evidence = {};

  /// kind → (document id, file name) for the non-specialty documents.
  final Map<String, (String, String)> _docs = {};
  String? _uploading;
  bool _busy = false;
  bool _showMissing = false;
  Object? _error;
  String? _requestId;

  @override
  void dispose() {
    for (final c in [_pmdc, _name, _father, _cnic]) {
      c.dispose();
    }
    for (final e in _evidence.values) {
      e.dispose();
    }
    super.dispose();
  }

  Future<(String, String)?> _pickAndUpload(String kind) async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
      withData: true,
    );
    final file = picked?.files.firstOrNull;
    if (file == null || file.bytes == null) return null;
    setState(() {
      _uploading = kind;
      _error = null;
    });
    try {
      final id = await ref
          .read(practiceOnboardingRepositoryProvider)
          .uploadCredential(kind: kind, fileName: file.name, bytes: file.bytes!);
      return (id, file.name);
    } catch (e) {
      if (mounted) setState(() => _error = e);
      return null;
    } finally {
      if (mounted) setState(() => _uploading = null);
    }
  }

  bool get _identityOk =>
      normalizePmdcNumber(_pmdc.text) != null &&
      _name.text.trim().length >= 3 &&
      (_father.text.trim().isEmpty || _father.text.trim().length >= 3) &&
      RegExp(r'^[0-9]{13}$').hasMatch(_cnic.text.replaceAll(RegExp(r'[^0-9]'), '')) &&
      _category != null;

  bool _evidenceOk(_SpecialtyEvidence e) {
    final year = int.tryParse(e.year.text.trim());
    return e.degree.text.trim().length >= 2 &&
        e.institution.text.trim().length >= 2 &&
        year != null &&
        year >= 1950 &&
        year <= DateTime.now().year &&
        e.certificateId != null;
  }

  Future<void> _submit() async {
    final ready = _identityOk &&
        _codes.isNotEmpty &&
        _codes.every((c) => _evidenceOk(_evidence[c]!)) &&
        _docs.containsKey('pmdc_certificate') &&
        _docs.containsKey('degree');
    if (!ready) {
      setState(() => _showMissing = true);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    _requestId ??= newRequestId();
    final father = _father.text.trim();
    try {
      await ref.read(practiceOnboardingRepositoryProvider).submit({
        'practice_type': _type,
        'pmdc_registration_no': normalizePmdcNumber(_pmdc.text),
        'registration_category': _category,
        'name_on_register': _name.text.trim(),
        'father_name_on_register': father.isEmpty ? null : father,
        'cnic': _cnic.text.replaceAll(RegExp(r'[^0-9]'), ''),
        'specialties': [
          for (final c in _codes)
            {
              'code': c,
              'qualification': {
                'degree': _evidence[c]!.degree.text.trim(),
                'institution': _evidence[c]!.institution.text.trim(),
                'year': int.parse(_evidence[c]!.year.text.trim()),
              },
              'certificate_document_id': _evidence[c]!.certificateId,
            },
        ],
        'document_ids': [for (final d in _docs.values) d.$1],
      }, _requestId!);
      if (!mounted) return;
      ref.invalidate(practitionerOnboardingProvider);
      context.go(RouteNames.practiceOnboardingStatus);
    } on W13Failure catch (e) {
      // A refusal is final for this request id; a new attempt gets a new one.
      if (!e.offline) _requestId = null;
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final theme = Theme.of(context);
    final async = ref.watch(practitionerOnboardingProvider);
    final state = async.value;
    final catalog = {for (final sp in ref.watch(specialtyCatalogProvider).value ?? const <Specialty>[]) sp.code: sp.display};

    if (state == null) {
      return W13Page(
        title: l.w13PoTitle,
        children: [
          if (async.hasError)
            InlineBanner(message: w13ErrorText(l, async.error!), isError: true)
          else
            const Center(child: CircularProgressIndicator()),
        ],
      );
    }
    if (!state.canSubmit) {
      return W13Page(
        title: l.w13PoTitle,
        children: [
          InlineBanner(
            message: state.eligible ? l.w13PoAlreadySent : l.w13ErrNotPendingPractitioner,
            isError: !state.eligible,
          ),
          SizedBox(height: dimens.md),
          if (state.eligible)
            W13PrimaryButton(
              label: l.w13PoStatusTitle,
              onPressed: () => context.go(RouteNames.practiceOnboardingStatus),
            ),
        ],
      );
    }

    String? need(bool ok) => _showMissing && !ok ? l.w13PoRequired : null;
    final pmdcOk = normalizePmdcNumber(_pmdc.text) != null;

    return W13Page(
      title: l.w13PoTitle,
      children: [
        Text(l.w13PoIntro, style: theme.textTheme.bodyLarge),
        if (state.status == 'needs_info' && state.decisionReason != null) ...[
          SizedBox(height: dimens.md),
          InlineBanner(message: '${l.w13PoReviewerNote}: ${state.decisionReason}', isError: false),
        ],
        SizedBox(height: dimens.lg),
        SegmentedButton<String>(
          key: const Key('po_type'),
          segments: [
            ButtonSegment(value: 'medical', label: Text(l.w13PoTypeMedical)),
            ButtonSegment(value: 'dental', label: Text(l.w13PoTypeDental)),
          ],
          selected: {_type},
          onSelectionChanged: (s) => setState(() => _type = s.first),
        ),
        SizedBox(height: dimens.lg),
        TextField(
          key: const Key('po_pmdc'),
          controller: _pmdc,
          textCapitalization: TextCapitalization.characters,
          decoration: InputDecoration(
            labelText: l.w13PoPmdcNumber,
            helperText: l.w13PoPmdcHelp,
            errorText: _showMissing && !pmdcOk ? l.w13ErrRegistrationNumber : null,
          ),
          onChanged: (_) => setState(() {}),
        ),
        SizedBox(height: dimens.md),
        Text(l.w13PoCategory, style: theme.textTheme.titleSmall),
        SizedBox(height: dimens.xs),
        Wrap(
          spacing: dimens.sm,
          children: [
            for (final (v, label) in [
              ('full', l.w13PoCatFull),
              ('permanent', l.w13PoCatPermanent),
              ('temporary', l.w13PoCatTemporary),
            ])
              ChoiceChip(
                key: Key('po_cat_$v'),
                label: Text(label),
                selected: _category == v,
                onSelected: (_) => setState(() => _category = v),
              ),
          ],
        ),
        if (need(_category != null) case final t?)
          Text(t, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
        SizedBox(height: dimens.md),
        TextField(
          key: const Key('po_name'),
          controller: _name,
          decoration: InputDecoration(
            labelText: l.w13PoNameOnRegister,
            errorText: need(_name.text.trim().length >= 3),
          ),
          onChanged: (_) => setState(() {}),
        ),
        SizedBox(height: dimens.md),
        TextField(
          key: const Key('po_father'),
          controller: _father,
          decoration: InputDecoration(labelText: l.w13PoFatherName),
        ),
        SizedBox(height: dimens.md),
        TextField(
          key: const Key('po_cnic'),
          controller: _cnic,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9-]'))],
          decoration: InputDecoration(
            labelText: l.w13PoCnic,
            helperText: l.w13PoCnicNote,
            errorText: _showMissing && !RegExp(r'^[0-9]{13}$').hasMatch(_cnic.text.replaceAll('-', ''))
                ? l.w13ErrInvalidIdentifier
                : null,
          ),
          onChanged: (_) => setState(() {}),
        ),
        SizedBox(height: dimens.lg),
        Text(l.w13PoSpecialties, style: theme.textTheme.titleSmall),
        SizedBox(height: dimens.xs),
        SpecialtyMultiSelect(
          selected: _codes,
          primaryCode: _primary,
          errorText: need(_codes.isNotEmpty),
          onChanged: (codes, primary) => setState(() {
            final kept = codes.take(5).toList();
            for (final c in kept) {
              _evidence.putIfAbsent(c, _SpecialtyEvidence.new);
            }
            for (final gone in _evidence.keys.where((c) => !kept.contains(c)).toList()) {
              _evidence.remove(gone)!.dispose();
            }
            _codes = kept;
            _primary = kept.contains(primary) ? primary : kept.firstOrNull;
          }),
        ),
        for (final c in _codes) ...[
          SizedBox(height: dimens.md),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: EdgeInsetsDirectional.all(dimens.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(l.w13PoQualificationFor(catalog[c] ?? c), style: theme.textTheme.titleSmall),
                  TextField(
                    controller: _evidence[c]!.degree,
                    decoration: InputDecoration(labelText: l.w13PoDegree),
                    onChanged: (_) => setState(() {}),
                  ),
                  TextField(
                    controller: _evidence[c]!.institution,
                    decoration: InputDecoration(labelText: l.w13PoInstitution),
                    onChanged: (_) => setState(() {}),
                  ),
                  TextField(
                    controller: _evidence[c]!.year,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                    decoration: InputDecoration(labelText: l.w13PoYear),
                    onChanged: (_) => setState(() {}),
                  ),
                  SizedBox(height: dimens.sm),
                  _UploadRow(
                    label: l.w13PoCertificate,
                    fileName: _evidence[c]!.certificateName,
                    busy: _uploading == 'specialty_certificate:$c',
                    missing: _showMissing && !_evidenceOk(_evidence[c]!),
                    onPick: () async {
                      setState(() => _uploading = 'specialty_certificate:$c');
                      final r = await _pickAndUpload('specialty_certificate');
                      if (r != null && mounted && _evidence[c] != null) {
                        setState(() {
                          _evidence[c]!.certificateId = r.$1;
                          _evidence[c]!.certificateName = r.$2;
                        });
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
        SizedBox(height: dimens.lg),
        Text(l.w13PoDocsTitle, style: theme.textTheme.titleSmall),
        Text(l.w13PoFileTypes, style: theme.textTheme.bodySmall?.copyWith(color: colors.textSecondary)),
        SizedBox(height: dimens.sm),
        for (final (kind, label, required) in [
          ('pmdc_certificate', l.w13PoDocPmdc, true),
          ('degree', _type == 'dental' ? l.w13PoDocDegreeDental : l.w13PoDocDegree, true),
          ('cnic_front', l.w13PoDocCnicFront, false),
          ('cnic_back', l.w13PoDocCnicBack, false),
          ('practice_photo', l.w13PoDocPhoto, false),
        ])
          _UploadRow(
            key: Key('po_doc_$kind'),
            label: label,
            fileName: _docs[kind]?.$2,
            busy: _uploading == kind,
            missing: required && _showMissing && !_docs.containsKey(kind),
            onPick: () async {
              final r = await _pickAndUpload(kind);
              if (r != null && mounted) setState(() => _docs[kind] = r);
            },
          ),
        SizedBox(height: dimens.lg),
        if (_showMissing) InlineBanner(message: l.w13PoMissing, isError: true),
        SizedBox(height: dimens.sm),
        W13PrimaryButton(
          key: const Key('po_submit'),
          label: l.w13PoSubmit,
          busy: _busy || _uploading != null,
          onPressed: _submit,
        ),
        W13ErrorLine(error: _error),
      ],
    );
  }
}

class _UploadRow extends StatelessWidget {
  const _UploadRow({
    super.key,
    required this.label,
    required this.fileName,
    required this.busy,
    required this.missing,
    required this.onPick,
  });

  final String label;
  final String? fileName;
  final bool busy;
  final bool missing;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        fileName != null ? Icons.check_circle : Icons.upload_file,
        color: fileName != null ? context.wumiColors.primary : (missing ? theme.colorScheme.error : null),
      ),
      title: Text(label),
      subtitle: Text(
        fileName ?? (missing ? l.w13PoRequired : ''),
        style: missing && fileName == null ? TextStyle(color: theme.colorScheme.error) : null,
      ),
      trailing: busy
          ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
          : TextButton(
              onPressed: onPick,
              child: Text(fileName == null ? l.w13PoUpload : l.w13PoReplace),
            ),
    );
  }
}

/// Where the application stands, the reviewer's note, and — once approved —
/// the practice-setup checklist with the hand-off to the web.
class PracticeOnboardingStatusScreen extends ConsumerWidget {
  const PracticeOnboardingStatusScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    final async = ref.watch(practitionerOnboardingProvider);
    final s = async.value;
    if (s == null) {
      return W13Page(
        title: l.w13PoStatusTitle,
        children: [
          if (async.hasError) ...[
            InlineBanner(message: w13ErrorText(l, async.error!), isError: true),
            SizedBox(height: dimens.md),
            OutlinedButton(
              onPressed: () => ref.invalidate(practitionerOnboardingProvider),
              child: Text(l.w13HhRetry),
            ),
          ] else
            const Center(child: CircularProgressIndicator()),
        ],
      );
    }
    final (title, body) = practiceStatusCopy(l, s.status);
    return W13Page(
      title: l.w13PoStatusTitle,
      children: [
        Text(title, key: const Key('po_statusTitle'), style: theme.textTheme.headlineSmall),
        SizedBox(height: dimens.sm),
        Text(body, style: theme.textTheme.bodyLarge),
        if (s.decisionReason != null) ...[
          SizedBox(height: dimens.md),
          InlineBanner(message: '${l.w13PoReviewerNote}: ${s.decisionReason}', isError: s.status != 'needs_info'),
        ],
        if (s.canSubmit) ...[
          SizedBox(height: dimens.lg),
          W13PrimaryButton(
            key: const Key('po_openForm'),
            label: s.status == 'needs_info' ? l.w13PoSendUpdate : l.w13PoContinueForm,
            onPressed: () => context.push(
              s.practiceType == null
                  ? RouteNames.practiceOnboarding
                  : '${RouteNames.practiceOnboarding}?type=${s.practiceType}',
            ),
          ),
        ],
        if (s.setupChecklist.isNotEmpty) ...[
          SizedBox(height: dimens.xl),
          Text(l.w13PoSetupTitle, style: theme.textTheme.titleMedium),
          for (final (key, done) in s.setupChecklist)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(done ? Icons.check_circle : Icons.radio_button_unchecked),
              title: Text(practiceSetupLabel(l, key)),
            ),
          SizedBox(height: dimens.md),
          if (kWumiWebUrl.isNotEmpty)
            W13PrimaryButton(
              key: const Key('po_openWeb'),
              label: l.w13PoOpenWebSetup,
              onPressed: () => launchUrl(
                Uri.parse('$kWumiWebUrl${RouteNames.practiceOnboarding}'),
                mode: LaunchMode.externalApplication,
              ),
            )
          else
            Text(l.w13PoWebSetupHint, style: theme.textTheme.bodyMedium),
        ],
        SizedBox(height: dimens.md),
        TextButton(
          onPressed: () => ref.invalidate(practitionerOnboardingProvider),
          child: Text(l.w13PoRefresh),
        ),
      ],
    );
  }
}

(String, String) practiceStatusCopy(AppLocalizations l, String status) => switch (status) {
      'not_started' => (l.w13PoStNotStartedTitle, l.w13PoStNotStartedBody),
      'submitted' => (l.w13PoStSubmittedTitle, l.w13PoStSubmittedBody),
      'in_review' => (l.w13PoStInReviewTitle, l.w13PoStInReviewBody),
      'needs_info' => (l.w13PoStNeedsInfoTitle, l.w13PoStNeedsInfoBody),
      'approved' => (l.w13PoStApprovedTitle, l.w13PoStApprovedBody),
      'rejected' => (l.w13PoStRejectedTitle, l.w13PoStRejectedBody),
      'suspended' => (l.w13PoStSuspendedTitle, l.w13PoStSuspendedBody),
      _ => (l.w13PoStExpiredTitle, l.w13PoStExpiredBody),
    };

String practiceSetupLabel(AppLocalizations l, String key) => switch (key) {
      'practice' => l.w13PoSetupPractice,
      'hours' => l.w13PoSetupHours,
      'fee_and_modes' => l.w13PoSetupFee,
      'services' => l.w13PoSetupServices,
      'profile' => l.w13PoSetupProfile,
      _ => l.w13PoSetupPublish,
    };

/// The awaiting-approval call to action for a pending solo applicant: shown
/// only when the server says this account may send credentials.
class SoloPracticeAwaitingCard extends ConsumerWidget {
  const SoloPracticeAwaitingCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(practitionerOnboardingProvider).value;
    if (s == null || !s.eligible) return const SizedBox.shrink();
    final l = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final (title, body) = practiceStatusCopy(l, s.status);
    return Card(
      key: const Key('soloPracticeAwaitingCard'),
      margin: EdgeInsetsDirectional.only(top: dimens.lg),
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            SizedBox(height: dimens.xs),
            Text(body),
            SizedBox(height: dimens.sm),
            FilledButton.tonal(
              onPressed: () => context.push(
                s.canSubmit ? RouteNames.practiceOnboarding : RouteNames.practiceOnboardingStatus,
              ),
              child: Text(s.canSubmit ? l.w13PoContinueForm : l.w13PoStatusTitle),
            ),
          ],
        ),
      ),
    );
  }
}
