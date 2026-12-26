import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jkbmsr_app/modes/bluetooth/models/bms_models.dart';
import 'package:jkbmsr_app/modes/bluetooth/utils/temperature_format.dart';
import 'package:jkbmsr_app/modes/bluetooth/widgets/temperatures_section.dart';

void main() {
  test('the -200 °C absent-probe sentinel is not a temperature reading', () {
    expect(isReportedTemperature(-200), isFalse);
    expect(isReportedTemperature(-100), isFalse);
    expect(isReportedTemperature(-40), isTrue);
    expect(isReportedTemperature(0), isTrue);
    expect(isReportedTemperature(null), isFalse);
    expect(formatTemperature(-200), '—');
    expect(formatTemperature(28.44), '28.4 °C');
    expect(reportedTemperatures([-200, 25, null, 36.7]), [25, 36.7]);
  });

  testWidgets('temperatures section shows absent probes as a dash, not -200.0 °C', (tester) async {
    final status = BmsStatus(
      timestamp: DateTime.utc(2026, 12, 20),
      brand: BmsBrand.jkbms,
      modelName: 'JK-BMS',
      totalVoltage: 52.6,
      currentA: 0,
      powerW: 0,
      soc: 98,
      mosTemp: 40.8,
      t1Temp: -200,
      t2Temp: 36.7,
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: TemperaturesSection(status: status, isConnected: true)),
    ));
    await tester.pump();
    expect(find.text('40.8 °C'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    expect(find.text('36.7 °C'), findsOneWidget);
    expect(find.textContaining('-200'), findsNothing);
  });
}
