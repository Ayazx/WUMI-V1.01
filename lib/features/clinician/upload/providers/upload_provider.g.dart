// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'upload_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [UploadRepository]. keepAlive — the shared convention.

@ProviderFor(uploadRepository)
final uploadRepositoryProvider = UploadRepositoryProvider._();

/// The injectable [UploadRepository]. keepAlive — the shared convention.

final class UploadRepositoryProvider
    extends
        $FunctionalProvider<
          UploadRepository,
          UploadRepository,
          UploadRepository
        >
    with $Provider<UploadRepository> {
  /// The injectable [UploadRepository]. keepAlive — the shared convention.
  UploadRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'uploadRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$uploadRepositoryHash();

  @$internal
  @override
  $ProviderElement<UploadRepository> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  UploadRepository create(Ref ref) {
    return uploadRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(UploadRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<UploadRepository>(value),
    );
  }
}

String _$uploadRepositoryHash() => r'b8dd3236cfa8bb3725bc6bfb64382a89627794c2';

/// Drives the composition ⑨ unified attachments list (FILE-01/02). Online-only (a
/// clinical upload needs a connection, D4-32). Each picked file runs the server-
/// reserved, server-verified pipeline: (optional) compress → cap → reserve → sign →
/// upload → save; the list row transitions compressing → uploading → done/failed and
/// the whole list is seen together. The compressed bytes are held for a retry.

@ProviderFor(UploadNotifier)
final uploadProvider = UploadNotifierFamily._();

/// Drives the composition ⑨ unified attachments list (FILE-01/02). Online-only (a
/// clinical upload needs a connection, D4-32). Each picked file runs the server-
/// reserved, server-verified pipeline: (optional) compress → cap → reserve → sign →
/// upload → save; the list row transitions compressing → uploading → done/failed and
/// the whole list is seen together. The compressed bytes are held for a retry.
final class UploadNotifierProvider
    extends $NotifierProvider<UploadNotifier, UploadListState> {
  /// Drives the composition ⑨ unified attachments list (FILE-01/02). Online-only (a
  /// clinical upload needs a connection, D4-32). Each picked file runs the server-
  /// reserved, server-verified pipeline: (optional) compress → cap → reserve → sign →
  /// upload → save; the list row transitions compressing → uploading → done/failed and
  /// the whole list is seen together. The compressed bytes are held for a retry.
  UploadNotifierProvider._({
    required UploadNotifierFamily super.from,
    required UploadArgs super.argument,
  }) : super(
         retry: null,
         name: r'uploadProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$uploadNotifierHash();

  @override
  String toString() {
    return r'uploadProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  UploadNotifier create() => UploadNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(UploadListState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<UploadListState>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is UploadNotifierProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$uploadNotifierHash() => r'fcb90e84bf22a9d0ea021004ced8065b565087e2';

/// Drives the composition ⑨ unified attachments list (FILE-01/02). Online-only (a
/// clinical upload needs a connection, D4-32). Each picked file runs the server-
/// reserved, server-verified pipeline: (optional) compress → cap → reserve → sign →
/// upload → save; the list row transitions compressing → uploading → done/failed and
/// the whole list is seen together. The compressed bytes are held for a retry.

final class UploadNotifierFamily extends $Family
    with
        $ClassFamilyOverride<
          UploadNotifier,
          UploadListState,
          UploadListState,
          UploadListState,
          UploadArgs
        > {
  UploadNotifierFamily._()
    : super(
        retry: null,
        name: r'uploadProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Drives the composition ⑨ unified attachments list (FILE-01/02). Online-only (a
  /// clinical upload needs a connection, D4-32). Each picked file runs the server-
  /// reserved, server-verified pipeline: (optional) compress → cap → reserve → sign →
  /// upload → save; the list row transitions compressing → uploading → done/failed and
  /// the whole list is seen together. The compressed bytes are held for a retry.

  UploadNotifierProvider call(UploadArgs args) =>
      UploadNotifierProvider._(argument: args, from: this);

  @override
  String toString() => r'uploadProvider';
}

/// Drives the composition ⑨ unified attachments list (FILE-01/02). Online-only (a
/// clinical upload needs a connection, D4-32). Each picked file runs the server-
/// reserved, server-verified pipeline: (optional) compress → cap → reserve → sign →
/// upload → save; the list row transitions compressing → uploading → done/failed and
/// the whole list is seen together. The compressed bytes are held for a retry.

abstract class _$UploadNotifier extends $Notifier<UploadListState> {
  late final _$args = ref.$arg as UploadArgs;
  UploadArgs get args => _$args;

  UploadListState build(UploadArgs args);
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<UploadListState, UploadListState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<UploadListState, UploadListState>,
              UploadListState,
              Object?,
              Object?
            >;
    element.handleCreate(ref, () => build(_$args));
  }
}
