# Neato Botvac Connected / D3–D7

> **Status**: Spec Available (untested by this project)
> **Protocol**: Serial text console (UART 115200 8N1 / USB) via a wired ESP32 bridge; stock HTTPS on TCP 4443 (info only)
> **Manufacturer**: Neato Robotics (Vorwerk)
> **Manufacturer Status**: Shutdown — company closed 2023, cloud switched off Q4 2025

## Overview

Neato's laser-navigating robot vacuums: the 2015 Botvac Connected and the
D3 / D3 Pro, D4, D5, D6 and D7. Vorwerk announced on 2025-10-06 that all Neato
cloud services would end in Q4 2025, and by December 2025 the app showed a
shutdown notice. Without it the robots still clean from the Start button
(press once for a house clean, twice for a spot clean) and still dock, but
schedules, maps, no-go lines and remote control are gone.

The way back is the robot's own **serial text console**, the command
interface Neato documented in its programmer's manual for the XV and Botvac
lines. It is not on Wi-Fi. You reach it with a wire: either an **ESP32 bridge
soldered or plugged onto the debug header** (permanent, makes the robot
network-controllable) or a **USB cable** from a laptop to the port under the
dust bin (micro-USB on D3–D7; good for diagnostics). Two open-source bridges do this today:

- **OpenNeato** (MIT, D3–D7): local web UI at `neato.local`, manual drive
  with a live LIDAR view, a 7-day scheduler and cleaning history.
- **vacuula fang** (MIT, Botvac Connected and D3–D7; formerly "Brainslug",
  forked as Quiwy/neato-connected): ESPHome firmware, optionally with Home
  Assistant.

