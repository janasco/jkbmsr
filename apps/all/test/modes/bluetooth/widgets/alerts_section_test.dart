import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jkbmsr_app/modes/bluetooth/models/bms_models.dart';
import 'package:jkbmsr_app/modes/bluetooth/widgets/alerts_section.dart';

// Only wire resistance and cell count are decoded into BmsAlarms. The panel
// used to call an empty flag set "All systems normal" and "ALL CLEAR", which
// read as a full safety statement about a pack whose over-voltage alarm was
// never decoded at all. The copy now names the checks that ran, and says the
// rest is not decoded.
//
// Cell count is conditional: `cellCountMismatch` is false until both the
// settings snapshot (configured count) and a frame (enabled/reported cells)
// exist, so false does not mean "checked and normal". The panel must not claim
// that check ran when it did not.

BmsStatus _status({int enabledCellCount = 0}) => BmsStatus(
      soc: 50,
      totalVoltage: 26.4,
      currentA: 0,
      powerW: 0,
      remainingCapacityAh: 100,
      nominalCapacityAh: 100,
      cycleCount: 1,
      totalCycleCapacityAh: 100,
      cells: const [],
      enabledCellCount: enabledCellCount,
      timestamp: DateTime(2026, 11, 24, 12),
    );

Widget _wrap(BmsStatus status) => MaterialApp(
      home: Scaffold(
        body: AlertsSection(status: status, isConnected: true),
      ),
    );

void main() {
  testWidgets('an empty flag set names the checks that actually ran', (tester) async {
    await tester.pumpWidget(_wrap(_status()));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.textContaining('Wire resistance'), findsOneWidget);
    expect(find.textContaining('not decoded'), findsOneWidget);

    // The two over-claims this panel used to make.
    expect(find.text('All systems normal'), findsNothing);
    expect(find.text('ALL CLEAR'), findsNothing);
    expect(find.textContaining('No active alarms'), findsNothing);
  });

  // FIX 4: with no settings snapshot, cellCountMismatch is false because it was
  // never computed. Pre-fix the all-clear says "Wire resistance and cell count
  // look normal" and this fails.
  testWidgets('a cell-count comparison that never ran is not called normal',
      (tester) async {
    await tester.pumpWidget(_wrap(_status(enabledCellCount: 0)));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.textContaining('cell count look normal'), findsNothing,
        reason: 'false is not "checked and normal" when it was never computed');
    expect(find.textContaining('Cell count has not been read yet'), findsOneWidget);
    // The wire-resistance claim is decoded and must not be weakened with it.
    expect(find.textContaining('Wire resistance'), findsOneWidget);
  });

  testWidgets('when the comparison ran, the all-clear may name cell count',
      (tester) async {
    await tester.pumpWidget(_wrap(_status(enabledCellCount: 16)));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.textContaining('Wire resistance and cell count look normal'),
        findsOneWidget);
  });
}
