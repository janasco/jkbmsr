// A tapped push used to only foreground the app wherever it was, because
// onMessageOpenedApp and getInitialMessage were never subscribed. This test
// emits through a fake opened-app stream and requires a real destination.
import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jkbmsr_app/modes/remote/services/notification_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() async {
    await NotificationService.instance.stopListeningForNotificationTaps();
    NotificationService.debugOpenedAppStream = null;
    NotificationService.debugInitialMessage = null;
  });

  test('an opened-app push for a gateway routes to that gateway', () async {
    final opened = StreamController<RemoteMessage>();
    NotificationService.debugOpenedAppStream = opened.stream;
    NotificationService.debugInitialMessage = null;

    final targets = <NotificationTarget>[];
    await NotificationService.instance.listenForNotificationTaps(targets.add);

    opened.add(RemoteMessage(data: {'deviceId': 'gw-9'}));
    await Future<void>.delayed(Duration.zero);

    expect(targets, hasLength(1));
    expect(targets.single.deviceId, 'gw-9');
    expect(targets.single.route, '/dashboard?deviceId=gw-9');

    await opened.close();
  });

  test('an alert push routes to alerts and keeps the gateway context',
      () async {
    final opened = StreamController<RemoteMessage>();
    NotificationService.debugOpenedAppStream = opened.stream;
    NotificationService.debugInitialMessage = null;

    final targets = <NotificationTarget>[];
    await NotificationService.instance.listenForNotificationTaps(targets.add);

    opened.add(RemoteMessage(data: {
      'deviceId': 'gw-9',
      'alertId': 'alert-3',
      'type': 'critical_alert',
    }));
    await Future<void>.delayed(Duration.zero);

    expect(targets, hasLength(1));
    expect(targets.single.alertId, 'alert-3');
    expect(targets.single.route, '/alerts?deviceId=gw-9');

    await opened.close();
  });

  test('the launching message is drained as well as background taps', () async {
    NotificationService.debugOpenedAppStream = null;
    NotificationService.debugInitialMessage =
        RemoteMessage(data: {'alertId': 'alert-7'});

    final targets = <NotificationTarget>[];
    await NotificationService.instance.listenForNotificationTaps(targets.add);

    expect(targets, hasLength(1));
    expect(targets.single.route, '/alerts');
  });
}
