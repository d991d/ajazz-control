<div align="center">

<img src="Resources/AppIcon.png" width="128" alt="Ajazz Control">

# Ajazz Control

**Configure the AJAZZ AK980 V2 from macOS — lighting, screen, keys, clock,
and live sports scores on the keyboard's TFT panel.**

[**Download the app →**](https://github.com/d991d/ajazz-control/releases/latest)

by [**d991d**](https://github.com/d991d)

</div>

---

AJAZZ ships configuration software for Windows only. This is the macOS
equivalent, written from scratch by reverse-engineering the USB protocol.

## No driver required

That is worth stating plainly, because it is the thing everyone gets wrong.

The AK980 V2 is built on a Sonix SN32F299 and enumerates under Microdia's USB
vendor id (`0x0C45:0x8009`). Every configuration command — lighting, macros, key
remaps, the clock, the screen — travels over a **vendor-defined HID collection**,
and macOS lets any ordinary userspace process talk to one of those through
IOHIDManager.

No kernel extension. No DriverKit system extension. No entitlement, no disabled
SIP, no `sudo`. The Windows "driver" is a configuration app calling
`HidD_SetFeature` and `WriteFile`; this is the same app in Swift.

## What it does

| | |
|---|---|
| **Lighting** | All 20 effects, colour, brightness, speed, direction, rainbow |
| **Screen** | Any image or GIF on the 240×135 panel |
| **Live sport** | Scores pushed to the panel automatically — F1, Premier League, Champions League, La Liga, Serie A, Bundesliga, Ligue 1, MLS, NFL, NHL, ATP, WTA |
| **Clock** | Set the keyboard's clock and date from the Mac |
| **Keys** | Per-key colours and remapping across the full 97-key layout |
| **Settings** | Win-key lock, Alt+F4 / Alt+Tab lock, Fn behaviour, sleep timeout |

The live-sport panel is the part that does not exist on Windows either. It polls
public scoreboard feeds and repaints the screen only when something actually
changes — a goal, a lap, a different match — because every repaint writes to the
keyboard's flash.

## Install

Download `Ajazz-Control.zip` from the [latest release][latest], unzip it, and
drag **Ajazz Control.app** into `/Applications`.

The app is not notarised by Apple, so the first launch needs one extra step:
**right-click the app → Open → Open**. After that it opens normally.

[latest]: https://github.com/d991d/ajazz-control/releases/latest

### Connection

**Use the USB-C cable.** Over Bluetooth or the 2.4 GHz dongle the keyboard
exposes only its typing interface — the vendor collection that carries every
configuration command is not there, so nothing can reach it. This is a firmware
decision, not a limitation of this app.

## Build it yourself

Requires macOS 13 or later and the Xcode command line tools
(`xcode-select --install`).

```bash
git clone https://github.com/d991d/ajazz-control.git
cd ajazz-control
./Tools/build-app.sh
open ~/Applications/"Ajazz Control.app"
```

## The command-line tool

`ajazzctl` ships inside the app bundle and exposes everything the GUI does, plus
the probes used to work the protocol out in the first place.

```bash
AJAZZ=/Applications/"Ajazz Control.app"/Contents/MacOS/ajazzctl

"$AJAZZ" probe                       # what the keyboard exposes
"$AJAZZ" time                        # sync the clock
"$AJAZZ" rgb --mode spectrum         # lighting
"$AJAZZ" screen picture.gif          # put an image on the panel
"$AJAZZ" sports --preview            # render a scoreboard card to a PNG
```

## What was learned about the protocol

Documented in full in [docs/PROTOCOL.md](docs/PROTOCOL.md). The findings that no
other public source has:

- **Data packets carry no `0x04` magic.** Only control frames do. Sending the
  magic on a data packet gets it rejected.
- **The lighting mode table is off by one** from the Windows UI. The UI lists
  "LED Off" last; on the wire it is `0x00`.
- **The frame trailer is `AA 55`**, in that order.
- **The `04 72` screen config needs `0x03` at payload\[2\]**, a format selector
  the vendor app always sets and never explains.
- **Every pixel chunk must be acknowledged** before the next is sent. Blind
  transfers garble the panel.
- **On macOS the transport has to be split**: output reports die on the `0xFF13`
  collection but work on `0xFF68`. Control frames go to `0xFF13` as feature
  reports, 4 KiB pixel blocks to `0xFF68` as output reports. This split is what
  makes the screen work at all — every single-collection approach fails.
- **Feature read-back byte 3 is a status oracle**: `0x01` accepted, `0xFF`
  rejected. Nearly the whole protocol was mapped by sending candidate packets
  and reading that byte.

## Layout

```
Sources/AjazzKit      IOKit transport and pure, testable packet builders
Sources/SportsKit     Scoreboard feeds and the 240x135 renderer
Sources/AjazzControl  The SwiftUI app
Sources/ajazzctl      Command-line tool and protocol probes
Tools/                Shell probes used during reverse engineering
docs/                 Protocol notes, capture method, download page
```

## Author

Written by **[d991d](https://github.com/d991d)** — protocol reverse engineering,
`AjazzKit`, `SportsKit`, the app and the command-line tool.

- GitHub: <https://github.com/d991d>
- This project: <https://github.com/d991d/ajazz-control>

Issues and pull requests are welcome, particularly hardware confirmations from
other AK980 variants — the protocol notes mark which commands are verified and
which are decoded but untested.

## Licence

MIT — see [LICENSE](LICENSE). Scoreboard data comes from ESPN's public endpoints
and the [jolpi.ca](https://api.jolpi.ca) Ergast mirror; neither needs an API key,
and neither is affiliated with this project.

Not affiliated with AJAZZ. Nothing here is officially supported. It talks to your
keyboard's flash, which is a thing you should know before running it.
