import 'package:freezed_annotation/freezed_annotation.dart';

part 'service_order.freezed.dart';

/// The order priority (D4-20) — maps to the `api_create_service_request` wire
/// value + the D3-33 priority-chip token/icon (color + icon + text, never
/// color-only). Routine → `pending` (slate); Urgent → `labAbnormal` (amber);
/// STAT → `labCritical` (red).
enum OrderPriority {
  routine('routine'),
  urgent('urgent'),
  stat('stat');

  const OrderPriority(this.wire);

  /// The value passed to `api_create_service_request(p_priority => …)`.
  final String wire;
}

/// One test/panel the clinician has added to the persistent "Selected (n)" list
/// of composition ⑦ — either a coded LOINC pick ([codeSystem] + [codeCode] both
/// set) or the honest free-text fallback ([codeCode] null + a [display]). A panel
/// is ONE order (one row carrying the panel LOINC code; the Phase-5 lab expands
/// it, D4-21) — [isPanel] only drives the cosmetic "panel" chip tag.
@freezed
abstract class SelectedTest with _$SelectedTest {
  const SelectedTest._();

  const factory SelectedTest({
    /// The FHIR CodeSystem URI (LOINC) — null for the free-text fallback.
    String? codeSystem,

    /// The LOINC code — null/empty for the free-text fallback.
    String? codeCode,

    /// The human-readable test/panel name shown on the removable chip.
    required String display,
  }) = _SelectedTest;

  /// True iff this is the "not listed" free-text fallback (no coded pick).
  bool get isFreeText => codeCode == null || codeCode!.isEmpty;

  /// True iff the display names a panel (a cosmetic "panel" tag on the chip).
  bool get isPanel => display.toLowerCase().contains('panel');

  /// The dedup identity for the Selected list — a coded pick dedups by
  /// (system, code); a free-text pick dedups by its (lower-cased) display.
  String get key =>
      isFreeText ? 'free:${display.toLowerCase()}' : '$codeSystem|$codeCode';
}
