import 'dart:async';

import 'package:flutter/material.dart';

import 'package:url_launcher/url_launcher.dart';

import '../widgets/shared/design_system/components.dart';
import 'app_update_service.dart';
import 'play_update_service.dart';

/// Owns the Google Play flexible-update conversation for one app session.
///
/// The old flow started a download, waited on the install-state stream, and
/// then tried to show a dialog through a [BuildContext] captured earlier. If the
/// download finished while the app was backgrounded, the screen was off, or the
/// user had navigated away, that context was no longer usable and the update
/// silently waited for the next launch. This class keeps the state instead of a
/// context:
///
///   * it checks on launch and on every resume;
///   * it resolves the context at prompt time, so the visible screen is used;
///   * it accepts a ready install from either the stream or the installStatus
///     reported by `checkForUpdate`;
///   * it offers "update available" at most once per session unless the user
///     asks manually, while a ready-to-install update can be offered again on
///     each resume until installed or deferred;
///   * it shows a non-dismissible "Installing update" screen while handing off
///     to Play, and dismisses it with an error if the hand-off fails.
///
/// Every dependency is injectable so the state machine can be driven without
/// Play, a platform channel, or a real clock.
class PlayUpdateCoordinator {
  PlayUpdateCoordinator({
    AppUpdateService? service,
    required BuildContext? Function() contextProvider,
    required this.appName,
    DateTime Function()? clock,
    Future<void> Function()? beforeComplete,
    Duration completeTimeout = const Duration(seconds: 15),
    this.minAutomaticCheckInterval = const Duration(minutes: 5),
  })  : _service = service ?? AppUpdateService(),
        _contextProvider = contextProvider,
        _clock = clock ?? DateTime.now,
        _beforeComplete = beforeComplete ?? _waitForNextFrame,
        _completeTimeout = completeTimeout {
    _sessionStartedAt = _clock();
  }

  /// Human-readable product name used in prompts.
  final String appName;

  final AppUpdateService _service;
  final BuildContext? Function() _contextProvider;
  final DateTime Function() _clock;
  final Future<void> Function() _beforeComplete;
  final Duration _completeTimeout;

  /// Automatic checks (launch and resume) are throttled; a manual check is not.
  /// Every resume is not an update check worth a network round trip.
  final Duration minAutomaticCheckInterval;
  DateTime? _lastCheckAt;

  late final DateTime _sessionStartedAt;

  /// When this coordinator's session began. Useful for tests and diagnostics
  /// and the reason the injected clock exists.
  DateTime get sessionStartedAt => _sessionStartedAt;

  StreamSubscription<PlayInstallStatus>? _installStateSub;

  bool _started = false;
  bool _foreground = true;
  bool _checking = false;
  bool _prompting = false;
  bool _availableOffered = false;
  bool _readyDeferred = false;
  bool _readyToInstall = false;
  bool _disposed = false;

  /// Begin watching Play's install-state stream.
  void start() {
    if (_started || _disposed) return;
    _started = true;
    try {
      _installStateSub = _service.playInstallStateStream.listen(
        _onInstallStatus,
        onError: (_) {},
      );
    } catch (_) {
      // No Play here (or a test binding without the plugin). The check path
      // still reports installStatus, so nothing is lost.
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _installStateSub?.cancel();
    _installStateSub = null;
  }

  /// Call from `didChangeAppLifecycleState`.
  void handleAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    switch (state) {
      case AppLifecycleState.resumed:
        _foreground = true;
        unawaited(checkOnResume());
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _foreground = false;
      case AppLifecycleState.inactive:
        break;
    }
  }

  /// Automatic check after the first frame.
  Future<void> checkOnLaunch() => _runCheck(manual: false);

  /// Automatic check when the app comes back to the foreground.
  Future<void> checkOnResume() => _runCheck(manual: false);

  /// The drawer/About "check for updates" action. Manual checks bypass the
  /// once-per-session guard; they are the user asking again.
  Future<void> checkManually() => _runCheck(manual: true);

