# Only Switch Local

On an Apple silicon Mac, use macOS 14 or later, the Xcode version required by the project, and Python 3.9 or later. A paid Apple Developer account and a signing certificate are unnecessary for this local build.

From the repository root, run the following command.

```sh
Scripts/build-local-onlyswitch.sh --ad-hoc
```

The script builds a universal Release and ad-hoc signs a copy at `build/local/Only Switch Local.app`. The original build product stays in `build/DerivedData`. The first build downloads dependencies. The script skips macro validation for the dependencies in this checkout. Run it against a checkout and dependencies you trust.

Move the signed app to Applications with Finder and open **Only Switch Local**. It can be installed alongside the official app. It uses the separate bundle identifier `local.OnlySwitch`, URL scheme `onlyswitch-local`, settings, Keychain services, and app data. The widget and features requiring the privileged helper are unavailable. Ad-hoc builds do not use the signed in-app updater. Download a new Local build from the GitHub release page and install it manually, or rebuild it from source.

Its database is `~/Library/Application Support/OnlySwitchLocal/onlyswitch.sqlite`. Official app-group databases are never discovered or moved by the local app. Its language setting, screenshot index, Aphrodite library, and app-owned Keychain services are independent as well. Skywalk memories use `~/.onlyswitch-local/memories`, separate from the official app. Voice input requires Microphone access; the Local release signature includes the audio-input entitlement, but access is requested only when you use voice input. Bluetooth device discovery waits until CoreBluetooth reports that Bluetooth is ready, so the scheduler catalog can initialize without a synchronous paired-device lookup during startup.

For another build, move the previous output aside or pass a new path such as `Scripts/build-local-onlyswitch.sh --ad-hoc 'build/local/rebuilt/Only Switch Local.app'`. Quit the installed local app before replacing it in Finder. macOS may ask you to grant permissions again after an ad-hoc signed rebuild.

To package an existing Release product built from this checkout, run the following command.

```sh
python3 Scripts/package-local-onlyswitch.py --ad-hoc \
  --source build/DerivedData/Build/Products/Release/OnlySwitch.app \
  --output 'build/local/Only Switch Local.app'
```

## Build on GitHub Actions and sign on your Mac

Use the **Local unsigned build** workflow on `main` in `hoogrey/OnlySwitch`. It runs only on manual dispatch. Two standard macOS runners run AppFeature, ScreenGuide, AudioVisualizer, Modules and Tailscale tests and build an unsigned universal Release. A third runner uses Node.js 24 to test and package the independent Local Stream Deck plugin with its locked dependencies. Each uses a fresh workspace with Xcode 27.3. The unsigned ZIP, revision and checksum expire after one day. The workflow has read-only repository access and does not need signing secrets.

From a clean checkout of the trusted revision on `main`, use an authenticated GitHub CLI to start the workflow. Copy the run ID from the resulting URL. Wait for all three jobs to pass before packaging on the maintainer Mac.

```sh
gh workflow run local-build.yml --repo hoogrey/OnlySwitch --ref main
gh run watch RUN_ID --repo hoogrey/OnlySwitch --exit-status
Scripts/package-cloud-build.sh RUN_ID /path/to/notes.txt build/cloud/RUN_ID
```

Replace `RUN_ID` with the numeric ID. The output directory must be new. The script checks the workflow, repository, commit, result, app and plugin archive checksums and CPU architectures. It includes the matching `local.onlyswitch.streamdeck.streamDeckPlugin` in the prepared assets and checksum file. It retrieves the official Sparkle 2.10.0 tools separately and checks their pinned checksum. The signing identity and update key stay in the local keychain. Temporary files are removed on exit. Keep the generated DMG, ZIP, Stream Deck plugin, appcast and checksums together. This step neither installs the app nor publishes a release. Keep trial builds separate from published assets and never upload a rebuild under an existing version.

## Maintainer signing

For a release or a matching maintainer installation, omit `--ad-hoc` from either command above. The default path requires the private key for **OnlySwitch Local Release Signing** in the maintainer’s keychain. The packaging script signs nested components before the app, verifies the bundle and checks the leaf certificate and identifier before writing the output. It fails if the identity is missing. Never publish the ad-hoc build.

The public certificate SHA-256 fingerprint is `D2623BCA9C2717E873F12021A9D32075E8D288DCCDB7A18A31DBBA4FB541AB2B`. Keep the private key out of the repository and release archives. Keep a protected, encrypted backup of the signing identity offline. A replacement certificate changes the app’s identity.

Before packaging the signed app into DMG and ZIP, check both architectures and compare the designated requirement with the previous self-signed release. Verify each extracted copy with `codesign --verify --deep --strict --all-architectures`. The app’s designated requirement from `codesign -d -r- "Only Switch Local.app"` must bind `local.OnlySwitch` to the same leaf certificate across releases.

## Preparing update assets

The maintainer-signed Local bundle includes the fixed feed
`https://github.com/hoogrey/OnlySwitch/releases/latest/download/appcast.xml` and the Local Ed25519 public key. Sparkle requires a signed feed and verifies update archives before extraction. Signed-feed failures do not expire. The existing application signing certificate remains separate from the Sparkle update key. Both keys must be retained securely for future releases. The Sparkle key is stored in the login keychain under the account `local.OnlySwitch`. Do not print, export, commit, or upload its private material.

Build a fresh universal Release product, then package it using the maintainer certificate. The wrapper builds both architectures and refuses to overwrite its output.

```sh
Scripts/build-local-onlyswitch.sh 'build/local/Only Switch Local.app'
```

Prepare a UTF-8 release-notes file and run the release preparation script with a new output directory.

```sh
python3 Scripts/prepare-local-release.py \
  --app 'build/local/Only Switch Local.app' \
  --notes 'build/local/release-notes.txt' \
  --output 'build/releases/3.12.0-prepared'
```

The script checks that the bundle has the expected Local identity, pinned certificate, independent Sparkle configuration and both CPU architectures. It checks that the keychain account matches the public key, creates a version-specific ZIP and DMG, verifies their app copies, signs the ZIP and embedded-notes appcast with the Sparkle tools, verifies both signatures, and writes `SHA256SUMS.txt`. It stages work in a temporary directory and refuses an existing output directory. The feed and ZIP names and URLs use the bundle's stable version and build. Pass `--sparkle-bin` if the Sparkle 2.10.0 tools are in a different directory. These commands prepare files locally and do not publish them.

After testing the update and receiving publication authorization, upload the prepared ZIP, DMG, matching Local Stream Deck plugin, `SHA256SUMS.txt`, and `appcast.xml` to the corresponding stable `v<version>` release in `hoogrey/OnlySwitch`. The versioned ZIP URL inside the feed must match its actual asset. The fixed feed URL points to the latest release's appcast, so every new latest stable release must carry the correctly signed appcast. Do not modify the signed appcast or the ZIP after signing. Verify the uploaded downloads and the complete upgrade from a lower Sparkle-enabled Local build. Version 3.10.1 has no Sparkle updater and requires a one-time manual replacement with 3.11.0 or later.

Starting with 3.9.2 (336), release builds use this self-signed identity. They are not notarized and Gatekeeper may warn or block the first launch. Users do not need to install the certificate. Switching from an older ad-hoc build or a personal development build can require granting access again in System Settings. A stable signature does not guarantee that macOS will retain every permission.

## Migration

To transfer supported preferences, use **Settings > General > Backup > Export Settings** in the original app and **Import Settings** in Only Switch Local. Export and import individual items in features that provide their own backup commands. Sign in again to restore access to external accounts.
