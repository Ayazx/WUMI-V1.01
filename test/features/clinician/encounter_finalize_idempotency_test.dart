import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/routing/route_names.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/clinician/encounter/data/encounter_draft_store.dart';
import 'package:wumi_health/features/clinician/encounter/data/encounter_repository.dart';
import 'package:wumi_health/features/clinician/encounter/domain/encounter_draft.dart';
import 'package:wumi_health/features/clinician/encounter/domain/consultation_document.dart';
import 'package:wumi_health/features/clinician/encounter/presentation/encounter_screen.dart';
import 'package:wumi_health/features/clinician/encounter/providers/encounter_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';
import 'package:wumi_health/features/clinician/prescribe/providers/prescribe_provider.dart';

// ════════════════════════════════════════════════════════════════════════════
// Phase-4 Plan 04-04 (ENC-02) — finalize() idempotency regression.
//
// The bug: on the null-encounterId fast path, saveEncounter creates the in-progress
// encounter and returns its id into a LOCAL var only. If a subsequent child RPC
// (addDiagnosis / recordObservation / finalizeEncounter) throws, the catch kept the
// draft but NEVER wrote the created id back into it → a retry called api_save_encounter
// with NULL again → a SECOND in-progress encounter, orphaning the first (with its
// partial diagnoses).
//
// The fix writes the created id back into the draft state immediately after
// saveEncounter, before the child RPCs run — so a partial-failure retry UPDATEs the
// existing encounter instead of creating a new one.
//
// This test FAILS against the pre-fix code (draft.encounterId stays null after the
// failure; the retry's saveEncounter is called with encounterId == null).
// ════════════════════════════════════════════════════════════════════════════

class _MockEncounterRepository extends Mock implements EncounterRepository {}

class _MockEncounterDraftStore extends Mock implements EncounterDraftStore {}

