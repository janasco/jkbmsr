/// Data model representing a gateway/battery alert.
/// Maps exactly to the `/v1/dashboard/alerts` response list item schema.
class Alert {
  final String id;
  final String deviceId;
  final String deviceName;
  final String severity; // 'warning', 'critical'
  final String message;

  /// Raw UTC timestamp ("YYYY-MM-DD HH:MM:SS"), matching the OTA history
  /// shape. This is the only value the app parses; it must never carry a
  /// human string such as "5 min ago".
  final String createdAt;

  /// Prose form of [createdAt] for display only, when the server supplies one.
  final String? createdAtLabel;
  final bool isResolved;
  final String? resolvedAt;

  /// Prose form of [resolvedAt] for display only.
  final String? resolvedAtLabel;

  Alert({
    required this.id,
    this.deviceId = '',
    required this.deviceName,
    required this.severity,
    required this.message,
    required this.createdAt,
    this.createdAtLabel,
    this.isResolved = false,
    this.resolvedAt,
    this.resolvedAtLabel,
  });

  factory Alert.fromJson(Map<String, dynamic> json) {
    return Alert(
      id: json['id'] as String? ?? '',
      deviceId: json['deviceId'] as String? ?? '',
      deviceName: json['deviceName'] as String? ?? '',
      severity: json['severity'] as String? ?? 'warning',
      message: json['message'] as String? ?? '',
      createdAt: json['createdAt'] as String? ?? '',
      createdAtLabel: json['createdAtLabel'] as String?,
      isResolved: json['isResolved'] as bool? ?? false,
      resolvedAt: json['resolvedAt'] as String?,
      resolvedAtLabel: json['resolvedAtLabel'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'deviceName': deviceName,
      'severity': severity,
      'message': message,
      'createdAt': createdAt,
      if (createdAtLabel != null) 'createdAtLabel': createdAtLabel,
      'isResolved': isResolved,
      'resolvedAt': resolvedAt,
      if (resolvedAtLabel != null) 'resolvedAtLabel': resolvedAtLabel,
    };
  }
}
