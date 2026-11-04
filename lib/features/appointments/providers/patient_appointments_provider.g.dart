// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'patient_appointments_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The patient's own appointment list (surface 1).
///
/// ## Deliberately a plain request-response provider
///
/// D7-33 scopes realtime to the PROVIDER today-view (07-13). The patient tab is
/// a list the patient opens and reads; giving it a socket would add the
/// reconnecting banner, the buffered-changes pill and the M-047 generation-token
/// machinery to a surface with no live-arrival story — a fake-live view is worse
/// than an honest static one (UI-SPEC § Realtime). It reloads on open and on
/// [refresh].
///
/// ## Where the writes are, and why they are not here
///
/// There is no `cancel` / `reschedule` method on this notifier **on purpose**.
/// Both are fired from a transient confirm sheet that is popped before the RPC
/// settles; calling an autoDispose notifier's async method from a widget that is
/// already gone is the disposed-`Ref` foot-gun (ledger **M-012** / DF-56 /
/// DF-63) — the call silently never runs, or its success is discarded. The
/// screens call the **keepAlive** [appointmentRepositoryProvider] directly and
/// then invalidate this provider, which is the shape the pharmacy inline-Accept
/// already uses (T-06-24).
///
/// autoDispose (not keepAlive) is correct here for the opposite reason: the list
/// is PHI, so it must not outlive the screen that shows it and leak across a
/// sign-out into another account's session.
/// ## Where the device reminders are re-synced, and why it is HERE
///
/// UI-SPEC 16 requires a re-sync "on every appointment-list load AND after every
/// book / reschedule / cancel". Those are not two hooks — **every write path in
/// this feature already invalidates this provider**, verified rather than
/// assumed (`grep -rn "patientAppointmentsProvider" lib/`):
///
/// | Write | Invalidation site |
/// |---|---|
/// | book | `book_appointment_screen.dart:1303` |
/// | reschedule | the same `_finish`, via the booking flow |
/// | cancel | `appointment_detail_screen.dart:180` |
///
/// So hooking [build] and [refresh] covers both halves of the rule with ONE
/// trigger. Wiring the repository's write methods as well would fire the sweep
/// twice per write for no gain — and a second, differently-timed producer of the
/// same alarms is exactly how a "deterministic id" stops being the thing that
/// prevents duplicates.
///
/// The one thing an invalidation cannot do is act before the app is killed, so
/// cancel ALSO calls `NotificationService.cancelForAppointment` directly at the
/// call site: a reminder saying "you have an appointment tomorrow" about a visit
/// the patient has already cancelled must die immediately, not at the next open.

@ProviderFor(PatientAppointments)
final patientAppointmentsProvider = PatientAppointmentsProvider._();