void main() {
  const args = (
    encounterId: null,
    patientId: 'pat-1',
    organizationId: 'org-1',
    patientName: 'Test Patient',
    partOfEncounterId: null,
    episodeOfCareId: null,
  );

  late _MockEncounterRepository repo;
  late _MockEncounterDraftStore store;

  setUpAll(() {
    registerFallbackValue(
      const EncounterDraft(patientId: 'x', organizationId: 'y'),
    );
    registerFallbackValue(const ConsultationDocument());
  });

  setUp(() {
    repo = _MockEncounterRepository();
    store = _MockEncounterDraftStore();

    // build() side-effects: _loadBands + _restore must not throw / not offer a draft.
    when(() => repo.loadReferenceRanges()).thenAnswer((_) async => const {});
    when(() => store.load(any(), any())).thenAnswer((_) async => null);
    when(() => store.save(any())).thenAnswer((_) async {});
    when(() => store.clear(any(), any())).thenAnswer((_) async {});
  });

  ProviderContainer makeContainer() {
    final c = ProviderContainer(
      overrides: [
        encounterRepositoryProvider.overrideWithValue(repo),
        encounterDraftStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  void stubSaveReturns(String id) {
    when(
      () => repo.saveEncounter(
        patientId: any(named: 'patientId'),
        organizationId: any(named: 'organizationId'),
        classCode: any(named: 'classCode'),
        reason: any(named: 'reason'),
        note: any(named: 'note'),
        assessment: any(named: 'assessment'),
        encounterId: any(named: 'encounterId'),
      ),
    ).thenAnswer((_) async => id);
  }

  test('a mid-commit child-RPC failure on the null-id path writes the created id back '
      'into the draft, so a retry REUSES it (no second encounter created)', () async {
    final c = makeContainer();
    final notifier = c.read(encounterProvider(args).notifier);

    // A diagnosis so the child addDiagnosis RPC actually runs during finalize.
    notifier.addDiagnosis(
      const EncounterDiagnosis(display: 'Influenza', note: 'flu'),
    );

    // First finalize: saveEncounter creates the encounter (returns the id), then the
    // FIRST child RPC (addDiagnosis) throws mid-commit.
    stubSaveReturns('enc-created-1');
    when(
      () => repo.addDiagnosis(
        encounterId: any(named: 'encounterId'),
        system: any(named: 'system'),
        code: any(named: 'code'),
        display: any(named: 'display'),
        rank: any(named: 'rank'),
        note: any(named: 'note'),
      ),
    ).thenThrow(const EncounterException(EncounterErrorKind.offline));

    final ok1 = await notifier.finalize();
    expect(ok1, isFalse, reason: 'finalize fails when a child RPC throws');

    // THE FIX: the draft now carries the created encounter id (pre-fix: still null).
    expect(
      c.read(encounterProvider(args)).draft.encounterId,
      'enc-created-1',
      reason:
          'the created encounter id must be written back into the draft on failure',
    );
    // The draft is kept (error surfaced, not discarded).
    expect(
      c.read(encounterProvider(args)).actionError,
      EncounterErrorKind.offline,
    );

    // Retry: the child RPCs now succeed.
    when(
      () => repo.addDiagnosis(
        encounterId: any(named: 'encounterId'),
        system: any(named: 'system'),
        code: any(named: 'code'),
        display: any(named: 'display'),
        rank: any(named: 'rank'),
        note: any(named: 'note'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => repo.recordObservation(
        encounterId: any(named: 'encounterId'),
        codeSystem: any(named: 'codeSystem'),
        codeCode: any(named: 'codeCode'),
        codeDisplay: any(named: 'codeDisplay'),
        value: any(named: 'value'),
        unit: any(named: 'unit'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => repo.finalizeEncounter(encounterId: any(named: 'encounterId')),
    ).thenAnswer((_) async {});

    final ok2 = await notifier.finalize();
    expect(ok2, isTrue, reason: 'the retry finalizes successfully');

    // saveEncounter was called twice; the SECOND call carried the created id — an
    // UPDATE of THIS encounter, never a second NULL-id create.
    final captured = verify(
      () => repo.saveEncounter(
        patientId: any(named: 'patientId'),
        organizationId: any(named: 'organizationId'),
        classCode: any(named: 'classCode'),
        reason: any(named: 'reason'),
        note: any(named: 'note'),
        assessment: any(named: 'assessment'),
        encounterId: captureAny(named: 'encounterId'),
      ),
    ).captured;
    expect(
      captured.length,
      2,
      reason: 'saveEncounter is called on each finalize',
    );
    expect(
      captured.first,
      isNull,
      reason: 'the first call created the encounter (null id)',
    );
    expect(
      captured.last,
      'enc-created-1',
      reason:
          'the retry UPDATEs the SAME encounter (reuses the created id) — '
          'never a second create that would orphan the first',
    );
  });

  test(
    'structured sign retry makes the same atomic request with retained draft',
    () async {
      final container = makeContainer();
      final notifier = container.read(encounterProvider(args).notifier);
      final note = const ConsultationDocument().withField(
        'examScope',
        'Examination scope',
        'Not examined',
      );
      notifier.setReason('Synthetic visit');
      notifier.setConsultation(note);
      when(
        () => repo.commitConsultation(
          draft: any(named: 'draft'),
          document: any(named: 'document'),
          requestKey: any(named: 'requestKey'),
          partOfEncounterId: any(named: 'partOfEncounterId'),
          episodeOfCareId: any(named: 'episodeOfCareId'),
        ),
      ).thenThrow(const EncounterException(EncounterErrorKind.offline));
      expect(await notifier.finalize(), isFalse);
      final pending = container.read(encounterProvider(args)).draft;
      expect(pending.submissionKey, matches(r'^[0-9a-f]{32}$'));
      expect(pending.consultation?.valueOf('examScope'), 'Not examined');
      verify(() => store.save(pending)).called(1);

      when(
        () => repo.commitConsultation(
          draft: any(named: 'draft'),
          document: note,
          requestKey: pending.submissionKey!,
          partOfEncounterId: any(named: 'partOfEncounterId'),
          episodeOfCareId: any(named: 'episodeOfCareId'),
        ),
      ).thenAnswer((_) async => 'signed-id');
      expect(await notifier.finalize(), isTrue);
      expect(
        container.read(encounterProvider(args)).draft.encounterId,
        'signed-id',
      );
      expect(container.read(encounterProvider(args)).draft.isReadOnly, isTrue);
      verifyNever(
        () => repo.finalizeEncounter(encounterId: any(named: 'encounterId')),
      );
    },
  );

  testWidgets(
    'F5 — Discard draft with NOTHING to pop GOES to the point-of-care record '
    'instead of throwing GoError("There is nothing to pop")',
    (tester) async {
      const encounterId = 'enc-9';
      const patientId = 'pat-1';

      when(
        () => repo.readConsultation(
          encounterId: encounterId,
          organizationId: 'org-1',
        ),
      ).thenAnswer(
        (_) async => const ConsultationSnapshot(
          patientId: patientId,
          updatedAt: '2026-12-06T12:00:00Z',
          classCode: 'AMB',
          status: 'in-progress',
        ),
      );

      // The DEBUG-JUMP stack: `/clinician/encounter/:id` is a TOP-LEVEL route the
      // debug menu enters with `context.go`, so exactly ONE page is on the stack
      // and there is nothing to pop.
      final router = GoRouter(
        initialLocation: RouteNames.clinicianEncounterPath(
          encounterId: encounterId,
          patientId: patientId,
          organizationId: 'org-1',
          patientName: 'Test Patient',
        ),
        routes: [
          GoRoute(
            path: RouteNames.clinicianPatientRecord,
            builder: (_, state) =>
                Scaffold(body: Text('RECORD ${state.pathParameters['id']}')),
          ),
          GoRoute(
            path: RouteNames.clinicianEncounter,
            builder: (_, state) {
              final q = state.uri.queryParameters;
              return EncounterScreen(
                encounterId: state.pathParameters['id'],
                patientId: q['patientId'] ?? '',
                organizationId: q['organizationId'] ?? '',
                patientName: q['patientName'],
              );
            },
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            encounterRepositoryProvider.overrideWithValue(repo),
            encounterDraftStoreProvider.overrideWithValue(store),
            canPrescribeProvider.overrideWith((ref) async => false),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: const [Locale('en'), Locale('ur')],
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard draft'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();

      verify(() => store.clear(patientId, encounterId)).called(1);
      // Pre-fix this ran a bare `context.pop()` on an empty back stack, which
      // go_router 17.3.0 throws on. Landing on the patient's record — the
      // surface the encounter is documented FROM — is what proves the guard.
      expect(tester.takeException(), isNull);
      expect(find.text('RECORD $patientId'), findsOneWidget);
    },
  );
}
