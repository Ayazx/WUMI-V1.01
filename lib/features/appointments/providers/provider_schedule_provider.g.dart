// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'provider_schedule_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The FACILITY's IANA zone, taken from a payload rather than guessed.
///
/// Every non-today read has to name its own range bounds (`…0116` defaults to
/// the facility day only when BOTH are omitted), and the bounds of "28 July at
/// this clinic" are a zone question. No shipped read path discloses
/// `facilities.timezone` directly — but `api_get_provider_schedule` returns it,
/// so the TODAY read is the source and this provider just carries it forward.
/// That is deliberately not a second read: reusing the one already made costs
/// no round trip and, more importantly, no second `authz.audit_log` row.
///
/// Falls back to the formatter's UTC fallback when there is no target at all,
/// which is a state with nothing to render anyway.

@ProviderFor(scheduleZone)
final scheduleZoneProvider = ScheduleZoneProvider._();

/// The FACILITY's IANA zone, taken from a payload rather than guessed.
///
/// Every non-today read has to name its own range bounds (`…0116` defaults to
/// the facility day only when BOTH are omitted), and the bounds of "28 July at
/// this clinic" are a zone question. No shipped read path discloses
/// `facilities.timezone` directly — but `api_get_provider_schedule` returns it,
/// so the TODAY read is the source and this provider just carries it forward.
/// That is deliberately not a second read: reusing the one already made costs
/// no round trip and, more importantly, no second `authz.audit_log` row.
///
/// Falls back to the formatter's UTC fallback when there is no target at all,
/// which is a state with nothing to render anyway.

final class ScheduleZoneProvider
    extends $FunctionalProvider<AsyncValue<String>, String, FutureOr<String>>
    with $FutureModifier<String>, $FutureProvider<String> {
  /// The FACILITY's IANA zone, taken from a payload rather than guessed.
  ///
  /// Every non-today read has to name its own range bounds (`…0116` defaults to
  /// the facility day only when BOTH are omitted), and the bounds of "28 July at
  /// this clinic" are a zone question. No shipped read path discloses
  /// `facilities.timezone` directly — but `api_get_provider_schedule` returns it,
  /// so the TODAY read is the source and this provider just carries it forward.
  /// That is deliberately not a second read: reusing the one already made costs
  /// no round trip and, more importantly, no second `authz.audit_log` row.
  ///
  /// Falls back to the formatter's UTC fallback when there is no target at all,
  /// which is a state with nothing to render anyway.
  ScheduleZoneProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'scheduleZoneProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$scheduleZoneHash();

  @$internal
  @override
  $FutureProviderElement<String> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<String> create(Ref ref) {
    return scheduleZone(ref);
  }
}

String _$scheduleZoneHash() => r'be4242a66b049c1c7f17f67c6bbd16601c8ba106';

/// The availability-editor snapshot, read by the SCHEDULE so it can tell a day
/// CLOSED by an override from a weekday that simply has no hours (D7-01b).
///
/// The schedule's own two reads cannot answer that question: `…0115` returns
/// resolved WINDOWS, and a closed day resolves to none — indistinguishable from
/// a weekend. `api_get_availability_editor` (`…0124`) is the only shipped read
/// that discloses the override itself, and it discloses the `overrides` list
/// ABOVE its edit gate (`…0124:166-183`, outside the `IF v_can_edit` blocks
/// that guard `delegates` and `booked_by_date`), so a viewer who may not edit
/// still learns the day is closed.
///
/// **autoDispose (`@riverpod`), deliberately NOT the `keepAlive` of
/// [scheduleZone] beside it.** The snapshot carries a practitioner's
/// configuration and a per-day count of their patients' appointments, so it
/// must not outlive the screen or survive a sign-out — the same reason
/// [availabilityEditor] itself is autoDispose.
///
/// Resolves through [availabilityEditorTargetProvider] rather than building a
/// target by hand, so "whose calendar is on screen" keeps exactly ONE
/// definition, and this shares the editor's family cache instead of paying for
/// a second read of the same RPC.
///
/// Null is a real state (no target, or the read has not landed) and every
/// caller must degrade to "not closed" rather than assert closure.

@ProviderFor(scheduleAvailability)
final scheduleAvailabilityProvider = ScheduleAvailabilityProvider._();

