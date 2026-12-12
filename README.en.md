# OnlySwitch Local

[简体中文](README.md) · **English** · [Deutsch](README.de.md)

OnlySwitch Local is a macOS menu-bar utility based on [OnlySwitch](https://github.com/jacklandrin/OnlySwitch). It brings switches, radio, audio controls and system tools together in a customizable interface. The Local edition has its own app identity and data, with independently maintained changes alongside selected upstream features.

[Download Local](https://github.com/hoogrey/OnlySwitch/releases/latest) · [Release history](https://github.com/hoogrey/OnlySwitch/releases) · [Local build guide](doc/local-build.md)

## Local highlights

### Customizable controls

The Only Control page lets you add, remove, arrange and resize modules, and saves your layout. Bring switches, Shortcuts, volume, brightness, media and system status together. This page builds on upstream work; Local also adjusts mixed-size cards, CPU/GPU and multiple-disk displays, window ordering and menu-bar click behavior.

![OnlySwitch Local customizable control panel](doc/images/local/controls.png)

*Captured from Local 3.9.0 with the Chinese interface. The Tailscale address is redacted.*

### Radio and audio

Play and switch favorite stations and adjust volume from the Radio tab in the menu-bar list or Only Control. The app automatically attempts to reconnect after playback is interrupted or ends. An optional glow at the bottom follows the actual audio spectrum. Local coordinates Radio and Apple Music playback sessions and keeps Radio and background-noise enablement separate. Radio requires a network connection.

![OnlySwitch Local Radio page, Chinese interface](doc/images/local/radio.png)

### Tailscale and Dock Preview

- **Tailscale:** invokes the official client in CLI mode when launched from the graphical app. Copy the connected Mac's Tailscale address without toggling the VPN. Install and configure the official Tailscale client first.
- **Dock Preview:** hover over a Dock app to view and select its windows, with an adjustable preview width. Local improves window matching across Spaces and rejects transparent captures. Availability depends on permissions and window state.

### Permissions and startup

The Features & Permissions page reports system-provided Accessibility and Screen Recording status for Screen Test & Clean and Dock Preview, with links to System Settings. It cannot grant access or guarantee that a feature works in every situation. Bluetooth device queries wait for Bluetooth readiness to reduce startup blocking.

Version 3.9.2 fixes software dimming briefly dropping out during Space or full-screen transitions (#240) and restores the × when the pointer returns to the top-left corner during cleaning. On the first launch after an update, Local checks permissions without requesting access. Select the dismissible notice in the panel to review affected features and open System Settings to grant access again.

On macOS 27 or later, menu-bar icon hiding uses the native system mechanism and requests Accessibility permission on the first collapse. This integration relies on a private API and may stop working after a macOS update. If access is denied or the integration is not available, the menu bar remains unchanged. While active, macOS also hides Now Playing and some other system icons; OnlySwitch cannot exempt them individually.

![OnlySwitch Local Features and Permissions page, Chinese interface](doc/images/local/permissions.png)

## More features

Local also includes common upstream features that can be selected and configured in settings:

| Feature | Use |
| --- | --- |
| Switches and automation | Adjust system settings and run Shortcuts, Evolutions and schedules |
| Sound Mixer | Control app volumes; per-app equalizers require macOS 14.4 or later |
| Displays and monitoring | Adjust supported display brightness and view system status |
| Hide Notch | Hide the notch with a black overlay without rewriting the wallpaper; the overlay disappears when the app quits |
| Screenshots & Record | Collect and view captures and recordings, and edit screenshots |
| Browser and tools | Open bookmarks and use tools such as App Uninstaller and Xcode Cleaner |

Some features require macOS permissions, external apps or network services. The Local package does not include Only Widget or features requiring the privileged helper.

## Install and update

Current release: **3.9.2 (Build 336)**. Release packages support **macOS 14 or later** on Apple silicon and Intel.

1. Open the [latest Local release](https://github.com/hoogrey/OnlySwitch/releases/latest) and download the DMG or ZIP from Assets. `SHA256SUMS.txt` is also available there.
2. Drag **Only Switch Local.app** to Applications and launch it. It can coexist with the official app.
3. Click its menu-bar icon, choose switches and tabs in settings, and grant permissions as needed for the features you use.

The app checks this fork's stable releases and can open the release page for manual download and installation. Quit Local before replacing it in Applications. Starting with 3.9.2, releases use a fixed self-signed certificate without Apple notarization. The first upgrade from an older build may require granting permissions again. Subsequent releases use the same signing identity, but macOS decides whether to retain permissions. You do not need to install a certificate.

![OnlySwitch Local About page, Chinese interface](doc/images/local/about.png)

*The About page of the installed Local app, showing its name and build number.*

## Data and migration

Local uses its own `local.OnlySwitch` bundle identifier, `onlyswitch-local` URL scheme, settings, Keychain services and app data. Its database is `~/Library/Application Support/OnlySwitchLocal/onlyswitch.sqlite`. Data from the official app is not migrated automatically.

To transfer supported settings, export them from **Settings → General → Backup** in the official app and import them in Local. Features with their own backup commands can be migrated separately. External accounts require a new sign-in. See the [local build and migration guide](doc/local-build.md).

## Build from source

On an Apple silicon Mac, install the Xcode version required by the project and Python 3.9 or later, then run from the repository root:

```sh
Scripts/build-local-onlyswitch.sh --ad-hoc
```

This produces an ad-hoc development copy at `build/local/Only Switch Local.app`. Maintainers omit `--ad-hoc` to sign with the pinned release identity. See the [build guide](doc/local-build.md).

## Project and license

This repository's `main` branch maintains OnlySwitch Local and incorporates upstream changes as needed. Thanks to [jacklandrin's OnlySwitch](https://github.com/jacklandrin/OnlySwitch) and its contributors. The project is distributed under the [MIT License](LICENSE), which retains the original copyright notice.
