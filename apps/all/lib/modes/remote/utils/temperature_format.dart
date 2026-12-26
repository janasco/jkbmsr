// Presentation rules for BMS temperature readings.
//
// Several JK-BMS models report -200.0 °C for a temperature probe that is not
// connected (seen in donated captures for JK-BD6A24S6PD, JK-PB2A16S20P and
// JK-B1A24S15P). Anything at or below -100 °C is that sentinel, not a
// temperature. Showing it as a real reading paints a "Cold" tile at -200 °C
// and can feed a bogus value into summaries.
const double kTemperatureAbsentMaxC = -100.0;

bool isReportedTemperature(num? celsius) =>
    celsius != null &&
    celsius.isFinite &&
    celsius > kTemperatureAbsentMaxC;

/// Metric-row wording: "28.4 °C" or "Not connected".
String formatTemperature(num? celsius, {String unit = ' °C', int digits = 1}) {
  if (!isReportedTemperature(celsius)) return 'Not connected';
  return '${celsius!.toStringAsFixed(digits)}$unit';
}

/// Compact numeric tile: "28.4°" or "—".
String formatTemperatureValue(num? celsius, {int digits = 1}) {
  if (!isReportedTemperature(celsius)) return '—';
  return '${celsius!.toStringAsFixed(digits)}°';
}

/// The reported probe readings among [values], in input order.
List<double> reportedTemperatures(Iterable<num?> values) {
  final reported = <double>[];
  for (final value in values) {
    if (value != null && isReportedTemperature(value)) {
      reported.add(value.toDouble());
    }
  }
  return reported;
}
