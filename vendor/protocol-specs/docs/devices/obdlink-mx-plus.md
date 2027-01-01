# OBDLink MX+

> **Status**: In Progress (static analysis complete; hardware capture pending)
> **Protocol**: Bluetooth Classic v3.0 SPP/iAP2 (a BLE side is unverified)
> **Manufacturer**: OBD Solutions LLC (ScanTool.net)
> **Manufacturer Status**: Active

## Overview

The OBDLink MX+ is the top of the OBDLink wireless line: an STN-chipset adapter
(STN2255 originally, STN2256 on current production per FRPM rev F) that speaks
the extended ST command set. It is the only adapter in the vendor's current
line-up that reaches both **Ford MS-CAN** and **GM SW-CAN** in addition to every
legislated OBD-II protocol (the obsolete MX models had both; the EX is USB, with
MS-CAN only). MFi certification (iAP2) makes it the only wireless adapter in
the family that works with iOS against those manufacturer buses.

Unlike the BLE-only OBDLink CX, the MX+ speaks **Bluetooth Classic v3.0**
(SPP + iAP2), and every vendor document found lists it as Classic only. Whether
it also has a BLE side is unverified. See
[OBD-II Bluetooth Adapters](obd2-bluetooth-adapter.md) for the generic
ELM327/STN link layer this page builds on.

Everything below comes from static analysis of the official OBDLink Android app
(7.4.0, recovered .NET assemblies) plus vendor/community documentation — nothing
has been confirmed against hardware yet. The hardware-session checklist is in
`research-notes/obdlink-mx-plus-capture-plan.md`.

## Hardware

| Property | Value |
|----------|-------|
| Model | MX201 |
| Chipset | STN2255 (original, out of production) / STN2256 (current, reported) |
| Radio | Bluetooth Classic v3.0 (SPP, iAP2); BLE unverified; "secure 128-bit data encryption" (vendor claim) |
| Vehicle side | All legislated OBD-II protocols + Ford MS-CAN (J1962 pins 3/11) + GM SW-CAN (pin 1) |
| Power | 8–18 V from OBD pin 16; BatterySaver sleep < 2 mA (vendor claim), by default after 10 minutes of UART inactivity |
| Button | "Connect" button — physical-access gate for pairing; 15 s hold = factory reset |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes (pairing) |
| Method | `button_pairing` |
| Advertised name | `OBDLink MX+` |
| Passphrase protection | not_applicable (button press is the proof of possession) |
| Confidence | medium (vendor docs + app strings; not replayed) |

Pairing: press the Connect button — the blue LED blinks rapidly for a ~2 minute
window — then pair from the host OS Bluetooth settings. On Android the OS-level
bond is mandatory before the vendor app will connect (confirmed by an app error
string). The adapter's pairing mode is either **Auto** (`STBTPM 0`, the factory
default: it also enters pairing mode each time it powers up) or **Manual**
(`STBTPM 1`: the button is needed); a change takes effect after a power cycle.
The app's setup wizard has a dedicated press-the-pair-button page with an
instructional animation.

**Factory reset**: hold the button ~15 s until the green POWER LED flashes
rapidly; it turns solid when the reset is complete (vendor support article
43000714324). Clears adapter config and bonds;
touches nothing on the vehicle.

## Protocol Summary

### BLE GATT

| UUID | Role | Evidence |
|------|------|----------|
| `0000fff0-0000-1000-8000-00805f9b34fb` | Serial service | string literal in the app: its default serial service |
| `0000fff1-…` | Notify (adapter → host) | the app's default receive characteristic |
| `0000fff2-…` | Write (host → adapter) | the app's default transmit characteristic |

This is the app's generic BLE default, used for the OBDLink CX and Carbyte.
Nothing shows that the MX+ exposes it. The app enables notifications via the
standard CCCD (`0x2902`) with a Notify/Indicate fallback. Not yet observed
on-air — the capture plan includes a GATT discovery dump to settle whether the
MX+ has a BLE side.

### Bluetooth Classic

