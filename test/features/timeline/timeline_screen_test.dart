import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wumi_health/core/auth/biometric_service.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/core/widgets/inline_banner.dart';
import 'package:wumi_health/features/auth/providers/biometric_provider.dart'
    show biometricServiceProvider;
import 'package:wumi_health/features/timeline/data/timeline_repository.dart';
import 'package:wumi_health/features/timeline/domain/timeline_entry.dart';
import 'package:wumi_health/features/timeline/presentation/timeline_detail_sheet.dart';
import 'package:wumi_health/features/timeline/presentation/timeline_screen.dart';
import 'package:wumi_health/features/timeline/providers/timeline_provider.dart';
import 'package:wumi_health/features/vault/data/vault_repository.dart';
import 'package:wumi_health/features/vault/domain/vault_item.dart'
    show VaultResourceType, VaultUnlockPhase, VaultUnlockState;
import 'package:wumi_health/features/vault/providers/revealed_vault_provider.dart';
import 'package:wumi_health/features/vault/providers/vault_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 03-03 Task 2 — proves the Records-tab medical timeline (UI-SPEC §2,
// PAT-01): the loading/empty/error/offline P2 states, the 3-layout segmented
// control switching grouping, the "Added by you · self-reported" badge on a
// patient-authored row, the PAT-05 inline block on a provider row (no delete),
// and the masked Vault-locked placeholder row (never silently hidden).
//
// The repository is mocked (mocktail) so no live Supabase/network call is made —
// mirrors consent_list_screen_test.dart's established pattern. The timeline is a
// READ-ONLY projection, so only loadTimeline() is stubbed.

class _MockTimelineRepository extends Mock implements TimelineRepository {}

class _MockVaultRepository extends Mock implements VaultRepository {}

class _MockBiometricService extends Mock implements BiometricService {}

/// A Vault that already holds a LIVE server grant, so a curation tap runs the
/// write directly instead of detouring through the inline step-up sheet.
class _UnlockedVault extends VaultNotifier {
  @override
  Future<VaultState> build() async => VaultState(
        pinSet: true,
        unlock: VaultUnlockState(
          phase: VaultUnlockPhase.unlocked,
          grantExpiresAt: DateTime.now().add(const Duration(minutes: 5)),
        ),
      );
}

TimelineEntry _encounter({String id = 'enc-1'}) => TimelineEntry(
      entryType: TimelineEntryType.encounter,
      resourceId: id,
      occurredAt: DateTime(2026, 6, 14),
      title: 'Essential (primary) hypertension',
      narrative: 'Routine check-up.',
      facilityId: 'fac-1',
      status: 'finished',
    );

TimelineEntry _report() => const TimelineEntry(
      entryType: TimelineEntryType.report,
      resourceId: 'rep-1',
      title: 'Hemoglobin A1c',
      status: 'final',
      facilityId: 'fac-1',
    );

final _selfAuthored = TimelineEntry(
  entryType: TimelineEntryType.selfReported,
  resourceId: 'self-1',
  occurredAt: DateTime(2026, 6, 20),
  title: 'Self-reported: peanut allergy',
  facilityId: 'fac-1',
  isSelfAuthored: true,
);

final _vaulted = TimelineEntry(
  entryType: TimelineEntryType.report,
  resourceId: 'vault-1',
  occurredAt: DateTime(2026, 6, 21),
  title: 'HIV test', // MUST be masked — never shown
  isVaulted: true,
  isVaultMember: true, // the list masks on MEMBERSHIP now (Option 1)
);

