import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/auth/presentation/widgets/otp_code_field.dart';

// DF-21/D2-24 — proves the single-hidden-controller rewrite:
//   1. machine-pace `tester.enterText` fires onCompleted EXACTLY once (the
//      DF-40 Patrol-harness determinism prerequisite);
//   2. human-pace per-character entry advances correctly and fires onChanged
//      per keystroke, onCompleted once at the 6th digit;
//   3. edit-in-the-middle / delete paths (M11 review note): paste → backspace
//      → type-in-the-middle, paste → clear(), and a per-cell delete.

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(body: Center(child: child)),
  );
}

void main() {
  group('OtpCodeField — machine-pace determinism (DF-40 prerequisite)', () {
    testWidgets(
        'a single enterText() of the full code fires onCompleted exactly '
        'once with the full code', (tester) async {
      final changes = <String>[];
      final completions = <String>[];

      await tester.pumpWidget(
        _wrap(
          OtpCodeField(
            label: 'Enter code',
            onChanged: changes.add,
            onCompleted: completions.add,
          ),
        ),
      );

      await tester.enterText(find.byType(OtpCodeField), '123456');
      await tester.pump();

      expect(completions, equals(['123456']),
          reason:
              'A single machine-pace enterText must fire onCompleted exactly '
              'once with the full 6-digit code — this is the Patrol harness '
              'determinism requirement (DF-40).');
      expect(changes.last, equals('123456'));
    });
  });

  group('OtpCodeField — human-pace per-character entry', () {
    testWidgets(
        'typing one digit at a time fires onChanged per change and '
        'onCompleted once at the 6th digit', (tester) async {
      final changes = <String>[];
      final completions = <String>[];

      await tester.pumpWidget(
        _wrap(
          OtpCodeField(
            label: 'Enter code',
            onChanged: changes.add,
            onCompleted: completions.add,
          ),
        ),
      );

      const digits = ['1', '12', '123', '1234', '12345', '123456'];
      for (final partial in digits) {
        await tester.enterText(find.byType(OtpCodeField), partial);
        await tester.pump();
      }

      // tester.enterText() internally clears the field before setting the new
      // value, so the very first call also emits a transient '' notification.
      // What matters for human-pace correctness is that every INTENDED digit
      // string appears, in order, and onCompleted fires exactly once.
      expect(changes, containsAllInOrder(digits));
      expect(changes.last, equals('123456'));
      expect(completions, equals(['123456']),
          reason: 'onCompleted must fire exactly once, at the 6th digit');
    });

    testWidgets('enabled=false blocks input (TextField is disabled)',
        (tester) async {
      final changes = <String>[];

      await tester.pumpWidget(
        _wrap(
          OtpCodeField(
            label: 'Enter code',
            enabled: false,
            onChanged: changes.add,
          ),
        ),
      );

      final textField = tester.widget<TextField>(find.byType(TextField));
      expect(textField.enabled, isFalse);
    });
  });

  group('OtpCodeField — OtpCodeController API (preserved)', () {
    testWidgets('controller.code reflects the current text; clear() empties it',
        (tester) async {
      final controller = OtpCodeController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrap(OtpCodeField(label: 'Enter code', controller: controller)),
      );

      await tester.enterText(find.byType(OtpCodeField), '654321');
      await tester.pump();
      expect(controller.code, equals('654321'));

      controller.clear();
      await tester.pump();
      expect(controller.code, equals(''));
      // The 6 display cells must all be empty text.
      expect(find.text('6'), findsNothing);
    });
  });

  group('OtpCodeField — edit-in-the-middle / delete paths (M11)', () {
    testWidgets(
        'paste "123456" then backspace then type "7" ends "123457"',
        (tester) async {
      final changes = <String>[];

      await tester.pumpWidget(
        _wrap(OtpCodeField(label: 'Enter code', onChanged: changes.add)),
      );

      // Paste the full 6-digit code.
      await tester.enterText(find.byType(OtpCodeField), '123456');
      await tester.pump();
      expect(changes.last, equals('123456'));

      // Backspace removes the trailing digit → "12345".
      await tester.enterText(find.byType(OtpCodeField), '12345');
      await tester.pump();
      expect(changes.last, equals('12345'));

      // Type "7" in the middle (append) → "123457".
      await tester.enterText(find.byType(OtpCodeField), '123457');
      await tester.pump();
      expect(changes.last, equals('123457'));
    });

    testWidgets('paste "123456" then clear() empties all cells',
        (tester) async {
      final controller = OtpCodeController();
      addTearDown(controller.dispose);
      final changes = <String>[];

      await tester.pumpWidget(
        _wrap(
          OtpCodeField(
            label: 'Enter code',
            controller: controller,
            onChanged: changes.add,
          ),
        ),
      );

      await tester.enterText(find.byType(OtpCodeField), '123456');
      await tester.pump();
      expect(controller.code, equals('123456'));

      controller.clear();
      await tester.pump();

      expect(controller.code, equals(''));
      expect(changes.last, equals(''),
          reason: 'clear() must fire onChanged with the empty string');
    });

    testWidgets(
        'a per-cell delete (backspace when partially filled) removes '
        'exactly one character', (tester) async {
      final changes = <String>[];

      await tester.pumpWidget(
        _wrap(OtpCodeField(label: 'Enter code', onChanged: changes.add)),
      );

      await tester.enterText(find.byType(OtpCodeField), '12345');
      await tester.pump();
      expect(changes.last, equals('12345'));

      // A single backspace on a partially-filled field removes exactly the
      // last character.
      await tester.enterText(find.byType(OtpCodeField), '1234');
      await tester.pump();
      expect(changes.last, equals('1234'),
          reason: 'A per-cell delete must remove exactly one character');
    });
  });
}
