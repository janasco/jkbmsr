/// Parsing for timestamps the dashboard API returns.
///
/// The authoritative shape is a zone-less UTC timestamp
/// ("YYYY-MM-DD HH:MM:SS") or an ISO-8601 string. Both alerts and OTA history
/// now send that raw value; a human label such as "5 min ago" is a separate
/// field and must not be parsed as a time.
///
/// The relative fallback exists only for payloads written before that
/// contract: alert responses were cached locally while `createdAt` still held
/// prose, and an app update can read one of those entries before the next
/// live fetch replaces it. It is deliberately narrow — anything that does not
/// match the server's four prose forms returns null rather than a guess.
library;

/// Parses a raw API timestamp, falling back to the server's old relative
/// prose encoding for pre-contract cached payloads. Returns null when the
/// value cannot be read as a time, so callers can say "unknown" instead of
/// treating it as the oldest possible moment.
DateTime? parseBackendTime(String raw, {DateTime? now}) {
  final text = raw.trim();
  if (text.isEmpty) return null;

  final parsed = _parseRaw(text);
  if (parsed != null) return parsed;

  return _parseLegacyRelative(text, now ?? DateTime.now());
}

DateTime? _parseRaw(String text) {
  var normalized = text;
  if (normalized.contains(' ') && !normalized.contains('T')) {
    normalized = normalized.replaceFirst(' ', 'T');
  }
  final hasZone = normalized.endsWith('Z') ||
      RegExp(r'[+-]\d{2}:?\d{2}$').hasMatch(normalized);
  if (!hasZone) normalized = '${normalized}Z';
  return DateTime.tryParse(normalized);
}

DateTime? _parseLegacyRelative(String text, DateTime now) {
  final lower = text.toLowerCase();
  if (lower == 'just now') return now;
  if (lower == 'never') return null;

  final match = RegExp(r'^(\d+)\s+(min|hr|day)s?\s+ago$').firstMatch(lower);
  if (match == null) return null;

  final value = int.tryParse(match.group(1)!);
  if (value == null) return null;

  switch (match.group(2)) {
    case 'min':
      return now.subtract(Duration(minutes: value));
    case 'hr':
      return now.subtract(Duration(hours: value));
    case 'day':
      return now.subtract(Duration(days: value));
    default:
      return null;
  }
}
