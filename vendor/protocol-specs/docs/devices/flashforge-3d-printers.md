# FlashForge 3D printers

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: FlashForge
> **Manufacturer Status**: Active

## Overview

FlashForge printers can be controlled on the home network. Newer ones have an HTTP interface on port 8898. Most also take text commands on port 8899.

You can read temperatures and progress, switch the light, start, pause or stop a print, and upload files.

## Hardware

| Property | Value |
|---|---|
| Network | Wi-Fi; some models Ethernet |
| Ports | 8898 HTTP, 8899 text commands, 8080 camera |
| Search | UDP 48899, and multicast 225.0.0.9 on 19000 and 8899 |
| Port | 8898 |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | Yes |
| Method | `device_ui` |
| Passphrase protection | not_applicable |
| Confidence | medium |

Code -2 in an answer means that LAN-only mode is off. In LAN-only mode the cloud app does not work.

1. Join the Wi-Fi on the printer screen, or plug in a cable.
2. Turn on LAN-only mode in the network settings. Some firmware also answers without it.
3. Write down the serial number and the check code.
4. Send check_login. Expect: code 0 in the answer.

**Factory reset**: No reset steps were found.

**New phone or network**: Choose the new network on the screen. Read the check code again if you made a new one.

## Pairing

HTTP needs the serial number and the check code in every request. Port 8899 needs nothing.

## Protocol Summary

| Method | Path | What it does |
|---|---|---|
| POST | `/checkCode` | Check the login |
| POST | `/detail` | Status |
| POST | `/product` | Abilities |
| POST | `/control` | The payload has cmd and args. |
| POST | `/gcodeList` | File list |
| POST | `/gcodeThumb` | fileName in the body. Base64 in the answer. |
| POST | `/printGcode` | Print a file |
| POST | `/uploadGcode` | Form field gcodeFile. The headers serialNumber, checkCode, fileSize, printNow and levelingBeforePrint go with it. |
| GET | `/getThum` | BMP. No login. |

| Request | Path |
|---|---|
| Check the serial number and the code. | `/checkCode` |
| Everything: temperatures, progress, lights, fans and job. | `/detail` |
| Which parts can be controlled. | `/product` |
| List the files that can be printed. | `/gcodeList` |
| Light on. | `/control` |
| Light off. | `/control` |
| Pause the print. | `/control` |
| Continue the print. | `/control` |
| Stop the print. | `/control` |
| Set the bed temperature. Everything else stays. | `/control` |
| Set the main nozzle temperature. Everything else stays. | `/control` |
| Turn all heaters off. | `/control` |
| Set the air filter fans. | `/control` |
| Print a stored file. | `/printGcode` |

| Text command (port 8899) | Use |
|---|---|
| `~M601 S1` | Take control. Send it first |
| `~M602` | Give control back |
| `~M115` | Model, name, firmware and serial number |
| `~M119` | Machine state |
| `~M105` | Temperatures, as T0:now/target B:now/target |
| `~M27` | Print progress |
| `~M114` | Position |
| `~M146 r255 g255 b255 F0` | Light on |
| `~M146 r0 g0 b0 F0` | Light off |
| `~M23 0:/user/NAME` | Choose and start a file (moves and heats) |
| `~M24` | Start or go on (moves and heats) |
| `~M25` | Pause |
| `~M26` | Stop the print |
| `~M28 SIZE 0:/user/NAME` | Start a file upload of SIZE bytes |
| `~M29` | End the upload |
| `~M104 S200` | Set the nozzle temperature (heats) |
| `~M140 S60` | Set the bed temperature (heats) |

See `device-specs/devices/flashforge-3d-printers.yaml` for every field.

## How sure are we?

Well supported:

- The HTTP paths, the login and the command names. The names are also in the vendor app.
- The search answer and the text commands. Two sources agree.

Maybes:

- If `pause` works with an empty job id.
- The scale of the progress value.
- Session and cloud bytes in the search answer. Their writers did not test them.

Still unknown:

- The highest temperatures of each model.
- The filament changer commands of the AD5X and the Creator 5. The community pages have them.

## References

- [FlashForge API documentation](https://github.com/Parallel-7/flashforge-api-docs)
- [Slugger2k/FlashForgePrinterApi](https://github.com/Slugger2k/FlashForgePrinterApi)
