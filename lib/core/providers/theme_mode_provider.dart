import 'package:flutter/material.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../prefs/wumi_prefs.dart';
import '../theme/app_color_tokens.dart';

part 'theme_mode_provider.g.dart';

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
@Riverpod(keepAlive: true)
class ThemeModeNotifier extends _$ThemeModeNotifier {
  @override
  Future<ThemeMode> build() async {
    final prefs = await WumiPrefs.load();
    return _decode(prefs.getString(WumiPrefs.kThemeMode));
  }

  /// Persist [mode] (its enum name) then update state — live-applies + survives
  /// a cold restart (mirrors [ThemeVariantNotifier.setVariant]).
  Future<void> setMode(ThemeMode mode) async {
    final prefs = await WumiPrefs.load();
    await prefs.setString(WumiPrefs.kThemeMode, mode.name);
    state = AsyncData(mode);
  }

  /// Toggle between [ThemeMode.light] and [ThemeMode.dark], persisting the
  /// result. If the current state is [ThemeMode.system] (or still resolving),
  /// toggles to [ThemeMode.dark].
  Future<void> toggle() async {
    final current = state.value ?? ThemeMode.system;
    await setMode(current == ThemeMode.light ? ThemeMode.dark : ThemeMode.light);
  }

  /// Maps a stored enum name to a [ThemeMode]; defaults to system for
  /// null/unknown (forward-compatible if a value is ever renamed).
  static ThemeMode _decode(String? stored) {
    if (stored == null) return ThemeMode.system;
    for (final m in ThemeMode.values) {
      if (m.name == stored) return m;
    }
    return ThemeMode.system;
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
@Riverpod(keepAlive: true)
class ThemeVariantNotifier extends _$ThemeVariantNotifier {
  @override
  Future<ThemeVariant> build() async {
    final prefs = await WumiPrefs.load();
    return _decode(prefs.getString(WumiPrefs.kThemeVariant));
  }

  /// Persist [variant] (its enum name) then update state.
  Future<void> setVariant(ThemeVariant variant) async {
    final prefs = await WumiPrefs.load();
    await prefs.setString(WumiPrefs.kThemeVariant, variant.name);
    state = AsyncData(variant);
  }

  /// Maps a stored enum name to a [ThemeVariant]; defaults to skyClinical for
  /// null/unknown (forward-compatible if a value is ever removed/renamed).
  static ThemeVariant _decode(String? stored) {
    if (stored == null) return ThemeVariant.skyClinical;
    for (final v in ThemeVariant.values) {
      if (v.name == stored) return v;
    }
    return ThemeVariant.skyClinical;
  }
}
