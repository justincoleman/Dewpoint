# Dewpoint

A native iPhone reader for TempPro and ThermoPro Bluetooth hygrometers. Forked from [Matt Birchler’s Meaty](https://github.com/mattbirchler/Meaty) at e89bd5f. This first build replaces cooking sessions with room monitoring. No pairing, account, network service or cloud storage.

## Run on your iPhone

1. Open Dewpoint.xcodeproj in Xcode 26 or later. Select the Dewpoint scheme and a physical iPhone running iOS 26 or later.
2. In Signing & Capabilities choose your development team for both Dewpoint and DewpointWidgets. Register the same App Group on both. If identifiers are taken, change both bundle IDs (keep the .Widgets suffix), both entitlements and Snapshot.group in ProbeKit/Sources/ProbeKit/Climate.swift to match. If your team cannot use App Groups, remove that capability from both targets for an app-only test. Widgets need it to receive readings.
3. Close the manufacturer's app, bring the sensor close, press Run and grant Bluetooth access. Keep Dewpoint open. Tap the sensor name to switch rooms. Rename each sensor after matching its display.
4. Compare humidity and temperature with the LCD over several updates. Under Bluetooth diagnostics, copy the displayed model and hex bytes alongside the LCD values if decoding fails. No packets? Check the Bluetooth permission, batteries and other connected apps.
5. After two minutes check the chart, background the app and add a widget. Verify the timestamp ages while the app is closed. Reopen and confirm the room name and history persist.

## Coverage and limitations

The decoder targets TP350, TP357/S, TP358/S, TP359 and TP393. Captured fixtures cover TP357, TP357S, TP358, TP358S and TP393. TP350 and TP359 use synthetic tests and still need real device checks. No model has been tested end to end in this fork yet. See [Theengs TP350](https://decoder.theengs.io/devices/TP350.html) and [thermopro-ble](https://github.com/Bluetooth-Devices/thermopro-ble). Battery labels are coarse estimates.

Core Bluetooth passes the full manufacturer record. Bytes 1–2 are signed little-endian tenths of °C, byte 3 is percent RH and the low two bits of byte 4 indicate battery state. The app ignores unsupported names, short records, unknown headers and invalid values. Diagnostics only show TP3 advertisements with manufacturer data.

Dewpoint records nearby supported sensors while open, saving roughly one sample per minute per peripheral. The chart covers up to 24 hours. Points leave gaps visible. A saved room remains on the phone when out of range. Widgets display a timestamped snapshot of the selected room. iOS controls refresh timing. There is no sensor history download, unattended logging, alarm, remote access or Live Activity in this build.

## Checks

Run `swift test --package-path ProbeKit` to test the portable decoder and storage logic. To check iOS compilation on a Mac with Xcode selected, run:

```sh
xcodebuild -project Dewpoint.xcodeproj -scheme Dewpoint -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

## Publish the local fork

The original repository is the upstream remote. From the extracted repository with GitHub CLI authenticated, run `bash publish-fork.sh`. This creates a **public** Dewpoint fork in your personal GitHub account and pushes the current committed main branch. If you already created that fork, the script verifies its parent before pushing. It never force-pushes. If upstream has advanced, merge upstream/main locally and resolve any conflicts before retrying.

MIT license. See LICENSE and THIRD_PARTY_NOTICES.md.
