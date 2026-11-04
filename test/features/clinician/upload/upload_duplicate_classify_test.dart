import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/clinician/upload/domain/attachment_upload.dart';
import 'package:wumi_health/features/clinician/upload/domain/upload_duplicate.dart';

// Quick task 260709-bs2 — the PURE duplicate classifier. Proves the deterministic
// precedence (exact → content → name → none), that only DONE rows count, and that a
// null-sha row can only trigger a name collision (never a false content match).

AttachmentUpload _done(String id, String name, {String? sha256}) =>
    AttachmentUpload(
      id: id,
      fileName: name,
      category: UploadCategory.report,
      status: UploadStatus.done,
      attachmentId: id,
      sha256: sha256,
    );

AttachmentUpload _inFlight(String id, String name, {String? sha256}) =>
    AttachmentUpload(
      id: id,
      fileName: name,
      category: UploadCategory.report,
      status: UploadStatus.uploading,
      sha256: sha256,
    );

void main() {
  final existing = [_done('att-1', 'cbc-report.pdf', sha256: 'SHA_A')];

  test('(a) none — matches neither name nor content', () {
    final v = classifyUpload(
      sha256: 'SHA_B',
      fileName: 'x-ray.jpg',
      existing: existing,
    );
    expect(v.kind, UploadDuplicateKind.none);
    expect(v.match, isNull);
  });

  test('(b) exactDuplicate — same content AND same name', () {
    final v = classifyUpload(
      sha256: 'SHA_A',
      fileName: 'cbc-report.pdf',
      existing: existing,
    );
    expect(v.kind, UploadDuplicateKind.exactDuplicate);
    expect(v.match?.id, 'att-1');
  });

  test('(b2) exactDuplicate — name is normalized (case + whitespace)', () {
    final v = classifyUpload(
      sha256: 'SHA_A',
      fileName: '  CBC-Report.PDF  ',
      existing: existing,
    );
    expect(v.kind, UploadDuplicateKind.exactDuplicate);
    expect(v.match?.id, 'att-1');
  });

  test('(c) contentDuplicate — same content, different name', () {
    final v = classifyUpload(
      sha256: 'SHA_A',
      fileName: 'renamed-copy.pdf',
      existing: existing,
    );
    expect(v.kind, UploadDuplicateKind.contentDuplicate);
    expect(v.match?.id, 'att-1');
  });

  test('(d) nameCollision — same name, different content', () {
    final v = classifyUpload(
      sha256: 'SHA_DIFFERENT',
      fileName: 'cbc-report.pdf',
      existing: existing,
    );
    expect(v.kind, UploadDuplicateKind.nameCollision);
    expect(v.match?.id, 'att-1');
  });

  test('(e) a non-done (in-flight) row is ignored', () {
    final v = classifyUpload(
      sha256: 'SHA_A',
      fileName: 'cbc-report.pdf',
      existing: [_inFlight('u-1', 'cbc-report.pdf', sha256: 'SHA_A')],
    );
    expect(v.kind, UploadDuplicateKind.none);
    expect(v.match, isNull);
  });

  test('(f) a null-sha existing row can only yield a name collision', () {
    final nullSha = [_done('att-9', 'cbc-report.pdf')];
    // Same name → nameCollision (NOT a false content match on a null digest).
    final collide = classifyUpload(
      sha256: 'SHA_A',
      fileName: 'cbc-report.pdf',
      existing: nullSha,
    );
    expect(collide.kind, UploadDuplicateKind.nameCollision);
    expect(collide.match?.id, 'att-9');
    // Different name → none (a null-sha row can never content-match).
    final noMatch = classifyUpload(
      sha256: 'SHA_A',
      fileName: 'different.pdf',
      existing: nullSha,
    );
    expect(noMatch.kind, UploadDuplicateKind.none);
  });

  test('(g) content precedence — content match beats a name-only match', () {
    final v = classifyUpload(
      sha256: 'SHA_A',
      fileName: 'clash.pdf',
      existing: [
        _done('name-row', 'clash.pdf', sha256: 'SHA_OTHER'), // name-only match
        _done('content-row', 'elsewhere.pdf', sha256: 'SHA_A'), // content match
      ],
    );
    expect(v.kind, UploadDuplicateKind.contentDuplicate);
    expect(v.match?.id, 'content-row');
  });
}
