import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jkbmsr_app/modes/contributor/l10n/strings.dart';
import 'package:jkbmsr_app/modes/contributor/main.dart';
import 'package:jkbmsr_app/modes/contributor/models/consent.dart';
import 'package:jkbmsr_app/modes/contributor/screens/capture_screen.dart';
import 'package:jkbmsr_app/modes/contributor/screens/home_screen.dart';
import 'package:jkbmsr_app/modes/contributor/services/consent_controller.dart';
import 'package:jkbmsr_app/modes/contributor/services/consent_store.dart';
import 'package:jkbmsr_app/modes/contributor/services/contribution_uploader.dart';
import 'package:jkbmsr_app/modes/contributor/services/coverage_service.dart';
import 'package:jkbmsr_app/modes/contributor/theme/app_theme.dart';

import '../support/fake_pending_store.dart';
import '../support/fake_universal_ble.dart';

/// The aggregate-only summary, as the endpoint returns it. Only the two counts
/// the screen displays are asserted; the rest exists so the parser is fed a
/// realistic document rather than a hand-shrunk one.
const Map<String, Object> _summary = {
  'contributions': 12,
  'models': 9,
  'hardwareRevisions': 6,
  'firmwareRevisions': 8,
  'minCells': 8,
  'maxCells': 23,
  'minSamples': 7,
  'maxSamples': 76,
  'lastUpdated': '2026-11-09T12:30:34.923Z',
};

Widget _host(Widget child) => MaterialApp(
      theme: AppTheme.light(),
      home: child,
    );

CoverageService _respondingWith(int status, String body) => CoverageService(
      client: MockClient((_) async => http.Response(body, status)),
    );

/// The pending store's real file I/O does not complete under the widget test's
/// fake clock, and the storage contract has its own real-directory tests in
/// `test/services/pending_submission_store_test.dart`. These widget tests use
/// the in-memory double so they measure the screen: the card, Retry, Discard.
const _savedPayload =
    '{"schemaVersion":"1","contributionId":"c_waiting","bms":{}}';

