import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/prefs/wumi_prefs.dart';
import '../../auth/providers/auth_state_provider.dart';
import '../data/onboarding_repository.dart';
import '../data/w13_rpc.dart';

final onboardingRepositoryProvider = Provider<OnboardingRepository>(
  (ref) => OnboardingRepository(ref.watch(w13RpcCallerProvider)),
);

/// The signed-in patient's onboarding state, or null for anyone who is not an
/// active patient (staff never create an onboarding row). Keeps the last value
/// for the router's first-run check; screens call [OnboardingStateNotifier.set]
/// with each RPC's returned state so the UI never re-reads what it just got.
final onboardingStateProvider =
    AsyncNotifierProvider<OnboardingStateNotifier, OnboardingState?>(
  OnboardingStateNotifier.new,
);

class OnboardingStateNotifier extends AsyncNotifier<OnboardingState?> {
  @override
  Future<OnboardingState?> build() async {
    final user = ref.watch(authStateProvider.select((a) => a.value));
    if (user == null || user.role != 'patient' || user.status != 'active') return null;
    return ref.read(onboardingRepositoryProvider).getState();
  }

  void set(OnboardingState next) => state = AsyncData(next);

  Future<void> reload() async {
    state = await AsyncValue.guard(build);
  }
}

/// "Not now" on the welcome flow: stops the first-run redirect on this device
/// for 30 days (the web keeps the same choice in a 30-day cookie). The home
/// card stays as the way back in.
final welcomeLaterProvider = AsyncNotifierProvider<WelcomeLaterNotifier, bool>(
  WelcomeLaterNotifier.new,
);

class WelcomeLaterNotifier extends AsyncNotifier<bool> {
  static const String prefsKey = 'wumi_welcome_later_until';
  static const Duration window = Duration(days: 30);

  @override
  Future<bool> build() async {
    final prefs = await WumiPrefs.load();
    final until = DateTime.tryParse(prefs.getString(prefsKey) ?? '');
    return until != null && until.isAfter(DateTime.now());
  }

  Future<void> finishLater() async {
    final prefs = await WumiPrefs.load();
    await prefs.setString(prefsKey, DateTime.now().add(window).toIso8601String());
    state = const AsyncData(true);
  }
}

/// The first-run redirect target for the patient home, or null.
///
/// Fires only once both reads have landed, only for an unfinished branch, and
/// not after "Not now". A failed read (for example a server without migration
/// 261) never redirects: the patient keeps the old home and soft prompt.
String? firstRunRedirect(AsyncValue<OnboardingState?> state, AsyncValue<bool> later) {
  final s = state.value;
  final l = later.value;
  if (s == null || l == null || l || s.isDone || state.hasError) return null;
  final slug = s.slug;
  return slug == null ? null : '/patient/welcome/$slug';
}