  Future<void> _runCheck({required bool manual}) async {
    if (_disposed || _checking || _prompting) return;
    final last = _lastCheckAt;
    if (!manual &&
        !_readyToInstall &&
        last != null &&
        _clock().difference(last) < minAutomaticCheckInterval) {
      return;
    }
    _checking = true;
    try {
      final decision = await _service.check();
      if (_disposed) return;

      switch (decision.installStatus) {
        case PlayInstallStatus.downloaded:
          _readyToInstall = true;
        case PlayInstallStatus.pending:
        case PlayInstallStatus.downloading:
        case PlayInstallStatus.installing:
        case PlayInstallStatus.installed:
          // Play is already working on an update. Offering another one now
          // would fight the install that is in progress, and an installed
          // update has already applied.
          _readyToInstall = false;
          return;
        default:
          break;
      }

      if (_readyToInstall) {
        if (manual || !_readyDeferred) {
          await _promptReady(manual: manual);
        }
        return;
      }

      switch (decision.route) {
        case AppUpdateRoute.none:
          if (manual) _showNoUpdateFeedback(decision.noUpdate);
        case AppUpdateRoute.sideloadApk:
          if (manual || !_availableOffered) {
            _availableOffered = true;
            await _showSideloadPrompt(decision.version ?? '');
          }
        case AppUpdateRoute.playFlexible:
          if (manual || !_availableOffered) {
            await _promptAvailableFlexible();
          }
        case AppUpdateRoute.playImmediate:
          if (manual || !_availableOffered) {
            await _promptPlayImmediate(blocking: decision.blocking);
          }
      }
    } finally {
      _checking = false;
      _lastCheckAt = _clock();
    }
  }

  void _onInstallStatus(PlayInstallStatus status) {
    if (_disposed) return;
    switch (status) {
      case PlayInstallStatus.downloaded:
        _readyToInstall = true;
        if (_foreground) unawaited(_promptReady());
      case PlayInstallStatus.failed:
        _readyToInstall = false;
        if (_foreground) {
          _toastFromProvider(
            'The update download failed. Please try again from Google Play.',
            isError: true,
          );
        }
      case PlayInstallStatus.canceled:
        _readyToInstall = false;
      default:
        break;
    }
  }

