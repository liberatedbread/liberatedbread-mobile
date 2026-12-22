# Marstek Venus E V2 / V3 — read-only BLE

> **Status**: Spec available; untested by this project; identify-only
> **Protocol**: BLE GATT, normal `0x73 / length / 0x23` commands
> **Manufacturer**: Marstek Energy (active)
> **Scope**: Venus E V2 community-tested path; V3 explicitly unproven

The Venus E is an AC-coupled battery energy-storage system with Bluetooth and
Wi-Fi. This page documents the small, read-only part of its local BLE protocol
that two independent open-source clients implement consistently. It does not
offer output control, configuration, reboot or firmware update.

The machine-readable source of truth is
`device-specs/devices/marstek-venus-e.yaml`. The catalogue entry is
`identify_only`: a consumer needs a bespoke versioned parser and an attended
safety flow before it can become a monitoring/control integration. There are
**no generic entities**.

!!! danger "Grid, battery and backup-load safety"
    Power limits, output/EPS/AC settings, operating modes, BLE Lock/DoD,
    configuration writes, reboot and OTA are not harmless probes. They can
    change mains power, charging, export or power connected backup loads. This
    spec deliberately declares no payload for them. A future control handler
    needs an attended owner, installation-specific electrical safety plan,
    readback and recovery path. BMS readings and warning codes are telemetry,
    not a substitute for the pack's own protection hardware.

## Version boundary

| Generation | Advertised name | Evidence and permitted use |
|---|---|---|
| Venus E 2.0 / V2, MST-BIE5-2500 | `MST_ACCP_*` | The pinned Home Assistant integration calls this hardware-tested. This project has not repeated that test; read-only use still requires exact frame and length validation. |
| Venus E 3.0 / V3, MST-BIE5-2500 | `MST_VNSE3_*` | The same integration calls this untested. Discover as a candidate only; identical prefixes or services do not prove equivalent responses. |

Other Marstek batteries, meters and later Venus generations are outside this
spec. In particular, V3's wired Modbus interface is not evidence that its BLE
payloads match V2.

## Setup, pairing and rebinding

**Direct V2 BLE setup:** no Wi-Fi provisioning, account, key or OS pairing is
needed by the cited open client. Match `MST_ACCP_`, connect, subscribe to
`0000ff02-0000-1000-8000-00805f9b34fb`, then send only the empty identity read
`73 05 23 04 51`. Require a valid complete response before trying other reads.
Use one request at a time; the cited client's two-second reply timeout is a
client policy, not a protocol constant. Keep the V3 candidate disconnected
until independently validated.

**Pairing:** `required: false`, `security_mode: none`, `bonding: none` for that
V2 flow. There is no pairing-mode button procedure and no OS bond to unpair.
This is not a universal authorization verdict for V3 or every firmware: no
pairing capture or security-boundary test was performed. Connection/bond
exclusivity is unknown; if another central interferes, close it rather than
resetting energy settings.

**Factory reset:** unknown. No retained source establishes a procedure or what
it clears, so this spec supplies none. Power cycling, leaving a debug session
and changing Wi-Fi are not assumed to be factory resets.

**Moving a BLE client:** supported in place without reset. Disconnect the old
client, rediscover by generation-specific name and repeat read-only identity
validation. Moving the battery to a new Wi-Fi router is a different,
undocumented flow; the BLE answer does not establish it. Wi-Fi passphrase
protection is unknown, and the direct BLE flow issues no client credential.

Identity responses, serials, addresses, network configuration and energy
history are private owner/site data. Redact them in logs and never publish them
as fixtures.

## GATT transport

| Role | UUID |
|---|---|
| Service | `0000ff00-0000-1000-8000-00805f9b34fb` |
| Request write | `0000ff01-0000-1000-8000-00805f9b34fb` |
| Response notify | `0000ff02-0000-1000-8000-00805f9b34fb` |

The browser client writes without response; the Home Assistant client lets its
library choose a supported write mode. Live property enumeration was not done
here. Enable notifications before writing. FF00 is shared with unrelated BLE
protocols and is **not** a sufficient discovery matcher.

### Normal frame

| Whole-frame offset | Size | Meaning |
|---|---:|---|
| 0 | 1 | Start `0x73` |
| 1 | 1 | Total length, including start through checksum |
| 2 | 1 | Normal marker `0x23` |
| 3 | 1 | Command |
| 4 | `N` | Payload, `N = total_length - 5`, so at most 250 bytes |
| `4 + N` | 1 | XOR of **every preceding byte**, including start and length |

To encode, form
`73 || (5 + N) || 23 || command || payload`, XOR the entire result, and append
that one-byte XOR. To decode, require at least five bytes, the two header
constants, `frame[1] == len(frame)`, and a matching checksum **before** parsing
payload. Reject truncation and trailing bytes. Use the declared length to bound
fragment reassembly; if multiple normal frames share a buffer, consume exactly
one declared length and handle the remainder separately.

Exact normal-frame vectors:

```text
73 09 23 04 74 65 73 74 4b   # command 04, payload ASCII "test"
73 05 23 03 56               # command 03, empty payload
```

