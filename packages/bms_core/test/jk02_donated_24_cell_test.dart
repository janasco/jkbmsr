import 'package:bms_core/bms_core.dart';
import 'package:test/test.dart';

/// A real 24-cell pack on the 32-cell register layout.
///
/// Provenance: contribution `c_01a29425-cc60-74a7-9ef9-099967acb8b6`, captured
/// 2026-12-20T15:50:34Z from a JK-BD6A24S6PD (hardware 20F, firmware 20.29),
/// donated with the serial shared. It is the first field capture in this suite
/// with **all 24 cells populated** on the 32S layout (the earlier donated 24S
/// case is a 20-cell pack on the old 24S layout; the other 32S fixtures hold
/// 8, 14 or 16 cells).
///
/// It also carries a real probe state the apps must read correctly: Sensor 1
/// reports the **-200.0 °C absent-probe sentinel** while MOSFET and Sensor 2
/// are real readings. The parser keeps the raw value; the UI decides it is not
/// a measurement.
const _devInfo24 =
    '55aaeb9003fa4a4b2d42443641323453365044000018323046000000000032302e32390000002cc301000b00000036303831'
    '3138543636303234393633003132333400000000000000000000000030303030303000003630383131385436363032343936'
    '33004a4b2d424d5300000000000000000000313233343536000000000000000000004a4b2d424d5300000000000000000000'
    'fff9ffff1fa1181e0000000090df01000000c0d8a700a4000000000000000000000001000b20010000000000000000000000'
    '0000000000000000000000000000000000000300000000000000000000000000000009080001640000005f0000003c000000'
    '320000000000000000000000100e00000532001e0a00000000000000010100000000000000fe9f008008000000000000028e';

const _cellInfo24 =
    '55aaeb9002fa9d0ca70caf0c9d0c9d0c9d0ca20ca20c9d0ca50c9d0c9d0ce80cb10ca50ca70caa0cb10caa0ca00c960c960c'
    '960c960c00000000000000000000000000000000ffffff00a50c52000c1476017601730170016d0176017401720174017601'
    '77017b017801760175017a017a017a017a0182017b017e017f017f0100000000000000000000000000000000980100000000'
    '702f0100db1601009703000030f86f01000008005a020101d702000060ea000000000000f12e000064000000b7c301000101'
    '0000000000000000000000000000ff000100000001001f000000e9791f402f000000581e0000000001010c070100525d0000'
    '00000000980130f830f8ec275549860c2f0000008051010000000101000000000000000000fedf7fdc0f0100800b000000a5';

List<int> _bytes(String hex) => [
      for (var i = 0; i + 1 < hex.length; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ];

void main() {
  group('JK02 on a donated JK-BD6A24S6PD (20F/20.29), 24 cells on 32S layout', () {
    test('the device-info frame decodes to the pack it came from', () {
      final info = BmsProtocolHelper.parseJk02DeviceInfoFrame(_bytes(_devInfo24))!;
      expect(info.modelName, 'JK-BD6A24S6PD');
      expect(info.hardwareVersion, '20F');
      expect(info.softwareVersion, '20.29');
    });

    test('all 24 slots decode on the 32S layout and sum to the pack voltage', () {
      final status =
          BmsProtocolHelper.parseJk02CellInfoFrame(_bytes(_cellInfo24), is32s: true)!;

      expect(status.cells, hasLength(24));
      expect(status.enabledCellCount, 24);
      expect(status.totalVoltage, closeTo(77.68, 0.02));
      expect(status.soc, 1);
      expect(status.mosTemp, closeTo(40.8, 0.05));
      expect(status.t2Temp, closeTo(36.7, 0.05));
      // The absent probe sentinel reaches the model intact; presentation
      // helpers (isReportedTemperature) treat it as "not connected".
      expect(status.t1Temp, -200.0);
      expect(status.cells.first.voltage, closeTo(3.229, 0.001));
      expect(status.cells.last.voltage, closeTo(3.222, 0.001));

      final sum = status.cells.fold<double>(0, (a, c) => a + c.voltage);
      expect(sum, closeTo(status.totalVoltage, 0.02));
      for (final cell in status.cells) {
        expect(cell.voltage, inInclusiveRange(2.5, 3.65));
      }
    });

    test('the same bytes read as the 24S layout are not the same pack', () {
      final as24 = BmsProtocolHelper.parseJk02CellInfoFrame(_bytes(_cellInfo24), is32s: false);
      expect(as24 == null || as24.cells.length != 24 || (as24.totalVoltage - 77.68).abs() > 0.5, isTrue);
    });
  });
}
