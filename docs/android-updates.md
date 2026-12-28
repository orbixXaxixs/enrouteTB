# Enroute NBG Android updates

## Incident (27 December 2026)

The NBG workflow previously compiled a Debug APK on a new GitHub-hosted runner, did not provide a persistent keystore, verified only the existence of a valid signature and the package ID, and uploaded the result as an Actions artifact. Independent runner-generated debug keys can differ. The versionCode in the original manifest was derived from project version 3.5.19 (305190), not from the build. The repository has no GitHub Releases; the three historical Actions builds 52049748694, 52075066439 and 52082007487 succeeded, but their precise certificate digests and manifest versions must be extracted from the binaries. The new audit job downloads these artifacts, verifies signatures, and reports their SHA-256 certificate fingerprints and versions. An unavailable artifact is reported as such, not guessed.

The [actual audit of 27 December 2026](https://github.com/orbixXaxixs/enrouteTB/actions/runs/52102997519) confirmed that all three APKs had versionCode 305190 and the same NBG package ID but different certificates:

| Run | SHA-256 signer certificate |
|---|---|
| 52049748694 | `69d0204ebf7fab9bfe60d23b02365c5aac9c5419a613b9ed29ff1afa0a39cd99` |
| 52075066439 | `96ee000d3ddf65480063b9bb00fd5ca5f4282c1c514c0920f7462942cc06afd0` |
| 52082007487 | `2130f60f1fbc3fad24222f5124370ab7f7ecb6fbe0fd9d5ee2615a9ebd83a4ec` |

These are public certificate fingerprints, not signing keys. No compatible upgrade between these historical APKs is possible with these distinct signing identities.

## One-time setup (repository administrator)

### Guided setup for a new identity

If the legacy key is unavailable and the owner explicitly accepts a one-time clean install without preserving old app data, use [setup_android_signing.py](../.github/scripts/setup_android_signing.py) on a trusted local computer with Python 3, GitHub CLI and a JDK. Authenticate as the repository administrator with `gh auth login`, then run `python setup_android_signing.py` (or `python3` on Linux/macOS). It creates an encrypted PKCS12 keystore outside Git, prompts for a private password, checks that signing has not already been configured, pins the public certificate, and uploads four encrypted Actions secrets plus the required variables. It uses the last audited legacy run as the migration baseline. It refuses to generate a replacement for a pinned key. Keep the local encrypted key and password securely backed up; losing both can cause another incompatible migration. Do not copy secret values into the chat or repository. When setup succeeds, start a new build on the `nbg` branch. Wait for a verified APK before removing the old app; install it fresh once, then future builds will update in place. Remove the migration variable after the first successful upload.

### Manual setup / recovery

Do not share a private key, passwords or base64 keystore in a chat, commit, log or artifact.

1. Identify the exact artifact installed on each phone. If possible extract the installed APK using ADB (see below) and compare certificate fingerprints, package and version with the historical audit.
2. Recover the original signing keystore from the machine that signed that APK, if it exists. An APK itself contains the certificate, **not the signing private key**. If the original debug key was generated on an ephemeral runner and lost, it is impossible to sign an in-place update with a new key. Different legacy keys may require different migration paths.
3. Securely back up a persistent signing keystore offline. Reuse the original signing key if available. Otherwise create a new dedicated key locally only after accepting the migration requirement, e.g. `keytool -genkeypair -keystore enroute-niederberg.p12 -storetype PKCS12 -alias niederberg -keyalg RSA -keysize 3072 -validity 10000` and supply passwords interactively. Do not commit the keystore. Use the same key permanently.
4. Under Settings > Secrets and variables > Actions, add repository **secrets** ANDROID_KEYSTORE_BASE64 (base64 of the keystore), ANDROID_KEYSTORE_PASSWORD, ANDROID_KEY_ALIAS, ANDROID_KEY_PASSWORD (for PKCS12 typically the same as the store password).
5. Add repository **variables** ANDROID_SIGNING_CERT_SHA256 (64 hexadecimal digits, no colons; from `keytool -list -v -keystore ... -alias ...`) and ANDROID_UPDATE_BASELINE_RUN_ID (the Actions run ID of the installed legacy APK). For subsequent builds the workflow automatically uses the most recent signed update artifact instead.
6. Only if the old key is provably unavailable, and a backup/migration plan is approved, set ANDROID_SIGNING_MIGRATION to `acknowledged` for the first new-key build; remove this variable after the first successful upload. This bypasses **only** the legacy certificate comparison, not the pinned certificate, package, ABI or version checks. It does not make the resulting APK install over an incompatible old one.
7. Push/dispatch the Android NBG APK workflow on the nbg branch. The signing step fails closed if credentials are missing or if the certificate is inconsistent. Only the verified signed output is uploaded.

All update artifacts use the name Enroute-NBG-Android-arm64-update, containing Enroute-NBG.apk and android-update.json (SHA-256 checksum, signer, package, version, minimum SDK and ABIs). The app remains the existing debug build for development; the signing step replaces its ephemeral signature. It is not a production-hardened release. Preserve the final signed APK and metadata offline; Actions artifacts expire. If the prior update artifact expires, restore an available trusted baseline before continuing; do not silently reset signing identity.

The internal Android package ID, provider authority, saved flight-planning settings key, keystore file/alias and existing Android workflow filenames remain unchanged for compatibility. The visible app name is Enroute NBG. Historical APK artifact names remain readable by the update audit and baseline selection. The new branch is `nbg`.

The CI versionCode is 10000000 + 100 * workflow run number + attempt (1..99). New runs outrank previous runs; rerunning superseded runs is refused. The APK's actual merged version is checked before upload.

## Phone diagnosis and update test

On a PC with Android platform tools and authorized USB debugging:
```sh
adb shell pm path de.akaflieg_freiburg.enroute.niederberg
adb shell dumpsys package de.akaflieg_freiburg.enroute.niederberg
# Pull the base.apk path output by pm path; then:
apksigner verify --print-certs installed.apk
apksigner verify --print-certs Enroute-NBG.apk
aapt dump badging Enroute-NBG.apk
# Only after checking compatibility and saving data:
adb install -r Enroute-NBG.apk
```
INSTALL_FAILED_UPDATE_INCOMPATIBLE indicates wrong signature; INSTALL_FAILED_VERSION_DOWNGRADE indicates an older version; INSTALL_FAILED_NO_MATCHING_ABIS indicates a CPU architecture mismatch. Do not use -d, uninstall, clear data, or force bypasses. Android retains app-private data in a valid in-place installation; app-level migrations still require testing. The manifest disables Android automatic backups, so do not assume Android cloud backup contains flight logs or settings. Export available flight logs, routes, aircraft and settings first; verify exported data and restoration independently. The older build may have debug run-as support; a specialist can use it for an additional private app-data backup. No automatic destructive migration is provided.

On a dedicated arm64 Android 9+ test device, install the previous **compatible** signed APK, create sample aircraft, routes and flight logs, update using `adb install -r` and confirm all are present. Test rejection of wrong-signer and downgrade APKs on the test device. CI performs cryptographic and metadata checks on real APK files, plus unit tests for acceptance/rejection; it does not yet run the full app on a physical Android device.

For an automated on-device smoke test on a **clean disposable test device**:
`bash .github/scripts/android_update_device_test.sh SERIAL previous.apk candidate.apk`.
It verifies cryptographic compatibility, installs the previous debug APK, writes an app-private sentinel, updates without uninstalling, checks the sentinel, then removes only the sentinel. Flight-specific UI/database migration checks remain manual.
