import '../services/theme_service.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'in_app_browser.dart';
import 'motion_kit.dart';

class AboutModal extends StatelessWidget {
  final VoidCallback onClose;
  const AboutModal({super.key, required this.onClose});

  @override
  Widget build(BuildContext context) {
    // The mark scales with the device so it stays proportionate on small and
    // large screens. `BoxFit.contain` (not `cover`) is required: StaggerIn
    // lays its children out in a stretched Column, so the image box is
    // full-width — a `cover` fit scaled the tile to fill that wide, short box
    // and showed only the middle strip of the logo.
    final double logoSize =
        (MediaQuery.sizeOf(context).shortestSide * 0.22).clamp(72.0, 112.0);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppColors.bgCard(context),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppColors.borderColor(context)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.6),
              blurRadius: 28,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: StaggerIn(
          stepMs: 70,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.asset(
                // The mark is a dark tile on dark surfaces and a white tile
                // with a dark-on-white mark on light surfaces, so it reads
                // against whichever theme the app is currently using.
                AppColors.isDark(context)
                    ? 'assets/bluetooth/icon/app_icon.png'
                    : 'assets/bluetooth/icon/app_icon_light.png',
                width: logoSize,
                height: logoSize,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) => Container(
                  width: logoSize,
                  height: logoSize,
                  color: const Color(0xFF1E2830),
                  child: const Icon(Icons.bolt_rounded, color: Color(0xFF10B981), size: 36),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'About JK BMS Bluetooth',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textPrimary(context)),
            ),
            const SizedBox(height: 4),
            const _AboutVersionLine(),
            const SizedBox(height: 12),
            Text(
              'JK BMS Bluetooth connects directly to your JK-BMS Bluetooth module for real-time '
              'telemetry, cell-level diagnostics, and power-flow visualization, with hardware '
              'control where the JK-BMS protocol supports it.',
              textAlign: TextAlign.left,
              // Theme-aware muted tone: the dark-theme grey literal was ~2.3:1
              // on the light card.
              style: TextStyle(fontSize: 12, color: AppColors.textMuted(context), height: 1.45),
            ),
            const SizedBox(height: 8),
            const Text(
              'JK BMS Remote is an independent project and is not affiliated with, endorsed by, or '
              'sponsored by JK-BMS.',
              textAlign: TextAlign.left,
              style: TextStyle(fontSize: 11, color: Color(0xFF64748B), height: 1.45),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1E2830),
                  foregroundColor: const Color(0xFF38BDF8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                // Opens in our own sandboxed browser (header/footer chrome,
                // navigation locked to jkbmsr.com) instead of bouncing the
                // user to the system browser. See in_app_browser.dart.
                onPressed: () => Navigator.of(context).push(
                  InAppBrowserModal.route(
                    initialUrl: 'https://www.jkbmsr.com',
                    title: 'JKBMSR',
                  ),
                ),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('Visit www.jkbmsr.com', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF64748B),
                  side: BorderSide(color: AppColors.borderColor(context)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                onPressed: onClose,
                child: const Text('CLOSE', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The installed version, read from the package rather than hardcoded.
///
/// This line used to read "Version 4.17.24 (Build 44)" forever, so a bug report
/// quoting it named a build the reporter was not running. When the package
/// cannot be read it says "unknown" instead of guessing.
class _AboutVersionLine extends StatefulWidget {
  const _AboutVersionLine();

  @override
  State<_AboutVersionLine> createState() => _AboutVersionLineState();
}

class _AboutVersionLineState extends State<_AboutVersionLine> {
  String _version = 'unknown';
  String _build = 'unknown';

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _version = info.version;
        _build = info.buildNumber;
      });
    } catch (_) {
      // Leave the honest defaults; a stale literal would be worse.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      'Version $_version (Build $_build)',
      textAlign: TextAlign.center,
      style: const TextStyle(
        fontSize: 12,
        color: Color(0xFF10B981),
        fontFamily: 'monospace',
        fontWeight: FontWeight.bold,
      ),
    );
  }
}