/// The availability-editor snapshot, read by the SCHEDULE so it can tell a day
/// CLOSED by an override from a weekday that simply has no hours (D7-01b).
///
/// The schedule's own two reads cannot answer that question: `…0115` returns
/// resolved WINDOWS, and a closed day resolves to none — indistinguishable from
/// a weekend. `api_get_availability_editor` (`…0124`) is the only shipped read
/// that discloses the override itself, and it discloses the `overrides` list
/// ABOVE its edit gate (`…0124:166-183`, outside the `IF v_can_edit` blocks
/// that guard `delegates` and `booked_by_date`), so a viewer who may not edit
/// still learns the day is closed.
///
/// **autoDispose (`@riverpod`), deliberately NOT the `keepAlive` of
/// [scheduleZone] beside it.** The snapshot carries a practitioner's
/// configuration and a per-day count of their patients' appointments, so it
/// must not outlive the screen or survive a sign-out — the same reason
/// [availabilityEditor] itself is autoDispose.
///
/// Resolves through [availabilityEditorTargetProvider] rather than building a
/// target by hand, so "whose calendar is on screen" keeps exactly ONE
/// definition, and this shares the editor's family cache instead of paying for
/// a second read of the same RPC.
///
/// Null is a real state (no target, or the read has not landed) and every
/// caller must degrade to "not closed" rather than assert closure.

final class ScheduleAvailabilityProvider
    extends
        $FunctionalProvider<
          AsyncValue<AvailabilityEditorSnapshot?>,
          AvailabilityEditorSnapshot?,
          FutureOr<AvailabilityEditorSnapshot?>
        >
    with
        $FutureModifier<AvailabilityEditorSnapshot?>,
        $FutureProvider<AvailabilityEditorSnapshot?> {
  /// The availability-editor snapshot, read by the SCHEDULE so it can tell a day
  /// CLOSED by an override from a weekday that simply has no hours (D7-01b).
  ///
  /// The schedule's own two reads cannot answer that question: `…0115` returns
  /// resolved WINDOWS, and a closed day resolves to none — indistinguishable from
  /// a weekend. `api_get_availability_editor` (`…0124`) is the only shipped read
  /// that discloses the override itself, and it discloses the `overrides` list
  /// ABOVE its edit gate (`…0124:166-183`, outside the `IF v_can_edit` blocks
  /// that guard `delegates` and `booked_by_date`), so a viewer who may not edit
  /// still learns the day is closed.
  ///
  /// **autoDispose (`@riverpod`), deliberately NOT the `keepAlive` of
  /// [scheduleZone] beside it.** The snapshot carries a practitioner's
  /// configuration and a per-day count of their patients' appointments, so it
  /// must not outlive the screen or survive a sign-out — the same reason
  /// [availabilityEditor] itself is autoDispose.
  ///
  /// Resolves through [availabilityEditorTargetProvider] rather than building a
  /// target by hand, so "whose calendar is on screen" keeps exactly ONE
  /// definition, and this shares the editor's family cache instead of paying for
  /// a second read of the same RPC.
  ///
  /// Null is a real state (no target, or the read has not landed) and every
  /// caller must degrade to "not closed" rather than assert closure.
  ScheduleAvailabilityProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'scheduleAvailabilityProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$scheduleAvailabilityHash();

  @$internal
  @override
  $FutureProviderElement<AvailabilityEditorSnapshot?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<AvailabilityEditorSnapshot?> create(Ref ref) {
    return scheduleAvailability(ref);
  }
}

String _$scheduleAvailabilityHash() =>
    r'11f83139a4c6761ca92adf949aec584106fa7f27';

/// ONE static day of the schedule — every day that is **not** today (D7-33).
///
/// Deliberately a plain request-response provider with **no socket**: a future
/// day carries no live affordance at all (no reconnecting banner, no pill, no
/// dot), because a static day that looks live is a lie the provider would act
/// on. Pull-to-refresh is the only refresh gesture there.
///
/// autoDispose: it holds the day's appointments, which are PHI, so it must not
/// outlive the screen or survive a sign-out.

@ProviderFor(providerScheduleDay)
final providerScheduleDayProvider = ProviderScheduleDayFamily._();

/// ONE static day of the schedule — every day that is **not** today (D7-33).
///
/// Deliberately a plain request-response provider with **no socket**: a future
/// day carries no live affordance at all (no reconnecting banner, no pill, no
/// dot), because a static day that looks live is a lie the provider would act
/// on. Pull-to-refresh is the only refresh gesture there.
///
/// autoDispose: it holds the day's appointments, which are PHI, so it must not
/// outlive the screen or survive a sign-out.

