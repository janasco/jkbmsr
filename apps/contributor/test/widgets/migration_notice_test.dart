import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jkbmsr_contributor/screens/home_screen.dart';
import 'package:jkbmsr_contributor/services/coverage_service.dart';
import 'package:jkbmsr_contributor/theme/app_theme.dart';
import 'package:jkbmsr_contributor/widgets/migration_notice.dart';

import '../support/fake_universal_ble.dart';

CoverageService _coverage() => CoverageService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({'contributions': 12, 'models': 9}),
          200,
        ),
      ),
    );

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
      theme: AppTheme.light(),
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
      theme: AppTheme.light(),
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
      theme: AppTheme.light(),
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

  testWidgets('notice appears on Home and Not now dismisses it',
      (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: HomeScreen(coverageService: _coverage()),
    ));
    await tester.pumpAndSettle();

    expect(find.text(migrationNoticeTitle), findsOneWidget);
    expect(find.text('Start a capture'), findsOneWidget);

    await tester.ensureVisible(find.text(migrationNoticeDismissLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(migrationNoticeDismissLabel));
    await tester.pumpAndSettle();

    expect(find.text(migrationNoticeTitle), findsNothing);
    expect(find.text('Start a capture'), findsOneWidget);
  });
}
