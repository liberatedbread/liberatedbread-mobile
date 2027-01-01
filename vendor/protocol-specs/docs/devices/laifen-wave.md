# Laifen Wave and Wave Pro

> **Status**: Identify only (untested here; exact-dialect handler required)
> **Protocol**: BLE GATT
> **Manufacturer**: Laifen
> **Manufacturer Status**: Active

## Overview

The Wave family does **not** have one universal command schema. The November 27,
2026 research separates three surfaces, and the two YAML specs keep them that way:

| Surface | Scope | What is implementable now |
|---------|-------|---------------------------|
| Original short-AA | LFTB01-P/A/S original Wave only | Short XOR-terminated commands, a nine-byte combined settings write, big-endian duration, and one bounded 26-byte community status example |
| Newer/TB92 AA | LFTB02-S newer-dialect route reviewed in companion 2.3.1 | A 16-bit command field, payload length and XOR; power, combined mode, per-mode duration and distinct default-restore layouts |
| Community Wave Pro `0x5A` | Version-scoped Wave Pro receive mapping only | Envelope/type/length/XOR acceptance rules; **no supported field offsets or sample decode** without a retained raw, checksum-validated example |

"TB92" (in the `laifen-wave-tb92` spec id and the labels below) is a
historical project label for the LFTB02-S newer-AA route, not a Laifen product
or protocol name; the id is kept so existing consumers keep resolving it.

Motor start, vibration-strength, calibration, emergency-control and
driver-update writes are advanced in both specs, and both carry a safety
advisory: use them only attended, with the matching stop at hand.

The community client also contains an explicitly speculative generic LFTB02
`0x5A`/V2 interpretation. That is a fourth, unsupported question—not a synonym
for the Pro `0x5A` mapping. Never select a parser merely because a packet starts
with `0x5A`, or send one AA dialect to the other after a timeout.

Both specs are `identify_only`. Their GATT endpoints and byte layouts are
implementable research documents, but the generic mobile consumer cannot yet
make the required model/firmware/dialect selection safely. They deliberately
expose no generic entities or executable writes. Motor start, default restore,
calibration, emergency control and OTA are attended/advanced records only. A
matching power-stop frame may be made readily accessible by a future handler
**after** exact dialect selection; it is not a discovery probe.

No brush, motor, account, history, calibration, reset or firmware operation was
accessed for this work. The evidence is official-app static analysis, pinned
open-source implementations and offline reconstruction. No raw capture is
claimed, and no personal brushing history, per-unit advertisement suffix, firmware
blob or vendor application artifact is included.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No Wi-Fi provisioning |
| Method | `ble_direct`, documentary until exact-dialect handling exists |
| Advertised candidates | Original: `LFTB01-P-`, `LFTB01-A-`, `LFTB01-S-`; TB92: `LFTB02-S-` only |
| Passphrase protection | `not_applicable` |
| Confidence | Low; no hardware replay or pairing capture |

The original matcher explicitly rejects LFTB01-SE and LFTB01-Mini because the
reviewed app routes them to newer handlers. TB92 rejects LFTB02-SE and does not
auto-match P/PT/A models merely because the manual lists P/PT/S/A together;
manual-family membership is not protocol-variant evidence.

Wake the handle without starting the motor and close the companion/other BLE
clients. Scan only by the evidenced prefix for that route, connect, and discover:

- service `0000ff01-0000-1000-8000-00805f9b34fb`
- characteristic `0000ff02-0000-1000-8000-00805f9b34fb`

The official companion configures read, write and notify on that one
characteristic. The same endpoints appear in the original and newer profiles, so
UUIDs do not select a dialect. Advertisement of the service UUID was not
established; do not require it in a scan filter.

**Pairing and authorization:** unknown on both families. No pairing/bonding
capture or ATT permission matrix establishes that a client must—or need not—pair.
Open-source direct-GATT clients are useful protocol evidence, not proof for every
firmware. The trailing XOR is only accidental-corruption detection: it supplies
no identity, authentication, authorization or cryptographic integrity.

**Factory reset:** unknown as a complete owner procedure. The original app has
default-configuration and work-mode restoration paths. The newer app instead has
a zero-payload global-default path and a one-byte per-mode-default path. Their
scope over settings, history, calibration and any bond is not established. None
is used for onboarding or identification.

**Rejoining another client:** close the old client, wake the brush and reconnect;
there is no Wi-Fi network membership to replace. Do not restore defaults merely
to change controllers. Whether a bond must also be cleared is unknown.

## Common XOR Rule

