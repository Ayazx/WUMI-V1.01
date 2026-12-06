import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/notifications/notification_service.dart';
import 'core/outbox/outbox_provider.dart';
import 'core/providers/theme_mode_provider.dart';
import 'core/routing/app_router.dart';
import 'core/theme/app_color_tokens.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/biometric_lock_screen.dart';
import 'features/auth/providers/biometric_provider.dart';
import 'features/auth/providers/perm_version_refresher_provider.dart';
import 'features/auth/providers/session_guard_provider.dart';
import 'l10n/app_localizations.dart';

// Verified per D-07: themeMode drives from system setting. ThemeMode.light
// hardcode removed — fixes sehatnaama/lib/app.dart:20 defect (ENGINEERING.md §11).

/// Root application widget for Wumi Health.
///
/// Wires together:
/// - [AppTheme.forVariant] for the active [ThemeVariant] × light/dark (D-57)
/// - [themeModeProvider] for ThemeMode.system default (D-07)
/// - [themeVariantProvider] for the persisted active theme variant (D-57/DF-15)
/// - [appRouterProvider] for GoRouter with kDebugMode-gated debug routes (D-10)
/// - [AppLocalizations] delegates + supportedLocales, taken from the generated
///   list so an unbacked locale can never be advertised (FND-08 / D-22, DF-130)
/// - Eager initialization of [outboxReplayServiceProvider] (D-16 / SC#5)
///
/// IMPORTANT: [themeMode] is intentionally driven by Riverpod — it is
/// NEVER hardcoded to [ThemeMode.light].  This fixes the prior-build defect
/// documented in ENGINEERING.md §11 and D-07.
class WumiHealthApp extends ConsumerStatefulWidget {
  const WumiHealthApp({super.key});

  @override
  ConsumerState<WumiHealthApp> createState() => _WumiHealthAppState();
}

