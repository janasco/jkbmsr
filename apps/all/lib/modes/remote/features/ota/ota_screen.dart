import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../widgets/shared/design_system/colors.dart';
import '../../widgets/shared/design_system/tokens.dart';
import '../../widgets/shared/labelled_progress.dart';
import '../../widgets/shared/design_system/typography.dart';
import '../../widgets/shared/design_system/components.dart';
import '../../services/api_client.dart';
import '../../models/ota_event.dart';
import '../../utils/device_id.dart';
import '../../utils/error_messages.dart';
import '../alerts/event_log.dart' show formatEventLogTime;

class OTAScreen extends StatefulWidget {
  final String? deviceId;

  /// How often the queued command is polled, and how long to wait before
  /// calling the outcome unconfirmed. Bounded so a "queued" request cannot be
  /// presented as an installed update indefinitely.
  final Duration commandPollInterval;
  final Duration commandTimeout;

  const OTAScreen({
    Key? key,
    this.deviceId,
    this.commandPollInterval = const Duration(seconds: 3),
    this.commandTimeout = const Duration(minutes: 2),
  }) : super(key: key);

  @override
  State<OTAScreen> createState() => _OTAScreenState();
}

class _OTAScreenState extends State<OTAScreen> {
  final APIClient _apiClient = APIClient();
  bool _isLoading = true;
  bool _isChecking = false;
  bool _updateAvailable = false;
  String _currentVersion = '-';
  String _latestVersion = '-';
  String? _activeDeviceId;
  List<OtaEvent> _events = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadOtaData();
  }

  Future<void> _loadOtaData() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      String? targetId = widget.deviceId;

      // Fetch devices if no deviceId was passed
      if (targetId == null || targetId.isEmpty) {
        final devices = await _apiClient.getDevices();
        if (devices.isNotEmpty) {
          targetId = devices.first.id;
        } else {
          setState(() {
            _isLoading = false;
          });
          return;
        }
      }

      final config = await _apiClient.getDeviceConfig(targetId);
      final history = await _apiClient.getOtaHistory(targetId);

      setState(() {
        _activeDeviceId = targetId;
        _currentVersion = config['firmwareVersion'] as String? ?? '-';
        _latestVersion = config['latestFirmwareVersion'] as String? ?? '-';
        _updateAvailable = config['updateAvailable'] as bool? ?? false;
        _events = history;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _error = friendlyErrorMessage(e);
        _isLoading = false;
      });
      JKBMSRToast.show(context, _error ?? 'Failed to load OTA details',
          isError: true);
    }
  }

  Future<void> _checkUpdate() async {
    if (_activeDeviceId == null) return;

    setState(() {
      _isChecking = true;
    });

    try {
      await _apiClient.requestOtaCheck(_activeDeviceId!);
      // Reload configuration after queuing a live server query.
      final config = await _apiClient.getDeviceConfig(_activeDeviceId!);
      final latest = config['latestFirmwareVersion'] as String?;
      setState(() {
        if (latest != null) _latestVersion = latest;
        _updateAvailable = config['updateAvailable'] as bool? ?? false;
      });
      if (_updateAvailable && latest != null) {
        JKBMSRToast.show(context, 'New firmware update $latest is available!');
      } else if (latest != null) {
        JKBMSRToast.show(context, 'Gateway is currently up to date');
      } else {
        // No latest version was reported, so "up to date" would be a claim the
        // response did not support.
        JKBMSRToast.show(
            context, 'The server did not report a latest firmware version');
      }
    } catch (e) {
      JKBMSRToast.show(context, 'Check failed: ${friendlyErrorMessage(e)}',
          isError: true);
    } finally {
      setState(() {
        _isChecking = false;
      });
    }
  }

  void _triggerOTAUpdate() {
    if (_activeDeviceId == null) return;

    showDialog(
      context: context,
      builder: (context) {
        return JKBMSRDialog(
          title: 'Check for firmware update',
          content:
              'Ask the ESP32 gateway to check for a new firmware version. If one is available it will download and install it, and monitoring will pause for 1-2 minutes.',
          confirmText: 'Check now',
          onConfirm: () async {
            Navigator.pop(context);
            await _queueAndWaitForOtaUpdate();
          },
          onCancel: () => Navigator.pop(context),
        );
      },
    );
  }

  /// Queues the check and then follows the command the gateway actually
  /// reports instead of assuming that queuing meant installing.
  ///
  /// `POST /ota/check` only writes a `pending` row; the gateway picks it up on
  /// its next poll and later posts `checking`, `completed` or `failed`.
  /// Without the follow-up, a failed install and a successful one produced the
  /// same toast.
  Future<void> _queueAndWaitForOtaUpdate() async {
    final deviceId = _activeDeviceId;
    if (deviceId == null) return;

    final startingVersion = _currentVersion;
    setState(() => _isChecking = true);
    try {
      final queued = await _apiClient.requestOtaCheck(deviceId);
      final requestId = queued['requestId'] as String?;
      if (!mounted) return;

      final result = await _pollOtaCommand(
        deviceId,
        requestId: requestId,
        startingVersion: startingVersion,
      );
      if (!mounted) return;

      await _loadOtaData();
      if (!mounted) return;

      switch (result.kind) {
        case _OtaOutcomeKind.success:
          JKBMSRToast.show(
            context,
            'Firmware updated to ${result.version}.',
          );
          break;
        case _OtaOutcomeKind.failed:
          JKBMSRToast.show(
            context,
            result.message.isEmpty
                ? 'Firmware update failed.'
                : 'Firmware update failed: ${result.message}',
            isError: true,
          );
          break;
        case _OtaOutcomeKind.checkCompleted:
          JKBMSRToast.show(
            context,
            'The gateway finished its update check. Firmware is still ${result.version}.',
          );
          break;
        case _OtaOutcomeKind.notConfirmed:
          JKBMSRToast.show(
            context,
            'Could not confirm the firmware update. The gateway did not report a result in time.',
            isError: true,
          );
          break;
      }
    } catch (e) {
      if (!mounted) return;
      JKBMSRToast.show(
        context,
        'Update request failed: ${friendlyErrorMessage(e)}',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isChecking = false);
    }
  }

  /// Polls `/ota/command` until it reaches a terminal state or the bounded
  /// timeout expires. Success is only claimed for a terminal state that
  /// actually proves a new firmware landed: a changed `firmwareVersion`, or an
  /// OTA history event with `updateApplied`. A `completed` check with the same
  /// version is reported as a completed check, not as an update.
  Future<_OtaPollResult> _pollOtaCommand(
    String deviceId, {
    String? requestId,
    required String startingVersion,
  }) async {
    final interval = widget.commandPollInterval;
    final attempts = interval.inMilliseconds <= 0
        ? 1
        : (widget.commandTimeout.inMilliseconds / interval.inMilliseconds)
            .ceil()
            .clamp(1, 1000);
    String lastMessage = '';

    for (var attempt = 0; attempt < attempts; attempt++) {
      if (!mounted) {
        return _OtaPollResult(
            _OtaOutcomeKind.notConfirmed, startingVersion, '');
      }

      Map<String, dynamic>? command;
      try {
        command = await _apiClient.getOtaCommand(deviceId);
      } catch (_) {
        // A transient read failure is not a failed update. Keep polling until
        // the deadline; the command row outlives one bad request.
        command = null;
      }

      final commandRequestId = (command?['requestId'] as String?);
      if (requestId != null &&
          commandRequestId != null &&
          commandRequestId != requestId) {
        // The row still describes an older request; wait for this one.
        await Future<void>.delayed(interval);
        continue;
      }

      final status = (command?['status'] as String?)?.toLowerCase();
      final message = (command?['message'] as String?) ?? '';
      if (message.isNotEmpty) lastMessage = message;

      if (status == 'failed') {
        return _OtaPollResult(_OtaOutcomeKind.failed, startingVersion, message);
      }
      if (status == 'completed') {
        final version = await _readFirmwareVersion(deviceId) ?? startingVersion;
        if (_versionChanged(version, startingVersion)) {
          return _OtaPollResult(_OtaOutcomeKind.success, version, message);
        }
        if (await _historyShowsAppliedUpdate(deviceId)) {
          return _OtaPollResult(_OtaOutcomeKind.success, version, message);
        }
        return _OtaPollResult(
          _OtaOutcomeKind.checkCompleted,
          version,
          message,
        );
      }

      await Future<void>.delayed(interval);
    }

    return _OtaPollResult(
      _OtaOutcomeKind.notConfirmed,
      startingVersion,
      lastMessage,
    );
  }

  Future<String?> _readFirmwareVersion(String deviceId) async {
    try {
      final config = await _apiClient.getDeviceConfig(deviceId);
      final version = config['firmwareVersion'] as String?;
      return version == null || version.isEmpty ? null : version;
    } catch (_) {
      return null;
    }
  }

  Future<bool> _historyShowsAppliedUpdate(String deviceId) async {
    try {
      final history = await _apiClient.getOtaHistory(deviceId, limit: 5);
      return history.any((event) => event.updateApplied);
    } catch (_) {
      return false;
    }
  }

  bool _versionChanged(String current, String starting) {
    if (current.isEmpty ||
        current == '-' ||
        starting.isEmpty ||
        starting == '-') {
      return false;
    }
    return current != starting;
  }

  JKBMSRStatus _mapResultStatus(String result) {
    switch (result.toLowerCase()) {
      case 'success':
      case 'succeeded':
        return JKBMSRStatus.online;
      case 'failed':
      case 'error':
        return JKBMSRStatus.critical;
      case 'checking':
        return JKBMSRStatus.warning;
      default:
        return JKBMSRStatus.offline;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.canvas,
      body: _isLoading
          ? const Padding(
              padding: EdgeInsets.all(JKBMSRTokens.space16),
              child: _OtaCardSkeleton(),
            )
          : RefreshIndicator(
              onRefresh: _loadOtaData,
              color: context.colors.accent,
              backgroundColor: context.colors.panel,
              child: ListView(
                padding: const EdgeInsets.all(JKBMSRTokens.space16),
                children: [
                  if (_error != null && _activeDeviceId == null)
                    JKBMSREmptyState(
                      icon: Icons.error_outline,
                      title: 'Could not load OTA details',
                      description: _error!,
                      action: OutlinedButton(
                        onPressed: _loadOtaData,
                        child: const Text('Try Again'),
                      ),
                    )
                  else if (_activeDeviceId == null)
                    JKBMSREmptyState(
                      icon: Icons.battery_alert_outlined,
                      title: 'No battery gateway found',
                      description: 'Please pair a gateway first.',
                      action: ElevatedButton(
                        onPressed: () => context.go('/devices'),
                        child: const Text('View Gateways'),
                      ),
                    )
                  else ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(JKBMSRTokens.space24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'OTA Firmware Updates (${_activeDeviceId != null ? formatGatewayId(_activeDeviceId!) : ''})',
                              style: JKBMSRTypography.cardHeading,
                            ),
                            const SizedBox(height: JKBMSRTokens.space8),
                            Text(
                              'Configure gateway firmware updates over the air securely from Cloudflare R2.',
                              style: JKBMSRTypography.bodySecondary,
                            ),
                            const SizedBox(height: JKBMSRTokens.space24),
                            Row(
                              children: [
                                Expanded(
                                  child: Text('Current Version',
                                      style: JKBMSRTypography.body),
                                ),
                                const SizedBox(width: JKBMSRTokens.space8),
                                Text(
                                  _currentVersion,
                                  style: JKBMSRTypography.monoTechnical
                                      .copyWith(fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                            const SizedBox(height: JKBMSRTokens.space12),
                            Row(
                              children: [
                                Expanded(
                                  child: Text('Latest Server Version',
                                      style: JKBMSRTypography.body),
                                ),
                                const SizedBox(width: JKBMSRTokens.space8),
                                _isChecking
                                    ? const JKBMSRSkeleton(
                                        width: 40, height: 16)
                                    : Text(
                                        _latestVersion,
                                        style: JKBMSRTypography.monoTechnical
                                            .copyWith(
                                          fontWeight: FontWeight.bold,
                                          color: _updateAvailable
                                              ? context.colors.warning
                                              : context.colors.textSecondary,
                                        ),
                                      ),
                              ],
                            ),
                            const SizedBox(height: JKBMSRTokens.space12),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                // push (not go) so back returns to OTA settings instead of exiting.
                                onPressed: () => context.push(
                                  '/firmware${_activeDeviceId != null ? '?deviceId=${Uri.encodeComponent(_activeDeviceId!)}' : ''}',
                                ),
                                icon: const Icon(Icons.fact_check_outlined,
                                    size: 18),
                                label: const Text('View Firmware Releases'),
                              ),
                            ),
                            Divider(
                                height: JKBMSRTokens.space32,
                                color: context.colors.line),
                            Wrap(
                              alignment: WrapAlignment.end,
                              spacing: JKBMSRTokens.space12,
                              runSpacing: JKBMSRTokens.space8,
                              children: [
                                _isChecking
                                    ? const LabelledProgress(
                                        label: 'Checking for firmware',
                                        compact: true,
                                      )
                                    : OutlinedButton(
                                        onPressed: _checkUpdate,
                                        child: const Text('Check Update'),
                                      ),
                                if (_updateAvailable)
                                  ElevatedButton(
                                    onPressed: _triggerOTAUpdate,
                                    style: ElevatedButton.styleFrom(
                                        backgroundColor: context.colors.accent),
                                    child: const Text('Update Now'),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: JKBMSRTokens.space24),
                    Text('Firmware Flash Logs',
                        style: JKBMSRTypography.cardHeading),
                    const SizedBox(height: JKBMSRTokens.space12),
                    if (_events.isEmpty)
                      const JKBMSREmptyState(
                        icon: Icons.history,
                        title: 'No update records',
                        description:
                            'No OTA flash actions have been completed yet.',
                      )
                    else
                      ..._events.map((event) {
                        return Container(
                          margin: const EdgeInsets.only(
                              bottom: JKBMSRTokens.space12),
                          child: Card(
                            child: Padding(
                              padding:
                                  const EdgeInsets.all(JKBMSRTokens.space16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'Version: ${event.offeredVersion}',
                                          style: JKBMSRTypography.body.copyWith(
                                              fontWeight: FontWeight.w600),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const SizedBox(
                                          width: JKBMSRTokens.space8),
                                      JKBMSRStatusBadge(
                                          status: _mapResultStatus(
                                              event.lastResult)),
                                    ],
                                  ),
                                  const SizedBox(height: JKBMSRTokens.space8),
                                  // Status above time, each on its own line: a
                                  // spaceBetween Row with two unconstrained
                                  // Texts clipped at 2x text. The API sends a
                                  // naive UTC string, so it is converted to
                                  // local time like everywhere else.
                                  Text(
                                    'Status: ${event.lastResult}',
                                    style: JKBMSRTypography.bodySecondary
                                        .copyWith(fontSize: 13.0),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: JKBMSRTokens.space4),
                                  Text(
                                    formatEventLogTime(event.createdAt),
                                    style: JKBMSRTypography.label,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                  ]
                ],
              ),
            ),
    );
  }
}

enum _OtaOutcomeKind { success, failed, checkCompleted, notConfirmed }

class _OtaPollResult {
  final _OtaOutcomeKind kind;
  final String version;
  final String message;

  const _OtaPollResult(this.kind, this.version, this.message);
}

/// Loading silhouette of the OTA card: title, description, the current/latest
/// version rows, the "View Firmware Releases" link and the action row —
/// mirroring the loaded [Card]'s section order and 24dp padding.
class _OtaCardSkeleton extends StatelessWidget {
  const _OtaCardSkeleton();

  @override
  Widget build(BuildContext context) {
    return JKBMSRSkeletonCard(
      padding: const EdgeInsets.all(JKBMSRTokens.space24),
      children: [
        const JKBMSRSkeleton(height: 18, width: 240),
        const SizedBox(height: JKBMSRTokens.space8),
        const JKBMSRSkeleton(height: 12),
        const SizedBox(height: JKBMSRTokens.space8),
        const JKBMSRSkeleton(height: 12, width: 200),
        const SizedBox(height: JKBMSRTokens.space24),
        Row(
          children: const [
            JKBMSRSkeleton(width: 96, height: 14),
            Spacer(),
            JKBMSRSkeleton(width: 56, height: 14),
          ],
        ),
        const SizedBox(height: JKBMSRTokens.space12),
        Row(
          children: const [
            JKBMSRSkeleton(width: 140, height: 14),
            Spacer(),
            JKBMSRSkeleton(width: 40, height: 14),
          ],
        ),
        const SizedBox(height: JKBMSRTokens.space12),
        const JKBMSRSkeleton(width: 170, height: 16),
        const SizedBox(height: JKBMSRTokens.space32),
        Align(
          alignment: Alignment.centerRight,
          child: const JKBMSRSkeleton(
              width: 130, height: 40, borderRadius: JKBMSRTokens.radius8),
        ),
      ],
    );
  }
}