Changing the first vector's final `4b` to `4a` must fail checksum validation.
Changing its length from `09` to either `08` or `0a` must fail length
validation. These are offline vectors, not captured owner data.

## Declared reads

Only these fixed requests are in scope. All have empty payloads.

| Operation | Command | Exact request | Response boundary |
|---|---:|---|---|
| Runtime | `0x03` | `73 05 23 03 56` | Length-selected layouts below; never one fixed schema |
| Identity | `0x04` | `73 05 23 04 51` | Bounded ASCII `key=value` pairs |
| BMS | `0x14` | `73 05 23 14 41` | At least 80 payload bytes; exactly 16 cell positions |
| Network | `0x24` | `73 05 23 24 71` | Bounded ASCII colon-delimited fields |
| Local-API status | `0x28` | `73 05 23 28 7d` | At least three payload bytes; no configuration write |

A read classification comes from public client behavior, not a live permission
test by this project. Do not infer that a command with the same opcode and a
non-empty payload is also a read.

### Identity `0x04`

Require strict ASCII and at most 250 payload bytes. Split on commas and then on
the first `=`; trim whitespace and ignore segments without `=`. Recognized keys
are:

- `type` — device type;
- `id`, `sn`, `mac` — private identifiers, redact by default;
- `dev_ver`, `fc_ver`, `fw` — firmware aliases (the later recognized pair wins
  in the reviewed parser);
- `hw` — hardware revision.

Unknown keys do not shift positions. A synthetic, deliberately placeholder-only
example is:

```text
type=VENUS-E,dev_ver=TEST-FW,hw=V2,id=<site-id>,sn=<serial>,mac=00:00:5e:00:53:01
```

The MAC is from the documentation range; the angle brackets are literal
placeholders, not instructions to collect real identifiers.

### Network `0x24`

Require strict ASCII and at most 250 payload bytes. Split on commas and the
first `:`. Recognize `ip`, `gate` or `gateway`, `mask`, and `dns`; preserve
unknown keys rather than treating the text as fixed columns. Example using only
TEST-NET-1 documentation addresses:

```text
ip:192.0.2.10,gateway:192.0.2.1,mask:255.255.255.0,dns:192.0.2.1
```

### Local-API status `0x28`

Require at least three payload bytes. Byte 0 is `00` disabled or `01` enabled;
reject any other flag as unknown rather than displaying it as disabled. Bytes
1–2 are an unsigned little-endian port. Decode the port regardless of flag and
leave later extension bytes undecoded. Synthetic `01 90 1f` means enabled on
port 8080. Fewer than three bytes is invalid. This decoder never constructs the
dual-use local-API configuration write.

### BMS `0x14`

Reject payloads shorter than 80 bytes before unpacking anything. Every integer
is little-endian and every offset below is a **payload offset**, excluding the
four-byte frame header and final checksum. For payloads longer than 80 bytes,
decode only the established fields; extra bytes do not create a 17th cell.

| Offset | Type | Field | Decode |
|---:|---|---|---|
| 0 | u16 | BMS version | Raw integer |
| 2 | u16 | Voltage limit | raw × 0.1 V |
| 4 | u16 | Charge current limit | raw × 0.1 A |
| 6 | i16 | Discharge current limit | raw × 0.1 A; preserve sign |
| 8 | u16 | State of charge | raw % |
| 10 | u16 | State of health | raw % |
| 12 | u16 | Design capacity | raw Wh |
| 14 | u16 | Battery voltage | raw × 0.01 V |
| 16 | i16 | Battery current | raw × 0.1 A; validate sign on hardware |
| 18 | u16 | Battery temperature | raw °C |
| 20 | 6 bytes | Unmapped flags/counter | No scalar decode |
| 26 | u16 | Error code | Raw code; no safety verdict |
| 28 | u32 | Warning code | Raw flags; individual bits unknown |
| 32 | u32 | Runtime | raw milliseconds ÷ 3,600,000 = hours |
| 36 | 2 bytes | Unmapped field | No scalar decode |
| 38 | u16 | MOSFET temperature | raw °C |
| 40, 42, 44, 46 | u16 | Temperature sensors 1–4 | raw °C |
| 48 + 2×i | u16 | Cell i+1, i=0…15 | raw × 0.001 V; ends at byte 79 |

No temperature, voltage, current, warning or error sentinel is established.
Do not turn an unmapped bit into a protection decision.

The spec carries this wholly synthetic 80-byte payload (not captured battery
telemetry):

```text
d7 00 3b 02 f4 01 84 03 37 00 63 00 00 14 ad 13
fe ff 19 00 00 00 00 00 00 00 00 00 00 00 00 00
80 b0 40 07 00 00 1a 00 18 00 19 00 1a 00 1b 00
1c 0c 1d 0c 1e 0c 1f 0c 20 0c 21 0c 22 0c 23 0c
24 0c 25 0c 26 0c 27 0c 28 0c 29 0c 2a 0c 2b 0c
```

