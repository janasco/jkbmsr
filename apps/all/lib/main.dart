import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'shell/mode_chooser.dart';

/// JK BMS all-in-one app (com.jkbmsr.app).
///
/// Three modes live in one binary:
///   * Remote (cloud monitoring, accounts, push, Cloud Service billing)
///   * Bluetooth (direct local BMS connection, ads + one-time Supporter)
///   * Contributor (anonymous, opt-in data donation)
///
/// The shell only owns the mode chooser. Each mode keeps its own theme,
/// navigation and initialization, and heavy services (Firebase, Play Billing,
/// ads) are initialized only after that mode is opened.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Color(0xFF0F131C),
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const JKBMSRAllInOneApp());
}

class JKBMSRAllInOneApp extends StatelessWidget {
  const JKBMSRAllInOneApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'JK BMS R',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0F131C),
        fontFamily: 'IBMPlexSans',
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF34E3A8),
          secondary: Color(0xFF38BDF8),
          surface: Color(0xFF141B27),
          error: Color(0xFFEF4444),
        ),
      ),
      home: const ModeChooserScreen(),
    );
  }
}
