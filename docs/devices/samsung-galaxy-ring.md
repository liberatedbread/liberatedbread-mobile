# Samsung Galaxy Ring (SM-Q509, bounded second client)

> **Status**: Spec Available (untested here; identify-only)
> **Protocol**: BLE GATT, Samsung Accessory Protocol subset plus standard Heart Rate
> **Manufacturer**: Samsung Electronics
> **Manufacturer Status**: Active

## Scope and evidence boundary

This entry covers only the independently live-validated **SM-Q509 running
Q50XWWU2AZA4**: double-pinch events, their enable/disable exchange, one battery
report, and standard live heart-rate notifications. The machine-readable source
is `device-specs/devices/samsung-galaxy-ring.yaml`; no ring was driven by this
project.

The independent README lists SM-Q500, SM-Q508 and SM-Q509 as a compatible
family. Only SM-Q509 has retained model/firmware-specific live validation here.
Do not extend the commands to the other models, other firmware, or later rings
merely because the advertised name matches.

Evidence combines the pinned public RFC's reported live validation, the MIT
client and battery/session notes, and the completed `RESEARCH.md` /
`protocol-verification.log` review. The completed report and log are
**static/offline-only**: no app was executed, no device, radio, account or cloud
was contacted, and no raw PCAP/btsnoop was retained. The spec is therefore bare
`untested`, with reported per-fact evidence rather than `capture-verified`.
The pinned community source contained no upstream test tree; this repository's
tests independently transcribe the resulting rules with synthetic values and
explicitly identified public protocol vectors.

## Setup, bonding, and recovery

Official Samsung provisioning is a prerequisite. Keep the Galaxy Wearable/Ring
software and its OS Bluetooth bond installed and working. The validated path is
a **second GATT client alongside the official app**, not a replacement
onboarding flow.

1. Confirm the exact model and firmware in the official software.
2. Select the already bonded LE device whose name begins `Galaxy Ring (`. The
   suffix identifies a unit and is not a protocol constant.
3. Connect and discover GATT. Confirm the Data Service and characteristic
   properties below before any write.
4. Enable the Data notification CCCD. Optionally subscribe to standard Heart
   Rate Measurement. Do not reproduce the vendor's account/configuration burst.
5. Use only an explicit, finite gesture window; disable and disconnect when it
   ends.

**Factory reset / fresh onboarding:** not established. Reset opcodes in the
broader RFC are not an owner-verified reset procedure and are excluded. Do not
forget the bond or reset the ring just to reconnect a second client.

**Rebinding:** reconnecting works while the original provisioning and host bond
remain intact. Ownership transfer, pairing-mode entry, unpair, and moving to a
new phone are outside this entry.

## GATT endpoints: properties decide roles

| Purpose | Service / characteristic | Reported properties |
|---|---|---|
| SAP messages | `00001b1b-0000-1000-8000-00805f9b34fb` | Data Service |
| Ring to client | `797ae4e9-2e58-4fe8-b48d-b5c79599fb9b` | Read + Notify (`0x12`) |
| Client to ring | `63e30bad-4206-4596-839f-e47cbf7a4b5d` | Write Without Response (`0x04`) |
| FOTA, declarative only | `00001b1a-0000-1000-8000-00805f9b34fb` | Same characteristic pair; read-only listing, no commands |
| Live heart rate | `0000180d-0000-1000-8000-00805f9b34fb` / `00002a37-0000-1000-8000-00805f9b34fb` | Notify |

Live validation corrected earlier reversed TX/RX labels. Within the Data
Service, select the unique Write-Without-Response characteristic and the unique
Read+Notify characteristic, then **verify their expected UUIDs and stop on any
mismatch**. Do not select by historical labels, reuse capture handles, or
accidentally choose the same characteristic UUIDs on the sibling FOTA service.

## SAP framing and channel 22 gestures

For the ordinary channel-11/22 messages covered here, each direction begins
with the channel octet twice, followed by a one-byte header. Header bit 7 is
variable/fixed format, bit 6 is response, and bits 0–5 are the channel-scoped
message ID. Missing or mismatched channel octets are invalid. The separate
source-`<1` handshake path has **no envelope** and is excluded; do not reuse
this ordinary-channel parser for it.

SAP parameter widths and types are **schema-driven by message definition**, not
per-parameter wire type tags. A schema-free generic variable-message decoder is
not supplied. Health records and executable fragmented transfer are out of
scope.

| Operation | Wire bytes / shape |
|---|---|
| Enable gestures | `16 16 00` |
| Disable gestures | `16 16 01` |
| Enable response | `16 16 40 00 <status>`; `01` is success |
| Disable response | `16 16 41 01 <status>`; `01` is success |
| Double-pinch event | `16 16 02 <counter_le32>` |

Write commands to the Write-Without-Response endpoint after enabling Data
notifications. Require an event to be exactly seven bytes on doubled channel
22 with header `02`. Reject truncation, trailing bytes, wrong channels, and
response/variable forms; do not impose any reserved-byte or zero-padding rule
on the counter.

Offsets 3–6 are one unsigned **uint32 little-endian** event counter. Thus
`16 16 02 01 02 03 04` decodes to `0x04030201` (`67305985`), while
`16 16 02 08 00 00 00` decodes to 8. The older RFC big-endian description is
superseded by current parser/offline evidence. Wraparound and reconnect/reset
behavior remain unknown, so do not use the counter as a durable globally unique
event ID. Incidental handling can cause false-positive pinches.

