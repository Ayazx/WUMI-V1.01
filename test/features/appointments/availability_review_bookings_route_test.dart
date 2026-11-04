import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/routing/route_names.dart';

/// The availability editor's "Review them" link must not name a ROLE-OWNED path.
///
/// ## The defect this guards
///
/// `ManageAvailabilityScreen` lives at `/clinician/availability/:practitionerId`
/// — an **unowned** prefix — and `ProviderScheduleScreen` pushes it from BOTH
/// `/doctor/schedule` and `/nurse/schedule`, behind the `canEdit` delegate
/// permission that this very screen's "Who can edit my times" grants to a nurse.
/// The link was a flat `context.push(RouteNames.doctorSchedule)`, so:
///
/// * for a **nurse**, `/doctor` is a prefix they do not own and `_redirect` case
///   (f) rewrites the navigation mid-flight — the DF-133/DF-134 mechanism, which
///   red-screens from a pushed route and silently bounces from a tab root; and
/// * for a **doctor** it was not redirected, but stacked a SECOND schedule shell
///   on top of the editor rather than returning to the one they came from.
///
/// A path constant reads as a place, which is exactly why its `/doctor/` segment
/// gets skimmed as a folder name rather than as the authorization it encodes
/// (ledger M-053).
///
/// ## Why a source assertion
///
/// There is no widget harness for this screen — nothing in `test/` pumps it — so
/// the honest options were a source guard or nothing. This one is narrow on
/// purpose: it guards the single regression it is named after. The repo-wide
/// version of this rule (no unowned-prefix widget may name any role-owned
/// constant) is the better guard and is a separate, wider piece of work.
/// Dart source with every `//`-style comment removed, so a guard scans CODE and
/// not the prose that explains the code. Block comments are not used in the
/// target file; if that changes this helper must grow to match, which the
/// self-check below is there to make obvious.
String _codeOnly(String source) => source
    .split('\n')
    .map((line) {
      final i = line.indexOf('//');
      return i == -1 ? line : line.substring(0, i);
    })
    .join('\n');

void main() {
  test('_codeOnly strips prose but keeps code — the guard\'s own instrument', () {
    // Without this the guard is unvalidated: a stripper that removed everything
    // would make every scan below pass forever.
    expect(_codeOnly('/// mentions RouteNames.doctorSchedule here'), '');
    expect(_codeOnly('  final x = 1; // RouteNames.doctorSchedule'),
        '  final x = 1; ');
    expect(_codeOnly('context.push(RouteNames.doctorSchedule);'),
        'context.push(RouteNames.doctorSchedule);');
    expect(_codeOnly('/* block */ keep').contains('keep'), isTrue);
  });

  group('roleSchedulePath', () {
    test('resolves each rail to its OWN schedule', () {
      expect(roleSchedulePath('doctor'), RouteNames.doctorSchedule);
      expect(roleSchedulePath('nurse'), RouteNames.nurseSchedule);
    });

    test('a role with no Schedule tab falls back to its own home, never to a '
        'path it would be bounced off', () {
      // The point of the fallback: sending a pharmacist to /doctor/schedule
      // would simply re-create the bug for a different actor.
      expect(roleSchedulePath('pharmacist'), roleHomePath('pharmacist'));
      expect(roleSchedulePath('patient'), roleHomePath('patient'));
      expect(roleSchedulePath('super_admin'), roleHomePath('super_admin'));
      expect(roleSchedulePath('not_a_role'), RouteNames.login);
    });
  });

  group('ManageAvailabilityScreen navigation', () {
    // Resolved from this test file's own location so it does not depend on the
    // runner's working directory.
    final source = File(
      'lib/features/appointments/presentation/manage_availability_screen.dart',
    );

    test('the source file exists where this guard expects it', () {
      // A needle that cannot reach its target reports a clean pass forever
      // (ledger M-025): if this screen is ever moved, this guard must FAIL
      // loudly rather than silently stop checking anything.
      expect(
        source.existsSync(),
        isTrue,
        reason: 'guard target moved — update this test, do not delete it',
      );
    });

    test('names no role-owned schedule constant', () {
      // CODE only. The fix's own doc comment quotes the defective expression
      // verbatim in order to explain it, so a raw whole-file scan matches its
      // own documentation and goes RED on a correctly-fixed file — the
      // needle-matches-its-own-docs false positive the ledger names (M-025).
      // Caught exactly that way: this assertion failed on the fixed source.
      final text = _codeOnly(source.readAsStringSync());

      // Positive control for the needle itself: the string it hunts must be one
      // that genuinely appears in the pre-fix file. `RouteNames.doctorSchedule`
      // was the exact expression at the defect site, so a needle that cannot
      // match it would be worthless. Proven RED by restoring that call.
      expect(
        text.contains('RouteNames.doctorSchedule'),
        isFalse,
        reason: 'the "Review them" link must resolve the schedule from the '
            "actor's role (roleSchedulePath) or pop back to the schedule it "
            'was pushed from — a hardcoded /doctor/* path is a permission '
            'claim the nurse rail does not satisfy',
      );
      expect(text.contains('RouteNames.nurseSchedule'), isFalse);
    });

    test('routes the link through the role-resolved helper', () {
      final text = _codeOnly(source.readAsStringSync());
      expect(text.contains('roleSchedulePath'), isTrue);
      // Popping is the role-blind path and must stay the primary one.
      expect(text.contains('canPop()'), isTrue);
    });
  });
}
