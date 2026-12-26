import 'package:flutter/material.dart';

import '../services/app_update_service.dart';
import '../services/play_update_coordinator.dart';

/// Startup (and manual) update flow for JK BMS Bluetooth.
///
/// This is a thin compatibility entry point. Production holds one long-lived
/// [PlayUpdateCoordinator] so a download that finishes after this call returns
/// can still prompt; this wrapper exists for the manual path and for callers
/// that only need a one-shot check.
///
/// * A **Play-installed** copy is offered Google Play In-App Updates — a
///   flexible prompt normally, or Play's immediate full-screen flow when the
///   release is high-priority. It is never sent to the in-app APK download
///   (`SoftwareUpdateModal` / `SelfUpdate`), which Play policy forbids for a
///   Play-distributed copy.
/// * A **sideloaded** copy keeps the existing direct-APK path unchanged: the
///   `SoftwareUpdateModal` status/download screen.
/// * An **unknown** installer shows nothing.
///
/// [contextProvider] is called after the async check so the dialog always uses
/// a live context.
///
/// [manual] is set by the drawer's "Software Update" row. It changes only the
/// *nothing-to-offer* case and the once-per-session guard: a manual check reports
/// its outcome ("you're up to date", or that the source could not be reached)
/// and re-offers an update the automatic flow already showed.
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
    appName: 'JK BMS Bluetooth',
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
