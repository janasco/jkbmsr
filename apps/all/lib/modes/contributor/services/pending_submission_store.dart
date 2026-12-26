import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

/// A capture that could not be sent for a retryable reason (no connection, a
/// timeout, or a `5xx`) and is being kept on this phone so the donor can finish
/// the contribution they already chose to make.
///
/// The payload is the **exact document** that was posted — the same string the
/// review screen displayed — and it is stored beside a small metadata file that
/// carries the creation time and whether a Contributor code was entered. The
/// code itself is never written into the payload: it lives in [SecureCodeStore]
/// so a stored capture cannot leak an account identifier if the file is ever
/// read, shared, or included in a backup.
class PendingSubmission {
  const PendingSubmission({
    required this.payload,
    required this.createdAt,
    required this.hadAccountCode,
    this.accountCode,
  });

  /// The exact JSON document that was submitted, byte for byte.
  final String payload;

  /// When the submission was first saved, in UTC.
  final DateTime createdAt;

  /// Whether a Contributor code was entered for this capture.
  ///
  /// This is kept separately from [accountCode] because the secure store can be
  /// unavailable (a locked keychain, a restored install). In that case the code
  /// cannot be read, and a retry must say so instead of silently submitting
  /// anonymously.
  final bool hadAccountCode;

  /// The code read back from secure storage, or null when it was absent or
  /// could not be read.
  final String? accountCode;

  /// True only when a code was entered **and** it was read back successfully.
  bool get hasReadableCode =>
      hadAccountCode && accountCode != null && accountCode!.isNotEmpty;

  /// True when a code was entered but secure storage could not produce it.
  bool get isCodeUnreadable => hadAccountCode && !hasReadableCode;
}

/// The result of saving a pending submission.
class PendingSaveResult {
  const PendingSaveResult({required this.replacedExisting});

  /// True when a previously saved capture was overwritten by this one. The app
  /// keeps the newest capture and tells the donor, so a second failure cannot
  /// silently discard the first.
  final bool replacedExisting;
}

/// The account-code half of the pending submission, kept in OS secure storage.
///
/// It is an interface so a test can use an in-memory implementation without a
/// platform plugin, exactly as [ConsentStore] does for the consent record.
abstract interface class SecureCodeStore {
  Future<String?> read();

  Future<void> write(String code);

  Future<void> clear();
}

/// Production store, backed by the OS keychain / Android Keystore.
///
/// `flutter_secure_storage` 11 encrypts on Android by default, so no extra
/// options are passed. The key is versioned like the consent store's key.
class KeychainCodeStore implements SecureCodeStore {
  static const String _key = 'jkbmsr.contributor.pendingCode.v1';
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  @override
  Future<String?> read() async {
    final value = await _storage.read(key: _key);
    return (value == null || value.isEmpty) ? null : value;
  }

  @override
  Future<void> write(String code) => _storage.write(key: _key, value: code);

  @override
  Future<void> clear() => _storage.delete(key: _key);
}

/// A non-persistent code store for tests and for a widget harness that never
/// touches a platform plugin.
class InMemoryCodeStore implements SecureCodeStore {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String code) async => value = code;

  @override
  Future<void> clear() async => value = null;
}

/// Persists at most one pending submission so a retryable failure can be
/// completed from Home after the app is closed and reopened.
///
/// Layout under the app's private support directory (never a shared or
/// user-visible folder):
///
/// ```
/// <application-support>/pending_submission/payload.json   the posted document
/// <application-support>/pending_submission/meta.json      createdAt + hadCode
/// ```
///
/// `payload.json` is written with the exact bytes of the payload, so it is the
/// document itself and not a wrapper. Keeping the metadata separate is what
/// makes "the payload exactly as it would have been sent" true.
class PendingSubmissionStore {
  PendingSubmissionStore({
    Future<Directory> Function()? supportDirectory,
    SecureCodeStore? codeStore,
  })  : _supportDirectory =
            supportDirectory ?? getApplicationSupportDirectory,
        _codeStore = codeStore ?? KeychainCodeStore();

  final Future<Directory> Function() _supportDirectory;
  final SecureCodeStore _codeStore;

  static const String directoryName = 'pending_submission';
  static const String payloadFileName = 'payload.json';
  static const String metaFileName = 'meta.json';

