import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/inline_banner.dart';
import '../../../l10n/app_localizations.dart';
import '../../onboarding/data/w13_rpc.dart';
import '../../onboarding/presentation/w13_widgets.dart';
import '../data/find_care_repository.dart';

String _navigatorLocale(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'ur' ? 'ur' : 'en';

enum _NavStep { redFlags, category, questions, result, emergency }

/// Find care: warning signs first (any one ends in the emergency screen, with
/// no booking), then the body area and a few questions, then the kind of
/// doctor or dentist to see, then the directory. Guidance, not a diagnosis.
class FindCareScreen extends ConsumerStatefulWidget {
  const FindCareScreen({super.key});

  @override
  ConsumerState<FindCareScreen> createState() => _FindCareScreenState();
}

class _FindCareScreenState extends ConsumerState<FindCareScreen> {
  Map<String, dynamic>? _config;
  Object? _loadError;
  _NavStep _step = _NavStep.redFlags;
  final Set<String> _flags = {};
  String? _sessionId;
  List<String> _pending = const [];
  Map<String, dynamic>? _result;
  List<Map<String, dynamic>> _emergencyContacts = const [];
  String? _startRequestId;
  String? _finalizeRequestId;
  bool _busy = false;
  Object? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_config == null && _loadError == null) _load();
  }

  Future<void> _load() async {
    final locale = _navigatorLocale(context);
    try {
      final c = await ref.read(findCareRepositoryProvider).navigatorConfig(locale);
      if (mounted) setState(() => _config = c);
    } catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  Future<void> _run(Future<void> Function() body) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await body();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start() => _run(() async {
        _startRequestId ??= newRequestId();
        final r = await ref
            .read(findCareRepositoryProvider)
            .start(_navigatorLocale(context), _flags.toList(), _startRequestId!);
        _sessionId = r['session_id'] as String?;
        if (r['gate'] == 'emergency') {
          final e = w13Map(r['emergency']);
          setState(() {
            _emergencyContacts = w13List(e?['contacts']);
            _step = _NavStep.emergency;
          });
        } else {
          setState(() => _step = _NavStep.category);
        }
      });

  Future<void> _answer(Map<String, dynamic> payload) => _run(() async {
        final r = await ref.read(findCareRepositoryProvider).answer(_sessionId!, payload);
        final next = (r['next_questions'] as List?)?.cast<String>() ?? const <String>[];
        if (r['done'] == true || next.isEmpty) {
          await _finalize();
        } else {
          setState(() {
            _pending = next;
            _step = _NavStep.questions;
          });
        }
      });

  Future<void> _finalize() async {
    _finalizeRequestId ??= newRequestId();
    final r = await ref.read(findCareRepositoryProvider).finalize(_sessionId!, _finalizeRequestId!);
    setState(() {
      _result = r;
      if (r['urgency'] == 'emergency') {
        _emergencyContacts = w13List(_config?['emergency_contacts']);
        _step = _NavStep.emergency;
      } else {
        _step = _NavStep.result;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final config = _config;
    if (_step == _NavStep.emergency) {
      return EmergencyCareView(contacts: _emergencyContacts);
    }
    if (config == null) {
      return W13Page(
        title: l.w13FcTitle,
        children: [
          if (_loadError != null) ...[
            InlineBanner(message: w13ErrorText(l, _loadError!), isError: true),
            SizedBox(height: context.wumiDimens.md),
            _DirectoryLink(),
          ] else
            const Center(child: CircularProgressIndicator()),
        ],
      );
    }
    return switch (_step) {
      _NavStep.redFlags => _redFlags(context, config),
      _NavStep.category => _categories(context, config),
      _NavStep.questions => _question(context, config),
      _ => _resultView(context),
    };
  }

  Widget _redFlags(BuildContext context, Map<String, dynamic> config) {
    final l = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    return W13Page(
      title: l.w13FcTitle,
      progress: 1 / 4,
      progressLabel: l.w13WelcomeStepOf(1, 4),
      children: [
        Text(l.w13FcRedFlagsTitle, style: theme.textTheme.headlineSmall),
        SizedBox(height: dimens.sm),
        Text(l.w13FcRedFlagsBody, style: theme.textTheme.bodyLarge),
        SizedBox(height: dimens.md),
        for (final f in w13List(config['red_flags']))
          CheckboxListTile(
            key: Key('fc_flag_${f['code']}'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text('${f['label'] ?? ''}'),
            value: _flags.contains(f['code']),
            onChanged: _busy
                ? null
                : (v) => setState(() => v == true ? _flags.add('${f['code']}') : _flags.remove(f['code'])),
          ),
        SizedBox(height: dimens.lg),
        W13PrimaryButton(
          key: const Key('fc_redFlagsContinue'),
          label: _flags.isEmpty ? l.w13FcNoneOfThese : l.w13FcContinue,
          busy: _busy,
          onPressed: _start,
        ),
        W13ErrorLine(error: _error),
        SizedBox(height: dimens.md),
        _DirectoryLink(),
      ],
    );
  }

  Widget _categories(BuildContext context, Map<String, dynamic> config) {
    final l = AppLocalizations.of(context)!;
    return W13Page(
      title: l.w13FcTitle,
      progress: 2 / 4,
      progressLabel: l.w13WelcomeStepOf(2, 4),
      children: [
        Text(l.w13FcCategoryTitle, style: Theme.of(context).textTheme.headlineSmall),
        SizedBox(height: context.wumiDimens.md),
        for (final c in w13List(config['categories']))
          W13ChoiceTile(
            key: Key('fc_cat_${c['key']}'),
            title: '${c['label'] ?? ''}',
            icon: c['care_setting'] == 'dentist' ? Icons.sentiment_satisfied_alt : Icons.healing_outlined,
            onTap: _busy ? null : () => _answer({'category_key': c['key']}),
          ),
        W13ErrorLine(error: _error),
      ],
    );
  }

  Widget _question(BuildContext context, Map<String, dynamic> config) {
    final l = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final id = _pending.first;
    final q = w13List(config['questions']).firstWhere((q) => q['id'] == id, orElse: () => {'id': id, 'label': id});
    final scale = q['answer_type'] == 'scale_0_10';
    return W13Page(
      title: l.w13FcTitle,
      progress: 3 / 4,
      progressLabel: l.w13WelcomeStepOf(3, 4),
      children: [
        Text('${q['label'] ?? id}', key: Key('fc_q_$id'), style: Theme.of(context).textTheme.headlineSmall),
        SizedBox(height: dimens.md),
        if (scale)
          Wrap(
            spacing: dimens.sm,
            runSpacing: dimens.sm,
            children: [
              for (var i = 0; i <= 10; i++)
                ChoiceChip(
                  label: Text('$i'),
                  selected: false,
                  onSelected: _busy ? null : (_) => _answer({'answers': {id: i}}),
                ),
            ],
          )
        else
          for (final o in w13List(q['options']))
            W13ChoiceTile(
              title: '${o['label'] ?? o['value']}',
              onTap: _busy ? null : () => _answer({'answers': {id: o['value']}}),
            ),
        if (scale) ...[
          SizedBox(height: dimens.xs),
          Text(l.w13FcScaleHint, style: Theme.of(context).textTheme.bodySmall),
        ],
        if (_busy) ...[SizedBox(height: dimens.md), const LinearProgressIndicator()],
        W13ErrorLine(error: _error),
      ],
    );
  }

  Widget _resultView(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    final r = _result ?? const {};
    final dentist = r['care_setting'] == 'dentist';
    return W13Page(
      title: l.w13FcTitle,
      progress: 1,
      progressLabel: l.w13WelcomeStepOf(4, 4),
      children: [
        Text(l.w13FcResultTitle, style: theme.textTheme.headlineSmall),
        SizedBox(height: dimens.sm),
        InlineBanner(message: urgencyText(l, r['urgency'] as String?), isError: r['urgency'] == 'urgent_same_day'),
        if (r['reason_plain'] is String) ...[
          SizedBox(height: dimens.md),
          Text(r['reason_plain'] as String, style: theme.textTheme.bodyLarge),
        ],
        SizedBox(height: dimens.lg),
        for (final s in w13List(r['specialty_codes']))
          W13ChoiceTile(
            key: Key('fc_spec_${s['code']}'),
            title: l.w13FcFindSpecialist('${s['display'] ?? s['code']}'),
            subtitle: s['why'] is String ? s['why'] as String : null,
            icon: Icons.search,
            onTap: () => context.push(Uri(
              path: RouteNames.findCareResults,
              queryParameters: {'specialty': '${s['code']}', 'kind': dentist ? 'dentist' : 'doctor'},
            ).toString()),
          ),
        if (w13List(r['specialty_codes']).isEmpty)
          W13ChoiceTile(
            title: dentist ? l.w13FcFindDentist : l.w13FcFindDoctor,
            icon: Icons.search,
            onTap: () => context.push(Uri(
              path: RouteNames.findCareResults,
              queryParameters: {'kind': dentist ? 'dentist' : 'doctor'},
            ).toString()),
          ),
        SizedBox(height: dimens.lg),
        Text(l.w13FcDisclaimer,
            key: const Key('fc_disclaimer'),
            style: theme.textTheme.bodySmall?.copyWith(color: context.wumiColors.textSecondary)),
      ],
    );
  }
}

String urgencyText(AppLocalizations l, String? urgency) => switch (urgency) {
      'urgent_same_day' => l.w13FcUrgentToday,
      'soon_within_week' => l.w13FcSoonWeek,
      'self_care_information' => l.w13FcSelfCare,
      _ => l.w13FcRoutine,
    };

class _DirectoryLink extends StatelessWidget {
  @override
  Widget build(BuildContext context) => TextButton.icon(
        key: const Key('fc_browseDirectory'),
        onPressed: () => context.push(RouteNames.findCareResults),
        icon: const Icon(Icons.list_alt),
        label: Text(AppLocalizations.of(context)!.w13FcBrowse),
      );
}

/// The emergency screen: what to do now, and numbers to call. Deliberately no
/// booking, no directory and no "continue" (T5 §emergency gate).
class EmergencyCareView extends StatelessWidget {
  const EmergencyCareView({super.key, required this.contacts});

  /// `{label, number, jurisdiction}` from the server's verified list.
  final List<Map<String, dynamic>> contacts;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    return Scaffold(
      key: const Key('emergencyCareView'),
      appBar: AppBar(title: Text(l.w13FcEmergencyTitle)),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsetsDirectional.all(dimens.lg),
          children: [
            Semantics(
              liveRegion: true,
              child: Container(
                padding: EdgeInsetsDirectional.all(dimens.md),
                decoration: BoxDecoration(
                  color: colors.labCritical.withValues(alpha: 0.08),
                  border: Border.all(color: colors.labCritical, width: 2),
                  borderRadius: BorderRadius.circular(dimens.radiusMd),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.warning_amber_rounded, color: colors.labCritical, size: 32),
                    SizedBox(width: dimens.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l.w13FcEmergencyHeadline,
                              style: theme.textTheme.titleLarge?.copyWith(color: colors.labCritical)),
                          SizedBox(height: dimens.xs),
                          Text(l.w13FcEmergencyBody, style: theme.textTheme.bodyLarge),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(height: dimens.lg),
            for (final c in contacts)
              Padding(
                padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
                child: SizedBox(
                  height: 56,
                  child: FilledButton.icon(
                    key: Key('fc_call_${c['number']}'),
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.labCritical,
                      // labCritical is dark red in light mode and salmon in dark mode.
                      foregroundColor: ThemeData.estimateBrightnessForColor(colors.labCritical) == Brightness.dark
                          ? Colors.white
                          : Colors.black,
                    ),
                    onPressed: () => launchUrl(Uri(scheme: 'tel', path: '${c['number']}')),
                    icon: const Icon(Icons.call),
                    label: Text(
                      l.w13FcCall('${c['label'] ?? ''}', '${c['number'] ?? ''}'),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            if (contacts.isNotEmpty)
              Text(
                {for (final c in contacts) if (c['jurisdiction'] is String) '${c['label']}: ${c['jurisdiction']}'}
                    .join(' · '),
                style: theme.textTheme.bodySmall?.copyWith(color: colors.textSecondary),
              ),
            SizedBox(height: dimens.lg),
            Text(l.w13FcEmergencyNoBooking, style: theme.textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}

/// Directory results: doctors, dentists, clinics and hospitals.
class CareResultsScreen extends ConsumerStatefulWidget {
  const CareResultsScreen({super.key, this.specialtyCode, this.kind});

  final String? specialtyCode;

  /// doctor | dentist | clinic | hospital, or null for all.
  final String? kind;

  @override
  ConsumerState<CareResultsScreen> createState() => _CareResultsScreenState();
}

class _CareResultsScreenState extends ConsumerState<CareResultsScreen> {
  final _query = TextEditingController();
  final _city = TextEditingController();
  late String? _kind = const {'doctor', 'dentist', 'clinic', 'hospital'}.contains(widget.kind) ? widget.kind : null;
  List<Map<String, dynamic>> _items = [];
  String? _cursor;
  bool _loading = false;
  Object? _error;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _query.dispose();
    _city.dispose();
    super.dispose();
  }

  Future<void> _search({bool more = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await ref.read(findCareRepositoryProvider).search(
            query: _query.text,
            city: _city.text,
            specialtyCode: widget.specialtyCode,
            kind: _kind,
            cursor: more ? _cursor : null,
          );
      if (!mounted) return;
      setState(() {
        _items = [if (more) ..._items, ...w13List(r['items'])];
        _cursor = r['next_cursor'] as String?;
        _loaded = true;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final off = _error is W13Failure && (_error as W13Failure).code == 'feature_disabled';
    return W13Page(
      title: l.w13FcResultsTitle,
      children: [
        TextField(
          key: const Key('fc_query'),
          controller: _query,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(labelText: l.w13FcSearchHint, prefixIcon: const Icon(Icons.search)),
          onSubmitted: (_) => _search(),
        ),
        SizedBox(height: dimens.sm),
        TextField(
          key: const Key('fc_city'),
          controller: _city,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(labelText: l.w13FcCity, prefixIcon: const Icon(Icons.place_outlined)),
          onSubmitted: (_) => _search(),
        ),
        SizedBox(height: dimens.sm),
        Wrap(
          spacing: dimens.sm,
          children: [
            for (final (k, label) in [
              (null, l.w13FcKindAll),
              ('doctor', l.w13FcKindDoctor),
              ('dentist', l.w13FcKindDentist),
              ('clinic', l.w13FcKindClinic),
              ('hospital', l.w13FcKindHospital),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _kind == k,
                onSelected: (_) {
                  setState(() => _kind = k);
                  _search();
                },
              ),
          ],
        ),
        SizedBox(height: dimens.md),
        if (off)
          EmptyState(icon: Icons.schedule, title: l.w13FcComingSoonTitle, body: l.w13FcComingSoonBody)
        else ...[
          W13ErrorLine(error: _error),
          if (_loaded && _items.isEmpty && !_loading)
            EmptyState(icon: Icons.search_off, title: l.w13FcNoResultsTitle, body: l.w13FcNoResultsBody),
          for (final c in _items) CareCard(card: c),
          if (_loading) const Center(child: CircularProgressIndicator()),
          if (_cursor != null && !_loading)
            OutlinedButton(onPressed: () => _search(more: true), child: Text(l.w13FcLoadMore)),
        ],
      ],
    );
  }
}

String? nextAvailableText(AppLocalizations l, Object? bucket) => switch (bucket) {
      'today' => l.w13FcNextToday,
      'tomorrow' => l.w13FcNextTomorrow,
      'this_week' => l.w13FcNextWeek,
      'later' => l.w13FcNextLater,
      _ => null,
    };

/// One directory card. Doctors and dentists open their profile; clinics and
/// hospitals open the facility page.
class CareCard extends StatelessWidget {
  const CareCard({super.key, required this.card});

  final Map<String, dynamic> card;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final theme = Theme.of(context);
    final person = card['kind'] == 'doctor' || card['kind'] == 'dentist';
    final slug = '${card['slug'] ?? ''}';
    final specialties = [for (final s in w13List(card['specialties'])) '${s['display'] ?? s['code']}'];
    final place = [card['practice_name'], card['area'], card['city']].whereType<String>().join(', ');
    final verified = w13Map(card['verification'])?['pmdc_verified'] == true;
    final next = nextAvailableText(l, card['next_available']);
    final fee = formatFee(card['fee']);
    return Card(
      margin: EdgeInsetsDirectional.only(bottom: dimens.sm),
      child: InkWell(
        onTap: slug.isEmpty
            ? null
            : () => context.push(
                person ? RouteNames.practitionerProfilePath(slug) : RouteNames.facilityProfilePath(slug)),
        child: Padding(
          padding: EdgeInsetsDirectional.all(dimens.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [card['title'], card['display_name']].whereType<String>().join(' '),
                style: theme.textTheme.titleMedium,
              ),
              if (specialties.isNotEmpty) Text(specialties.join(', '), style: theme.textTheme.bodyMedium),
              if (place.isNotEmpty)
                Text(place, style: theme.textTheme.bodySmall?.copyWith(color: colors.textSecondary)),
              SizedBox(height: dimens.xs),
              Wrap(
                spacing: dimens.sm,
                runSpacing: dimens.xs,
                children: [
                  if (verified) _Tag(icon: Icons.verified_outlined, label: l.w13FcPmdcVerified),
                  if (card['practice_label'] == 'solo_practice') _Tag(label: l.w13FcSoloPractice),
                  if (next != null) _Tag(icon: Icons.event_available_outlined, label: next),
                  if (fee != null) _Tag(label: l.w13FcFee(fee)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Container(
      padding: EdgeInsetsDirectional.symmetric(horizontal: dimens.sm, vertical: 2),
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(dimens.radiusSm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 14, color: colors.primary), const SizedBox(width: 4)],
          Text(label, style: Theme.of(context).textTheme.labelSmall),
        ],
      ),
    );
  }
}

Widget _asyncPage(
  BuildContext context,
  AsyncValue<Map<String, dynamic>> async,
  String title,
  VoidCallback retry,
  List<Widget> Function(Map<String, dynamic>) body,
) {
  final l = AppLocalizations.of(context)!;
  return W13Page(
    title: title,
    children: async.when(
      loading: () => const [Center(child: CircularProgressIndicator())],
      error: (e, _) => [
        InlineBanner(message: w13ErrorText(l, e), isError: true),
        SizedBox(height: context.wumiDimens.md),
        OutlinedButton(onPressed: retry, child: Text(l.w13HhRetry)),
      ],
      data: body,
    ),
  );
}

/// A doctor's or dentist's public profile, with "Book" per facility handing
/// off to the existing booking flow (time step, prefilled).
class PractitionerProfileScreen extends ConsumerWidget {
  const PractitionerProfileScreen({super.key, required this.slug});

  final String slug;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    return _asyncPage(
      context,
      ref.watch(practitionerProfileProvider(slug)),
      l.w13FcProfileTitle,
      () => ref.invalidate(practitionerProfileProvider(slug)),
      (p) {
        final booking = w13Map(p['booking']) ?? const {};
        final verification = w13Map(p['verification']);
        final name = [p['title'], p['display_name']].whereType<String>().join(' ');
        return [
          Text(name, style: theme.textTheme.headlineSmall),
          Text(
            [for (final s in w13List(p['specialties'])) '${s['display'] ?? s['code']}'].join(', '),
            style: theme.textTheme.bodyLarge,
          ),
          if (verification?['pmdc_verified'] == true) ...[
            SizedBox(height: dimens.xs),
            _Tag(
              icon: Icons.verified_outlined,
              label: l.w13FcPmdcNumber('${verification?['pmdc_registration_no'] ?? ''}'),
            ),
          ],
          if (formatFee(p['fee']) case final fee?) ...[
            SizedBox(height: dimens.sm),
            Text(l.w13FcFee(fee), style: theme.textTheme.bodyMedium),
          ],
          if (p['bio'] is String) ...[
            SizedBox(height: dimens.md),
            Text(p['bio'] as String, style: theme.textTheme.bodyMedium),
          ],
          if (w13List(p['qualifications']).isNotEmpty) ...[
            SizedBox(height: dimens.md),
            Text(l.w13FcQualifications, style: theme.textTheme.titleSmall),
            for (final q in w13List(p['qualifications']))
              Text([q['degree'], q['institution'], q['year']].whereType<Object>().join(', ')),
          ],
          SizedBox(height: dimens.lg),
          Text(l.w13FcBookTitle, style: theme.textTheme.titleMedium),
          SizedBox(height: dimens.sm),
          if (w13List(booking['facilities']).isEmpty) Text(l.w13FcNotBookable),
          for (final f in w13List(booking['facilities']))
            W13ChoiceTile(
              key: Key('fc_book_${f['id']}'),
              title: l.w13FcBookAt('${f['name'] ?? ''}'),
              subtitle: [f['area'], f['city']].whereType<String>().join(', '),
              icon: Icons.event_outlined,
              onTap: () => context.push(Uri(path: RouteNames.patientAppointmentBook, queryParameters: {
                'practitionerId': '${booking['practitioner_id']}',
                'facilityId': '${f['id']}',
                'practitionerName': name,
                'facilityName': '${f['name'] ?? ''}',
              }).toString()),
            ),
        ];
      },
    );
  }
}

/// A clinic's or hospital's public page.
class FacilityProfileScreen extends ConsumerWidget {
  const FacilityProfileScreen({super.key, required this.slug});

  final String slug;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    return _asyncPage(
      context,
      ref.watch(facilityProfileProvider(slug)),
      l.w13FcProfileTitle,
      () => ref.invalidate(facilityProfileProvider(slug)),
      (f) {
        final address = w13Map(f['address']) ?? const {};
        final services = (f['services'] as List?)?.whereType<String>().toList() ?? const <String>[];
        final departments = (f['departments'] as List?)?.whereType<String>().toList() ?? const <String>[];
        return [
          Text('${f['name'] ?? ''}', style: theme.textTheme.headlineSmall),
          Text([address['area'], address['city'], address['province']].whereType<String>().join(', '),
              style: theme.textTheme.bodyMedium),
          if (f['description'] is String) ...[
            SizedBox(height: dimens.md),
            Text(f['description'] as String),
          ],
          if (f['appointment_phone'] is String) ...[
            SizedBox(height: dimens.md),
            OutlinedButton.icon(
              onPressed: () => launchUrl(Uri(scheme: 'tel', path: f['appointment_phone'] as String)),
              icon: const Icon(Icons.call_outlined),
              label: Text(f['appointment_phone'] as String),
            ),
          ],
          if (services.isNotEmpty) ...[
            SizedBox(height: dimens.md),
            Text(l.w13FcServices, style: theme.textTheme.titleSmall),
            Text(services.join(', ')),
          ],
          if (departments.isNotEmpty) ...[
            SizedBox(height: dimens.md),
            Text(l.w13FcDepartments, style: theme.textTheme.titleSmall),
            Text(departments.join(', ')),
          ],
          SizedBox(height: dimens.lg),
          Text(l.w13FcDoctorsHere, style: theme.textTheme.titleMedium),
          SizedBox(height: dimens.sm),
          for (final c in w13List(f['practitioners'])) CareCard(card: c),
        ];
      },
    );
  }
}
