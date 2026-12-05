import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wumi_health/core/prefs/wumi_prefs.dart';
import 'package:wumi_health/core/routing/route_names.dart';
import 'package:wumi_health/core/theme/app_color_tokens.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/access_history/domain/access_receipt.dart';
import 'package:wumi_health/features/access_history/presentation/access_history_screen.dart';
import 'package:wumi_health/features/access_history/providers/access_history_provider.dart';
import 'package:wumi_health/features/auth/domain/app_user.dart';
import 'package:wumi_health/features/auth/presentation/login_screen.dart';
import 'package:wumi_health/features/auth/providers/auth_state_provider.dart';
import 'package:wumi_health/features/patient/domain/patient_identity.dart';
import 'package:wumi_health/features/patient/presentation/patient_home_screen.dart';
import 'package:wumi_health/features/patient/providers/patient_identity_provider.dart';
import 'package:wumi_health/features/shell/patient_shell.dart';
import 'package:wumi_health/features/timeline/domain/timeline_entry.dart';
import 'package:wumi_health/features/timeline/providers/timeline_provider.dart';
import 'package:wumi_health/features/trends/providers/trends_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

class _Patient extends AuthState {
  @override
  Future<AppUser?> build() async => const AppUser(
    id: 'synthetic-user',
    email: 'samira@example.invalid',
    role: 'patient',
    status: 'active',
    permVersion: 1,
    requiresMfa: false,
    hasMfaVerified: false,
  );
}

class _Identity extends PatientIdentityNotifier {
  @override
  Future<PatientIdentityState> build() async => const PatientIdentityState(
    identity: PatientIdentity(
      id: 'synthetic-patient',
      appId: 'DEMO-001',
      cardToken: 'synthetic-widget-card',
      identifiers: [],
    ),
  );
}

class _Timeline extends TimelineNotifier {
  @override
  Future<TimelineState> build() async => TimelineState(
    entries: [
      TimelineEntry(
        entryType: TimelineEntryType.encounter,
        resourceId: 'visit-1',
        title: 'Follow-up visit',
        occurredAt: DateTime(2026, 11, 26),
      ),
      const TimelineEntry(
        entryType: TimelineEntryType.report,
        resourceId: 'report-1',
        title: 'Sensitive synthetic title',
        isVaulted: true,
      ),
    ],
  );
}

class _Trends extends TrendsNotifier {
  @override
  Future<TrendsState> build() async => const TrendsState();
}

class _Receipts extends AccessHistoryNotifier {
  @override
  Future<AccessHistoryState> build() async => AccessHistoryState(
    receipts: [
      AccessReceipt(
        ts: DateTime(2026, 11, 26, 10, 30),
        actorName: 'Dr. Noor',
        actorRole: 'doctor',
        facilityName: 'Example Clinic',
        eventType: AccessEventType.viewed,
        tableName: 'encounters',
      ),
      AccessReceipt(
        ts: DateTime(2026, 11, 25, 8),
        actorName: 'Dr. Ali',
        actorRole: 'doctor',
        facilityName: 'Example Hospital',
        eventType: AccessEventType.breakGlass,
        isBreakGlass: true,
        tableName: 'break_glass_grants',
      ),
    ],
  );
}

Future<void> _loadFonts() async {
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final family in manifest) {
    final loader = FontLoader(family['family'] as String);
    for (final font in family['fonts'] as List) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

Future<void> _capture(WidgetTester tester, String name, GlobalKey key) async {
  const dir = String.fromEnvironment('WUMI_RENDER_DIR');
  if (dir.isEmpty) return;
  for (final element in find.byType(Image).evaluate()) {
    final image = element.widget as Image;
    await tester.runAsync(() => precacheImage(image.image, element));
  }
  await tester.pump();
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1.5);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(dir).create(recursive: true);
    await File('$dir/$name.png').writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);
  for (final brightness in Brightness.values) {
    testWidgets(
      'Login, patient home and access history at 390dp in ${brightness.name}',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues({
          WumiPrefs.kIdentityPromptDismissed: true,
        });
        final key = GlobalKey();
        final router = GoRouter(
          initialLocation: '/login',
          routes: [
            GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
            GoRoute(
              path: RouteNames.patientAccessHistory,
              builder: (_, _) => const AccessHistoryScreen(),
            ),
            StatefulShellRoute.indexedStack(
              builder: (_, _, shell) => PatientShell(shell: shell),
              branches: [
                for (final path in [
                  RouteNames.patientHome,
                  RouteNames.patientAppointments,
                  RouteNames.patientHealth,
                  RouteNames.patientRecords,
                  RouteNames.patientProfile,
                ])
                  StatefulShellBranch(
                    routes: [
                      GoRoute(
                        path: path,
                        builder: (_, _) => path == RouteNames.patientHome
                            ? const PatientHomeScreen()
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authStateProvider.overrideWith(_Patient.new),
              patientIdentityProvider.overrideWith(_Identity.new),
              timelineProvider.overrideWith(_Timeline.new),
              trendsProvider.overrideWith(_Trends.new),
              accessHistoryProvider.overrideWith(_Receipts.new),
            ],
            child: RepaintBoundary(
              key: key,
              child: MaterialApp.router(
                debugShowCheckedModeBanner: false,
                theme: AppTheme.forVariant(
                  ThemeVariant.wumiHealth,
                  brightness: brightness,
                ),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                routerConfig: router,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Welcome back'), findsOneWidget);
        expect(find.byType(AutofillGroup), findsOneWidget);
        await _capture(tester, 'native-login-${brightness.name}', key);
        await tester.tap(find.byTooltip('Appearance'));
        await tester.pumpAndSettle();
        expect(find.text('System'), findsOneWidget);
        await tester.tapAt(const Offset(8, 8));
        await tester.pumpAndSettle();
        router.go(RouteNames.patientHome);
        await tester.pumpAndSettle();
        expect(find.text('Book appointment'), findsOneWidget);
        expect(find.text('Sensitive synthetic title'), findsNothing);
        expect(find.text('Protected record'), findsOneWidget);
        await _capture(tester, 'native-patient-home-${brightness.name}', key);
        router.go(RouteNames.patientAccessHistory);
        await tester.pumpAndSettle();
        expect(find.text('Access history'), findsOneWidget);
        expect(find.textContaining('Dr. Noor'), findsOneWidget);
        await _capture(tester, 'native-access-history-${brightness.name}', key);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