For every AA frame documented here, initialize a byte to zero and XOR every
frame byte except the trailing checksum. Append the result. Consequently, XOR of
the **entire valid frame**, including the trailing byte, is zero. Reject wrong
lengths and bad checksums before reading any field.

The community Pro `0x5A` framing uses the same reduction, but that does not make
its payload an AA payload. A valid checksum also does not establish that a motor,
reset or firmware operation succeeded.

## Original Wave: Short-AA Commands

The ordinary original frame is:

```text
AA [command:1] [report_or_direction:1] [payload_length:1]
   [payload:payload_length] [xor:1]
```

Total length is `5 + payload_length`.

### Combined settings and duration

Mode settings are one **nine-byte** write, not independent six-byte parameter
writes:

```text
AA 04 01 04 [mode] [strength] [range] [speed] [xor]
```

Example from mode 0, strength 2, range 5, speed 5:

```text
AA04010400020505A9
```

The current community client reports that older independent setting writes
corrupted settings. A future control must read/preserve all three values and
send them together. Community ranges are 1–10 for ordinary strength/range/speed,
with fourth-mode strength 11–20; those ranges were not hardware-verified here.

Duration is unsigned 16-bit **big-endian seconds**:

```text
AA 05 01 02 [seconds_hi] [seconds_lo] [xor]
AA0501020078D4    # 120 seconds
AA050102012C81    # 300 seconds
```

Power uses short command `0x0F`:

```text
AA0F010101A4      # motor start: attended/advanced only
AA0F010100A5      # stop: safe only after exact original-dialect selection
```

Read-only request candidates exist for version (`AA010000AB`), clock
(`AA030000A9`), battery-related information (`AA080000A2`) and synchronization
(`AA0A0000A0`). Apart from the separately bounded community status example below,
their response layouts are unknown; history retrieval is excluded.

### Bounded original status example

The original community example is exactly 26 bytes:

```text
AA 0A 02 15 03 05 05 05 04 06 06 06 06 06 0B 06 06 00 63 01 00 78 01 00 00 A3
```

Accept it only with the `AA 0A 02 15` header, length byte `0x15` (21 payload
bytes), exactly 26 total bytes and a valid whole-frame XOR. The offline parse
then supports:

- byte 4: mode index 3;
- bytes 5–16: four three-byte strength/range/speed slots, with fourth-mode
  strength 11 in this example;
- byte 18: battery 99%.

Do not decode the older reminder/timer labels at bytes 19–21 or feature/running
labels at 22–24 from this example. The current community parser no longer accepts
all those labels, and a separate 20-byte LFTB01-P status shape exists. The YAML
therefore leaves those bytes undecoded rather than manufacturing a universal
response map.

## Newer/TB92: 16-Bit-AA Commands

Ordinary newer commands instead use:

```text
AA [command_hi] [command_lo] 00 00 [payload_length]
   [payload:payload_length] [xor:1]
```

Total length is `7 + payload_length`. The command is big-endian.

### Power, mode and duration

Power command `0x0108` has a one-byte payload:

```text
AA010800000101A3  # motor start: attended/advanced only
AA010800000100A2  # stop: safe only after exact newer-AA selection
```

Command `0x0109` has a one-byte mode-selection layout and a separate four-byte
combined settings layout `[mode, strength, range, speed]`. Do not replace either
with original-Wave short writes.

Duration command `0x0200` instead carries `[mode, secondsBE16]`, so it is
per-mode and has a three-byte payload:

```text
AA0200000003000078D3  # mode 0, 120 seconds
```

The write is big-endian even though the community Pro status parser claims a
little-endian duration elsewhere. Encode and decode byte order must not be
borrowed from one another. The YAML also retains the checksum-valid airplane-on
example `AA020200000101AA` as a state-changing vector, not a first-contact probe.

Several read builders use a direction-specific `0x41` high byte. Product model,
firmware and battery request bytes are recorded with **no response-offset claim**.
Do not silently substitute the ordinary-write command ID or assume a response
layout. History and per-unit UUID retrieval are excluded.

### Defaults, calibration and version discrepancies

Global default restore (`0x0100`) has no payload and reconstructs as
`AA0100000000AB`. Per-mode default restore (`0x0201`) instead has a one-byte
mode payload. These are not interchangeable with original default/work-mode
opcodes.

The actual TB92 motor-calibration writer uses command `0x0000`, not `0x020A` or
`0x020C`. Its frame is `AA 00 00 00 00 01 [state] [xor]`, with observed call-path
states 0 (cancel), 1 (open/prepare) and 3 (start). It is an advanced,
non-executable, motor-affecting operation with unknown recovery; no calibration
sequence is offered. The notification dispatcher has a separate command-zero
calibration-state path, but no response offsets are claimed. Constants `0x020A`
and `0x020C` remain catalogue-only because no TB92 writer/call path was located.
Emergency (`0x0204`) also remains non-executable.

