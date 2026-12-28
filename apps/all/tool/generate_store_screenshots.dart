// Generates the Play Store screenshots for the unified JK BMS R app.
//
// Run explicitly (tool/ is not part of the test suite):
//
//     flutter test tool/generate_store_screenshots.dart
//
// Output lands in build/store-screenshots/. These are widget-tree renders of the
// app's real screens at a phone's metrics (1080x2340 at DPR 3), with real fonts
// and representative stubbed data. No Android emulator exists on this host.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:jkbmsr_app/main.dart';
import 'package:jkbmsr_app/modes/remote/features/battery/battery_dashboard_screen.dart';
import 'package:jkbmsr_app/modes/remote/features/battery/cell_voltages_screen.dart';
import 'package:jkbmsr_app/modes/remote/services/api_client.dart';
import 'package:jkbmsr_app/modes/remote/widgets/shared/design_system/theme.dart';
import 'package:jkbmsr_app/modes/bluetooth/models/bms_models.dart';
import 'package:jkbmsr_app/modes/bluetooth/screens/status_screen.dart';
import 'package:jkbmsr_app/modes/bluetooth/services/ble_service.dart';
import 'package:jkbmsr_app/modes/contributor/models/contribution.dart';
import 'package:jkbmsr_app/modes/contributor/screens/capture_screen.dart';
import 'package:jkbmsr_app/modes/contributor/services/ble_transport.dart';
import 'package:jkbmsr_app/modes/contributor/services/capture_service.dart';
import 'package:jkbmsr_app/modes/contributor/theme/app_theme.dart';

const Size _phone = Size(1080, 2340);
const double _dpr = 3.0;
const String _outDir = 'build/store-screenshots';

Future<void> _loadFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  final dir = root == null ? null : Directory('$root/bin/cache/artifacts/material_fonts');
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    var any = false;
    for (final path in paths) {
      final file = File(path);
      if (!file.existsSync()) continue;
      loader.addFont(Future.value(ByteData.sublistView(Uint8List.fromList(file.readAsBytesSync()))));
      any = true;
    }
    if (any) await loader.load();
  }
  if (dir != null && dir.existsSync()) {
    await load('Roboto', ['${dir.path}/Roboto-Regular.ttf', '${dir.path}/Roboto-Medium.ttf', '${dir.path}/Roboto-Bold.ttf']);
    await load('MaterialIcons', ['${dir.path}/MaterialIcons-Regular.otf']);
  }
  await load('IBMPlexSans', [
    'assets/remote/fonts/IBMPlexSans-Regular.ttf',
    'assets/remote/fonts/IBMPlexSans-Medium.ttf',
    'assets/remote/fonts/IBMPlexSans-SemiBold.ttf',
    'assets/remote/fonts/IBMPlexSans-Bold.ttf',
  ]);
  await load('IBMPlexMono', [
    'assets/remote/fonts/IBMPlexMono-Regular.ttf',
    'assets/remote/fonts/IBMPlexMono-Medium.ttf',
    'assets/remote/fonts/IBMPlexMono-Bold.ttf',
  ]);
  await load('PlusJakartaSans', [
    'assets/bluetooth/fonts/PlusJakartaSans-Regular.ttf',
    'assets/bluetooth/fonts/PlusJakartaSans-Medium.ttf',
    'assets/bluetooth/fonts/PlusJakartaSans-SemiBold.ttf',
    'assets/bluetooth/fonts/PlusJakartaSans-Bold.ttf',
  ]);
  await load('monospace', [
    '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf',
  ]);
}

const _deviceId = 'jkbmsr-4d7275d5';

Map<String, dynamic> _device() => {
      'id': _deviceId,
      'name': 'Garage pack',
      'status': 'online',
      'targetHardware': 'esp32-s3-16mb',
      'otaChannel': 'stable',
      'soc': 84,
      'voltage': 53.24,
      'current': -12.4,
      'firmwareVersion': '0.9.9',
      // The API sends a prose label plus a raw timestamp; the app computes the age
      // from the timestamp. An ISO string in `lastSeen` is a shape production never
      // sends and rendered a raw date in the Cells header.
      'lastSeen': 'Just now',
      'lastSeenAt': DateTime.now().toUtc().toIso8601String(),
      'latestFirmwareVersion': '0.9.9',
      'updateAvailable': false,
      'expectedIntervalSeconds': 60,
      'secondsSinceLastTelemetry': 12,
      'secondsUntilNextExpectedCheckIn': 48,
      'isOwner': true,
      'dashboardTemplateMobile': 'default',
      'subscriptionTierId': 'cloud',
      'subscriptionTierLabel': 'Cloud',
    };

