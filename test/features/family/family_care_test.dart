import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/theme/app_color_tokens.dart';
import 'package:wumi_health/core/theme/app_theme_extension.dart';
import 'package:wumi_health/features/family/family_models.dart';
import 'package:wumi_health/features/family/family_providers.dart';
import 'package:wumi_health/features/family/family_repository.dart';
import 'package:wumi_health/features/family/widgets/family_care_card.dart';

class _MockFamilyRepository extends Mock implements FamilyRepository {}

ThemeData _testTheme(Brightness brightness) {
  final base = brightness == Brightness.dark
      ? ThemeData.dark(useMaterial3: true)
      : ThemeData.light(useMaterial3: true);
  return base.copyWith(
    extensions: <ThemeExtension<dynamic>>[
      WumiColors.fromVariant(ThemeVariant.skyClinical, brightness),
    ],
  );
}

void _setMobileViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Map<String, dynamic> _familyCareJson() => <String, dynamic>{
      'dependents': <Map<String, dynamic>>[
        <String, dynamic>{
          'relationship_id': 'rel-dep-1',
          'patient_id': 'pat-dep-1',
          'app_id': 'WMH-2026-0091',
          'full_name': 'Amina Patient',
          'given_name': 'Amina',
          'family_name': 'Patient',
          'gender': 'female',
          'birth_date': '2021-05-14',
          'relationship': 'child',
          'can_manage_consents': true,
          'status': 'active',
          'created_at': '2026-12-01T08:00:00Z',
        },
      ],
      'caregivers': <Map<String, dynamic>>[
        <String, dynamic>{
          'relationship_id': 'rel-cg-1',
          'proxy_user_id': 'usr-spouse-1',
          'caregiver_name': 'Bilal Ahmed',
          'relationship': 'spouse',
          'can_manage_consents': false,
          'status': 'active',
          'created_at': '2026-12-01T09:30:00Z',
        },
      ],
    };

