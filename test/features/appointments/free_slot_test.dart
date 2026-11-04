import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/appointments/domain/appointment_time_format.dart';
import 'package:wumi_health/features/appointments/domain/free_slot.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Plan 07-12 — the FreeSlot contract, proven in TWO zones nine hours apart.
// ═══════════════════════════════════════════════════════════════════════════
// 07-11 established the shape for the appointment formatter and it applies just
// as hard here: the machine running this suite cannot be in both `Asia/Karachi`
// and `America/New_York`, so at least one of every paired expectation below is
// proving the DEVICE zone was not used — on any machine on earth. A single-zone
// assertion would pass by luck on a Pakistani laptop and prove nothing.
//
// Why it matters for a SLOT specifically: the part-of-day header a chip sits
// under is decided by the hour, and deciding it on the UTC hour would file a
// 09:00 PKT slot under "Evening" for a Pakistani clinic — a wrong grouping that
// still looks plausible, which is the worst kind.

void main() {
  setUpAll(AppointmentTimeFormat.ensureInitialized);

  FreeSlot slotAt(DateTime startUtc, String zone, {int minutes = 30}) => FreeSlot(
        start: startUtc,
        end: startUtc.add(Duration(minutes: minutes)),
        timezone: zone,
        slotMinutes: minutes,
        taken: false,
      );

  test(
    'part-of-day is decided on the FACILITY-zone hour, not the UTC hour — the '
    'same instant groups differently in two zones, which is the point',
    () {
      // 04:00Z is 09:00 in Karachi (+05) and 00:00 in New York (EDT, -04).
      final instant = DateTime.utc(2026, 7, 29, 4);
      expect(slotAt(instant, 'Asia/Karachi').partOfDay, SlotPartOfDay.morning);
      expect(
        slotAt(instant, 'America/New_York').partOfDay,
        SlotPartOfDay.morning,
      );

      // 13:00Z is 18:00 in Karachi (Evening) and 09:00 in New York (Morning).
      // This is the pair that cannot be satisfied by a device-zone shortcut.
      final evening = DateTime.utc(2026, 7, 29, 13);
      expect(slotAt(evening, 'Asia/Karachi').partOfDay, SlotPartOfDay.evening);
      expect(
        slotAt(evening, 'America/New_York').partOfDay,
        SlotPartOfDay.morning,
      );
    },
  );

  test(
    'the day key is the FACILITY calendar date — the classic off-by-one, asserted '
    'in both directions',
    () {
      // 20:00Z on 27 Jul is already the 28th in Karachi and still the 27th in
      // New York.
      final instant = DateTime.utc(2026, 7, 27, 20);
      expect(
        slotAt(instant, 'Asia/Karachi').dayKey,
        DateTime.utc(2026, 7, 28),
      );
      expect(
        slotAt(instant, 'America/New_York').dayKey,
        DateTime.utc(2026, 7, 27),
      );
    },
  );

  test(
    'overlap is HALF-OPEN, exactly like the server’s tstzrange(start, end, "[)") '
    '— a back-to-back pair does not overlap',
    () {
      final slot = slotAt(DateTime.utc(2026, 7, 29, 4), 'Asia/Karachi');

      // Touching at the end: the next appointment starts when this one finishes.
      expect(
        slot.overlaps(slot.end, slot.end.add(const Duration(minutes: 30))),
        isFalse,
      );
      // Touching at the start.
      expect(
        slot.overlaps(slot.start.subtract(const Duration(minutes: 30)), slot.start),
        isFalse,
      );
      // A genuine 15-minute intrusion.
      expect(
        slot.overlaps(
          slot.start.add(const Duration(minutes: 15)),
          slot.end.add(const Duration(minutes: 15)),
        ),
        isTrue,
      );
      // Fully contained.
      expect(
        slot.overlaps(
          slot.start.add(const Duration(minutes: 5)),
          slot.start.add(const Duration(minutes: 10)),
        ),
        isTrue,
      );
    },
  );

  test(
    'a day distinguishes CLOSED from FULL — two different empties with two '
    'different next steps (M-007)',
    () {
      final day = DateTime.utc(2026, 7, 29);
      final closed = DaySlots(day: day, slots: const []);
      expect(closed.isClosed, isTrue);
      expect(closed.isFull, isFalse);

      final full = DaySlots(
        day: day,
        slots: [
          FreeSlot(
            start: DateTime.utc(2026, 7, 29, 4),
            end: DateTime.utc(2026, 7, 29, 4, 30),
            timezone: 'Asia/Karachi',
            slotMinutes: 30,
            taken: true,
          ),
        ],
      );
      expect(full.isClosed, isFalse);
      expect(full.isFull, isTrue);
      expect(full.hasFree, isFalse);
    },
  );

  test(
    'a malformed payload is REFUSED rather than silently becoming a zero-length '
    'window the server would then reject as bad_duration',
    () {
      expect(
        () => FreeSlot.fromJson(const {'start': '2026-07-29T04:00:00+00:00'}),
        throwsA(isA<FormatException>()),
      );
      // A row with no zone falls back to UTC — visibly foreign, never the
      // device's, which would reproduce the very bug the feature prevents.
      final noZone = FreeSlot.fromJson(const {
        'start': '2026-07-29T04:00:00+00:00',
        'end': '2026-07-29T04:30:00+00:00',
      });
      expect(noZone.timezone, AppointmentTimeFormat.fallbackZone);
      expect(noZone.slotMinutes, 30);
    },
  );
}