Map<String, dynamic> _telemetry() => {
      'voltage': 53.24,
      'current': -12.4,
      'power': 660.2,
      'soc': 84,
      'temperature1': 22.4,
      'temperature2': 21.8,
      // Unique voltages, 0.5 mV apart. The old `i % 5` pattern repeated every
      // five cells, so a store screenshot showed TWO cells labelled MIN and two
      // labelled MAX — which reads as a bug in the product.
      'cells': [
        for (var i = 0; i < 16; i++) {'cell': i + 1, 'voltage': 3.3270 + i * 0.0005},
      ],
      // Keys must match BmsExtras.fromJson exactly: the first version of this
      // fixture guessed them, and the hero card rendered "0.0 of 0 Ah" - a
      // placeholder that would have shipped in a store screenshot.
      'bms': {
        'mosfetTemperature': 24.1,
        'minCellVoltage': 3.327,
        'maxCellVoltage': 3.3345,
        'avgCellVoltage': 3.331,
        'deltaCellVoltage': 0.0075,
        'minVoltageCell': 1,
        'maxVoltageCell': 16,
        'cycleCount': 42,
        'cycleCapacityAh': 4212.0,
        'fullCapacityAh': 100.0,
        'remainingCapacityAh': 84.2,
        'stateOfHealth': 99.4,
        'balancingCurrent': 0.02,
        'balancing': true,
        'charging': false,
        'discharging': true,
        'errorsBitmask': 0,
      },
      // A healthy, fully set-up gateway: the Pack status card renders only when
      // something is outstanding, so this keeps the dashboard's hero (state of
      // charge) as the first thing in the shot instead of a checklist.
      'diagnostics': {
        'bmsLinkUp': true,
        'bytesReceived': 184320,
        'ble': {'state': 'connected', 'lastError': '', 'rssi': -61},
      },
    };

List<Map<String, dynamic>> _history() {
  final now = DateTime.now().toUtc();
  return [
    for (var i = 0; i < 48; i++)
      {
        'timestamp': now.subtract(Duration(minutes: 30 * (48 - i))).toIso8601String(),
        'voltage': 52.9 + (i % 7) * 0.05,
        'power': (52.9 + (i % 7) * 0.05) * (-11.0 - (i % 4) * 0.4),
        'temperature1': 21.8 + (i % 5) * 0.3,
        'temperature2': 21.4 + (i % 4) * 0.3,
        'current': -11.0 - (i % 4) * 0.4,
        'soc': 70 + (i * 14 / 47).round(),
      },
  ];
}


/// Two live alarms, in the shape the API sends: raw UTC plus prose labels. The
/// alerts screen and the home summary both read the raw field, so a fixture with
/// only a human string (or none at all) made both look empty.
Map<String, dynamic> _alertsPayload() {
  final now = DateTime.now().toUtc();
  return {
    'alerts': [
      {
        'id': '1',
        'deviceId': _deviceId,
        'deviceName': 'Garage pack',
        'severity': 'critical',
        // A control event, not a reading: the pack check stays honestly normal.
        'message': 'Charging stopped: MOSFET fault',
        'createdAt': now.subtract(const Duration(hours: 2)).toIso8601String(),
        'createdAtLabel': '2 hr ago',
        'isResolved': false,
      },
      {
        'id': '2',
        'deviceId': _deviceId,
        'deviceName': 'Garage pack',
        'severity': 'warning',
        'message': 'Gateway offline for 20 minutes',
        'createdAt': now.subtract(const Duration(hours: 5)).toIso8601String(),
        'createdAtLabel': '5 hr ago',
        'isResolved': false,
      },
    ],
    'hasMore': false,
  };
}

