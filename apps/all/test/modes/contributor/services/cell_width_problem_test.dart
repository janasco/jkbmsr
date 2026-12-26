import 'package:bms_core/bms_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jkbmsr_app/modes/contributor/l10n/strings.dart';
import 'package:jkbmsr_app/modes/contributor/services/capture_service.dart';

import '../support/jk02_fixtures.dart';

/// The pure "is this one coherent cell series?" decision.
///
/// The capture rule used to be "any sample carries a cell", which accepted one
/// good frame followed by a dropped sense harness. The series then failed
/// server-side triage on cell-width consistency and sample/frame parity. These
/// cases pin the stricter decision so it cannot regress to "any".
void main() {
  BmsStatus statusWithCells(String hex) =>
      BmsProtocolHelper.parseJk02CellInfoFrame(bytesFromHex(hex), is32s: false)!;

  test('one good frame and one zero-cell frame is not a coherent series', () {
    final good = statusWithCells(cellInfo24sHex);
    final zero = statusWithCells(zeroCell24sFrameHex());

    expect(good.cells, isNotEmpty);
    expect(zero.cells, isEmpty);
    expect(
      Jk02CaptureSession.cellWidthProblem([good, zero]),
      CellWidthProblem.someZeroCells,
    );
    expect(
      Jk02CaptureSession.cellWidthProblem([zero]),
      CellWidthProblem.allZeroCells,
    );
    expect(
      Jk02CaptureSession.cellWidthProblem([good, good]),
      CellWidthProblem.none,
    );
  });

  test('a changed cell count across samples is refused, naming the counts', () {
    final sixteen = statusWithCells(cellInfo24sHex);
    // A manufactured status with a different cell count is enough: the rule is
    // about the series, not about which frame produced it.
    final eight = BmsStatus(
      cells: sixteen.cells.take(8).toList(),
      timestamp: sixteen.timestamp,
    );

    expect(
      Jk02CaptureSession.cellWidthProblem([sixteen, eight]),
      CellWidthProblem.inconsistentWidths,
    );
    expect(
      Jk02CaptureSession.cellWidthProblem(const []),
      CellWidthProblem.noSamples,
    );
    expect(CaptureStrings.inconsistentCellWidths(16, 8), contains('16 and 8'));
  });
}