void main() {
  setUp(installFakeUniversalBle);

  testWidgets('a successful fetch renders the live corpus counts',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      _host(
        HomeScreen(
          coverageService: _respondingWith(200, jsonEncode(_summary)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('12 packs contributed · 9 models so far'),
      findsOneWidget,
    );

    // The line is additional, not a replacement: the screen is otherwise the
    // same one it was before the fetch.
    expect(find.text('Start a capture'), findsOneWidget);
  });

  testWidgets('a failed fetch renders nothing and does not throw',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      _host(
        HomeScreen(
          coverageService: CoverageService(
            client: MockClient(
              (_) async => throw http.ClientException('offline'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('contributed'), findsNothing);
    expect(find.textContaining('models so far'), findsNothing);
    expect(tester.takeException(), isNull);

    // An unreachable API leaves the capture flow exactly as it was.
    expect(find.text('Start a capture'), findsOneWidget);
  });

  testWidgets('the capture action is tappable while the fetch is in flight',
      (WidgetTester tester) async {
    final pending = Completer<http.Response>();

    await tester.pumpWidget(
      _host(
        HomeScreen(
          coverageService: CoverageService(
            client: MockClient((_) => pending.future),
          ),
        ),
      ),
    );

    // The first frame is the whole screen: no spinner, no disabled button.
    final button = find.widgetWithText(FilledButton, 'Start a capture');
    expect(button, findsOneWidget);
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byType(CaptureScreen), findsOneWidget);

    // Complete the request so nothing is left pending when the test ends.
    pending.complete(http.Response(jsonEncode(_summary), 200));
    await tester.pumpAndSettle();
  });

  testWidgets('granted consent can be turned off from Home, which re-asks',
      (WidgetTester tester) async {
    final controller = ConsentController(store: InMemoryConsentStore());
    await controller.decide(ConsentDecision.granted);

    await tester.pumpWidget(
      ContributorApp(
        consent: controller,
        coverageService: _respondingWith(200, jsonEncode(_summary)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Contributing is on'), findsOneWidget);
    expect(find.text('Turn off'), findsOneWidget);

    await tester.tap(find.text('Turn off'));
    await tester.pumpAndSettle();

    expect(controller.isGranted, isFalse);
    expect(controller.hasDecision, isFalse);
    // The gate is back, so contributing must be turned on again before capture.
    expect(find.text(ConsentStrings.title), findsOneWidget);
  });

  testWidgets('a saved capture shows on Home and Retry sends it once',
      (WidgetTester tester) async {
    final store = FakePendingSubmissionStore();
    store.seed(payload: _savedPayload, accountCode: 'CODE-1');

    var calls = 0;
    http.Request? seen;
    final uploader = ContributionUploader(
      client: MockClient((request) async {
        calls++;
        seen = request;
        return http.Response('{"id":"c_retried"}', 201);
      }),
    );

    await tester.pumpWidget(
      _host(
        HomeScreen(
          coverageService: _respondingWith(200, jsonEncode(_summary)),
          pendingStore: store,
          uploader: uploader,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(PendingStrings.cardTitle), findsOneWidget);

    await tester.tap(
      find.widgetWithText(FilledButton, PendingStrings.retry),
    );
    await tester.pumpAndSettle();

    expect(calls, 1, reason: 'Retry must upload exactly once');
    expect(seen, isNotNull);
    expect(seen!.body, _savedPayload);
    expect(seen!.headers['X-Contribution-Code'], 'CODE-1');

    // Success clears the card, both stored halves, and says so plainly.
    expect(find.text(PendingStrings.cardTitle), findsNothing);
    expect(find.text(PendingStrings.retrySucceeded), findsOneWidget);
    expect(await store.load(), isNull);
    expect(store.codeStore.value, isNull);
  });

  testWidgets('a saved capture is not offered after consent is withdrawn',
      (WidgetTester tester) async {
    final controller = ConsentController(store: InMemoryConsentStore());
    await controller.decide(ConsentDecision.declined);

    final store = FakePendingSubmissionStore();
    store.seed(payload: _savedPayload, accountCode: 'CODE-1');

    var calls = 0;
    final uploader = ContributionUploader(
      client: MockClient((_) async {
        calls++;
        return http.Response('{"id":"c_should_not_send"}', 201);
      }),
    );

    await tester.pumpWidget(
      _host(
        ConsentScope(
          controller: controller,
          child: HomeScreen(
            coverageService: _respondingWith(200, jsonEncode(_summary)),
            pendingStore: store,
            uploader: uploader,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The capture was saved under a grant that has since been withdrawn, so
    // neither the card nor the Retry action is offered, and nothing is posted.
    expect(find.text(PendingStrings.cardTitle), findsNothing);
    expect(find.text(PendingStrings.retry), findsNothing);
    expect(calls, 0);
  });

  testWidgets('a failed retry keeps the saved capture on Home',
      (WidgetTester tester) async {
    final store = FakePendingSubmissionStore();
    store.seed(payload: _savedPayload, accountCode: 'CODE-1');

    final uploader = ContributionUploader(
      client: MockClient((_) async => http.Response('{"error":"boom"}', 500)),
    );

    await tester.pumpWidget(
      _host(
        HomeScreen(
          coverageService: _respondingWith(200, jsonEncode(_summary)),
          pendingStore: store,
          uploader: uploader,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.widgetWithText(FilledButton, PendingStrings.retry),
    );
    await tester.pumpAndSettle();

    expect(find.text(PendingStrings.cardTitle), findsOneWidget);
    expect(find.text(PendingStrings.retryFailed), findsOneWidget);
    final stillSaved = await store.load();
    expect(stillSaved, isNotNull);
    expect(stillSaved!.accountCode, 'CODE-1');
  });

  testWidgets('Retry refuses to send anonymously when the code cannot be read',
      (WidgetTester tester) async {
    final store = FakePendingSubmissionStore();
    store.seed(payload: _savedPayload, accountCode: 'CODE-1');
    // The keychain is unavailable after a restart.
    store.codeStore.value = null;

    var calls = 0;
    final uploader = ContributionUploader(
      client: MockClient((_) async {
        calls++;
        return http.Response('{"id":"c_anon"}', 201);
      }),
    );

    await tester.pumpWidget(
      _host(
        HomeScreen(
          coverageService: _respondingWith(200, jsonEncode(_summary)),
          pendingStore: store,
          uploader: uploader,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.widgetWithText(FilledButton, PendingStrings.retry),
    );
    await tester.pumpAndSettle();

    expect(calls, 0,
        reason: 'a missing code must not silently submit anonymously');
    expect(find.text(PendingStrings.codeUnreadable), findsOneWidget);
    expect(find.text(PendingStrings.cardTitle), findsOneWidget);
    expect(await store.load(), isNotNull);
  });

  testWidgets('Discard clears the saved capture and the code',
      (WidgetTester tester) async {
    final store = FakePendingSubmissionStore();
    store.seed(payload: _savedPayload, accountCode: 'CODE-1');

    await tester.pumpWidget(
      _host(
        HomeScreen(
          coverageService: _respondingWith(200, jsonEncode(_summary)),
          pendingStore: store,
          uploader: ContributionUploader(
            client: MockClient((_) async => http.Response('{}', 201)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text(PendingStrings.discard));
    await tester.pumpAndSettle();

    expect(find.text(PendingStrings.cardTitle), findsNothing);
    expect(find.text(PendingStrings.discarded), findsOneWidget);
    expect(await store.load(), isNull);
    expect(store.codeStore.value, isNull);
  });
}