A disable response not requested by this client is external power management.
End the current window and **do not immediately enable again**. Only a new,
intentional bounded window may enable detection later.

## Power policy is mandatory

Gesture detection keeps the IMU sampling and can materially increase drain.
The upstream live debug session combined gestures, active probing, and a second
BLE connection; its drain is not a normal-wear estimate, but it is not evidence
that always-on detection is free.

- Enable only for a genuine bounded trigger window. Arm the absolute deadline
  **at service-window creation before connecting**, not after a successful
  enable; request low-power BLE where supported.
- The reviewed client uses an **eight-hour persisted cap** for forgotten,
  manual, or stuck sessions. Reconnects, repeated activations, and pinches do
  not extend that deadline; at expiry it disables gestures and stops.
- Its implementation renews the cap only when a genuine configured trigger is
  still active. Thus it is not an unconditional eight-hour limit on every
  trigger session. Do not turn that exception into indefinite enablement.
- At normal stop or deadline, send disable if this client enabled gestures and
  the link is usable, then disconnect even if that write cannot complete.
- This is not a find-ring mechanism. No entity, generic command, or unattended
  `locate` binding is declared; the spec is `identify_only` until a dedicated
  SAP/session handler exists.

## Battery and standard heart rate

The validated unit did not expose the standard Battery Service. Three request
forms must remain distinct:

| Form | Wire bytes / shape | Evidence boundary |
|---|---|---|
| OpenRing message-3 battery sync | `0b 0b 03` | **Validated for OpenRing's bonded second client**; retain this bare community probe |
| Stock message-3 sync with parameter `0x20` | `0b 0b 03 20 <status>` | Current stock static/offline evidence; no second-client claim |
| Stock bare message-2 battery-info request | `0b 0b 02` | Separate stock request; no second-client claim |

For the bounded OpenRing path, request the report with bare `0b 0b 03` on the
Data write endpoint. Accept report header `02` or response-form `42` on doubled
channel 11, followed by complete parameter/value pairs:

| Parameter | Meaning |
|---|---|
| 5 | Ring battery, unsigned 0–100 percent (required) |
| 6 | Ring charging: 0 false, 1 true |
| 7 | Cradle battery percent; `ff` means absent |
| 8 | Cradle charging; `ff` means absent |

Reject odd/truncated pairs, duplicate parameters, missing/invalid ring battery,
and invalid booleans. Preserve unknown pairs without interpreting them. The
spec's synthetic example decodes to 57% ring battery, not charging, with both
cradle fields absent; it is not a captured measurement.

Standard Heart Rate Measurement needs no proprietary Channel 10 request. The
validated dialect used flags `06` (uint8 BPM, contact supported and detected)
and four trailing zero octets. The independent parser also implements the
standard uint16 BPM, Energy Expended, and RR-interval fields in little-endian
order. RR intervals are units of 1/1024 second. Reject truncation, reserved
flag bits, odd RR data, and nonzero unparsed padding. Synthetic vectors use
invented values only. These readings are consumer telemetry, not a diagnosis,
treatment input, or medical alarm.

## Declarative FOTA only

A `firmware_update` feature records `vendor_ble` over service
`00001b1a-0000-1000-8000-00805f9b34fb`, with reported evidence. Image
authentication, update-mode identity and entry, second-client behavior, and
interrupted-update recovery are **unknown**. The service and its two
characteristics are listed read-only; there are no update commands or upload
flow.

The reported stock transport uses a two-byte channel envelope plus a six-byte
inner large-data header: message ID, flags/window, and little-endian uint32
chunk number. At MTU 498, ATT payload 495 rounds down to 492, leaving a
**484-byte body** after those eight overhead bytes—not 487. Channel 21 performs
NET CRC exchange/transfer before AP declaration/transfer. NET CRC covers the
header-selected region: read big-endian bytes 12–15, subtract 176 when above
176, then CRC from offset 512 for that length. It is not automatically a
whole-file CRC or proof of image authentication. These are static/offline
facts, not a second-client updater.

## Explicit exclusions

No health-history sync, health-record layout, SpO2/HRV/temperature/sleep/stress
sync, raw recording, debug/shell/log access, find-device channel, factory-reset
command, or executable firmware-update implementation is claimed. The RFC and
offline report discuss more surfaces; their presence is not second-client
validation.

## Second service in the Galaxy Wearable app

The Galaxy Wearable app also names service `79d34772-bc93-4360-8244-42b50a4a2b27` with write
characteristic `2fb6a5aa-1219-4129-bc97-dd4df70613cd` for the ring. It is probably used during official
setup. SamsungOpenRing lists it on a real ring. We do not know its messages, so do not write to it.

## References

- [Official SM-Q509 support and manual downloads](https://www.samsung.com/hk_en/support/model/SM-Q509NZSATGY/)
- [Pinned RFC-SGR-001](https://github.com/TheVellichor/SamsungOpenRing/blob/567c973c99e287f287d4ee0fd1fbe8a58b200934/docs/RFC-SGR-001-Samsung-Galaxy-Ring-Protocol.md)
- [Pinned SamsungOpenRing implementation](https://github.com/TheVellichor/SamsungOpenRing/tree/567c973c99e287f287d4ee0fd1fbe8a58b200934)
- [Battery and session-policy notes](https://github.com/TheVellichor/SamsungOpenRing/blob/567c973c99e287f287d4ee0fd1fbe8a58b200934/docs/BATTERY.md)
- Independent checks: `tests/test_samsung_galaxy_ring_spec.py`
