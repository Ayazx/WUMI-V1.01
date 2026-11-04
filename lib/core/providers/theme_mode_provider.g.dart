// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'theme_mode_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Riverpod provider that manages the app's [ThemeMode] (light/dark/system).
///
/// Defaults to [ThemeMode.system] so the app respects the OS preference out of
/// the box (D-07 — prior build defect: hardcoded [ThemeMode.light] in
/// sehatnaama/lib/app.dart:20). The choice is now **persisted** (D-07/DF-15,
/// plan 03-09) via [WumiPrefs.kThemeMode] (SharedPreferences — NOT
/// `flutter_secure_storage`: a non-secret UX preference, and Keystore is
/// unavailable pre-unlock on biometric-required devices, Review M-1), so a
/// Light/Dark choice from the Appearance picker survives a cold restart —
/// mirroring [ThemeVariantNotifier].
///
/// `build()` is async (reads SharedPreferences); `keepAlive: true` keeps the
/// loaded preference for the whole app lifecycle. [MaterialApp.themeMode] is
/// wired to the resolved value in `WumiHealthApp` (unwrapped via `maybeWhen`,
/// falling back to [ThemeMode.system] while it resolves — mirroring the variant).
///
/// This is **orthogonal** to [ThemeVariantNotifier] (which selects WHICH of the
/// three palettes is active). Light/dark and variant are independent axes
/// (DESIGN-SYSTEM §2.0/§2.7).
///
/// Generated provider alias: `themeModeProvider` (the "Notifier" suffix is
/// stripped, matching `themeVariantProvider`).
///
/// Decisions: D-07, DF-15.

@ProviderFor(ThemeModeNotifier)
final themeModeProvider = ThemeModeNotifierProvider._();

/// Riverpod provider that manages the app's [ThemeMode] (light/dark/system).
///
/// Defaults to [ThemeMode.system] so the app respects the OS preference out of
/// the box (D-07 — prior build defect: hardcoded [ThemeMode.light] in
/// sehatnaama/lib/app.dart:20). The choice is now **persisted** (D-07/DF-15,
/// plan 03-09) via [WumiPrefs.kThemeMode] (SharedPreferences — NOT
/// `flutter_secure_storage`: a non-secret UX preference, and Keystore is
/// unavailable pre-unlock on biometric-required devices, Review M-1), so a
/// Light/Dark choice from the Appearance picker survives a cold restart —
/// mirroring [ThemeVariantNotifier].
///
/// `build()` is async (reads SharedPreferences); `keepAlive: true` keeps the
/// loaded preference for the whole app lifecycle. [MaterialApp.themeMode] is
/// wired to the resolved value in `WumiHealthApp` (unwrapped via `maybeWhen`,
/// falling back to [ThemeMode.system] while it resolves — mirroring the variant).
///
/// This is **orthogonal** to [ThemeVariantNotifier] (which selects WHICH of the
/// three palettes is active). Light/dark and variant are independent axes
/// (DESIGN-SYSTEM §2.0/§2.7).
///
/// Generated provider alias: `themeModeProvider` (the "Notifier" suffix is
/// stripped, matching `themeVariantProvider`).
///
/// Decisions: D-07, DF-15.
final class ThemeModeNotifierProvider
    extends $AsyncNotifierProvider<ThemeModeNotifier, ThemeMode> {
  /// Riverpod provider that manages the app's [ThemeMode] (light/dark/system).
  ///
  /// Defaults to [ThemeMode.system] so the app respects the OS preference out of
  /// the box (D-07 — prior build defect: hardcoded [ThemeMode.light] in
  /// sehatnaama/lib/app.dart:20). The choice is now **persisted** (D-07/DF-15,
  /// plan 03-09) via [WumiPrefs.kThemeMode] (SharedPreferences — NOT
  /// `flutter_secure_storage`: a non-secret UX preference, and Keystore is
  /// unavailable pre-unlock on biometric-required devices, Review M-1), so a
  /// Light/Dark choice from the Appearance picker survives a cold restart —
  /// mirroring [ThemeVariantNotifier].
  ///
  /// `build()` is async (reads SharedPreferences); `keepAlive: true` keeps the
  /// loaded preference for the whole app lifecycle. [MaterialApp.themeMode] is
  /// wired to the resolved value in `WumiHealthApp` (unwrapped via `maybeWhen`,
  /// falling back to [ThemeMode.system] while it resolves — mirroring the variant).
  ///
  /// This is **orthogonal** to [ThemeVariantNotifier] (which selects WHICH of the
  /// three palettes is active). Light/dark and variant are independent axes
  /// (DESIGN-SYSTEM §2.0/§2.7).
  ///
  /// Generated provider alias: `themeModeProvider` (the "Notifier" suffix is
  /// stripped, matching `themeVariantProvider`).
  ///
  /// Decisions: D-07, DF-15.
  ThemeModeNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'themeModeProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$themeModeNotifierHash();

  @$internal
  @override
  ThemeModeNotifier create() => ThemeModeNotifier();
}

