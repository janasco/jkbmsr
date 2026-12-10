/// User-facing copy for the Phase 4 consent and review flows, in one place.
///
/// **Localisation decision.** `apps/ble` and `apps/pro` ship **no** Flutter
/// localisation mechanism: there is no `flutter_localizations`, no `intl`, no
/// `.arb` file and no generated `AppLocalizations` in either app or in
/// `packages/`; their user-facing strings are inline English literals. Rather
/// than introduce a localisation framework that the shipping apps do not use
/// (and which would then need a real translator workflow), Contributor follows
/// the family and keeps the copy here — one file — so a future localisation
/// pass has a single source to extract from. This file is the answer to "where
/// is the copy", not an l10n framework.
library;

import '../services/ble_transport.dart';
import '../services/contribution_uploader.dart';

/// Copy for the first-run consent screen (plan §3.1).
abstract final class ConsentStrings {
  static const String title = 'Before you contribute';

  static const String intro =
      'JK BMS Contributor is anonymous and opt-in. Nothing is captured or sent '
      'until you switch it on below.';

  static const String collectedTitle = 'What we collect';
  static const List<String> collected = [
    "Real JK02 frames from your JK-BMS: the battery's own bytes",
    'Device model, hardware and firmware version strings',
    'Decoded telemetry samples: voltage, current, temperature, state of charge, '
        'cell voltages and alarm flags',
    'Optionally, a settings snapshot and the on-board logbook',
    'Your app build and phone details (platform and OS version, never the '
        'phone model)',
  ];

  static const String notCollectedTitle = 'What we never collect';
  static const List<String> notCollected = [
    'No account, no email, no name. You are never identified',
    'No location, contacts, files, phone state or advertising ID',
    'The battery serial number (withheld by default; you can opt in per '
        'contribution)',
    'The full Bluetooth/MAC address: only the vendor prefix is kept',
    "Day-level device dates. The manufacturing date is kept only as a year "
        'and month',
  ];

  static const String detailsTitle = 'The details, honestly';

  /// Deliberately says nothing about a coarse **country** code. The backend
  /// only stores one when the payload sets `storeCountry: true`, and this
  /// client never does, so no country is ever kept and the review screen offers
  /// no control for it. Promising an opt-in the app does not provide would make
  /// the copy untrue — which is the one thing this app cannot afford. Do not
  /// add a country sentence back unless the field and its toggle are wired too.
  static const List<String> details = [
    'Each contribution carries a UTC timestamp for when it was captured, so '
        'contributions can be ordered. It is not linked to you.',
    'The server sees the connecting IP address in order to answer the request. '
        'It is not stored.',
    'You see the exact payload before anything is sent, and you can switch off '
        'each field the review shows.',
  ];

  static const String optInLabel = 'I agree to contribute my device data';

  static const String accept = 'I understand, contribute';
  static const String decline = 'Not now';

  static const String declineNote =
      'The app still works. To contribute later, tap Start a capture and agree '
      'when asked.';
}

/// Copy for the home screen's corpus line.
///
/// The counts come from the aggregate-only summary endpoint; there is no
/// fallback figure, so a failed fetch removes the line instead of showing an
/// old or invented number.
abstract final class CoverageStrings {
  /// "12 packs contributed · 9 models so far", with the singular forms used
  /// where they apply.
  static String line({required int packs, required int models}) {
    final packWord = packs == 1 ? 'pack' : 'packs';
    final modelWord = models == 1 ? 'model' : 'models';
    return '$packs $packWord contributed · $models $modelWord so far';
  }
}

/// Copy for the scan flow.
///
/// A scan can fail for reasons the user can fix (Bluetooth off, a permission
/// not granted, Location Services off). Those are expected states, not errors,
/// so each maps to a plain, actionable sentence rather than a raw
/// `PlatformException` — the reason is logged separately, never shown as the
/// product. The screen offers "Try again" beside every one of these.
abstract final class ScanStrings {
  /// Turns a [BleScanFailureKind] into the sentence the user sees.
  static String scanFailure(BleScanFailureKind kind) {
    switch (kind) {
      case BleScanFailureKind.bluetoothOff:
        return 'Bluetooth is off. Turn Bluetooth on to scan for your JK-BMS.';
      case BleScanFailureKind.permissionDenied:
        return 'JK BMS Contributor needs Bluetooth permission to scan. Allow it '
            'and try again.';
      case BleScanFailureKind.locationServicesOff:
        return 'Turn on Location Services, then try again. Android needs it to '
            'scan for Bluetooth devices.';
      case BleScanFailureKind.unsupported:
        return 'This device does not support Bluetooth LE, so it cannot scan '
            'for a JK-BMS.';
      case BleScanFailureKind.other:
        return 'Could not start the scan. Please try again.';
    }
  }
}

