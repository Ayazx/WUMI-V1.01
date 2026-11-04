// Real Supabase-backed dev/test accounts (Plan 01-06). These are seeded by
// supabase/seed.sql — run `supabase db reset` to (re)create them in the LOCAL
// stack. One account per coarse role (ENGINEERING.md §9 testing backdoor).
//
// SECURITY NOTE (T-00-15, T-00-17 / D-18):
// This file is ONLY imported from debug_menu_screen.dart, which is itself ONLY
// reachable through a kDebugMode-gated route in app_router.dart. AOT tree-shaking
// removes this file's contents from release APKs entirely. The credentials here
// are LOCAL-DEV-ONLY fixtures (the seed header says "DEVELOPMENT SEED ONLY. Never
// run against production."), never real production secrets — so they may live in
// source for the debug backdoor without violating the "no hardcoded secrets" rule
// (ENGINEERING.md §11, which targets PRODUCTION Supabase keys/URLs).

/// Descriptor for a single pre-seeded test account (ENGINEERING.md §9 / D-18).
class SeedAccount {
  const SeedAccount({
    required this.role,
    required this.email,
    required this.password,
    required this.note,
  });

  /// Human-readable role label (e.g. "Patient", "Doctor").
  final String role;

  /// The dev/test login email for this role (backed by supabase/seed.sql).
  final String email;

  /// The shared dev/test password for every seeded account.
  final String password;

  /// Reminder shown in the debug menu.
  final String note;
}

/// Static registry of all pre-seeded test accounts.
///
/// One account per coarse role from ENGINEERING.md §9 (9 roles). All share the dev
/// password [kSeedPassword]. Backed by `supabase/seed.sql`.
///
/// Import rule: ONLY import this file from behind a kDebugMode guard.
class SeedAccounts {
  SeedAccounts._();

  /// The shared dev/test password for every seeded account (LOCAL DEV ONLY).
  static const String kSeedPassword = 'Wumi@DevTest2026';

  static const String _note =
      'Backed by supabase/seed.sql — run supabase db reset to seed.';

  /// All pre-seeded test accounts (9 roles, @wumihealth.dev).
  static const List<SeedAccount> all = [
    SeedAccount(
      role: 'Patient',
      email: 'patient@wumihealth.dev',
      password: kSeedPassword,
      note: _note,
    ),
    SeedAccount(
      role: 'Doctor',
      email: 'doctor@wumihealth.dev',
      password: kSeedPassword,
      note: _note,
    ),
    SeedAccount(
      role: 'Nurse',
      email: 'nurse@wumihealth.dev',
      password: kSeedPassword,
      note: _note,
    ),
    SeedAccount(
      role: 'Lab Technician',
      email: 'lab.tech@wumihealth.dev',
      password: kSeedPassword,
      note: _note,
    ),
    SeedAccount(
      role: 'Lab Admin',
      email: 'lab.admin@wumihealth.dev',
      password: kSeedPassword,
      note: _note,
    ),
    SeedAccount(
      role: 'Pharmacist',
      email: 'pharmacist@wumihealth.dev',
      password: kSeedPassword,
      note: _note,
    ),
    SeedAccount(
      role: 'Clinic Admin',
      email: 'clinic.admin@wumihealth.dev',
      password: kSeedPassword,
      note: _note,
    ),
    SeedAccount(
      role: 'Hospital Admin',
      email: 'hospital.admin@wumihealth.dev',
      password: kSeedPassword,
      note: _note,
    ),
    SeedAccount(
      role: 'Super Admin',
      email: 'superadmin@wumihealth.dev',
      password: kSeedPassword,
      note: _note,
    ),
  ];
}
