import 'package:bms_core/bms_core.dart';
import 'package:jkbmsr_app/modes/contributor/models/contribution.dart';

/// Real, CRC-valid JK02 frames used by the capture/model tests.
///
/// Provenance:
///  * [devInfo24sHex] — the JK02_24S device-info capture printed in
///    syssi/esphome-jk-bms `jk_bms_ble.cpp` `decode_device_info_` and already
///    asserted by `packages/bms_core`'s tests.
///  * [cellInfo24sHex] — the real JK-B2A24S capture documented in
///    syssi/esphome-jk-bms (`tests/components/jk_bms_ble/frames.h`) and used
///    by `firmware/test/test_jk02_decoder`.
///  * [logbookHex] — the captured logbook frame at syssi/esphome-jk-bms
///    `frames_logbook.h`.
const devInfo24sHex =
    '55aaeb90039f4a4b2d4232413234533135500000000031302e585700000031302e303700000040af0100060000'
    '004a4b2d4232413234533135500000000031323334000000000000000000000000323230343037000032303231'
    '363032303936003030303000496e70757420557365726461746100003132333435360000000000000000000000'
    '000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000'
    '000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000'
    '000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000'
    '000000000000000000000000000000000000000000000000000000000065';

const cellInfo24sHex =
    '55aaeb90028cff0c010d010dff0c010d010dff0c010d010d010d010dff0c010d010d010d010d0000'
    '0000000000000000000000000000ffff0000000d000000009d0196018c0187018401840183018401'
    '850181018301860182018201830185010000000000000000000000000000000000000000000003d0'
    '00000000000000000000be00bf00d2000000000000548e0b0100683c0100000000003d0400006400'
    '7904ca0310000101aa06000000000000000000000000070001000000d50200000000aed63b400000'
    '000058aafdff0000000100020000ece64f0000000000000000000000000000000000000000000000'
    '00000000000000000000000000000000000000000000000000000000000000000000000000000000'
    '00000000000000000000000000000000000000cd';

const logbookHex =
    '55aaeb90051f04000000030000000001ee00000044af5c26001bd85c26001c0000000000000000000000000000'
    '000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000'
    '000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000'
    '000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000'
    '000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000'
    '000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000'
    '00000000000000000000000000000000000000000000000000000000009a';

/// A real donated JK02 cell-info frame whose cell region is entirely zero while
/// the rest of the frame is intact. Kept verbatim so the "no cell data" refusal
/// is pinned to bytes the field produced.
const zeroCellFrameHex =
    '55aaeb9002000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000007d000000000000000000000000000000000072005f00040008000000000000000000f04902000000000000000000000000006f0e000000000000000000000000000000000000ff000000000001000000000063823f400000000000000000000001010b010100b1000000000000007d0030f830f8010091d0c10b790000008051010000000001000000000000000000feff7fdc0f0100800b010000ed';

/// A valid 24S cell-info frame whose 24 cell-voltage slots are zero, with the
/// trailing checksum recomputed. This is the same shape a real capture shows
/// when the sense harness is off, but in the 24S layout the mixed-width test
/// needs (the donated [zeroCellFrameHex] is a 32S frame and does not parse as a
/// 24S sample at all).
String zeroCell24sFrameHex() {
  final bytes = bytesFromHex(cellInfo24sHex);
  for (var i = 0; i < 24; i++) {
    bytes[6 + i * 2] = 0;
    bytes[7 + i * 2] = 0;
  }
  var sum = 0;
  for (var i = 0; i < 299; i++) {
    sum += bytes[i];
  }
  bytes[299] = sum & 0xFF;
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

/// Hex string -> bytes.
List<int> bytesFromHex(String hex) {
  final out = <int>[];
  for (var i = 0; i + 1 < hex.length; i += 2) {
    out.add(int.parse(hex.substring(i, i + 2), radix: 16));
  }
  return out;
}

/// Splits [data] into [size]-byte fragments, as BLE notifications arrive.
List<List<int>> chunk(List<int> data, [int size = 20]) {
  final out = <List<int>>[];
  for (var i = 0; i < data.length; i += size) {
    out.add(data.sublist(i, i + size > data.length ? data.length : i + size));
  }
  return out;
}

/// A small, valid contribution built from the captured fixtures, for UI tests.
Contribution sampleContribution({int sampleCount = 1}) {
  final deviceInfo =
      BmsProtocolHelper.parseJk02DeviceInfoFrame(bytesFromHex(devInfo24sHex));
  final status =
      BmsProtocolHelper.parseJk02CellInfoFrame(bytesFromHex(cellInfo24sHex))!;
  return Contribution.fromCapture(
    app: const AppProvenance(
        version: '0.1.0+1', platform: 'android', osVersion: '34'),
    remoteId: 'AA:BB:CC:11:22:33',
    advertisedName: 'JK_B2A24S15P',
    rssi: -63,
    serviceUuids: const ['0000ffe0-0000-1000-8000-00805f9b34fb'],
    deviceInfo: deviceInfo,
    is32s: false,
    // A real capture is the app's 30-second window at 1 Hz. The default of one
    // sample keeps the unit fixtures small; the store generator asks for the
    // full length so the listing shows a capture rather than a single reading.
    samples: [
      for (var i = 0; i < sampleCount; i++)
        TelemetrySample.fromStatus(status, tOffsetMs: i * 1000),
    ],
    // A real capture always records the raw frames it decoded from; without
    // them the sample showed "0 frames", which no real contribution ever has.
    rawFrames: [
      RawFrame(
          dir: 'rx', tOffsetMs: 0, hex: devInfo24sHex, frameType: 'deviceInfo'),
      for (var i = 0; i < sampleCount; i++)
        RawFrame(
            dir: 'rx',
            tOffsetMs: 40 + i * 1000,
            hex: cellInfo24sHex,
            frameType: 'cellInfo'),
    ],
    contributionId: 'c_01926f6a-1c00-7000-8000-000000000001',
    capturedAt: DateTime.utc(2026, 10, 14, 9, 20),
  );
}
