import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_theme_extension.dart';

/// A reusable 6-cell OTP / TOTP code entry (Treatment A · flat, calm-clinical
/// legible — the floor rule). Used by the MFA setup (step 2), the MFA login
/// challenge, and the phone-add code step.
///
/// The cells are wrapped in a single [Semantics] field labelled by [label] (one
/// labelled field, not 6 unlabelled boxes — UI-SPEC a11y). Paste of the full
/// code into any cell fills all cells. [onCompleted] fires when all
/// [length] digits are entered; [onChanged] fires on every edit (callers clear
/// inline errors there).
///
/// DF-21/D2-24 rewrite: internally backed by a SINGLE hidden
/// [TextEditingController] + [FocusNode] (previously 6 per-cell controllers +
/// focus nodes). The 6 visible boxes are now purely presentational — they
/// render slices of the hidden controller's text and never own focus or
/// receive IME input themselves. This makes a machine-pace `enterText` (Patrol
/// / widget-test `tester.enterText`) deterministic: a single call sets the
/// hidden field's text once, which fires exactly one `onChanged`/`onCompleted`
/// pair, instead of racing 6 independent per-cell controllers. The PUBLIC API
/// ([OtpCodeField] constructor + [OtpCodeController.code]/[clear]) is
/// unchanged, so all call sites compile and behave identically.
class OtpCodeField extends StatefulWidget {
  const OtpCodeField({
    super.key,
    required this.label,
    this.length = 6,
    this.enabled = true,
    this.onChanged,
    this.onCompleted,
    this.controller,
  });

  /// Accessible label announced for the whole code field.
  final String label;

  /// Number of digits (default 6).
  final int length;

  /// Whether the field accepts input (disabled while verifying).
  final bool enabled;

  /// Called with the current concatenated code on every change.
  final ValueChanged<String>? onChanged;

  /// Called with the full code once [length] digits are present.
  final ValueChanged<String>? onCompleted;

  /// Optional external controller to read/clear the code.
  final OtpCodeController? controller;

  @override
  State<OtpCodeField> createState() => _OtpCodeFieldState();
}

/// A tiny controller exposing the current code + a clear() for callers that need
/// to reset the field (e.g. after a wrong code).
class OtpCodeController extends ChangeNotifier {
  _OtpCodeFieldState? _state;

  void _attach(_OtpCodeFieldState state) => _state = state;
  void _detach(_OtpCodeFieldState state) {
    if (_state == state) _state = null;
  }

  /// The current concatenated code.
  String get code => _state?._code ?? '';

  /// Clears all cells and focuses the field.
  void clear() => _state?._clear();
}

class _OtpCodeFieldState extends State<OtpCodeField> {
  /// The single hidden controller backing all [widget.length] display cells.
  /// This is the ENTIRE source of truth for the code — the visible cells never
  /// own their own text state.
  late final TextEditingController _hiddenCtrl = TextEditingController();

  /// The single focus node for the hidden field. The visible cell that appears
  /// "focused" is derived from [_hiddenCtrl.text.length], not from N separate
  /// focus nodes.
  late final FocusNode _hiddenFocusNode = FocusNode();

  String get _code => _hiddenCtrl.text;

  @override
  void initState() {
    super.initState();
    widget.controller?._attach(this);
    _hiddenCtrl.addListener(_handleTextChanged);
  }

  @override
  void dispose() {
    widget.controller?._detach(this);
    _hiddenCtrl.removeListener(_handleTextChanged);
    _hiddenCtrl.dispose();
    _hiddenFocusNode.dispose();
    super.dispose();
  }

  void _clear() {
    _hiddenCtrl.clear();
    if (mounted) _hiddenFocusNode.requestFocus();
    // _handleTextChanged fires onChanged via the listener; no need to call
    // widget.onChanged here too (avoids a double-fire).
  }

  String? _lastNotifiedCode;

  /// Single chokepoint: fires on every keystroke/paste/backspace/programmatic
  /// `.text =` assignment (incl. a machine-pace `tester.enterText`). Because
  /// there is exactly ONE controller, this fires exactly once per logical
  /// change — no reentrant per-cell distribution logic is needed.
  void _handleTextChanged() {
    final code = _hiddenCtrl.text;
    setState(() {}); // repaint the display cells
    if (code == _lastNotifiedCode) return;
    _lastNotifiedCode = code;
    widget.onChanged?.call(code);
    if (code.length == widget.length) {
      widget.onCompleted?.call(code);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final code = _hiddenCtrl.text;

    return Semantics(
      label: widget.label,
      textField: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled
            ? () {
                _hiddenFocusNode.requestFocus();
                // Keep the caret pinned at the end so typing always appends
                // (matches the previous auto-advance-to-next-empty-cell UX).
                _hiddenCtrl.selection = TextSelection.collapsed(
                  offset: _hiddenCtrl.text.length,
                );
              }
            : null,
        child: Stack(
          children: [
            // The hidden field owns the real IME/keyboard/paste/backspace
            // behavior. Sized to zero and made invisible so it never paints,
            // but stays in the widget tree (and focusable) so tests + the
            // platform keyboard can drive it directly via
            // `tester.enterText(find.byType(OtpCodeField), code)`.
            Opacity(
              opacity: 0,
              child: SizedBox(
                width: 1,
                height: 1,
                child: TextField(
                  controller: _hiddenCtrl,
                  focusNode: _hiddenFocusNode,
                  enabled: widget.enabled,
                  autofocus: false,
                  keyboardType: TextInputType.number,
                  enableSuggestions: false,
                  autocorrect: false,
                  maxLength: widget.length,
                  decoration: const InputDecoration(counterText: ''),
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                ),
              ),
            ),
            // The 6 visible, display-only cells — pure presentation, driven
            // entirely by `code`. Tapping any cell focuses the hidden field.
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(
                widget.length,
                (index) => _buildDisplayCell(context, dimens, code, index),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDisplayCell(
    BuildContext context,
    WumiDimens dimens,
    String code,
    int index,
  ) {
    final colors = context.wumiColors;
    final theme = Theme.of(context);
    final filled = index < code.length;
    final isCaretCell = index == code.length && widget.enabled;
    final digit = filled ? code[index] : '';

    // Flexible + SizedBox, not a bare SizedBox: six fixed 48dp cells are a hard
    // 288dp minimum in a Row with no flex child, so below ~336dp of available
    // width RenderFlex OVERFLOWED and clipped the cell just typed — on the staff
    // MFA gate, which cannot be bypassed. The trigger is density, not font size:
    // Android's Display-size setting scales a 393dp phone to ~302dp logical, and
    // split-screen does the same. `Flexible` (loose) hands the cell its share of
    // the row as a MAXIMUM, and `SizedBox` clamps itself to that share — so at
    // normal width every cell is still exactly 48dp and `spaceBetween` spreads
    // the remainder exactly as before, while at 254dp the cells shrink to ~42dp
    // instead of the last one disappearing.
    return Flexible(
      child: SizedBox(
        width: 48,
        child: Container(
          alignment: Alignment.center,
          padding: EdgeInsetsDirectional.symmetric(vertical: dimens.md),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: isCaretCell ? colors.primary : colors.border,
                width: isCaretCell ? 2 : 1,
              ),
            ),
          ),
          child: Text(
            digit,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall,
          ),
        ),
      ),
    );
  }
}
