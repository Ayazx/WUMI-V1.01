import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/clinician/prescribe/data/prescribe_repository.dart';
import 'package:wumi_health/features/clinician/prescribe/domain/prescription_draft.dart';
import 'package:wumi_health/features/clinician/prescribe/providers/prescribe_provider.dart';
import 'package:wumi_health/features/pharmacist/domain/medication_safety.dart';

// Plan 06-12 Task 2 — the ADDITIVE prescribe-time upgrade (D6-09/D6-01/D6-46). Proves
// the candidate-set RX-02 input derivation (H7), the visibility-target validity gate,
// and the notifier's visibility + interaction-ack transitions — the new state the
// screen renders. The advisory panel itself is exercised in
// interaction_safety_panel_test.dart (the shared widget); this file guards the
// clinician-side glue WITHOUT regressing the closed Phase-4 flow.

void main() {
  group('candidateRxcuiFor — the prescribe-time RX-02 candidate (H7)', () {
    test('an RxNorm-coded pick → its code (candidate mode resolves RxNorm codes)', () {
      const med = SelectedMedication(
        codeSystem: PrescribeRepository.rxnormSystem,
        codeCode: '36567',
        display: 'Simvastatin 20 mg',
      );
      expect(candidateRxcuiFor(med), '36567');
    });

    test('a formulary-coded pick → null (candidate mode resolves only RxNorm)', () {
      const med = SelectedMedication(
        codeSystem: 'urn:wumi:formulary',
        codeCode: 'F-123',
        display: 'Local brand',
      );
      expect(candidateRxcuiFor(med), isNull);
    });

    test('a free-text pick → null (no code to resolve; the allergy engine still runs)',
        () {
      const med = SelectedMedication(codeCode: null, display: 'Some uncoded drug');
      expect(candidateRxcuiFor(med), isNull);
    });

    test('null medication → null', () {
      expect(candidateRxcuiFor(null), isNull);
    });
  });

  group('PrescribeFormState.visibilityValid (D6-01)', () {
    test('global is always valid (no target needed)', () {
      expect(const PrescribeFormState().visibilityValid, isTrue);
    });

    test('a non-global scope needs at least one target (else no_valid_targets)', () {
      expect(const PrescribeFormState(visibilityScope: 'targeted').visibilityValid,
          isFalse);
      expect(const PrescribeFormState(visibilityScope: 'named').visibilityValid,
          isFalse);
      expect(
          const PrescribeFormState(
                  visibilityScope: 'targeted', targetPharmacyIds: ['p1'])
              .visibilityValid,
          isTrue);
    });
  });

  group('PrescribeNotifier — visibility targeting + interaction acks', () {
    const args = (
      encounterId: 'enc1',
      priorPrescriptionId: null,
      partOfEncounterId: null,
      episodeOfCareId: null,
    );

    ProviderContainer makeContainer() {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      return c;
    }

    test('switching back to global clears any picked targets', () {
      final c = makeContainer();
      final n = c.read(prescribeProvider(args).notifier);
      n.setVisibilityScope('named');
      n.toggleTargetPharmacy('p1');
      expect(c.read(prescribeProvider(args)).targetPharmacyIds, ['p1']);

      n.setVisibilityScope('global');
      final s = c.read(prescribeProvider(args));
      expect(s.visibilityScope, 'global');
      expect(s.targetPharmacyIds, isEmpty);
      expect(s.visibilityValid, isTrue);
    });

    test('named scope is single-select (a pick replaces the prior; re-tap clears)',
        () {
      final c = makeContainer();
      final n = c.read(prescribeProvider(args).notifier);
      n.setVisibilityScope('named');
      n.toggleTargetPharmacy('p1');
      n.toggleTargetPharmacy('p2');
      expect(c.read(prescribeProvider(args)).targetPharmacyIds, ['p2']);
      n.toggleTargetPharmacy('p2');
      expect(c.read(prescribeProvider(args)).targetPharmacyIds, isEmpty);
    });

    test('targeted scope is multi-select', () {
      final c = makeContainer();
      final n = c.read(prescribeProvider(args).notifier);
      n.setVisibilityScope('targeted');
      n.toggleTargetPharmacy('p1');
      n.toggleTargetPharmacy('p2');
      expect(c.read(prescribeProvider(args)).targetPharmacyIds, ['p1', 'p2']);
    });

    test('recordInteractionAck stores by finding_id; changing the drug resets acks',
        () {
      final c = makeContainer();
      final n = c.read(prescribeProvider(args).notifier);
      n.recordInteractionAck(
          'f1', const InteractionAck(code: 'prescriber_reviewed'));
      expect(c.read(prescribeProvider(args)).interactionAcks['f1']?.code,
          'prescriber_reviewed');

      // A new drug re-opens the advisory — a stale ack must never persist against a
      // different drug (mirrors the allergy-override reset).
      n.selectMedication(const SelectedMedication(display: 'Some drug'));
      expect(c.read(prescribeProvider(args)).interactionAcks, isEmpty);
    });
  });
}
