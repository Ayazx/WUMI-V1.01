/// Pure Dart clinical prescribing safety engine matching
/// `wumi-platform/apps/hospital-web/src/lib/prescription-safety.ts`.
///
/// Evaluates a draft medication against recorded patient allergies
/// (direct substance matches + 5 clinical cross-reactivity classes)
/// and active medications (duplicate generic therapy detection) with
/// zero external dependencies.
library;

/// Whether an allergy conflict matched directly or via class cross-reactivity.
enum AllergyMatchKind {
  direct,
  crossReactivity,
}

/// Recorded allergy conflict detected for a draft medication.
class AllergySafetyMatch {
  const AllergySafetyMatch({
    required this.kind,
    required this.recordedAllergy,
    this.drugClass,
    required this.matchedTerm,
  });

  final AllergyMatchKind kind;
  final String recordedAllergy;
  final String? drugClass;
  final String matchedTerm;
}

/// Duplicate active therapy conflict detected for a draft medication.
class DuplicateTherapyMatch {
  const DuplicateTherapyMatch({
    required this.existingMedication,
    required this.genericRoot,
  });

  final String existingMedication;
  final String genericRoot;
}

/// Complete real-time prescribing safety evaluation result.
class PrescriptionSafetyEvaluation {
  const PrescriptionSafetyEvaluation({
    required this.draftNormalized,
    required this.allergyAlerts,
    required this.duplicateAlerts,
  });

  final String draftNormalized;
  final List<AllergySafetyMatch> allergyAlerts;
  final List<DuplicateTherapyMatch> duplicateAlerts;

  bool get hasAllergyAlerts => allergyAlerts.isNotEmpty;
  bool get hasDuplicateAlerts => duplicateAlerts.isNotEmpty;
  bool get hasAnyAlerts => hasAllergyAlerts || hasDuplicateAlerts;
}

class _CrossReactivityRule {
  const _CrossReactivityRule({
    required this.className,
    required this.allergyTriggers,
    required this.drugMembers,
  });

  final String className;
  final List<String> allergyTriggers;
  final List<String> drugMembers;
}

const List<_CrossReactivityRule> _crossReactivityClasses = <_CrossReactivityRule>[
  _CrossReactivityRule(
    className: 'β-lactam / Penicillin',
    allergyTriggers: <String>[
      'penicillin',
      'beta-lactam',
      'beta lactam',
      'β-lactam',
      'amoxicillin',
      'ampicillin',
      'augmentin',
      'co-amoxiclav',
      'piperacillin',
      'cloxacillin',
      'flucloxacillin',
    ],
    drugMembers: <String>[
      'amoxicillin',
      'ampicillin',
      'augmentin',
      'co-amoxiclav',
      'amoxicillin/clavulanate',
      'penicillin',
      'piperacillin',
      'cloxacillin',
      'flucloxacillin',
    ],
  ),
  _CrossReactivityRule(
    className: 'Sulfa / Sulfonamide',
    allergyTriggers: <String>[
      'sulfa',
      'sulfonamide',
      'sulfamethoxazole',
      'co-trimoxazole',
      'cotrimoxazole',
      'septran',
      'bactrim',
      'sulfasalazine',
    ],
    drugMembers: <String>[
      'sulfamethoxazole',
      'co-trimoxazole',
      'cotrimoxazole',
      'septran',
      'bactrim',
      'sulfasalazine',
    ],
  ),
  _CrossReactivityRule(
    className: 'NSAID / Aspirin',
    allergyTriggers: <String>[
      'nsaid',
      'aspirin',
      'acetylsalicylic',
      'ibuprofen',
      'naproxen',
      'diclofenac',
      'ketorolac',
      'mefenamic',
      'celecoxib',
    ],
    drugMembers: <String>[
      'ibuprofen',
      'naproxen',
      'diclofenac',
      'ketorolac',
      'aspirin',
      'mefenamic',
      'celecoxib',
    ],
  ),
  _CrossReactivityRule(
    className: 'Cephalosporin',
    allergyTriggers: <String>[
      'cephalosporin',
      'ceftriaxone',
      'cefixime',
      'cephalexin',
      'cefuroxime',
      'cephradine',
    ],
    drugMembers: <String>[
      'ceftriaxone',
      'cefixime',
      'cephalexin',
      'cefuroxime',
      'cephradine',
    ],
  ),
  _CrossReactivityRule(
    className: 'Macrolide',
    allergyTriggers: <String>[
      'macrolide',
      'azithromycin',
      'clarithromycin',
      'erythromycin',
    ],
    drugMembers: <String>[
      'azithromycin',
      'clarithromycin',
      'erythromycin',
    ],
  ),
];

