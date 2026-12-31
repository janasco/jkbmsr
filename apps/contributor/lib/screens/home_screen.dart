import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../services/app_info.dart';
import '../services/consent_controller.dart';
import '../services/contribution_uploader.dart';
import '../services/coverage_service.dart';
import '../services/pending_submission_store.dart';
import '../widgets/app_surface.dart';
import '../widgets/brand_mark.dart';
import '../widgets/migration_notice.dart';
import 'capture_screen.dart';
import 'consent_screen.dart';

/// Home.
///
/// The app opens here. Capture is gated on consent: while the gate is covering
/// the shell it cannot be reached at all, and after a decline this button
/// re-opens the consent screen instead of starting a scan.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.coverageService,
    this.pendingStore,
    this.uploader,
  });

  /// Injected for tests; defaults to the real summary endpoint. The fetch is
  /// strictly cosmetic, so nothing on this screen waits for it.
  final CoverageService? coverageService;

  /// The store holding a capture that failed for a retryable reason. Injected
  /// for tests so the real app storage is never touched.
  final PendingSubmissionStore? pendingStore;

  /// The uploader used by Retry. Injected for tests so the request is counted
  /// without reaching the network.
  final ContributionUploader? uploader;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final CoverageService _coverageService;
  late final bool _ownsCoverageService;
  late final PendingSubmissionStore _pendingStore;
  late final ContributionUploader _uploader;
  CorpusCoverage? _coverage;

  /// The single saved capture waiting to be sent, if any.
  PendingSubmission? _pending;

  /// A Retry or Discard is in flight.
  bool _pendingBusy = false;

  /// Migration notice to JK BMS R: dismissed for this session only.
  bool _migrationDismissed = false;

  @override
  void initState() {
    super.initState();
    _ownsCoverageService = widget.coverageService == null;
    _coverageService = widget.coverageService ?? CoverageService();
    _pendingStore = widget.pendingStore ?? PendingSubmissionStore();
    _uploader = widget.uploader ?? ContributionUploader();
    // After the first frame, never during it: the capture flow must be ready
    // before a network request is even attempted.
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadCoverage());
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadPending());
  }

  Future<void> _loadCoverage() async {
    final coverage = await _coverageService.fetch();
    if (!mounted || coverage == null) return;
    setState(() => _coverage = coverage);
  }

  /// Reads the saved capture after the first frame, and again after a capture
  /// flow returns so a failure there shows up without reopening the app.
  Future<void> _loadPending() async {
    final pending = await _pendingStore.load();
    if (!mounted) return;
    setState(() => _pending = pending);
  }

  Future<void> _retryPending() async {
    final pending = _pending;
    if (pending == null || _pendingBusy) return;

    // A capture saved while consent was granted must not be sent after it was
    // withdrawn. The card is hidden in that state too; this is the guard behind
    // that, in case a retry is invoked from somewhere else.
    final consent = ConsentScope.maybeOf(context);
    if (consent != null && !consent.isGranted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(PendingStrings.consentWithdrawn)),
      );
      return;
    }

    // A code was entered for this capture but secure storage could not produce
    // it. Submitting anonymously would silently drop the link and its points,
    // so refuse the retry and keep the payload.
    if (pending.isCodeUnreadable) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(PendingStrings.codeUnreadable)),
      );
      return;
    }

    setState(() => _pendingBusy = true);
    final result = await _uploader.submit(
      pending.payload,
      accountCode: pending.accountCode,
    );
    if (!mounted) return;

    if (result.isSuccess) {
      // The upload succeeded, so the card must go even if the file cleanup
      // fails: leaving a sent capture on screen invites a duplicate submission.
      try {
        await _pendingStore.discard();
      } catch (_) {
        // The server has it; a stale local file is not worth an error screen.
      }
      if (!mounted) return;
      setState(() {
        _pendingBusy = false;
        _pending = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(PendingStrings.retrySucceeded)),
      );
      return;
    }

    // A failed retry keeps the capture. Nothing is cleared, and the reason is
    // reported on the same screen that offers the next attempt.
    setState(() => _pendingBusy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text(PendingStrings.retryFailed)),
    );
  }

  Future<void> _discardPending() async {
    if (_pending == null || _pendingBusy) return;
    setState(() => _pendingBusy = true);
    await _pendingStore.discard();
    if (!mounted) return;
    setState(() {
      _pendingBusy = false;
      _pending = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text(PendingStrings.discarded)),
    );
  }

  @override
  void dispose() {
    if (_ownsCoverageService) _coverageService.close();
    super.dispose();
  }

  Future<void> _startCapture(BuildContext context) async {
    final consent = ConsentScope.maybeOf(context);
    final navigator = Navigator.of(context);
    if (consent == null || consent.isGranted) {
      await navigator.push(
        MaterialPageRoute<void>(builder: (_) => const CaptureScreen()),
      );
      // A submit that failed while the app was in the capture flow may have
      // saved a capture; show it without requiring a restart.
      await _loadPending();
      return;
    }
    // Declined earlier: ask again rather than capture without consent.
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => ConsentScreen(
          controller: consent,
          onDecided: () => navigator.pop(),
        ),
      ),
    );
    await _loadPending();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final consent = ConsentScope.maybeOf(context);
    final canTurnOff = consent?.isGranted ?? false;
    // A saved capture was created under a consent grant. Once it is withdrawn,
    // offering Retry would send it anyway, so the card is not shown at all.
    final pendingVisible = _pending != null && (consent?.isGranted ?? true);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        scheme.surfaceContainerHigh,
                        scheme.surfaceContainerLow,
                      ],
                    ),
                    border: Border.all(color: scheme.outlineVariant),
                    boxShadow: [
                      BoxShadow(
                        color: scheme.shadow.withValues(alpha: 0.08),
                        blurRadius: 24,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: const BrandMark(),
                ),
                const SizedBox(height: 26),
                Text(
                  AppInfo.appName,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall,
                ),
                const SizedBox(height: 10),
                Text(
                  AppInfo.tagline,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.45,
                  ),
                ),
                if (_coverage != null) ...[
                  const SizedBox(height: 18),
                  AppSurface(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    radius: 18,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.battery_charging_full_rounded,
                          size: 16,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            CoverageStrings.line(
                              packs: _coverage!.contributions,
                              models: _coverage!.models,
                            ),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (pendingVisible) ...[
                  const SizedBox(height: 22),
                  _PendingSubmissionCard(
                    busy: _pendingBusy,
                    onRetry: _retryPending,
                    onDiscard: _discardPending,
                  ),
                ],
                const SizedBox(height: 34),
                FilledButton.icon(
                  onPressed: () => _startCapture(context),
                  icon: const Icon(Icons.bluetooth_searching_rounded),
                  label: const Text('Start a capture'),
                ),
                if (canTurnOff) ...[
                  const SizedBox(height: 14),
                  AppSurface(
                    padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
                    radius: 18,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          size: 16,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'Contributing is on',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        TextButton(
                          onPressed: () => consent!.revoke(),
                          child: const Text('Turn off'),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.lock_outline_rounded,
                        size: 14, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Anonymous by design · no account, no identity',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                // Migration notice to the unified JK BMS R app, placed below
                // the primary capture action so it never pushes the core flow
                // off a small screen.
                if (!_migrationDismissed) ...[
                  const SizedBox(height: 22),
                  MigrationNotice(
                    onDismiss: () => setState(() => _migrationDismissed = true),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The compact "one capture waiting" card.
///
/// It is deliberately small and sits beside the primary action rather than
/// taking over Home: a saved capture is an unfinished action, not an error
/// state. Retry and Discard are the only two choices, and both are named for
/// what they do.
class _PendingSubmissionCard extends StatelessWidget {
  const _PendingSubmissionCard({
    required this.busy,
    required this.onRetry,
    required this.onDiscard,
  });

  final bool busy;
  final VoidCallback onRetry;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AppSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            children: [
              Icon(Icons.cloud_upload_outlined, color: scheme.primary),
              Text(
                PendingStrings.cardTitle,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            PendingStrings.cardBody,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton(
                onPressed: busy ? null : onRetry,
                child: busy
                    ? const SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text(PendingStrings.retry),
              ),
              TextButton(
                onPressed: busy ? null : onDiscard,
                child: const Text(PendingStrings.discard),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
