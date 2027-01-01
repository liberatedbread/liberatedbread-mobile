# Adaprox Fingerbot / Fingerbot Plus (BLE)

> **Status**: Spec available; identify-only and untested
> **Protocol**: Tuya BLE v3, encrypted GATT session
> **Manufacturer**: Adaprox
> **Manufacturer Status**: Active

## Overview and safety boundary

This page covers fourteen reported protocol-3 product IDs in five datapoint
layouts, [listed below](#datapoint-layouts): thirteen from the vendor app's
own product table, plus `ltak7e1p`, which only community sources list. It does not treat every “Fingerbot” advertisement as
supported, and it does not include CubeTouch or other Tuya protocol
generations. The physical model/product-ID/GATT/DP association is still
reported pending a real device-info and GATT dump.

The Fingerbot moves a real arm and operates the button or switch to which it is
attached. Keep the mechanism and controlled appliance under direct observation
for every actuation and for the first firing of any timer or loop. Do not test
on a heater, cooker, door, power tool or other hazardous load. The spec is
`identify_only`: a dedicated stateful encrypted-session handler is required,
and this project does not offer unattended actuation.

## Initial setup, credentials and lifecycle

| Property | Value |
|----------|-------|
| Setup required | Yes — vendor binding, then device-ID/local-key export |
| Method | `ble_provisioning` in the vendor app, followed by `ble_direct` with a dedicated v3 client |
| Advertisement evidence | Documentary only: service data `0xA201` + company `0x07D0` (generic Tuya); manual product-ID/GATT selection required |
| Passphrase protection | `not_applicable` (BLE; no Wi-Fi credential) |
| Confidence | Medium for the public implementations, low for un dumped model/layout associations; no project hardware run |

Bind in the applicable Adaprox/Tuya app, then export the device ID and
16-character local key from the owner’s Tuya IoT project. These are
password-equivalent credentials; do not log them, PAIR payloads, derived
session keys, the auth key in the device-info reply, owner MAC addresses or
account data. The vectors below use an
invented key only.

For a local session, take the first six local-key characters as `secret`:

```text
login_key   = MD5(secret)
session_key = MD5(secret || six-byte device_random)
```

Device-info uses security flag 4 and `login_key`. PAIR and subsequent DP
traffic use flag 5 and `session_key`. PAIR carries UUID, secret and device ID
padded to 44 bytes, but UUID is not a session-key input.

**Rebinding:** there is no Wi-Fi network to rejoin. Moving accounts requires an
unbind/reset, a new vendor binding, export of replacement credentials and a new
local session.

**Factory reset:** the reported route is vendor-app removal/reset (Tuya
UNBIND `0x0005` or DEVICE_RESET `0x0006`). On model ADFB0301, the manual filed
under FCC ID 2A2X5-ADFBB531 also gives a physical route: hold the reset button
for 5 seconds until the blue light starts flashing, and the unit is in pairing
mode. This project has not tried it, and no hold is asserted for other models.
Reset invalidates the current local credential; whether all stored
schedules survive is unknown, so do not use reset as a schedule-clearing
operation.

**Recovery:** close other companion/local connections before connecting. If a
unit belongs to somebody else’s account, guessing its local key is not a
recovery route; the owner must unbind it or it must be reset.

## Discovery and protocol-3 GATT

Advertisements identify only the Tuya BLE platform, not a Fingerbot. A201
service data with company `0x07D0` is shared with the soil tester and other
Tuya products, and the generic schema/mobile matcher has no `service_data`
key. **Manual selection is required**: do not auto-select this spec for another
Tuya product. Confirm the product ID and expected protocol-3 GATT layout after
connection. Do not probe layouts by actuating the arm.

The A201 service data is `id-type u8 | product id`; type 0 means the product ID
is plain ASCII, so a listed ID there is a strong hint while choosing manually.
The bytes after company `0x07D0` are flags (bit 7 = bound), protocol version 3,
ID type, two capability bytes, one reserved byte and the 16-byte device UUID,
encrypted with AES-128-CBC where key and IV are both MD5 of the product-ID
bytes. No real Fingerbot advertisement has been recorded to check this.

| Role | Protocol-3 UUID |
|------|-----------------|
| Service | `00001910-0000-1000-8000-00805f9b34fb` |
| Host write | `00002b11-0000-1000-8000-00805f9b34fb` |
| Device notify | `00002b10-0000-1000-8000-00805f9b34fb` |

Subscribe before sending device-info. Notifications are fragments, not complete
packets. If the expected protocol-3 service is absent, stop rather than
substituting endpoints from another Tuya protocol generation. A unit exposing
service `0xFD50` with characteristics `00000001-0000-1001-8001-00805f9b07d0`
and `00000002-0000-1001-8001-00805f9b07d0` speaks Tuya protocol 4, whose DP
writes use function `0x0027`; it is out of scope here.

## Wire envelope and fragmentation

The plaintext before encryption is:

```text
sequence u32be | response-to u32be | function u16be |
data-length u16be | data | CRC16 u16be
```

CRC is CRC-16/MODBUS (reflected polynomial `0xA001`, initial `0xffff`, no final
xor) over sequence through data, appended big-endian. The standard check value
for ASCII `123456789` is `0x4b37`. Append zero bytes after CRC to the next AES
block boundary, without a length byte and without another block when already
aligned. Encrypt with AES-128-CBC under the flag-selected key and a fresh
16-byte IV. The encrypted envelope is:

```text
security-flag u8 | IV[16] | ciphertext
```

On 20-byte GATT writes, fragment with unsigned base-128 varints (seven payload
bits, continuation bit `0x80`):

```text
first:  packet-number=0 varint | total-envelope-length varint |
        protocol-nibble | envelope prefix
later:  increasing packet-number varint | next envelope bytes
```

Reassemble exactly the declared envelope length, rejecting missing,
out-of-order and oversized fragments before decrypting. Verify the declared
data length and CRC; only then discard the zero padding after the CRC.

**Unresolved nibble:** the vendor protocol-3 framing reports `0x20`, while the
maintained community implementation emits `0x30` for v3. Do not silently
normalize one to the other. The frozen vector retains the community `0x30`.

### Independent frozen vector

With invented local key `abcdef0123456789`, secret `abcdef`, IV
`000102030405060708090a0b0c0d0e0f`, sequence 1, response-to 0, empty
device-info function `0x0000`, and flag 4:

```text
login key MD5:       e80b5017098950fc58aad83c8c14978e
plaintext + CRC:     0000000100000000000000009269
zero padding:        0000
encrypted envelope:  04000102030405060708090a0b0c0d0e0ff8bc69d43b1f0e3bf28ac34ec4aa2723
```

The expected two writes, shown concatenated, are:

```text
00213004000102030405060708090a0b0c0d0e0f01f8bc69d43b1f0e3bf28ac34ec4aa2723
```

They split into 20 and 17 bytes: the first ends after the IV, and the second
starts with packet number `01`. `tests/test_adaprox_fingerbot.py` rebuilds the
plaintext, CRC, AES-CBC ciphertext and both fragments independently; it never
uses a real credential or performs actuation.

## Device clock requests

Stored schedules depend on the clock the client gives the device. It asks with
an empty `0x8011` or `0x8012`; reply with the same function code:

```text
0x8011: Unix milliseconds, 13 ASCII digits | timezone i16be
0x8012: year mod 100 | month | day | hour | minute | second | weekday |
        timezone i16be
```

The timezone is the UTC offset in hundredths of an hour (UTC-5 is `-500`,
`fe0c`). **Clients disagree on `0x8012`:** the vendor app sends UTC fields with
Sunday = 0, while `ha_tuya_ble` and `tuya-ble-sdk` send local fields with
Monday = 0. Neither has been checked on a Fingerbot here, and a wrong choice
shifts when schedules move the arm. The spec carries a vector for each, and the
full device-info reply table.

## Datapoint layouts

Protocol-3 DP records are:

```text
DP id u8 | type u8 | payload-length u8 | payload
```

Types are RAW 0, BOOL 1, VALUE 2, STRING 3, ENUM 4 and BITMAP 5. VALUE/ENUM
values decode as signed big-endian integers of the declared length; VALUE
writes are signed four-byte big-endian. This record rule is not generalized to
DP_V4.

DP2 is the mode-dependent action: attended push in push/click mode, switch
on/off in switch mode, and start/stop in program mode. Read DP8 and current
state first.

**Pushing.** Two BOOL datapoints can push in click mode, DP2 and DP101. Earlier
versions of this page limited DP101 to `ltak7e1p`; the vendor app's table gives
it to all thirteen products it lists. The app writes the *inverse of the last
value* to DP101 when the firmware version is known and is not 1.0, or when the
product has a program mode, and to DP2 otherwise. `ha_tuya_ble` inverts DP2 on
every product. Send one, never both. Whether an unchanged value also fires is
unknown.

Other shared controls are mode DP8 (0 click/push, 1 switch, 2 program on the
two Plus products only), down movement DP9 (51–100%), up movement DP15 (0–50%)
and inversion DP11 (an enum, `up_on` / `up_off`; wire indices not established).
**Changing the mode erases every stored schedule**, per the vendor app's own
warning. Battery DP12 is 0–100%; the vendor table omits it for the nine
non-Plus DP111 products. Charging state DP13 is listed for `y6kttvd6` and
`cboqjxan`. Tap-enable DP17 is reported on `ltak7e1p` and both Plus products.

| Layout | Product IDs | Sustain DP10 | Raw timer | Four week programs | DP121 |
|--------|-------------|--------------|-----------|--------------------|-------|
| `original_tenths` | `ltak7e1p` | raw × 0.1 s, raw 0–100 | DP111 | DP112–115 | Original-model support not asserted |
| `adaprox_low_schedule` | `y6kttvd6`, `cboqjxan` | raw × 0.1 s, raw 2–100 | DP3 | DP4–7 | Not in the vendor table; no program mode |
| `high_schedule_tenths` | `yrnk7mnn`, `0kwnjypz`, `1ncfaxuy`, `d0lu1tmp` | raw × 0.1 s, raw 2–100 | DP111 | DP112–115 | Not in the vendor table; no program mode |
| `high_schedule_seconds` | `5xhbk964`, `ycgwjtmb`, `nvr2rocq`, `01l4zn6x`, `bnt7wajf` | raw seconds, 0–10 (disputed, see below) | DP111 | DP112–115 | Not in the vendor table; no program mode |
| `plus_seconds` | `blliqpsj`, `neq16kgd` | raw seconds, 0–10 | DP111 | DP112–115 | Plus loop program; read before writing |

**Disputed hold time:** for `5xhbk964`, `nvr2rocq` and `bnt7wajf` the vendor app
uses whole seconds but `ha_tuya_ble` uses 0.1 s. Read DP10 first (a raw value
above 10 can only mean tenths) and do not write it until the real hold time has
been observed.

Do not import the `adaptive_movement` meaning used for DP121 on other
category-`kg` products.

All actuation, movement, sustain, timer, week-program and loop commands in the
spec are `advanced`. The layout-specific sustain scaling matters: a raw value
of 50 means 5 seconds on the tenths layouts, while raw 5 means 5 seconds on
Plus. Treating them alike can produce a tenfold hold.

### Raw timer and week payloads

A raw timer is exactly five bytes:

```text
operation u8 | seconds u32be
```

A week program is also five bytes:

```text
operation u8 | days+enable u8 | hour u8 | minute u8 | second u8
```

Reported operation codes are 0 cancel, 1 click, 2 switch-on, 3 switch-off,
4 program-on and 5 program-off. The timer fixture for click after 300 seconds
is `010000012c`.

The vendor app encodes the days byte as Sunday `0x80`, Monday `0x40`, Tuesday
`0x20`, Wednesday `0x10`, Thursday `0x08`, Friday `0x04`, Saturday `0x02` and
enabled `0x01`. The week fixture `0181061e00` is therefore a click at 06:30 on
Sundays, and `017d071e00` a click at 07:30 Monday to Friday. **How the firmware
reads those bits, and whether the time is local or UTC, is unverified.**

### Loop program (DP121, Plus only)

```text
repeat count u16be (ffff = for ever) | rest position % u8 (ff = none) |
step count u8 | per step: position % u8 (0–100), delay seconds u16be (0–28800)
```

An empty program is `ffffff00`. Three repeats, rest at 0%, then 80% for a
5-second delay and 0% for a 10-second delay is `0003000250000500000a`.

Timers, week programs and loops can actuate after the phone disconnects. Build
and decode these payloads offline first, then test only on an inert installation
with a person present.

## Separate optional legacy plaintext

Older units whose Bluetooth name starts with `ASB` (the Adaprox Switch Robot, a
different product) or `ABB` (apparently an early Fingerbot) use ASCII
`*<code><payload>$` over the Nordic UART service
`6e400001-b5a3-f393-e0a9-e50e24dcca9e`: write to
`6e400002-b5a3-f393-e0a9-e50e24dcca9e`, replies on
`6e400003-b5a3-f393-e0a9-e50e24dcca9e`. The serial number is the name from its
fifth character on. There is no encryption or authentication. The vendor app
spaces queries 200 ms apart, and a reply payload of `S` means success.

| Code | Meaning |
|------|---------|
| `A` / `B` | Move to position A / B (ABB: up / down) |
| `C` | Status |
| `D` | Set timer: `*DA<seconds>\|HHMMSS$` or `*DB…` on ASB, `*DM<seconds>\|HHMMSS$` on ABB; `HHMMSS` is the local end time |
| `E` / `F` | Query / cancel timer |
| `G` | Battery: an integer, or `C` on ASB while charging |
| `H` | Version |
| `I` | Enter firmware-update mode. **Never send this:** no recovery image is known |
| `J` / `K` / `L` | ASB only: SOS on / off / query |
| `M` | ABB only: click |
| `N` / `O` | ABB only: query / set stroke |
| `P` / `Q` | ABB only: query / set sustain time |

These codes come from static analysis of the vendor app and are untested. This
is not the Tuya encrypted DP protocol and not SwitchBot. Do not send those
frames to `0x2B11`, wrap them in Tuya AES/fragmentation, or parse either
protocol with the other's handler. No legacy commands are declared in the spec.

## Firmware and unresolved work

Only generic reported Tuya OTA functions `0x000C–0x0010` are recorded. The
vendor app gets each device's image URL, MD5, signature and size from the Tuya
cloud while signed in; whether the device checks the signature is unknown. The
2025 ADFB0301 FCC sample uses a Beken BK3432 with a 16 MHz crystal and declares
hardware 1.0 / software 2.9; older units' chips are not established. No image,
signature rule, bootloader identity, interruption recovery or production
firmware update is established. The update command is advanced; do not test it
on an installed actuator.

Remaining evidence needed: real GATT/device-info dumps for each product,
especially `y6kttvd6`’s DP3/4–7 mapping; fragment-nibble acceptance; how the
firmware reads weekday bits and clock replies; the disputed DP10 scale; whether
an unchanged press value fires; physical reset on other models and schedule
survival; legacy ASB/ABB behavior; and model-specific OTA/recovery. Protocol 4 and
CubeTouch require separate evidence and specifications.

## References

- [redphx/poc-tuya-ble-fingerbot](https://github.com/redphx/poc-tuya-ble-fingerbot) — protocol-3 transport and DP action proof of concept
- [PlusPlus-ua/python-tuya-ble](https://github.com/PlusPlus-ua/python-tuya-ble) — independent transport implementation
- [timlaing/ha_tuya_ble product descriptors](https://github.com/timlaing/ha_tuya_ble/tree/main/custom_components/tuya_ble/device_descriptors) — per-product controls and sustain scaling
- [Original-product DP report](https://github.com/PlusPlus-ua/ha_tuya_ble/issues/9) — `ltak7e1p`, including DP111/112–115
- [Adaprox Plus loop guide](https://www.adaprox.io/blogs/articles/set-up-a-loop-program-for-fingerbot-plus) — vendor feature documentation
- Machine-readable spec: `device-specs/devices/adaprox-fingerbot.yaml`

## Contributors

- Liberated Bread clean-room protocol transcription and independent synthetic vectors
