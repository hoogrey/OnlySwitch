# Only Switch Local

On an Apple silicon Mac, use macOS 14 or later, the Xcode version required by the project, and Python 3.9 or later. A paid Apple Developer account and a signing certificate are unnecessary for this local build.

From the repository root, run the following command.

```sh
Scripts/build-local-onlyswitch.sh --ad-hoc
```

The script builds Release and ad-hoc signs a copy at `build/local/Only Switch Local.app`. The original build product stays in `build/DerivedData`. The first build downloads dependencies. The script skips macro validation for the dependencies in this checkout. Run it against a checkout and dependencies you trust.

Move the signed app to Applications with Finder and open **Only Switch Local**. It can be installed alongside the official app. It uses the separate bundle identifier `local.OnlySwitch`, URL scheme `onlyswitch-local`, settings, Keychain services, and app data. The widget and features requiring the privileged helper are unavailable. The app checks the latest stable release of this fork and can open its GitHub release page in your browser. Download and install a new Local build manually, or rebuild it from source. Automatic checks use the Updates preference in Settings.

Its database is `~/Library/Application Support/OnlySwitchLocal/onlyswitch.sqlite`. Official app-group databases are never discovered or moved by the local app. Its language setting, screenshot index, Aphrodite library, and app-owned Keychain services are independent as well. Bluetooth device discovery waits until CoreBluetooth reports that Bluetooth is ready, so the scheduler catalog can initialize without a synchronous paired-device lookup during startup.

For another build, move the previous output aside or pass a new path such as `Scripts/build-local-onlyswitch.sh --ad-hoc 'build/local/rebuilt/Only Switch Local.app'`. Quit the installed local app before replacing it in Finder. macOS may ask you to grant permissions again after an ad-hoc signed rebuild.

To package an existing Release product built from this checkout, run the following command.

```sh
python3 Scripts/package-local-onlyswitch.py --ad-hoc \
  --source build/DerivedData/Build/Products/Release/OnlySwitch.app \
  --output 'build/local/Only Switch Local.app'
```

## Maintainer signing

For a release or a matching maintainer installation, omit `--ad-hoc` from either command above. The default path requires the private key for **OnlySwitch Local Release Signing** in the maintainer’s keychain. The packaging script signs nested components before the app, verifies the bundle and checks the leaf certificate and identifier before writing the output. It fails if the identity is missing. Never publish the ad-hoc build.

The public certificate SHA-256 fingerprint is `D2623BCA9C2717E873F12021A9D32075E8D288DCCDB7A18A31DBBA4FB541AB2B`. Keep the private key out of the repository and release archives. Keep a protected, encrypted backup of the signing identity offline. A replacement certificate changes the app’s identity.

Before packaging the signed app into DMG and ZIP, check both architectures and compare the designated requirement with the previous self-signed release. Verify each extracted copy with `codesign --verify --deep --strict --all-architectures`. The app’s designated requirement from `codesign -d -r- "Only Switch Local.app"` must bind `local.OnlySwitch` to the same leaf certificate across releases.

Starting with 3.9.2 (336), release builds use this self-signed identity. They are not notarized and Gatekeeper may warn or block the first launch. Users do not need to install the certificate. Switching from an older ad-hoc build or a personal development build can require granting access again in System Settings. A stable signature does not guarantee that macOS will retain every permission.

## Migration

To transfer supported preferences, use **Settings > General > Backup > Export Settings** in the original app and **Import Settings** in Only Switch Local. Export and import individual items in features that provide their own backup commands. Sign in again to restore access to external accounts.
