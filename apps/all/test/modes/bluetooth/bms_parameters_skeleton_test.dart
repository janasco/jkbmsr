// Parameter editor: while live telemetry is flowing but the settings frame has
// not arrived, the form must show skeleton value bars rather than a wall of
// "-". The schema (labels and groups) is known immediately, so the real labels
// stay and only the values are placeholders. The amber "waiting" banner stays
// too, because it is the actionable hint.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jkbmsr_app/modes/bluetooth/models/bms_models.dart';
import 'package:jkbmsr_app/modes/bluetooth/screens/bms_parameters_screen.dart';
import 'package:jkbmsr_app/modes/bluetooth/services/ble_service.dart';
import 'package:jkbmsr_app/modes/bluetooth/widgets/motion_kit.dart';

import 'support/fake_universal_ble.dart';

void main() {
  setUp(() {
    installFakeUniversalBle();
    BleBmsService().debugResetConnectionState();
  });
  tearDown(() => BleBmsService().debugResetConnectionState());

  testWidgets('parameters form shows skeleton fields until the settings frame arrives',
      (tester) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // Live JK-BMS telemetry, but no settings values in the snapshot yet.
    BleBmsService().debugSetConnectionState(
      isConnected: true,
      brand: BmsBrand.jkbms,
      hasLiveData: true,
    );

    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: BmsParametersScreen(embedded: true)),
    ));
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.byType(JkSkeleton), findsWidgets,
        reason: 'with no settings values yet, parameter values are placeholders');
    // A real schema label is still present, so it reads as pending, not blank.
    expect(find.text('Cell Undervoltage Protection'), findsOneWidget);
    expect(
      find.text('Waiting for the settings frame. Tap Sync to request it now.'),
      findsOneWidget,
    );
  });
}