/// The patient's own appointment list (surface 1).
///
/// ## Deliberately a plain request-response provider
///
/// D7-33 scopes realtime to the PROVIDER today-view (07-13). The patient tab is
/// a list the patient opens and reads; giving it a socket would add the
/// reconnecting banner, the buffered-changes pill and the M-047 generation-token
/// machinery to a surface with no live-arrival story — a fake-live view is worse
/// than an honest static one (UI-SPEC § Realtime). It reloads on open and on
/// [refresh].
///
/// ## Where the writes are, and why they are not here
///
/// There is no `cancel` / `reschedule` method on this notifier **on purpose**.
/// Both are fired from a transient confirm sheet that is popped before the RPC
/// settles; calling an autoDispose notifier's async method from a widget that is
/// already gone is the disposed-`Ref` foot-gun (ledger **M-012** / DF-56 /
/// DF-63) — the call silently never runs, or its success is discarded. The
/// screens call the **keepAlive** [appointmentRepositoryProvider] directly and
/// then invalidate this provider, which is the shape the pharmacy inline-Accept
/// already uses (T-06-24).
///
/// autoDispose (not keepAlive) is correct here for the opposite reason: the list
/// is PHI, so it must not outlive the screen that shows it and leak across a
/// sign-out into another account's session.
/// ## Where the device reminders are re-synced, and why it is HERE
///
/// UI-SPEC 16 requires a re-sync "on every appointment-list load AND after every
/// book / reschedule / cancel". Those are not two hooks — **every write path in
/// this feature already invalidates this provider**, verified rather than
/// assumed (`grep -rn "patientAppointmentsProvider" lib/`):
///
/// | Write | Invalidation site |
/// |---|---|
/// | book | `book_appointment_screen.dart:1303` |
/// | reschedule | the same `_finish`, via the booking flow |
/// | cancel | `appointment_detail_screen.dart:180` |
///
/// So hooking [build] and [refresh] covers both halves of the rule with ONE
/// trigger. Wiring the repository's write methods as well would fire the sweep
/// twice per write for no gain — and a second, differently-timed producer of the
/// same alarms is exactly how a "deterministic id" stops being the thing that
/// prevents duplicates.
///
/// The one thing an invalidation cannot do is act before the app is killed, so
/// cancel ALSO calls `NotificationService.cancelForAppointment` directly at the
/// call site: a reminder saying "you have an appointment tomorrow" about a visit
/// the patient has already cancelled must die immediately, not at the next open.
final class PatientAppointmentsProvider
    extends $AsyncNotifierProvider<PatientAppointments, List<Appointment>> {
  /// The patient's own appointment list (surface 1).
  ///
  /// ## Deliberately a plain request-response provider
  ///
  /// D7-33 scopes realtime to the PROVIDER today-view (07-13). The patient tab is
  /// a list the patient opens and reads; giving it a socket would add the
  /// reconnecting banner, the buffered-changes pill and the M-047 generation-token
  /// machinery to a surface with no live-arrival story — a fake-live view is worse
  /// than an honest static one (UI-SPEC § Realtime). It reloads on open and on
  /// [refresh].
  ///
  /// ## Where the writes are, and why they are not here
  ///
  /// There is no `cancel` / `reschedule` method on this notifier **on purpose**.
  /// Both are fired from a transient confirm sheet that is popped before the RPC
  /// settles; calling an autoDispose notifier's async method from a widget that is
  /// already gone is the disposed-`Ref` foot-gun (ledger **M-012** / DF-56 /
  /// DF-63) — the call silently never runs, or its success is discarded. The
  /// screens call the **keepAlive** [appointmentRepositoryProvider] directly and
  /// then invalidate this provider, which is the shape the pharmacy inline-Accept
  /// already uses (T-06-24).
  ///
  /// autoDispose (not keepAlive) is correct here for the opposite reason: the list
  /// is PHI, so it must not outlive the screen that shows it and leak across a
  /// sign-out into another account's session.
  /// ## Where the device reminders are re-synced, and why it is HERE
  ///
  /// UI-SPEC 16 requires a re-sync "on every appointment-list load AND after every
  /// book / reschedule / cancel". Those are not two hooks — **every write path in
  /// this feature already invalidates this provider**, verified rather than
  /// assumed (`grep -rn "patientAppointmentsProvider" lib/`):
  ///
  /// | Write | Invalidation site |
  /// |---|---|
  /// | book | `book_appointment_screen.dart:1303` |
  /// | reschedule | the same `_finish`, via the booking flow |
  /// | cancel | `appointment_detail_screen.dart:180` |
  ///
  /// So hooking [build] and [refresh] covers both halves of the rule with ONE
  /// trigger. Wiring the repository's write methods as well would fire the sweep
  /// twice per write for no gain — and a second, differently-timed producer of the
  /// same alarms is exactly how a "deterministic id" stops being the thing that
  /// prevents duplicates.
  ///
  /// The one thing an invalidation cannot do is act before the app is killed, so
  /// cancel ALSO calls `NotificationService.cancelForAppointment` directly at the
  /// call site: a reminder saying "you have an appointment tomorrow" about a visit
  /// the patient has already cancelled must die immediately, not at the next open.
  PatientAppointmentsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'patientAppointmentsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$patientAppointmentsHash();

  @$internal
  @override
  PatientAppointments create() => PatientAppointments();
}