final class ProviderScheduleDayProvider
    extends
        $FunctionalProvider<
          AsyncValue<ProviderScheduleDay?>,
          ProviderScheduleDay?,
          FutureOr<ProviderScheduleDay?>
        >
    with
        $FutureModifier<ProviderScheduleDay?>,
        $FutureProvider<ProviderScheduleDay?> {
  /// ONE static day of the schedule — every day that is **not** today (D7-33).
  ///
  /// Deliberately a plain request-response provider with **no socket**: a future
  /// day carries no live affordance at all (no reconnecting banner, no pill, no
  /// dot), because a static day that looks live is a lie the provider would act
  /// on. Pull-to-refresh is the only refresh gesture there.
  ///
  /// autoDispose: it holds the day's appointments, which are PHI, so it must not
  /// outlive the screen or survive a sign-out.
  ProviderScheduleDayProvider._({
    required ProviderScheduleDayFamily super.from,
    required DateTime super.argument,
  }) : super(
         retry: null,
         name: r'providerScheduleDayProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$providerScheduleDayHash();

  @override
  String toString() {
    return r'providerScheduleDayProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<ProviderScheduleDay?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<ProviderScheduleDay?> create(Ref ref) {
    final argument = this.argument as DateTime;
    return providerScheduleDay(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is ProviderScheduleDayProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$providerScheduleDayHash() =>
    r'edbe2778a6835203b658432992a2265933e4e89d';

/// ONE static day of the schedule — every day that is **not** today (D7-33).
///
/// Deliberately a plain request-response provider with **no socket**: a future
/// day carries no live affordance at all (no reconnecting banner, no pill, no
/// dot), because a static day that looks live is a lie the provider would act
/// on. Pull-to-refresh is the only refresh gesture there.
///
/// autoDispose: it holds the day's appointments, which are PHI, so it must not
/// outlive the screen or survive a sign-out.

final class ProviderScheduleDayFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<ProviderScheduleDay?>, DateTime> {
  ProviderScheduleDayFamily._()
    : super(
        retry: null,
        name: r'providerScheduleDayProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// ONE static day of the schedule — every day that is **not** today (D7-33).
  ///
  /// Deliberately a plain request-response provider with **no socket**: a future
  /// day carries no live affordance at all (no reconnecting banner, no pill, no
  /// dot), because a static day that looks live is a lie the provider would act
  /// on. Pull-to-refresh is the only refresh gesture there.
  ///
  /// autoDispose: it holds the day's appointments, which are PHI, so it must not
  /// outlive the screen or survive a sign-out.

  ProviderScheduleDayProvider call(DateTime day) =>
      ProviderScheduleDayProvider._(argument: day, from: this);

  @override
  String toString() => r'providerScheduleDayProvider';
}

/// The WEEK toggle's seven day summaries (QUAL-02 / D7-31).
///
/// **A list of day summaries, never a rendered grid.** D7-31 chose the day list
/// to keep low-end Android smooth and the founder re-confirmed it at the design
/// gate; a 7×N time grid reintroduces exactly the cost the decision avoided.
///
/// One schedule read covers the whole week (the server caps the span at 62
/// days, so 7 is comfortably inside it) and the seven free/busy grids are
/// fetched concurrently — seven sequential round trips would make the toggle
/// feel broken on a Pakistani mobile network, and `api_get_available_slots` has
/// no rate limit of its own (unlike the directory search).
///
/// The per-day counts are computed by building a real [ProviderScheduleDay] for
/// each day, so "booked", "arrived" and "free" mean exactly the same thing in
/// the week rows as they do in the day view — one definition, not two.

@ProviderFor(providerScheduleWeek)
final providerScheduleWeekProvider = ProviderScheduleWeekFamily._();

/// The WEEK toggle's seven day summaries (QUAL-02 / D7-31).
///
/// **A list of day summaries, never a rendered grid.** D7-31 chose the day list
/// to keep low-end Android smooth and the founder re-confirmed it at the design
/// gate; a 7×N time grid reintroduces exactly the cost the decision avoided.
///
/// One schedule read covers the whole week (the server caps the span at 62
/// days, so 7 is comfortably inside it) and the seven free/busy grids are
/// fetched concurrently — seven sequential round trips would make the toggle
/// feel broken on a Pakistani mobile network, and `api_get_available_slots` has
/// no rate limit of its own (unlike the directory search).
///
/// The per-day counts are computed by building a real [ProviderScheduleDay] for
/// each day, so "booked", "arrived" and "free" mean exactly the same thing in
/// the week rows as they do in the day view — one definition, not two.

final class ProviderScheduleWeekProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<ScheduleDaySummary>>,
          List<ScheduleDaySummary>,
          FutureOr<List<ScheduleDaySummary>>
        >
    with
        $FutureModifier<List<ScheduleDaySummary>>,
        $FutureProvider<List<ScheduleDaySummary>> {
  /// The WEEK toggle's seven day summaries (QUAL-02 / D7-31).
  ///
  /// **A list of day summaries, never a rendered grid.** D7-31 chose the day list
  /// to keep low-end Android smooth and the founder re-confirmed it at the design
  /// gate; a 7×N time grid reintroduces exactly the cost the decision avoided.
  ///
  /// One schedule read covers the whole week (the server caps the span at 62
  /// days, so 7 is comfortably inside it) and the seven free/busy grids are
  /// fetched concurrently — seven sequential round trips would make the toggle
  /// feel broken on a Pakistani mobile network, and `api_get_available_slots` has
  /// no rate limit of its own (unlike the directory search).
  ///
  /// The per-day counts are computed by building a real [ProviderScheduleDay] for
  /// each day, so "booked", "arrived" and "free" mean exactly the same thing in
  /// the week rows as they do in the day view — one definition, not two.
  ProviderScheduleWeekProvider._({
    required ProviderScheduleWeekFamily super.from,
    required DateTime super.argument,
  }) : super(
         retry: null,
         name: r'providerScheduleWeekProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$providerScheduleWeekHash();

  @override
  String toString() {
    return r'providerScheduleWeekProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<List<ScheduleDaySummary>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<ScheduleDaySummary>> create(Ref ref) {
    final argument = this.argument as DateTime;
    return providerScheduleWeek(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is ProviderScheduleWeekProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$providerScheduleWeekHash() =>
    r'5f050d1135ff1c0bc02c9434378f1f15ab1deb51';

/// The WEEK toggle's seven day summaries (QUAL-02 / D7-31).
///
/// **A list of day summaries, never a rendered grid.** D7-31 chose the day list
/// to keep low-end Android smooth and the founder re-confirmed it at the design
/// gate; a 7×N time grid reintroduces exactly the cost the decision avoided.
///
/// One schedule read covers the whole week (the server caps the span at 62
/// days, so 7 is comfortably inside it) and the seven free/busy grids are
/// fetched concurrently — seven sequential round trips would make the toggle
/// feel broken on a Pakistani mobile network, and `api_get_available_slots` has
/// no rate limit of its own (unlike the directory search).
///
/// The per-day counts are computed by building a real [ProviderScheduleDay] for
/// each day, so "booked", "arrived" and "free" mean exactly the same thing in
/// the week rows as they do in the day view — one definition, not two.

final class ProviderScheduleWeekFamily extends $Family
    with
        $FunctionalFamilyOverride<
          FutureOr<List<ScheduleDaySummary>>,
          DateTime
        > {
  ProviderScheduleWeekFamily._()
    : super(
        retry: null,
        name: r'providerScheduleWeekProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The WEEK toggle's seven day summaries (QUAL-02 / D7-31).
  ///
  /// **A list of day summaries, never a rendered grid.** D7-31 chose the day list
  /// to keep low-end Android smooth and the founder re-confirmed it at the design
  /// gate; a 7×N time grid reintroduces exactly the cost the decision avoided.
  ///
  /// One schedule read covers the whole week (the server caps the span at 62
  /// days, so 7 is comfortably inside it) and the seven free/busy grids are
  /// fetched concurrently — seven sequential round trips would make the toggle
  /// feel broken on a Pakistani mobile network, and `api_get_available_slots` has
  /// no rate limit of its own (unlike the directory search).
  ///
  /// The per-day counts are computed by building a real [ProviderScheduleDay] for
  /// each day, so "booked", "arrived" and "free" mean exactly the same thing in
  /// the week rows as they do in the day view — one definition, not two.

  ProviderScheduleWeekProvider call(DateTime weekStart) =>
      ProviderScheduleWeekProvider._(argument: weekStart, from: this);

  @override
  String toString() => r'providerScheduleWeekProvider';
}

/// The practitioners a nurse / receptionist can pick between at their facility.
///
/// Reuses the shipped discovery RPC (`api_search_providers`, `…0118`) in
/// `provider` mode with an EMPTY query, which is a legitimate call there: the
/// 3-character minimum applies to a NAME search only, and a facility-narrowed
/// browse deliberately carries no query (`…0118:1046`). It returns exactly the
/// doctors who publish ACTIVE hours at this facility — which is the same set
/// whose schedules are worth opening.
///
/// ⚠ It is RATE-LIMITED at 120 calls per rolling hour per caller and the budget
/// is charged before any matching work, so this is fetched once and cached for
/// the session rather than on every tab visit.

@ProviderFor(facilityPractitioners)
final facilityPractitionersProvider = FacilityPractitionersProvider._();

/// The practitioners a nurse / receptionist can pick between at their facility.
///
/// Reuses the shipped discovery RPC (`api_search_providers`, `…0118`) in
/// `provider` mode with an EMPTY query, which is a legitimate call there: the
/// 3-character minimum applies to a NAME search only, and a facility-narrowed
/// browse deliberately carries no query (`…0118:1046`). It returns exactly the
/// doctors who publish ACTIVE hours at this facility — which is the same set
/// whose schedules are worth opening.
///
/// ⚠ It is RATE-LIMITED at 120 calls per rolling hour per caller and the budget
/// is charged before any matching work, so this is fetched once and cached for
/// the session rather than on every tab visit.

final class FacilityPractitionersProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<ProviderResult>>,
          List<ProviderResult>,
          FutureOr<List<ProviderResult>>
        >
    with
        $FutureModifier<List<ProviderResult>>,
        $FutureProvider<List<ProviderResult>> {
  /// The practitioners a nurse / receptionist can pick between at their facility.
  ///
  /// Reuses the shipped discovery RPC (`api_search_providers`, `…0118`) in
  /// `provider` mode with an EMPTY query, which is a legitimate call there: the
  /// 3-character minimum applies to a NAME search only, and a facility-narrowed
  /// browse deliberately carries no query (`…0118:1046`). It returns exactly the
  /// doctors who publish ACTIVE hours at this facility — which is the same set
  /// whose schedules are worth opening.
  ///
  /// ⚠ It is RATE-LIMITED at 120 calls per rolling hour per caller and the budget
  /// is charged before any matching work, so this is fetched once and cached for
  /// the session rather than on every tab visit.
  FacilityPractitionersProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'facilityPractitionersProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$facilityPractitionersHash();

  @$internal
  @override
  $FutureProviderElement<List<ProviderResult>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<ProviderResult>> create(Ref ref) {
    return facilityPractitioners(ref);
  }
}

String _$facilityPractitionersHash() =>
    r'5064199c95cd32443c36d6020487a057011879bf';

/// WHOSE appointment each row is — **DF-114**, closed by `…0123`.
///
/// ## Why the family key is a STRING of ids rather than a day
///
/// The name read is AUDITED and writes **one `authz.audit_log` row per CALL**,
/// so the unit that must be cached is the ID SET, not the screen. Keying on the
/// ids means the audited call is made once per distinct set and re-made only
/// when the set actually changes — which is exactly when a name could be
/// missing. Keying on a DAY would silently re-audit on every realtime
/// reconcile, even when the day's appointments did not change; keying per ROW
/// would write one audit row per appointment for a single glance at a schedule.
///
/// [idsKey] is a comma-joined list of appointment ids. Callers build it with
/// [scheduleLabelKey], which SORTS — two renders of the same day in a different
/// order must be one cache entry and one audited read, not two.
///
/// A failed or absent name is NOT an error: the rows render exactly as 07-13
/// shipped them (time · status · markers · purpose) rather than blanking, so
/// this returns an empty map instead of propagating.

@ProviderFor(schedulePatientLabels)
final schedulePatientLabelsProvider = SchedulePatientLabelsFamily._();

/// WHOSE appointment each row is — **DF-114**, closed by `…0123`.
///
/// ## Why the family key is a STRING of ids rather than a day
///
/// The name read is AUDITED and writes **one `authz.audit_log` row per CALL**,
/// so the unit that must be cached is the ID SET, not the screen. Keying on the
/// ids means the audited call is made once per distinct set and re-made only
/// when the set actually changes — which is exactly when a name could be
/// missing. Keying on a DAY would silently re-audit on every realtime
/// reconcile, even when the day's appointments did not change; keying per ROW
/// would write one audit row per appointment for a single glance at a schedule.
///
/// [idsKey] is a comma-joined list of appointment ids. Callers build it with
/// [scheduleLabelKey], which SORTS — two renders of the same day in a different
/// order must be one cache entry and one audited read, not two.
///
/// A failed or absent name is NOT an error: the rows render exactly as 07-13
/// shipped them (time · status · markers · purpose) rather than blanking, so
/// this returns an empty map instead of propagating.

final class SchedulePatientLabelsProvider
    extends
        $FunctionalProvider<
          AsyncValue<Map<String, String>>,
          Map<String, String>,
          FutureOr<Map<String, String>>
        >
    with
        $FutureModifier<Map<String, String>>,
        $FutureProvider<Map<String, String>> {
  /// WHOSE appointment each row is — **DF-114**, closed by `…0123`.
  ///
  /// ## Why the family key is a STRING of ids rather than a day
  ///
  /// The name read is AUDITED and writes **one `authz.audit_log` row per CALL**,
  /// so the unit that must be cached is the ID SET, not the screen. Keying on the
  /// ids means the audited call is made once per distinct set and re-made only
  /// when the set actually changes — which is exactly when a name could be
  /// missing. Keying on a DAY would silently re-audit on every realtime
  /// reconcile, even when the day's appointments did not change; keying per ROW
  /// would write one audit row per appointment for a single glance at a schedule.
  ///
  /// [idsKey] is a comma-joined list of appointment ids. Callers build it with
  /// [scheduleLabelKey], which SORTS — two renders of the same day in a different
  /// order must be one cache entry and one audited read, not two.
  ///
  /// A failed or absent name is NOT an error: the rows render exactly as 07-13
  /// shipped them (time · status · markers · purpose) rather than blanking, so
  /// this returns an empty map instead of propagating.
  SchedulePatientLabelsProvider._({
    required SchedulePatientLabelsFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'schedulePatientLabelsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$schedulePatientLabelsHash();

  @override
  String toString() {
    return r'schedulePatientLabelsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<Map<String, String>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<Map<String, String>> create(Ref ref) {
    final argument = this.argument as String;
    return schedulePatientLabels(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is SchedulePatientLabelsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$schedulePatientLabelsHash() =>
    r'3940400fdf2c97039e58b7c7fa62d67397ec2de1';

/// WHOSE appointment each row is — **DF-114**, closed by `…0123`.
///
/// ## Why the family key is a STRING of ids rather than a day
///
/// The name read is AUDITED and writes **one `authz.audit_log` row per CALL**,
/// so the unit that must be cached is the ID SET, not the screen. Keying on the
/// ids means the audited call is made once per distinct set and re-made only
/// when the set actually changes — which is exactly when a name could be
/// missing. Keying on a DAY would silently re-audit on every realtime
/// reconcile, even when the day's appointments did not change; keying per ROW
/// would write one audit row per appointment for a single glance at a schedule.
///
/// [idsKey] is a comma-joined list of appointment ids. Callers build it with
/// [scheduleLabelKey], which SORTS — two renders of the same day in a different
/// order must be one cache entry and one audited read, not two.
///
/// A failed or absent name is NOT an error: the rows render exactly as 07-13
/// shipped them (time · status · markers · purpose) rather than blanking, so
/// this returns an empty map instead of propagating.

final class SchedulePatientLabelsFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<Map<String, String>>, String> {
  SchedulePatientLabelsFamily._()
    : super(
        retry: null,
        name: r'schedulePatientLabelsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// WHOSE appointment each row is — **DF-114**, closed by `…0123`.
  ///
  /// ## Why the family key is a STRING of ids rather than a day
  ///
  /// The name read is AUDITED and writes **one `authz.audit_log` row per CALL**,
  /// so the unit that must be cached is the ID SET, not the screen. Keying on the
  /// ids means the audited call is made once per distinct set and re-made only
  /// when the set actually changes — which is exactly when a name could be
  /// missing. Keying on a DAY would silently re-audit on every realtime
  /// reconcile, even when the day's appointments did not change; keying per ROW
  /// would write one audit row per appointment for a single glance at a schedule.
  ///
  /// [idsKey] is a comma-joined list of appointment ids. Callers build it with
  /// [scheduleLabelKey], which SORTS — two renders of the same day in a different
  /// order must be one cache entry and one audited read, not two.
  ///
  /// A failed or absent name is NOT an error: the rows render exactly as 07-13
  /// shipped them (time · status · markers · purpose) rather than blanking, so
  /// this returns an empty map instead of propagating.

  SchedulePatientLabelsProvider call(String idsKey) =>
      SchedulePatientLabelsProvider._(argument: idsKey, from: this);

  @override
  String toString() => r'schedulePatientLabelsProvider';
}
