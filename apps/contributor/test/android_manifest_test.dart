import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Android Auto Backup would copy `filesDir`, where the pending capture and the
/// exported JSON live. When the donor shares the serial, those files contain the
/// raw serial and the unredacted device-info frame, so a cloud backup would keep
/// data the app told the donor it withheld. The flag is in the manifest, which
/// no Dart test otherwise reads.
void main() {
  test('Android Auto Backup is disabled in the application manifest', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final application =
        RegExp(r'<application\b[^>]*>', dotAll: true).firstMatch(manifest);
    expect(application, isNotNull,
        reason: 'the main manifest must declare an application element');
    expect(
      application!.group(0),
      contains('android:allowBackup="false"'),
      reason: 'filesDir holds withheld serial bytes and must not be backed up',
    );
  });
}
