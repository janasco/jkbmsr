import '../models/device.dart';

/// How long readings may be old before they are treated as stale.
///
/// The device's own reporting interval is the baseline, floored at five
/// minutes so a fast-tier gateway is not flagged for normal jitter. This is
/// deliberately computed locally from `lastSeenAt`: the server's `status`
/// field and its `lastSeen` prose are both snapshots taken when the response
/// was built, and a screen left open with a failed poll otherwise keeps
/// showing the same "5 min ago" forever.
Duration stalenessWindow(Device device) {
  final seconds = device.expectedIntervalSeconds ?? 60;
  final interval = Duration(seconds: seconds < 1 ? 60 : seconds);
  const floor = Duration(minutes: 5);
  return interval > floor ? interval : floor;
}

/// Age of the device's last telemetry, or null when it cannot be measured.
Duration? deviceDataAge(Device device, {DateTime? now}) {
  final lastSeenAt = device.lastSeenAt;
  if (lastSeenAt == null) return null;
  final age = (now ?? DateTime.now().toUtc()).difference(lastSeenAt.toUtc());
  return age.isNegative ? Duration.zero : age;
}

/// True when the last reading is older than [stalenessWindow].
///
/// Unknown age is not stale: "I cannot measure" must never be turned into a
/// confident online claim, and it must not be turned into a fault either. The
/// dashboard still refuses to paint "Online" unless the device says so.
bool isDeviceDataStale(Device device, {DateTime? now}) {
  final age = deviceDataAge(device, now: now);
  if (age == null) return false;
  return age > stalenessWindow(device);
}

String formatAge(Duration age) {
  if (age.inMinutes < 1) return 'just now';
  if (age.inMinutes < 60) return '${age.inMinutes} min ago';
  if (age.inHours < 24) {
    return '${age.inHours} hr ago';
  }
  final days = age.inDays;
  return '$days ${days == 1 ? 'day' : 'days'} ago';
}

/// Locally computed age for display. Falls back to the server's own prose
/// only when `lastSeenAt` is missing or unparseable (older API builds), so a
/// valid timestamp is never replaced by a string that cannot age.
String deviceAgeLabel(Device device, {DateTime? now}) {
  final age = deviceDataAge(device, now: now);
  if (age != null) return formatAge(age);
  final fallback = device.lastSeen.trim();
  return fallback.isEmpty ? 'never' : fallback;
}