/// Copy for the capture flow (connect → collect → build).
///
/// A capture fails for reasons the user can fix — Bluetooth switched off
/// mid-session, the pack moving out of range — as well as for protocol reasons
/// (no device-info, no telemetry) and generic GATT errors. `CaptureService`
/// classifies the thrown error and returns the sentence from [captureFailure],
/// keeping the raw cause in the logs; the error view's "Try again" restarts the
/// scan beside every one of these.
abstract final class CaptureStrings {
  /// The user pressed Stop before any usable sample arrived. This is a
  /// cancellation, not a verdict about the pack.
  static const String stoppedTitle = 'Capture stopped';
  static const String stoppedBody =
      'You stopped this capture, so nothing was recorded and nothing was sent. '
      'The battery was not changed.';

  /// Shown on the result screen when the user stopped after samples had already
  /// arrived, so the shorter capture is stated instead of looking complete.
  static const String stoppedEarly =
      'You stopped this capture early, so it carries only the samples collected '
      'before you tapped Stop.';

  /// The BMS never answered the device-info request: the wrong device, or not a
  /// JK-BMS.
  static const String noDeviceInfo =
      'No device-info response from the BMS (frame 0x03). Is this a JK-BMS?';

  /// The connection worked but no telemetry frames arrived in the window.
  static const String noCellInfo =
      'No cell-info frames arrived (frame 0x02). Nothing to contribute.';

  /// Frames arrived, but every one reported zero volts for every cell.
  ///
  /// Two real captures arrived in this state (75 and 76 samples, the cell region of
  /// every frame zero, everything else parsing). It is a pack on a bench or with its
  /// balance wires off, and it teaches nothing, so it is refused rather than stored.
  static const String noCellVoltages =
      'The pack reported no cell voltages. Check the balance wires and that the '
      'pack is switched on, then try again.';

  /// Some frames carried cells and some carried none. The series is not one
  /// coherent pack window, so it cannot be donated as if it were.
  static const String someZeroCellSamples =
      'Some cell-info frames reported no cell voltages while others did, so '
      'this capture is incomplete. Check the balance wires and that the pack is '
      'switched on, then try again.';

  /// Every frame carried cells, but the count changed during the window. Naming
  /// both counts is what makes the message actionable.
  static String inconsistentCellWidths(int first, int second) =>
      'The number of cells changed during the capture (saw $first and $second '
      'cells), so this capture cannot be used. Check the balance wires, then '
      'try again.';

  /// A frame was stored as raw bytes but could not be decoded into a sample.
  /// Included beside the reason so the parity failure is never unexplained.
  static String undecodedFrames(int count) => count == 1
      ? '1 cell-info frame could not be decoded.'
      : '$count cell-info frames could not be decoded.';

  /// The notification stream ended, or delivered nothing for several seconds,
  /// before the collection window finished. The link stopped; the pack did not
  /// necessarily.
  static const String linkStopped =
      'The link to your JK-BMS stopped during the capture, so this capture is '
      'incomplete. Keep the pack powered and nearby, then try again.';

  /// Turns a [BleCaptureFailureKind] into the sentence the user sees.
  static String captureFailure(BleCaptureFailureKind kind) {
    switch (kind) {
      case BleCaptureFailureKind.bluetoothOff:
        return 'Bluetooth is off. Turn Bluetooth on to capture from your JK-BMS.';
      case BleCaptureFailureKind.outOfRange:
        return 'Lost the connection to your JK-BMS. Keep the pack powered and '
            'nearby, then try again.';
      case BleCaptureFailureKind.other:
        return 'The capture failed. Please try again.';
    }
  }
}

/// Copy for the review-before-submit screen (plan §3.4).
abstract final class ReviewStrings {
  static const String title = 'Review before you contribute';

  /// "the fields", not "anything": the envelope (`contributionId`,
  /// `capturedAt`, `consent`, `redaction`, `sizeBytes`) is always present, so
  /// only the fields the screen lists are actually controllable.
  static const String intro =
      'This is the exact data that would be sent. Uncheck the fields you do not '
      'want to share.';

  static const String serialLabel = 'Serial number';
  static const String serialDescription =
      'Off by default. Turn this on only if you want to share it.';

  static const String omittedTitle = 'These fields will be omitted';

  static const String submit = 'Submit contribution';
  static const String discard = 'Discard';
}

/// Copy for the submit + offline-export flow (plan §3.5).
///
/// Every user-visible string for a submit lives here, including the mapping
/// from a [SubmitFailureKind] to a sentence, so the wording is in one place and
/// can be asserted directly in a test without mounting a widget.
abstract final class SubmitStrings {
  static const String submitting = 'Sending your contribution…';
  static const String exportButton = 'Export file instead';
  static const String exporting = 'Preparing the file…';

  // Success ----------------------------------------------------------------
  static const String successTitle = 'Contribution received';
  static const String successBody =
      'Thank you. It is stored anonymously: no account was created and '
      'nothing identifies you.';
  static const String successReceiptLabel = 'Receipt id';

  /// The returned `id`, shown verbatim. It is the server's own receipt and the
  /// only proof of the submission.
  static String successReceipt(String id) => id;

  static const String done = 'Done';

  // Result screen ----------------------------------------------------------
  static const String sentTitle = 'Contribution sent';

