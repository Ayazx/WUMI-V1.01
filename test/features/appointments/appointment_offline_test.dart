import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/appointments/data/appointment_offline.dart';
import 'package:wumi_health/features/appointments/data/appointment_repository.dart';
import 'package:wumi_health/features/appointments/data/availability_repository.dart';

// Plan 07-16 (close) — the offline/served distinction, tested in BOTH
// directions.
//
// The defect this covers: both repositories called `looksOffline(e)` at 20
// sites and then threw the SAME message as any other failure, so the
// distinction was computed and immediately discarded. 07-UI-SPEC's Copywriting
// Contract requires surfaces 1/3/4/10 to tell an offline user what STILL works
// ("you can see your saved appointments") rather than handing them a 500's copy.
//
// Why the negative rows matter as much as the positive ones (M-025): the
// failure mode of a fix like this is not "offline never shows" — it is
// "offline shows for EVERYTHING", which a one-directional test passes happily.
// A server refusal must stay generic, so those rows are the ones that can
// actually go red in the direction that would otherwise flatter the change.
void main() {
  group('isOfflineFailure — transport failures are recognised', () {
    test('an AppointmentException tagged offline is offline', () {
      expect(
        isOfflineFailure(
          const AppointmentException('x', kind: AppointmentErrorKind.offline),
        ),
        isTrue,
      );
    });

    test('an AvailabilityException tagged offline is offline', () {
      expect(
        isOfflineFailure(const AvailabilityException('x', isOffline: true)),
        isTrue,
      );
    });
  });

  group('isOfflineFailure — a SERVER refusal must NOT read as offline', () {
    test('a default AppointmentException is generic, not offline', () {
      // The default matters: 13 of the 25 AppointmentException throws are the
      // PostgrestException branch. Tagging those offline would tell a user
      // "you're offline" when the server answered and refused.
      expect(isOfflineFailure(const AppointmentException('x')), isFalse);
    });

    test('an explicitly generic AppointmentException is not offline', () {
      expect(
        isOfflineFailure(
          const AppointmentException('x', kind: AppointmentErrorKind.generic),
        ),
        isFalse,
      );
    });

    test('an AvailabilityException with a server reason is not offline', () {
      // `reason` means the server ANSWERED and refused; `isOffline` means it
      // was never asked. Collapsing the two is the bug.
      expect(
        isOfflineFailure(
          const AvailabilityException('x', reason: 'rate_limited'),
        ),
        isFalse,
      );
    });

    test('a bare AvailabilityException is not offline', () {
      expect(isOfflineFailure(const AvailabilityException('x')), isFalse);
    });

    test('an unrelated error is not offline', () {
      expect(isOfflineFailure(Exception('boom')), isFalse);
      expect(isOfflineFailure(null), isFalse);
      expect(isOfflineFailure('a bare string'), isFalse);
    });
  });

  group('the exception types themselves', () {
    test('AppointmentException defaults to generic so no call site changed', () {
      expect(
        const AppointmentException('x').kind,
        AppointmentErrorKind.generic,
      );
      expect(const AppointmentException('x').isOffline, isFalse);
    });

    test('AvailabilityException defaults to not-offline', () {
      expect(const AvailabilityException('x').isOffline, isFalse);
    });

    test('the message is still carried through unchanged', () {
      const msg = 'Could not load your appointments.';
      expect(
        const AppointmentException(
          msg,
          kind: AppointmentErrorKind.offline,
        ).message,
        msg,
      );
      expect(
        const AvailabilityException(msg, isOffline: true).message,
        msg,
      );
    });
  });
}
