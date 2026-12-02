import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/supabase_provider.dart';
import 'certificate_models.dart';
import 'certificate_repository.dart';

/// Query key for [patientCertificatesProvider].
typedef PatientCertificatesQuery = ({
  String patientId,
  String? facilityId,
});

/// Repository provider backed by the shared [supabaseClientProvider].
final certificateRepositoryProvider = Provider<CertificateRepository>((ref) {
  final supabase = ref.watch(supabaseClientProvider);
  return CertificateRepository(supabase);
});

/// Signed-in patient's Digital Medical Certificates wallet
/// (`api_list_patient_certificates(NULL, NULL)`).
final myCertificatesProvider =
    FutureProvider.autoDispose<List<MedicalCertificate>>((ref) async {
  final repo = ref.watch(certificateRepositoryProvider);
  return repo.listPatientCertificates();
});

/// Clinician-viewed medical certificates for a specific patient
/// (`api_list_patient_certificates(p_patient_id, p_facility_id)`).
final patientCertificatesProvider = FutureProvider.autoDispose
    .family<List<MedicalCertificate>, PatientCertificatesQuery>(
  (ref, query) async {
    final repo = ref.watch(certificateRepositoryProvider);
    return repo.listPatientCertificates(
      patientId: query.patientId,
      facilityId: query.facilityId,
    );
  },
);
