# Geberit Service (Unofficial)

<p align="center">
  <img src="docs/images/overview.png" alt="Geberit Service (Unofficial): an iPhone talks directly to the toilet over Bluetooth" width="100%">
</p>

<p>
  <a href="https://github.com/thotorp/geberit-service-ios/releases/latest"><img src="https://img.shields.io/github/v/release/thotorp/geberit-service-ios?label=download&color=2ea44f" alt="Download the latest version"></a>
  <img src="https://img.shields.io/badge/iOS-%E2%89%A5%2017-0F172A?logo=apple&logoColor=white" alt="Requires iOS 17 or newer">
  <img src="https://img.shields.io/badge/languages-49-0D7080" alt="49 languages">
  <a href="https://github.com/thotorp/geberit-service-ios/actions/workflows/build.yml"><img src="https://github.com/thotorp/geberit-service-ios/actions/workflows/build.yml/badge.svg" alt="Tests and build"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="License: MIT"></a>
</p>

**[Disclaimer](#disclaimer)** · **[Install](#install)** · **[Screenshots](#screenshots)** · **[Features](#features)** · **[Setup](#setup)** · **[FAQ](#faq)** · **[Error codes](https://github.com/thotorp/homey-geberit-aquaclean/blob/main/docs/ERROR_CODES.md)** · **[Homey app](https://github.com/thotorp/homey-geberit-aquaclean)** · **[Development](#development)**

A free iPhone app for **Geberit AquaClean** shower toilets. It connects to the toilet over
Bluetooth, has a remote control, and shows maintenance, stored faults and statistics. You can also
start descaling, clean the shower arm, set the lid position and change settings. No login, no
server, no tracking.

Developed against a **Mera Comfort**. Other AquaClean models share the same Bluetooth protocol, but
are untested (see [Requirements](#requirements)); reports are welcome. The app is **not** made by,
approved by or connected to Geberit.

## Disclaimer

This is a private, free project. It is not made by, approved by or connected to Geberit, and Geberit
gives no support for it. You use the app at your own risk. Wrong use can damage the toilet, cause
water damage and affect the warranty. I take no responsibility for damage or loss that comes from
using it. Do not open the toilet yourself: there is 230 V inside. Repairs are a job for Geberit
service or a qualified professional.

## Install

Download `GeberitService.ipa` from [the latest release](https://github.com/thotorp/geberit-service-ios/releases/latest)
and follow **[the installation guide](docs/INSTALLATION.md)**. It is free, and you do not need a paid
developer account. The app is not in the App Store.

## Screenshots

Click to enlarge. The pictures show a toilet that does not exist.

<p>
  <a href="docs/screenshots/home.jpg"><img src="docs/screenshots/home.jpg" alt="Remote control, maintenance data and device information" width="200"></a>
  <a href="docs/screenshots/remote.jpg"><img src="docs/screenshots/remote.jpg" alt="Remote control" width="200"></a>
  <a href="docs/screenshots/maintenance.jpg"><img src="docs/screenshots/maintenance.jpg" alt="Maintenance" width="200"></a>
  <a href="docs/screenshots/faults.jpg"><img src="docs/screenshots/faults.jpg" alt="Fault codes with cause and measure" width="200"></a>
</p>

Settings, maintenance step by step, and the other pages:

<p>
  <a href="docs/screenshots/settings.jpg"><img src="docs/screenshots/settings.jpg" alt="Settings" width="200"></a>
  <a href="docs/screenshots/descaling.jpg"><img src="docs/screenshots/descaling.jpg" alt="Descaling step by step" width="200"></a>
  <a href="docs/screenshots/arm.jpg"><img src="docs/screenshots/arm.jpg" alt="Cleaning the shower arm and the dryer arm" width="200"></a>
  <a href="docs/screenshots/lid.jpg"><img src="docs/screenshots/lid.jpg" alt="Lid position" width="200"></a>
  <a href="docs/screenshots/calibrate.jpg"><img src="docs/screenshots/calibrate.jpg" alt="Calibration of the lid" width="200"></a>
  <a href="docs/screenshots/filter.jpg"><img src="docs/screenshots/filter.jpg" alt="Filter change step by step" width="200"></a>
  <a href="docs/screenshots/connect.jpg"><img src="docs/screenshots/connect.jpg" alt="Toilets in range" width="200"></a>
  <a href="docs/screenshots/backup.jpg"><img src="docs/screenshots/backup.jpg" alt="Backup of the settings" width="200"></a>
  <a href="docs/screenshots/log.jpg"><img src="docs/screenshots/log.jpg" alt="Log of faults and descalings, day by day" width="200"></a>
  <a href="docs/screenshots/report.jpg"><img src="docs/screenshots/report.jpg" alt="Service report as a PDF" width="200"></a>
</p>

## Features

- **Demo**: see the whole app with an imagined toilet, from the page Find the toilet. Nothing is sent to
  a real toilet
- **Remote control**: starts the showers and the dryer while somebody is seated, stops them, and
  opens or closes the lid. Oscillation, odour extraction, seat heating, spray and temperatures can
  be changed for the visit in progress, without changing what is stored
- **Maintenance**: descaling, filter change, cleaning or replacing the shower arm and the dryer
  arm, position of the lid and the two arms, lid calibration, demonstration mode and statistics.
  Every page has a drawing, and says what to do while something is going on. What cannot be used yet
  has a padlock. The lid position before and after the last calibration is kept on the phone
- **Troubleshooting**: the faults the toilet has stored, with date, possible cause and measure, and
  a list to share. Common symptoms with things to check. A log of faults and descalings, day by day.
  New faults are marked until you have seen them. If the toilet's clock is wrong, the times can be
  corrected
- **Settings**: showers, dryer, orientation light, odour extraction, lid and seat heating, for the
  basic profile and for each of the user profiles 1 to 4
- **Service report**: device information, maintenance data, statistics and the log in one PDF. A
  short report shows each fault only once and leaves out the log. The serial number is only in it if
  you choose so
- **Backup**: saves these settings in a file on the phone, including user profiles 1 to 4, and
  can put them back. It never touches the serial number, dates or counters
- **Guides**: opens Geberit's own manuals, in the language of the phone where there is one
- **Light or dark**: as the phone, or always one of them
- **49 languages**: the app follows the language of the phone

## Architecture

```
iPhone  ──Bluetooth LE──▶  Geberit AquaClean
```

The app talks directly to the toilet. There is nothing in between, and nothing to set up at home.

Three behaviours worth knowing:

- **One connection at a time.** The toilet accepts one Bluetooth connection, and its own remote is
  dead while the app is connected. The app lets go when you leave it. If you switch
  on **Connect automatically**, it connects to the toilet you used last when you open it again.
- **Verified writes.** Every setting is read back from the toilet after it is changed.
- **Nothing is repeated.** A command is never sent again by itself.

## Requirements

- An iPhone with iOS 17 or newer
- A PC or Mac and a USB cable, to install the app
- A Geberit AquaClean from this list:

| Model | Support |
| --- | --- |
| Mera Comfort | Reading, the service report and the arm position have been tried on a real toilet. The remote control, the rest of the maintenance and changing settings are new and not fully tested |
| Mera Classic, also floor-standing | Not tested |
| Tuma Comfort | Not tested |
| Tuma Classic | Not tested. Has no filter change |
| Sela | Not tested. Has no filter change |
| Alba | Shown in the list, but not supported |

The app only shows what the model has. A model it does not know is only read.

## Setup

### 1. Install the app

Follow **[docs/INSTALLATION.md](docs/INSTALLATION.md)**. It goes through signing in, installing,
trusting the developer and Developer Mode, with help if something does not work.

### 2. Connect to the toilet

1. Switch off a proxy if you have one, and close Geberit Home.
2. Open the app at the toilet, and say yes when it asks for Bluetooth.
3. Tap the toilet in the list. The longer the coloured field, the closer you are.

When you are finished, tap the cross at the top right. The remote control then works again.

### Before you use it

- You use the app at your own risk. Wrong use can damage the toilet and affect the warranty.
- Start descaling, arm cleaning and lid adjustment only when you are standing at the toilet and
  nobody is seated on it.
- Do not open the toilet yourself. There is 230 V inside.

## FAQ

**Does anything go to the cloud?**

Nothing about you or your toilet. The app has no login, no server and no tracking. The pages under
**Guides** are Geberit's own and are opened from the web when you tap them.

**Why does the app stop opening after a week?**

Apple lets an app that is installed with a free Apple Account work for seven days. Install it again
with the same account, and it works for seven new days. See
[After seven days](docs/INSTALLATION.md#after-seven-days).

**The app does not find the toilet. What can I do?**

Something else is probably connected to it. Switch off the proxy, close Geberit Home, and move
closer.

**The remote control does not work. Is something wrong?**

No, not while the app is connected. Tap the cross at the top right, and it works again.

**Can I choose another language?**

Yes, under **Settings > Apps > Geberit Service > Language** on the phone. The translations are made
by computer, and most have not been checked by people who speak the language. Corrections are
welcome: the texts are in `App/Languages`.

**Can I control the toilet from my smart home?**

Not with this app. I also make a Homey app for the same toilets:
[Geberit AquaClean for Homey](https://github.com/thotorp/homey-geberit-aquaclean).

## Documentation

- [Installation](docs/INSTALLATION.md): from download to first use, with troubleshooting.

These are in the Homey project, and are about the same toilets:

- [Error codes](https://github.com/thotorp/homey-geberit-aquaclean/blob/main/docs/ERROR_CODES.md):
  the fault codes the toilet can report, with cause and measure.
- [The remote's menus](https://github.com/thotorp/homey-geberit-aquaclean/blob/main/docs/REMOTE_MENU.md):
  the everyday menus and the service menu behind them.
- [What the toilet exposes over Bluetooth](https://github.com/thotorp/homey-geberit-aquaclean/blob/main/docs/PROTOCOL.md):
  what can be read and changed.
- [Geberit's own manuals](https://github.com/thotorp/homey-geberit-aquaclean#geberits-own-manuals):
  user and maintenance manuals for each model, in every language I have found.

## Credits

The app builds on what these open projects have found out about how the toilet communicates:

- [jens62/geberit-aquaclean](https://github.com/jens62/geberit-aquaclean) (MIT): the channels, the
  frame format, the checksums and the map of what can be asked for.
- [thomas-bingel/geberit-aquaclean](https://github.com/thomas-bingel/geberit-aquaclean): a second
  reference for the same.
- [barloew/geberit-aquaclean-bridge-for-esp](https://github.com/barloew/geberit-aquaclean-bridge-for-esp)
  (MIT): the maintenance commands, the counters and the overview of what each model has.

No code from them is in the app, but the icons of the remote control come from the first one. See
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Development

```bash
swift test --package-path ToiletKit     # unit tests, no toilet needed, also on Linux
node tools/check-texts.js               # every language has every text
xcodegen generate                       # makes the Xcode project, on a Mac
```

- `ToiletKit`: how the toilet talks, without Bluetooth and screens. Everything the app can ask for
  and change is in `Requests.swift` and `Settings.swift`, and tests hold the lists.
- `App`: Bluetooth and the screens. Has to be built on a Mac; GitHub does it on every push.
- `tools/make-expected.js`: makes the expected answers for the tests with the code of the Homey app.
- `tools/screenshots.sh`: takes the pictures in the simulator.

## License

MIT, see [LICENSE](LICENSE). References are listed in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

*This is a community project with no affiliation to Geberit AG. Geberit and AquaClean are
trademarks of Geberit AG, used here only to identify the compatible product. iPhone is a trademark
of Apple Inc.*