The reviewed 2.3.1 pressure-reminder writer uses `0x020B` with a **one-byte**
Boolean payload. A later community implementation uses three bytes for enabled
plus a level pair. The later form must not be sent into the 2.3.1 scope.
Community-only `0x0208` and `0x0210`–`0x0213` are likewise not asserted for the
reviewed app version.

## Community Wave Pro `0x5A` Receive Surface

This is a separate, version-scoped envelope:

```text
5A [type] [subcommand] [sequence] 00 [payload_length]
   [payload:payload_length] [xor]
```

Total length is `7 + payload_length`. Community types are `C1`/`81` main status,
`C2` acknowledgement, `F0` ready and `82` telemetry. Main status uses type
`C1`/`81`, subcommand `0x03`, a 36-byte payload and 43 bytes overall.

A future parser must require the exact version scope, reserved zero, exact length
and trailing XOR **before** type dispatch or field decoding. The cited community
parser slices fields without first validating that XOR; do not copy that
limitation.

No retained raw Pro status example is both fully bounded and checksum-validated.
Accordingly, the spec includes no sample packet and no supported battery,
duration, running, pressure or feature offsets. Modes table `0x09`, motion
telemetry `0x0D`, active-mode position and generic V2 semantics remain unknown.
This omission is deliberate, not an invitation to use the unchecksummed community
offsets as established facts.

The community offsets are still listed, marked as a hypothesis, under
`community_pro_status_5a.community_field_map` in the spec. They cover battery,
the set brushing time, running state, the pressure limit and seven feature switches. One
author found them by changing one setting at a time on one Wave Pro. Use them to
explore, and check the XOR first.

## Firmware and Driver Update Boundaries

These are three separate, non-executable routes; none supplies flash
instructions or stack-default claims:

- **Original Wave PHY OTA.** The retained original-Wave app contains a reported
  PHY OTA implementation route, recorded as `phyplus_ota`. Entry, update-mode
  identity, image format/signing and interrupted-update recovery are unknown. No
  PHY name, address, service or recovery default is asserted.
- **Ordinary TB92 firmware DFU.** The newer/TB92 settings path uses a separate
  **ZIP-based DFU service flow**. Its `firmware_update` feature records that ZIP
  boundary with mechanism/security details not established. ZIP contents,
  signing, anti-rollback, entry/mode identity and recovery are unknown.
- **TB92 AA driver updater.** The distinct driver-update path invokes AA commands
  `0x3000`–`0x3003`; fault read `0x3005` is separate from transfer. Only in this
  driver-update scope does start compute `ceil(driver_file_length / 172)` and use
  big-endian chunk count/file length, data use a big-endian packet number, and end
  carry a **one-byte XOR of the driver file** in addition to frame XOR. A
  misleading source label does not make that file reduction CRC32.

No image was fetched or inspected. The 172-byte arithmetic, big-endian driver
fields and driver-file XOR are deliberately absent from the ordinary ZIP and
original PHY records. All three paths lack executable entry commands and verified
recovery promises.

## Verification and References

`tests/test_laifen_wave_spec.py` independently transcribes both AA encoders,
the bounded original status parser and the Pro envelope validator using the
standard library. It reproduces the specs' vectors, rejects corrupted checksums
and lengths, checks the original status fields, verifies the driver-only
one-byte-file-XOR boundary and separate firmware routes, exercises positive and
negative model matchers, and asserts that no generic executable control surface
slips in.

Model manuals and pinned implementations are linked from each YAML spec:

- [Laifen Wave LFTB01-S/A/P vendor manual (PDF)](https://cdn.shopify.com/s/files/1/0641/2831/9725/files/Wave_Toothbrush.pdf?v=1741146369)
- [Laifen Wave Pro LFTB02 manual filing](https://fccid.io/2BE2Y-LFTB02/User-Manual/User-Manual-9165248)
- [UrbanTechIO/Laifen, reviewed revision](https://github.com/UrbanTechIO/Laifen/tree/389a793de8b3d9da9ddc9bfed12f63ecf1e0becb)
- [matissrapsa/laifen-toothbrush-ble, reviewed revision](https://github.com/matissrapsa/laifen-toothbrush-ble/tree/71843f6176175fb454c732210ab5cf5a0581a9f5)
- [Laifen Wave Pro specifications](https://www.laifentech.com/pages/wave-pro-specs)