const Set<String> _dosageOrFormStopwords = <String>{
  'tablet',
  'tablets',
  'tab',
  'capsule',
  'capsules',
  'cap',
  'syrup',
  'suspension',
  'injection',
  'vial',
  'cream',
  'ointment',
  'drops',
  'drop',
  'inhaler',
  'puff',
  'oral',
  'sodium',
  'potassium',
  'hydrochloride',
  'hcl',
  'sulfate',
  'sulphate',
  'phosphate',
  'acid',
  'extended',
  'release',
  'sr',
  'xr',
  'er',
  'mg',
  'mcg',
  'ml',
  'iu',
  'g',
};

final RegExp _nonAllowedChars = RegExp(r'[^a-z0-9\u03b1-\u03c9\u03b2/+\-\s]');
final RegExp _multiSpace = RegExp(r'\s+');
final RegExp _dosageToken = RegExp(r'^\d+(?:\.\d+)?(?:mg|mcg|ml|g|iu|%)?$');

String _normalizeText(String value) {
  return value
      .toLowerCase()
      .replaceAll(_nonAllowedChars, ' ')
      .replaceAll(_multiSpace, ' ')
      .trim();
}

/// Extracts normalized generic ingredient tokens from a medication name
/// (e.g. `"Amoxicillin/clavulanate 625mg tablet"` -> `["amoxicillin", "clavulanate"]`,
/// `"Metformin 500mg tablet"` -> `["metformin"]`).
List<String> extractGenericRoots(String medicationName) {
  final cleaned = _normalizeText(medicationName).replaceAll('/', ' ');
  if (cleaned.isEmpty) return const <String>[];
  final rawTokens = cleaned.split(_multiSpace);
  final roots = <String>[];

  for (final token in rawTokens) {
    if (token.isEmpty) continue;
    if (_dosageToken.hasMatch(token)) continue;
    if (_dosageOrFormStopwords.contains(token)) continue;
    if (token.length < 4) continue;
    roots.add(token);
  }

  return roots;
}

bool _includesTerm(String haystack, String term) {
  final escaped = RegExp.escape(term);
  return RegExp(
    '(?:^|[\\s/,-])$escaped(?:\$|[\\s/,-])',
    caseSensitive: false,
  ).hasMatch(haystack);
}

