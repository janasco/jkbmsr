import 'package:flutter_test/flutter_test.dart';
import 'package:jkbmsr_app/modes/bluetooth/services/security_service.dart';

// The control PIN gates writes to real battery hardware. Its database read used
// to swallow every error and return null, so "the store could not be read"
// became indistinguishable from "first run" — and the first-run default '1234'
// was silently accepted by verifyPin. These tests pin the three states apart.

void main() {
  final service = SecurityService();

  tearDown(() {
    service.debugPinReader = null;
  });

  // FIX 5: pre-fix there was no reader seam at all, so this test could not be
  // compiled against the old code; behaviourally, a throwing read was flattened
  // to null by AppDatabase.getValue and verifyPin('1234') returned true.
  test('a failed PIN read fails closed instead of accepting the default',
      () async {
    service.debugPinReader = () async => throw StateError('database is locked');

    expect(await service.verifyPin('1234'), isFalse,
        reason: 'an unreadable store must lock the gate, not accept 1234');
    expect(service.lastVerifyError, contains('could not be read'));
  });

  test('a genuinely unset store still accepts the first-run default', () async {
    service.debugPinReader = () async => null;

    expect(await service.verifyPin('1234'), isTrue);
    expect(service.lastVerifyError, isNull);
  });

  test('an empty stored value is treated as unset, not unreadable', () async {
    service.debugPinReader = () async => '';

    expect(await service.verifyPin('1234'), isTrue);
  });

  test('a stored PIN wins over the first-run default', () async {
    service.debugPinReader = () async => '4321';

    expect(await service.verifyPin('1234'), isFalse);
    expect(await service.verifyPin('4321'), isTrue);
  });

  test('getPin throws on an unreadable store and defaults only when unset',
      () async {
    service.debugPinReader = () async => throw StateError('database is locked');
    expect(service.getPin(), throwsStateError);

    service.debugPinReader = () async => null;
    expect(await service.getPin(), '1234');
  });
}
