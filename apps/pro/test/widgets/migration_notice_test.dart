import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jkbmsr_pro/app/app.dart';
import 'package:jkbmsr_pro/widgets/migration_notice.dart';
import 'package:jkbmsr_pro/widgets/shared/design_system/theme.dart';

void main() {
  test('the Play URL is the JK BMS R listing', () {
    expect(
      jkCellPlayListingUrl,
      'https://play.google.com/store/apps/details?id=com.jkbmsr.app',
    );
  });

  testWidgets('notice shows the migration copy',
      (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: JKBMSRTheme.darkTheme,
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
      theme: JKBMSRTheme.darkTheme,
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
      theme: JKBMSRTheme.darkTheme,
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

  testWidgets('Not now dismisses the notice in the shell',
      (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: JKBMSRTheme.darkTheme,
      home: JKBMSRShellLayout(
        currentRoute: '/dashboard',
        onNavigate: (_) {},
        child: const SizedBox.shrink(),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text(migrationNoticeTitle), findsOneWidget);

    await tester.tap(find.text(migrationNoticeDismissLabel));
    await tester.pumpAndSettle();

    expect(find.text(migrationNoticeTitle), findsNothing);
  });
}
