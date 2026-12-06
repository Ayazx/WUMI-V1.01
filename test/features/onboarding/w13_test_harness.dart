import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:wumi_health/core/theme/app_color_tokens.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/l10n/app_localizations.dart';
import 'package:wumi_health/features/onboarding/data/w13_rpc.dart';

/// Records every RPC and answers from [handlers] (fn → params → result, or throw).
class FakeRpc {
  FakeRpc(this.handlers);

  final Map<String, Object? Function(Map<String, dynamic> params)> handlers;
  final List<(String, Map<String, dynamic>)> calls = [];

  Future<dynamic> call(String fn, Map<String, dynamic> params) async {
    calls.add((fn, params));
    final h = handlers[fn];
    if (h == null) throw W13Failure('unexpected_$fn');
    return h(params);
  }

  List<Map<String, dynamic>> paramsOf(String fn) => [for (final c in calls) if (c.$1 == fn) c.$2];
}

/// A router app with the real theme and localizations around [routes].
Widget w13App({
  required List<RouteBase> routes,
  required String initialLocation,
  required List overrides,
  Locale locale = const Locale('en'),
  Brightness brightness = Brightness.light,
  GoRouter? router,
  List<String>? fontFallback,
}) {
  final base = AppTheme.forVariant(ThemeVariant.wumiHealth, brightness: brightness);
  final r = router ?? GoRouter(initialLocation: initialLocation, routes: routes);
  return ProviderScope(
    overrides: [...overrides],
    child: MaterialApp.router(
      debugShowCheckedModeBanner: false,
      locale: locale,
      theme: fontFallback == null
          ? base
          : base.copyWith(
              textTheme: base.textTheme.apply(fontFamilyFallback: fontFallback),
              appBarTheme: base.appBarTheme.copyWith(
                titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(fontFamilyFallback: fontFallback),
              ),
            ),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: r,
    ),
  );
}
