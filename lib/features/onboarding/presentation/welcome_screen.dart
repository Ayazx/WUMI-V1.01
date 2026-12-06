import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/inline_banner.dart';
import '../../../l10n/app_localizations.dart';
import '../../patient/presentation/widgets/complete_missing_info_form.dart';
import '../data/onboarding_repository.dart';
import '../data/w13_rpc.dart';
import '../providers/onboarding_providers.dart';
import 'w13_widgets.dart';

/// Wave 13 Track 7: "Have you been to a Wumi clinic before?" (parity with the
/// web's `/patient/welcome/<step>`, Track 1). One screen, one step per URL;
/// every write returns the server's state and the screen follows `next_step`.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key, required this.step, this.notice, this.then});

  /// The URL step: question, find, confirm, code, lost, otp, desk, setup,
  /// identity, intake or waiting.
  final String step;

  /// `no_match`, `not_me`, `existing_record`, `otp_unavailable`, `locked` or
  /// `cannot_link`: a one-line explanation carried from the previous step.
  final String? notice;

  /// `defer` when the identity step was reached from "My doctor will help me".
  final String? then;

  static const List<String> steps = <String>[
    'question', 'find', 'confirm', 'code', 'lost', 'otp', 'desk', 'setup',
    'identity', 'intake', 'waiting',
  ];

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  bool _busy = false;
  Object? _error;

  // One request id per screen visit: a double tap or a retry replays.
  final String _requestId = newRequestId();

  final _identifierCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _givenCtrl = TextEditingController();
  final _familyCtrl = TextEditingController();
  final _idValueCtrl = TextEditingController();
  CompleteMissingInfoValue _basics = const CompleteMissingInfoValue();
  String _idType = 'cnic';
  String? _noIdReason;
  final _identityKey = GlobalKey<FormState>();

  OnboardingRepository get _repo => ref.read(onboardingRepositoryProvider);

  @override
  void dispose() {
    for (final c in [_identifierCtrl, _codeCtrl, _givenCtrl, _familyCtrl, _idValueCtrl]) {
      c.dispose();
    }
    super.dispose();
  }

  void _goStep(String slug, {String? notice}) {
    final q = notice == null ? '' : '?notice=$notice';
    context.go('${RouteNames.welcome}/$slug$q');
  }

  void _follow(OnboardingState next) {
    ref.read(onboardingStateProvider.notifier).set(next);
    final slug = next.slug;
    if (slug == null) {
      context.go(RouteNames.patientHome);
    } else {
      _goStep(slug);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<OnboardingState> _state() async =>
      ref.read(onboardingStateProvider).value ?? await _repo.getState();

  Future<void> _linked() async {
    await ref.read(onboardingStateProvider.notifier).reload();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context)!.w13WelcomeLinked)),
    );
    context.go(RouteNames.patientHome);
  }

  Future<void> _notNow() async {
    await ref.read(welcomeLaterProvider.notifier).finishLater();
    if (mounted) context.go(RouteNames.patientHome);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final state = ref.watch(onboardingStateProvider);
    final s = state.value;
    final (n, title, body) = switch (widget.step) {
      'question' => (1, l.w13WelcomeQuestionTitle, _question(l)),
      'find' => (2, s?.entryAnswer == 'not_sure' ? l.w13WelcomeFindNotSureTitle : l.w13WelcomeFindTitle, _find(l)),
      'confirm' => (2, l.w13WelcomeConfirmTitle, _confirm(l, s)),
      'code' => (2, l.w13WelcomeCodeTitle, _code(l, otp: false)),
      'lost' => (2, l.w13WelcomeLostTitle, _lost(l)),
      'otp' => (2, l.w13WelcomeOtpTitle, _code(l, otp: true)),
      'desk' => (3, l.w13WelcomeDeskTitle, _desk(l)),
      'setup' => (2, l.w13WelcomeSetupTitle, _setup(l, s)),
      'identity' => (3, l.w13WelcomeIdentityTitle, _identity(l)),
      'intake' => (4, l.w13WelcomeIntakeTitle, _intake(l)),
      _ => (4, l.w13WelcomeWaitingTitle, _waiting(l)),
    };
    return W13Page(
      title: l.w13WelcomeAppBar,
      progress: n / 4,
      progressLabel: l.w13WelcomeStepOf(n, 4),
      children: [
        Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.headlineSmall),
        ),
        SizedBox(height: context.wumiDimens.sm),
        if (state.hasError && s == null)
          InlineBanner(message: l.w13WelcomeLoadFailed, isError: true),
        if (widget.notice != null) ...[
          InlineBanner(message: _noticeText(l, widget.notice!)),
          SizedBox(height: context.wumiDimens.md),
        ],
        ...body,
        W13ErrorLine(error: _error),
        if (widget.step != 'desk' && widget.step != 'intake' && widget.step != 'waiting') ...[
          SizedBox(height: context.wumiDimens.lg),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const Key('welcome_notNow'),
              onPressed: _busy ? null : _notNow,
              child: Text(l.w13WelcomeNotNow),
            ),
          ),
        ],
      ],
    );
  }

  String _noticeText(AppLocalizations l, String notice) => switch (notice) {
        'no_match' => l.w13WelcomeNoticeNoMatch,
        'not_me' => l.w13WelcomeNoticeNotMe,
        'existing_record' => l.w13WelcomeNoticeExistingRecord,
        'otp_unavailable' => l.w13WelcomeNoticeOtpUnavailable,
        'locked' => l.w13WelcomeNoticeLocked,
        _ => l.w13WelcomeNoticeCannotLink,
      };

  // ── Step 1: the branch question ────────────────────────────────────────────
  List<Widget> _question(AppLocalizations l) => [
        Text(l.w13WelcomeQuestionBody),
        SizedBox(height: context.wumiDimens.lg),
        for (final (key, title, sub, icon) in [
          ('visited_before', l.w13WelcomeAnswerYes, l.w13WelcomeAnswerYesHint, Symbols.local_hospital),
          ('not_sure', l.w13WelcomeAnswerNotSure, l.w13WelcomeAnswerNotSureHint, Symbols.help),
          ('never_visited', l.w13WelcomeAnswerNo, l.w13WelcomeAnswerNoHint, Symbols.person_add),
        ])
          W13ChoiceTile(
            key: Key('welcome_answer_$key'),
            icon: icon,
            title: title,
            subtitle: sub,
            onTap: _busy
                ? null
                : () => _run(() async {
                      final current = await _state();
                      _follow(await _repo.setAnswer(key,
                          baseVersion: current.version, requestId: _requestId));
                    }),
          ),
      ];

  // ── Find: CNIC / B-form search (enumeration-safe on the server) ─────────────
  List<Widget> _find(AppLocalizations l) => [
        Text(l.w13WelcomeFindBody),
        SizedBox(height: context.wumiDimens.md),
        TextField(
          key: const Key('welcome_identifierField'),
          controller: _identifierCtrl,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d -]')),
            LengthLimitingTextInputFormatter(15)],
          decoration: InputDecoration(
            labelText: l.w13WelcomeIdentifierLabel,
            helperText: l.w13WelcomeIdentifierHelper,
          ),
        ),
        SizedBox(height: context.wumiDimens.sm),
        ExpansionTile(
          tilePadding: EdgeInsetsDirectional.zero,
          title: Text(l.w13WelcomeWhyCnic),
          children: [Text(l.w13WelcomeWhyCnicBody)],
        ),
        SizedBox(height: context.wumiDimens.md),
        W13PrimaryButton(
          key: const Key('welcome_findSubmit'),
          label: l.w13WelcomeFindCta,
          busy: _busy,
          onPressed: () {
            final digits = normalizeIdentifier(_identifierCtrl.text);
            if (digits == null) {
              setState(() => _error = const W13Failure('invalid_identifier'));
              return;
            }
            _run(() async {
              final match = await _repo.findRecord(digits, requestId: newRequestId());
              await ref.read(onboardingStateProvider.notifier).reload();
              if (!mounted) return;
              match ? _goStep('confirm') : _goStep('setup', notice: 'no_match');
            });
          },
        ),
      ];

  // ── Confirm: the masked record ─────────────────────────────────────────────
  List<Widget> _confirm(AppLocalizations l, OnboardingState? s) {
    final masked = s?.candidateMasked ?? const MaskedRecord();
    final patientId = s?.candidatePatientId;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final rows = <(String, String?)>[
      (l.w13WelcomeMaskedInitials, masked.initials),
      (l.w13WelcomeMaskedBirthYear, masked.birthYear?.toString()),
      (l.w13WelcomeMaskedId, masked.maskedIdentifier),
    ];
    return [
      Container(
        key: const Key('welcome_maskedCard'),
        padding: EdgeInsetsDirectional.all(dimens.md),
        decoration: BoxDecoration(
          color: colors.accentSoft,
          borderRadius: BorderRadius.circular(dimens.radiusMd),
        ),
        child: Column(
          children: [
            for (final (label, value) in rows)
              Semantics(
                label: '$label: ${value ?? l.w13WelcomeNotShown} (${l.claimMaskedAnnounce})',
                excludeSemantics: true,
                child: Padding(
                  padding: EdgeInsetsDirectional.symmetric(vertical: dimens.xs),
                  child: Row(children: [
                    Expanded(child: Text(label)),
                    Text(value ?? l.w13WelcomeNotShown,
                        style: Theme.of(context).textTheme.titleSmall),
                  ]),
                ),
              ),
          ],
        ),
      ),
      SizedBox(height: dimens.md),
      Text(l.w13WelcomeConfirmBody),
      SizedBox(height: dimens.md),
      W13ChoiceTile(
        key: const Key('welcome_haveCode'),
        title: l.w13WelcomeHaveCode,
        subtitle: l.w13WelcomeHaveCodeHint,
        onTap: () => _goStep('code'),
      ),
      W13ChoiceTile(
        key: const Key('welcome_noCode'),
        title: l.w13WelcomeNoCode,
        subtitle: l.w13WelcomeNoCodeHint,
        onTap: () => _goStep('lost'),
      ),
      W13ChoiceTile(
        key: const Key('welcome_notMe'),
        title: l.w13WelcomeNotMe,
        subtitle: l.w13WelcomeNotMeHint,
        onTap: _busy
            ? null
            : () => _run(() async {
                  if (patientId != null) {
                    await _repo.markNotMe(patientId, requestId: _requestId);
                  }
                  await ref.read(onboardingStateProvider.notifier).reload();
                  if (mounted) _goStep('setup', notice: 'not_me');
                }),
      ),
    ];
  }

  // ── Code / OTP entry ───────────────────────────────────────────────────────
  List<Widget> _code(AppLocalizations l, {required bool otp}) => [
        Text(otp ? l.w13WelcomeOtpBody : l.w13WelcomeCodeBody),
        SizedBox(height: context.wumiDimens.md),
        TextField(
          key: const Key('welcome_codeField'),
          controller: _codeCtrl,
          keyboardType: TextInputType.number,
          autofillHints: otp ? const [AutofillHints.oneTimeCode] : null,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6)],
          decoration: InputDecoration(
            labelText: otp ? l.w13WelcomeOtpLabel : l.w13WelcomeCodeLabel,
          ),
        ),
        SizedBox(height: context.wumiDimens.md),
        W13PrimaryButton(
          key: const Key('welcome_codeSubmit'),
          label: l.w13WelcomeLinkCta,
          busy: _busy,
          onPressed: () => _run(() async {
            final code = _codeCtrl.text.trim();
            final patientId = (await _state()).candidatePatientId;
            if (patientId == null) {
              final fresh = await _repo.getState();
              _follow(fresh);
              return;
            }
            if (code.length != 6) {
              throw const W13Failure('invalid_argument');
            }
            ClaimOutcome outcome;
            try {
              outcome = otp
                  ? await _repo.claimWithOtp(patientId, code, requestId: newRequestId())
                  : await _repo.claimWithCode(patientId, code);
            } on W13Failure catch (e) {
              if (e.code == 'otp_expired' && mounted) {
                _goStep('lost');
              }
              rethrow;
            }
            if (!mounted) return;
            _codeCtrl.clear();
            switch (outcome) {
              case ClaimOutcome.linked:
                await _linked();
              case ClaimOutcome.locked:
                _goStep('lost', notice: 'locked');
              case ClaimOutcome.cannotLink:
                _goStep('lost', notice: 'cannot_link');
              case ClaimOutcome.wrongCode:
                setState(() => _error = const W13Failure('wrong_code'));
            }
          }),
        ),
        if (!otp)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => _goStep('lost'),
              child: Text(l.w13WelcomeNoCodeLink),
            ),
          ),
      ];

  // ── Lost code: OTP (flag-gated on the server) or reception ─────────────────
  List<Widget> _lost(AppLocalizations l) => [
        Text(l.w13WelcomeLostBody),
        SizedBox(height: context.wumiDimens.md),
        W13ChoiceTile(
          key: const Key('welcome_otpOption'),
          icon: Symbols.sms,
          title: l.w13WelcomeOtpOption,
          subtitle: l.w13WelcomeOtpOptionHint,
          onTap: _busy
              ? null
              : () => _run(() async {
                    final patientId = (await _state()).candidatePatientId;
                    if (patientId == null) {
                      _follow(await _repo.getState());
                      return;
                    }
                    final sent = await _repo.requestOtp(patientId, requestId: newRequestId());
                    if (!mounted) return;
                    sent ? _goStep('otp') : _goStep('lost', notice: 'otp_unavailable');
                  }),
        ),
        W13ChoiceTile(
          key: const Key('welcome_deskOption'),
          icon: Symbols.badge,
          title: l.w13WelcomeDeskOption,
          subtitle: l.w13WelcomeDeskOptionHint,
          onTap: _busy
              ? null
              : () => _run(() async {
                    final patientId = (await _state()).candidatePatientId;
                    if (patientId == null) {
                      _follow(await _repo.getState());
                      return;
                    }
                    await _repo.requestInPersonClaim(patientId, requestId: _requestId);
                    await ref.read(onboardingStateProvider.notifier).reload();
                    if (mounted) _goStep('desk');
                  }),
        ),
      ];

  List<Widget> _desk(AppLocalizations l) => [
        Text(l.w13WelcomeDeskLead, style: Theme.of(context).textTheme.titleSmall),
        SizedBox(height: context.wumiDimens.sm),
        for (final line in [l.w13WelcomeDesk1, l.w13WelcomeDesk2, l.w13WelcomeDesk3])
          Padding(
            padding: EdgeInsetsDirectional.only(bottom: context.wumiDimens.xs),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('•  '),
              Expanded(child: Text(line)),
            ]),
          ),
        SizedBox(height: context.wumiDimens.lg),
        W13PrimaryButton(label: l.w13WelcomeGoHome, onPressed: () => context.go(RouteNames.patientHome)),
        TextButton(
          onPressed: () => _goStep('question'),
          child: Text(l.w13WelcomeStartOver),
        ),
      ];

  // ── Setup: now or with my doctor ───────────────────────────────────────────
  List<Widget> _setup(AppLocalizations l, OnboardingState? s) => [
        Text(l.w13WelcomeSetupBody),
        SizedBox(height: context.wumiDimens.md),
        W13ChoiceTile(
          key: const Key('welcome_selfOnboard'),
          icon: Symbols.edit_note,
          title: l.w13WelcomeSelfOnboard,
          subtitle: l.w13WelcomeSelfOnboardHint,
          onTap: _busy ? null : () => _choosePath('self_onboard'),
        ),
        W13ChoiceTile(
          key: const Key('welcome_defer'),
          icon: Symbols.stethoscope,
          title: l.w13WelcomeDefer,
          subtitle: l.w13WelcomeDeferHint,
          onTap: _busy ? null : () => _choosePath('defer_to_clinician'),
        ),
        if (s?.entryAnswer != 'never_visited')
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => _goStep('find'),
              child: Text(l.w13WelcomeSearchAgain),
            ),
          ),
      ];

  Future<void> _choosePath(String path) => _run(() async {
        final current = await _state();
        try {
          _follow(await _repo.choosePath(path,
              baseVersion: current.version, requestId: newRequestId()));
        } on W13Failure catch (e) {
          if (e.code != 'minimum_identity_required') rethrow;
          if (mounted) context.go('${RouteNames.welcome}/identity?then=defer');
        }
      });

  // ── Minimum identity ───────────────────────────────────────────────────────
  List<Widget> _identity(AppLocalizations l) {
    final dimens = context.wumiDimens;
    return [
      Text(l.w13WelcomeIdentityBody),
      SizedBox(height: dimens.md),
      Form(
        key: _identityKey,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextFormField(
            key: const Key('welcome_givenName'),
            controller: _givenCtrl,
            textCapitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.givenName],
            decoration: InputDecoration(labelText: l.w13WelcomeGivenName),
            validator: (v) => (v ?? '').trim().isEmpty ? l.w13FieldRequired : null,
          ),
          SizedBox(height: dimens.md),
          TextFormField(
            key: const Key('welcome_familyName'),
            controller: _familyCtrl,
            textCapitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.familyName],
            decoration: InputDecoration(labelText: l.w13WelcomeFamilyName),
            validator: (v) => (v ?? '').trim().isEmpty ? l.w13FieldRequired : null,
          ),
          SizedBox(height: dimens.md),
          CompleteMissingInfoForm(
            showPhone: true,
            onChanged: (v) => setState(() => _basics = v),
          ),
          SizedBox(height: dimens.md),
          DropdownButtonFormField<String>(
            key: const Key('welcome_idType'),
            initialValue: _idType,
            isExpanded: true,
            decoration: InputDecoration(labelText: l.w13WelcomeIdDocument),
            items: [
              DropdownMenuItem(value: 'cnic', child: Text(l.w13WelcomeIdCnic)),
              DropdownMenuItem(value: 'bform', child: Text(l.w13WelcomeIdBform)),
              DropdownMenuItem(value: 'passport', child: Text(l.w13WelcomeIdPassport)),
              DropdownMenuItem(value: 'none', child: Text(l.w13WelcomeIdNone)),
            ],
            onChanged: (v) => setState(() => _idType = v ?? 'cnic'),
          ),
          SizedBox(height: dimens.md),
          if (_idType != 'none')
            TextFormField(
              key: const Key('welcome_idValue'),
              controller: _idValueCtrl,
              keyboardType: _idType == 'passport' ? TextInputType.text : TextInputType.number,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(labelText: l.w13WelcomeIdNumber),
              validator: (v) {
                final text = (v ?? '').trim();
                if (_idType == 'passport') {
                  return RegExp(r'^[A-Za-z0-9]{6,12}$').hasMatch(text) ? null : l.w13ErrInvalidInput;
                }
                return normalizeIdentifier(text) == null ? l.w13ErrInvalidIdentifier : null;
              },
            )
          else
            DropdownButtonFormField<String>(
              key: const Key('welcome_noIdReason'),
              initialValue: _noIdReason,
              isExpanded: true,
              decoration: InputDecoration(labelText: l.w13WelcomeNoIdReason),
              items: [
                for (final r in kNoIdReasons)
                  DropdownMenuItem(value: r, child: Text(_noIdReasonText(l, r))),
              ],
              onChanged: (v) => setState(() => _noIdReason = v),
              validator: (v) => v == null ? l.w13FieldRequired : null,
            ),
        ]),
      ),
      SizedBox(height: dimens.lg),
      W13PrimaryButton(
        key: const Key('welcome_identitySubmit'),
        label: l.w13SaveContinue,
        busy: _busy,
        onPressed: _saveIdentity,
      ),
    ];
  }

  String _noIdReasonText(AppLocalizations l, String r) => switch (r) {
        'not_issued_yet' => l.w13NoIdNotIssued,
        'child_without_bform' => l.w13NoIdChild,
        'lost_or_expired' => l.w13NoIdLost,
        _ => l.w13NoIdShowAtVisit,
      };

  void _saveIdentity() {
    if (!(_identityKey.currentState?.validate() ?? false)) return;
    final b = _basics;
    if (b.birthDate == null || b.gender == null) {
      setState(() => _error = const W13Failure('minimum_identity_required'));
      return;
    }
    if (b.phone == null) {
      setState(() => _error = const W13Failure('invalid_phone'));
      return;
    }
    final idType = _idType == 'none' ? null : _idType;
    final idValue = idType == null
        ? null
        : idType == 'passport'
            ? _idValueCtrl.text.trim().toUpperCase()
            : normalizeIdentifier(_idValueCtrl.text);
    _run(() async {
      final current = await _state();
      try {
        _follow(await _repo.saveMinimumIdentity(
          givenName: _givenCtrl.text.trim(),
          familyName: _familyCtrl.text.trim(),
          birthDate: b.birthDate!,
          gender: b.gender!,
          phone: b.phone!,
          idType: idType,
          idValue: idValue,
          noIdReason: _noIdReason,
          path: widget.then == 'defer' ? 'defer_to_clinician' : (current.path ?? 'self_onboard'),
          baseVersion: current.version,
          requestId: _requestId,
        ));
      } on W13Failure catch (e) {
        if (e.code != 'cnic_matches_existing_record') rethrow;
        // A clinic already registered this CNIC: claim it instead of a second record.
        if (mounted) _goStep('find', notice: 'existing_record');
      }
    });
  }

  List<Widget> _intake(AppLocalizations l) => [
        Text(l.w13WelcomeIntakeBody),
        SizedBox(height: context.wumiDimens.lg),
        W13PrimaryButton(
          key: const Key('welcome_startIntake'),
          label: l.w13WelcomeIntakeCta,
          onPressed: () => context.go(RouteNames.healthHistory),
        ),
        TextButton(
          onPressed: _notNow,
          child: Text(l.w13WelcomeNotNow),
        ),
      ];

  List<Widget> _waiting(AppLocalizations l) => [
        Text(l.w13WelcomeWaitingBody),
        SizedBox(height: context.wumiDimens.lg),
        W13PrimaryButton(
          label: l.w13WelcomeBookVisit,
          onPressed: () => context.go(RouteNames.findCare),
        ),
        TextButton(
          onPressed: () => context.go(RouteNames.patientHome),
          child: Text(l.w13WelcomeGoHome),
        ),
      ];
}

/// `/patient/welcome` without a step: opens the step the server says is next
/// (the question when the state cannot be read yet).
class WelcomeEntryScreen extends ConsumerWidget {
  const WelcomeEntryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(onboardingStateProvider);
    if (state.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return WelcomeScreen(step: state.value?.slug ?? 'question');
  }
}
