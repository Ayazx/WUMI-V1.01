// ignore_for_file: avoid_print
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/core/theme/app_theme_extension.dart';
import 'package:wumi_health/core/widgets/status_pill.dart';
import 'package:wumi_health/features/pharmacist/domain/medication_safety.dart';
import 'package:wumi_health/features/pharmacist/widgets/interaction_safety_panel.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// ════════════════════════════════════════════════════════════════════════════
// Phase-6 Pharmacy Vertical — RX-02 TIERED INTERACTION-CHECK PANEL (plan 06-11).
// Greened from the 06-01 Wave-0 stub. Every case SEEDS the findings that trigger
// its branch (M-007 — a data-gated UI branch is unverified until the data that
// triggers it is present), and the AA case MEASURES a real luminance-contrast
// ratio against the RESOLVED surface (M-025 — never a formula-vs-copy lockstep).
//
// The gating contract (as amended by D6-41/D6-43/D6-44): Dispense is enabled ONLY
// when there is no Contraindicated finding AND every Major/unresolved has a
// recorded coded reason. Moderate RENDERS but NEVER gates and has no ack
// affordance; Minor is NEVER rendered. This MIRRORS the server's fail-CLOSED gate,
// which names "moderate"/"minor" zero times.
//
// ⚠ WHAT THIS CANNOT DO (M-010): a widget test mocks state and drives a bare
// Scaffold. It does NOT reproduce the GoRouter shell, the real keepAlive Ref
// lifecycle (M-012), or a real socket. The panel end-to-end stays MANUAL-ONLY on
// the Android emulator, both light AND dark — see the 06-11 SUMMARY on-device UAT
// checklist. A green suite over an untapped screen is an UNVERIFIED screen.
// ════════════════════════════════════════════════════════════════════════════

const _granted = SafetyCoverage(
  activeMedsInUnion: 3,
  recordAccess: 'granted',
  recordAccessBasis: 'pharmacy_safety_claim',
  allergyAccess: 'granted',
);

const _reduced = SafetyCoverage(
  activeMedsInUnion: 2,
  excludedHidden: 1,
  recordAccess: 'granted',
  recordAccessBasis: 'pharmacy_safety_claim',
  allergyAccess: 'granted',
);

const _denied = SafetyCoverage(
  activeMedsInUnion: 0,
  recordAccess: 'denied',
  recordAccessBasis: 'none',
  allergyAccess: 'denied',
);

const _contra = SafetyFinding(
  findingId: 'contra1',
  tier: SafetyTier.contraindicated,
  kind: 'ddi',
  a: 'Simvastatin',
  b: 'Clarithromycin',
  reason: 'Rhabdomyolysis risk.',
  action: 'Contact the prescriber to change the script.',
  source: 'MED-RT',
);

const _major = SafetyFinding(
  findingId: 'major1',
  tier: SafetyTier.major,
  kind: 'ddi',
  a: 'Ciprofloxacin',
  b: 'Warfarin',
  reason: 'Raises bleeding risk — INR may rise.',
  action: 'Confirm a recent INR before dispensing.',
  source: 'SPL',
);

const _moderate = SafetyFinding(
  findingId: 'mod1',
  tier: SafetyTier.moderate,
  kind: 'duplicate',
  a: 'Simvastatin',
  b: 'Atorvastatin',
  reason: 'Same class already active.',
  action: 'Confirm both are intended.',
  source: 'ATC',
);

const _minor = SafetyFinding(
  findingId: 'min1',
  tier: SafetyTier.minor,
  kind: 'ddi',
  a: 'MinorAlpha',
  b: 'MinorBeta',
  reason: 'A minor interaction.',
  action: 'No action needed.',
  source: 'x',
);

const _unresolved = SafetyFinding(
  findingId: 'unres1',
  tier: SafetyTier.major,
  kind: 'unresolved',
  a: 'Panadol Extra',
  b: null,
  reason: 'Could not match this product to a known ingredient.',
  action: 'Identify the active ingredient from the pack.',
  source: 'Computed',
);