/// Evaluates a draft medication against recorded patient allergies and active
/// medications.
PrescriptionSafetyEvaluation evaluatePrescriptionSafety({
  required String draftMedication,
  required Iterable<String> allergies,
  required Iterable<String> currentMedications,
}) {
  final draftNormalized = _normalizeText(draftMedication);
  if (draftNormalized.length < 3) {
    return PrescriptionSafetyEvaluation(
      draftNormalized: draftNormalized,
      allergyAlerts: const <AllergySafetyMatch>[],
      duplicateAlerts: const <DuplicateTherapyMatch>[],
    );
  }

  final draftRoots = extractGenericRoots(draftMedication);
  final allergyAlerts = <AllergySafetyMatch>[];
  final seenAllergyKeys = <String>{};

  for (final rawAllergy in allergies) {
    final allergyLabel = rawAllergy.trim();
    final allergyNorm = _normalizeText(allergyLabel);
    if (allergyNorm.length < 3) continue;

    // 1. Direct match check (patient allergic to exact substance or primary token).
    final allergyRoots = extractGenericRoots(allergyLabel);
    String? directTerm;
    if (_includesTerm(draftNormalized, allergyNorm)) {
      directTerm = allergyNorm;
    } else {
      for (final ar in allergyRoots) {
        final matchesDraft = draftRoots.any(
          (dr) => dr == ar || dr.startsWith(ar) || ar.startsWith(dr),
        );
        if (matchesDraft) {
          directTerm = ar;
          break;
        }
      }
    }

    if (directTerm != null) {
      final key = 'direct:$allergyNorm:$directTerm';
      if (seenAllergyKeys.add(key)) {
        allergyAlerts.add(
          AllergySafetyMatch(
            kind: AllergyMatchKind.direct,
            recordedAllergy: allergyLabel,
            drugClass: null,
            matchedTerm: directTerm,
          ),
        );
      }
      continue;
    }

    // 2. Clinical cross-reactivity class check (all 5 classes).
    for (final rule in _crossReactivityClasses) {
      final allergyMatchesRule = rule.allergyTriggers.any(
        (t) => _includesTerm(allergyNorm, t),
      );
      if (!allergyMatchesRule) continue;

      String? matchedDrug;
      for (final member in rule.drugMembers) {
        if (_includesTerm(draftNormalized, member)) {
          matchedDrug = member;
          break;
        }
      }
      if (matchedDrug == null) continue;

      final key = 'cross:$allergyNorm:${rule.className}:$matchedDrug';
      if (seenAllergyKeys.add(key)) {
        allergyAlerts.add(
          AllergySafetyMatch(
            kind: AllergyMatchKind.crossReactivity,
            recordedAllergy: allergyLabel,
            drugClass: rule.className,
            matchedTerm: matchedDrug,
          ),
        );
      }
    }
  }

  // 3. Duplicate active therapy check (shared generic root prefix).
  final duplicateAlerts = <DuplicateTherapyMatch>[];
  final seenDuplicateMeds = <String>{};

  if (draftRoots.isNotEmpty) {
    final primaryDraftRoot = draftRoots.first;
    for (final rawCurrent in currentMedications) {
      final existingLabel = rawCurrent.trim();
      if (existingLabel.isEmpty) continue;
      final existingKey = _normalizeText(existingLabel);
      if (seenDuplicateMeds.contains(existingKey)) continue;

      final existingRoots = extractGenericRoots(existingLabel);
      final hasMatch = existingRoots.any(
        (er) =>
            er == primaryDraftRoot ||
            (er.length >= 5 &&
                primaryDraftRoot.length >= 5 &&
                (er.startsWith(primaryDraftRoot) ||
                    primaryDraftRoot.startsWith(er))),
      );

      if (hasMatch) {
        seenDuplicateMeds.add(existingKey);
        duplicateAlerts.add(
          DuplicateTherapyMatch(
            existingMedication: existingLabel,
            genericRoot: primaryDraftRoot,
          ),
        );
      }
    }
  }

  return PrescriptionSafetyEvaluation(
    draftNormalized: draftNormalized,
    allergyAlerts: List<AllergySafetyMatch>.unmodifiable(allergyAlerts),
    duplicateAlerts: List<DuplicateTherapyMatch>.unmodifiable(duplicateAlerts),
  );
}

/// Static namespace facade for clinical prescribing safety checks.
abstract final class PrescriptionSafetyChecker {
  /// Extracts normalized generic ingredient roots from a medication label.
  static List<String> genericRoots(String medicationName) =>
      extractGenericRoots(medicationName);

  /// Evaluates a draft medication against recorded allergies and current meds.
  static PrescriptionSafetyEvaluation evaluate({
    required String draftMedication,
    required Iterable<String> allergies,
    required Iterable<String> currentMedications,
  }) =>
      evaluatePrescriptionSafety(
        draftMedication: draftMedication,
        allergies: allergies,
        currentMedications: currentMedications,
      );
}