It decodes to BMS version 215, voltage limit 57.1 V, charge/discharge limits
50.0/90.0 A, SOC 55%, SOH 99%, design capacity 5120 Wh, 50.37 V, −0.2 A,
25 °C, runtime 33.8 hours, MOSFET 26 °C, sensor temperatures 24/25/26/27 °C,
and cell voltages 3.100 through 3.115 V in order. Wrapped as command `0x14`,
the complete frame is 85 bytes (`0x55`) and ends in checksum `06`. The full
frame and expected values are in `protocol_details.synthetic_bms_vector` in the
YAML, and the focused test rebuilds them independently.

## Runtime `0x03`: select by payload length

The parser variants are not interchangeable. Below 37 bytes is invalid. Dispatch
as follows; `long_extended` also includes every `long_base` field.

| Variant | Payload length | Fields and confidence |
|---|---:|---|
| `short_tentative` | 37–59 | **Tentative** status flags at 15 (bit 0 Wi-Fi, bit 1 MQTT), output-active at 16, u16 output watts at 20, external-connected at 28. Do not present these as settled offsets. |
| `long_base` | 60–99 | The same reported offsets plus signed i16 low/high temperatures at 33/35, each ×0.1 °C. |
| `long_extended` | 100–250 | Base fields plus the established extended fields below. |

Extended offsets: signed i16 grid/solar watts at 0/2; raw work-mode byte at 4;
u16 product code at 12; u32 daily charge at 14 ×0.01 kWh; monthly charge at 18
×0.001 kWh; daily discharge at 22 ×0.01 kWh; monthly discharge at 26 ×0.01
kWh (not ×0.001 like monthly charge); total charge/discharge at 41/45, each ×0.01 kWh; and u16 power rating at
74 W. Preserve unknown work/product codes rather than inventing an enum.

Do not label runtime bytes `0x6d`/`0x6e` as BLE Lock or DoD. An older app
cross-check instead associates the nearby cluster with pack count, installed
pack mask, 1-based working-pack index and subscription state, but current
firmware and V3 equivalence are unvalidated, so this spec leaves that region
undecoded. Dedicated BLE Lock/DoD commands are excluded controls, not runtime
telemetry shortcuts.

## Deliberately excluded controls and protocols

No executable payload is supplied for:

- charge/discharge/total/AC power limits;
- output, EPS, backup, generator or AC-input settings;
- self-consumption, AI or manual mode changes;
- BLE Lock or depth-of-discharge commands;
- configuration, timer/adaptive, report-interval, meter or local-API writes;
- reboot, reset/default restoration or anything that interrupts loads;
- every OTA activation, handshake, size, data or finish write.

A future implementation must make these advanced and attended, with a
site-specific safety plan and known recovery. It must not bind them to a
generic switch, number or button entity.

**Alternate legacy frames:** other helpers in the browser monitor count length
and XOR differently. They are not interchangeable with the normal builder that
reproduces the vectors above.

**OTA (V2 only):** the cited V2 community code uses the same FF01/FF02 pair
but a 16-bit big-endian length and no ordinary `0x23` position. This spec
records that V2 boundary and no more. V3's OTA transport and frame family are
unknown; do not apply the V2 notes to V3. Package signatures, the
five-byte/40-bit value called a firmware checksum, activation prerequisites,
anti-rollback, final verification, update-mode identity and interruption/error
recovery are unknown. Do not attempt an update from these notes.

**Wired Modbus:** a separate V3 owner installation documents RS485 and Ethernet
Modbus TCP on port 502 from firmware V144. That is another protocol, not a BLE
register map and not proof of V3 BLE compatibility.

## Evidence and remaining work

The November 27 research retained pinned
[`jaapp/ha-marstek-ble`](https://github.com/jaapp/ha-marstek-ble/tree/59ea1c3f0e6f239cecbae7f9024e0dc48c328d89)
and
[`rweijnen/marstek-venus-monitor`](https://github.com/rweijnen/marstek-venus-monitor/tree/489b8c4ad25a19424b347d00e1cddc6742d72b97)
implementations, exact offline vectors, alternate-frame comparisons and the
separate
[`RikMe/marstek_evcc_HA`](https://github.com/RikMe/marstek_evcc_HA/tree/c7da5c18964c266111b064d822425bd475c279e8)
wired example. No raw capture or live operation is claimed.

The next useful evidence is a scrubbed V2/V3 capture with hardware/firmware
versions, GATT properties, direction and complete frame lengths. Validate only
declared reads first. Runtime short offsets, authorization strength, Wi-Fi
setup/reset, BMS sentinels, multi-pack fields, all control readback/recovery and
all OTA security/recovery behavior remain open.

## Manual

- [Marstek Venus E 3.0 user manual — MST-BIE5-2500 (official PDF)](https://cdn.shopify.com/s/files/1/0746/1575/0952/files/43A212010001_BIE5_01_140mmx210mm_120g_80g_VENUS-E_3.0_2025.05.08.29_compressed.pdf?v=1758512012) —
  first-party V3 installation and safety manual linked by Marstek's download
  center; verified as a resolving PDF on November 29, 2026. It is not BLE
  protocol evidence and does not establish V2 behavior.
