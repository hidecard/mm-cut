# Signing & store packaging

Current state, stated plainly: **no platform build is signed with
a release identity yet.** This page is the prep so signing can be
switched on without code changes, plus what each platform needs.

## Android

Release signing is wired in `android/app/build.gradle.kts` and
activates when credentials are present, in this order:

1. `android/key.properties` (gitignored; copy
   `android/key.properties.example`) with `storeFile`,
   `storePassword`, `keyAlias`, `keyPassword` — local builds.
2. Environment variables `MM_CUT_KEYSTORE_PATH`,
   `MM_CUT_KEYSTORE_PASSWORD`, `MM_CUT_KEY_ALIAS`,
   `MM_CUT_KEY_PASSWORD` — CI.

CI (`.github/workflows/build.yml`, `build-android` job) decodes
the `ANDROID_KEYSTORE_BASE64` repository secret to a temp file
when it exists and passes the other three values from
`ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`,
`ANDROID_KEY_PASSWORD` secrets. When the secret is absent the
job prints a warning and the APK is **debug-signed**: installable
for testing, but not store-ready, and it cannot update an
install signed with a different key.

To create the keystore (once, keep it backed up — losing it
means losing the ability to update the app on Play):

```sh
keytool -genkeypair -v -keystore mm-cut-release.keystore \
  -alias mm-cut -keyalg RSA -keysize 2048 -validity 10000
base64 -w0 mm-cut-release.keystore   # value for the CI secret
```

Never commit the keystore or `key.properties`; `.gitignore`
already covers `*.keystore`, `*.jks`, and `key.properties`.

Play Store also needs an AAB (`flutter build appbundle`) rather
than the APK, a Play developer account, and store listing
assets — none of that is set up yet.

## Windows

The Inno Setup `setup.exe` and portable zip are **unsigned**.
Windows SmartScreen will warn on first run ("Windows protected
your PC" → More info → Run anyway). Removing the warning needs
an Authenticode code-signing certificate (paid, identity
verified) and a `signtool` step in CI after packaging — not
wired up, because there is no certificate yet. Do not claim the
installer is signed until that step exists and a release is
verified with `signtool verify`.

## macOS / iOS

The DMG/zip are **unsigned and not notarized**; first launch
needs right-click → Open. Proper distribution needs an Apple
Developer account ($99/year), a Developer ID certificate,
hardened-runtime signing of the app **and** every bundled
sidecar binary in `sidecars/` (unsigned nested binaries fail
notarization), then `notarytool` submission and stapling in CI.
iOS additionally needs provisioning profiles and App Store
Connect. None of this is set up yet.

## Linux

The DEB/tar.gz are unsigned; that is normal for direct-download
Linux packages. Repository distribution (apt repo with a GPG
signing key, Flatpak/Flathub, Snap) is future work.

## Checklist before claiming "signed"

- [ ] Android keystore created + backed up, CI secrets set,
      release APK verified (`apksigner verify --print-certs`)
- [ ] Windows certificate + `signtool` CI step + verify
- [ ] Apple Developer ID + notarization CI step + verify
      (`spctl -a -vv` on the DMG app)
- [ ] Store listings (Play / App Store) if store release is wanted
