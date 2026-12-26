import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jkbmsr_app/modes/contributor/services/pending_submission_store.dart';

/// The pending-submission store is the thing that makes a retryable failure
/// survivable across an app restart, so these tests use a real temporary
/// directory (never the app's own storage) and a fresh store instance to prove
/// the payload and the account code are actually read back.
void main() {
  late Directory support;
  late InMemoryCodeStore codes;

  setUp(() {
    support = Directory.systemTemp.createTempSync('contributor-pending-test');
    codes = InMemoryCodeStore();
  });

  tearDown(() {
    if (support.existsSync()) support.deleteSync(recursive: true);
  });

  PendingSubmissionStore store() => PendingSubmissionStore(
        supportDirectory: () async => support,
        codeStore: codes,
      );

  const payload =
      '{"schemaVersion":"1","contributionId":"c_saved","bms":{"modelName":"JK-B2A24S15P"}}';

  test('a fresh store reads the exact payload and code back', () async {
    final savedAt = DateTime.utc(2026, 12, 4, 9, 30);
    final result = await store().save(
      payload: payload,
      accountCode: 'ABCD-1234',
      createdAt: savedAt,
    );

    expect(result.replacedExisting, isFalse);

    // A different instance, as the app has after a restart.
    final loaded = await store().load();

    expect(loaded, isNotNull);
    expect(loaded!.payload, payload);
    expect(loaded.createdAt, savedAt);
    expect(loaded.hadAccountCode, isTrue);
    expect(loaded.accountCode, 'ABCD-1234');
    expect(loaded.isCodeUnreadable, isFalse);
    // The payload file is the document, not a wrapper, and never the code.
    final payloadFile = File(
      '${support.path}/${PendingSubmissionStore.directoryName}/'
      '${PendingSubmissionStore.payloadFileName}',
    );
    expect(await payloadFile.readAsString(), payload);
    expect(await payloadFile.readAsString(), isNot(contains('ABCD-1234')));
  });

  test('a new anonymous capture clears a previous capture\'s code', () async {
    await store().save(payload: payload, accountCode: 'OLD-CODE');
    expect(codes.value, 'OLD-CODE');

    await store().save(payload: '{"schemaVersion":"1","contributionId":"c_2"}');

    final loaded = await store().load();
    expect(loaded, isNotNull);
    expect(loaded!.hadAccountCode, isFalse);
    expect(loaded.accountCode, isNull);
    expect(codes.value, isNull,
        reason: 'an anonymous capture must not inherit the previous code');
  });

  test('a second save keeps the newest and says it replaced the first',
      () async {
    await store().save(payload: payload, accountCode: 'FIRST');

    final result = await store().save(
      payload: '{"schemaVersion":"1","contributionId":"c_newest"}',
      accountCode: 'SECOND',
    );

    expect(result.replacedExisting, isTrue);
    final loaded = await store().load();
    expect(loaded!.payload, contains('c_newest'));
    expect(loaded.accountCode, 'SECOND');
    expect(codes.value, 'SECOND');
  });

  test('discard removes the payload, the metadata and the code', () async {
    await store().save(payload: payload, accountCode: 'ABCD-1234');
    expect(await store().load(), isNotNull);

    await store().discard();

    expect(await store().load(), isNull);
    expect(codes.value, isNull);
    expect(
      Directory('${support.path}/${PendingSubmissionStore.directoryName}')
          .existsSync(),
      isFalse,
    );
  });

  test('a payload replaced without its metadata is not paired with it',
      () async {
    await store().save(
      payload: payload,
      accountCode: 'CODE-A',
      createdAt: DateTime.utc(2026, 12, 4, 9, 30),
    );

    // Simulate a kill after the payload was renamed into place but before the
    // metadata was: new bytes, the previous capture's code and date.
    final payloadFile = File(
      '${support.path}/${PendingSubmissionStore.directoryName}/'
      '${PendingSubmissionStore.payloadFileName}',
    );
    await payloadFile.writeAsString(
      '{"schemaVersion":"1","contributionId":"c_replaced",'
      '"bms":{"modelName":"different"}}',
      flush: true,
    );

    expect(
      await store().load(),
      isNull,
      reason: 'new payload bytes must never inherit the old capture\'s code',
    );
  });

  test('nothing saved reads as null, not an error', () async {
    expect(await store().load(), isNull);
  });

  test('a code that secure storage cannot read is reported, not guessed',
      () async {
    await store().save(payload: payload, accountCode: 'ABCD-1234');
    // The keychain is locked or the install was restored: the metadata still
    // says a code was entered, but the value is gone.
    codes.value = null;

    final loaded = await store().load();

    expect(loaded, isNotNull);
    expect(loaded!.hadAccountCode, isTrue);
    expect(loaded.accountCode, isNull);
    expect(loaded.isCodeUnreadable, isTrue);
  });

  test('the stored payload is valid JSON and keeps schemaVersion', () async {
    await store().save(payload: payload);
    final file = File(
      '${support.path}/${PendingSubmissionStore.directoryName}/'
      '${PendingSubmissionStore.payloadFileName}',
    );
    final decoded = jsonDecode(await file.readAsString());
    expect(decoded, isA<Map<String, dynamic>>());
    expect(decoded['schemaVersion'], '1');
  });
}