void main() {
  setUpAll(() {
    registerFallbackValue(FamilyRelationship.child);
    registerFallbackValue(DependentGender.female);
    registerFallbackValue(DateTime(2021, 5, 14));
  });

  group('FamilyCareSummary & 0220 JSON parsing', () {
    test('parses dependents and caregivers accurately', () {
      final summary = FamilyCareSummary.fromJson(_familyCareJson());

      expect(summary.isEmpty, isFalse);
      expect(summary.totalCount, 2);
      expect(summary.dependents.length, 1);
      expect(summary.caregivers.length, 1);

      final dep = summary.dependents.first;
      expect(dep.relationshipId, 'rel-dep-1');
      expect(dep.patientId, 'pat-dep-1');
      expect(dep.appId, 'WMH-2026-0091');
      expect(dep.displayName, 'Amina Patient');
      expect(dep.gender, DependentGender.female);
      expect(dep.birthDate, DateTime(2021, 5, 14));
      expect(dep.relationship, FamilyRelationship.child);
      expect(dep.canManageConsents, isTrue);
      expect(dep.isActive, isTrue);

      final cg = summary.caregivers.first;
      expect(cg.relationshipId, 'rel-cg-1');
      expect(cg.proxyUserId, 'usr-spouse-1');
      expect(cg.displayName, 'Bilal Ahmed');
      expect(cg.relationship, FamilyRelationship.spouse);
      expect(cg.canManageConsents, isFalse);
      expect(cg.isActive, isTrue);
    });

    test('handles empty/null payloads and unknown enum values safely', () {
      final empty = FamilyCareSummary.fromJson(const <String, dynamic>{});
      expect(empty.isEmpty, isTrue);
      expect(empty.totalCount, 0);

      final dep = FamilyDependent.fromJson(<String, dynamic>{
        'relationship_id': 'rel-2',
        'patient_id': 'pat-2',
        'given_name': 'Zainab',
        'family_name': 'Raza',
        'gender': 'unrecognized',
        'relationship': 'cousin_unknown',
      });
      expect(dep.displayName, 'Zainab Raza');
      expect(dep.gender, DependentGender.unknown);
      expect(dep.relationship, FamilyRelationship.caregiver);

      final malformed = FamilyCareSummary.fromJson(<String, dynamic>{
        'dependents': <dynamic>['bad-entry', 42, null],
        'caregivers': <dynamic>['bad-entry', false],
      });
      expect(malformed.isEmpty, isTrue);
    });

    test('parses CreatedDependentResult from api_create_dependent_patient', () {
      final created = CreatedDependentResult.fromJson(<String, dynamic>{
        'patient_id': 'pat-new-1',
        'relationship_id': 'rel-new-1',
        'app_id': 'WMH-2026-0142',
        'given_name': 'Hassan',
        'family_name': 'Tariq',
        'gender': 'male',
        'birth_date': '2019-08-20',
        'relationship': 'child',
        'status': 'active',
      });

      expect(created.patientId, 'pat-new-1');
      expect(created.relationshipId, 'rel-new-1');
      expect(created.appId, 'WMH-2026-0142');
      expect(created.gender, DependentGender.male);
      expect(created.relationship, FamilyRelationship.child);
      expect(created.status, 'active');
    });

    test('parses GrantedProxyResult and RevokedProxyResult accurately', () {
      final granted = GrantedProxyResult.fromJson(<String, dynamic>{
        'relationship_id': 'rel-g-1',
        'patient_id': 'pat-1',
        'proxy_user_id': 'usr-2',
        'relationship': 'guardian',
        'can_manage_consents': true,
        'status': 'active',
      });
      expect(granted.relationship, FamilyRelationship.guardian);
      expect(granted.canManageConsents, isTrue);

      final revoked = RevokedProxyResult.fromJson(<String, dynamic>{
        'relationship_id': 'rel-g-1',
        'status': 'inactive',
        'revoked_at': '2026-12-02T10:00:00Z',
      });
      expect(revoked.status, 'inactive');
      expect(revoked.revokedAt, DateTime.utc(2026, 12, 2, 10, 0));
    });
  });

  group('FamilyCareCard widget tests (360x640 light & dark)', () {
    late _MockFamilyRepository mockRepo;
    late FamilyCareSummary sampleSummary;

    setUp(() {
      mockRepo = _MockFamilyRepository();
      sampleSummary = FamilyCareSummary.fromJson(_familyCareJson());
      when(() => mockRepo.listMyFamilyCare())
          .thenAnswer((_) async => sampleSummary);
      when(() => mockRepo.revokeFamilyProxy(any())).thenAnswer(
        (_) async => const RevokedProxyResult(
          relationshipId: 'rel-dep-1',
          status: 'inactive',
        ),
      );
    });

    testWidgets(
        'renders dependent WMH App ID, relationship badge & caregiver in light theme',
        (tester) async {
      _setMobileViewport(tester);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            familyRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(12),
                child: FamilyCareCard(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Family & Proxy Care'), findsOneWidget);
      expect(find.text('Amina Patient'), findsOneWidget);
      expect(find.text('WMH-2026-0091'), findsOneWidget);
      expect(find.text('Child'), findsOneWidget);
      expect(find.text('Bilal Ahmed'), findsOneWidget);
      expect(find.text('Spouse'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders cleanly at 360x640 in dark theme with zero overflow',
        (tester) async {
      _setMobileViewport(tester);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            familyRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            theme: _testTheme(Brightness.dark),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(12),
                child: FamilyCareCard(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Family & Proxy Care'), findsOneWidget);
      expect(find.text('Amina Patient'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('collapses quietly when silentOnError is true and RPC fails',
        (tester) async {
      _setMobileViewport(tester);
      when(() => mockRepo.listMyFamilyCare()).thenThrow(Exception('offline'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            familyRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: const Scaffold(
              body: FamilyCareCard(silentOnError: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Family & Proxy Care'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('collapses quietly when silentOnError is true and empty',
        (tester) async {
      _setMobileViewport(tester);
      when(() => mockRepo.listMyFamilyCare())
          .thenAnswer((_) async => const FamilyCareSummary());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            familyRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: const Scaffold(
              body: FamilyCareCard(silentOnError: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Family & Proxy Care'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders empty state message when silentOnError is false',
        (tester) async {
      _setMobileViewport(tester);
      when(() => mockRepo.listMyFamilyCare())
          .thenAnswer((_) async => const FamilyCareSummary());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            familyRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(12),
                child: FamilyCareCard(silentOnError: false),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('No dependents or trusted caregivers linked yet.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('calls revokeFamilyProxy when tapping Remove link',
        (tester) async {
      _setMobileViewport(tester);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            familyRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(12),
                child: FamilyCareCard(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('family_revoke_rel-dep-1')),
      );
      await tester.tap(find.byKey(const Key('family_revoke_rel-dep-1')));
      await tester.pumpAndSettle();

      verify(() => mockRepo.revokeFamilyProxy('rel-dep-1')).called(1);
      expect(tester.takeException(), isNull);
    });
  });

  group('AddDependentSheet validation & submission (360x640)', () {
    testWidgets('renders cleanly in light & dark themes with zero overflow',
        (tester) async {
      _setMobileViewport(tester);

      for (final brightness in Brightness.values) {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: _testTheme(brightness),
              home: const Scaffold(
                body: AddDependentSheet(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Add family dependent'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('rejects empty given name', (tester) async {
      _setMobileViewport(tester);
      var called = false;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: Scaffold(
              body: AddDependentSheet(
                onCreate: (_) async {
                  called = true;
                  return const CreatedDependentResult(
                    patientId: 'p1',
                    relationshipId: 'r1',
                    givenName: 'A',
                    familyName: 'B',
                    gender: DependentGender.female,
                    relationship: FamilyRelationship.child,
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('dependent_family_name_input')),
        'Khan',
      );
      await tester.ensureVisible(
        find.byKey(const Key('dependent_submit_button')),
      );
      await tester.tap(find.byKey(const Key('dependent_submit_button')));
      await tester.pumpAndSettle();

      expect(find.text("Enter the dependent's given name."), findsOneWidget);
      expect(called, isFalse);
    });

    testWidgets('rejects empty family name', (tester) async {
      _setMobileViewport(tester);
      var called = false;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: Scaffold(
              body: AddDependentSheet(
                onCreate: (_) async {
                  called = true;
                  return const CreatedDependentResult(
                    patientId: 'p1',
                    relationshipId: 'r1',
                    givenName: 'A',
                    familyName: 'B',
                    gender: DependentGender.female,
                    relationship: FamilyRelationship.child,
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('dependent_given_name_input')),
        'Zainab',
      );
      await tester.ensureVisible(
        find.byKey(const Key('dependent_submit_button')),
      );
      await tester.tap(find.byKey(const Key('dependent_submit_button')));
      await tester.pumpAndSettle();

      expect(find.text("Enter the dependent's family name."), findsOneWidget);
      expect(called, isFalse);
    });

    testWidgets('submits valid dependent payload and invokes onCreated',
        (tester) async {
      _setMobileViewport(tester);
      CreateDependentPayload? captured;
      CreatedDependentResult? created;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: Scaffold(
              body: AddDependentSheet(
                onCreate: (payload) async {
                  captured = payload;
                  return const CreatedDependentResult(
                    patientId: 'pat-dep-9',
                    relationshipId: 'rel-dep-9',
                    appId: 'WMH-2026-0999',
                    givenName: 'Zainab',
                    familyName: 'Test',
                    gender: DependentGender.female,
                    relationship: FamilyRelationship.parent,
                  );
                },
                onCreated: (res) => created = res,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('dependent_given_name_input')),
        'Zainab',
      );
      await tester.enterText(
        find.byKey(const Key('dependent_family_name_input')),
        'Test',
      );
      await tester.tap(find.byKey(const Key('dependent_relationship_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Parent').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('dependent_submit_button')),
      );
      await tester.tap(find.byKey(const Key('dependent_submit_button')));
      await tester.pumpAndSettle();

      expect(captured, isNotNull);
      expect(captured!.givenName, 'Zainab');
      expect(captured!.familyName, 'Test');
      expect(captured!.gender, DependentGender.female);
      expect(captured!.relationship, FamilyRelationship.parent);
      expect(created?.appId, 'WMH-2026-0999');
      expect(tester.takeException(), isNull);
    });
  });
}
