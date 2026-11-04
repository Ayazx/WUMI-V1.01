import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/features/clinician/upload/data/upload_repository.dart';
import 'package:wumi_health/features/clinician/upload/domain/attachment_upload.dart';
import 'package:wumi_health/features/clinician/upload/providers/upload_provider.dart';

// Quick task 260709-9sm Task 2 (TDD) — proves the View-files client logic at the
// notifier layer (mirrors worklist_test.dart's ProviderContainer convention):
//   • UploadNotifier.build loads the encounter's already-saved attachments (via the
//     mocked repository) and seeds them as done (✓) rows carrying their attachmentIds
//     — the "re-entry shows empty" defect is fixed.
//   • A newly-uploaded file whose server attachmentId equals an already-listed row's
//     id collapses onto that row (deduped by attachmentId) — the list never doubles.
// The repository is mocked (mocktail) — no live Supabase / network.

class _FakeUploadRepo extends Mock implements UploadRepository {}

AttachmentUpload _existing(String id, String name, UploadCategory cat, int size) =>
    AttachmentUpload(
      id: id,
      fileName: name,
      category: cat,
      status: UploadStatus.done,
      sizeBytes: size,
      attachmentId: id,
    );

void main() {
  late _FakeUploadRepo repo;

  final existing = [
    _existing('att-1', 'cbc-report.pdf', UploadCategory.report, 84213),
    _existing('att-2', 'x-ray.jpg', UploadCategory.scan, 41027),
  ];

  const args = (encounterId: 'enc-1', patientId: 'pat-1');

  setUpAll(() {
    registerFallbackValue(Uint8List(0));
  });

  setUp(() {
    repo = _FakeUploadRepo();
    when(() => repo.listEncounterAttachments(any()))
        .thenAnswer((_) async => existing);
  });

  ProviderContainer makeContainer() {
    final c = ProviderContainer(overrides: [
      uploadRepositoryProvider.overrideWithValue(repo),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  test('build() loads the encounter\'s existing attachments as done rows', () async {
    final c = makeContainer();
    // Hold a subscription so the autoDispose notifier survives + its microtask loader runs.
    c.listen(uploadProvider(args), (_, __) {}, fireImmediately: true);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final state = c.read(uploadProvider(args));
    expect(state.uploads, hasLength(2));
    expect(state.uploads.every((u) => u.isDone), isTrue);
    expect(state.uploads.every((u) => u.attachmentId != null), isTrue);
    expect(state.uploads.map((u) => u.attachmentId), containsAll(['att-1', 'att-2']));
    verify(() => repo.listEncounterAttachments('enc-1')).called(1);
  });

  test('a re-uploaded file returning an EXISTING attachmentId does not duplicate the list',
      () async {
    // The upload returns att-1 — the id of an already-loaded row (server sha256 de-dupe).
    when(() => repo.uploadAttachment(
          patientId: any(named: 'patientId'),
          encounterId: any(named: 'encounterId'),
          categoryWire: any(named: 'categoryWire'),
          bytes: any(named: 'bytes'),
          mime: any(named: 'mime'),
          ext: any(named: 'ext'),
          title: any(named: 'title'),
          allowDuplicate: any(named: 'allowDuplicate'),
          precomputedSha256: any(named: 'precomputedSha256'),
        )).thenAnswer((_) async => 'att-1');

    final c = makeContainer();
    c.listen(uploadProvider(args), (_, __) {}, fireImmediately: true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(c.read(uploadProvider(args)).uploads, hasLength(2)); // sanity: existing loaded

    await c.read(uploadProvider(args).notifier).addAndUpload(
          PickedUpload(
            bytes: Uint8List.fromList(List<int>.filled(1024, 7)),
            fileName: 'cbc-report-again.pdf',
            mime: 'application/pdf',
            ext: 'pdf',
            isImage: false,
          ),
        );

    final state = c.read(uploadProvider(args));
    // The just-uploaded done row collapses onto the existing att-1 → still 2 rows,
    // att-1 present exactly once, att-2 untouched.
    expect(state.uploads, hasLength(2));
    expect(state.uploads.where((u) => u.attachmentId == 'att-1'), hasLength(1));
    expect(state.uploads.where((u) => u.attachmentId == 'att-2'), hasLength(1));
    expect(state.uploads.every((u) => u.isDone), isTrue);
  });
}