MedicationSafetyResult _result(
  List<SafetyFinding> findings, {
  SafetyCoverage coverage = _granted,
}) =>
    MedicationSafetyResult(
      allClear: findings.isEmpty,
      checkedAllergies: 1,
      checkedActiveMeds: 3,
      coverage: coverage,
      findings: findings,
      resultDigest: 'digest',
    );

// ── The controlled test harness — holds the acks EXTERNALLY (as the keepAlive
//    dispense draft does), exposes canDispense + the stored code + a rebuild
//    counter, so a rebuild that must NOT lose a recorded reason can be forced. ──
class _Harness extends StatefulWidget {
  const _Harness({required this.state, this.advisory = false});
  final SafetyPanelState state;
  final bool advisory;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  Map<String, InteractionAck> _acks = {};
  int _rebuilds = 0;

  @override
  Widget build(BuildContext context) {
    final result = switch (widget.state) {
      SafetyLoaded(:final result) => result,
      _ => null,
    };
    final gate = canDispense(result, _acks);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('canDispense:$gate', key: const Key('gate')),
        Text('major-code:${_acks['major1']?.code ?? ''}',
            key: const Key('majorCode')),
        Text('major-note:${_acks['major1']?.note ?? ''}',
            key: const Key('majorNote')),
        Text('rebuilds:$_rebuilds', key: const Key('rebuilds')),
        ElevatedButton(
          key: const Key('forceRebuild'),
          onPressed: () => setState(() => _rebuilds++),
          child: const Text('force rebuild'),
        ),
        InteractionSafetyPanel(
          state: widget.state,
          acks: _acks,
          onRecordReason: (id, ack) =>
              setState(() => _acks = {..._acks, id: ack}),
          onRetry: () {},
          advisory: widget.advisory,
        ),
      ],
    );
  }
}

Widget _host(Widget child, {ThemeData? theme}) => MaterialApp(
      theme: theme ?? AppTheme.light,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: const [Locale('en'), Locale('ur')],
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

// Records a coded reason on the ONLY visible "Record a reason" affordance by
// opening the picker, choosing the first option, and saving.
Future<void> _recordFirstReason(WidgetTester tester) async {
  final btn = find.widgetWithText(OutlinedButton, 'Record a reason').first;
  await tester.ensureVisible(btn);
  await tester.pumpAndSettle();
  await tester.tap(btn);
  await tester.pumpAndSettle();
  // The first coded option in the picker.
  await tester.tap(find.byIcon(Symbols.radio_button_unchecked).first);
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(FilledButton, 'Save reason'));
  await tester.pumpAndSettle();
}

// Relative luminance per WCAG 2.1 (Color .r/.g/.b are doubles in [0,1]).
double _relativeLuminance(Color c) {
  double lin(double v) =>
      v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
}

