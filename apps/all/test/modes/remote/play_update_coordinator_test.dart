// Behaviour of the Play in-app update coordinator for JK BMS Remote.
//
// These drive the real state machine with a fake Play gateway: no platform
// channel is touched. They pin the cases the old one-shot prompt could not
// handle — a download that finishes while backgrounded, a ready install that
// is only reported by check-for-update, a deferred prompt, and the restart
// hand-off that must never leave a permanent blocking screen.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jkbmsr_app/modes/remote/services/app_update_service.dart';
import 'package:jkbmsr_app/modes/remote/services/install_source.dart';
import 'package:jkbmsr_app/modes/remote/services/play_update_coordinator.dart';
import 'package:jkbmsr_app/modes/remote/services/play_update_service.dart';
import 'package:jkbmsr_app/modes/remote/widgets/shared/design_system/theme.dart';

class _FakePlayGateway implements PlayUpdateGateway {
  _FakePlayGateway(this.status);

  PlayUpdateStatus status;
  final _states = StreamController<PlayInstallStatus>.broadcast();

  int checkCalls = 0;
  int flexibleCalls = 0;
  int completeCalls = 0;
  bool completeThrows = false;

  void emit(PlayInstallStatus status) => _states.add(status);

  @override
  Future<PlayUpdateStatus> checkForUpdate() async {
    checkCalls++;
    return status;
  }

  @override
  Future<PlayUpdateResult> startFlexibleUpdate() async {
    flexibleCalls++;
    return PlayUpdateResult.success;
  }

  @override
  Future<PlayUpdateResult> performImmediateUpdate() async =>
      PlayUpdateResult.success;

  @override
  Future<void> completeFlexibleUpdate() async {
    completeCalls++;
    if (completeThrows) throw StateError('Play did not restart the app');
  }

  @override
  Stream<PlayInstallStatus> get installStateStream => _states.stream;

  Future<void> dispose() => _states.close();
}

PlayUpdateStatus _playStatus({
  PlayUpdateAvailability availability = PlayUpdateAvailability.available,
  bool immediate = true,
  bool flexible = true,
  int priority = 0,
  PlayInstallStatus installStatus = PlayInstallStatus.unknown,
}) =>
    PlayUpdateStatus(
      availability: availability,
      immediateAllowed: immediate,
      flexibleAllowed: flexible,
      priority: priority,
      installStatus: installStatus,
    );

Widget _app(GlobalKey<NavigatorState> navigatorKey) => MaterialApp(
      navigatorKey: navigatorKey,
      theme: JKBMSRTheme.darkTheme,
      home: const Scaffold(body: Center(child: Text('current screen'))),
    );

PlayUpdateCoordinator _coordinator({
  required _FakePlayGateway gateway,
  required GlobalKey<NavigatorState> Function() contextKey,
  Future<void> Function()? beforeComplete,
  DateTime Function()? clock,
}) =>
    PlayUpdateCoordinator(
      service: AppUpdateService(
        installSourceDetector: InstallSourceDetector(
          installerStoreReader: () async => 'com.android.vending',
        ),
        playUpdateGateway: gateway,
        installedVersionReader: () async => '1.3.36',
      ),
      contextProvider: () => contextKey().currentContext,
      appName: 'JK BMS Remote',
      beforeComplete: beforeComplete,
      clock: clock,
    );

