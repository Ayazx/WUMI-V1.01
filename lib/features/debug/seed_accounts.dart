// Real Supabase-backed dev/test accounts (Plan 01-06). These are seeded by
// supabase/seed.sql — run `supabase db reset` to (re)create them in the LOCAL
// stack. One account per coarse role (ENGINEERING.md §9 testing backdoor).
//
// Only the debug route lists these local fixture identities.

/// Descriptor for a single pre-seeded test account (ENGINEERING.md §9 / D-18).
class SeedAccount {
  const SeedAccount({
    required this.role,
    required this.email,
    required this.note,
  });

  /// Human-readable role label (e.g. "Patient", "Doctor").
  final String role;

  /// The dev/test login email for this role (backed by supabase/seed.sql).
  final String email;

  /// Reminder shown in the debug menu.
  final String note;
}

/// Static registry of all pre-seeded test accounts.
///
/// One account per coarse role from ENGINEERING.md §9 (9 roles).
///
/// Import rule: ONLY import this file from behind a kDebugMode guard.
class SeedAccounts {
  SeedAccounts._();

  static const String _note =
      'Backed by supabase/seed.sql — run supabase db reset to seed.';

  /// All pre-seeded test accounts (9 roles, @wumihealth.dev).
  static const List<SeedAccount> all = [
    SeedAccount(
      role: 'Patient',
      email: 'patient@wumihealth.dev',
      note: _note,
    ),
    SeedAccount(
      role: 'Doctor',
      email: 'doctor@wumihealth.dev',
      note: _note,
    ),
    SeedAccount(
      role: 'Nurse',
      email: 'nurse@wumihealth.dev',
      note: _note,
    ),
    SeedAccount(
      role: 'Lab Technician',
      email: 'lab.tech@wumihealth.dev',
      note: _note,
    ),
    SeedAccount(
      role: 'Lab Admin',
      email: 'lab.admin@wumihealth.dev',
      note: _note,
    ),
    SeedAccount(
      role: 'Pharmacist',
      email: 'pharmacist@wumihealth.dev',
      note: _note,
    ),
    SeedAccount(
      role: 'Clinic Admin',
      email: 'clinic.admin@wumihealth.dev',
      note: _note,
    ),
    SeedAccount(
      role: 'Hospital Admin',
      email: 'hospital.admin@wumihealth.dev',
      note: _note,
    ),
    SeedAccount(
      role: 'Super Admin',
      email: 'superadmin@wumihealth.dev',
      note: _note,
    ),
  ];
}
