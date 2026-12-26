import 'package:flutter_test/flutter_test.dart';
import 'package:jkbmsr_app/modes/remote/utils/temperature_format.dart';

void main() {
  test('the -200 °C absent-probe sentinel is not a reported temperature', () {
    expect(isReportedTemperature(-200), isFalse);
    expect(isReportedTemperature(-100), isFalse);
    expect(isReportedTemperature(-40), isTrue);
    expect(isReportedTemperature(0), isTrue);
    expect(isReportedTemperature(28.4), isTrue);
    expect(isReportedTemperature(null), isFalse);
    expect(isReportedTemperature(double.nan), isFalse);
    expect(isReportedTemperature(double.infinity), isFalse);
  });

  test('absent probes render as not connected rather than -200.0 °C', () {
    expect(formatTemperature(-200), 'Not connected');
    expect(formatTemperature(null), 'Not connected');
    expect(formatTemperature(28.44), '28.4 °C');
    expect(formatTemperatureValue(-200), '—');
    expect(formatTemperatureValue(28.44), '28.4°');
  });

  test('summaries keep only reported probes', () {
    expect(reportedTemperatures([-200, 25.0, null, -40, 36.7]), [25.0, -40.0, 36.7]);
    expect(reportedTemperatures([-200, -200, null]), isEmpty);
  });
}