double _contrast(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  group('RX-02 panel — CTA gating (D6-41/D6-43/D6-44)', () {
    testWidgets(
        'Contraindicated → CTA DISABLED (hard stop) + the hoist banner renders '
        'its inline reason; no override path on this surface', (tester) async {
      await tester.pumpWidget(_host(_Harness(
        state: SafetyLoaded(_result([_contra, _moderate])),
      )));
      await tester.pumpAndSettle();

      expect(find.text('canDispense:false'), findsOneWidget);
      // The hard-stop hoist + its inline reason.
      expect(find.text('Contraindicated — do not dispense'), findsOneWidget);
      expect(find.text('Simvastatin + Clarithromycin'), findsOneWidget);
      // A contraindicated finding offers NO reason affordance (no override in v1).
      // Only the Moderate is present, which also has none — so zero "Record a
      // reason" buttons exist.
      expect(find.widgetWithText(OutlinedButton, 'Record a reason'),
          findsNothing);
      // The gate reason is shown inline (never a silent no-op).
      expect(find.textContaining('blocked by a contraindication'), findsOneWidget);
    });

    testWidgets(
        'Major → CTA GATED until a CODED reason is recorded (picker, not a '
        'mandatory typed box); recording flips the gate + shows "Reason recorded"',
        (tester) async {
      await tester.pumpWidget(_host(_Harness(
        state: SafetyLoaded(_result([_major])),
      )));
      await tester.pumpAndSettle();

      expect(find.text('canDispense:false'), findsOneWidget);
      expect(find.text('Ciprofloxacin + Warfarin'), findsOneWidget);
      expect(
          find.widgetWithText(OutlinedButton, 'Record a reason'), findsOneWidget);

      await _recordFirstReason(tester);

      // Gate satisfied; a coded reason is stored keyed by finding_id (H8).
      expect(find.text('canDispense:true'), findsOneWidget);
      expect(find.text('major-code:prescriber_reviewed'), findsOneWidget);
      expect(find.text('Reason recorded'), findsOneWidget);
    });

    testWidgets(
        'Moderate ONLY → RENDERS as a warn card but does NOT gate (CTA enabled) '
        'and carries NO acknowledgement affordance (D6-43)', (tester) async {
      await tester.pumpWidget(_host(_Harness(
        state: SafetyLoaded(_result([_moderate])),
      )));
      await tester.pumpAndSettle();

      // Renders…
      expect(find.text('Moderate'), findsOneWidget);
      expect(find.text('Simvastatin + Atorvastatin'), findsOneWidget);
      // …never gates…
      expect(find.text('canDispense:true'), findsOneWidget);
      // …and has NO ack affordance at all.
      expect(find.widgetWithText(OutlinedButton, 'Record a reason'),
          findsNothing);
    });

    testWidgets(
        'Minor → NOT RENDERED at all, and a findings set of ONLY minor renders '
        'the ALL-CLEAR state (D6-41)', (tester) async {
      await tester.pumpWidget(_host(_Harness(
        state: SafetyLoaded(_result([_minor])),
      )));
      await tester.pumpAndSettle();

      // Absence, not presence: the minor pair never appears.
      expect(find.text('MinorAlpha + MinorBeta'), findsNothing);
      expect(find.text('Minor'), findsNothing);
      // The only-minor result renders all-clear and does not gate.
      expect(find.text('No interactions found'), findsOneWidget);
      expect(find.text('canDispense:true'), findsOneWidget);
    });

    testWidgets('unresolved (M4) → gates like Major (recorded-reason-required)',
        (tester) async {
      await tester.pumpWidget(_host(_Harness(
        state: SafetyLoaded(_result([_unresolved])),
      )));
      await tester.pumpAndSettle();

      expect(find.text('canDispense:false'), findsOneWidget);
      expect(find.text("Couldn't verify this product"), findsOneWidget);
      expect(
          find.widgetWithText(OutlinedButton, 'Record a reason'), findsOneWidget);

      await _recordFirstReason(tester);
      expect(find.text('canDispense:true'), findsOneWidget);
    });
  });

  group('RX-02 panel — states (all-clear / fail-closed / coverage)', () {
    testWidgets('All-clear → the "No interactions found" row + the honest subline',
        (tester) async {
      await tester.pumpWidget(_host(_Harness(
        state: SafetyLoaded(_result(const [])),
      )));
      await tester.pumpAndSettle();

      expect(find.text('No interactions found'), findsOneWidget);
      expect(
          find.text(
              'Checked allergies, active medicines, and duplicate therapy.'),
          findsOneWidget);
      expect(find.text('canDispense:true'), findsOneWidget);
    });

    testWidgets(
        'FAIL-CLOSED: the check could not run → CTA disabled + Retry (never a '
        'blind dispense)', (tester) async {
      await tester
          .pumpWidget(_host(const _Harness(state: SafetyFailed())));
      await tester.pumpAndSettle();

      expect(find.text('canDispense:false'), findsOneWidget);
      expect(find.text("Couldn't run the safety checks"), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Retry'), findsOneWidget);
    });

    testWidgets(
        'FAIL-CLOSED on a DENIED read-back (coverage.record_access = denied) → '
        'CTA disabled; mirrors the server safety_check_failed', (tester) async {
      await tester.pumpWidget(_host(_Harness(
        state: SafetyLoaded(_result(const [], coverage: _denied)),
      )));
      await tester.pumpAndSettle();

      expect(find.text('canDispense:false'), findsOneWidget);
      expect(find.textContaining("couldn't be read for the safety check"),
          findsOneWidget);
    });

    testWidgets(
        'D6-37 coverage warning RENDERS and does NOT gate — dispensing proceeds '
        'when only coverage is reduced', (tester) async {
      await tester.pumpWidget(_host(_Harness(
        state: SafetyLoaded(_result(const [], coverage: _reduced)),
      )));
      await tester.pumpAndSettle();

      expect(
          find.textContaining('records you have hidden may not be included'),
          findsOneWidget);
      // Reduced coverage NEVER blocks (D6-37).
      expect(find.text('canDispense:true'), findsOneWidget);
    });

    testWidgets('the D6-36 honesty note is always present', (tester) async {
      await tester.pumpWidget(_host(_Harness(
        state: SafetyLoaded(_result([_major])),
      )));
      await tester.pumpAndSettle();

      expect(
          find.textContaining('Checks cover your Wumi Health prescriptions'),
          findsOneWidget);
    });
  });

  group('RX-02 panel — never-lose-input (D6-18 / FND-07) + re-edit flush (M-024)',
      () {
    testWidgets(
        'a recorded coded reason SURVIVES a rebuild (never-lose-input); a RE-EDIT '
        'flushes the DIRTY value, not the first (M-024)', (tester) async {
      await tester.pumpWidget(_host(_Harness(
        state: SafetyLoaded(_result([_major])),
      )));
      await tester.pumpAndSettle();

      await _recordFirstReason(tester);
      expect(find.text('major-code:prescriber_reviewed'), findsOneWidget);
      expect(find.text('canDispense:true'), findsOneWidget);

      // Force a parent rebuild — the ack must NOT be lost (it is held outside the
      // panel, as the keepAlive draft holds it).
      await tester.tap(find.byKey(const Key('forceRebuild')));
      await tester.pumpAndSettle();
      expect(find.text('rebuilds:1'), findsOneWidget);
      expect(find.text('major-code:prescriber_reviewed'), findsOneWidget);
      expect(find.text('canDispense:true'), findsOneWidget);
      expect(find.text('Reason recorded'), findsOneWidget);

      // RE-EDIT after commit: open via "Change", pick a DIFFERENT option, save →
      // the DIRTY value is what persists (M-024 — never the first-committed one).
      final change = find.widgetWithText(TextButton, 'Change');
      await tester.ensureVisible(change);
      await tester.pumpAndSettle();
      await tester.tap(change);
      await tester.pumpAndSettle();
      // Choose the second option ("acted on guidance") — a distinct code.
      await tester.tap(find.byIcon(Symbols.radio_button_unchecked).first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save reason'));
      await tester.pumpAndSettle();

      expect(find.text('major-code:acted_on_guidance'), findsOneWidget);
      expect(find.text('canDispense:true'), findsOneWidget);
    });

    testWidgets(
        'an OPTIONAL note may accompany the coded reason but a note ALONE does '
        'not satisfy the gate (D6-44)', (tester) async {
      await tester.pumpWidget(_host(_Harness(
        state: SafetyLoaded(_result([_major])),
      )));
      await tester.pumpAndSettle();

      final recordBtn = find.widgetWithText(OutlinedButton, 'Record a reason');
      await tester.ensureVisible(recordBtn);
      await tester.pumpAndSettle();
      await tester.tap(recordBtn);
      await tester.pumpAndSettle();

      // Type a note but pick NO coded option → Save is disabled (a note alone
      // never satisfies the gate).
      await tester.enterText(find.byType(TextField), 'Discussed with Dr Khan');
      await tester.pumpAndSettle();
      final saveBtn = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Save reason'));
      expect(saveBtn.onPressed, isNull);

      // Now pick a code → Save enables; both are stored.
      await tester.tap(find.byIcon(Symbols.radio_button_unchecked).first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save reason'));
      await tester.pumpAndSettle();

      expect(find.text('major-code:prescriber_reviewed'), findsOneWidget);
      expect(find.text('major-note:Discussed with Dr Khan'), findsOneWidget);
      expect(find.text('canDispense:true'), findsOneWidget);
    });
  });

  group('RX-02 panel — measured WCAG-AA contrast (M-025, light AND dark)', () {
    // MEASURE a real luminance-contrast ratio of the tier-pill foreground against
    // the RESOLVED statusTintBg surface (the production wash) — NEVER a formula
    // asserted against a copy of itself. Lower any pill contrast and this goes red.
    for (final entry in const [
      ('light', false),
      ('dark', true),
    ]) {
      testWidgets('tier pills clear AA 4.5:1 in ${entry.$1} mode',
          (tester) async {
        late Color critFg, critBg, modFg, modBg;
        await tester.pumpWidget(MaterialApp(
          theme: entry.$2 ? AppTheme.dark : AppTheme.light,
          home: Builder(builder: (context) {
            final c = context.wumiColors;
            critFg = c.labCritical;
            critBg = statusTintBg(context,
                fg: c.labCritical, lightTint: c.labCriticalBg);
            modFg = c.labAbnormal;
            modBg = statusTintBg(context,
                fg: c.labAbnormal, lightTint: c.labAbnormalBg);
            return const SizedBox();
          }),
        ));

        final crit = _contrast(critFg, critBg);
        final mod = _contrast(modFg, modBg);
        print('${entry.$1}: contraindicated/major pill '
            '${crit.toStringAsFixed(2)}:1 · moderate pill '
            '${mod.toStringAsFixed(2)}:1');

        expect(crit, greaterThanOrEqualTo(4.5),
            reason: 'contraindicated/major pill must be ≥ 4.5:1 in ${entry.$1}');
        expect(mod, greaterThanOrEqualTo(4.5),
            reason: 'moderate pill must be ≥ 4.5:1 in ${entry.$1}');
      });
    }
  });

  // ── The D6-09 prescribe-time ADVISORY variant (plan 06-12) — the SAME panel, read
  //    to the doctor; it renders findings but NEVER gates (the hard dispense gate is
  //    the pharmacist's fail-CLOSED server boundary). Proves the additive `advisory`
  //    flag does not regress the dispense variant (covered by the groups above).
  group('RX-02 panel — advisory (prescribe-time, 06-12) never shows a gate note', () {
    testWidgets(
        'advisory + Contraindicated: the finding + hoist RENDER, but the inline '
        '"Dispensing is blocked" gate note is SUPPRESSED (not a dispense gate)',
        (tester) async {
      await tester.pumpWidget(_host(_Harness(
        state: SafetyLoaded(_result([_contra, _major])),
        advisory: true,
      )));
      await tester.pumpAndSettle();

      // The findings still render (the doctor SEES the interaction) …
      expect(find.text('Contraindicated — do not dispense'), findsOneWidget);
      expect(find.text('Simvastatin + Clarithromycin'), findsOneWidget);
      expect(find.text('Ciprofloxacin + Warfarin'), findsOneWidget);
      // … and the Major still offers its reason affordance (persists the D6-46 override) …
      expect(
          find.widgetWithText(OutlinedButton, 'Record a reason'), findsOneWidget);
      // … but NO dispense gate note is shown (advisory: it does not block anything).
      expect(find.textContaining('blocked by a contraindication'), findsNothing);
      expect(find.textContaining('record a reason on'), findsNothing);
    });

    testWidgets(
        'advisory + fail-closed: the copy is NEUTRAL ("you can still prescribe"), '
        'never the dispense "paused" copy', (tester) async {
      await tester.pumpWidget(_host(const _Harness(
        state: SafetyFailed(),
        advisory: true,
      )));
      await tester.pumpAndSettle();

      expect(find.textContaining('You can still prescribe'), findsOneWidget);
      expect(find.textContaining('Dispensing is paused'), findsNothing);
    });
  });
}
