import 'dart:async';

import 'package:flutter/material.dart';

import 'screens/home_screen.dart';
import 'services/consent_controller.dart';
import 'services/consent_store.dart';
import 'services/coverage_service.dart';
import 'services/play_update_coordinator.dart';
import 'theme/app_theme.dart';
import 'widgets/consent_gate.dart';
import 'widgets/app_update_prompt.dart';

/// Entry point for the Contributor mode inside the unified app.
///
/// Loads the persisted consent decision before the first frame so a returning
/// user goes straight to the shell and a first-run user sees the gate without
/// a flash.
class ContributorModeRoot extends StatefulWidget {
  const ContributorModeRoot({super.key, this.coverageService});

  /// Injected by tests so the home screen's cosmetic fetch never reaches the
  /// network; production leaves it null.
  final CoverageService? coverageService;

  @override
  State<ContributorModeRoot> createState() => _ContributorModeRootState();
}

class _ContributorModeRootState extends State<ContributorModeRoot> {
  late final Future<ConsentController> _consent = () async {
    final controller = ConsentController(store: SharedPreferencesConsentStore());
    await controller.load();
    return controller;
  }();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ConsentController>(
      future: _consent,
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Scaffold(
            backgroundColor: Color(0xFF0F131C),
            body: Center(
              child: SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(color: Color(0xFFF59E0B)),
              ),
            ),
          );
        }
        return ContributorApp(
          consent: snapshot.data,
          coverageService: widget.coverageService,
        );
      },
    );
  }
}


/// Root widget for JK BMS Contributor.
class ContributorApp extends StatefulWidget {
  const ContributorApp({super.key, this.consent, this.coverageService});

  /// Injected by `main` with the persisted store. Left null for a widget test
  /// that only wants the shell: the fallback keeps everything local and never
  /// touches a platform plugin.
  final ConsentController? consent;

  /// Injected by a test so the home screen's cosmetic fetch never reaches the
  /// network.
  final CoverageService? coverageService;

  static final ConsentController _fallback =
      ConsentController(store: InMemoryConsentStore());

  @override
  State<ContributorApp> createState() => _ContributorAppState();
}

class _ContributorAppState extends State<ContributorApp>
    with WidgetsBindingObserver {
  final _navigatorKey = GlobalKey<NavigatorState>();
  late final PlayUpdateCoordinator _updateCoordinator;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Check once per launch and again on resume, so a flexible download that
    // finished while the app was away still offers its restart. Contributor is
    // Play-only: a non-Play install does nothing (no APK channel exists).
    _updateCoordinator = PlayUpdateCoordinator(
      contextProvider: () => _navigatorKey.currentContext,
      appName: 'JK BMS R',
    )..start();
    registerUpdateCoordinator(_updateCoordinator);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _updateCoordinator.checkOnLaunch(),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unregisterUpdateCoordinator(_updateCoordinator);
    unawaited(_updateCoordinator.dispose());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _updateCoordinator.handleAppLifecycleState(state);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'JK BMS R',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigatorKey,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      home: ConsentGate(
        controller: widget.consent ?? ContributorApp._fallback,
        child: HomeScreen(coverageService: widget.coverageService),
      ),
    );
  }
}