void main() {
  testWidgets(
      'a download completion while backgrounded prompts on resume, not into a dead context',
      (tester) async {
    final gateway = _FakePlayGateway(_playStatus());
    var activeKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(activeKey));

    final coordinator = _coordinator(
      gateway: gateway,
      contextKey: () => activeKey,
    );
    addTearDown(coordinator.dispose);
    coordinator.start();

    unawaited(coordinator.checkOnLaunch());
    await tester.pumpAndSettle();
    expect(find.text('Update available'), findsOneWidget);

    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();

    coordinator.handleAppLifecycleState(AppLifecycleState.paused);
    gateway.emit(PlayInstallStatus.downloaded);
    await tester.pump();
    expect(find.text('Update ready'), findsNothing,
        reason: 'a backgrounded app must not try to open a dialog');

    // The screen the old flow captured is gone. A fresh context must be
    // resolved at prompt time, not reused.
    final replacementKey = GlobalKey<NavigatorState>();
    activeKey = replacementKey;
    await tester.pumpWidget(_app(replacementKey));
    await tester.pumpAndSettle();

    coordinator.handleAppLifecycleState(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(find.text('Update ready'), findsOneWidget,
        reason: 'the finished download must prompt on resume');

    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
  });

  testWidgets('a ready state reported by check-on-resume prompts without another download',
      (tester) async {
    final gateway = _FakePlayGateway(
      _playStatus(
        availability: PlayUpdateAvailability.inProgress,
        installStatus: PlayInstallStatus.downloaded,
      ),
    );
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(key));

    final coordinator = _coordinator(
      gateway: gateway,
      contextKey: () => key,
    );
    addTearDown(coordinator.dispose);
    coordinator.start();

    coordinator.handleAppLifecycleState(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(find.text('Update ready'), findsOneWidget);
    expect(gateway.flexibleCalls, 0,
        reason: 'an already-downloaded update must not be downloaded again');

    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
  });

  testWidgets(
      "'Later' at the available prompt leads to exactly one offer per session, but a manual check still offers it",
      (tester) async {
    final gateway = _FakePlayGateway(_playStatus());
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(key));

    final coordinator = _coordinator(
      gateway: gateway,
      contextKey: () => key,
    );
    addTearDown(coordinator.dispose);
    coordinator.start();

    unawaited(coordinator.checkOnLaunch());
    await tester.pumpAndSettle();
    expect(find.text('Update available'), findsOneWidget);

    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();

    for (var i = 0; i < 3; i++) {
      coordinator.handleAppLifecycleState(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    }
    expect(find.text('Update available'), findsNothing,
        reason: 'the same update must not be offered again automatically');

    unawaited(coordinator.checkManually());
    await tester.pumpAndSettle();
    expect(find.text('Update available'), findsOneWidget,
        reason: 'a manual check must still offer the update');

    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
  });

  testWidgets(
      'Restart shows the installing screen before completeFlexibleUpdate, and an error from complete dismisses it',
      (tester) async {
    final gateway = _FakePlayGateway(_playStatus())..completeThrows = true;
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(key));

    final gate = Completer<void>();
    final coordinator = _coordinator(
      gateway: gateway,
      contextKey: () => key,
      beforeComplete: () => gate.future,
    );
    addTearDown(coordinator.dispose);
    coordinator.start();

    unawaited(coordinator.checkOnLaunch());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();

    gateway.emit(PlayInstallStatus.downloaded);
    await tester.pumpAndSettle();
    expect(find.text('Update ready'), findsOneWidget);

    await tester.tap(find.text('Restart'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Installing update'), findsOneWidget,
        reason: 'the user must see why the app is about to close');
    expect(gateway.completeCalls, 0,
        reason: 'completeFlexibleUpdate must not run before the screen is shown');

    gate.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 300));

    expect(gateway.completeCalls, 1);
    expect(find.text('Installing update'), findsNothing,
        reason: 'a failed hand-off must not leave a blocking screen');
    expect(
        find.text(
            'The update could not be installed. Please try again from Google Play.'),
        findsOneWidget);
  });

  testWidgets(
      'a complete that returns without restarting also dismisses the installing screen',
      (tester) async {
    final gateway = _FakePlayGateway(_playStatus());
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(key));

    final coordinator = _coordinator(
      gateway: gateway,
      contextKey: () => key,
    );
    addTearDown(coordinator.dispose);
    coordinator.start();

    unawaited(coordinator.checkOnLaunch());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    gateway.emit(PlayInstallStatus.downloaded);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Restart'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 300));

    expect(gateway.completeCalls, 1);
    expect(find.text('Installing update'), findsNothing);
    expect(
        find.text(
            'The update could not be installed. Please try again from Google Play.'),
        findsOneWidget);
  });

  testWidgets('no duplicate available prompts when resume fires repeatedly',
      (tester) async {
    final gateway = _FakePlayGateway(_playStatus());
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(key));

    final coordinator = _coordinator(
      gateway: gateway,
      contextKey: () => key,
    );
    addTearDown(coordinator.dispose);
    coordinator.start();

    unawaited(coordinator.checkOnLaunch());
    await tester.pumpAndSettle();
    expect(find.text('Update available'), findsOneWidget);

    for (var i = 0; i < 5; i++) {
      coordinator.handleAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('Update available'), findsOneWidget,
        reason: 'repeated resumes must not stack another prompt');

    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
  });

  testWidgets('automatic checks are throttled, a manual check is not', (tester) async {
    var now = DateTime(2026, 12, 10, 12);
    final gateway = _FakePlayGateway(_playStatus(
      availability: PlayUpdateAvailability.unavailable,
      immediate: false,
      flexible: false,
    ));
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(key));

    final coordinator = _coordinator(
      gateway: gateway,
      contextKey: () => key,
      clock: () => now,
    );
    addTearDown(coordinator.dispose);
    coordinator.start();

    await coordinator.checkOnLaunch();
    expect(gateway.checkCalls, 1);

    now = now.add(const Duration(minutes: 1));
    await coordinator.checkOnResume();
    expect(gateway.checkCalls, 1, reason: 'inside the throttle window');

    await coordinator.checkManually();
    expect(gateway.checkCalls, 2, reason: 'manual bypasses the throttle');

    now = now.add(const Duration(minutes: 6));
    await coordinator.checkOnResume();
    expect(gateway.checkCalls, 3);
  });
}
