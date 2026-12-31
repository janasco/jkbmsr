import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'services/ble_adapter.dart';
import 'services/ble_service.dart';
import 'services/bluetooth_notice.dart';
import 'services/bluetooth_on.dart';
import 'services/entitlement_service.dart';
import 'services/play_update_coordinator.dart';
import 'services/theme_service.dart';
import 'widgets/bottom_nav_bar.dart';
import 'widgets/bms_drawer.dart';
import 'widgets/support_modal.dart';
import 'widgets/about_modal.dart';
import 'screens/status_screen.dart';
import 'screens/cells_screen.dart';
import 'screens/controls_screen.dart';
import 'screens/devices_screen.dart';
import 'screens/welcome_screen.dart';
import 'widgets/app_update_prompt.dart';
import 'widgets/migration_notice.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Resolve the Supporter (ad-removal) entitlement during startup, concurrently
  // with the theme load, so the first frame already knows whether this copy is
  // ad-free. Both futures are safe to await: the entitlement lookup is bounded
  // by EntitlementService.billingTimeout per call, swallows every Play failure
  // (offline, no Play services, missing product) and resolves to "not
  // entitled" — so a broken store delays the app by seconds at worst, and
  // never crashes or blocks it.
  final themeLoad = ThemeService().init();
  final entitlementLoad = EntitlementService.instance.resolve();
  await Future.wait([themeLoad, entitlementLoad]);

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Color(0xFF090D10),
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const JkbmsrBleApp());
}

class JkbmsrBleApp extends StatelessWidget {
  const JkbmsrBleApp({super.key});

  @override
  Widget build(BuildContext context) {
    final themeService = ThemeService();

    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeService.themeModeNotifier,
      builder: (context, themeMode, _) {
        return MaterialApp(
          title: 'JK BMS Bluetooth',
          debugShowCheckedModeBanner: false,
          // Follow the active theme so the status-bar icons never disappear
          // over a light header (they were hardcoded light in main()).
          builder: (context, child) {
            final isDark = Theme.of(context).brightness == Brightness.dark;
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: SystemUiOverlayStyle(
                statusBarColor: Colors.transparent,
                statusBarIconBrightness:
                    isDark ? Brightness.light : Brightness.dark,
                systemNavigationBarColor:
                    isDark ? const Color(0xFF090D10) : const Color(0xFFF1F5F9),
                systemNavigationBarIconBrightness:
                    isDark ? Brightness.light : Brightness.dark,
              ),
              child: child ?? const SizedBox.shrink(),
            );
          },
          themeMode: themeMode,
          theme: ThemeData(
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
          ),
          darkTheme: ThemeData(
            brightness: Brightness.dark,
            scaffoldBackgroundColor: const Color(0xFF090D10),
            primaryColor: const Color(0xFF10B981),
            cardColor: const Color(0xFF131A20),
            dividerColor: const Color(0xFF1E2830),
            textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'PlusJakartaSans'),
            colorScheme: const ColorScheme.dark(
              primary: Color(0xFF10B981),
              secondary: Color(0xFF38BDF8),
              surface: Color(0xFF131A20),
              error: Color(0xFFEF4444),
            ),
          ),
          home: const MainHomeScreen(),
        );
      },
    );
  }
}

class MainHomeScreen extends StatefulWidget {
  const MainHomeScreen({super.key});

  @override
  State<MainHomeScreen> createState() => _MainHomeScreenState();
}

class _MainHomeScreenState extends State<MainHomeScreen> with WidgetsBindingObserver {
  final _bleService = BleBmsService();
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  late final PlayUpdateCoordinator _updateCoordinator;
  NavTab _currentTab = NavTab.status;

  // First-run gate: show the welcome screen until a BMS has been connected
  // at least once (a remembered last-device id exists) or the user proceeds.
  bool _showWelcome = true;

  // Migration notice to JK BMS R: dismissed for this session only.
  bool _migrationDismissed = false;
  bool _welcomeChecked = false;

  // Key to force recreation/relock of screens when tab is changed
  int _tabChangeCounter = 0;