String _$themeModeNotifierHash() => r'86dd33c68a24c40ae03c606154eb27d87ba1d0e9';

/// Riverpod provider that manages the app's [ThemeMode] (light/dark/system).
///
/// Defaults to [ThemeMode.system] so the app respects the OS preference out of
/// the box (D-07 — prior build defect: hardcoded [ThemeMode.light] in
/// sehatnaama/lib/app.dart:20). The choice is now **persisted** (D-07/DF-15,
/// plan 03-09) via [WumiPrefs.kThemeMode] (SharedPreferences — NOT
/// `flutter_secure_storage`: a non-secret UX preference, and Keystore is
/// unavailable pre-unlock on biometric-required devices, Review M-1), so a
/// Light/Dark choice from the Appearance picker survives a cold restart —
/// mirroring [ThemeVariantNotifier].
///
/// `build()` is async (reads SharedPreferences); `keepAlive: true` keeps the
/// loaded preference for the whole app lifecycle. [MaterialApp.themeMode] is
/// wired to the resolved value in `WumiHealthApp` (unwrapped via `maybeWhen`,
/// falling back to [ThemeMode.system] while it resolves — mirroring the variant).
///
/// This is **orthogonal** to [ThemeVariantNotifier] (which selects WHICH of the
/// three palettes is active). Light/dark and variant are independent axes
/// (DESIGN-SYSTEM §2.0/§2.7).
///
/// Generated provider alias: `themeModeProvider` (the "Notifier" suffix is
/// stripped, matching `themeVariantProvider`).
///
/// Decisions: D-07, DF-15.

abstract class _$ThemeModeNotifier extends $AsyncNotifier<ThemeMode> {
  FutureOr<ThemeMode> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<ThemeMode>, ThemeMode>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<ThemeMode>, ThemeMode>,
              AsyncValue<ThemeMode>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}

/// Riverpod provider that selects the active [ThemeVariant] (D-57 / DF-15).
///
/// Persists the choice in [WumiPrefs] (SharedPreferences) — NOT
/// `flutter_secure_storage`: the theme variant is a non-secret UX preference,
/// and Keystore is unavailable pre-unlock on biometric-required devices
/// (Review M-1). On `build()` it reads the stored variant name; if absent or
/// unrecognized it falls back to [ThemeVariant.skyClinical] (the locked
/// default). [setVariant] writes the new value through, then updates state so
/// the app recolors immediately and survives a cold restart.
///
/// `keepAlive: true` keeps the loaded preference for the whole app lifecycle.
///
/// Generated provider alias: `themeVariantProvider` (the "Notifier" suffix is
/// stripped, matching `themeModeProvider`). The active variant drives
/// `MaterialApp.theme`/`darkTheme` via `AppTheme.forVariant` in `WumiHealthApp`.
///
/// Decisions: D-57, DF-15.

