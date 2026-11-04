import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/supabase_provider.dart';
import '../data/pharmacy_prescription_repository.dart';

part 'pharmacy_prescription_provider.g.dart';

/// The injectable [PharmacyPrescriptionRepository]. keepAlive — the shared
/// convention, and the **keepAlive surface the prescription-detail Accept / Decline
/// / Put-on-hold route through** (never an autoDispose notifier method invoked from
/// a button/sheet — the DF-56/DF-63 disposed-`Ref` foot-gun, T-06-24). Mirrors
/// [pharmacyInboxRepositoryProvider] / [labOrderRepositoryProvider]. The detail open
/// is a request→response the screen drives imperatively (capturing handles before
/// awaits) rather than a stream, so no notifier is needed here — the pre-claim →
/// accept → audited-reveal sequence is stateful.
@Riverpod(keepAlive: true)
PharmacyPrescriptionRepository pharmacyPrescriptionRepository(Ref ref) =>
    PharmacyPrescriptionRepository(ref.watch(supabaseClientProvider));
