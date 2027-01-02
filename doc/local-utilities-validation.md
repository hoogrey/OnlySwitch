# OnlySwitch Local validation

## 3.19.0 coverage

Run the focused menu bar and System Monitor tests from the repository root. These commands do not install the app. They use the macOS 14 deployment target and the existing Xcode scheme. The build directory can be changed to an isolated location.

```sh
xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitch \
  -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/validation-319 -skipMacroValidation \
  -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES \
  -only-testing:MenuBarSpacingTests \
  -only-testing:AppFeatureTests/MenuBarControlMonitoringSuspensionTests \
  -only-testing:AppFeatureTests/MenuBarInterruptionRestoreTests \
  -only-testing:AppFeatureTests/MenuBarSessionMonitorTests \
  -only-testing:AppFeatureTests/CPUCoreTopologyTests \
  -only-testing:AppFeatureTests/CPUCoreUsageSamplerTests \
  -only-testing:AppFeatureTests/SystemMonitorPanelLayoutTests \
  -only-testing:AppFeatureTests/SystemMonitorPanelVisibilityTests \
  -only-testing:AppFeatureTests/OnlyControlMonitorTabSwitchTests \
  -only-testing:AppFeatureTests/DockSoundWaveTests test
```

Run the live second-row timing tests separately, as in the Local build workflow.

```sh
xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitch \
  -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/validation-319 -skipMacroValidation \
  -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES \
  -only-testing:AppFeatureTests/MenuBarSecondRowTests test
```

The spacing tests cover value limits, persistence, permission-independent slider use and confirmation before restarting apps. Monitor tests cover core topology and load, panel layout and stopping or resuming sampling with visibility. Second-row and interruption tests exercise menu-bar behavior; Dock sound-wave tests cover its timing. These are test targets and cases to run, not a record of a particular run.

On a target Mac, also check the combined indicator with the monitor tab visible and hidden, spacing with and without Accessibility access, and the selected-app restart confirmation. Check supported second-row menus, sleep and lock recovery on macOS 27, and restoration of the menu-bar background after Hide Notch. These OS and app interactions cannot be established by injected tests alone.

The 3.19.0 README captures use the production System Monitor view with synthetic readings and the About view with the public release history available before publication.

## 3.18.0 validation

The macOS scheme targets macOS 14. Use Xcode 27.3 from the repository root. The focused tests below use the scheme's package graph and a separate build directory. They do not install the app.

```sh
Scripts/check-thin-targets.sh
python3 -m unittest discover -s Scripts -p 'test_*local*.py'
xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitch \
  -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/validation-318 -skipMacroValidation \
  -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES \
  -only-testing:TailscaleTests -only-testing:RadioBrowserTests \
  -only-testing:AppFeatureTests/MacBatteryReaderTests \
  -only-testing:AppFeatureTests/MacBatteryHealthReaderTests \
  -only-testing:AppFeatureTests/MacSystemMonitorCollectorTests \
  -only-testing:AppFeatureTests/SystemMonitorBatteryCardTests \
  -only-testing:AppFeatureTests/SystemMonitorBatteryHealthPresentationTests \
  -only-testing:ModulesTests/SystemMonitorBatteryTests \
  -only-testing:ModulesTests/SystemMonitorReducerTests \
  -only-testing:AppFeatureTests/SystemMonitorBatteryPresentationTests \
  -only-testing:AppFeatureTests/SystemMonitorPreferencesTests \
  -only-testing:AppFeatureTests/SystemMonitorStatusItemControllerTests \
  -only-testing:AppFeatureTests/EjectDisksTests \
  -only-testing:AppFeatureTests/EjectDiskFeatureTests \
  -only-testing:AppFeatureTests/SettingsSearchTests \
  -only-testing:AppFeatureTests/SettingsSearchViewModelTests \
  -only-testing:AppFeatureTests/PermissionsHealthTests \
  -only-testing:AppFeatureTests/HostedRadioPlaybackTests \
  -only-testing:AppFeatureTests/HostedRadioReconnectTests test
```

To run the full 3.18.0 scheme, including the Codex, Skywalk, provider and window management tests, use the same build directory.

```sh
xcodebuild -project OnlySwitch.xcodeproj -scheme OnlySwitch \
  -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/validation-318 -skipMacroValidation \
  -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES test
```

The Codex tests use synthetic accounts to check quota durations, weekly-only Pro, subscription ordering, extra credits, reset counts and Only Control summaries. At the 3.18.0 release, the README showed actual views rendered with sample usage data; its About image showed build 351 and the public history before release. Microphone behavior, provider authorization and physical devices need separate checks.

## Regression cases