String _$patientAppointmentsHash() =>
    r'd79084cc987421e061f8d2d414734fa52d8d748f';

/// The patient's own appointment list (surface 1).
///
/// ## Deliberately a plain request-response provider
///
/// D7-33 scopes realtime to the PROVIDER today-view (07-13). The patient tab is
/// a list the patient opens and reads; giving it a socket would add the
/// reconnecting banner, the buffered-changes pill and the M-047 generation-token
/// machinery to a surface with no live-arrival story — a fake-live view is worse
/// than an honest static one (UI-SPEC § Realtime). It reloads on open and on
/// [refresh].
///
/// ## Where the writes are, and why they are not here
///
/// There is no `cancel` / `reschedule` method on this notifier **on purpose**.
/// Both are fired from a transient confirm sheet that is popped before the RPC
/// settles; calling an autoDispose notifier's async method from a widget that is
/// already gone is the disposed-`Ref` foot-gun (ledger **M-012** / DF-56 /
/// DF-63) — the call silently never runs, or its success is discarded. The
/// screens call the **keepAlive** [appointmentRepositoryProvider] directly and
/// then invalidate this provider, which is the shape the pharmacy inline-Accept
/// already uses (T-06-24).
///
/// autoDispose (not keepAlive) is correct here for the opposite reason: the list
/// is PHI, so it must not outlive the screen that shows it and leak across a
/// sign-out into another account's session.
/// ## Where the device reminders are re-synced, and why it is HERE
///
/// UI-SPEC 16 requires a re-sync "on every appointment-list load AND after every
/// book / reschedule / cancel". Those are not two hooks — **every write path in
/// this feature already invalidates this provider**, verified rather than
/// assumed (`grep -rn "patientAppointmentsProvider" lib/`):
///
/// | Write | Invalidation site |
/// |---|---|
/// | book | `book_appointment_screen.dart:1303` |
/// | reschedule | the same `_finish`, via the booking flow |
/// | cancel | `appointment_detail_screen.dart:180` |
///
/// So hooking [build] and [refresh] covers both halves of the rule with ONE
/// trigger. Wiring the repository's write methods as well would fire the sweep
/// twice per write for no gain — and a second, differently-timed producer of the
/// same alarms is exactly how a "deterministic id" stops being the thing that
/// prevents duplicates.
///
/// The one thing an invalidation cannot do is act before the app is killed, so
/// cancel ALSO calls `NotificationService.cancelForAppointment` directly at the
/// call site: a reminder saying "you have an appointment tomorrow" about a visit
/// the patient has already cancelled must die immediately, not at the next open.

abstract class _$PatientAppointments extends $AsyncNotifier<List<Appointment>> {
  FutureOr<List<Appointment>> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<Appointment>>, List<Appointment>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<Appointment>>, List<Appointment>>,
              AsyncValue<List<Appointment>>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}

/// One appointment, freshly read through the AUDITED detail RPC.
///
/// Family-keyed by appointment id. Invalidate it after a cancel so the detail
/// re-reads rather than re-rendering a status the server has already moved on
/// from.

@ProviderFor(appointmentDetail)
final appointmentDetailProvider = AppointmentDetailFamily._();

/// One appointment, freshly read through the AUDITED detail RPC.
///
/// Family-keyed by appointment id. Invalidate it after a cancel so the detail
/// re-reads rather than re-rendering a status the server has already moved on
/// from.