class _WumiHealthAppState extends ConsumerState<WumiHealthApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Warm the device-reminder stack once, at app start (D7-39b / plan 07-15):
    // loads the IANA database, initialises flutter_local_notifications, and
    // CREATES the "Appointment reminders" notification channel. The channel is
    // the user-visible reason to do this eagerly — a patient who wants to mute
    // or re-tone reminders should be able to find that switch in Android's
    // settings without having to receive one first.
    //
    // ⚠ Deliberately HERE and not in `main_dev.dart` / `main_prod.dart`, where
    // plan 07-15 nominally put it. Both entrypoints call
    // `runApp(const ProviderScope(...))`, which builds its OWN container — so a
    // service constructed in `main` would be a DIFFERENT instance from the one
    // `notificationServiceProvider` hands every screen. It would create the
    // channel and leave the real instance's initialization cache cold: the
    // plan's letter, implemented literally, is a no-op with extra steps.
    // Reading the provider here warms the instance the app actually uses.
    //
    // Unawaited and self-guarding: every gateway call inside is individually
    // try/caught, so a device without a notification surface degrades to
    // `ReminderPermission.unsupported` rather than delaying or failing startup.
    unawaited(
      ref
          .read(notificationServiceProvider)
          .ensureInitialized(reminderL10nForDevice()),
    );
    // AppLifecycleListener (AUTH-11 / D-54) forwards background/foreground
    // transitions to the SessionGuard: a long background re-locks the app
    // (biometric overlay) or counts toward the idle timeout; a resume restarts
    // the countdown. onStateChange covers paused/resumed across platforms.
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        // Read the controller lazily — it is keepAlive, so this never recreates
        // it; it just forwards the event if it has been built.
        final guard = ref.read(sessionGuardControllerProvider.notifier);
        switch (state) {
          case AppLifecycleState.paused:
            guard.onAppPaused();
          case AppLifecycleState.resumed:
            guard.onAppResumed();
            // DC-2: reconcile a stale perm_version claim on every foreground
            // (AUTHZ-07). If an admin approved this account while it was
            // backgrounded, the refreshed JWT flips status→active and the
            // GoRouter redirect routes the user out of /awaiting-approval.
            ref.read(permVersionRefresherProvider.notifier).run();
          case AppLifecycleState.inactive:
          case AppLifecycleState.hidden:
          case AppLifecycleState.detached:
            break;
        }
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // ThemeMode from Riverpod — defaults to ThemeMode.system (D-07). Now
    // persisted (DF-15, plan 03-09) so a Light/Dark choice survives a cold
    // restart; the provider is async (reads SharedPreferences) — while it
    // resolves we render system (the OS preference) so the app never flashes.
    // Generated provider name: themeModeProvider (Riverpod v3 codegen strips
    // "Notifier" suffix from ThemeModeNotifier → themeModeProvider).
    final themeMode = ref.watch(themeModeProvider).maybeWhen(
          data: (m) => m,
          orElse: () => ThemeMode.system,
        );

    // Active theme VARIANT (D-57/DF-15), orthogonal to light/dark. The provider
    // is async (reads SharedPreferences); while it resolves we render the locked
    // default (Sky Clinical) so the app never shows an unthemed frame.
    final ThemeVariant variant = ref.watch(themeVariantProvider).maybeWhen(
          data: (v) => v,
          orElse: () => ThemeVariant.wumiHealth,
        );

    // GoRouter singleton from Riverpod (Plan 04 / app_router.dart).
    final router = ref.watch(appRouterProvider);

    // Eagerly initialize the OutboxReplayService so the connectivity listener
    // starts before the home screen is shown (D-16 / SC#5).
    // keepAlive: true on the provider keeps it alive for the entire app lifecycle.
    ref.watch(outboxReplayServiceProvider);

    // Eagerly initialize the session guard (AUTH-11 / D-54) so the idle timer +
    // lock-on-resume policy is armed for the whole session. keepAlive keeps it.
    ref.watch(sessionGuardControllerProvider);

    // Whether the biometric lock overlay should cover the app (AUTH-11 / D-52).
    final isLocked = ref.watch(
      biometricProvider.select((s) => s.value?.isLocked ?? false),
    );

    return MaterialApp.router(
      title: 'Wumi Health',
      debugShowCheckedModeBanner: false,
      // ── Theme ──────────────────────────────────────────────────────────────
      theme: AppTheme.forVariant(variant, brightness: Brightness.light),
      darkTheme: AppTheme.forVariant(variant, brightness: Brightness.dark),
      themeMode: themeMode, // NOT hardcoded — comes from ThemeModeNotifier
      // ── Routing ────────────────────────────────────────────────────────────
      routerConfig: router,
      // ── Biometric lock overlay (AUTH-11 / D-52) ────────────────────────────
      // Hosted ABOVE the router via the MaterialApp builder so it covers ANY
      // route (the lock is orthogonal to navigation, not a GoRouter screen). When
      // engaged, the lock screen is stacked on top of (and absorbs input from)
      // whatever the router is showing. A root pointer Listener resets the idle
      // countdown on any interaction (D-54).
      builder: (context, child) {
        final content = Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) =>
              ref.read(sessionGuardControllerProvider.notifier).resetTimer(),
          child: child ?? const SizedBox.shrink(),
        );
        if (!isLocked) return content;
        return Stack(
          children: [
            content,
            const Positioned.fill(child: BiometricLockScreen()),
          ],
        );
      },
      // ── Localization (FND-08 / D-22) ───────────────────────────────────────
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      // D-22 reserves Urdu as a target locale, but a locale may only be
      // ADVERTISED here once it is BACKED by generated localizations. Listing
      // `ur` while `AppLocalizations` supports only `en` made Flutter resolve a
      // locale its own delegate then refuses (`isSupported` is
      // `['en'].contains(...)`), leaving `AppLocalizations.of(context)` null —
      // a null-assert crash at all 504 `AppLocalizations.of(context)!` sites on
      // any Urdu device. Re-add `Locale('ur')` in the SAME change that adds
      // `app_ur.arb`, never before. (DF-130)
      supportedLocales: kAppSupportedLocales,
    );
  }
}

/// The locales the app advertises. Urdu is held back (decision 2026-12-07):
/// `app_ur.arb` covers only the Wave 13 strings, and an Urdu device would see
/// those screens in Urdu and every older screen in English. Drop the filter
/// once the whole app is translated and reviewed.
final List<Locale> kAppSupportedLocales = [
  for (final locale in AppLocalizations.supportedLocales)
    if (locale.languageCode != 'ur') locale,
];
