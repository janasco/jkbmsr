import 'package:flutter/foundation.dart';

import '../app/navigator_key.dart';
import '../widgets/shared/design_system/components.dart';
import 'auth_store.dart';
import 'biometric_relogin.dart';

/// Fires when APIClient sees a 401 "Unauthorized" from an already-signed-in
/// call — i.e. the server has stopped honoring this device's token (it
/// expired, or was invalidated by a sign-out-everywhere elsewhere). Without
/// this, a dead token used to fail silently: periodic dashboard polling
/// swallows errors so the UI just froze on stale data with zero indication,
/// and the only way back in was force-closing the app.
///
/// A 401 is not the same thing as the idle timeout. An active user can hit it
/// simply because the server-side JWT aged out, so the biometric quick-unlock
/// the idle path already uses is tried here too. Only the idle path may say
/// "signed out due to inactivity"; a 401 says the session expired.
class SessionExpiryHandler {
  static bool _handling = false;

  /// Injected in tests so the biometric prompt and platform keychain are not
  /// required. Defaults to the real quick-unlock flow.
  @visibleForTesting
  static Future<bool> Function() relogin = () => BiometricRelogin.attempt();

  /// Injected in tests to observe the copy shown to the user. The default
  /// needs a navigator context, which tests do not have.
  @visibleForTesting
  static void Function(String message, {required bool isError}) showMessage =
      showDefaultMessage;

  static void showDefaultMessage(String message, {required bool isError}) {
    final context = jkbmsrNavigatorKey.currentContext;
    if (context != null) {
      JKBMSRToast.show(context, message, isError: isError);
    }
  }

  static Future<void> handle({bool fromIdleTimeout = false}) async {
    if (_handling) return;
    _handling = true;
    try {
      final hadSession = await AuthStore.instance.hasToken();
      if (!hadSession) return;

      // Try the same silent re-login the idle path uses. A successful
      // exchange saves a fresh token, so an active user is never bounced to
      // the login screen just because the server rotated the session.
      final reauthenticated = await relogin();
      if (reauthenticated) return;

      await AuthStore.instance.clearUser();

      showMessage(
        fromIdleTimeout
            ? "You've been signed out due to inactivity. Please log in again."
            : 'Your session expired. Please log in again.',
        isError: true,
      );
    } finally {
      _handling = false;
    }
  }
}
