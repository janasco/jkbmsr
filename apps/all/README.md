# JK BMS R (`com.jkbmsr.app`)

The unified Android app. One install, one launcher icon, three modes:

| Mode | Source (absorbed from) | Purpose |
|---|---|---|
| Remote | `apps/pro` | Cloud monitoring, gateways, alerts, history, Cloud Service billing |
| Bluetooth | `apps/ble` | Direct local BLE connection to a JK-BMS |
| Contributor | `apps/contributor` | Anonymous, opt-in capture donation |

The app opens on `ModeChooserScreen` (`lib/shell/mode_chooser.dart`) with the
three existing app seals (cloud, Bluetooth rune, heart). Android back from a
mode returns to the chooser. Each mode keeps its own theme, navigator and
initialization; heavy services (Firebase, Play Billing, ads, consent store)
start only after that mode is opened.

## Layout

- `lib/main.dart` — outer `MaterialApp` with the chooser.
- `lib/shell/` — mode chooser.
- `lib/modes/remote/` — former `apps/pro/lib`, package imports rewritten.
- `lib/modes/bluetooth/` — former `apps/ble/lib`.
- `lib/modes/contributor/` — former `apps/contributor/lib`.
- `assets/remote`, `assets/bluetooth`, `assets/contributor` — each app's assets
  under a prefix; `assets/shell` holds the mode icons and the plain JK Cell
  launcher icon (no app seal).
- `test/modes/*` — the three original suites (879 tests); `test/shell_mode_chooser_test.dart`
  covers the chooser. The full suite is 880 tests.
- Android: `applicationId`/`namespace` `com.jkbmsr.app`, label `JK BMS R`.
  `MainActivity` extends `FlutterFragmentActivity` and hosts the Remote
  `jkbmsr/security` channel, the alert notification channel, and Bluetooth's
  `com.jkbmsr.ble/self_update` channel. `REQUEST_INSTALL_PACKAGES` is not
  declared (Play-distributed app); Play updates use the in-app update flow.

## Before a Play upload

Owner/console steps that cannot be done from this host:

1. Create the Play Console app for `com.jkbmsr.app` (name `JK BMS R`), grant the
   Play service account access, and create the five subscription products with
   the same IDs/base plans as the old Pro app (`cloud_basic`, `cloud_lite`,
   `cloud_entry`, `cloud_standard`, `cloud_fast`; monthly + annual base plans,
   Basic annual only).
2. Firebase project `jkbmsr` → add Android app `com.jkbmsr.app` with the upload
   key SHA-1 (`BE:C6:1C:91:9E:A3:AF:39:73:6C:98:4A:6A:05:4A:50:71:10:48:44`)
   and put the downloaded `google-services.json` at
   `apps/all/android/app/google-services.json` (gitignored). That also creates
   the Android OAuth client for Google Sign-In; the app already sends the web
   server client ID.
3. AdMob: create/register an AdMob app and banner unit for `com.jkbmsr.app`,
   replace the manifest `com.google.android.gms.ads.APPLICATION_ID` value and
   pass `--dart-define=ADMOB_APP_ID=… --dart-define=ADMOB_BANNER_AD_UNIT_ID=…
   --dart-define=ADS_ENABLED=true` at build time (see `lib/modes/bluetooth/services/ads_config.dart`).
   Without those defines ads are intentionally disabled in this build.
4. After the first Play upload, add the Play App Signing SHA-1 to Firebase as
   well; then upload the AAB (see `scripts/publish-release.sh` once created).

Upload key for this app: `jkbmsr-private/secrets/android-upload/app-upload-key-2026.jks`
(credentials in `APP_UPLOAD_KEYSTORE_CREDENTIALS.md`), referenced by the
gitignored `apps/all/android/key.properties`.

## Build

```bash
cd apps/all
flutter pub get
flutter analyze
flutter test
flutter build appbundle --release
```

The current build is `1.0.0+1` and is signed with the new app upload key when
`android/key.properties` is present. Until `google-services.json` is in place
Firebase initializes as unavailable (push disabled), and the other two modes
do not touch Firebase at all.
