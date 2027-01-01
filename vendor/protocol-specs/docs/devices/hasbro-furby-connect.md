# Hasbro Furby Connect (2016)

> **Status**: Spec Available (unverified)
> **Protocol**: BLE (vendor GATT service, phone-direct)
> **Manufacturer**: Hasbro
> **Manufacturer Status**: Abandoned. The companion app is deprecated and the toy is unsupported

## Overview

Furby Connect is the 2016 Furby. It has LCD eyes, an antenna that lights up in
RGB and also works as a joystick, tickle and pet sensors, an accelerometer, a
speaker and motors. The Furby Connect World app controlled it directly over
Bluetooth LE. The app also downloaded "DLC" packs of new songs, eye
animations and reactions from Hasbro's servers and flashed them into the toy.
That app is now deprecated. PyFluff's README calls the toy "now unsupported".
The instruction sheet says "App available through June 30, 2018", which is a
stated commitment and not an observed shutdown date.

Everything the app did locally can be done without it. You can play any
built-in action sequence, set the antenna colour, set the mood meters, switch
the eye backlight, set the Furby's name, receive sensor reports and upload
DLC files. This page and the spec consolidate
[bluefluff](https://github.com/Jeija/bluefluff), the original reverse
engineering, with [PyFluff](https://github.com/martinwoodward/PyFluff), a
modern Python port of it. It adds sensor, DLC slot and reset facts from
[FurBLE](https://github.com/pdjstone/furby-web-bluetooth), the DLC file layout
from [ctxis/Furby](https://github.com/ctxis/Furby), and packet formats read from
the vendor app by static analysis.

!!! note "Hasbro content is out of scope"
    The spec describes how a DLC file is uploaded and what is known about the
    container's structure. It does not describe the content of Hasbro's own DLC
    files, audio or images, and it does not reproduce bluefluff's catalogue of
    what the Furby says for each action.

## Hardware

| Property | Value |
|----------|-------|
| Model | Furby Connect (2016) |
| Chipset | Nordic nRF51-series BLE SoC (inferred from its stock DFU service) in front of a GeneralPlus MCU that runs movement, speech and the eyes |
| Radio | Bluetooth LE |
| FCC ID | RS4-B6083A (Hasbro Far East Ltd.) |
| Assortment numbers | B6083, B7150 (printed on the instruction sheet) |
| Category / hierarchy | `other` |
| Aliases | Furby Connect, Furby 2016 |
| Companion apps | Furby Connect World (Android/iOS, deprecated) |
| Firmware seen | GeneralPlus `04`, Nordic `19 00 00 00` (bluefluff's unit) |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct`: connect, subscribe, then write a keep-quiet byte every 3 s |
| Advertised name | `Furby` (exact) |
| Passphrase protection | not_applicable |
| Confidence | medium (two published clients; not replayed here) |

Neither source records any advertised data besides the name, and other
devices may use the same name. Confirm the device after connecting by finding
the Fluff service. PyFluff reports that a Furby busy playing with another
Furby (F2F) can stop advertising. Touching or shaking it brings advertising
back.

While a client is connected it must keep the Furby busy, or the toy chats and
moves on its own. bluefluff and PyFluff write `00` every 3 seconds. The vendor
app wrote `20 06` instead. FurBLE also sends `20 06`, but only after more than
3 seconds with nothing else sent.

**Factory reset** (reported by FurBLE only, not tested here):

1. Wake the Furby.
2. Hold it upside down.
3. Push the tongue in and hold it.
4. Pull the tail for about 10 seconds, until the eyes go dark. A couple of
   quiet pops from the speaker follow.

This clears the DLC storage area. FurBLE does not say whether the name is
cleared too. Official DLC erased this way cannot be downloaded again.

**Rebinding to a new phone**: nothing to rebind. There is no bond. A client
that crashes without disconnecting can leave the Furby refusing connections
(bluefluff). FurBLE's remedy is to push the antenna down for about 5 seconds
until the Furby sleeps, then wake it. The sleep mask does not restart it. You
can also press the refresh button beside the battery compartment. The
instruction sheet says Furby will not forget anything when you do. Using it for
refused connections is our suggestion, not the sheet's.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Bonding | `none` |
| One central at a time | Unknown |
| Confidence | medium |

The Furby keeps advertising while it looks asleep, including with the sleep
mask on.

## Protocol Summary

### BLE Services

| UUID | Name | Description |
|------|------|-------------|
| `00001800-0000-1000-8000-00805f9b34fb` | Generic Access | Device Name is listed read/write. No source writes it |
| `0000180a-0000-1000-8000-00805f9b34fb` | Device Information | Six standard strings |
| `00001530-1212-efde-1523-785feabcd123` | Nordic legacy DFU | Stock buttonless DFU. Never written by either source |
| `dab91435-b5a1-e29c-b041-bcd562613bde` | Fluff service | Everything Furby-specific |

Fluff service characteristics. All share the tail `-b5a1-e29c-b041-bcd562613bde`:

| UUID | Name | Use |
|------|------|-----|
| `dab91383-…` | GeneralPlus write | Commands to the main MCU (write without response) |
| `dab91382-…` | GeneralPlus listen | Replies, events, sensor reports (notify) |
| `dab90757-…` | Nordic write | Commands to the BLE SoC |
| `dab90756-…` | Nordic listen | Nordic replies and upload acks (notify) |
| `dab90758-…` | File write | Raw DLC bytes during an upload |
| `dab90755-…` | RSSI listen | Subscribed by both clients. No data was seen |
| `dab91440-…` / `dab91441-…` | Unknown | Suspected Furby-to-Furby channel. Unused |

### Commands

Each command is one write of 1–20 bytes with the opcode first. There is no
length byte, no checksum and no encryption. Replies come back with the same
opcode-first shape.

| Command | Bytes | Notes |
|---------|-------|-------|
| Keep quiet | `00` | Every 3 s while connected |
| Play action | `13 00 input index subindex specific` | `10`/`11`/`12` fix only the first 1/2/3 numbers and the Furby picks the rest |
| Antenna colour | `14 R G B` | `14 00 00 00` is off |
| Set name | `21 n` | n = 0–128. Follow it with `13 00 21 00 00 n` so the Furby says the name |
| Mood meter | `23 mode type value` | mode 1 sets, 0 adds. Type 0 excited, 1 displeased, 2 tired, 3 fullness, 4 wellness |
| Eye backlight | `cd 01` / `cd 00` | Replies `20 17` / `20 18` |
| Debug screen | `db` | Cycles through seven LCD debug screens |
| Sensor stream | `20 0d` / `20 0e` | Starts or stops continuous `21` reports |
| Packet acks (Nordic) | `09 01 00` / `09 00 00` | Enable before a DLC upload |
| Announce DLC upload | `50 size(4, BE) attribute name(12, NUL-padded) 00 00` | **Advanced**. Attribute 1 overwrites, 2 appends or resumes. It is not a slot number |
| Load / activate / deactivate DLC | `60 slot` / `61` / `62 slot` | |
| DLC slot table | `72` | Reply gives the slots in use and the active slots |
| DLC slot info | `73 slot` or `73 slot 01` | Reply gives name, length and Adler-32. The vendor app uses the longer form |
| Delete DLC slot | `74 slot` | **Advanced**. Official DLC cannot be downloaded again |

bluefluff's opcode table lists the mood meter command as `0x24`. Its own
client, PyFluff and the vendor app all send `0x23`, so `0x23` is right. In the
vendor app `0x24` is a separate "set state" command.

Slots are numbered 0–31. FurBLE only uses 0–13.

The names are 13 first syllables combined with 10 second syllables, in a fixed
order, without "Tay-Tah": 129 in total. Index 0 is Ah-Bay and index 128 is
Way-Toh. The spec carries the syllables and the rule.

### Notifications (GeneralPlus listen)

| Byte 0 | Meaning |
|--------|---------|
| `20 xx` | Event: sequence playing/ended, out of range, sleep mask on/off, LCD on/off, … |
| `21` + 7 bytes | Sensor report. See below |
| `22` + 18 bytes | "I'm here" reply to `20 06`. Not decoded |
| `24 xx` | DLC transfer status: `02` ready, `05` OK, `06` error, `03` timeout, `01` exists |
| `72` + 8 bytes | DLC slot table: slots in use (4 bytes), then active slots (4 bytes), both big-endian masks with bit n = slot n |
| `73` + 16 bytes | One DLC slot: slot, name (8 characters), length (3 bytes, BE), Adler-32 (4 bytes, BE) |
| `fe xx` | GeneralPlus firmware version |

### Sensor report (`21`)

Bit 0 is the least significant. The bits marked * come from the vendor app
alone. The others are in both FurBLE and the vendor app.

| Byte | Bits |
|------|------|
| 1 | 0–1 antenna sideways, 2–3 unknown, 4 low voice*, 5 high voice*, 6 sharp sound*, 7 music* |
| 2 | 0 head, 1 tummy, 2–3 sides, 4 tail pulled, 5 tongue pushed, 6 antenna forward, 7 antenna back (both 6 and 7: antenna pushed down) |
| 3 | 1 shaken*, 2 righted after upside down*, 3 rocking on back*, 4 righted after rocking*, 5 jolted*, 6 picked up*, 7 thrown* |
| 4 | 0 upright, 1 upside down, 2–3 lying on a side, 4 on face*, 5 on back, 6–7 tilted sideways |
| 5–7 | Accelerometer, three raw signed bytes. The scale and axes are unknown |

!!! warning "Left and right are not settled"
    For the antenna, the side sensors, lying and tilt, the vendor app calls the
    lower bit left and FurBLE calls it right. One may mean the toy's own side
    and the other the viewer's. Check on a real Furby before you label them.

### DLC upload (structure only)

1. Enable Nordic packet acks (`09 01 00`).
2. Send the announce frame with the file size, the file attribute and the name.
   The Furby picks the slot. The vendor app sends attribute 1 for a new file and
   2 to resume. The open clients always send 2.
3. Wait for `24 02`.
4. Write the file raw to File write in 20-byte pieces, about 5 ms apart. There
   is no header and no sequence number. Watch for `09 xx` acks. A `0a` reply
   means the writes are too fast.
5. Wait for `24 05`. This takes 3–5 minutes.
6. Read the slot table (`72`). The new file is in the slot that is in use but
   not active. Deactivate the old active slot, if there is one.
7. Read the slot info (`73 slot`). Compare the length and Adler-32 with your
   file, and stop if they differ.
8. Send Load (`60 slot`), then Activate (`61`). The content plays as action
   input 75.

The sixth debug screen shows each slot's state: `0` empty, `1` partial,
`2` downloaded, `3` active.

A DLC file is a 648-byte header followed by its sections. The header is a
40-byte preamble and a table of 16 entries of 38 bytes, each with a section name
and length. The spec has the full layout. ctxis/Furby, which its authors call
"pretty alpha", can modify and rebuild an existing file. Nobody has shown one
built from scratch. Audio uses the GeneralPlus A1800 codec in 40-byte, 20 ms
blocks. The Furby does not reject a modified file, but it reports the checksum of
what it stored, so the client can check it.

### Firmware update

The Nordic SoC carries the stock nRF5 SDK legacy DFU service. The spec
declares the stack's default entry command (`01 04` to the control point) as
`advanced` and as a hypothesis. No source has sent it to a Furby, no Furby
firmware image is public, and nothing says the GeneralPlus MCU can be updated
over BLE.

## Tools Used

- Source reading only: bluefluff documentation and Node.js client, PyFluff
  Python client and tests, FurBLE, ctxis/Furby, and the instruction sheet filed
  with the FCC.
- Static analysis of the vendor app's packet formats. No hardware session.

## References

- [Jeija/bluefluff](https://github.com/Jeija/bluefluff) (MIT, © 2017 Florian Euchner). See `doc/bluetooth.md`, `doc/generalplus.md`, `doc/nordic.md`, `doc/flashdlc.md`, `doc/dlcformat.md` and `fluffd/fluffaction.js`
- [martinwoodward/PyFluff](https://github.com/martinwoodward/PyFluff) (MIT, © Martin Woodward). See `pyfluff/protocol.py`, `pyfluff/dlc.py` and `docs/f2f-connectivity.md`
- [pdjstone/furby-web-bluetooth](https://github.com/pdjstone/furby-web-bluetooth) (FurBLE, MIT, © 2017 Paul Stone). See `furble.js` and `README.md`
- [ctxis/Furby](https://github.com/ctxis/Furby) (GPL-2.0-or-later, © 2017 Ed Locard). Cited for facts only
- Spec: `device-specs/devices/hasbro-furby-connect.yaml`
- Tests: `tests/test_hasbro_furby_connect_spec.py`

## Contributors

- Spec consolidated from public sources. Not verified on hardware.
