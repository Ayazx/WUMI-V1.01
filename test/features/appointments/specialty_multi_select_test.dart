import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/core/widgets/specialty_multi_select.dart';
import 'package:wumi_health/features/appointments/data/specialty_repository.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 07-09 — the SHARED specialty picker (D7-10 / D7-40), used by BOTH the
// doctor path of the registration screen and the admin approve-with-role card.
//
// What these cases actually pin, and why each one can go RED:
//   • ALIAS SEARCH. "child specialist" shares no substring with "Pediatrics",
//     so a match cannot be a coincidence — it can only come from the seeded
//     aliases. This is the D7-40 claim ("Appendix III is a training list;
//     patients type what they say") reduced to something mechanical.
//   • THE PRIMARY INVARIANT. The picker must never hand the server a primary
//     that is not in the selection: `api_set_practitioner_specialties` refuses
//     that with `primary_not_in_set`, and a client that could produce it would
//     surface as an opaque failure at approval time. Both limbs are covered —
//     the FIRST pick becomes primary, and REMOVING the primary promotes another
//     rather than leaving a dangling one.
//   • THE BOOKABILITY MARKER. A basic-science subject is holdable but not
//     bookable, and the row says so instead of silently hiding it from a doctor
//     who really holds it.
//
// The catalogue provider is overridden with a fixture, so no live Supabase call
// is made. The fixture MIRRORS real seeded rows (codes and aliases as `…0118`
// derives and seeds them) rather than inventing convenient ones.

/// Three real catalogue rows: two bookable clinical subjects and one
/// basic-science subject, with the aliases `…0118` section (4b) actually seeds.
final _catalog = <Specialty>[
  const Specialty(
    code: 'pediatrics',
    display: 'Pediatrics',
    aliases: ['child specialist', 'children doctor', 'baby doctor', 'kids doctor'],
    isBookable: true,
  ),
  const Specialty(
    code: 'otorhinolaryngology-ent',
    display: 'Otorhinolaryngology (ENT)',
    aliases: ['ent', 'ent specialist', 'ear nose throat'],
    isBookable: true,
  ),
  const Specialty(
    code: 'anatomy',
    display: 'Anatomy',
    aliases: [],
    isBookable: false,
  ),
];

void main() {
  /// Drives the picker as a caller would: state lives outside, the widget only
  /// emits (codes, primary) — which is exactly the contract under test.
  Widget buildHarness({
    required List<String> initial,
    String? initialPrimary,
    required void Function(List<String>, String?) onChanged,
  }) {
    var codes = initial;
    var primary = initialPrimary;
    return ProviderScope(
      overrides: [
        specialtyCatalogProvider.overrideWith((ref) async => _catalog),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en'), Locale('ur')],
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: SingleChildScrollView(
              child: SpecialtyMultiSelect(
                selected: codes,
                primaryCode: primary,
                onChanged: (c, p) {
                  onChanged(c, p);
                  setState(() {
                    codes = c;
                    primary = p;
                  });
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  group('SpecialtyMultiSelect (Plan 07-09, D7-10/D7-40)', () {
    testWidgets(
        'finds a specialty by its patient-facing ALIAS, not just its regulated '
        'name, and shows the matched alias as the "also called" sub-line',
        (tester) async {
      await tester.pumpWidget(
        buildHarness(initial: const [], onChanged: (_, __) {}),
      );
      await tester.pumpAndSettle();

      // "child specialist" is not a substring of "Pediatrics" — only the seeded
      // alias can produce this match.
      await tester.enterText(find.byType(TextField), 'child specialist');
      await tester.pumpAndSettle();

      expect(find.text('Pediatrics'), findsOneWidget);
      expect(find.text('also called child specialist'), findsOneWidget);
      // …and the non-matching rows are gone, so this is a filter, not a no-op.
      expect(find.text('Otorhinolaryngology (ENT)'), findsNothing);
      expect(find.text('Anatomy'), findsNothing);
    });

    testWidgets('the FIRST selection becomes the primary specialty',
        (tester) async {
      List<String>? emittedCodes;
      String? emittedPrimary;
      await tester.pumpWidget(buildHarness(
        initial: const [],
        onChanged: (c, p) {
          emittedCodes = c;
          emittedPrimary = p;
        },
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Otorhinolaryngology (ENT)'));
      await tester.pumpAndSettle();

      expect(emittedCodes, ['otorhinolaryngology-ent']);
      expect(emittedPrimary, 'otorhinolaryngology-ent');
    });

    testWidgets(
        'removing the primary PROMOTES another selection instead of leaving a '
        'dangling primary the server would refuse (primary_not_in_set)',
        (tester) async {
      List<String>? emittedCodes;
      String? emittedPrimary;
      await tester.pumpWidget(buildHarness(
        initial: const ['pediatrics', 'otorhinolaryngology-ent'],
        initialPrimary: 'pediatrics',
        onChanged: (c, p) {
          emittedCodes = c;
          emittedPrimary = p;
        },
      ));
      await tester.pumpAndSettle();

      // Deselect the primary through the catalogue row.
      await tester.tap(find.text('Pediatrics'));
      await tester.pumpAndSettle();

      expect(emittedCodes, ['otorhinolaryngology-ent']);
      expect(
        emittedPrimary,
        'otorhinolaryngology-ent',
        reason: 'the primary must always be INSIDE the selection — otherwise '
            'api_set_practitioner_specialties refuses the whole submission',
      );
    });

    testWidgets(
        'deselecting the LAST specialty clears the primary rather than keeping '
        'a stale one', (tester) async {
      List<String>? emittedCodes;
      String? emittedPrimary = 'unset';
      await tester.pumpWidget(buildHarness(
        initial: const ['anatomy'],
        initialPrimary: 'anatomy',
        onChanged: (c, p) {
          emittedCodes = c;
          emittedPrimary = p;
        },
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Anatomy'));
      await tester.pumpAndSettle();

      expect(emittedCodes, isEmpty);
      expect(emittedPrimary, isNull);
    });

    testWidgets(
        'a basic-science subject is OFFERED but marked "Not bookable" — a '
        'doctor may hold it even though no patient can book it',
        (tester) async {
      await tester.pumpWidget(
        buildHarness(initial: const [], onChanged: (_, __) {}),
      );
      await tester.pumpAndSettle();

      // All three catalogue rows are listed…
      expect(find.text('Anatomy'), findsOneWidget);
      expect(find.text('Pediatrics'), findsOneWidget);
      expect(find.text('Otorhinolaryngology (ENT)'), findsOneWidget);
      // …and EXACTLY ONE of them carries the marker — the basic-science one.
      // A marker on every row (or on none) would fail here.
      expect(find.text('Not bookable'), findsOneWidget);
    });

    testWidgets('surfaces the validation message it is given', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specialtyCatalogProvider.overrideWith((ref) async => _catalog),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: const [Locale('en'), Locale('ur')],
            home: Scaffold(
              body: SingleChildScrollView(
                child: SpecialtyMultiSelect(
                  selected: const [],
                  primaryCode: null,
                  errorText: 'Choose at least one specialty.',
                  onChanged: (_, __) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Choose at least one specialty.'), findsOneWidget);
    });
  });
}
