import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// The unified app that replaces this standalone app.
const String jkCellPlayListingUrl =
    'https://play.google.com/store/apps/details?id=com.jkbmsr.app';

const String migrationNoticeTitle = 'JK BMS R replaces this app';
const String migrationNoticeBody =
    'Remote, Bluetooth and Contributor are now one app.';
const String migrationNoticeOpenLabel = 'Open JK BMS R';
const String migrationNoticeDismissLabel = 'Not now';
const String migrationNoticeOpenFailed = 'Could not open Google Play.';

/// Opens the Play listing in the external store app. Injected so widget tests
/// can assert the exact URI without touching a platform channel.
typedef MigrationStoreLauncher = Future<bool> Function(Uri uri);

Future<bool> launchJkCellStore(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

/// A dismissible card telling users of a retired standalone app to move to
/// JK BMS R. Dismissal lasts for the current session, so it never blocks a
/// workflow permanently and the notice returns after a restart.
class MigrationNotice extends StatelessWidget {
  const MigrationNotice({
    super.key,
    required this.onDismiss,
    this.storeLauncher = launchJkCellStore,
  });

  final VoidCallback onDismiss;
  final MigrationStoreLauncher storeLauncher;

  Future<void> _openStore(BuildContext context) async {
    var opened = false;
    try {
      opened = await storeLauncher(Uri.parse(jkCellPlayListingUrl));
    } catch (_) {
      opened = false;
    }
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(migrationNoticeOpenFailed)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.swap_horiz_rounded, size: 20, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  migrationNoticeTitle,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            migrationNoticeBody,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton(
                onPressed: () => _openStore(context),
                child: const Text(migrationNoticeOpenLabel),
              ),
              TextButton(
                onPressed: onDismiss,
                child: const Text(migrationNoticeDismissLabel),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
