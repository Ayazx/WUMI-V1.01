import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/supabase_provider.dart';
import '../data/lab_order_repository.dart';

part 'lab_order_provider.g.dart';

/// The injectable [LabOrderRepository]. keepAlive — the shared convention, and the
/// **keepAlive surface the order-detail Accept / Reject / Put-on-hold route
/// through** (never an autoDispose notifier method invoked from a button/sheet — the
/// DF-56/DF-63 disposed-`Ref` foot-gun, T-05-16). Mirrors [labInboxRepositoryProvider]
/// / `worklistRepositoryProvider`. The order-detail open is a request→response the
/// screen drives imperatively (mirroring the clinician `_openRecord` bootstrap,
/// which captures handles before awaits) rather than a stream, so no notifier is
/// needed here — the pre-claim → accept → audited-reveal sequence is stateful.
@Riverpod(keepAlive: true)
LabOrderRepository labOrderRepository(Ref ref) =>
    LabOrderRepository(ref.watch(supabaseClientProvider));
