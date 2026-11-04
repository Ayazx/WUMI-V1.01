import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_theme_extension.dart';

/// **THE** "this row just arrived over realtime" treatment.
///
/// ## Why it is a leading BAR and not a wash — measured, not preferred
///
/// Both inbox screens previously composited `accent` at 0.14–0.24 alpha over
/// the WHOLE row, including its [StatusPill]. Measured with the project's own
/// `scripts/wcag_audit.py` across all three light themes:
///
/// | overlay | pill pairings below the 4.5 AA floor |
/// |---------|--------------------------------------|
/// | `accent @ 0.14` (the reduced-motion form) | **8 of 24** (worst 3.85) |
/// | `accent @ 0.24` (the animation peak)      | **24 of 24** (worst 3.23) |
///
/// A signal that makes the clinical status underneath it harder to read is not
/// a signal, it is damage. A leading edge bar carries the same "this one is
/// new" meaning while compositing over NOTHING, so every pill keeps exactly its
/// rated contrast.
///
/// ## Why `primary` and not the `accent` the old wash used
///
/// Also measured. As a SOLID graphic against `surface`, WCAG 1.4.11 asks 3:1
/// for a non-text indicator:
///
/// | token | Sky Clinical | Teal·Navy·Gold | Cyan·Peach |
/// |-------|--------------|----------------|------------|
/// | `accent`  | **1.51 FAIL** | **2.67 FAIL** | **1.94 FAIL** |
/// | `primary` | 5.85 PASS | 5.47 PASS | 5.36 PASS |
///
/// (Both pass comfortably in dark.) `accent` works as a translucent wash only
/// because a wash is not asked to be a distinguishable graphic; the moment the
/// signal becomes a discrete shape, `accent` cannot carry it in light mode.
///
/// ## Reduced motion degrades to STATIC, never to nothing
///
/// D6-45 is explicit: the live-arrival treatment degrades to a **static**
/// marker under reduced motion, *never* to nothing. The lab inbox was deleting
/// the signal outright — a user who asks for less motion was told less about
/// their own queue. Here reduced motion simply skips the fade; the bar is
/// identical either way.
///
/// One widget rather than a copy per screen: the lab and pharmacy inboxes each
/// carried their own `_InboxRow` with its own overlay, and they had already
/// drifted (lab deleted the signal under reduced motion, pharmacy kept it).
/// ENGINEERING.md §2 principle 8 / ledger M-006.
class FreshRowMarker extends StatelessWidget {
  const FreshRowMarker({
    super.key,
    required this.isFresh,
    required this.reduceMotion,
    required this.child,
  });

  /// Whether this row is newly arrived since the previous build.
  final bool isFresh;

  /// `MediaQuery.disableAnimations` for this subtree — resolve it with
  /// `shellReduceMotion(context)`, the house helper both inboxes already use.
  final bool reduceMotion;

  final Widget child;

  /// The bar's width. Wide enough to read as a deliberate marker at a glance,
  /// narrow enough not to reflow the row's content.
  static const double barWidth = 4;

  @override
  Widget build(BuildContext context) {
    if (!isFresh) return child;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    final bar = DecoratedBox(
      decoration: BoxDecoration(
        color: colors.primary,
        borderRadius: BorderRadiusDirectional.horizontal(
          start: Radius.circular(dimens.radiusMd),
        ),
      ),
    );

    return Stack(
      children: [
        child,
        PositionedDirectional(
          top: 0,
          bottom: 0,
          start: 0,
          width: barWidth,
          child: IgnorePointer(
            child: reduceMotion
                // STATIC — present, not absent. The whole point of D6-45.
                ? bar
                : TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOut,
                    builder: (context, t, _) => Opacity(opacity: t, child: bar),
                  ),
          ),
        ),
      ],
    );
  }
}

