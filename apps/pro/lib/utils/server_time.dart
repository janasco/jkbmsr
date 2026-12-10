/// Parses the API's naive UTC timestamps.
///
/// jkbmsr-api stores timestamps as `YYYY-MM-DD HH:MM:SS` with no timezone
/// marker (D1's `datetime('now')`). `DateTime.parse` treats that shape as
/// local time, which silently shifts every age by the device's offset. The
/// server itself appends a `Z` before parsing (see dashboard.ts), so clients
/// must do the same. A value that already carries an offset is left alone.
DateTime? parseServerUtc(String? raw) {
  if (raw == null) return null;
  var value = raw.trim();
  if (value.isEmpty) return null;

  final hasExplicitZone = RegExp(r'(?:Z|[+-]\d{2}:?\d{2})$').hasMatch(value);
  value = value.replaceFirst(' ', 'T');
  if (!hasExplicitZone) value = '${value}Z';
  return DateTime.tryParse(value)?.toUtc();
}
