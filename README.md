# Meaty

An iPhone app for the TempSpike wireless meat thermometer (sold as ThermoPro and TempPro). It reads the temperatures straight from the thermometer over Bluetooth, either from its broadcast or over a connection. There is no account, no cloud and no pairing.

## What it does

- Shows live meat and ambient temperature, plus the probe's battery.
- Sounds an alarm at your target temperature, built to ignore the silent switch.
- Warns you if no reading has come in for 5 minutes.
- Shows the temperature on the Lock Screen and in the Dynamic Island.
- Draws a chart of the cook.
- Has widgets for the Home Screen (small, or medium with the chart) and the Lock Screen.

It can't set the alarm on the booster itself. Nobody seems to have worked out that part of the protocol.

## Run it

You need Xcode 26 or later and an iPhone on iOS 26 or later.

1. Open `Meaty.xcodeproj`.
2. Pick your iPhone as the destination and press Run. Signing uses the same team as Quick Subtitles. To change it, set the team on both targets, `Meaty` and `MeatyWidgets`. The widgets get their data through the App Group `group.birchtree.Meaty`. If your team can't use that name, change it in both files in `Config` that end in `.entitlements`, and in `CookSnapshot.swift`.
3. Take the probe out of the booster, close the TempPro app, and allow Bluetooth.

A thermometer whose name starts with TP96 or TP97, or that advertises the TempSpike service, is picked up by itself. For anything else, open Settings > Nearby Devices, find it by signal strength, and tap Use This Device.

The Simulator has no Bluetooth. In debug builds, Settings > Start Simulated Cook plays a made-up roast that reaches 165 °F in about two minutes.

## How alerts behave

| iPhone | What happens |
| --- | --- |
| App open | Immediate. |
| In another app, or Lock Screen lit | Immediate, as long as the Live Activity is running. |
| Screen dark | Slow. Apple throttles scanning, and a reading can take minutes. |

Two things make up for the dark screen:

- **Keep Screen On While Cooking** is on by default. Leave the app open and alerts are immediate.
- Each reading reschedules a "No reading for 5 minutes" notification. iOS delivers it even if the app has been suspended or closed, so a lost signal doesn't pass silently.

This comes from Apple's [Core Bluetooth overview](https://developer.apple.com/documentation/corebluetooth), which gives apps with a Live Activity foreground scanning privileges from iOS 26, and from an [Apple engineer's answer](https://developer.apple.com/forums/thread/815189) that those privileges end when the screen turns off.

With a dark screen, iOS also reports each device only once per scan. The app starts a new scan after each reading to get the next one. How often that works with this thermometer is unknown until it's tried.

A Live Activity lasts up to 8 hours. For a longer cook, open the app once in a while to start a new one.

## How widgets update

iOS limits how often a widget can refresh, so the widgets run behind the Live Activity. They update about every 30 seconds with the app open, and at most every 5 minutes in the background. Starting or ending a cook, changing the target and reaching it all show right away, as far as iOS allows.

Each widget except the round and inline Lock Screen ones shows the time of its reading. After 15 minutes without a new one, all of them mark it as old. For the live temperature, use the Live Activity.

## Check these first with the real thermometer

1. **Temperatures.** Compare with the TempPro app or a glass of ice water (32 °F).
2. **The TempPro app.** The thermometer stops broadcasting while an app is connected to it, so Meaty joins the connection instead. See whether readings continue after you quit TempPro.
3. **A dropped probe.** Put the probe out of range of the booster. If the booster keeps repeating the last temperature, the app can't tell, and would show an old number as live.
4. **The alarm.** Set the target just above room temperature, start a cook, turn on silent mode, and warm the probe in your hand. Try it with the app open, then from another app, then with the screen dark.
5. **The dark screen.** Start a cook, lock the iPhone for 15 minutes, then look at Settings > Reading Log. It lists each reading and whether it came in the background.

If the thermometer isn't recognized or a number looks wrong, use Copy Details on its Nearby Devices page. That has everything needed to fix the decoder.

## Limits

- Readings come in whole °C, so the display moves in steps of about 2 °F.
- The TempSpike Plus (TP972) has several sensors in the meat. The app shows the one at the tip.
- One probe at a time. On a twin unit, pick which one in Settings.

## Where things are

- `ProbeKit`: the decoder and the alarm rules, with tests. No Apple-only frameworks, apart from the Live Activity's data type. Run `swift test` in this folder.
- `Meaty/Model`: Bluetooth scanning, notifications, the Live Activity and the app's state.
- `Meaty/Views`: the screens.
- `Shared`: the icon's colors and gauge, used by both the app and the widgets.
- `MeatyWidgets`: the widgets, and the Live Activity's Lock Screen and Dynamic Island views.

## Credits

The frame layouts, the battery curve and the captured test frames come from [thermopro-ble](https://github.com/Bluetooth-Devices/thermopro-ble). See `THIRD_PARTY_NOTICES.md`. The app isn't affiliated with ThermoPro or TempPro.

## License

MIT. See `LICENSE`. The parts ported from other projects keep their own MIT notices, in `THIRD_PARTY_NOTICES.md`.