@ProviderFor(ThemeVariantNotifier)
final themeVariantProvider = ThemeVariantNotifierProvider._();

/// Riverpod provider that selects the active [ThemeVariant] (D-57 / DF-15).
///
/// Persists the choice in [WumiPrefs] (SharedPreferences) — NOT
/// `flutter_secure_storage`: the theme variant is a non-secret UX preference,
/// and Keystore is unavailable pre-unlock on biometric-required devices
/// (Review M-1). On `build()` it reads the stored variant name; if absent or
/// unrecognized it falls back to [ThemeVariant.skyClinical] (the locked
/// default). [setVariant] writes the new value through, then updates state so
/// the app recolors immediately and survives a cold restart.
///
/// `keepAlive: true` keeps the loaded preference for the whole app lifecycle.
///
/// Generated provider alias: `themeVariantProvider` (the "Notifier" suffix is
/// stripped, matching `themeModeProvider`). The active variant drives
/// `MaterialApp.theme`/`darkTheme` via `AppTheme.forVariant` in `WumiHealthApp`.
///
/// Decisions: D-57, DF-15.
final class ThemeVariantNotifierProvider
    extends $AsyncNotifierProvider<ThemeVariantNotifier, ThemeVariant> {
  /// Riverpod provider that selects the active [ThemeVariant] (D-57 / DF-15).
  ///
  /// Persists the choice in [WumiPrefs] (SharedPreferences) — NOT
  /// `flutter_secure_storage`: the theme variant is a non-secret UX preference,
  /// and Keystore is unavailable pre-unlock on biometric-required devices
  /// (Review M-1). On `build()` it reads the stored variant name; if absent or
  /// unrecognized it falls back to [ThemeVariant.skyClinical] (the locked
  /// default). [setVariant] writes the new value through, then updates state so
  /// the app recolors immediately and survives a cold restart.
  ///
  /// `keepAlive: true` keeps the loaded preference for the whole app lifecycle.
  ///
  /// Generated provider alias: `themeVariantProvider` (the "Notifier" suffix is
  /// stripped, matching `themeModeProvider`). The active variant drives
  /// `MaterialApp.theme`/`darkTheme` via `AppTheme.forVariant` in `WumiHealthApp`.
  ///
  /// Decisions: D-57, DF-15.
  ThemeVariantNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'themeVariantProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$themeVariantNotifierHash();

  @$internal
  @override
  ThemeVariantNotifier create() => ThemeVariantNotifier();
}

String _$themeVariantNotifierHash() =>
    r'45e20887c0daa1cdd0f0b95d8f7bd978c41071a7';

/// Riverpod provider that selects the active [ThemeVariant] (D-57 / DF-15).
///
/// Persists the choice in [WumiPrefs] (SharedPreferences) — NOT
/// `flutter_secure_storage`: the theme variant is a non-secret UX preference,
/// and Keystore is unavailable pre-unlock on biometric-required devices
/// (Review M-1). On `build()` it reads the stored variant name; if absent or
/// unrecognized it falls back to [ThemeVariant.skyClinical] (the locked
/// default). [setVariant] writes the new value through, then updates state so
/// the app recolors immediately and survives a cold restart.
///
/// `keepAlive: true` keeps the loaded preference for the whole app lifecycle.
///
/// Generated provider alias: `themeVariantProvider` (the "Notifier" suffix is
/// stripped, matching `themeModeProvider`). The active variant drives
/// `MaterialApp.theme`/`darkTheme` via `AppTheme.forVariant` in `WumiHealthApp`.
///
/// Decisions: D-57, DF-15.

abstract class _$ThemeVariantNotifier extends $AsyncNotifier<ThemeVariant> {
  FutureOr<ThemeVariant> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<ThemeVariant>, ThemeVariant>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<ThemeVariant>, ThemeVariant>,
              AsyncValue<ThemeVariant>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
