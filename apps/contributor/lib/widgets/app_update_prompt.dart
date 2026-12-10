import 'package:flutter/material.dart';

import '../services/app_info.dart';
import '../services/app_update_service.dart';
import '../services/play_update_coordinator.dart';

/// Startup update flow for JK BMS Contributor.
///
/// This is a thin compatibility entry point. Production holds one long-lived
/// [PlayUpdateCoordinator] so a download that finishes after this call returns
/// can still prompt; this wrapper exists for callers that only need a one-shot
/// check.
///
/// Contributor is distributed only through Google Play, so there is no APK
/// path: a Play-installed copy is offered Google Play In-App Updates (flexible
/// normally, or Play's immediate full-screen flow when the release is
/// high-priority), and any other install does nothing.
///
/// [contextProvider] is called after the async check so the dialog always uses
/// a live context.
Future<void> promptForAppUpdate({
  required BuildContext? Function() contextProvider,
  AppUpdateService? service,
  bool manual = false,
}) {
  // One coordinator per app session. A second one would watch the same Play
  // download and could prompt twice; main() registers its instance here.
  final active = activeUpdateCoordinator;
  if (active != null) {
    return manual ? active.checkManually() : active.checkOnLaunch();
  }
  // A caller with no app (a test, or a one-shot surface) still needs a check.
  // This instance is disposed when the check finishes, so it cannot leak a
  // Play stream subscription.
  final oneShot = PlayUpdateCoordinator(
    service: service,
    contextProvider: contextProvider,
    appName: AppInfo.appName,
  )..start();
  return (manual ? oneShot.checkManually() : oneShot.checkOnLaunch())
      .whenComplete(oneShot.dispose);
}

/// The coordinator owned by the running app. Set in main(), cleared on dispose.
PlayUpdateCoordinator? activeUpdateCoordinator;

void registerUpdateCoordinator(PlayUpdateCoordinator coordinator) {
  activeUpdateCoordinator = coordinator;
}

void unregisterUpdateCoordinator(PlayUpdateCoordinator coordinator) {
  if (identical(activeUpdateCoordinator, coordinator)) {
    activeUpdateCoordinator = null;
  }
}
