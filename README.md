# Dewpoint 0.2

A native iPhone reader for TempPro and ThermoPro Bluetooth hygrometers. Forked from [Matt Birchler’s Meaty](https://github.com/mattbirchler/Meaty) at e89bd5f. This fork replaces cooking sessions with room monitoring. No pairing, account, network service or cloud storage.

## Run on your iPhone

1. Open Dewpoint.xcodeproj in Xcode 27.1 or later. Select the Dewpoint scheme and a physical iPhone running iOS 26 or later.
2. In Signing & Capabilities choose your development team for both Dewpoint and DewpointWidgets. Register the same App Group on both. If identifiers are taken, change both bundle IDs (keep the .Widgets suffix), both entitlements and Snapshot.group in ProbeKit/Sources/ProbeKit/Climate.swift to match. If your team cannot use App Groups, remove that capability from both targets for an app-only test. Widgets need it to receive readings.
3. Close the manufacturer's app, bring the sensor close, press Run and grant Bluetooth access. Keep Dewpoint open. Use the Rooms button to switch between sensors. In Settings, rename each sensor after matching its display.
4. Compare humidity and temperature with the LCD over several updates. Under Settings > Bluetooth diagnostics, copy the displayed model and hex bytes alongside the LCD values if decoding fails. No packets? Check the Bluetooth permission, batteries and other connected apps.
5. After two minutes check the chart, background the app and add a widget. Verify the timestamp ages while the app is closed. Reopen and confirm the room name and history persist.

## Coverage and limitations

The decoder targets TP350/S, TP357/S, TP358/S, TP359 and TP393. Captured fixtures cover TP357, TP357S, TP358, TP358S and TP393. TP350 and TP359 use synthetic tests. Live readings work on a real TP350S; the other models have not been tested on hardware in this fork. See [Theengs TP350](https://decoder.theengs.io/devices/TP350.html) and [thermopro-ble](https://github.com/Bluetooth-Devices/thermopro-ble). Battery labels are coarse estimates.

Core Bluetooth passes the full manufacturer record. Bytes 1–2 are signed little-endian tenths of °C, byte 3 is percent RH and the low two bits of byte 4 indicate battery state. The app ignores unsupported names, short records, unknown headers and invalid values. Diagnostics only show TP3 advertisements with manufacturer data.

Dewpoint records nearby supported sensors while open, saving roughly one sample per minute per peripheral. Minute readings are kept for 24 hours. Each hour's low, high and average is kept permanently, in one small file per room, for the 7-day, 30-day and 1-year charts. Lines break where readings are missing. The dial labels a room dry below 30%, comfortable from 30% and damp from 60%, in line with the EPA's advice to stay below 60%. A saved room remains on the phone when out of range. Widgets display a timestamped snapshot of the selected room. iOS controls refresh timing. There is no background logging, alarm, remote access or Live Activity in this build.

## Insights, alerts and backups

Insights turns the hourly history into a damp summary, a mold guide, a comparison with last week and a typical day. Each says so when there is too little history. The mold guide reports the longest stretch above 60% and applies the EPA's 24 to 48 hour advice for drying damp materials to it. It is a guide, not a measurement.

Alerts for damp, dry, cold and sudden changes appear on the dashboard when Dewpoint opens, including for hours filled in from the sensor. They are not sent as notifications.

Outdoor weather is off until you search for a town. It uses WeatherKit, which has to be on for your own App ID under both App Capabilities and App Services on developer.apple.com, and sends the town's position rounded to a tenth of a degree. It compares dew points to say whether airing out would dry the room.

Backup and export saves everything as one JSON file, or the hourly history as CSV. Restoring a backup adds what is missing. iOS gives a sensor a different identifier on each phone, so a backup restored on another phone keeps its history but may list the same sensor again as a new room. Removing a sensor deletes its history and ignores its broadcasts until you allow it again.

## Battery reminders

Sensors broadcast three battery levels: good, medium (about half) and low. Dewpoint warns from medium, once five readings in a row agree, in the app and on the widget. It has not yet been seen on a TP350S whose battery was actually low. Reminders are set per sensor in Settings. iOS delivers them while Dewpoint is closed, but Dewpoint only hears the sensor while it is open nearby. So a reminder also arrives when a sensor has not been heard for one, three or seven days, whether its battery died or Dewpoint just was not opened.

## Download stored history (experimental)

Similar models use different protocols even when their live broadcasts match. This build implements two. On a TP350S, live readings work and Classic returns only live readings, as documented for the TP357S. S-series downloads work on the same TP350S, checked with about an hour of history. A full 24 hours has not been checked yet.

1. Keep the official app closed. Select your own sensor by name and identifier, check the LCD against the live reading, and keep the phone awake near the sensor.
2. Under Settings > Sensor history, Dewpoint picks S-series for models ending in S and Classic for others. Tap Download stored history and confirm. S-series sets the sensor's clock to local time, then requests up to 28,800 one-minute records, or 20 days. That is the most a TP357S answers; how much a TP350S stores is not known yet. If a sensor ignores the long request, Dewpoint asks for 1,440. Readings older than a day go into the hourly history. Responses must pass framing, length and checksum checks. Cancel or discard cannot undo a clock update. Classic sends the daily query without a clock command. It expects 288 numbered packets of five readings each. A partial response will time out after 45 seconds.
3. If a download fails, expand Transfer diagnostics and save the trace before trying the other protocol.
4. Check the preview dates and newest values. Choose Fill gaps to save or discard to leave local history alone. Timestamps assume one sample per minute relative to request time. The newest sample on some firmware may be offset. Existing readings win within each UTC minute. The app keeps minute readings for 24 hours and retains the live reading separately.
5. On S models, turn on Fill gaps automatically to skip these steps. It is off by default, because Dewpoint lists any nearby sensor and filling sets a sensor's clock. When Dewpoint opens and hears that sensor after a break of ten minutes or more, it downloads what was recorded since the last fill and adds the missing minutes. Readings that do not match the live ones are held for review instead. A failed attempt is not repeated until Dewpoint is opened again, at least ten minutes later.
6. Repeat immediately to verify duplicate handling, then reopen the app to check persistence. If neither option works, share the model, LCD reading and diagnostics for each attempt. Traces include the device name, service UUIDs and a limited sample of sensor bytes. No trace is sent automatically.

Protocol references include [tpy357 1.2](https://pypi.org/project/tpy357/1.2.0/), [tp357](https://github.com/pasky/tp357) and [pytp357s](https://github.com/giovannipizzi/pytp357s/blob/main/PROTOCOL.md). Classic treats a temperature word of FFFF as a missing slot, which can omit a real −0.1°C reading. The S-series implementation uses the Monday-based weekday and nine-byte offset command described by the tested tp357 client.

## Checks

Run `swift test --package-path ProbeKit` to test the portable decoder and storage logic. To check iOS compilation on a Mac with Xcode selected, run:

```sh
xcodebuild -project Dewpoint.xcodeproj -scheme Dewpoint -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

## Publish the local fork

The original repository is the upstream remote. From the extracted repository with GitHub CLI authenticated, run `bash publish-fork.sh`. This creates a **public** Dewpoint fork in your personal GitHub account and pushes the current committed main branch. If you already created that fork, the script verifies its parent before pushing. It never force-pushes. If upstream has advanced, merge upstream/main locally and resolve any conflicts before retrying.

MIT license. See LICENSE and THIRD_PARTY_NOTICES.md.

## iPhone Duo · build 3

Build with the **iOS 27.1 SDK or newer** for edge-to-edge resizing on both displays. The minimum deployment target remains iOS 26. The dashboard measures the window on every resize. In wide windows with room for two text-scaled columns, the dial and the charts sit side by side and part at the hinge when the phone is partly folded. Tall and narrow windows and accessibility sizes stack everything in one column.

In the iPhone Duo simulator, run the Debug scheme with the launch argument `-DewpointPreview` to show simulated sensor readings without Bluetooth. Change the room and time range, then fold, unfold, rotate and resize in Split View. Check that selections persist and text remains readable at larger sizes. Verify the side status bar and camera do not obstruct controls. Test Bluetooth separately on real hardware.

To check the SDK and capture a native screenshot with one Duo simulator booted:

```sh
xcrun --sdk iphoneos --show-sdk-version
xcrun simctl io booted screenshot Dewpoint-Duo.png
```

See [Apple’s iPhone Duo preparation guide](https://developer.apple.com/iphone-duo/prepare/).
