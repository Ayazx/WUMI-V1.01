/// The bucket of a relative "added …" label (DF-58) on the View-files rows. Kept PURE
/// (no Flutter / intl imports) so the bucketing is fully unit-testable; the widget maps
/// each bucket to a localized string (`uploadAddedNow`/`…Minutes`/`…Hours`/`…Days`).
enum RelativeTimeUnit { justNow, minutes, hours, days }

/// The result of [relativeTimeAgo]: the coarse [unit] and, for the non-`justNow` units,
/// the whole-unit [value] (≥ 1) the plural label interpolates.
class RelativeTimeAgo {
  const RelativeTimeAgo(this.unit, this.value);

  final RelativeTimeUnit unit;

  /// 0 for [RelativeTimeUnit.justNow]; otherwise the whole-unit count (≥ 1).
  final int value;

  @override
  bool operator ==(Object other) =>
      other is RelativeTimeAgo && other.unit == unit && other.value == value;

  @override
  int get hashCode => Object.hash(unit, value);

  @override
  String toString() => 'RelativeTimeAgo(${unit.name}, $value)';
}

/// Buckets how long ago [past] was relative to [now] into a coarse "added …" label.
///
/// Boundaries (all truncating toward the smaller unit):
///   • < 60 s          → [RelativeTimeUnit.justNow]   ("added now")
///   • < 60 min        → [RelativeTimeUnit.minutes]   ("added N minutes ago")
///   • < 24 h          → [RelativeTimeUnit.hours]     ("added N hours ago")
///   • otherwise       → [RelativeTimeUnit.days]      ("added N days ago")
///
/// A [past] a hair in the FUTURE (clock skew, or a just-saved row whose server timestamp
/// leads the client clock) yields a non-positive delta → clamped to [RelativeTimeUnit.justNow]
/// (never a nonsensical "0 minutes ago"). Pass an explicit [now] so callers/tests are
/// deterministic — the widget passes `DateTime.now()`.
RelativeTimeAgo relativeTimeAgo(DateTime past, {required DateTime now}) {
  final delta = now.difference(past);
  if (delta.inSeconds < 60) return const RelativeTimeAgo(RelativeTimeUnit.justNow, 0);
  if (delta.inMinutes < 60) {
    return RelativeTimeAgo(RelativeTimeUnit.minutes, delta.inMinutes);
  }
  if (delta.inHours < 24) {
    return RelativeTimeAgo(RelativeTimeUnit.hours, delta.inHours);
  }
  return RelativeTimeAgo(RelativeTimeUnit.days, delta.inDays);
}