void main() {
  late _MockTimelineRepository repo;
  late _MockVaultRepository vaultRepo;
  late _MockBiometricService biometric;

  setUp(() {
    // The notifier's build() reads the persisted layout via WumiPrefs
    // (SharedPreferences) — mock the plugin so `getInstance()` resolves in a
    // widget test instead of hanging the loading state.
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    repo = _MockTimelineRepository();
    // The inline Vault step-up sheet (tapped from a masked row) reads these:
    // a PIN is set, and biometrics are unavailable so it falls to the keypad
    // (no platform prompt) — mirrors the vault_unlock_gate_test setup.
    vaultRepo = _MockVaultRepository();
    biometric = _MockBiometricService();
    when(() => vaultRepo.pinIsSet()).thenAnswer((_) async => true);
    when(() => biometric.isAvailable()).thenAnswer((_) async => false);
  });

  Widget buildTestApp() {
    return ProviderScope(
      overrides: [
        timelineRepositoryProvider.overrideWithValue(repo),
        vaultRepositoryProvider.overrideWithValue(vaultRepo),
        biometricServiceProvider.overrideWithValue(biometric),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en'), Locale('ur')],
        home: const TimelineScreen(),
      ),
    );
  }

  void stubTimeline(List<TimelineEntry> entries) {
    when(() => repo.loadTimeline(
          errorMessage: any(named: 'errorMessage'),
          types: any(named: 'types'),
          range: any(named: 'range'),
          facilityId: any(named: 'facilityId'),
          limit: any(named: 'limit'),
          offset: any(named: 'offset'),
        )).thenAnswer((_) async => entries);
  }

  group('TimelineScreen — UI-SPEC §2 (Plan 03-03 Task 2)', () {
    testWidgets('shows a loading indicator while the first page resolves',
        (tester) async {
      when(() => repo.loadTimeline(
            errorMessage: any(named: 'errorMessage'),
            types: any(named: 'types'),
            range: any(named: 'range'),
            facilityId: any(named: 'facilityId'),
            limit: any(named: 'limit'),
            offset: any(named: 'offset'),
          )).thenAnswer((_) async {
        await Future<void>.delayed(const Duration(seconds: 1));
        return const [];
      });

      await tester.pumpWidget(buildTestApp());
      await tester.pump(); // let build() start; do NOT settle (would resolve)

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('empty state shows the verbatim heading + "Add a record" CTA',
        (tester) async {
      stubTimeline(const []);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text('Your health record starts here'), findsOneWidget);
      // The primary CTA appears (empty-state + app-bar action can both render).
      expect(find.text('Add a record'), findsWidgets);
    });

    testWidgets('error state shows the load-error copy + a Retry button',
        (tester) async {
      when(() => repo.loadTimeline(
            errorMessage: any(named: 'errorMessage'),
            types: any(named: 'types'),
            range: any(named: 'range'),
            facilityId: any(named: 'facilityId'),
            limit: any(named: 'limit'),
            offset: any(named: 'offset'),
          )).thenThrow(const TimelineException('boom'));

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('renders visit cards for the seeded-shape timeline',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      stubTimeline([_encounter(), _report()]);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text('Essential (primary) hypertension'), findsOneWidget);
      expect(find.text('Hemoglobin A1c'), findsOneWidget);
    });

    testWidgets(
      'the 3-layout segmented control switches grouping (by visit -> by type)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        stubTimeline([_encounter(), _report()]);

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        // "Reports" appears once as the filter-bar TYPE chip in every layout.
        // The sectioned-by-type layout ADDS a "Reports" SECTION HEADER, so the
        // count rises from 1 (chip only) to 2 (chip + header) after switching.
        expect(find.text('Reports'), findsOneWidget);
        await tester.tap(find.text('By type'));
        await tester.pumpAndSettle();
        expect(find.text('Reports'), findsNWidgets(2));
      },
    );

    testWidgets(
      'a self-authored row shows the "Added by you · self-reported" badge',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        stubTimeline([_selfAuthored, _encounter()]);

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        expect(find.text('Added by you · self-reported'), findsWidgets);
      },
    );

    testWidgets(
      'a provider row opens a detail sheet with the PAT-05 block and NO delete',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        stubTimeline([_encounter()]);

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        await tester.tap(find.text('Essential (primary) hypertension'));
        await tester.pumpAndSettle();

        // PAT-05 integrity block is shown; there is NO delete affordance on a
        // provider-authored row.
        expect(
          find.textContaining('Only they can change it'),
          findsOneWidget,
        );
        expect(find.widgetWithText(TextButton, 'Delete'), findsNothing);
      },
    );

    testWidgets('provisional status is legible, spoken, and resource-specific',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      stubTimeline([
        _report().copyWith(status: 'registered', isProvisional: true),
        _encounter().copyWith(status: 'registered'),
        _report().copyWith(resourceId: 'unknown', status: 'unknown'),
        _report().copyWith(resourceId: 'pending', status: null, isProvisional: true),
      ]);
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();
      expect(find.text('Provisional · Registered'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Provisional · Registered')), findsOneWidget);
      expect(find.text('Provisional'), findsOneWidget);
      expect(find.text('Registered'), findsOneWidget);
      expect(find.text('Unknown'), findsOneWidget);
    });

    testWidgets(
      'a vault-locked row is masked ("Protected record") and never leaks its '
      'real title',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        stubTimeline([
          _vaulted.copyWith(isVaultMember: false, status: 'preliminary', isProvisional: true),
          _encounter(),
        ]);

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        expect(find.text('Protected record'), findsWidgets);
        expect(find.textContaining('Provisional'), findsNothing);
        expect(find.textContaining('Preliminary'), findsNothing);
        // The real (sensitive) title is NEVER rendered client-side (D3-07).
        expect(find.text('HIV test'), findsNothing);
      },
    );

    testWidgets(
      'tapping a masked vault row opens the INLINE step-up sheet in place '
      '(D3-07 resolve-in-place; NOT a jump to the /vault gate)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        stubTimeline([_vaulted, _encounter()]);

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        await tester.tap(find.text('Protected record').first);
        await tester.pumpAndSettle();

        // The inline Glass-Sky step-up sheet appears in place (no route push to
        // /vault) — its title + keypad are shown, and the real title still never
        // leaks. Biometrics are unavailable → the keypad is the surface.
        expect(find.text('Unlock to view this record'), findsOneWidget);
        expect(find.widgetWithText(InkWell, '1'), findsWidgets); // keypad digit
        expect(find.text('HIV test'), findsNothing);
      },
    );

    testWidgets(
      'per-item reveal: revealing ONE vault item shows it as a normal card + a '
      '"Vault item" tag while OTHER vaulted items stay masked; its detail offers '
      'Remove, never Add (founder 2026-07-10, DF-64)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final l10n = await AppLocalizations.delegate.load(const Locale('en'));

        // Two vaulted members, both un-masked at the DB (a live grant → is_vaulted=
        // false) but is_vault_member=true. Nothing revealed yet → BOTH are masked.
        const memberA = TimelineEntry(
          entryType: TimelineEntryType.report,
          resourceId: 'mem-A',
          title: 'Hemoglobin A1c',
          status: 'final',
          isVaultMember: true,
        );
        const memberB = TimelineEntry(
          entryType: TimelineEntryType.encounter,
          resourceId: 'mem-B',
          title: 'Cardiology consult',
          isVaultMember: true,
        );
        stubTimeline([memberA, memberB]);

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        // Nothing revealed → both masked, no real titles leak.
        expect(find.text('Protected record'), findsNWidgets(2));
        expect(find.text('Hemoglobin A1c'), findsNothing);
        expect(find.text('Cardiology consult'), findsNothing);

        // Reveal ONLY memberA (what the masked→PIN→reveal flow does for its id).
        final ctx = tester.element(find.byType(TimelineScreen));
        ProviderScope.containerOf(ctx)
            .read(revealedVaultProvider.notifier)
            .reveal('mem-A');
        await tester.pumpAndSettle();

        // memberA resolves to a normal card + the "Vault item" tag; memberB STAYS
        // masked (per-item — revealing one never reveals the rest).
        expect(find.text('Hemoglobin A1c'), findsOneWidget);
        expect(find.text(l10n.timelineVaultItemBadge), findsOneWidget);
        expect(find.text('Cardiology consult'), findsNothing);
        expect(find.text('Protected record'), findsOneWidget); // only memberB now

        // Tapping the revealed card opens its detail with Remove + a per-record
        // Lock (issue 3), never Add (DF-64).
        await tester.tap(find.text('Hemoglobin A1c'));
        await tester.pumpAndSettle();
        expect(find.text(l10n.vaultRemoveCta), findsOneWidget);
        expect(find.text(l10n.vaultAddToVaultCta), findsNothing);
        expect(find.text(l10n.vaultLockRecordCta), findsOneWidget);

        // "Lock this record" re-masks ONLY this record (issue 3) — the sheet closes
        // and memberA returns to "Protected record"; memberB was already masked.
        await tester.tap(find.text(l10n.vaultLockRecordCta));
        await tester.pumpAndSettle();
        expect(find.text('Hemoglobin A1c'), findsNothing);
        expect(find.text('Protected record'), findsNWidgets(2));
      },
    );

    testWidgets(
      'a revealed vault item auto-relocks after the 5-minute window with NO tap '
      '(founder issue 4, 2026-07-10)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        const member = TimelineEntry(
          entryType: TimelineEntryType.report,
          resourceId: 'mem-A',
          title: 'Hemoglobin A1c',
          status: 'final',
          isVaultMember: true,
        );
        stubTimeline([member]);
        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        // Reveal it → real content shows.
        final ctx = tester.element(find.byType(TimelineScreen));
        ProviderScope.containerOf(ctx)
            .read(revealedVaultProvider.notifier)
            .reveal('mem-A');
        await tester.pumpAndSettle();
        expect(find.text('Hemoglobin A1c'), findsOneWidget);
        expect(find.text('Protected record'), findsNothing);

        // Advance past the auto-relock window → it re-masks WITHOUT any interaction.
        await tester.pump(RevealedVault.relockAfter);
        await tester.pump();
        expect(find.text('Hemoglobin A1c'), findsNothing);
        expect(find.text('Protected record'), findsOneWidget);
      },
    );

    testWidgets(
      'F4 — a REFUSED "Add to Vault" is said INSIDE the detail sheet, not in a '
      'SnackBar behind it: only success pops the sheet, so a SnackBar renders '
      'under the modal',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final l10n = await AppLocalizations.delegate.load(const Locale('en'));

        stubTimeline([_report()]);
        // A concrete enum value rather than `any()`: mocktail needs a registered
        // fallback for an enum-typed named argument, and a `report` row maps to
        // exactly this resource type.
        when(() => vaultRepo.addToVault(
              resourceType: VaultResourceType.diagnosticReport,
              resourceId: any(named: 'resourceId'),
              lockedMessage: any(named: 'lockedMessage'),
              errorMessage: any(named: 'errorMessage'),
              offlineMessage: any(named: 'offlineMessage'),
            )).thenThrow(const VaultException(
          "Couldn't update your Vault right now. Please try again.",
        ));

        await tester.pumpWidget(ProviderScope(
          overrides: [
            timelineRepositoryProvider.overrideWithValue(repo),
            vaultRepositoryProvider.overrideWithValue(vaultRepo),
            biometricServiceProvider.overrideWithValue(biometric),
            // A LIVE grant is already held, so the tap goes straight to the write
            // rather than detouring through the inline step-up sheet. That detour
            // is proven elsewhere; what is under test here is the REFUSAL.
            vaultProvider.overrideWith(_UnlockedVault.new),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: const [Locale('en'), Locale('ur')],
            home: const TimelineScreen(),
          ),
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Hemoglobin A1c'));
        await tester.pumpAndSettle();

        await tester.tap(find.text(l10n.vaultAddToVaultCta));
        await tester.pumpAndSettle();

        // The sheet is STILL standing — only success pops it. That is precisely
        // why the message may not live in a SnackBar: this widget IS the sheet,
        // so the SnackBar renders into the Scaffold underneath it.
        expect(find.byType(TimelineDetailSheet), findsOneWidget);

        // And the refusal is a child of the banner INSIDE that sheet. Asserting
        // the text alone would pass on the pre-fix build too, because `find.text`
        // matches a SnackBar just as happily as a banner — and occlusion is the
        // one thing a widget test cannot see.
        expect(
          find.descendant(
            of: find.byType(TimelineDetailSheet),
            matching: find.descendant(
              of: find.byType(InlineBanner),
              matching: find.text(
                "Couldn't update your Vault right now. Please try again.",
              ),
            ),
          ),
          findsOneWidget,
        );
      },
    );
  });

  group('TimelineEntry.fromJson — closed-vocabulary contract (Task 1)', () {
    test('round-trips a known api_get_my_timeline entry shape', () {
      final entry = TimelineEntry.fromJson(const {
        'entry_type': 'diagnostic_report',
        'resource_id': 'rep-123',
        'occurred_at': '2026-06-14T00:00:00.000Z',
        'title': 'Hemoglobin A1c',
        'narrative': 'HbA1c 6.8%.',
        'facility_id': 'fac-1',
        'status': 'final',
        'is_self_authored': false,
      });

      expect(entry.entryType, TimelineEntryType.report);
      expect(entry.resourceId, 'rep-123');
      expect(entry.title, 'Hemoglobin A1c');
      expect(entry.narrative, 'HbA1c 6.8%.');
      expect(entry.status, 'final');
      expect(entry.isSelfAuthored, false);
      expect(entry.isVaulted, false); // absent → not vaulted (…0055 seam)
      expect(entry.isVaultMember, false); // absent → not a member (…0073 seam)
    });

    test('parses is_vault_member (DF-64 — the true membership flag, …0073)', () {
      // A vaulted-but-unlocked row: masking off (is_vaulted=false) but STILL a
      // Vault member (is_vault_member=true) — the sheet must offer Remove, not Add.
      final resolved = TimelineEntry.fromJson(const {
        'entry_type': 'encounter',
        'resource_id': 'enc-9',
        'title': 'Visit',
        'is_vaulted': false,
        'is_vault_member': true,
      });
      expect(resolved.isVaulted, false);
      expect(resolved.isVaultMember, true);

      // A masked placeholder is a member too (member=true by construction).
      final masked = TimelineEntry.fromJson(const {
        'entry_type': 'encounter',
        'resource_id': 'enc-9',
        'title': 'Protected record',
        'is_vaulted': true,
        'is_vault_member': true,
      });
      expect(masked.isVaultMember, true);

      // A plain non-member row.
      final plain = TimelineEntry.fromJson(const {
        'entry_type': 'observation',
        'resource_id': 'obs-1',
        'title': 'BP',
        'is_vault_member': false,
      });
      expect(plain.isVaultMember, false);
    });

    test(
      'throws StateError on an UNRECOGNIZED non-null entry_type (contract '
      'drift fails loudly, never a silently mis-typed row)',
      () {
        expect(
          () => TimelineEntry.fromJson(const {
            'entry_type': 'bogus',
            'resource_id': 'x',
            'title': 'x',
          }),
          throwsStateError,
        );
      },
    );
  });
}
