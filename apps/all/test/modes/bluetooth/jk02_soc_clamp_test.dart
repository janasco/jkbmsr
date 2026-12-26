// State of charge is a percentage. The JK02 decoder was the only percentage in
// the protocol not clamped, so a corrupt-but-checksum-valid frame could render
// "200%" on the dashboard.
import 'package:flutter_test/flutter_test.dart';
import 'package:jkbmsr_app/modes/bluetooth/protocols/bms_protocol.dart';

const _cellInfo24sHex =
    '55aaeb90028cff0c010d010dff0c010d010dff0c010d010d010d010dff0c010d010d010d010d0000'
    '0000000000000000000000000000ffff0000000d000000009d0196018c0187018401840183018401'
    '850181018301860182018201830185010000000000000000000000000000000000000000000003d0'
    '00000000000000000000be00bf00d2000000000000548e0b0100683c0100000000003d0400006400'
    '7904ca0310000101aa06000000000000000000000000070001000000d50200000000aed63b400000'
    '000058aafdff0000000100020000ece64f0000000000000000000000000000000000000000000000'
    '00000000000000000000000000000000000000000000000000000000000000000000000000000000'
    '00000000000000000000000000000000000000cd';

List<int> _bytes(String hex) => [
      for (var i = 0; i + 1 < hex.length; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ];

void _refreshChecksum(List<int> frame) {
  var sum = 0;
  for (var i = 0; i < 299; i++) {
    sum += frame[i];
  }
  frame[299] = sum & 0xFF;
}

void main() {
  test('a JK02 frame claiming 200% SOC decodes as 100%', () {
    final frame = _bytes(_cellInfo24sHex);
    frame[141] = 200; // 24S layout: SOC is byte 141
    _refreshChecksum(frame);

    final status = BmsProtocolHelper.parseJk02CellInfoFrame(frame);

    expect(status, isNotNull);
    expect(status!.soc, 100,
        reason: 'a percentage must stay inside 0..100 no matter what the '
            'frame claims');
  });
}
