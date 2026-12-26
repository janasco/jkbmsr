import 'package:flutter/material.dart';

import '../../models/device.dart';
import '../../utils/data_freshness.dart';
import 'design_system/colors.dart';
import 'design_system/tokens.dart';
import 'design_system/typography.dart';

/// States that the readings on screen are older than the gateway's own
/// reporting interval.
///
/// Renders nothing for fresh data, so callers can mount it unconditionally.
/// The age is computed locally from [Device.lastSeenAt], not from the server's
/// prose, because a stale response keeps repeating the same "5 min ago" for as
/// long as the screen stays open.
class StaleDataNotice extends StatelessWidget {
  final Device device;
  final DateTime? now;

  const StaleDataNotice({Key? key, required this.device, this.now})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (!isDeviceDataStale(device, now: now)) {
      return const SizedBox.shrink();
    }

    final age = deviceAgeLabel(device, now: now);
    final interval = device.expectedIntervalSeconds;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: JKBMSRTokens.space12),
      padding: const EdgeInsets.all(JKBMSRTokens.space12),
      decoration: BoxDecoration(
        color: context.colors.warning.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(JKBMSRTokens.radius8),
        border:
            Border.all(color: context.colors.warning.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.schedule, size: 18, color: context.colors.warning),
          const SizedBox(width: JKBMSRTokens.space8),
          Expanded(
            child: Text(
              interval == null
                  ? 'Readings are stale: last update $age. The gateway has not reported since.'
                  : 'Readings are stale: last update $age. This gateway normally reports every ${_formatInterval(interval)}.',
              style: JKBMSRTypography.bodySecondary
                  .copyWith(color: context.colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  String _formatInterval(int seconds) {
    if (seconds >= 3600) {
      final hours = seconds ~/ 3600;
      return '$hours ${hours == 1 ? 'hour' : 'hours'}';
    }
    if (seconds >= 60) {
      final minutes = seconds ~/ 60;
      return '$minutes ${minutes == 1 ? 'minute' : 'minutes'}';
    }
    return '$seconds seconds';
  }
}
