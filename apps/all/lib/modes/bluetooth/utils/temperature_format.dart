// Presentation rules for BMS temperature readings.
//
// Several JK-BMS models report -200.0 °C for a temperature probe that is not
// connected (seen in donated captures for JK-BD6A24S6PD, JK-PB2A16S20P and
// JK-B1A24S15P). Anything at or below -100 °C is that sentinel, not a
// temperature; show it as absent instead of "-200.0 °C / Cold".
const double kTemperatureAbsentMaxC = -100.0;

bool isReportedTemperature(num? celsius) =>
    celsius != null &&
    celsius.isFinite &&
    celsius > kTemperatureAbsentMaxC;

/// "28.4 °C" or "—" when the probe is not connected.
String formatTemperature(num? celsius, {String unit = ' °C', int digits = 1}) {
  if (!isReportedTemperature(celsius)) return '—';
  return '${celsius!.toStringAsFixed(digits)}$unit';
}

/// Reported readings among [values], in input order.
List<double> reportedTemperatures(Iterable<num?> values) {
  final reported = <double>[];
  for (final value in values) {
    if (value != null && isReportedTemperature(value)) {
      reported.add(value.toDouble());
    }
  }
  return reported;
}
