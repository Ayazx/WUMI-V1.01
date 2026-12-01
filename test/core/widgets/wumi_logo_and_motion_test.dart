import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/motion/wumi_motion.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/core/widgets/wumi_logo.dart';

String _resolvedAssetName(ImageProvider provider) {
  if (provider is ResizeImage) {
    return (provider.imageProvider as AssetImage).assetName;
  }
  return (provider as AssetImage).assetName;
}

void main() {
  group('WumiLogo variants', () {
    testWidgets('default WumiLogo uses primary lockup asset', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: Center(child: WumiLogo())),
        ),
      );

      final img = tester.widget<Image>(find.byType(Image));
      expect(
        _resolvedAssetName(img.image),
        'assets/brand/wumi-health-primary.png',
      );
    });

    testWidgets('WumiLogo.mark uses official wumi-mark.png asset',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: Center(child: WumiLogo.mark(height: 32))),
        ),
      );

      final img = tester.widget<Image>(find.byType(Image));
      expect(_resolvedAssetName(img.image), 'assets/brand/wumi-mark.png');
      expect(img.height, 32);
    });

    testWidgets('WumiLogo corporate uses corporate lockup asset',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: Center(
              child: WumiLogo(variant: WumiLogoVariant.corporate),
            ),
          ),
        ),
      );

      final img = tester.widget<Image>(find.byType(Image));
      expect(
        _resolvedAssetName(img.image),
        'assets/brand/wumi-health-corporate.png',
      );
    });
  });

  group('WumiMotion & WumiAnimatedEntrance', () {
    test('exposes canonical curve and semantic durations', () {
      expect(WumiMotion.outExpo, const Cubic(0.22, 1.0, 0.36, 1.0));
      expect(WumiMotion.fast, const Duration(milliseconds: 160));
      expect(WumiMotion.normal, const Duration(milliseconds: 260));
      expect(WumiMotion.chart, const Duration(milliseconds: 500));
    });

    testWidgets('renders static child immediately when disableAnimations is true',
        (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(
              body: WumiAnimatedEntrance(
                child: Text('Static immediately'),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Static immediately'), findsOneWidget);
      expect(find.byType(Opacity), findsNothing);
    });

    testWidgets('animates cleanly when animations are enabled', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: WumiAnimatedEntrance(
              child: Text('Animated child'),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('Animated child'), findsOneWidget);
    });
  });
}
