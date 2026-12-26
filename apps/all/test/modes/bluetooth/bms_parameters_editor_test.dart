// Live parameter editor behaviour that a write is not a success by itself.
//
// These tests drive the real rows with the test-only connection override, so
// the editor renders exactly as it does against hardware while the radio is
// replaced by the service's observation seams.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jkbmsr_app/modes/bluetooth/models/bms_models.dart';
import 'package:jkbmsr_app/modes/bluetooth/screens/bms_parameters_screen.dart';
import 'package:jkbmsr_app/modes/bluetooth/screens/controls_screen.dart';
import 'package:jkbmsr_app/modes/bluetooth/services/ble_service.dart';
import 'package:jkbmsr_app/modes/bluetooth/services/security_service.dart';
import 'package:jkbmsr_app/modes/bluetooth/widgets/auth_pin_dialog.dart';

import 'support/fake_universal_ble.dart';

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: ThemeData.dark(),
    home: Scaffold(body: child),
  );
}

Future<void> _submitPin(WidgetTester tester, String pin) async {
  final field = find.descendant(
    of: find.byType(AuthPinDialog),
    matching: find.byType(TextField),
  );
  expect(field, findsOneWidget);
  await tester.enterText(field, pin);
  await tester.pump();
  await tester.tap(find.descendant(
    of: find.byType(AuthPinDialog),
    matching: find.text('UNLOCK'),
  ));
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// The row container holds both the label and its lock button, so this scopes
/// the tap to the intended parameter rather than the first lock on screen.
Finder _lockFor(String label) {
  final row = find
      .ancestor(of: find.text(label), matching: find.byType(Container))
      .first;
  return find.descendant(of: row, matching: find.byIcon(Icons.lock_outline_rounded));
}

Future<void> _unlockRow(WidgetTester tester, String label) async {
  final lock = _lockFor(label);
  expect(lock, findsOneWidget, reason: 'row $label should offer an edit lock');
  await tester.ensureVisible(lock);
  await tester.tap(lock);
  await tester.pump(const Duration(milliseconds: 150));
  await _submitPin(tester, '1234');
  expect(find.byIcon(Icons.lock_open_rounded), findsOneWidget,
      reason: 'only the row that was unlocked should show an open lock');
}

Future<void> _openNumericEditor(WidgetTester tester, String label) async {
  await _unlockRow(tester, label);
  await tester.tap(find.byIcon(Icons.lock_open_rounded));
  await tester.pump(const Duration(milliseconds: 150));
  expect(find.byType(TextField), findsOneWidget);
}

void _tallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(900, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  final service = BleBmsService();

  setUp(() {
    installFakeUniversalBle();
    service.debugResetConnectionState();
    service.debugSetConnectionState(
      isConnected: true,
      brand: BmsBrand.jkbms,
      hasLiveData: true,
    );
    SecurityService().debugPinReader = () async => null;
  });

  tearDown(() {
    service.debugResetConnectionState();
    SecurityService().debugPinReader = null;
  });

  testWidgets(
      'a parameter write requests a settings read and stays pending until a snapshot arrives',
      (tester) async {
    _tallViewport(tester);
    service.debugParameterWriteSucceeds = true;

    await tester.pumpWidget(_wrap(const BmsParametersScreen(embedded: true)));
    await tester.pump(const Duration(milliseconds: 200));

    await _openNumericEditor(tester, 'Cell Undervoltage Protection');
    await tester.enterText(find.byType(TextField), '3.65');
    await tester.tap(find.text('WRITE TO BMS'));
    await tester.pump(const Duration(milliseconds: 150));

    expect(service.debugLastParameterWriteId, 'cellUvp');
    expect(service.debugSettingsRequestCount, 1,
        reason: 'a GATT write is not proof the BMS applied the value; the '
            'editor must ask for a fresh settings frame');
    expect(find.text('Sent, waiting for confirmation'), findsOneWidget,
        reason: 'the row must not look successful before the hardware agrees');

    // The settings frame arrives and merges the written value.
    service.debugPublishSettings({'cellUvp': 3.65});
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Sent, waiting for confirmation'), findsNothing,
        reason: 'a new settings snapshot is the confirmation');
  });

  testWidgets('a write with no settings snapshot is reported as not confirmed',
      (tester) async {
    _tallViewport(tester);
    service.debugParameterWriteSucceeds = true;

    await tester.pumpWidget(_wrap(const BmsParametersScreen(embedded: true)));
    await tester.pump(const Duration(milliseconds: 200));

    await _openNumericEditor(tester, 'Cell Undervoltage Protection');
    await tester.enterText(find.byType(TextField), '3.65');
    await tester.tap(find.text('WRITE TO BMS'));
    await tester.pump(const Duration(milliseconds: 150));

    expect(find.text('Sent, waiting for confirmation'), findsOneWidget);

    // No settings frame arrives within the confirmation window.
    await tester.pump(const Duration(seconds: 6));

    expect(find.text('Sent, not confirmed'), findsOneWidget,
        reason: 'silence must be stated, not presented as a successful write');
    expect(find.text('Sent, waiting for confirmation'), findsNothing);
  });

  testWidgets('embedded parameters render a Sync action that requests settings',
      (tester) async {
    _tallViewport(tester);

    await tester.pumpWidget(_wrap(const ControlsScreen()));
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('PARAMETERS'));
    await tester.pump(const Duration(milliseconds: 300));

    final sync = find.byKey(const Key('bms-parameters-sync'));
    expect(sync, findsOneWidget,
        reason: 'the embedded view has no AppBar, so it needs its own Sync '
            'control: the banner tells the user to tap it');

    await tester.tap(sync);
    await tester.pump(const Duration(milliseconds: 100));

    expect(service.debugSettingsRequestCount, 1,
        reason: 'the embedded Sync control must call requestSettings');
  });

  testWidgets('a toggle parameter opens an On/Off editor, not a numeric field',
      (tester) async {
    _tallViewport(tester);
    service.debugParameterWriteSucceeds = true;

    await tester.pumpWidget(_wrap(const BmsParametersScreen(embedded: true)));
    await tester.pump(const Duration(milliseconds: 200));

    await _unlockRow(tester, 'Charging');
    await tester.tap(find.byIcon(Icons.lock_open_rounded));
    await tester.pump(const Duration(milliseconds: 150));

    expect(find.byType(Switch), findsOneWidget,
        reason: 'a 0/1 register needs an On/Off control');
    expect(find.byType(TextField), findsNothing,
        reason: 'the numeric editor would offer Range -Infinity to Infinity');

    // Turn it on, then write: the register takes 0 or 1, never an arbitrary
    // number.
    await tester.tap(find.byType(Switch));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('WRITE TO BMS'));
    await tester.pump(const Duration(milliseconds: 150));

    expect(service.debugLastParameterWriteId, 'chargeSwitch');
    expect(service.debugLastParameterWriteValue, 1.0);
  });

  testWidgets('a comma decimal is accepted as the same value', (tester) async {
    _tallViewport(tester);
    service.debugParameterWriteSucceeds = true;

    await tester.pumpWidget(_wrap(const BmsParametersScreen(embedded: true)));
    await tester.pump(const Duration(milliseconds: 200));

    await _openNumericEditor(tester, 'Cell Undervoltage Protection');
    await tester.enterText(find.byType(TextField), '3,65');
    await tester.tap(find.text('WRITE TO BMS'));
    await tester.pump(const Duration(milliseconds: 150));

    expect(service.debugLastParameterWriteValue, closeTo(3.65, 1e-9),
        reason: 'a comma decimal must not be read as a cancelled dialog');
  });

  testWidgets('an empty value keeps the dialog open with an inline error',
      (tester) async {
    _tallViewport(tester);
    service.debugParameterWriteSucceeds = true;

    await tester.pumpWidget(_wrap(const BmsParametersScreen(embedded: true)));
    await tester.pump(const Duration(milliseconds: 200));

    await _openNumericEditor(tester, 'Cell Undervoltage Protection');
    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.text('WRITE TO BMS'));
    await tester.pump(const Duration(milliseconds: 150));

    expect(find.byType(AlertDialog), findsOneWidget,
        reason: 'invalid input must not close the dialog like a cancel');
    expect(find.textContaining('Enter a number'), findsOneWidget);
    expect(service.debugLastParameterWriteValue, isNull,
        reason: 'nothing should reach the BMS for invalid input');
  });
}
