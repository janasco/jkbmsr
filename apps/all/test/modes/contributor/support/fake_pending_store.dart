import 'dart:io';

import 'package:jkbmsr_app/modes/contributor/services/pending_submission_store.dart';

/// An in-memory [PendingSubmissionStore] for widget tests.
///
/// The real store's file I/O does not complete under the fake clock of a widget
/// test, and the storage contract itself is covered with a real temporary
/// directory in `test/services/pending_submission_store_test.dart`. This double
/// keeps the widget tests about what the screens do: save on a retryable
/// failure, read the card back, and clear both halves on Retry or Discard.
class FakePendingSubmissionStore extends PendingSubmissionStore {
  factory FakePendingSubmissionStore({PendingSubmission? initial}) {
    final codes = InMemoryCodeStore();
    return FakePendingSubmissionStore._(initial, codes);
  }

  FakePendingSubmissionStore._(this._value, this.codeStore)
      : super(
          supportDirectory: () async => Directory.systemTemp,
          codeStore: codeStore,
        );

  final InMemoryCodeStore codeStore;
  PendingSubmission? _value;

  PendingSubmission? get value => _value;

  /// Seeds the store without going through the save path.
  void seed({required String payload, String? accountCode}) {
    final code = accountCode?.trim();
    final hasCode = code != null && code.isNotEmpty;
    codeStore.value = hasCode ? code : null;
    _value = PendingSubmission(
      payload: payload,
      createdAt: DateTime.utc(2026, 12, 4),
      hadAccountCode: hasCode,
      accountCode: hasCode ? code : null,
    );
  }

  @override
  Future<PendingSaveResult> save({
    required String payload,
    String? accountCode,
    DateTime? createdAt,
  }) async {
    final replaced = _value != null;
    final code = accountCode?.trim();
    final hasCode = code != null && code.isNotEmpty;
    codeStore.value = hasCode ? code : null;
    _value = PendingSubmission(
      payload: payload,
      createdAt: (createdAt ?? DateTime.now()).toUtc(),
      hadAccountCode: hasCode,
      accountCode: hasCode ? code : null,
    );
    return PendingSaveResult(replacedExisting: replaced);
  }

  @override
  Future<PendingSubmission?> load() async {
    final saved = _value;
    if (saved == null) return null;
    // Like the real store, the code is read from secure storage on load, so a
    // value cleared after the save reproduces a locked/unavailable keychain.
    final code = saved.hadAccountCode ? codeStore.value : null;
    return PendingSubmission(
      payload: saved.payload,
      createdAt: saved.createdAt,
      hadAccountCode: saved.hadAccountCode,
      accountCode: (code == null || code.isEmpty) ? null : code,
    );
  }

  @override
  Future<void> discard() async {
    _value = null;
    codeStore.value = null;
  }
}