/// Decides WHICH rows currently carry [FreshRowMarker], and for how long.
///
/// One tracker rather than a copy per screen: the lab and pharmacy inboxes each
/// carried a byte-identical `_computeFreshIds` over their own `_seenIds`, which
/// is exactly the shape that let the two arrival treatments drift apart in the
/// first place (M-006 / ENGINEERING.md §2 principle 8).
///
/// ## Why a dwell and not "until the next rebuild" — measured, then decided
///
/// The previous rule was a per-build set difference: a row was fresh only until
/// the next `build()` for *any* reason. That has two failure modes, both
/// observed on-device 2026-09-06:
///
/// * **Cold launch flagged everything.** The first build has an empty seen-set,
///   so every row in the inbox reads as an arrival — three Available rows plus
///   the Needs-attention row all carrying the bar at once, with nothing having
///   arrived.
/// * **An unrelated rebuild silently ate the signal.** `build()` also watches
///   `authStateProvider`, which churns during startup, so that clearing rebuild
///   usually landed at or before first paint — measured at **933** consecutive
///   frames with no bar on one pharmacy cold launch.
///
/// So the lifetime is now owned by the arrival, not by the build cycle. The
/// founder chose this shape (2026-09-06) over leaving it rebuild-scoped:
///
/// 1. **The first build marks nothing.** It only seeds the seen-set. What was
///    already in the inbox when the screen opened did not *arrive*.
/// 2. **An arrival stays marked for [dwell]**, and no number of intervening
///    rebuilds cuts that short.
///
/// The dwell is driven by [Timer], never by comparing wall clocks: that keeps it
/// deterministic under `WidgetTester.pump`, and means no assertion in this file
/// can depend on the runner's clock or timezone (ledger M-027).
class FreshRowTracker {
  FreshRowTracker({required this.onChanged, this.dwell = defaultDwell});

  /// Long enough to be noticed on a glanced-at inbox, short enough that a row
  /// is not still advertising itself as new well after it was read.
  static const Duration defaultDwell = Duration(seconds: 6);

  /// Called when a dwell expires and the owner must rebuild to drop the marker.
  /// Nothing else re-renders the row at that moment, so without this the bar
  /// would linger until the next unrelated build — the very coupling the dwell
  /// exists to remove.
  final VoidCallback onChanged;

  final Duration dwell;

  /// Every id rendered so far. An id absent from here is an arrival.
  final Set<String> _seen = <String>{};

  /// Arrival id → the timer that will retire its marker. Membership IS
  /// freshness, so there is no second source of truth to fall out of step.
  final Map<String, Timer> _dwelling = <String, Timer>{};

  bool _primed = false;
  bool _disposed = false;

  /// Whether the first (marking-nothing) build has happened. Test seam.
  @visibleForTesting
  bool get isPrimed => _primed;

  /// The ids that should render a marker for this build.
  ///
  /// Safe to call from `build()`: it starts timers but never calls `setState`.
  Set<String> compute(Iterable<String> ids) {
    final current = ids.toSet();

    if (!_primed) {
      _primed = true;
      _seen
        ..clear()
        ..addAll(current);
      return const <String>{};
    }

    for (final id in current.difference(_seen)) {
      _dwelling.remove(id)?.cancel();
      _dwelling[id] = Timer(dwell, () => _expire(id));
    }
    _seen
      ..clear()
      ..addAll(current);

    // A row that left the list takes its marker with it — otherwise an id that
    // came back later would be "already fresh" and skip its own arrival.
    for (final id in _dwelling.keys.toList()) {
      if (!current.contains(id)) _dwelling.remove(id)!.cancel();
    }

    return _dwelling.keys.toSet();
  }

  void _expire(String id) {
    if (_disposed) return;
    if (_dwelling.remove(id) == null) return;
    onChanged();
  }

  void dispose() {
    _disposed = true;
    for (final timer in _dwelling.values) {
      timer.cancel();
    }
    _dwelling.clear();
  }
}