http.Client _stubApi() => MockClient((request) async {
      final path = request.url.path;
      Map<String, dynamic> body;
      if (path.endsWith('/v1/dashboard/devices')) {
        body = {'devices': [_device()]};
      } else if (path.contains('/v1/dashboard/devices/')) {
        if (path.endsWith('/history') || path.contains('/telemetry')) {
          // The monthly-history contract, which the screen expects: availability
          // flag plus `rows`. `{points: [...]}` was an older shape and rendered the
          // empty state in the store shot.
          body = {
            'available': true,
            'downsampled': false,
            'truncated': false,
            'rows': _history(),
          };
        } else if (path.endsWith('/alerts')) {
          body = _alertsPayload();
        } else if (path.contains('/config')) {
          body = {'config': <String, dynamic>{}};
        } else if (path.contains('/wifi')) {
          body = {'target': null};
        } else if (path.contains('/ble') || path.contains('/events')) {
          body = {'events': []};
        } else {
          body = {'device': _device(), 'telemetry': _telemetry()};
        }
      } else if (path.endsWith('/v1/user/me/achievements')) {
        // A representative account: three milestones earned, the rest locked. Real
        // values, generated from the same definitions the backend serves.
        body = {
          'achievements': [
            {'key': 'first_pack', 'title': 'First pack', 'detail': 'Contribute your first pack.', 'points': 50, 'earnedAt': '2026-11-18 09:12:00'},
            {'key': 'linked', 'title': 'Linked', 'detail': 'Link your account code in the Contributor app.', 'points': 25, 'earnedAt': '2026-11-18 09:12:00'},
            {'key': 'two_models', 'title': 'Two models', 'detail': 'Packs from two different models.', 'points': 50, 'earnedAt': '2026-11-20 14:03:00'},
            {'key': 'five_packs', 'title': 'Five packs', 'detail': 'Five accepted packs.', 'points': 50, 'earnedAt': null},
            {'key': 'ten_packs', 'title': 'Ten packs', 'detail': 'Ten accepted packs.', 'points': 100, 'earnedAt': null},
            {'key': 'twenty_five_packs', 'title': 'Twenty-five packs', 'detail': 'Twenty-five accepted packs.', 'points': 150, 'earnedAt': null},
            {'key': 'older_layout', 'title': 'Older protocol', 'detail': 'A pack on the 24S layout, which barely had coverage.', 'points': 50, 'earnedAt': null},
            {'key': 'big_pack', 'title': 'Big pack', 'detail': 'A pack with 20 cells or more.', 'points': 50, 'earnedAt': null},
            {'key': 'small_pack', 'title': 'Small pack', 'detail': 'A pack with 8 cells or fewer.', 'points': 50, 'earnedAt': null},
            {'key': 'serial_shared', 'title': 'Serial shared', 'detail': 'A capture that carries the serial hash.', 'points': 25, 'earnedAt': null},
          ],
          'earned': 3,
          'total': 10,
          'pointsEarned': 125,
        };
      } else if (path.endsWith('/v1/alerts') || path.contains('/alerts')) {
        body = _alertsPayload();
      } else if (path.contains('/history')) {
        body = {'points': _history()};
      } else {
        body = <String, dynamic>{};
      }
      return http.Response(
        const JsonEncoder().convert(body),
        200,
        headers: {'content-type': 'application/json'},
      );
    });


BmsStatus _bleStatus() {
  final cells = <CellInfo>[
    for (var i = 0; i < 16; i++)
      CellInfo(
        index: i + 1,
        voltage: 3.318 + ((i % 5) - 2) * 0.002,
        wireResistance: 0.0012 + (i % 3) * 0.0002,
        isBalancing: false,
      ),
  ];
  return BmsStatus(
    brand: BmsBrand.jkbms,
    modelName: 'JK-B2A24S15P',
    soc: 78,
    totalVoltage: 53.12,
    currentA: -24.0,
    powerW: -1275,
    remainingCapacityAh: 78.4,
    nominalCapacityAh: 100,
    cycleCount: 342,
    totalCycleCapacityAh: 9184,
    cells: cells,
    timestamp: DateTime(2026, 12, 26, 9, 41),
    mosTemp: 31.2,
    t1Temp: 27.8,
    t2Temp: 28.1,
    enabledCellCount: 16,
  );
}

ThemeData _bleTheme() => ThemeData(
      fontFamily: 'PlusJakartaSans',
      brightness: Brightness.light,
      scaffoldBackgroundColor: const Color(0xFFF8FAFC),
      primaryColor: const Color(0xFF10B981),
      cardColor: const Color(0xFFFFFFFF),
      dividerColor: const Color(0xFFE2E8F0),
      textTheme: ThemeData.light().textTheme.apply(fontFamily: 'PlusJakartaSans'),
      colorScheme: const ColorScheme.light(
        primary: Color(0xFF10B981),
        secondary: Color(0xFF0284C7),
        surface: Color(0xFFFFFFFF),
        error: Color(0xFFEF4444),
      ),
    );