SPP (UUID `00001101-0000-1000-8000-00805f9b34fb`, string in the app) advertised
as `OBDLink MX+`, sometimes with a suffix of the last 5 serial digits. This is
the only radio link the vendor documents; iOS uses it via MFi iAP2. The app
refuses to connect to a dual-mode adapter over BLE and tells the user to choose
Bluetooth instead, so treat Classic as the link to use.

The spec is `protocol: bluetooth_classic`, with `dual_mode` and `ble_role` both
`unknown` (SPP as the secure control profile, iAP2 listed but not documented),
and finds the adapter with a `bt_classic_inquiry` discovery method (name prefix
`OBDLink MX+`, SPP service class, discoverable only in pairing mode). The stream
is the ASCII AT/ST command set, lines ending in CR (`0d`), a reply ending at the
`>` prompt. The Classic bond lives in `device.pairing` (required, inside a
~120 s window opened by the Connect button). `host_compatibility` gives
CoreBluetooth two verdicts: the Classic link is `incompatible` on iOS (no
RFCOMM; workaround `vendor_mfi`, since iAP2 is reachable only through the
vendor's own MFi app), and the BLE link is `unknown`, because nobody has tried
a third-party GATT client.

### STN command surface visible in the app

Beyond the ELM327 baseline, the app uses `STI` (STN ID/firmware — the clone
discriminator), `STDI` (hardware ID such as `OBDLink MX+ r3.2.1` — the direct
model check), `STDIX`, `STSN`, `STIM`, `STMFR`, `STPBR`, `STSLCS`, the `STSL*`
sleep/wake trigger family (`STSLVL*`, `STSLVG*`, `STSLU*`, `STSLX*`), and command
batching (`STBC`, off by default). Full reference: OBDLink FRPM rev F.

### Firmware update

In-app, over the existing serial link — **no separate BLE OTA/DFU service**.
Flow recovered from the app's firmware-update code:

1. App downloads a manifest and "v5" firmware file (it starts with the signature
   `STNFWv`; parsed by a header reader and a file validator) from
   `api.obdlink.com/devices` —
   per-device-code manifests, Stable/Beta branches, optional private code.
2. The app's firmware loader connects to the adapter bootloader, checks
   bootloader version bounds and the device ID (the app's list covers two
   MX hardware revisions, the LX, the CX and others).
3. Upload is a start-upload command followed by chunked send-chunk
   commands (the start-upload reply gives the maximum chunk size; chunks are a
   multiple of 16 bytes); a dedicated validation image type verifies the flash
   afterwards.
4. Recovery path exists: a firmware-recovery utility that asks the user to
   power-cycle the device, pick it from a list and retry.

Latest MX+ firmware reported in the wild: 5.12.x. Whether image validation is
cryptographic (signature) or structural (header/checksum) is still open — the
app's invalid-image check is client-side and needs either IL-level
decompilation or an observed update to characterize.

## Tools Used

- [x] apkeep (APKPure) — official OBDLink app 7.4.0
- [x] jadx + custom .NET assembly-store extractor (XALZ/LZ4) + dnfile metadata dump
- [ ] btsnoop HCI capture of app ↔ adapter session (pending hardware)
- [ ] nRF Connect GATT dump (pending hardware)

## References

- [OBDLink MX+ product page](https://www.scantool.net/obdlink-mxp/)
- [OBDLink FRPM rev F (ST command reference)](https://www.scantool.net/scantool/downloads/682/obdlink_frpm_f.pdf)
- [Adapter LED / button semantics](https://support.obdlink.com/support/solutions/articles/43000722033-understand-obdlink-bluetooth-adapter-leds)
- [Factory reset procedure](https://support.scantool.net/support/solutions/articles/43000714324-restore-obdlink-bluetooth-adapter-to-factory-settings)
- [Firmware update support article](https://support.obdlink.com/support/solutions/articles/43000705180-update-obdlink-adapter-firmware)

## Contributors

- @kimi - APK recovery + static analysis, spec and capture plan
