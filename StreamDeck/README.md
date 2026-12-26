# OnlySwitch Local for Stream Deck

Add **Keep Awake**, **Dark Mode**, and **Hide Desktop Icons** to a Stream Deck keypad on the Mac running OnlySwitch Local. The keys show the current state, including changes made from the OnlySwitch Local menu bar or macOS.

## Install and use

Requires macOS 14 or later, OnlySwitch Local with Stream Deck support, and Elgato Stream Deck 7.1 or later.

1. Download `local.onlyswitch.streamdeck.streamDeckPlugin` from the assets of the [latest OnlySwitch Local release](https://github.com/hoogrey/OnlySwitch/releases/latest). Double-click it and confirm installation in Stream Deck. To create the installer from source instead, follow the build steps below.
2. Open OnlySwitch Local and leave it running on the same Mac and user account as Stream Deck.
3. Drag **OnlySwitch Local → Toggle Switch** to a key. Click that key in the Stream Deck app and choose a switch from the dropdown. Repeat for each key you want to configure.
4. Press the key to toggle the switch. Any other visible keys assigned to that switch update from the same reply.

| Key icon | Meaning |
| --- | --- |
| Green switch with knob on the right | On |
| Gray switch with knob on the left | Off |
| Amber question mark | OnlySwitch Local is running but could not determine the switch state |
| Red broken link | Stream Deck could not reach OnlySwitch Local. Open OnlySwitch Local on this Mac |
| Blue plus | Choose a switch for this key |

Visible keys check for updates once a second. A key recovers automatically when OnlySwitch Local reopens. Keep the default key image to see live state.

## Build and package

From the repository root, run these commands with Node.js 24 or later.

```sh
cd StreamDeck
npm install
npm test
npm run pack
```

The Elgato CLI validates the plugin and writes the installer to `StreamDeck/dist/`. When publishing an OnlySwitch Local release, attach `dist/local.onlyswitch.streamdeck.streamDeckPlugin` to the release next to `OnlySwitchLocal-<version>.dmg`. For local development, run `npm run build`, then `npx streamdeck link local.onlyswitch.streamdeck.sdPlugin`. After rebuilding a linked plugin, run `npx streamdeck restart local.onlyswitch.streamdeck`.

## Local connection

The plugin uses newline-delimited JSON over the Unix socket at `~/.onlyswitch-local/streamdeck.sock`. OnlySwitch Local starts the bridge and accepts same-user connections. The plugin opens one connection for each `list`, `status`, or `toggle` request. OnlySwitch Local is the source of truth for the supported controls and their current state.

The supported controls reuse the stable built-in IDs `16` (Keep Awake), `2` (Dark Mode), and `1` (Hide Desktop Icons). See the [OnlySwitch Local built-in switch ID reference](../OpenClaw/skills/onlyswitch-deeplink/references/switch-ids.md).