class _ReadyFakeController implements CaptureController {
  @override
  Future<bool> isSupported() async => true;

  @override
  Stream<List<BleScanResult>> scan({Duration timeout = const Duration(seconds: 1)}) =>
      Stream.value(const [
        BleScanResult(
          id: 'AA:BB:CC:11:22:33',
          name: 'JK_B2A24S15P',
          rssi: -63,
          serviceUuids: ['0000ffe0-0000-1000-8000-00805f9b34fb'],
        ),
      ]);

  @override
  Future<CaptureOutcome> capture(
    BleScanResult device, {
    Duration duration = CaptureService.defaultDuration,
    Duration handshakeTimeout = CaptureService.defaultHandshakeTimeout,
    bool includeSerial = false,
    required AppProvenance app,
    bool Function()? isCancelled,
    void Function(CaptureProgress progress)? onProgress,
  }) async => CaptureOutcome.failure('not used');
}

// ─── mounting ───────────────────────────────────────────────────────────────

Future<GlobalKey> _mountFramed(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = _phone;
  tester.view.devicePixelRatio = _dpr;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final key = GlobalKey();
  await tester.pumpWidget(RepaintBoundary(key: key, child: child));
  await tester.pump();
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
  await tester.pump();
  return key;
}

Future<GlobalKey> _mountRemote(WidgetTester tester, Widget screen) => _mountFramed(
      tester,
      MaterialApp(
        theme: JKBMSRTheme.lightTheme,
        darkTheme: JKBMSRTheme.darkTheme,
        debugShowCheckedModeBanner: false,
        home: screen,
      ),
    );

Future<GlobalKey> _mountBle(WidgetTester tester, Widget screen) {
  // ignore: invalid_use_of_visible_for_testing_member — this is a tool, not the app
  BleBmsService().debugPublishStatus(_bleStatus());
  return _mountFramed(
    tester,
    MaterialApp(
      theme: _bleTheme(),
      debugShowCheckedModeBanner: false,
      home: Material(child: screen),
    ),
  );
}

Future<GlobalKey> _mountContributor(WidgetTester tester, Widget screen) => _mountFramed(
      tester,
      MaterialApp(
        theme: AppTheme.light(),
        debugShowCheckedModeBanner: false,
        home: screen,
      ),
    );

Future<void> _shoot(WidgetTester tester, GlobalKey key, String name) async {
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final file = File('$_outDir/$name.png');
  file.parent.createSync(recursive: true);
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _dpr);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    file.writeAsBytesSync(data!.buffer.asUint8List());
  });
  expect(file.lengthSync(), greaterThan(10000), reason: '$name looks empty');
}

Future<void> _teardown(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 7)));
    await tester.pump(const Duration(seconds: 30));
  }
}

void main() {
  setUp(() {
    // ignore: invalid_use_of_visible_for_testing_member — this is a tool, not the app
    SharedPreferences.setMockInitialValues({});
    GoogleFonts.config.allowRuntimeFetching = false;
    APIClient.configure(baseUrl: 'https://test.local', client: _stubApi());
  });

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadFonts();
    final out = Directory(_outDir);
    if (out.existsSync()) {
      for (final entity in out.listSync(recursive: true)) {
        if (entity is File && entity.path.endsWith('.png')) entity.deleteSync();
      }
    }
  });

  testWidgets('01 chooser', (tester) async {
    final key = await _mountFramed(tester, const JKBMSRAllInOneApp());
    await _shoot(tester, key, '01-chooser');
    await _teardown(tester);
  });

  testWidgets('02 remote dashboard', (tester) async {
    final key = await _mountRemote(tester, const BatteryDashboardScreen(deviceId: _deviceId));
    await _shoot(tester, key, '02-remote-dashboard');
    await _teardown(tester);
  });

  testWidgets('03 remote cells', (tester) async {
    final key = await _mountRemote(tester, const CellVoltagesScreen());
    await _shoot(tester, key, '03-remote-cells');
    await _teardown(tester);
  });

  testWidgets('04 bluetooth status', (tester) async {
    final key = await _mountBle(tester, const StatusScreen());
    await _shoot(tester, key, '04-bluetooth-status');
    await _teardown(tester);
  });

  testWidgets('05 contributor capture', (tester) async {
    final key = await _mountContributor(
      tester,
      CaptureScreen(controller: _ReadyFakeController()),
    );
    await _shoot(tester, key, '05-contributor-capture');
    await _teardown(tester);
  });
}
