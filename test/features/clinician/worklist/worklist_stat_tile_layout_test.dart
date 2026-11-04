// ════════════════════════════════════════════════════════════════════════════
// WORKLIST STAT ROW — layout, at the REAL device box, in BOTH modes (07-UAT F5)
// ════════════════════════════════════════════════════════════════════════════
// Written for 07-UAT **F5**: "dark-only 16 px overflow on the doctor Home
// 'Draft encounters' stat tile — red `BOTTOM OVERFLOWED BY 16 PIXELS` obscuring
// the word 'Draft', stable across re-captures, absent in light".
//
// M-010's lesson is the reason this file exists at all: the DEFAULT test surface
// is 800x600 at textScale 1.0, which is wider and smaller-typed than any handset,
// so a layout overflow under a real parent is invisible to an ordinary widget
// test (five overflowing `StatusPill`s once sat on one screen behind 24 green
// tests). Every case here therefore runs under a real handset viewport with the
// worklist's OWN parent — a `ListView` with `EdgeInsetsDirectional.all(md)` —
// which is what fixes the tile width at `(W - 2*md - 2*sm) / 3`.
//
// WHAT THIS PROVED, and it is a NEGATIVE: across 320-420 dp, textScale 1.0-2.0,
// light AND dark, `ShellStatRow` does NOT overflow — not even when the label
// wraps, which under the `FlutterTest` font (fixed 1em advance) it always does.
// `ShellStatRow`'s `IntrinsicHeight` + `CrossAxisAlignment.stretch` measures the
// wrapped label at exactly the width the tile is later laid out at, so the tight
// height it hands each tile is never short. F5 was therefore NOT reproduced here
// and NOT fixed here; this file is the regression pin for the invariant, and the
// evidence that the cause lies outside this row.
//
// The POSITIVE CONTROL below is not decoration: without it "no overflow" 48
// times over would be a needle that might simply be blind (M-025).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/core/theme/app_theme_extension.dart';
import 'package:wumi_health/core/widgets/status_pill.dart';
import 'package:wumi_health/features/shell/widgets/shell_widgets.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// A real handset viewport. 1080x2400 at 2.625 is the emulator the founder's
  /// UAT runs on => 411.43 x 914.29 logical.
  void device(WidgetTester tester, double logicalWidth) {
    tester.view.physicalSize = Size(logicalWidth * 2.625, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  /// The worklist's own three tiles, with the REAL localized labels — the copy
  /// is half the geometry, so a hardcoded string here would test nothing.
  Widget statRow(BuildContext ctx) {
    final l10n = AppLocalizations.of(ctx)!;
    return ShellStatRow(
      tiles: [
        ShellStatTile(label: l10n.worklistStatTodayPatients, value: '0'),
        ShellStatTile(label: l10n.worklistStatOpenOrders, value: '3'),
        ShellStatTile(label: l10n.worklistStatDrafts, value: '1'),
      ],
    );
  }

  /// The row under the worklist's REAL parent: `ListView(padding: all(md))`.
  /// [clampHeight] is for the positive control only — and it clamps a SINGLE
  /// tile, not the row, so exactly ONE `RenderFlex` reports. (The test binding
  /// parks one pending exception and fails the test outright on the second, so
  /// a control that overflows all three tiles is undrainable.)
  Widget host(ThemeData theme, {double scale = 1.0, double? clampHeight}) =>
      MaterialApp(
        theme: theme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en')],
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              body: Builder(
                builder: (ctx) => ListView(
                  padding: EdgeInsetsDirectional.all(ctx.wumiDimens.md),
                  children: [
                    if (clampHeight == null)
                      statRow(ctx)
                    else
                      SizedBox(
                        height: clampHeight,
                        child: ShellStatTile(
                          label: AppLocalizations.of(ctx)!.worklistStatDrafts,
                          value: '1',
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  /// Drains every pending framework error and returns them.
  List<Object> drain(WidgetTester tester) {
    final out = <Object>[];
    for (Object? e = tester.takeException(); e != null; e = tester
        .takeException()) {
      out.add(e);
    }
    return out;
  }

  // ── The needle's own positive control (M-025) ───────────────────────────────
  testWidgets('POSITIVE CONTROL — a clamped stat row IS reported overflowing', (
    tester,
  ) async {
    device(tester, 411.4285714285714);
    await tester.pumpWidget(host(AppTheme.dark, clampHeight: 40));
    await tester.pump();

    final errors = drain(tester);
    expect(
      errors,
      isNotEmpty,
      reason:
          'the sweep below reports "no overflow" 48 times; if this control '
          'cannot see an overflow, that zero is a blind needle, not a pass',
    );
    expect(errors.first.toString(), contains('overflowed'));
  });

  // ── The ONE dark-conditional geometry in lib/, measured ───────────────────
  // F5 is a DARK-ONLY report, so "what is different in dark?" is the whole
  // question. Grepping lib/ for `Brightness.dark` / `isDark` / `brightness ==`
  // (excluding the token layer, which is colour-only) leaves exactly one branch
  // that changes SIZE: `statusTintBorder` in `status_pill.dart:38`, which adds a
  // `Border.all()` — default width 1.0 — in dark and returns null in light. A
  // `BoxDecoration` border is added around the child, so every `StatusPill` (and
  // every `PriorityChip`, which delegates to it) is 2 dp taller and 2 dp wider in
  // dark. The doctor Home renders one such pill labelled literally "Draft", in
  // the Needs-attention strip.
  //
  // This is pinned because it is the only dark-only geometric difference the
  // screen has — and pinned with the NUMBER so nobody has to re-derive it. It is
  // 2 dp, not 16, so it does NOT explain F5 on its own; it is the first suspect
  // for the device-side repro, not the diagnosis.
  testWidgets('dark adds exactly 2dp to a StatusPill (statusTintBorder)', (
    tester,
  ) async {
    Future<Size> pill(ThemeData theme) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: StatusPill(
                  label: 'Draft',
                  fg: ctx.wumiColors.labAbnormal,
                  lightTint: ctx.wumiColors.labAbnormalBg,
                  icon: Icons.edit_note,
                ),
              ),
            ),
          ),
        ),
      );
      // pumpAndSettle, NOT pump: `MaterialApp` wraps its child in an
      // `AnimatedTheme` (kThemeAnimationDuration, 200 ms), so one frame after
      // swapping the ThemeData `Theme.of(context)` is still the PREVIOUS
      // brightness and the pill measures light-sized in both passes. The first
      // draft of this test asserted +2 dp from reading `statusTintBorder` and
      // measured 0.0 — the inference was right, the frame was wrong.
      await tester.pumpAndSettle();
      return tester.getSize(find.byType(StatusPill));
    }

    device(tester, 411.4285714285714);
    final light = await pill(AppTheme.light);
    final dark = await pill(AppTheme.dark);

    expect(drain(tester), isEmpty);
    // `Border.all()` is width 1.0 with the default inside stroke-align, and a
    // `BoxDecoration`'s border dimensions are ADDED to the Container's own
    // padding — 1 dp per side, so +2 dp per axis.
    expect(dark.height - light.height, 2.0);
    expect(dark.width - light.width, 2.0);
  });

  // ── The invariant: the stat row never overflows on a real handset ──────────
  // Widths span the small-Android floor (320) through the founder's emulator
  // (411.43) to a large handset (420). Scales span the stock Android "Font size"
  // ladder up to the WCAG 1.4.4 200 % bar.
  const widths = <double>[320, 360, 375, 393, 411.4285714285714, 420];
  const scales = <double>[1.0, 1.3, 1.6, 2.0];

  for (final width in widths) {
    for (final scale in scales) {
      for (final mode in const <String>['light', 'dark']) {
        testWidgets(
          'stat row does not overflow — $mode, ${width}dp, textScale $scale',
          (tester) async {
            device(tester, width);
            await tester.pumpWidget(
              host(
                mode == 'light' ? AppTheme.light : AppTheme.dark,
                scale: scale,
              ),
            );
            await tester.pump();

            expect(
              drain(tester),
              isEmpty,
              reason: '$mode / ${width}dp / textScale $scale',
            );
          },
        );
      }
    }
  }
}