  Future<void> _promptAvailableFlexible() async {
    final context = _contextProvider();
    if (context == null || !context.mounted) return;

    _prompting = true;
    _availableOffered = true;
    try {
      final start = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Update available'),
          content: Text(
              'A new version of $appName is available. Update now for the '
              'latest fixes and features.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Later')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Update')),
          ],
        ),
      );
      if (_disposed || start != true) {
        _maybePromptReadyAfterPrompt();
        return;
      }

      final PlayUpdateResult result;
      try {
        result = await _service.startFlexibleUpdate();
      } catch (_) {
        _toastFromProvider(
          'Could not start the update. Please try again from Google Play.',
          isError: true,
        );
        return;
      }
      if (_disposed) return;

      if (result != PlayUpdateResult.success) {
        _toastFromProvider(
          result == PlayUpdateResult.userDenied
              ? 'Update cancelled.'
              : 'Could not start the update. Please try again from Google Play.',
          isError: result == PlayUpdateResult.failed,
        );
        return;
      }

      _readyToInstall = false;
      _toastFromProvider('Downloading the update in the background…');
    } finally {
      _prompting = false;
      _maybePromptReadyAfterPrompt();
    }
  }

  /// A download can finish while the available dialog or the hand-off is still
  /// open; the stream event is then skipped to avoid stacking dialogs. Once the
  /// current prompt closes, catch up so a foreground completion still prompts
  /// immediately.
  void _maybePromptReadyAfterPrompt() {
    if (_disposed || !_foreground || _prompting || !_readyToInstall) return;
    if (_readyDeferred) return;
    unawaited(_promptReady());
  }

  Future<void> _promptReady({bool manual = false}) async {
    if (_disposed || _prompting) return;
    if (_readyDeferred && !manual) return;

    final context = _contextProvider();
    if (context == null || !context.mounted) return;

    _prompting = true;
    try {
      final restart = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Update ready'),
          content:
              Text('Restart $appName to finish installing the update.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Later')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Restart')),
          ],
        ),
      );
      if (_disposed) return;
      if (restart == false) {
        _readyDeferred = true;
        return;
      }
      if (restart != true) return;
      await _promptInstallingAndComplete();
    } finally {
      _prompting = false;
    }
  }

  Future<void> _promptInstallingAndComplete() async {
    final context = _contextProvider();
    if (context == null || !context.mounted) return;

    final navigator = Navigator.of(context, rootNavigator: true);
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('Installing update'),
          content: Text(
              '$appName will close and restart to finish installing the '
              'update.'),
        ),
      ),
    ));

    var failed = false;
    try {
      // Let the installing screen paint before Play takes over.
      await _beforeComplete();
      if (_disposed) return;
      await _service.completeFlexibleUpdate().timeout(_completeTimeout);
      // Play is expected to restart the process. Returning here means it did
      // not, so treat that exactly like a failure.
      failed = true;
    } catch (_) {
      failed = true;
    }

    if (!failed) return;
    if (!_disposed && navigator.mounted && navigator.canPop()) {
      navigator.pop();
    }
    _toastFromProvider(
      'The update could not be installed. Please try again from Google Play.',
      isError: true,
    );
  }

  Future<void> _promptPlayImmediate({required bool blocking}) async {
    final context = _contextProvider();
    if (context == null || !context.mounted) return;

    _prompting = true;
    _availableOffered = true;
    try {
      final proceed = await showDialog<bool>(
        context: context,
        barrierDismissible: !blocking,
        builder: (ctx) => AlertDialog(
          title: Text(blocking ? 'Update required' : 'Update available'),
          content:
              Text('Google Play will install the new version of $appName now.'),
          actions: [
            if (!blocking)
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Later')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Update now')),
          ],
        ),
      );
      if (proceed != true || _disposed) return;

      try {
        final result = await _service.performImmediateUpdate();
        if (result == PlayUpdateResult.failed) {
          _toastFromProvider(
            'Could not start the update. Please try again from Google Play.',
            isError: true,
          );
        }
      } catch (_) {
        _toastFromProvider(
          'Could not start the update. Please try again from Google Play.',
          isError: true,
        );
      }
    } finally {
      _prompting = false;
    }
  }

  /// Sideload path, unchanged: our release channel's version + APK download.
  Future<void> _showSideloadPrompt(String latest) async {
    final context = _contextProvider();
    if (context == null || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Update available'),
        content: Text(
            'JK BMS Remote $latest is available. Update for the latest fixes and features.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Later')),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await launchUrl(Uri.parse(AppUpdateService.downloadUrl),
                  mode: LaunchMode.externalApplication);
            },
            child: const Text('Download'),
          ),
        ],
      ),
    );
  }

  /// Feedback for a *manual* check that found nothing to offer.
  void _showNoUpdateFeedback(AppUpdateNoUpdate? outcome) {
    switch (outcome) {
      case AppUpdateNoUpdate.upToDate:
        _toastFromProvider("You're on the latest version.");
      case AppUpdateNoUpdate.unavailable:
      case null:
        _toastFromProvider(
          "Couldn't check for updates right now. Please try again later.",
          isError: true,
        );
    }
  }

  void _toastFromProvider(String message, {bool isError = false}) {
    final context = _contextProvider();
    if (context == null || !context.mounted) return;
    _toast(context, message, isError: isError);
  }

  void _toast(BuildContext context, String message, {bool isError = false}) {
    JKBMSRToast.show(context, message, isError: isError);
  }

  static Future<void> _waitForNextFrame() =>
      WidgetsBinding.instance.endOfFrame;
}
