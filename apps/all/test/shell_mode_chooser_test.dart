import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jkbmsr_app/main.dart';
import 'package:jkbmsr_app/shell/mode_chooser.dart';

void main() {
  testWidgets('the app opens on the JK BMS R chooser with all three modes', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const JKBMSRAllInOneApp());
    await tester.pumpAndSettle();

    expect(find.byType(ModeChooserScreen), findsOneWidget);
    expect(find.text('JK BMS R'), findsOneWidget);
    expect(find.text('Choose what you want to do'), findsOneWidget);
    expect(find.byKey(const ValueKey('mode-remote')), findsOneWidget);
    expect(find.byKey(const ValueKey('mode-bluetooth')), findsOneWidget);
    expect(find.byKey(const ValueKey('mode-contributor')), findsOneWidget);
    expect(find.text('Remote'), findsOneWidget);
    expect(find.text('Bluetooth'), findsOneWidget);
    expect(find.text('Contributor'), findsOneWidget);
    expect(find.textContaining('not affiliated'), findsOneWidget);
  });
}