  /// The discard action is destructive: it throws away a capture that took 30
  /// seconds to collect, so it is named for what it does and confirmed first.
  static const String discardCapture = 'Discard capture';
  static const String discardConfirmTitle = 'Discard this capture?';
  static const String discardConfirmBody =
      'This capture will be deleted and cannot be recovered. If you want to '
      'keep it, choose Review & contribute.';
  static const String discardConfirmKeep = 'Keep it';

  // Failure ----------------------------------------------------------------
  /// Offered beside every failure that keeps the export path. It names the
  /// control (the share sheet) instead of promising a later send to a
  /// destination the app does not have.
  static const String exportHint =
      'You can also export a copy as a file and choose where it goes.';

  /// Shown when a second retryable failure replaced the capture that was
  /// already waiting, so "keep the newest" is stated rather than silent.
  static const String replacedPendingHint =
      'A newer capture replaced the one that was already waiting to be sent.';

  static const String tryAgain = 'Try again';

  /// Turns a [SubmitFailure] into the sentence the user sees. The status code
  /// and any `Retry-After` are reported honestly rather than smoothed over.
  ///
  /// [savedForRetry] is set only when the capture really was persisted. A
  /// retryable failure that could not be saved says the export path is the only
  /// copy, rather than claiming a saved capture that does not exist.
  static String failureMessage(
    SubmitFailure failure, {
    bool savedForRetry = false,
  }) {
    switch (failure.kind) {
      case SubmitFailureKind.offline:
        return savedForRetry
            ? 'Could not reach the server. This capture is saved on this '
                'phone, so you can send it again from Home. You can also '
                'export a copy as a file.'
            : 'Could not reach the server. Check your connection. You can also '
                'export a copy as a file.';
      case SubmitFailureKind.invalid:
        return 'The server could not read this contribution. This is likely a '
            'problem in the app, so please try again after updating it.';
      case SubmitFailureKind.tooLarge:
        return 'This contribution is larger than the 256 KB the server '
            'accepts, so it cannot be sent as it stands. Switch off some fields '
            'on this screen to make it smaller, or capture a shorter session.';
      case SubmitFailureKind.unsupportedMediaType:
        return 'The server refused the upload format. Export a copy as a file '
            'instead.';
      case SubmitFailureKind.rateLimited:
        final wait = failure.retryAfter;
        final waitText = wait == null
            ? ''
            : ' Try again in about ${_humanWait(wait)}.';
        return 'Too many contributions from this connection right now.'
            '$waitText You can also export a copy as a file instead.';
      case SubmitFailureKind.server:
        return savedForRetry
            ? 'The server had a problem receiving this contribution. This '
                'capture is saved on this phone, so you can send it again from '
                'Home. You can also export a copy as a file.'
            : 'The server had a problem receiving this contribution. Please '
                'try again later, or export a copy as a file.';
      case SubmitFailureKind.unexpected:
        final code = failure.statusCode;
        return code == null
            ? 'Something went wrong sending this contribution. Export a copy '
                'as a file instead.'
            : 'Something went wrong (HTTP $code). Export a copy as a file '
                'instead.';
    }
  }

  /// A wait duration in whole minutes (rounded up), or seconds when under a
  /// minute, so "about 1 minute" never reads as "about 0 minutes".
  static String _humanWait(Duration d) {
    if (d.inSeconds < 60) return '${d.inSeconds} seconds';
    final minutes = (d.inSeconds / 60).ceil();
    return minutes == 1 ? '1 minute' : '$minutes minutes';
  }

  // Export ----------------------------------------------------------------
  static const String exportSuccessTitle = 'File ready to share';
  static const String exportSuccessBody =
      'The contribution was saved and sent to your share sheet. You can send '
      'it later from wherever you saved it.';
  static const String exportFailed =
      'Could not write the file. Please try again.';
}

/// Copy for a capture kept on the phone after a retryable failure.
///
/// The card lives on Home because that is the screen the app opens on, so it is
/// the first thing a donor sees when they come back to finish the contribution.
/// There is exactly one pending submission; a newer failure replaces it and the
/// review screen says so.
abstract final class PendingStrings {
  static const String cardTitle = '1 capture waiting to be sent';
  static const String cardBody =
      'It is saved on this phone and has not reached the server. Retry when you '
      'are ready, or discard it.';
  static const String retry = 'Retry';
  static const String discard = 'Discard';
  static const String discarded = 'Saved capture discarded.';

  /// The code was entered for this capture but secure storage could not read it
  /// back. Submitting anonymously would quietly drop the link (and its points),
  /// so the retry is refused and the payload is kept.
  static const String codeUnreadable =
      'The Contributor code for this capture could not be read, so it was not '
      'sent. The capture is still saved on this phone.';

  static const String retrySucceeded = 'Contribution sent.';
  static const String retryFailed =
      'Still could not send. The capture is still saved on this phone.';

  /// A saved capture exists, but consent has since been withdrawn. Sending it
  /// now would override that decision, so the retry is refused.
  static const String consentWithdrawn =
      'Contributing is turned off, so this saved capture was not sent. Turn it '
      'on to retry, or discard it.';
}