final class AppointmentDetailProvider
    extends
        $FunctionalProvider<
          AsyncValue<Appointment>,
          Appointment,
          FutureOr<Appointment>
        >
    with $FutureModifier<Appointment>, $FutureProvider<Appointment> {
  /// One appointment, freshly read through the AUDITED detail RPC.
  ///
  /// Family-keyed by appointment id. Invalidate it after a cancel so the detail
  /// re-reads rather than re-rendering a status the server has already moved on
  /// from.
  AppointmentDetailProvider._({
    required AppointmentDetailFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'appointmentDetailProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$appointmentDetailHash();

  @override
  String toString() {
    return r'appointmentDetailProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<Appointment> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<Appointment> create(Ref ref) {
    final argument = this.argument as String;
    return appointmentDetail(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is AppointmentDetailProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$appointmentDetailHash() => r'10b38e733322071bf609a36c74676cbd43ecf6c2';

/// One appointment, freshly read through the AUDITED detail RPC.
///
/// Family-keyed by appointment id. Invalidate it after a cancel so the detail
/// re-reads rather than re-rendering a status the server has already moved on
/// from.

final class AppointmentDetailFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<Appointment>, String> {
  AppointmentDetailFamily._()
    : super(
        retry: null,
        name: r'appointmentDetailProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// One appointment, freshly read through the AUDITED detail RPC.
  ///
  /// Family-keyed by appointment id. Invalidate it after a cancel so the detail
  /// re-reads rather than re-rendering a status the server has already moved on
  /// from.

  AppointmentDetailProvider call(String appointmentId) =>
      AppointmentDetailProvider._(argument: appointmentId, from: this);

  @override
  String toString() => r'appointmentDetailProvider';
}

/// WHO and WHERE for every row currently in the patient's list — **DF-111**.
///
/// ## Why it is a SEPARATE provider rather than fields on [Appointment]
///
/// The labels come from a different read (`api_get_appointment_labels`, `…0122`)
/// with a different failure mode. Folding them into the DTO would make a failed
/// LABEL read blank the whole list, when the honest answer is the list 07-11
/// already ships — time, status, purpose, markers — with no name. So the screens
/// treat a missing or failed label as "render the row without a name", which is
/// the same thing they did before this provider existed.
///
/// It `watch`es the list provider, so it re-reads whenever the list does and can
/// never describe a row the list no longer holds.

@ProviderFor(patientAppointmentLabels)
final patientAppointmentLabelsProvider = PatientAppointmentLabelsProvider._();

/// WHO and WHERE for every row currently in the patient's list — **DF-111**.
///
/// ## Why it is a SEPARATE provider rather than fields on [Appointment]
///
/// The labels come from a different read (`api_get_appointment_labels`, `…0122`)
/// with a different failure mode. Folding them into the DTO would make a failed
/// LABEL read blank the whole list, when the honest answer is the list 07-11
/// already ships — time, status, purpose, markers — with no name. So the screens
/// treat a missing or failed label as "render the row without a name", which is
/// the same thing they did before this provider existed.
///
/// It `watch`es the list provider, so it re-reads whenever the list does and can
/// never describe a row the list no longer holds.

final class PatientAppointmentLabelsProvider
    extends
        $FunctionalProvider<
          AsyncValue<Map<String, AppointmentLabel>>,
          Map<String, AppointmentLabel>,
          FutureOr<Map<String, AppointmentLabel>>
        >
    with
        $FutureModifier<Map<String, AppointmentLabel>>,
        $FutureProvider<Map<String, AppointmentLabel>> {
  /// WHO and WHERE for every row currently in the patient's list — **DF-111**.
  ///
  /// ## Why it is a SEPARATE provider rather than fields on [Appointment]
  ///
  /// The labels come from a different read (`api_get_appointment_labels`, `…0122`)
  /// with a different failure mode. Folding them into the DTO would make a failed
  /// LABEL read blank the whole list, when the honest answer is the list 07-11
  /// already ships — time, status, purpose, markers — with no name. So the screens
  /// treat a missing or failed label as "render the row without a name", which is
  /// the same thing they did before this provider existed.
  ///
  /// It `watch`es the list provider, so it re-reads whenever the list does and can
  /// never describe a row the list no longer holds.
  PatientAppointmentLabelsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'patientAppointmentLabelsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$patientAppointmentLabelsHash();

  @$internal
  @override
  $FutureProviderElement<Map<String, AppointmentLabel>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<Map<String, AppointmentLabel>> create(Ref ref) {
    return patientAppointmentLabels(ref);
  }
}

String _$patientAppointmentLabelsHash() =>
    r'c4667946a29fe8cc8e9c4ed546b8ef1a62aad3a8';

/// The patient's reminder lead times (D7-23) — surface 9's state.
///
/// autoDispose, like the list: it is read by one settings screen and there is no
/// reason for it to outlive it. The WRITE goes through the keepAlive repository
/// and the notifier only adopts the server's normalised answer, so nothing here
/// is a second source of truth about what the account holds.
/// Deliberately takes NO argument. An `errorMessage` parameter would make this a
/// FAMILY, and every other reader (the detail screen's cancel sweep) would then
/// have to invent the same key to reach the same state — a family whose argument
/// is only ever one value is a footgun, not a feature. The screen renders its own
/// failure copy from [asyncReadFailed], which is where that copy belongs.

@ProviderFor(ReminderPreferences)
final reminderPreferencesProvider = ReminderPreferencesProvider._();

/// The patient's reminder lead times (D7-23) — surface 9's state.
///
/// autoDispose, like the list: it is read by one settings screen and there is no
/// reason for it to outlive it. The WRITE goes through the keepAlive repository
/// and the notifier only adopts the server's normalised answer, so nothing here
/// is a second source of truth about what the account holds.
/// Deliberately takes NO argument. An `errorMessage` parameter would make this a
/// FAMILY, and every other reader (the detail screen's cancel sweep) would then
/// have to invent the same key to reach the same state — a family whose argument
/// is only ever one value is a footgun, not a feature. The screen renders its own
/// failure copy from [asyncReadFailed], which is where that copy belongs.
final class ReminderPreferencesProvider
    extends $AsyncNotifierProvider<ReminderPreferences, List<int>> {
  /// The patient's reminder lead times (D7-23) — surface 9's state.
  ///
  /// autoDispose, like the list: it is read by one settings screen and there is no
  /// reason for it to outlive it. The WRITE goes through the keepAlive repository
  /// and the notifier only adopts the server's normalised answer, so nothing here
  /// is a second source of truth about what the account holds.
  /// Deliberately takes NO argument. An `errorMessage` parameter would make this a
  /// FAMILY, and every other reader (the detail screen's cancel sweep) would then
  /// have to invent the same key to reach the same state — a family whose argument
  /// is only ever one value is a footgun, not a feature. The screen renders its own
  /// failure copy from [asyncReadFailed], which is where that copy belongs.
  ReminderPreferencesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'reminderPreferencesProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$reminderPreferencesHash();

  @$internal
  @override
  ReminderPreferences create() => ReminderPreferences();
}

String _$reminderPreferencesHash() =>
    r'c5439d4bd9e5a8cbdf818ddf6ecaa38bbc46c630';

/// The patient's reminder lead times (D7-23) — surface 9's state.
///
/// autoDispose, like the list: it is read by one settings screen and there is no
/// reason for it to outlive it. The WRITE goes through the keepAlive repository
/// and the notifier only adopts the server's normalised answer, so nothing here
/// is a second source of truth about what the account holds.
/// Deliberately takes NO argument. An `errorMessage` parameter would make this a
/// FAMILY, and every other reader (the detail screen's cancel sweep) would then
/// have to invent the same key to reach the same state — a family whose argument
/// is only ever one value is a footgun, not a feature. The screen renders its own
/// failure copy from [asyncReadFailed], which is where that copy belongs.

abstract class _$ReminderPreferences extends $AsyncNotifier<List<int>> {
  FutureOr<List<int>> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<List<int>>, List<int>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<int>>, List<int>>,
              AsyncValue<List<int>>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}

/// Which rung of the D7-39 permission ladder this device is on.
///
/// A provider rather than widget state because it is re-read after every prompt
/// AND after the app returns from system settings — the exact-alarm "prompt" is
/// a settings SCREEN, so the answer changes while this app is in the background
/// and cannot be inferred from the call that opened it.

@ProviderFor(reminderPermission)
final reminderPermissionProvider = ReminderPermissionProvider._();

/// Which rung of the D7-39 permission ladder this device is on.
///
/// A provider rather than widget state because it is re-read after every prompt
/// AND after the app returns from system settings — the exact-alarm "prompt" is
/// a settings SCREEN, so the answer changes while this app is in the background
/// and cannot be inferred from the call that opened it.

final class ReminderPermissionProvider
    extends
        $FunctionalProvider<
          AsyncValue<ReminderPermission>,
          ReminderPermission,
          FutureOr<ReminderPermission>
        >
    with
        $FutureModifier<ReminderPermission>,
        $FutureProvider<ReminderPermission> {
  /// Which rung of the D7-39 permission ladder this device is on.
  ///
  /// A provider rather than widget state because it is re-read after every prompt
  /// AND after the app returns from system settings — the exact-alarm "prompt" is
  /// a settings SCREEN, so the answer changes while this app is in the background
  /// and cannot be inferred from the call that opened it.
  ReminderPermissionProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'reminderPermissionProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$reminderPermissionHash();

  @$internal
  @override
  $FutureProviderElement<ReminderPermission> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<ReminderPermission> create(Ref ref) {
    return reminderPermission(ref);
  }
}

String _$reminderPermissionHash() =>
    r'a0e170e2ddc03614a7ec45f4176b604e6e848561';

/// WHO and WHERE for ONE appointment — the detail screen's half of DF-111.
///
/// Returns null when the server returned no entry for this id, which is a normal
/// outcome (`…0122` omits an id the caller may not see rather than answering with
/// nulls — no existence oracle).

@ProviderFor(appointmentLabel)
final appointmentLabelProvider = AppointmentLabelFamily._();

/// WHO and WHERE for ONE appointment — the detail screen's half of DF-111.
///
/// Returns null when the server returned no entry for this id, which is a normal
/// outcome (`…0122` omits an id the caller may not see rather than answering with
/// nulls — no existence oracle).

final class AppointmentLabelProvider
    extends
        $FunctionalProvider<
          AsyncValue<AppointmentLabel?>,
          AppointmentLabel?,
          FutureOr<AppointmentLabel?>
        >
    with
        $FutureModifier<AppointmentLabel?>,
        $FutureProvider<AppointmentLabel?> {
  /// WHO and WHERE for ONE appointment — the detail screen's half of DF-111.
  ///
  /// Returns null when the server returned no entry for this id, which is a normal
  /// outcome (`…0122` omits an id the caller may not see rather than answering with
  /// nulls — no existence oracle).
  AppointmentLabelProvider._({
    required AppointmentLabelFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'appointmentLabelProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$appointmentLabelHash();

  @override
  String toString() {
    return r'appointmentLabelProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<AppointmentLabel?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<AppointmentLabel?> create(Ref ref) {
    final argument = this.argument as String;
    return appointmentLabel(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is AppointmentLabelProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$appointmentLabelHash() => r'dc5722bd30d76fcc2994143a012d88e5af227e20';

/// WHO and WHERE for ONE appointment — the detail screen's half of DF-111.
///
/// Returns null when the server returned no entry for this id, which is a normal
/// outcome (`…0122` omits an id the caller may not see rather than answering with
/// nulls — no existence oracle).

final class AppointmentLabelFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<AppointmentLabel?>, String> {
  AppointmentLabelFamily._()
    : super(
        retry: null,
        name: r'appointmentLabelProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// WHO and WHERE for ONE appointment — the detail screen's half of DF-111.
  ///
  /// Returns null when the server returned no entry for this id, which is a normal
  /// outcome (`…0122` omits an id the caller may not see rather than answering with
  /// nulls — no existence oracle).

  AppointmentLabelProvider call(String appointmentId) =>
      AppointmentLabelProvider._(argument: appointmentId, from: this);

  @override
  String toString() => r'appointmentLabelProvider';
}
