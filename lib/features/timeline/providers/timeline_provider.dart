import 'package:flutter/material.dart' show DateTimeRange;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../../core/prefs/wumi_prefs.dart';
import '../data/timeline_repository.dart';
import '../domain/timeline_entry.dart';

part 'timeline_provider.g.dart';

/// The injectable [TimelineRepository] (PAT-01). keepAlive — mirrors
/// [consentRepositoryProvider]'s convention.
@Riverpod(keepAlive: true)
TimelineRepository timelineRepository(Ref ref) =>
    TimelineRepository(ref.watch(supabaseClientProvider));

/// The immutable state of the medical-timeline surface (UI-SPEC §2).
///
/// [entries] is the current (filtered, reverse-chron) page from
/// `api_get_my_timeline`; [layout] is the persisted display layout; the
/// [typeFilters]/[dateRange]/[facilityFilter] triple is the active filter set
/// (D3-05). [reloading] pulses true while a filter re-query is in flight (the
/// list stays visible); [actionError] carries a localized filter-query failure.
class TimelineState {
  const TimelineState({
    this.entries = const [],
    this.layout = TimelineLayout.groupedByVisit,
    this.typeFilters = const {},
    this.dateRange,
    this.facilityFilter,
    this.reloading = false,
    this.actionError,
  });

  final List<TimelineEntry> entries;
  final TimelineLayout layout;

  /// The active type filter set (empty = all types). A [Set] so the filter-bar
  /// chips toggle idempotently.
  final Set<TimelineEntryType> typeFilters;
  final DateTimeRange? dateRange;
  final String? facilityFilter;
  final bool reloading;
  final String? actionError;

  /// True when ANY filter is active — drives the removable active-filter chips.
  bool get hasActiveFilters =>
      typeFilters.isNotEmpty || dateRange != null || facilityFilter != null;

  /// The distinct facility ids present in the CURRENT entries — the source for
  /// the facility-filter bottom-sheet (only facilities the patient actually has
  /// records at are offered).
  List<String> get facilityIds => entries
      .map((e) => e.facilityId)
      .whereType<String>()
      .toSet()
      .toList(growable: false);

  TimelineState copyWith({
    List<TimelineEntry>? entries,
    TimelineLayout? layout,
    Set<TimelineEntryType>? typeFilters,
    DateTimeRange? dateRange,
    bool clearDateRange = false,
    String? facilityFilter,
    bool clearFacilityFilter = false,
    bool? reloading,
    String? actionError,
    bool clearActionError = false,
  }) {
    return TimelineState(
      entries: entries ?? this.entries,
      layout: layout ?? this.layout,
      typeFilters: typeFilters ?? this.typeFilters,
      dateRange: clearDateRange ? null : (dateRange ?? this.dateRange),
      facilityFilter:
          clearFacilityFilter ? null : (facilityFilter ?? this.facilityFilter),
      reloading: reloading ?? false,
      actionError: clearActionError ? null : (actionError ?? this.actionError),
    );
  }
}

/// Drives the medical-timeline surface (UI-SPEC §2, PAT-01): loads the caller's
/// consent-scoped timeline via [TimelineRepository], exposes the persisted
/// [setLayout] and the filter operations ([toggleTypeFilter]/[setDateRange]/
/// [setFacilityFilter]/[clearFilters], each of which re-queries the RPC). The
/// timeline is a READ-ONLY projection — there is no write path here (patient
/// self-report authoring on the four clinician-authored source tables is the
/// Phase-4 seam; the add-record sheet surfaces that honestly).
@riverpod
class TimelineNotifier extends _$TimelineNotifier {
  @override
  Future<TimelineState> build() async {
    final layout = await _loadLayout();
    // Pass every named argument explicitly (all null/default here) so the call
    // shape is IDENTICAL to the filter re-query below — a single mock stub with
    // `any(named:)` matchers then covers both the initial load and re-queries.
    final entries = await ref.watch(timelineRepositoryProvider).loadTimeline(
          errorMessage: null,
          types: null,
          range: null,
          facilityId: null,
          limit: 50,
          offset: 0,
        );
    return TimelineState(entries: entries, layout: layout);
  }

  /// Changes the display [layout] and persists it (`WumiPrefs.kTimelineLayout`,
  /// SharedPreferences — never secure storage). Layout is a CLIENT-SIDE grouping
  /// of the already-loaded entries, so no re-query is needed.
  Future<void> setLayout(TimelineLayout layout) async {
    final current = state.value;
    if (current == null) return;
    final prefs = await WumiPrefs.load();
    await prefs.setString(WumiPrefs.kTimelineLayout, layout.name);
    if (!ref.mounted) return;
    state = AsyncData(current.copyWith(layout: layout));
  }

  /// Toggles [type] in the active type-filter set and re-queries. [errorMessage]
  /// is the localized string surfaced if the re-query fails.
  Future<void> toggleTypeFilter(
    TimelineEntryType type, {
    required String errorMessage,
  }) async {
    final current = state.value;
    if (current == null) return;
    final next = Set<TimelineEntryType>.from(current.typeFilters);
    if (!next.add(type)) next.remove(type);
    await _requery(current.copyWith(typeFilters: next), errorMessage);
  }

  /// Sets (or clears, when [range] is null) the active date-range filter and
  /// re-queries.
  Future<void> setDateRange(
    DateTimeRange? range, {
    required String errorMessage,
  }) async {
    final current = state.value;
    if (current == null) return;
    await _requery(
      range == null
          ? current.copyWith(clearDateRange: true)
          : current.copyWith(dateRange: range),
      errorMessage,
    );
  }

  /// Sets (or clears, when [facilityId] is null) the active facility filter and
  /// re-queries.
  Future<void> setFacilityFilter(
    String? facilityId, {
    required String errorMessage,
  }) async {
    final current = state.value;
    if (current == null) return;
    await _requery(
      facilityId == null
          ? current.copyWith(clearFacilityFilter: true)
          : current.copyWith(facilityFilter: facilityId),
      errorMessage,
    );
  }

  /// Clears ALL active filters and re-queries the full timeline.
  Future<void> clearFilters({required String errorMessage}) async {
    final current = state.value;
    if (current == null) return;
    await _requery(
      current.copyWith(
        typeFilters: const {},
        clearDateRange: true,
        clearFacilityFilter: true,
      ),
      errorMessage,
    );
  }

  /// Re-runs the RPC with [target]'s filters, keeping the current list visible
  /// (a `reloading` pulse) so a filter change never blanks the screen. On
  /// failure the list is preserved and a localized [actionError] is set.
  Future<void> _requery(TimelineState target, String errorMessage) async {
    state = AsyncData(target.copyWith(reloading: true, clearActionError: true));
    try {
      final entries = await ref.read(timelineRepositoryProvider).loadTimeline(
            errorMessage: errorMessage,
            types: target.typeFilters.toList(growable: false),
            range: target.dateRange,
            facilityId: target.facilityFilter,
            limit: 50,
            offset: 0,
          );
      if (!ref.mounted) return;
      state = AsyncData(target.copyWith(entries: entries));
    } on TimelineException catch (e) {
      if (!ref.mounted) return;
      state = AsyncData(target.copyWith(actionError: e.message));
    }
  }

  Future<TimelineLayout> _loadLayout() async {
    final prefs = await WumiPrefs.load();
    final stored = prefs.getString(WumiPrefs.kTimelineLayout);
    if (stored == null) return TimelineLayout.groupedByVisit;
    for (final l in TimelineLayout.values) {
      if (l.name == stored) return l;
    }
    return TimelineLayout.groupedByVisit;
  }
}