A separate community project, **Vacuula**
([github.com/vacuula/vacuula](https://github.com/vacuula/vacuula), AGPL-3.0),
re-implements the Neato cloud as a self-hosted server for D3–D10. It is a
different route — the robot keeps talking a cloud protocol, just to your own
server — and this page links to it without documenting it.

**Not covered:** the D8, D9, D10 and D800. They use a different board whose
debug console is password-locked, so neither bridge works on them.

## Hardware

| Property | Value |
|----------|-------|
| Models | Botvac Connected (905-0249, 905-0317), D3 / D3 Pro, D4, D5, D6, D7 Connected |
| Firmware | Botvac Connected 2.2.x; D3–D7 4.x, last stock release 4.5.3 build 189 (4.6.0 also reported) |
| Radio | Wi-Fi 2.4 GHz only on D3/D5; 2.4 and 5 GHz on D7 (5 GHz channels 36, 40, 44, 48). The D4 guide specifies channels 1–11 |
| Control console | ASCII text over UART, 115200 baud, 8N1, 3.3 V supply on the header |
| Console connectors | 4-pin JST-XH debug header on the main board, behind the bumper (D3–D7); solder pads on the right side (Botvac Connected); USB port under the dust bin (micro-USB on D3–D7) |
| Category | `robot` |
| Companion app | Neato (`com.neatorobotics.android`) — no longer works |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes: a wire to the console |
| Method | `wired` (ESP32 bridge on the debug header; or USB cable) |
| Setup AP / advertised name | Robot's own setup AP was for the dead app; not used |
| Passphrase protection | unknown (stock app provisioning; not documented) |
| Confidence | medium (two independent public bridges; not run by this project) |

**Fitting a bridge.** Take the battery out first. Remove the bumper to
reach the 4-pin JST-XH header (front-left of the main board on D3–D7). Wire
robot TX to ESP32 RX, robot RX to ESP32 TX, 3.3 V to 3.3 V and ground to
ground. A ready-made JST-XH-to-DuPont lead is better than bending the header
pins. Neither project publishes the header's pin order, so check which pair
carries TX/RX before you fix the wiring in place. Then flash OpenNeato or
fang, put the ESP32 on your Wi-Fi through the bridge's own provisioning, and
refit the battery.

**Checking firmware over USB.** Lift out the dust bin, connect a USB cable,
open the serial device at 115200 (`screen /dev/ttyUSB0 115200`) and type
`GetVersion`. On the last stock D3–D7 release the `Software` row reads
4,5,3,189.

**Power cycle.** What the user guides call a "Reset" is only a power cycle:
it clears a hung state but not settings or Wi-Fi. Take the robot off its base
and hold Start *alone* until every light goes out.

| Model | Hold Start for | Then |
|-------|----------------|------|
| D3, D5 | 10 seconds | Press Start again |
| D4, D7 | 15 seconds | Press Start again |
| Botvac Connected | 15 seconds | It turns itself back on |
| D6 | Not checked (no guide available) | |

**Factory reset: documented for D3 and D5 only.** Hold Start *and* the right
side of the bumper for 10 seconds until the robot turns off, then press Start
again. The INFO LED blinks slowly blue, which means pairing mode. Neato's
guide says this reverts the robot to factory settings and the originally
installed software; it doesn't list what is cleared. Think before doing it:
the app that put the robot back on Wi-Fi is dead, and the firmware may go back
to an older release. This project hasn't tried it.

No equivalent button sequence is established for D4, D6, D7 or the Botvac
Connected. `RestoreDefaults` on the console resets user settings on
the generation the programmer's manual describes, but nothing says what it
clears on 4.x firmware. Neato's own PDF host no longer resolves; its guides
were read from archived copies.

**Rebinding to a new network.** The console doesn't use the robot's Wi-Fi, and
the ESP32 bridge is re-provisioned through its own firmware. Moving the
*robot's* Wi-Fi went through the dead app, and no local route for it is
documented.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Bonding | `none` |
| One client at a time | Yes, host-side: one process on the line, one command in flight |
| Confidence | medium |

Nothing pairs. The console answers any well-formed line. On D3–D7, cleaning
control uses `SetEvent`, which also needs an **SKey**. The SKey isn't issued
by anyone: it's computed from the robot's own MAC address, which the same
console prints in `GetVersion`. So it's an interlock, not a password, and
anyone holding the wire can produce it.

## Protocol Summary

### Framing

- **Request:** the command and its space-separated arguments in ASCII,
  terminated by LF (`0x0a`). A trailing space is tolerated, and command words
  are matched case-insensitively (as reported).
- **Response:** the first line echoes the command (sometimes only its first
  word, e.g. `Clean` for `Clean House`). Then come CRLF-separated lines, mostly
  `Key,Value` CSV after a header row. A single **Ctrl-Z (`0x1a`)** ends the
  response.
- Unsupported commands answer `Unknown Cmd`. There's no checksum and no
  request id, so keep one command in flight. OpenNeato waits 3 s for the
  terminator and leaves 50 ms between commands.
- Keep accumulating across reads until the `0x1a` arrives. Allow at least
  8 KiB, and more for `GetLDSScan`: it is about 5 KB, so one 4096-byte read is
  not a whole response.
- Look values up by row and column label, never by position. Neato's manual
  says rows and columns may be added or reordered between releases.

### Two generations

| | Botvac Connected (gen2, fw 2.2.x) | D3–D7 (gen3, fw 4.x) |
|---|---|---|
| Start house / spot | `Clean House` / `Clean Spot` | `SetEvent event UIMGR_EVENT_SMARTAPP_START_HOUSE_CLEANING SKey <skey>` (and `..._START_SPOT_CLEANING`) |
| Pause / resume / stop | `SetButton start` (stop then `SetButton soft`) | `..._PAUSE_CLEANING`, `..._RESUME_CLEANING`, `..._STOP_CLEANING` |
| Return to base | `SetButton down`, `SetButton soft` (send to start) | `..._SEND_TO_BASE` |
| State | `GetErr`, `GetCharger` | `GetState`, `GetErr`, `GetCharger` |

On D3–D7 the bridges prefer `SetEvent` over the classic `Clean` command. It
moves the robot's own UI state machine the way the app did, and it keeps the
map across pause and resume.

### SKey derivation (D3–D7)

1. Send `GetVersion`. The `Serial Number` row reads
   `Serial Number,<serial>,<mac12>,<suffix>`. Take the 12 characters after
   the serial field exactly as printed; case matters.
2. Run RC4 with the fixed 11-byte key `68 36 43 58 09 09 3a 3c 2a 7b 59` and
   take 12 bytes of keystream (`82 3f af c9 ea 1c 59 25 28 e3 31 69`).
3. XOR each keystream byte with the ASCII code of the matching MAC
   character. Write the results as lower-case hex (24 characters).
4. Append a copy of character 6 (0-based). The SKey is 25 characters.

Example with the documentation MAC `00005e005301`:
`b20f9ff9df7969151dd00158f`. The spec carries more vectors, and
`tests/test_neato_botvac_d_series_spec.py` re-derives them.

### Common commands

| Command | Purpose | Gate |
|---------|---------|------|
| `GetVersion` | Model, serial + MAC, software, LDS, battery | — |
| `GetState` | UI state / robot state (D3–D7) | — |
| `GetErr` / `GetErr Clear` | Error, alert, USB state | — |
| `GetCharger` | `FuelPercent`, `VBattV`, `ChargingActive`, `ExtPwrPresent`, … | — |
| `GetUserSettings` / `SetUserSettings <Name> ON\|OFF` | Eco mode, intense clean, click sounds, bin-full detect, Wi-Fi, … | — |
| `SetNavigationMode Normal\|Gentle\|Deep\|Quick` | Mode for the next house clean | — |
| `PlaySound SoundID 20` | Locate | — |
| `GetLDSScan` | 360 LIDAR rows `angle,distance_mm,intensity,error` | needs LDS spinning |
| `TestMode On` / `Off` | Direct motor control mode | **advanced** (On) |
| `SetMotor LWheelDist <mm> RWheelDist <mm> Speed <mm/s>` | Drive wheels; ±10000 mm, ≤300 mm/s | **advanced** |
| `SetMotor LWheelDisable RWheelDisable` | Immediate wheel stop (0/0 is ignored and the robot coasts) | — |
| `SetEvent … DRIVE_MANUAL_*` | App-style manual drive (D3–D7) | — |
| `SetMotor Brush…` / `Vacuum…` / `SideBrush…` | Run cleaning motors directly | **advanced** |
| `SetSystemMode PowerCycle` / `Shutdown` | Reboot / power off (after `TestMode On`) | — |

Manual drive follows this sequence: `TestMode On`, then optionally
`SetLDSRotation On`, then `SetMotor` moves. Stop with
`LWheelDisable RWheelDisable` and re-enable before the next move. To leave,
stop the wheels, turn the motors off, send `SetLDSRotation Off` and then
`TestMode Off`.

Keep OpenNeato's safeguards when you drive. It stops the wheels when the
controller goes quiet for 5 s, polls the bumpers every 500 ms and treats
wheel load above 60 % for 1 s as a stall. A wheel command has no navigation
or cliff avoidance behind it.

### HTTPS on TCP 4443 (stock firmware) — bounded

| Method | Path | Description |
|--------|------|-------------|
| GET | `/info` | Version information. Works on home Wi-Fi and on the robot's setup AP. Reply format unpublished. |

The TLS stack is old, so a current client needs
`curl -k --ciphers ALL:@SECLEVEL=0 https://<robot-ip>:4443/info`. That is
everything publicly mapped. The dead cloud's robot-message API also ran on
port 4443 (`nucleo.neatocloud.com`), so the robot *might* accept those signed
messages locally. That is an open question, not a documented surface.

## References

- [renjfk/OpenNeato](https://github.com/renjfk/OpenNeato): ESP32 bridge firmware for D3–D7
- [vacuula/fang](https://github.com/vacuula/fang) (and the fork
  [Quiwy/neato-connected](https://github.com/Quiwy/neato-connected)): ESPHome
  bridge, gen2/gen3 configs, debug-port install guides
- [vacuula/vacuula](https://github.com/vacuula/vacuula): community
  replacement server (link only)
- [brannonvann/neato-driver-python](https://github.com/brannonvann/neato-driver-python):
  the classic serial command set
- [RobertSundling/neato-botvac](https://github.com/RobertSundling/neato-botvac):
  archive of the final firmware images
- [Neato Botvac D4 Connected user guide (PDF)](https://images.homedepot-static.com/catalog/pdfImages/22/22cfc06d-a332-45a6-b1e1-a3e417dacaa5.pdf)
- [Vacuum Wars: Neato ending cloud services](https://vacuumwars.com/neato-ending-cloud-services/) (2025-12-29)
