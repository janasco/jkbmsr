import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jkbmsr_ble/main.dart';
import 'package:jkbmsr_ble/widgets/migration_notice.dart';

import 'support/fake_universal_ble.dart';

void main() {
  setUp(installFakeUniversalBle);

  test('the Play URL is the JK BMS R listing', () {
    expect(
      jkCellPlayListingUrl,
      'https://play.google.com/store/apps/details?id=com.jkbmsr.app',
    );
  });

  testWidgets('notice shows the migration copy',
      (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MigrationNotice(onDismiss: () {}),
      ),
    ));

    expect(find.text(migrationNoticeTitle), findsOneWidget);
    expect(find.text(migrationNoticeBody), findsOneWidget);
    expect(find.text(migrationNoticeOpenLabel), findsOneWidget);
    expect(find.text(migrationNoticeDismissLabel), findsOneWidget);
  });

  testWidgets('Open JK BMS R opens the exact Play listing URL',
      (WidgetTester tester) async {
    Uri? opened;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MigrationNotice(
          onDismiss: () {},
          storeLauncher: (uri) async {
            opened = uri;
            return true;
          },
        ),
      ),
    ));

    await tester.tap(find.text(migrationNoticeOpenLabel));
    await tester.pumpAndSettle();

    expect(opened, isNotNull);
    expect(
      opened.toString(),
      'https://play.google.com/store/apps/details?id=com.jkbmsr.app',
    );
  });

  testWidgets('a failed launch reports it instead of claiming success',
      (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MigrationNotice(
          onDismiss: () {},
          storeLauncher: (_) async => false,
        ),
      ),
    ));

    await tester.tap(find.text(migrationNoticeOpenLabel));
    await tester.pumpAndSettle();

    expect(find.text(migrationNoticeOpenFailed), findsOneWidget);
  });

  testWidgets('notice appears in the app and Not now dismisses it',
      (WidgetTester tester) async {
    await tester.pumpWidget(const JkbmsrBleApp());
    await tester.pump(const Duration(milliseconds: 400));

    // Clear the first-run welcome overlay so the shell is interactive.
    final start = find.text('START SCANNING');
    if (start.evaluate().isNotEmpty) {
      await tester.ensureVisible(start);
      await tester.pump();
      await tester.tap(start);
      await tester.pump(const Duration(milliseconds: 400));
    }

    expect(find.text(migrationNoticeTitle), findsOneWidget);

    await tester.tap(find.text(migrationNoticeDismissLabel));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text(migrationNoticeTitle), findsNothing);
  });
}
