import 'package:flutter/material.dart';

import '../modes/bluetooth/main.dart' show BluetoothModeRoot;
import '../modes/contributor/main.dart' show ContributorModeRoot;
import '../modes/remote/main.dart' show RemoteModeRoot;

/// The first screen of the unified app: pick Remote, Bluetooth or Contributor.
///
/// The three existing app seals (cloud, Bluetooth rune, heart) identify the
/// modes. The chooser is shown on every cold launch; Android back from a mode
/// returns here.
class ModeChooserScreen extends StatelessWidget {
  const ModeChooserScreen({super.key});

  void _open(BuildContext context, Widget mode) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => mode),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F131C),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Image.asset(
                      'assets/shell/logo.png',
                      width: 112,
                      height: 112,
                      fit: BoxFit.contain,
                      semanticLabel: 'JK BMS mark',
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'JK BMS R',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Choose what you want to do',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF94A3B8), fontSize: 15),
                  ),
                  const SizedBox(height: 28),
                  _ModeCard(
                    key: const ValueKey('mode-remote'),
                    asset: 'assets/shell/remote.png',
                    title: 'Remote',
                    subtitle: 'Cloud monitoring, alerts, history and gateway settings',
                    accent: const Color(0xFF34E3A8),
                    onTap: () => _open(context, const RemoteModeRoot()),
                  ),
                  const SizedBox(height: 12),
                  _ModeCard(
                    key: const ValueKey('mode-bluetooth'),
                    asset: 'assets/shell/bluetooth.png',
                    title: 'Bluetooth',
                    subtitle: 'Connect directly to a JK-BMS pack, no account needed',
                    accent: const Color(0xFF38BDF8),
                    onTap: () => _open(context, const BluetoothModeRoot()),
                  ),
                  const SizedBox(height: 12),
                  _ModeCard(
                    key: const ValueKey('mode-contributor'),
                    asset: 'assets/shell/contributor.png',
                    title: 'Contributor',
                    subtitle: 'Donate anonymous captures to improve JK-BMS support',
                    accent: const Color(0xFFF59E0B),
                    onTap: () => _open(context, const ContributorModeRoot()),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'One app for three tools. JK BMS R is an independent app and is not '
                    'affiliated with, endorsed by or sponsored by JK-BMS.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF64748B), fontSize: 11, height: 1.4),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    super.key,
    required this.asset,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.onTap,
  });

  final String asset;
  final String title;
  final String subtitle;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF141B27),
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: accent.withValues(alpha: 0.28)),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.asset(asset, width: 58, height: 58, fit: BoxFit.cover),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12.5, height: 1.3),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.chevron_right_rounded, color: accent),
            ],
          ),
        ),
      ),
    );
  }
}
