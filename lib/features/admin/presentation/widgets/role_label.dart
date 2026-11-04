import '../../../../l10n/app_localizations.dart';

/// Maps a coarse role string (the 9-role model values) to its localized display
/// label. Used by the admin screens (UI-SPEC 7.1/7.2/7.3) so role chips/headers
/// render human-readable text from the ARB, never the raw snake_case value.
String roleLabel(AppLocalizations l10n, String role) => switch (role) {
      'patient' => l10n.roleLabPatient,
      'doctor' => l10n.roleLabDoctor,
      'nurse' => l10n.roleLabNurse,
      'lab_technician' => l10n.roleLabLabTechnician,
      'lab_admin' => l10n.roleLabLabAdmin,
      'pharmacist' => l10n.roleLabPharmacist,
      'clinic_admin' => l10n.roleLabClinicAdmin,
      'hospital_admin' => l10n.roleLabHospitalAdmin,
      'super_admin' => l10n.roleLabSuperAdmin,
      _ => role,
    };
