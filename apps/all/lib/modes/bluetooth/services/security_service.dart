import 'package:flutter/foundation.dart';

import 'app_database.dart';

/// The outcome of reading the stored control PIN.
///
/// Three states that used to collapse into one: a PIN is stored, the store has
/// never had one (first run), or the store could not be read at all. Only the
/// first two may fall back to the first-run default; a failed read must lock the
/// control gate rather than accept it.
class PinLookup {
  final String? value;
  final Object? error;

  const PinLookup._({this.value, this.error});

  const PinLookup.unset() : this._();
  const PinLookup.stored(String value) : this._(value: value);
  const PinLookup.failed(Object error) : this._(error: error);

  bool get isUnset => error == null && (value == null || value!.isEmpty);
  bool get isUnreadable => error != null;
}

/// Persists and verifies the local PIN that gates Control/Settings write
/// access. This is an app-side gate only — it is not transmitted to every
/// BMS brand's hardware (only JK-BMS's protocol embeds a password in the
/// write frame itself), so a correct PIN here means "this app is allowed
/// to send control commands," not "the BMS validated a password."
class SecurityService {
  static final SecurityService _instance = SecurityService._internal();
  factory SecurityService() => _instance;
  SecurityService._internal();

  final _db = AppDatabase();
  static const String _pinKey = 'jkbmsr_control_pin';
  static const String defaultPin = '1234';

  /// Test-only replacement for the database read, so the unreadable branch can
  /// be exercised without a platform database.
  @visibleForTesting
  Future<String?> Function()? debugPinReader;

  /// Why the last [verifyPin] refused, or null when the read succeeded.
  ///
  /// A refused verification is always false; this says whether it was a wrong
  /// PIN or an unreadable store, which are very different things to tell the
  /// owner (and one of them was previously indistinguishable from the other).
  String? _lastVerifyError;
  String? get lastVerifyError => _lastVerifyError;

  Future<PinLookup> _lookupPin() async {
    try {
      final stored = debugPinReader != null
          ? await debugPinReader!()
          : await _db.readValue(_pinKey);
      if (stored == null || stored.isEmpty) return const PinLookup.unset();
      return PinLookup.stored(stored);
    } catch (e) {
      return PinLookup.failed(e);
    }
  }

  /// The configured PIN, or [defaultPin] when the store genuinely has no value.
  ///
  /// Throws [StateError] when the store could not be read: callers that need a
  /// best-effort value should use [verifyPin] instead, which fails closed.
  Future<String> getPin() async {
    final lookup = await _lookupPin();
    if (lookup.isUnreadable) {
      throw StateError(
          'The stored control PIN could not be read; controls stay locked.');
    }
    return lookup.value ?? defaultPin;
  }

  Future<void> setPin(String pin) async {
    await _db.setValue(_pinKey, pin);
  }

  Future<bool> verifyPin(String entered) async {
    final lookup = await _lookupPin();
    if (lookup.isUnreadable) {
      _lastVerifyError =
          'The saved control PIN could not be read, so controls stay locked. '
          'Try again.';
      return false;
    }
    _lastVerifyError = null;
    final actual = lookup.value ?? defaultPin;
    return entered == actual;
  }
}
