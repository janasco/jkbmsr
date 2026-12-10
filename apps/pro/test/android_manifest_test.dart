// The session JWT is stored in SharedPreferences, so Android Auto Backup
// would carry a live session to another device and bypass the idle lock and
// biometric prompt. The manifest must disable backups.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the application disables Android Auto Backup', () {
    final file = File('android/app/src/main/AndroidManifest.xml');
    expect(file.existsSync(), isTrue,
        reason: 'test must run from the app package root');

    final manifest = file.readAsStringSync();
    final application =
        RegExp(r'<application\b[^>]*>', dotAll: true).firstMatch(manifest);
    expect(application, isNotNull);
    expect(
      application!.group(0),
      contains('android:allowBackup="false"'),
      reason: 'a restorable backup would restore the session token',
    );
  });
}