  StreamSubscription<BleAdapterState>? _adapterStateSub;
  BleAdapterState _adapterState = BleAdapterState.unknown;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _adapterStateSub = _bleService.adapterStateStream.listen((state) {
      if (!mounted) return;
      setState(() => _adapterState = state);
    });
    // Attempt to reconnect to whichever BMS was connected last session.
    _bleService.autoReconnectLastDevice().then((_) {
      if (mounted) setState(() {});
    });
    // Gate the welcome screen on whether a BMS has ever been connected.
    _bleService.getLastDeviceId().then((id) {
      if (!mounted) return;
      setState(() {
        _showWelcome = id == null;
        _welcomeChecked = true;
      });
    });
    // Prompt once per launch if a newer build has been published, and again on
    // resume if Play finished a download while the app was away. A Play-installed
    // copy updates through Play's in-app flow; a sideloaded copy keeps the
    // direct-APK prompt.
    _updateCoordinator = PlayUpdateCoordinator(
      contextProvider: () => mounted ? context : null,
      appName: 'JK BMS Bluetooth',
    )..start();
    registerUpdateCoordinator(_updateCoordinator);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _updateCoordinator.checkOnLaunch();
    });
  }

  /// Ask the platform to enable Bluetooth, and say something when it will not.
  ///
  /// `FlutterBluePlus.turnOn()` opens the system dialog on Android, but on
  /// Android 13+ can refuse it outright (the companion-device policy path).
  /// This used to be a bare `catch (_) {}`, so tapping TURN ON could do nothing
  /// and say nothing — a button that reads as broken. A decline stays silent
  /// because it is the user's choice; anything else explains the next step, and
  /// the raw cause is kept in the service log.
  Future<void> _requestBluetoothOn() async {
    final failure = await _bleService.requestBluetoothOn();
    if (failure == null || failure == BluetoothOnFailure.declined || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(bluetoothOnUnavailableMessage),
        duration: Duration(seconds: 6),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _adapterStateSub?.cancel();
    unregisterUpdateCoordinator(_updateCoordinator);
    unawaited(_updateCoordinator.dispose());
    super.dispose();
  }

  /// Stops the periodic BLE loop while the app is backgrounded (each request
  /// beeps the hardware) and asks for fresh data when it returns.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _bleService.handleAppLifecycleState(state);
    _updateCoordinator.handleAppLifecycleState(state);
  }

  void _switchTab(NavTab newTab) {
    if (_currentTab != newTab) {
      setState(() {
        _currentTab = newTab;
        _tabChangeCounter++; // Automatically causes child screens to re-lock
      });
    }
  }

  String _getTabTitle(NavTab tab) {
    switch (tab) {
      case NavTab.status:
        return 'STATUS';
      case NavTab.cells:
        return 'CELLS';
      case NavTab.devices:
        return 'DEVICES';
      case NavTab.controls:
        return 'CONTROLS';
    }
  }

  // The drawer's "Software Update" row. Routed through the shared coordinator
  // so a Play-installed copy gets Play's In-App Update, while a sideloaded copy
  // still gets the existing direct-APK `SoftwareUpdateModal`. A manual check
  // deliberately bypasses the once-per-session offer guard.
  void _checkForSoftwareUpdate() {
    _updateCoordinator.checkManually();
  }

  void _showSupportModal() {
    showDialog(
      context: context,
      builder: (ctx) => SupportModal(onClose: () => Navigator.pop(ctx)),
    );
  }

  void _showAboutModal() {
    showDialog(
      context: context,
      builder: (ctx) => AboutModal(onClose: () => Navigator.pop(ctx)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isConnected = _bleService.isConnected;
    final String? deviceId = _bleService.connectedDeviceId;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // First-run welcome gate: never hide the main UI entirely (auto-reconnect
    // may be mid-flight), but overlay the welcome screen until dismissed.
    if (!_welcomeChecked || _showWelcome) {
      return Stack(
        children: [
          _buildMainScaffold(isConnected: isConnected, deviceId: deviceId, isDark: isDark),
          if (_showWelcome)
            WelcomeScreen(
              onStartScanning: () {
                setState(() {
                  _showWelcome = false;
                  _welcomeChecked = true;
                  _currentTab = NavTab.devices;
                  _tabChangeCounter++;
                });
              },
            ),
        ],
      );
    }
    return _buildMainScaffold(isConnected: isConnected, deviceId: deviceId, isDark: isDark);
  }

  Widget _buildMainScaffold({
    required bool isConnected,
    required String? deviceId,
    required bool isDark,
  }) {
    final notice = bluetoothNoticeFor(_adapterState);
    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: isDark ? const Color(0xFF090D10) : const Color(0xFFF8FAFC),
      drawer: BmsDrawer(
        onNavigateToDevices: () => _switchTab(NavTab.devices),
        onOpenSoftwareUpdate: _checkForSoftwareUpdate,
        onOpenSupport: _showSupportModal,
        onOpenAbout: _showAboutModal,
      ),
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                // TOP APPLICATION HEADER
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF090D10) : const Color(0xFFFFFFFF),
                    border: Border(
                      bottom: BorderSide(
                        color: isDark ? const Color(0xFF1E2830) : const Color(0xFFE2E8F0),
                        width: 1,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // The title block is the only part that may shrink: the
                      // menu button and the ON/OFF pill are fixed-size controls
                      // with hit areas that must not move. Without `Expanded`
                      // here the header Row had no flexible child, so at 2x
                      // text the tab title ran into the pill and the title
                      // column painted under it.
                      Expanded(
                        child: Row(
                          children: [
                            InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => _scaffoldKey.currentState?.openDrawer(),
                              child: SizedBox(
                                width: 48,
                                height: 48,
                                child: Center(
                                  child: Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      color: isDark ? const Color(0xFF131A20) : const Color(0xFFF1F5F9),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: isDark ? const Color(0xFF1E2830) : const Color(0xFFE2E8F0),
                                      ),
                                    ),
                                    child: Icon(
                                      Icons.menu_rounded,
                                      color: isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A),
                                      size: 20,
                                      // The InkWell carries no label of its own;
                                      // this is what a screen reader announces.
                                      semanticLabel: 'Open menu',
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _getTabTitle(_currentTab),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 1.4,
                                      color: isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A),
                                    ),
                                  ),
                                  Text(
                                    isConnected && deviceId != null
                                        ? deviceId
                                        : 'DISCONNECTED',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11.0,
                                      fontFamily: 'monospace',
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Row(
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () => _switchTab(NavTab.devices),
                            child: SizedBox(
                              height: 48,
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: isConnected
                                        ? const Color(0xFF064E3B)
                                        : isDark ? const Color(0xFF1E2830) : const Color(0xFFE2E8F0),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: isConnected
                                          ? const Color(0xFF10B981).withValues(alpha: 0.5)
                                          : const Color(0xFF64748B).withValues(alpha: 0.3),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.bluetooth_rounded,
                                        size: 14,
                                        color: isConnected ? const Color(0xFF10B981) : const Color(0xFF64748B),
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        isConnected ? 'ON' : 'OFF',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w900,
                                          color: isConnected ? const Color(0xFF10B981) : const Color(0xFF64748B),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // BLUETOOTH ADAPTER NOTICE. Off, a denied Nearby-devices
                // permission and missing Bluetooth LE each have their own
                // remedy, so the text says which one applies and the turn-on
                // button is offered only when the OS dialog can actually help.
                if (notice != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    color: const Color(0xFFEF4444).withValues(alpha: 0.15),
                    child: Row(
                      children: [
                        Icon(
                          _adapterState == BleAdapterState.unauthorized
                              ? Icons.lock_outline_rounded
                              : Icons.bluetooth_disabled_rounded,
                          color: const Color(0xFFEF4444),
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${notice.title}. ${notice.body}',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFFEF4444)),
                          ),
                        ),
                        if (notice.offersTurnOn)
                          TextButton(
                            onPressed: _requestBluetoothOn,
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xFFEF4444),
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                            ),
                            child: const Text(
                              'TURN ON',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900),
                            ),
                          ),
                      ],
                    ),
                  ),

                // MIGRATION NOTICE to the unified JK BMS R app. Dismissible
                // and session-only, so it never blocks a workflow.
                if (!_migrationDismissed)
                  MigrationNotice(
                    onDismiss: () => setState(() => _migrationDismissed = true),
                  ),

                // MAIN CONTENT VIEW (Keyed with _tabChangeCounter to automatically re-lock when switching screens)
                Expanded(
                  child: KeyedSubtree(
                    key: ValueKey('tab_${_currentTab.name}_$_tabChangeCounter'),
                    child: _buildCurrentTabContent(),
                  ),
                ),
              ],
            ),

            // BOTTOM FLOATING NAVIGATION BAR
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: BottomNavBar(
                currentTab: _currentTab,
                onTabSelect: _switchTab,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCurrentTabContent() {
    switch (_currentTab) {
      case NavTab.status:
        return const StatusScreen();
      case NavTab.cells:
        return const CellsScreen();
      case NavTab.controls:
        return ControlsScreen(
          onNavigateToDevices: () => _switchTab(NavTab.devices),
        );
      case NavTab.devices:
        return DevicesScreen(
          onConnected: () => _switchTab(NavTab.status),
        );
    }
  }
}
