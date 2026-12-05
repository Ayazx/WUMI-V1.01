import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:wumi_health/core/theme/app_color_tokens.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/core/theme/app_theme_extension.dart';
import 'package:wumi_health/core/widgets/priority_chip.dart';
import 'package:wumi_health/core/widgets/status_pill.dart';
import 'package:wumi_health/features/appointments/domain/appointment_status.dart';
import 'package:wumi_health/features/clinician/orders/domain/service_order.dart'
    show OrderPriority;
import 'package:wumi_health/l10n/app_localizations.dart';

/// D7-34 / DF-90 guard for the ONE shared priority-chip kit.
///
/// Three things this file is here to catch:
///
/// 1. **The consolidation is faithful.** [PriorityChip] must render exactly the
///    `(fg, lightTint, icon, label)` the seven deleted private copies rendered,
///    for every [OrderPriority].
/// 2. **No status is colour-only** (WCAG 1.4.1 / DESIGN-SYSTEM §2.6) — every
///    appointment status and marker carries an icon AND a label, and no two
///    statuses sharing a hue share a glyph or a label.
/// 3. **The appointment hues are AA against the ACTUALLY PAINTED background**,
///    measured per theme × mode — not asserted, and not the production wash
///    formula compared against a copy of itself (the W-14 / M-025 smell).
void main() {
  // WCAG 2.x relative luminance + contrast ratio (sRGB, channels 0-1).
  double relativeLuminance(Color c) {
    double lin(double ch) => ch <= 0.03928
        ? ch / 12.92
        : math.pow((ch + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
  }

  double contrast(Color a, Color b) {
    final la = relativeLuminance(a);
    final lb = relativeLuminance(b);
    final hi = math.max(la, lb);
    final lo = math.min(la, lb);
    return (hi + 0.05) / (lo + 0.05);
  }

  Widget host(
    Widget child, {
    ThemeVariant variant = ThemeVariant.skyClinical,
    Brightness brightness = Brightness.light,
  }) =>
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en'), Locale('ur')],
        // A bare Theme (not MaterialApp.theme) applies instantly - no
        // AnimatedTheme transition, so the painted background read back below is
        // the final resolved one.
        home: Theme(
          data: AppTheme.forVariant(variant, brightness: brightness),
          child: Scaffold(body: Center(child: child)),
        ),
      );

  BoxDecoration pillDecoration(WidgetTester tester, String label) {
    final container = tester.widget<Container>(
      find
          .ancestor(of: find.text(label), matching: find.byType(Container))
          .first,
    );
    return container.decoration! as BoxDecoration;
  }

  group('PriorityChip - the 7-copy consolidation renders every OrderPriority',
      () {
    // The exact tuples the deleted copies used (07-PATTERNS.md canonical body).
    final expected =
        <OrderPriority, ({String label, IconData icon, Color Function(WumiColors) fg, Color Function(WumiColors) tint})>{
      OrderPriority.routine: (
        label: 'Routine',
        icon: Symbols.schedule,
        fg: (c) => c.pending,
        tint: (c) => c.pendingBg,
      ),
      OrderPriority.urgent: (
        label: 'Urgent',
        icon: Symbols.priority_high,
        fg: (c) => c.labAbnormal,
        tint: (c) => c.labAbnormalBg,
      ),
      OrderPriority.stat: (
        label: 'STAT',
        icon: Symbols.error,
        fg: (c) => c.labCritical,
        tint: (c) => c.labCriticalBg,
      ),
    };

    for (final entry in expected.entries) {
      testWidgets('${entry.key.name} -> ${entry.value.label} + its glyph + tokens',
          (tester) async {
        await tester.pumpWidget(host(PriorityChip(priority: entry.key)));
        final colors =
            WumiColors.fromVariant(ThemeVariant.skyClinical, Brightness.light);

        expect(find.text(entry.value.label), findsOneWidget);
        final pill = tester.widget<StatusPill>(find.byType(StatusPill));
        expect(pill.icon, entry.value.icon);
        expect(pill.fg, entry.value.fg(colors));
        expect(pill.lightTint, entry.value.tint(colors));
      });
    }
  });

  group('AppointmentStatusChip - all 7 D7-17 statuses, never colour-only', () {
    const expectedLabels = <AppointmentStatus, String>{
      AppointmentStatus.booked: 'Booked',
      AppointmentStatus.arrived: 'Arrived',
      AppointmentStatus.fulfilled: 'Completed',
      AppointmentStatus.cancelled: 'Cancelled',
      AppointmentStatus.noshow: 'No-show',
      AppointmentStatus.pending: 'Awaiting confirmation',
      AppointmentStatus.waitlist: 'Waitlisted',
    };

    test('the enum covers exactly the D7-17 set (no drift)', () {
      expect(AppointmentStatus.values.map((s) => s.wireValue).toList(), [
        'booked',
        'arrived',
        'fulfilled',
        'cancelled',
        'noshow',
        'pending',
        'waitlist',
      ]);
      expect(expectedLabels.length, AppointmentStatus.values.length);
    });

    for (final status in AppointmentStatus.values) {
      testWidgets('${status.name} renders its icon AND its label', (tester) async {
        await tester.pumpWidget(host(AppointmentStatusChip(status: status)));
        final pill = tester.widget<StatusPill>(find.byType(StatusPill));
        expect(pill.icon, isNotNull,
            reason: '${status.name} must carry a glyph - colour alone fails '
                'WCAG 1.4.1 (DESIGN-SYSTEM 2.6)');
        expect(pill.label, expectedLabels[status]);
        expect(find.text(expectedLabels[status]!), findsOneWidget);
      });
    }

    testWidgets('statuses that SHARE a hue are told apart by glyph and label',
        (tester) async {
      final seen = <Color, List<(IconData, String)>>{};
      for (final status in AppointmentStatus.values) {
        await tester.pumpWidget(host(AppointmentStatusChip(status: status)));
        final pill = tester.widget<StatusPill>(find.byType(StatusPill));
        seen.putIfAbsent(pill.fg, () => []).add((pill.icon!, pill.label));
      }
      // The slate trio (cancelled / pending / waitlist) deliberately shares a
      // hue - so its glyphs and labels must all be distinct.
      for (final group in seen.values) {
        expect(group.map((e) => e.$1).toSet().length, group.length,
            reason: 'two statuses share BOTH a hue and a glyph');
        expect(group.map((e) => e.$2).toSet().length, group.length,
            reason: 'two statuses share BOTH a hue and a label');
      }
      expect(seen.values.any((g) => g.length > 1), isTrue,
          reason: 'the slate trio is expected to share a hue - if nothing '
              'shares one, this guard has stopped guarding');
    });

    testWidgets('a marker renders BESIDE the status, never instead of it',
        (tester) async {
      await tester.pumpWidget(host(const AppointmentStatusChip(
        status: AppointmentStatus.booked,
        marker: AppointmentMarker.overbooked,
      )));
      expect(find.text('Booked'), findsOneWidget);
      expect(find.text('Overbooked'), findsOneWidget);
      expect(find.byType(StatusPill), findsNWidgets(2));
    });
  });

  group('AppointmentMarkerChip - registers, glyphs and value interpolation', () {
    testWidgets('pill-register markers are StatusPills with a glyph + label',
        (tester) async {
      for (final marker in AppointmentMarker.values
          .where((m) => m.register == AppointmentMarkerRegister.pill)) {
        await tester.pumpWidget(host(AppointmentMarkerChip(marker: marker)));
        final pill = tester.widget<StatusPill>(find.byType(StatusPill));
        expect(pill.icon, isNotNull);
        expect(pill.label, isNotEmpty);
      }
    });

    testWidgets(
        'inline-register markers are NOT tinted pills (textSecondary on '
        'accentSoft is sub-AA in light - see AppointmentMarker.register)',
        (tester) async {
      for (final marker in AppointmentMarker.values
          .where((m) => m.register == AppointmentMarkerRegister.inline)) {
        await tester.pumpWidget(
          host(AppointmentMarkerChip(marker: marker, value: 'Ayesha')),
        );
        expect(find.byType(StatusPill), findsNothing,
            reason: '${marker.name} must not render as a tinted StatusPill');
        expect(find.byIcon(Symbols.family_restroom).evaluate().length +
            find.byIcon(Symbols.event_repeat).evaluate().length, 1);
      }
    });

    testWidgets('a value-taking marker interpolates it', (tester) async {
      await tester.pumpWidget(host(const AppointmentMarkerChip(
        marker: AppointmentMarker.forDependent,
        value: 'Ayesha',
      )));
      expect(find.text('For Ayesha'), findsOneWidget);
    });

    testWidgets('without a value it renders a TRUE generic label, never a '
        'broken "For " / "Moved to " fragment', (tester) async {
      // A null value is legitimate: a masked row must not disclose a
      // dependent's name, and a caller with no read on the linked appointment
      // has no previous time. Each generic label is a true statement.
      const generics = <AppointmentMarker, String>{
        AppointmentMarker.forDependent: 'For a dependent',
        AppointmentMarker.movedFrom: 'Moved from an earlier time',
        AppointmentMarker.movedTo: 'Moved to a new time',
      };
      for (final entry in generics.entries) {
        await tester.pumpWidget(host(AppointmentMarkerChip(marker: entry.key)));
        expect(tester.takeException(), isNull,
            reason: '${entry.key.name} with no value must render, not throw');
        expect(find.text(entry.value), findsOneWidget);
        // The failure this guards against: an interpolated string rendered
        // with an empty argument.
        expect(find.textContaining(RegExp(r'(For|Moved (from|to))\s*$')),
            findsNothing);
      }
    });

    test('takesValue and register agree with the UI-SPEC marker table', () {
      expect(
        AppointmentMarker.values.where((m) => m.takesValue).toSet(),
        {
          AppointmentMarker.forDependent,
          AppointmentMarker.movedFrom,
          AppointmentMarker.movedTo,
        },
      );
      expect(
        AppointmentMarker.values
            .where((m) => m.register == AppointmentMarkerRegister.pill)
            .toSet(),
        {AppointmentMarker.overbooked, AppointmentMarker.hoursChanged},
      );
    });
  });

  group('AppointmentStatus.fromWire', () {
    test('round-trips every status', () {
      for (final s in AppointmentStatus.values) {
        expect(AppointmentStatus.fromWire(s.wireValue), s);
      }
    });

    test('THROWS on a value outside D7-17 rather than guessing', () {
      // These three are permitted by the table CHECK but are not product
      // statuses - a silent fallback would render a plausible WRONG status.
      for (final unused in ['proposed', 'entered-in-error', 'checked-in', '']) {
        expect(() => AppointmentStatus.fromWire(unused), throwsArgumentError,
            reason: '"$unused" must not silently become a real status');
        expect(AppointmentStatus.tryFromWire(unused), isNull);
      }
    });
  });

  group('appointment status hues are AA on the PAINTED background '
      '(4 themes x light+dark, MEASURED)', () {
    testWidgets('every status pill measures >= 4.5:1', (tester) async {
      final worst = <String, double>{};
      for (final variant in ThemeVariant.values) {
        for (final brightness in Brightness.values) {
          for (final status in AppointmentStatus.values) {
            await tester.pumpWidget(host(
              AppointmentStatusChip(status: status),
              variant: variant,
              brightness: brightness,
            ));
            final pill = tester.widget<StatusPill>(find.byType(StatusPill));
            final painted = pillDecoration(tester, pill.label).color!;
            final ratio = contrast(pill.fg, painted);
            final key = '${variant.name}/${brightness.name}';
            worst[key] = math.min(worst[key] ?? 99, ratio);
            expect(
              ratio,
              greaterThanOrEqualTo(4.5),
              reason: '$key ${status.name}: fg ${pill.fg} on painted $painted '
                  '= ${ratio.toStringAsFixed(2)}:1',
            );
          }
        }
      }
      // All palette and brightness combinations were measured - a 0-item pass is an UNRUN check
      // (incident M-025).
      expect(worst.length, ThemeVariant.values.length * Brightness.values.length);
    });
  });
}
