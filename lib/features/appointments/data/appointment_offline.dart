import 'appointment_repository.dart';
import 'availability_repository.dart';

/// True when [error] is one of the appointments feature's typed failures AND it
/// was a TRANSPORT failure — the request never reached the server.
///
/// One shared helper rather than a copy per screen (**M-006** / the founder's
/// shared-widget rule): the patient appointments tab, the booking flow and the
/// provider schedule all need exactly this test, and three private copies is
/// how they drift.
///
/// Deliberately narrow. It answers "did we fail to reach the server?", never
/// "is the device offline right now?" — by the time a banner is on screen the
/// radio may well be back. That is why the copy it selects describes what still
/// works ("you can see your saved appointments") instead of asserting a
/// connection state we are not measuring.
///
/// Returns false for a server refusal, which is the whole point: before this
/// existed, both repositories detected offline at 20 sites and then threw the
/// SAME message as a 500, so the distinction was computed and discarded.
bool isOfflineFailure(Object? error) => switch (error) {
  AppointmentException(isOffline: true) => true,
  AvailabilityException(isOffline: true) => true,
  _ => false,
};
