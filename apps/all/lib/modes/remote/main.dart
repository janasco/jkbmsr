import 'dart:async';

import 'package:flutter/material.dart';
import 'app/router.dart';
import 'app/theme_controller.dart';
import 'features/security/cloned_instance_screen.dart';
import 'services/auth_store.dart';
import 'services/biometric_auth_service.dart';
import 'services/biometric_relogin.dart';
import 'services/clone_guard_service.dart';
import 'services/notification_service.dart';
import 'services/play_update_coordinator.dart';
import 'widgets/shared/design_system/theme.dart';
import 'widgets/shared/design_system/components.dart';
import 'widgets/app_update_prompt.dart';

late final ThemeController themeController;

bool _remotePrepared = false;

/// Loads the Remote mode's state. Returns true when this process is a cloned
/// app instance, in which case the caller must show ClonedInstanceScreen and
/// never touch auth storage, Firebase, or the router.
Future<bool> _prepareRemoteMode() async {
  // Checked before anything else initializes: a cloned instance shouldn't
  // touch auth storage, Firebase, or the real router at all.
  if (await CloneGuardService.isClonedInstance()) {
    return true;
  }

  if (!_remotePrepared) {
    themeController = await ThemeController.load();
    // Firebase Crashlytics was removed: its component failed to register on this
    // AGP 9 / R8 build ("FirebaseCrashlytics component is not present"), which
    // made Firebase.initializeApp() throw and took FCM down with it. Crash
    // reporting can be re-added once that's resolved — push must not depend on it.
    await NotificationService.instance.initializeFirebase();
    _remotePrepared = true;
  }

  await AuthStore.instance.load();
  // Catches the case where the app was killed (not just backgrounded) while
  // past the idle timeout — didChangeAppLifecycleState alone only fires for
  // an app that's still alive to receive the resume callback. If the timeout
  // did lapse (session wiped server-side a while back), go straight for the
  // biometric re-login so a cold launch right after a long absence is one
  // fingerprint instead of re-typing the password.
  final timedOut = await AuthStore.instance.enforceIdleTimeout();
  if (timedOut) {
    await BiometricRelogin.attempt();
  }

  // Register/refresh the FCM token when entering Remote mode for a signed-in
  // user, so alert push doesn't depend on remembering to toggle a switch in
  // Settings. ensureRegistered() also asks for the OS notification permission,
  // which Android 13+ requires before anything can be shown. Best-effort:
  // failures are recorded in NotificationService.lastPushError and surfaced
  // the next time the user touches the notification switches.
  if (NotificationService.instance.isFirebaseReady &&
      await AuthStore.instance.hasToken()) {
    unawaited(NotificationService.instance.ensureRegistered());
  }
  return false;
}

/// Entry point for the Remote (cloud monitoring) mode inside the unified app.
///
/// Cloud service initialization is deliberately deferred until this mode is
/// opened, so choosing Bluetooth or Contributor never initializes Firebase or
/// touches the account session.
class RemoteModeRoot extends StatefulWidget {
  const RemoteModeRoot({super.key});

  @override
  State<RemoteModeRoot> createState() => _RemoteModeRootState();
}

class _RemoteModeRootState extends State<RemoteModeRoot> {
  late final Future<bool> _boot = _prepareRemoteMode();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _boot,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _ModeLoadingScaffold(
            title: 'JK BMS R',
            message: 'Could not start cloud mode. Go back and try again.',
          );
        }
        if (!snapshot.hasData) {
          return const _ModeLoadingScaffold(title: 'JK BMS Remote');
        }
        if (snapshot.data == true) {
          return const ClonedInstanceScreen();
        }
        return const JKBMSRApp();
      },
    );
  }
}

class _ModeLoadingScaffold extends StatelessWidget {
  const _ModeLoadingScaffold({required this.title, this.message});

  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F131C),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(color: Color(0xFF10B981)),
            ),
            const SizedBox(height: 16),
            Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            if (message != null) ...[
              const SizedBox(height: 8),
              Text(message!, style: const TextStyle(color: Color(0xFF94A3B8))),
            ],
          ],
        ),
      ),
    );
  }
}


class JKBMSRApp extends StatefulWidget {
  const JKBMSRApp({Key? key}) : super(key: key);

  @override
  State<JKBMSRApp> createState() => _JKBMSRAppState();
}

class _JKBMSRAppState extends State<JKBMSRApp> with WidgetsBindingObserver {
  late final PlayUpdateCoordinator _updateCoordinator;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Check once per launch and again on resume, so a flexible download that
    // finished while the app was away still offers its restart. Play installs
    // update through Play's in-app flow; sideloaded copies keep the direct-APK
    // prompt.
    _updateCoordinator = PlayUpdateCoordinator(
      contextProvider: () =>
          jkbmsrRouter.routerDelegate.navigatorKey.currentContext,
      appName: 'JK BMS R',
    )..start();
    registerUpdateCoordinator(_updateCoordinator);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _updateCoordinator.checkOnLaunch(),
    );
    // Foreground pushes don't produce a system notification on their own;
    // surface them as an in-app toast instead.
    NotificationService.instance.onForegroundMessage?.listen((message) {
      final context = jkbmsrRouter.routerDelegate.navigatorKey.currentContext;
      final title = message.notification?.title;
      final body = message.notification?.body;
      if (context == null || (title == null && body == null)) return;
      JKBMSRToast.show(context, [title, body].whereType<String>().join(': '));
    });

    // A tapped push must land where the alert is, not just foreground the app
    // on whatever screen was last open. The listener also drains the message
    // that launched a terminated process.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      NotificationService.instance.listenForNotificationTaps((target) {
        jkbmsrRouter.go(target.route);
      });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unregisterUpdateCoordinator(_updateCoordinator);
    unawaited(_updateCoordinator.dispose());
    unawaited(NotificationService.instance.stopListeningForNotificationTaps());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _updateCoordinator.handleAppLifecycleState(state);
    // paused: backgrounded. inactive covers the transient iOS state (e.g. a
    // call/notification overlay) too, which is fine — enforceIdleTimeout
    // only actually signs out once idleTimeout has genuinely elapsed.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      AuthStore.instance.recordBackgrounded();
    } else if (state == AppLifecycleState.resumed) {
      _handleResume();
    }
  }

  Future<void> _handleResume() async {
    final timedOut = await AuthStore.instance.enforceIdleTimeout();
    if (timedOut) {
      // Idle timeout wiped the session (deliberate — see enforceIdleTimeout).
      // If the user opted into Biometric Unlock, re-login silently with the
      // finger/face they already approved at enable time; otherwise the
      // router's redirect to /login shows the normal form. Either way there's
      // nothing useful to do past this point this frame.
      await BiometricRelogin.attempt();
      return;
    }

    // If biometric auth is enabled and the user has a valid session,
    // prompt for biometric verification on resume
    final biometricReady = await BiometricAuthService.instance.isReady;
    if (biometricReady && await AuthStore.instance.hasToken()) {
      final authenticated = await BiometricAuthService.instance.authenticate(
        reason: 'Verify your identity to continue',
      );
      if (!authenticated && mounted) {
        // Biometric failed — sign out for security
        await AuthStore.instance.clearUser();
        // GoRouter will redirect to /login via the refreshListenable
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeController,
      builder: (context, mode, _) {
        return MaterialApp.router(
          title: 'JK BMS R',
          theme: JKBMSRTheme.lightTheme,
          darkTheme: JKBMSRTheme.darkTheme,
          themeMode: mode,
          routerConfig: jkbmsrRouter,
          debugShowCheckedModeBanner: false,
        );
      },
    );
  }
}
