# OnlySwitch Local

[简体中文](README.md) · **English** · [Deutsch](README.de.md)

OnlySwitch Local is a macOS menu-bar utility based on [OnlySwitch](https://github.com/jacklandrin/OnlySwitch). It brings switches, radio, audio controls and system tools together in a customizable interface. The Local edition has its own app identity and data, with independently maintained changes alongside selected upstream features.

[Download Local](https://github.com/hoogrey/OnlySwitch/releases/latest) · [Release history](https://github.com/hoogrey/OnlySwitch/releases) · [Local build guide](doc/local-build.md)

## Local highlights

### New in 3.19.0

- **System Monitor** shows per-core CPU load, available GPU statistics and the largest processes by memory in a two-column layout. Expand network details or battery health to view more information, including the latest 60 power samples. Click the combined menu bar indicator to open the monitor. If its tab is hidden, clicking only opens or closes the panel. Closing a panel stops its sampling while visible status modules keep updating.
- **Menu Bar Spacing** is available as a tab, under Settings → Hide Menu Bar Icons, and as an Only Control module. Set the spacing from 0 to 24 points (default 16). OnlySwitch needs Accessibility access to find apps with menu bar icons. The slider works without this access. OnlySwitch asks before restarting selected apps and confirms its own relaunch separately. System icons update at the next login.
- **The second row** stays open after a click and shows supported menus below their icons. On macOS 27, hiding resumes after sleep or screen lock. Hide Notch can turn off the system menu bar background temporarily and restores it when the strip is removed or OnlySwitch quits, provided the app turned it off.

The desktop pet makes fewer player and session log reads. The Dock sound wave runs at 20 fps. This release also fixes Low Power Mode detection on some Macs, a crash when a password prompt is cancelled and a hang on quit after downloading an update.

![System Monitor in 3.19.0 with sample CPU, GPU, memory, disk, battery and network data](doc/images/local/en/monitor.png)

### New in 3.18.0

- **Codex Usage** and the Only Control cards prioritize the weekly limit for Pro, the five-hour limit for Plus and standard Business, and the credit balance for usage-based billing. Only reported limits appear. On subscription plans, the page groups the credit balance and limit resets under “Extra usage”, including reported zeros.
- **Model Providers** lets you select the model shared by Only Agent, Skywalk and Evolution. API keys save to Keychain as you edit them. Check distinguishes rejected keys, exhausted quotas and connection failures. For an OpenAI-compatible service, verify that the address and key belong to the same service.
- **Skywalk Continuous Conversation** is off by default. Choose Codex or Ollama, enable it in settings and tap the talk shortcut to start listening. Tap again to stop. With low echo, such as when using headphones, you can interrupt spoken replies. Anyone nearby may be heard. Confirm a step by clicking or holding the shortcut while speaking.
- **Skywalk app control** supports code editors, coding assistants and web page scrolling. If [Orca](https://github.com/stablyai/orca) is installed, you can also enable Give Tasks to Orca. Review any screen content quoted in the draft. Only clicking Create sends the task to the selected coding agent’s provider.
- **Windows** can show Only Control over a full-screen app. Automatic presentation after a screenshot leaves keyboard focus in the current app. Hide Windows restores apps in their previous order.

![Codex Usage: sample Pro weekly allowance and extra usage](doc/images/local/en/codex-usage.png)

*Sample data: the Pro weekly allowance and zero-valued extra usage.*

### Customizable controls

Controls brings together switches, Shortcuts, volume, brightness, media and system status. Local builds on the upstream editor with improvements to mixed-size cards, CPU/GPU and multi-disk displays, window recall across Spaces and menu-bar clicks.

In 3.10.0, click the layout name at the top right of Controls to switch, create, duplicate, rename or delete layouts. For example, duplicate your everyday layout and add CPU and memory cards to the copy for development. Each layout keeps its own card order, sizes and visibility. The last selection survives a restart, and the final layout cannot be deleted.

Your existing layout becomes the default on upgrade. Export Layout saves the current layout as JSON. Import Layout adds a separate copy and numbers duplicate names. Unavailable modules reappear when available again. Settings backups include all layouts and the current selection. Before sharing a file, check the layout name, Shortcut names and app identifiers.

![OnlySwitch Local customizable control panel](doc/images/local/controls.png)

*Captured from Local 3.10.0 with the Chinese interface. The Tailscale address is redacted.*

### Radio and audio

Play and switch favorite stations and adjust volume from the Radio tab in the menu-bar list or Only Control. The app automatically attempts to reconnect after playback is interrupted or ends. An optional glow at the bottom follows the actual audio spectrum. Local coordinates Radio and Apple Music playback sessions and keeps Radio and background-noise enablement separate. Radio requires a network connection.

Edit a favorite in Settings → Radio to add up to 32 backup URLs, one per line. The player tries them in order when reconnecting fails and waits for the network to return when offline. Existing single-URL favorites and backups still work.

Open **Routes** next to a favorite and choose **Test routes**. The timer starts when the app sends a request and stops when macOS delivers the first byte of the response body to the app. If a server omits the content type, macOS may buffer some data to identify the format. A lower value means a faster response on that attempt. It cannot predict audio bitrate or sustained playback quality. You can cancel at any time.

Tests skip URLs containing embedded usernames or passwords and leave favorites unchanged. Select a route for the current station without resetting the sleep timer. The session keeps the last 30 manual and automatic route changes in memory without storing playback URLs in the history.

![Testing and choosing radio routes, with recent changes](doc/images/local/en/routes.png)

*The new 3.16.0 screenshots show the interface running on a Mac with sample stations, devices, disks, permission states and measurements.*

During playback, the panel shows the active stream, connection status, measured average audio bitrate and audio format. Missing values appear as “Unavailable”. Choose Sleep timer for 1, 5, 15, 30, 45, 60 or 90 minutes. You can see the remaining time or cancel the timer. Switching stations or closing the panel keeps the countdown running. Expiry stops only Radio and leaves Apple Music and background sounds alone.

![OnlySwitch Local Radio page, Chinese interface](doc/images/local/radio.png)

*Idle player in Local 3.9.0. During playback, 3.9.3 also shows the active stream, audio details and sleep timer menu.*

In 3.14.0, **Settings → General → Sound Wave Effect** controls Radio, Apple Music and Spotify. Your previous setting carries over. Radio takes priority while playing. Live analysis of external players requires macOS 14.4 or later and system audio access. Simulated waves appear when audio is unavailable. On macOS 26 or later, Accessibility access also enables a glow behind the Dock during playback. Reduce Transparency hides the Dock effect.

Version 3.14.1 fixes a crash when Only Control reads Apple Music artwork. If the cover is missing or unreadable, the card shows a music note and keeps the track information and playback controls available.

### Skywalk screen assistant

Version 3.15.0 upgrades Screen Guide to Skywalk. On macOS 26 or later, enable **Settings → Skywalk**, choose a model that accepts images and assign a shortcut. Press it or choose **Ask About Screen** from the desktop pet menu to type a question. Hold Control-S by default to speak. Follow-up questions, spoken replies and step-by-step highlighted guidance are supported.

Enable **Operate Apps by Asking** and grant Accessibility access to let Skywalk click, type, scroll, choose menus and draw in apps, or open, switch to and quit apps. Add instructions while a task runs or resume the last task. Every step except scrolling asks for confirmation by default. You can allow ordinary steps to run automatically; recognized risky steps and browser actions still ask. Changing an OnlySwitch switch always asks. Skywalk stops when it recognizes passwords, payments or permission requests, and leaves final actions such as emptying the Trash to you. Press Esc to stop. Models can make mistakes, so watch the task as it runs.

Say “Remember …” and confirm to save a preference. View or delete it in settings. Local keeps plain text memories separately in `~/.onlyswitch-local/memories`, with an option to send a memory only to models on this Mac. Do not store passwords in these files.

Skywalk starts off. Capture requires Screen Recording, and voice requires Microphone access. Speech is recognized on this Mac; recordings are neither saved nor sent to the model. Confirm each provider and host before sending content. Questions, conversation, screenshots and matching memories go to the selected model. App operations also send visible text, window titles and control contents, excluding password fields and browser menu commands. Local does not save screenshots or include activation and destination consent in backups.

### Settings search and battery status

Press ⌘F in Settings, type a search, then choose a result or press Return to open the first match. In 3.16.0, search for Automatically Download Updates, Last Update Check, Open Release Page, backup URLs, backup routes, Test routes, Tailscale devices, Pin, Unpin or Check Connection. Settings opens the relevant tab, scrolls to the control and briefly highlights it. Update options depend on the installed build. Search matches static labels in your interface language and English. Personal data stays out of the index.

On Macs with a built-in battery, System Monitor, menu bar metrics and Only Control can show charge, charging state and the system’s estimated time remaining.

### Battery health (since 3.17.0)

Open System Monitor in the menu bar panel or Only Control. Starting in 3.17.1, click anywhere on the **Battery Health** heading to show or hide the details, including in compact mode. If the card is hidden, enable Battery under Settings → System Monitor → Dashboard.

- **Estimated Maximum Capacity** compares the battery’s reported capacity with its design capacity. The estimate is capped at 100% and may differ from System Settings. The card also shows cycle count, battery temperature and the available power reported by the adapter.
- **Net Battery Power** is positive when charging and negative when discharging. The chart keeps the latest 60 monitor samples in memory. In 3.17.1, pauses and missing readings appear as compressed breaks in the line without filling in samples. The spacing within each segment reflects elapsed time. Total Mac power use cannot be inferred from either the battery or adapter value alone.

Only Macs with a built-in battery show the card. Missing readings appear as Unavailable. Health data stays on this Mac. The standalone menu bar battery indicator does not trigger extra monitoring.

![Compact battery health card and net power history with sample readings](doc/images/local/en/battery-health.png)

### Tailscale and Dock Preview

- **Tailscale** uses the configured official client in CLI mode, including when launched from the graphical app. The connection switch and local IP copy action remain available. In 3.10.0, Settings → Tailscale → Devices lists other devices visible to the active account and their online status. Copy a peer’s Tailscale IP or pin it to the top. Pins stay on this Mac, separate for each account and excluded from settings backups.
- **3.10.1** organizes Tailscale settings into Devices, Accounts and Network Settings. Click a local or peer IP to copy it. Devices refreshes every 10 seconds, with pinned devices first and online devices first within each group. The Tailscale tab in the menu bar and Only Control also lets you view devices, copy IPs, pin devices and check connections. It is visible by default. Hide or reorder it in Settings → Tabs without disconnecting the VPN.
- **Check Connection** probes one device at a time. It aims for one sample per second and waits for each check to finish before starting the next. Tailscale reports whether the device is online. Replies identify the direct or relayed path and any DERP region. Version 3.17.0 extends the per-probe timeout from one to three seconds. Replies of 1,000 ms or more are marked **High latency** and count in full. A timeout applies only to that probe. CLI errors appear separately.
- The last 30 probes count replies and timeouts. The timeout rate divides timeouts by that count, excluding CLI errors. The direct rate uses all replies as its denominator. The graph and current, average, minimum and maximum latencies use valid replies. Jitter averages absolute latency differences between consecutive replies, breaking the sequence at a timeout. **This check cannot measure Moonlight video packet loss.**
- **Stop Test** keeps the results. **Restart check** starts a fresh window. Leaving Devices, switching accounts or disconnecting stops the check. **Copy redacted diagnostics** includes status, statistics and the current relay region. It omits names, accounts, IP addresses and command output.
- **Dock Preview:** hover over a Dock app to view and select its windows, with an adjustable preview width. Local improves window matching across Spaces and rejects transparent captures. Availability depends on permissions and window state.

![Tailscale shows a 2821 ms relay reply and two timeout gaps in sample data](doc/images/local/en/tailscale.png)

### Smart disk ejection

Open **Eject Disk Settings** at the bottom of Settings → Built-In, or search for `DMG`. Turn on **Only eject DMG disk images** to narrow the scope. Excluding one volume protects every volume on its physical disk, including after reconnection. You can remove saved exclusions while the disk is offline. Settings, the menu bar, Only Control and keyboard shortcuts share this policy. Failures such as a busy disk appear per disk. Ejection is never forced.

![A DMG search highlights disk ejection settings and exclusions](doc/images/local/en/disk.png)

### A second row for hidden menu bar icons

On macOS 15 or later, Local 3.13.0 adds **Show hidden icons in a second row** under Settings → Hide Menu Bar Icons. Allow Accessibility, then right-click the divider to hide icons on its left. Left-click the divider to toggle the row. Select an icon to open its menu, press Esc to close the panel, or right-click the main OnlySwitch icon to reveal all icons. Use the pencil to reorder the row without changing the system menu bar.

The row uses app icons by default. **Use original menu bar icons** requires Screen Recording. Reveal and hide the icons once after enabling it. On macOS 27, the row uses snapshots taken before collapse and can include system items such as Sound and Wi-Fi. If the main icon or divider stays missing, OnlySwitch reveals the icons and pauses automatic hiding until you hide them manually.

### Stream Deck

Version 3.15.0 includes a separate Local plugin. Run Local and Stream Deck 7.1 or later on the same Mac and user account. Download `local.onlyswitch.streamdeck.streamDeckPlugin` from the [Local release](https://github.com/hoogrey/OnlySwitch/releases/latest) and double-click to install it. Drag **OnlySwitch Local → Toggle Switch** to a key and select Keep Awake, Dark Mode or Hide Desktop Icons. Keys show the current state and refresh once a second. Local uses its own plugin identity and connection directory, so it can coexist with the official plugin. See the [Stream Deck guide](StreamDeck/README.md).

### Background activity and performance

In 3.12.0, the desktop pet window is created when you first enable the pet. Closing a panel stops its switch list, System Monitor and Sound Mixer refreshes. Menu bar indicators and radio playback continue. Night Shift, Keep Awake and automatic dimming run timers only when needed. Dock Preview checks less often when the pointer rests away from the Dock. A normal Tailscale device refresh uses a single status query for both the connection and the device list.

### Permissions and startup

Settings → Features & Permissions still checks Screen Test & Clean and Dock Preview. It also shows which features are enabled and available on your macOS version. Skywalk (macOS 26+) uses Screen Recording. It needs Accessibility to operate apps and Microphone only for voice input. The second row of hidden menu bar icons (macOS 15+) needs Accessibility. Optional original icon previews also need Screen Recording.

The page reads the access status reported by macOS. Recheck or use the buttons to open the corresponding System Settings pane. The check never requests access. Bluetooth queries wait for Bluetooth to become ready to reduce startup blocking.

Version 3.9.2 fixes software dimming briefly dropping out during Space or full-screen transitions (#240) and restores the × when the pointer returns to the top-left corner during cleaning. On the first launch after an update, Local checks permissions without requesting access. Select the dismissible notice in the panel to review affected features and open System Settings to grant access again.

On macOS 27 or later, menu-bar icon hiding uses the native system mechanism and requests Accessibility permission on the first collapse. This integration relies on a private API and may stop working after a macOS update. If access is denied or the integration is not available, the menu bar remains unchanged. While active, macOS also hides Now Playing and some other system icons; OnlySwitch cannot exempt them individually.

![OnlySwitch Local Features and Permissions page](doc/images/local/en/permissions.png)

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

This source tree builds **3.19.0 (Build 352)**. The download page offers the latest published release. Release packages support **macOS 14 or later** on Apple silicon and Intel.

1. Open the [latest Local release](https://github.com/hoogrey/OnlySwitch/releases/latest) and download the DMG or ZIP from Assets. `SHA256SUMS.txt` is also available there.
2. Drag **Only Switch Local.app** to Applications and launch it. It can coexist with the official app.
3. Click its menu-bar icon, choose switches and tabs in settings, and grant permissions as needed for the features you use.

**Upgrading from 3.10.1 or earlier** requires a one-time manual installation. Download 3.11.0 or later from the release page, quit Local and replace the app.

In signed Local releases from 3.11.0, open **Settings → General → Updates** to check for a stable release, see the last check and version history, or open GitHub for manual downloads. Automatic checks run on launch and hourly while the app is open. Reminders for the same build are at least 24 hours apart. Read the release notes, skip a build or ask for a reminder. Manual checks include skipped builds.

Automatic downloads are off by default. When enabled, Local verifies and caches the ZIP in the background. The app quits, replaces itself and restarts only after you confirm installation. In-app updates require a signed appcast and matching ZIP on the release page. A failed download, invalid signature or cancelled download leaves the installed app in place.

Starting with 3.9.2, releases use a fixed self-signed certificate without Apple notarization. The first upgrade from an older build may require granting permissions again. Subsequent releases use the same signing identity, but macOS decides whether to retain permissions. You do not need to install a certificate.

![OnlySwitch Local About page](doc/images/local/en/about.png)

*About in Local 3.19.0 (Build 352) shows the installed version and the release history available when the screenshot was taken, before publication.*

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