  /// Saves [payload] as the single pending submission and replaces any earlier
  /// one. [accountCode] is written to secure storage only; it is never part of
  /// the payload file.
  ///
  /// Both files are written to temporary names first and renamed into place,
  /// with the metadata last. A kill can therefore leave a new payload beside the
  /// previous metadata; [load] detects that with the payload fingerprint and
  /// reports nothing, rather than attaching the old capture's code and date to
  /// new bytes. A payload with no metadata at all is likewise incomplete.
  Future<PendingSaveResult> save({
    required String payload,
    String? accountCode,
    DateTime? createdAt,
  }) async {
    final dir = await _directory();
    final payloadFile = File('${dir.path}/$payloadFileName');
    final metaFile = File('${dir.path}/$metaFileName');
    final payloadTemp = File('${dir.path}/$payloadFileName.tmp');
    final metaTemp = File('${dir.path}/$metaFileName.tmp');
    final replaced = await payloadFile.exists() || await metaFile.exists();

    await dir.create(recursive: true);

    final code = accountCode?.trim();
    final hadCode = code != null && code.isNotEmpty;
    final createdAtUtc = (createdAt ?? DateTime.now()).toUtc();
    Object? decoded;
    try {
      decoded = jsonDecode(payload);
    } catch (_) {
      decoded = null;
    }
    final contributionId =
        decoded is Map<String, dynamic> ? decoded['contributionId'] : null;

    // The exact string, UTF-8 encoded by writeAsString, so the file is the
    // document the uploader would put on the wire.
    await payloadTemp.writeAsString(payload, flush: true);
    await metaTemp.writeAsString(
      jsonEncode(<String, Object>{
        'schemaVersion': 1,
        'createdAt': createdAtUtc.toIso8601String(),
        'hadAccountCode': hadCode,
        if (contributionId is String) 'contributionId': contributionId,
        'payloadFingerprint': _fingerprint(payload),
      }),
      flush: true,
    );

    // Rename payload first, metadata last. If the process dies between the two
    // renames, the fingerprint in the old metadata cannot match the new payload
    // and load() returns null instead of pairing them.
    await payloadTemp.rename(payloadFile.path);
    await metaTemp.rename(metaFile.path);

    if (hadCode) {
      await _codeStore.write(code);
    } else {
      // A new anonymous capture must not inherit the previous capture's code.
      await _codeStore.clear();
    }

    return PendingSaveResult(replacedExisting: replaced);
  }

  /// Reads the pending submission, or null when there is none.
  ///
  /// A broken metadata or payload file returns null rather than throwing: the
  /// Home screen must still render, and an unreadable file must not crash the
  /// app. The files are left in place rather than deleted, because silently
  /// discarding a saved capture is exactly the failure this feature exists to
  /// prevent.
  Future<PendingSubmission?> load() async {
    try {
      final dir = await _directory();
      final payloadFile = File('${dir.path}/$payloadFileName');
      final metaFile = File('${dir.path}/$metaFileName');
      if (!await payloadFile.exists() || !await metaFile.exists()) return null;

      final payload = await payloadFile.readAsString();
      // Validate that this really is a JSON document before offering a retry.
      final decodedPayload = jsonDecode(payload);
      if (decodedPayload is! Map<String, dynamic>) return null;

      final decodedMeta = jsonDecode(await metaFile.readAsString());
      if (decodedMeta is! Map<String, dynamic>) return null;

      // A payload and a metadata file that were not written together are not a
      // capture: never pair new bytes with the previous capture's code or date.
      final fingerprint = decodedMeta['payloadFingerprint'];
      if (fingerprint is String && fingerprint != _fingerprint(payload)) {
        return null;
      }
      final metaId = decodedMeta['contributionId'];
      if (metaId is String && decodedPayload['contributionId'] != metaId) {
        return null;
      }

      final createdRaw = decodedMeta['createdAt'];
      final createdAt =
          createdRaw is String ? DateTime.tryParse(createdRaw) : null;
      if (createdAt == null) return null;

      final hadAccountCode = decodedMeta['hadAccountCode'] == true;
      String? code;
      if (hadAccountCode) {
        try {
          code = await _codeStore.read();
        } catch (_) {
          // A locked or unavailable keychain is not a reason to submit
          // anonymously; the caller sees isCodeUnreadable and keeps the capture.
          code = null;
        }
        if (code != null && code.isEmpty) code = null;
      }

      return PendingSubmission(
        payload: payload,
        createdAt: createdAt.toUtc(),
        hadAccountCode: hadAccountCode,
        accountCode: code,
      );
    } catch (_) {
      return null;
    }
  }

  /// Removes the saved capture only when it is the one with [contributionId].
  ///
  /// Used after a successful submit and by the review screen's Discard action:
  /// a sent or abandoned capture must not keep offering itself for a retry, but
  /// a *different* capture that is waiting must be left alone. Best effort: a
  /// cleanup failure must never turn a successful submit into an error.
  Future<void> discardIfContributionId(String contributionId) async {
    try {
      final pending = await load();
      if (pending == null) return;
      final decoded = jsonDecode(pending.payload);
      if (decoded is Map<String, dynamic> &&
          decoded['contributionId'] == contributionId) {
        await discard();
      }
    } catch (_) {
      // Cleanup is best effort; the capture's fate was already decided.
    }
  }

  /// Removes the saved payload, its metadata, and the stored code.
  Future<void> discard() async {
    try {
      final dir = await _directory();
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } finally {
      try {
        await _codeStore.clear();
      } catch (_) {
        // The payload is gone; a stale code alone is harmless and must not make
        // discard appear to fail.
      }
    }
  }

  Future<Directory> _directory() async =>
      Directory('${(await _supportDirectory()).path}/$directoryName');

  /// Stable, dependency-free FNV-1a (32-bit) over the UTF-8 payload.
  ///
  /// This is a pairing check between two local files, not a security primitive:
  /// it exists so a payload written by one save cannot be read beside the
  /// metadata written by another.
  static String _fingerprint(String payload) {
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(payload)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }
}
