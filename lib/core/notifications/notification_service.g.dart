// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'notification_service.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// keepAlive: the OS's pending alarms are process-independent state, so the
/// object that reconciles them must not be torn down and rebuilt with every
/// screen — and the initialization it caches (tzdata + the plugin + the channel)
/// is per-process, not per-screen.

@ProviderFor(notificationService)
final notificationServiceProvider = NotificationServiceProvider._();

/// keepAlive: the OS's pending alarms are process-independent state, so the
/// object that reconciles them must not be torn down and rebuilt with every
/// screen — and the initialization it caches (tzdata + the plugin + the channel)
/// is per-process, not per-screen.

final class NotificationServiceProvider
    extends
        $FunctionalProvider<
          NotificationService,
          NotificationService,
          NotificationService
        >
    with $Provider<NotificationService> {
  /// keepAlive: the OS's pending alarms are process-independent state, so the
  /// object that reconciles them must not be torn down and rebuilt with every
  /// screen — and the initialization it caches (tzdata + the plugin + the channel)
  /// is per-process, not per-screen.
  NotificationServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'notificationServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$notificationServiceHash();

  @$internal
  @override
  $ProviderElement<NotificationService> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  NotificationService create(Ref ref) {
    return notificationService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(NotificationService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<NotificationService>(value),
    );
  }
}

String _$notificationServiceHash() =>
    r'585c1e42ea844e71a2b76b80b165adfe2c5c8529';
