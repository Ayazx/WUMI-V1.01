import 'package:shared_preferences/shared_preferences.dart';

/// Thin wrapper over [SharedPreferences] for **non-secret UX preferences**.
///
/// PURPOSE & BOUNDARY (D-54/D-55/D-57): these are user-experience toggles, NOT
/// secrets. They MUST NOT go into `flutter_secure_storage` (Keystore/Keychain):
/// - Keystore-backed storage is unavailable on biometric-required devices
///   *before first unlock* (Review M-1), so a theme/UX pref read at startup
///   could fail or block.
/// - Auth tokens, the AES column-cipher key, and any PHI/drafts live in
///   `flutter_secure_storage` and are purged on logout (D-40); those never
///   touch this store.
///
/// Stored here: theme variant, session mode, biometric toggle, vault toggle,
/// idle-timeout minutes. Nothing read/written here is sensitive personal data.
///
/// Usage:
/// ```dart
/// final prefs = await WumiPrefs.load();
/// final variant = prefs.getString(WumiPrefs.kThemeVariant);
/// await prefs.setString(WumiPrefs.kThemeVariant, ThemeVariant.skyClinical.name);
/// ```
class WumiPrefs {
  WumiPrefs._(this._prefs);

  final SharedPreferences _prefs;

  // ── Keys (non-secret UX prefs only) ──────────────────────────────────
  /// Active [ThemeVariant] name (D-57 / DF-15). Default: skyClinical.
  static const String kThemeVariant = 'wumi_theme_variant';

  /// Active [ThemeMode] name — 'light' | 'dark' | 'system' (D-07 / DF-15,
  /// plan 03-09). Default: system (respects the OS preference). Persisted so a
  /// Light/Dark choice from the Appearance picker survives a cold restart,
  /// mirroring [kThemeVariant]. A non-secret UX preference — SharedPreferences,
  /// never secure storage (Review M-1: Keystore unavailable pre-unlock).
  static const String kThemeMode = 'wumi_theme_mode';

  /// Session mode — persistent vs lock-on-close (D-54).
  static const String kSessionMode = 'wumi_session_mode';

  /// Biometric-unlock enabled toggle (D-52).
  static const String kBiometricEnabled = 'wumi_biometric_enabled';

  /// "In-vault" feature toggle / vault availability (D-53).
  static const String kVaultEnabled = 'wumi_vault_enabled';

  /// Vault UNLOCK METHOD (D-53). The Vault lock can NEVER be disabled (PDPB
  /// sensitive-data duty); the user only chooses HOW they unlock it. Stored as a
  /// [VaultUnlockMethod] name ('biometric' | 'code'). Default: biometric.
  static const String kVaultUnlockMethod = 'wumi_vault_unlock_method';

  /// Idle-timeout in minutes before re-lock (D-54).
  static const String kIdleTimeoutMinutes = 'wumi_idle_timeout_minutes';

  /// Whether the patient dismissed the "complete your health profile" soft
  /// prompt (D2-21, Plan 05). The dismissal persists so the reusable
  /// [CompleteProfilePrompt] never re-nags on the next launch — a SOFT prompt,
  /// never a hard gate.
  static const String kIdentityPromptDismissed =
      'wumi_identity_prompt_dismissed';

  /// Whether the Android 13+ `POST_NOTIFICATIONS` prompt has been shown at
  /// least once (D7-39b, plan 07-15).
  ///
  /// The platform cannot answer "has this user been asked?" — it reports a
  /// never-prompted device and a refused one identically, as "notifications are
  /// not enabled". Those two need different copy and a different button ("Allow
  /// notifications" vs "Open settings", because after a refusal the app can no
  /// longer re-prompt), so the fact that we asked is remembered here. Written
  /// whether the patient allowed or refused: "we asked" is the fact, and the
  /// refusal is exactly the case that must not read as "not yet asked".
  ///
  /// A non-secret UX fact — SharedPreferences, never secure storage.
  static const String kNotificationsRequested = 'wumi_notifications_requested';

  /// Whether the patient has dismissed the reminders-off hint on the
  /// Appointments tab (UI-SPEC surface 1 / §16 — the hint is ONE-TIME, so a
  /// patient who has read it and chosen not to act is not nagged on every
  /// visit). Distinct from [kNotificationsRequested], which records that the OS
  /// was asked; this records that the PATIENT was told.
  ///
  /// A non-secret UX fact — SharedPreferences, never secure storage.
  static const String kRemindersOffHintDismissed =
      'wumi_reminders_off_hint_dismissed';

  /// The patient's chosen medical-timeline layout (D3-04/05, Plan 03-03). Stored
  /// as a [TimelineLayout] name ('unifiedReverseChron' | 'groupedByVisit' |
  /// 'sectionedByType'). Default: groupedByVisit (UI-SPEC §2). A non-secret UX
  /// preference — SharedPreferences, never secure storage.
  static const String kTimelineLayout = 'wumi_timeline_layout';

  /// Loads the shared backing store. Call once and reuse the instance.
  static Future<WumiPrefs> load() async {
    final prefs = await SharedPreferences.getInstance();
    return WumiPrefs._(prefs);
  }

  // ── String ───────────────────────────────────────────────────────────
  /// Reads a string, or `null` if absent.
  String? getString(String key) => _prefs.getString(key);

  /// Writes a string. Returns whether the write succeeded.
  Future<bool> setString(String key, String value) =>
      _prefs.setString(key, value);

  // ── Bool ─────────────────────────────────────────────────────────────
  /// Reads a bool, returning [defaultValue] if absent.
  bool getBool(String key, {bool defaultValue = false}) =>
      _prefs.getBool(key) ?? defaultValue;

  /// Writes a bool. Returns whether the write succeeded.
  Future<bool> setBool(String key, bool value) => _prefs.setBool(key, value);

  // ── Int ──────────────────────────────────────────────────────────────
  /// Reads an int, returning [defaultValue] if absent.
  int getInt(String key, {int defaultValue = 0}) =>
      _prefs.getInt(key) ?? defaultValue;

  /// Writes an int. Returns whether the write succeeded.
  Future<bool> setInt(String key, int value) => _prefs.setInt(key, value);
}
