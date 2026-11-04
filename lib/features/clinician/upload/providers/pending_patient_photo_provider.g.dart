// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'pending_patient_photo_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// A session-scoped hand-off for a patient photo captured at REGISTRATION (Plan 02
/// seam) but not yet uploadable — because a freshly-registered patient gives the
/// registering provider NO has_patient_access grant (D2-06 branch 2 needs an
/// in-progress encounter). The register screen STAGES the compressed bytes here
/// keyed by patient id; the clinician record screen — opened UNDER the treatment
/// grant — drains + uploads them via the same server-reserved photo pipeline.
///
/// In-memory only (never persisted): if the provider never opens the patient this
/// session, the staged photo is dropped honestly (the patient can set it themselves
/// from their profile — the other D4-09 source). No fabricated path is ever created.

@ProviderFor(PendingPatientPhotos)
final pendingPatientPhotosProvider = PendingPatientPhotosProvider._();

/// A session-scoped hand-off for a patient photo captured at REGISTRATION (Plan 02
/// seam) but not yet uploadable — because a freshly-registered patient gives the
/// registering provider NO has_patient_access grant (D2-06 branch 2 needs an
/// in-progress encounter). The register screen STAGES the compressed bytes here
/// keyed by patient id; the clinician record screen — opened UNDER the treatment
/// grant — drains + uploads them via the same server-reserved photo pipeline.
///
/// In-memory only (never persisted): if the provider never opens the patient this
/// session, the staged photo is dropped honestly (the patient can set it themselves
/// from their profile — the other D4-09 source). No fabricated path is ever created.
final class PendingPatientPhotosProvider
    extends $NotifierProvider<PendingPatientPhotos, Map<String, Uint8List>> {
  /// A session-scoped hand-off for a patient photo captured at REGISTRATION (Plan 02
  /// seam) but not yet uploadable — because a freshly-registered patient gives the
  /// registering provider NO has_patient_access grant (D2-06 branch 2 needs an
  /// in-progress encounter). The register screen STAGES the compressed bytes here
  /// keyed by patient id; the clinician record screen — opened UNDER the treatment
  /// grant — drains + uploads them via the same server-reserved photo pipeline.
  ///
  /// In-memory only (never persisted): if the provider never opens the patient this
  /// session, the staged photo is dropped honestly (the patient can set it themselves
  /// from their profile — the other D4-09 source). No fabricated path is ever created.
  PendingPatientPhotosProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pendingPatientPhotosProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pendingPatientPhotosHash();

  @$internal
  @override
  PendingPatientPhotos create() => PendingPatientPhotos();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Map<String, Uint8List> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Map<String, Uint8List>>(value),
    );
  }
}

String _$pendingPatientPhotosHash() =>
    r'c69716c0bda66c205e64d2d00eeb8c00e370ad84';

/// A session-scoped hand-off for a patient photo captured at REGISTRATION (Plan 02
/// seam) but not yet uploadable — because a freshly-registered patient gives the
/// registering provider NO has_patient_access grant (D2-06 branch 2 needs an
/// in-progress encounter). The register screen STAGES the compressed bytes here
/// keyed by patient id; the clinician record screen — opened UNDER the treatment
/// grant — drains + uploads them via the same server-reserved photo pipeline.
///
/// In-memory only (never persisted): if the provider never opens the patient this
/// session, the staged photo is dropped honestly (the patient can set it themselves
/// from their profile — the other D4-09 source). No fabricated path is ever created.

abstract class _$PendingPatientPhotos
    extends $Notifier<Map<String, Uint8List>> {
  Map<String, Uint8List> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref =
        this.ref as $Ref<Map<String, Uint8List>, Map<String, Uint8List>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Map<String, Uint8List>, Map<String, Uint8List>>,
              Map<String, Uint8List>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