| Area | Checks |
| --- | --- |
| Tailscale | Parse real pong syntax, reject malformed durations and untrusted regions, verify three-second probe timeout gaps, CLI deadline failures, latency at or above 1000 ms and the 30-result limit. Check jitter across adjacent replies, stale generations, address changes, account isolation and the redacted pasteboard payload. |
| Battery | Inject power sources and check charging, discharging, full, unavailable and absent internal batteries. Verify capacity estimates, cycle count, adapter and signed battery power, temperature fallback, local-only collection and compatibility with the existing remote format. Check that clicking the Battery Health heading toggles details once in both layouts. In the 60-sample chart, verify that gaps stay narrow and disconnected, and a missing final reading has no current marker. |
| Settings | Match fixed labels in the current language and English, distinguish available controls by build and OS, repeat a jump on the same page and reject stale highlight completions. Resolve station data only on explicit navigation. |
| Permissions | Inject system versions, enabled features, optional capabilities and authorization states. Verify refresh performs passive checks and a button press is required to open a system pane. |
| Disk ejection | Inject the enumerator, preference store and operation. Cover APFS grouping, root snapshots, duplicate IDs, device-number reuse during a hardware query, changed membership, unreadable exclusions, cancellation and partial failure. |
| Radio | Use an in-process URL protocol for live, empty, error and cancelled responses. Check redirect handling, manual selection, automatic failover, stale helper events, paused and failed sessions, timer expiry and audio-session arbitration. |

## Reading the results

For Tailscale, use a direct reply at 10 ms, a three-second probe timeout and a DERP reply at 30 ms. The timeout rate should be 1/3, direct replies 1/2 and average latency 20 ms. Jitter should be unavailable because the timeout separates the two replies. It becomes the mean absolute difference of adjacent replies as more samples arrive. Only the latest 30 replies and timeouts count. A three-second ping timeout is a sample gap; the five-second outer CLI deadline is a command failure, which stops the run and clears the current reading. Replies at or above 1000 ms remain valid latency samples. A probe timeout cannot establish the video packet loss rate in Moonlight.

The radio test times a request until the first nonempty body callback for a successful HTTP response. A server can leave the connection open. A response with no body must fail. If the server omits its content type, macOS can buffer short chunks for format detection. These measurements cover startup latency only. They do not predict sustained audio quality or bitrate.

## Local observations

For 3.17.1, a separately compiled macOS host collected 60 valid live readings using `MacBatteryReader.live`, with a 20-second pause between two groups of 30. Both charts used the same readings. In the updated chart the gap took up 12 points of the 494-point plot. The Chinese, English and German README battery images are actual interface renders using synthetic sample data. The 3.17.1 About images showed build 350 and the release history recorded before publication.

In 3.17.0, the Chinese, English and German battery and Tailscale screenshots show the compiled views with sample readings. The About screenshots show the new build and the public history as it stood before publication. The battery reader was checked on an Apple silicon Mac while charging. The device sampler was checked with a live peer over DERP, including replies above 1000 ms. The timing tests also cover cancellation, delayed replies and the cleanup of a CLI process that ignores the initial termination signal.

For 3.16.0, the 15 screenshots showed the compiled SwiftUI settings views on macOS in Chinese, English and German. They were captured in an isolated preview bundle, including an offscreen rendering of the German radio panel. The preview supplies sample device, permission, disk and station data. Its test clients cannot eject media or switch the user's VPN. The About page shows the build and the public release history available before publication.

The disk integration check used only dedicated temporary HFS+ and APFS DMGs. With two APFS volumes on one backing image the read-only inventory produced one eligible disk. Excluding a sibling reduced the count to zero. Only the temporary images were detached during cleanup. The eject operation itself was exercised through injected clients.

A loopback HTTP server held a one-byte audio response and an untyped 4 KiB chunk open. Both probes completed before the connection closed. An empty response, a server error, a redirect loop, a stalled request and a stalled body all failed. A single redirect succeeded and cancelling a stalled stream returned cancellation. The test used no saved stations or external streaming services.

The live tests for menu bar timing, audio devices and catalog notifications run separately in the [Local build workflow](../.github/workflows/local-build.yml). The [release guide](local-build.md) covers signing and archive checks.

## Device checks

Hardware and OS behavior still merit checks on target machines. On a portable Mac, verify battery charge, charging and discharging states, estimates when available, menu-bar display and VoiceOver against macOS; on a desktop without an internal battery, verify the battery metric is absent. Injected tests do not establish behavior on physical batteries, UPS devices or every macOS version. With an explicitly chosen test peer, check switching accounts during a probe and compare the displayed path with a real pong. With a disposable test station, check recovery during a network change and verify media keys, Apple Music and background audio. Check the permission links, VoiceOver announcements, reduced motion and the older macOS layouts. Never use a disk containing user data for an ejection trial.
