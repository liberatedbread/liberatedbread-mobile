# EcoTech Marine Mobius / Radion G6

> **Status**: Spec Available — identify-only, untested on project hardware
> **Protocol**: BLE GATT, with relay over an existing Thread tank mesh
> **Manufacturer**: EcoTech Marine (active)
> **Companion app**: Mobius (`com.c2development.mobius`)

## Overview

This page documents the shared Mobius transport used by EcoTech Marine Radion
lights, VorTech pumps and Vectra pumps, with Radion G6 as the primary target.
It is a clean-room transcription of the pinned public implementations and tests
listed under [References](#references), plus vendor product documentation.
The machine-readable source of truth is
`device-specs/devices/ecotech-mobius.yaml`.

**The current generic consumer cannot safely execute this protocol.** It needs
a dedicated handler for fragment/final GATT channels, CRC-checked attribute
frames, capability enumeration, group selection and token-matched relay.
Accordingly, the spec is `identify_only` and deliberately has no
`protocol_handler`, entities, generic light controls or executable command
`value`/`template` fields. The commands shown below are documentary operations
for a future attended handler, not instructions a generic GATT client may send.

### Models established by the public model table

| Model | Model ID (decimal) | Scope here |
|-------|--------------------|------------|
| Radion XR15 G6 Pro | 179 | Identity and shared transport |
| Radion XR15 G6 Blue | 180 | Identity and shared transport |
| Radion XR30 G6 Pro | 195 | Identity and shared transport |
| Radion XR30 G6 Blue | 196 | Identity and shared transport |
| VorTech MP40w G3 QD | 42 | Shared transport and capture-derived scene vector |
| Vectra L2 | 149 | Shared transport and relay behavior |

The vendor's [Radion G6 page](https://ecotechmarine.com/radion) establishes the
XR15/XR30 Blue/Pro retail family. The numeric IDs come from the public protocol
implementation. Model 195 was observed by the older integration before the
current model table named it.

## Evidence boundaries

- **This project:** no aquarium hardware was contacted, and no raw packet
  capture is held. Offline standard-library tests reproduce the spec's own
  vectors. The spec's overall testing status is `untested`.
- **Public source and decompiled/reported lineage:** the official Android
  bundle 2.27 (versionCode 122) was identified and analyzed during the
  November research. That is reported static-analysis evidence, not hardware
  confirmation. Byte-level declarations here are anchored in the retained
  public/open protocol documents, codecs and tests instead.
- **Third-party hardware reports:** the older public integration reports a live
  tank of two MP40s, three model-195 Radions and a Vectra L2. The newer public
  client reports XR15 G6 and other hardware work and retains capture-derived
  sanitized frame/advertisement tests. These support `verification: reported`;
  they do not make this spec hardware-verified.
- **Manual:** the retained
  [Mobius quick-start PDF](https://ecotechmarine.com/wp-content/uploads/2020/04/Mobius_QSG_033020.pdf)
  resolves and is linked as generic app guidance. It is not an XR15/XR30
  G6-specific hardware manual. No model-specific G6 manual was retained, so no
  reset or commissioning procedure is inferred from it.

## Initial Setup

Direct BLE access needs no Wi-Fi provisioning, cloud account or client
credential. Tank-wide relay and group operations need an **existing** Thread
tank; factory-fresh tank commissioning is not recovered.

| Property | Value |
|----------|-------|
| Setup required for direct BLE | No |
| Method | `ble_direct` on an existing device |
| Tank-wide operations | Existing commissioned tank and current `GroupBitmap` required |
| Passphrase protection | `not_applicable`; no Wi-Fi passphrase in this flow |
| Confidence | Medium — working public implementations, not replayed here |

1. Fully close the Mobius app and other BLE clients.
2. Actively scan for the exact current EcoTech manufacturer payload. **Only
   company ID `0x0202` together with a payload starting with an accepted
   little-endian model ID (`b300`, `b400`, `c300`, `c400`, `2a00`, `9500`)
   automatically selects this spec.** `0x0202` is the Bluetooth SIG's
   assignment to Rigado LLC, the BLE module vendor, not to EcoTech, so the
   company ID alone would also claim unrelated Rigado-based products. The shared local name
   `MOBIUS` and service `01ff0100-ba5e-f4ee-5ca1-eb1e5e4b1ce0` are transport
   documentation, not identity signals, because other Mobius vendors use them.
   The same name/service with another or missing company ID must not select
   EcoTech.
3. Require exactly 23 bytes after company ID `0x0202`. Parse model (`u16 LE` at
   0), one unused byte, device-specific data (`u32 LE` at 3), `pan_id`
   (`u16 LE` at 7) and a 14-byte ASCII serial at 9. Reject other lengths and
   unknown models rather than mixing in older whole-AD-payload layouts.
4. Connect and subscribe to both receive characteristics before sending.
5. Read Model, PrimitiveType and the supported-attribute table. Before any
   tank write, also read `GroupBitmap` and scene capabilities. Unknown models
   or attributes fail closed.

The serial, not the BLE address, is stable identity. Keep serials, real mesh
addresses, tank names, PINs and Thread credentials out of shared logs.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No, reported for the public test tank |
| Security mode | `none` |
| Bonding | `none` |
| PIN | None established |
| One central at a time | Yes, repeated implementation observation |
| One bond at a time | No bond is created |
| Confidence | Medium; not replayed by this project |

There is no pairing-mode button flow. Disconnecting is sufficient to move to a
new controller; there is no bond to unpair. This does **not** establish how to
remove a device from a Thread tank or move it to another tank.

If a device is unavailable, fully close the vendor app and competing clients,
then reconnect to an available tank member. A connected device commonly stops
advertising. Prefer one gateway per tank instead of holding a connection to
every device. Plain unauthenticated test-tank connections do not prove that
every attribute on every G6 firmware is unauthenticated.

## Factory Reset and Rejoin

**Factory reset is unknown.** Reset attribute 6 value 0 is a soft restart, not
a factory reset. The quick-start's power-cycle troubleshooting advice is also
not a reset procedure. The retained evidence does not say what a factory reset
clears or how to recover tank membership, so the spec offers none.

**Controller rejoin needs no factory reset:** disconnect the old client,
validate the same model/serial from the new controller and reconnect. Re-read
the current group and mesh data instead of reusing another tank's cache.
Joining a new tank, replacing its Thread credential or changing its PAN has no
established in-place procedure.

## BLE Service and Fragmentation

| UUID | Role | Properties |
|------|------|------------|
| `01ff0100-ba5e-f4ee-5ca1-eb1e5e4b1ce0` | Mobius service | — |
| `01ff0101-ba5e-f4ee-5ca1-eb1e5e4b1ce0` | RX_DATA: non-final response fragment | Notify |
| `01ff0102-ba5e-f4ee-5ca1-eb1e5e4b1ce0` | RX_FINAL: final response fragment | Notify |
| `01ff0103-ba5e-f4ee-5ca1-eb1e5e4b1ce0` | TX_DATA: non-final request fragment | Write without response |
| `01ff0104-ba5e-f4ee-5ca1-eb1e5e4b1ce0` | TX_FINAL: final or sole request fragment | Write without response |

Subscribe to both RX channels first. Build a complete frame, split it into
chunks of **at most 20 bytes**, write every non-final chunk to TX_DATA and the
last chunk to TX_FINAL. A one-chunk frame goes only to TX_FINAL. Receiving is
symmetric: append RX_DATA, append RX_FINAL, then validate one complete frame
before clearing the buffer.

Twenty bytes is the common baseline that needs no larger-MTU assumption. The
two public implementations differ on larger writes (ATT MTU minus 5 versus
minus 3), so this spec does not claim a larger rule. Serialize each request and
its response wait per connection; interleaved fragments corrupt the shared
reassembly buffer and fail CRC.

## Frame and CRC

All multibyte integer fields are little-endian unless stated otherwise.

| Offset | Size | Field |
|--------|------|-------|
| 0 | 1 | Magic `0x02` |
| 1 | 1 | `opGroup` |
| 2 | 1 | `opCode` |
| 3 | 2 | `messageId:u16` |
| 5 | 2 | Reserved/group/flags |
| 7 | 2 | `dataLength:u16 = N` |
| 9 | N | Payload |
| 9 + N | 2 | CRC-16, stored little-endian |

Minimum frame length is 11 bytes. Require exact `N + 11` length, correct magic
and valid CRC; reject truncation and trailing data. Ordinary requests use
opGroup `0xde`; direct confirms use `0xdf` and echo opcode/message ID.
`0xce`/`0xcf` are unused by the current public client. `0xbe`/`0xbf` are
associated with firmware update, but no QOTAP payload is documented.

| Opcode | Meaning |
|--------|---------|
| `0x17` / `0x1c` | Get attribute, narrow `u8` / wide `u16` index-count-length |
| `0x18` / `0x1d` | Set attribute, narrow / wide |
| `0x19` | CoAP relay request |
| `0x1a` | CoAP relay indication |
| `0x20` / `0x25` | Supported attribute elements, wide / narrow count-index |
| `0x29` | Get supported opcodes (reported; not needed by the tested narrow path) |

CRC is **CRC-16/CCITT-FALSE**: polynomial `0x1021`, initial value `0xffff`, no
input/output reflection and no final XOR. It covers bytes 1 through the last
payload byte, excluding magic and the stored CRC. The standard check is
`CRC("123456789") = 0x29b1`, stored as `b1 29`.

The first payload byte of every C2CI confirm is status. Nonzero status means
failure; do not decode subsequent blocks as values. Important statuses include
0 (success), 7 (unsupported attribute), 20 (invalid range), 21 (invalid size)
and 255 (entry/opcode not found). The YAML carries the complete reported table.
An older implementation observed two unknown trailing bytes after a Set status;
neither those bytes nor success prove a group-wide effect. Read state back.

## Attributes and Capabilities

Narrow Get payload is `attrId:u16 + index:u8 + count:u8`; the wide form uses
`u16` index/count. Narrow Set adds `elementLength:u8` and `count × length`
bytes; wide uses `u16`. Multiple Get triplets can be concatenated. An
unsupported attribute can fail the whole batch, so enumerate first.

Supported-attribute enumeration has an empty request payload. Try opcode
`0x20` (wide), falling back to `0x25` (narrow) **only when `0x20` returns
EntryNotFound (255)**. A timeout or another error does not authorize fallback.
Responses contain attribute IDs and their accepted indexes. Filter subsequent
reads and every Set against that device-specific table. One attribute may
return multiple blocks, each with its own start index; preserve those indexes
when merging.

Nested responses require their own bounds checks after outer CRC validation:

- Empty payloads are malformed. A nonzero status fails the operation and any
  remaining bytes are opaque error context, never attribute values.
- A successful Get block requires a complete `2 + 3 × width` header and exactly
  `count × elementLength` value bytes. Reject overflowing products, truncated
  headers/values and every trailing byte.
- A successful capability entry requires a complete `2 + width`
  attribute/count header and exactly `count × width` index bytes. Width is 2
  for `0x20` and 1 for `0x25`. Require complete consumption with no trailing
  data.

The independent tests include narrow and wide multi-block Gets and both
capability widths, plus truncation, overflow, trailing-data and nonzero-status
cases.

| ID | Attribute | Declared use |
|----|-----------|--------------|
| 1 / 2 | FirmwareVersion / HardwareRevision | Indexed identity lists; preserve returned indexes and element widths |
| 3 / 4 / 5 | SerialNumber / Model / Name | 14-byte ASCII serial, `i16` model, NUL-padded UTF-8 user name |
| 6 | Reset | `u8` value 0 = soft restart only |
| 8 | PrimitiveType | 1 = VisualV1 light, 4 = VorTechV1, 5 = VectraV1 |
| 104 | OperationState | Value 3 = Schedule; tank-group scene cancel |
| 108 | GroupBitmap | Exact-eight-byte `u64` bitmap used to derive tank group |
| 200 / 201 | IsClockSet / Epoch | Clock read-back and `u32` Unix seconds |
| 400 | ConfiguredScenes | Read common ID/timeout/name prefix only; primitive stays opaque |
| 401 / 402 / 403 | CurrentScene / SceneTimeout / SceneTimer | Scene ID/duration, total seconds, remaining seconds |
| 1001 / 1005 | NetworkedThreadDevices / MeshLocalAddresses | Peer list and gateway mesh address |
| 2101 / 2128 | ShortAddress / MLPrefix | Thread addressing where supported |

For `NetworkedThreadDevices`, accept only exact 28-byte entries with a
nonempty printable ASCII serial after trailing NUL stripping. Skip all-zero
entries, wrong lengths, invalid serials and serial `00000000000000` **even
when interface, age or model bytes are nonzero**. Only then construct an
address from the exact-eight-byte mesh prefix and interface ID and
de-duplicate by validated serial. Skipped entries never produce peers.

No brightness, color-channel, `Intensity` or `PhysicalValues` layout is
inferred. Public mappings conflict or are explicitly unresolved, so there are
no corresponding entities. Scene creation/editing and schedule primitives are
also outside this spec.

### Reserved Group Field

Reserved byte 0 bits 0–1 are the FSCI instance (zero here); bits 2–7 hold the
group. Group 0 addresses only the connected/target device, group 1 addresses
the whole mesh, groups 2–31 are tank groups and groups 32–63 are light schedule
subgroups. Reserved byte 1 bit 0 is `doNotRespond` and bit 1 is `superuser`;
both remain zero for these operations.

Derive the tank group only from an exact-eight-byte `GroupBitmap`: find the
lowest set bit among bitmap bits 1–30 and add one to its position. Encode
reserved byte 0 as `(instance & 3) | (group << 2)`. The captured group-2
example therefore uses `08 00`, but group 2 is **not** a constant.

Abort scene, All Off, schedule-resume and restart writes when the bitmap is
missing, unsupported, empty, the wrong length, or has no set bit in positions
1–30. This includes bit-0-only and light-subgroup-only masks. Never substitute
group 1, captured group 2, another tank's cached group, or the pinned library's
unknown-mask group-1 fallback. Group 1 means every mesh device; only the clock
operation deliberately uses it.

## Documentary Tank Operations

Every operation in this table is `advanced`, attended and non-executable by the
generic consumer. None is a discovery probe, generic light action or
unattended locate. Do not blindly retry a possibly applied write.

| Operation | Set payload | Group | Required boundary and recovery |
|-----------|-------------|-------|--------------------------------|
| Start scene | Attribute 401, one element `scene_id:u16 + duration:u16` | Derived tank group | Enumerate scene ID and confirm duration with owner. Zero reuses previous SceneTimeout; it is not infinite/default. Cancel with Schedule and read back. |
| All Off | Attribute 401, `03 00 00 00` (scene 3, duration 0) | Derived tank group | Can stop every pump and light. Require explicit confirmation and scene support; resume schedule for recovery. Never use as locate. |
| Cancel scene / resume schedule | Attribute 104, `03` | Derived tank group | Can immediately change all equipment to scheduled behavior; confirm target and verify state. |
| Set clock | Attribute 201, current Unix `u32` | **1** | Read current clock/time zone and confirm controller time; send once and read back Epoch/IsClockSet. |
| Restart tank | Attribute 6, `00` | Derived tank group | Soft-restarts the tank and drops gateway. Wait/rediscover; never use as automatic retry or factory reset. |

Built-in scene IDs reported publicly are 1 Feed Mode, 2 Battery Backup,
3 All Off, 4 Color Cycle, 5 Disco, 6 Thunderstorm, 7 Cloud Cover, 8 All On and
9 All 50. ID 0 is an unused slot, not a startable scene. User-created IDs must
be enumerated. Starting any scene is advanced because a tank can include pumps,
not only lights.

Attribute 7 is called Identify upstream, but its duration, target and
self-termination behavior are not established. No Identify or other actuation
is exposed as a one-tap locate.

## Thread / CoAP Relay

Use a direct frame for the connected gateway. For another mesh peer, wrap a
complete ordinary request in an outer `0xde`/`0x19` frame. The client needs no
Thread radio, but it does need the target's validated mesh address.

Relay request payload:

| Offset | Size | Value |
|--------|------|-------|
| 0 | 16 | Target mesh IPv6, **all 16 bytes reversed** |
| 16 | 4 | Client token `i32 LE` |
| 20 | 2 | Method `i16 LE = 1` (GET, even for an inner Set) |
| 22 | 2 | Complete inner frame length `i16 LE` |
| 24 | 1 | Request type 0 (confirmable) |
| 25 | N | Complete inner request, including magic and CRC |

The outer `0xdf`/`0x19` gateway confirm is not the peer's answer. The answer
arrives separately as `0xdf`/`0x1a`; match it by **token**, not outer message
ID. Its payload has the same 25-byte header except the first address is the
source in wire order (**not reversed**) and method is replaced by response
code. Only the request address is reversed.

Decode `inner_length` as **signed** `i16 LE`, reject negative values, and
require total payload length `== 25 + inner_length` exactly. Reject truncated
inner data and trailing bytes. A response code of at least 400 may validly
carry an empty inner payload; report that CoAP error without attempting inner
CRC/FSCI parsing. `ProxyingNotSupported = 512` is an explicit exception to the
usual class × 100 + detail rule—RFC 5.05 would be 505. Successful responses
and nonempty error responses still require a complete valid inner frame and
FSCI status; an empty success or malformed nonempty inner payload is rejected.

For a read-only relay, wait 5 seconds and resend the **same CoAP payload and
token** once, but allocate a **fresh outer message ID** and rebuild the outer
frame/CRC. Accept a late response to either send by token during the second
wait; the outer frames are not byte-identical. Do not blindly retry an advanced
Set. A relayed Set reaches one target; group writes are a different mechanism.

One XR15-through-MP40 case succeeded at about 1.05 KB and failed at about
2 KB. Those are observations, not protocol limits. An oversized reply can look
like an unreachable peer, so split reads instead of inventing a maximum or
declaring the device offline. No mesh-rebuild command is recovered.

## Firmware Update

A public helper can query cloud firmware metadata, but it does not install
firmware. QOTAP framing, the complete update-service UUID and characteristics,
image signing, installation, update-mode identity and rollback/recovery are
unknown. The older research records only prefix `01ff5550-…` and deliberately
leaves that service alone. No full UUID or firmware command is inferred here.

## Offline Test Vectors

`scripts/test_ecotech_mobius_spec.py` independently transcribes the CRC, frame,
Get/Set, nested response, peer, fragmentation and relay rules using the
standard library. It includes:

- CRC known answer `123456789 -> 0x29b1`.
- Exact Get Model, message ID 2:
  `02 de 17 02 00 00 00 04 00 04 00 00 01 a5 aa`.
- Exact sanitized capture-derived VorTech Feed Mode Set, message ID 12 and
  group 2:
  `02 de 18 0c 00 08 00 09 00 91 01 00 01 04 01 00 00 00 f6 b1`.
- Positive sanitized EcoTech and negative other-vendor/missing-company
  discovery cases; shared name/service cannot activate the spec.
- Narrow/wide multi-block Gets and both capability widths, plus truncated
  headers, overflowing counts, trailing data and nonzero statuses.
- Valid, malformed and no-eligible-bit `GroupBitmap` cases and exact peer
  filtering, including nonzero-metadata entries with serial
  `00000000000000`.
- Synthetic relay content and empty-512-error responses using documentation-
  only address `fd00::ff:fe00:1234` and invented token `0x01020304`, signed-
  length/trailing rejection, and retry frames with the same CoAP payload/token
  but fresh outer message IDs 9 and 10.
- Fragment routing and assertions that no generic consumer bytes, entities or
  unattended locate are available.

The captured Set contains no serial, address or credential. Its group 2 is
example data, and it is not a project-run Radion G6 test.

## Remaining Unknowns

- Factory commissioning, factory reset and moving devices between tanks.
- Brightness/channel/`Intensity`/`PhysicalValues` layouts and all safe generic
  light/sensor bindings.
- Scene primitive and schedule-write formats.
- Complete firmware-update transport and recovery.
- Larger-than-20-byte ATT writes, universal batch/relay size limits and the
  remaining model/firmware-specific authorization behavior.
- Project-run direct and relayed G6 reads, scene/clock/restart behavior and a
  safe self-terminating locate operation.

## References

- [python-mobius protocol implementation](https://code.r3pek.org/r3pek/python-mobius),
  retained at commit `6199f65dd054dbf4e8f4bb2848eb7c58d45bdebcf1d43a88818a2d85fb754e12`.
- [FullStack Systems EcoTech Mobius implementation](https://github.com/denov/home-assistant-ecotech-mobius/tree/da45853116a6fe925b1d10f40ce87565bdf3c25d),
  retained at the linked commit.
- [Reverse engineering EcoTech Mobius Bluetooth](https://fullstacksystems.com/post/reverse-engineering-ecotech-mobius-bluetooth).
- [EcoTech Marine Radion G6](https://ecotechmarine.com/radion).
- [Mobius quick-start guide (PDF)](https://ecotechmarine.com/wp-content/uploads/2020/04/Mobius_QSG_033020.pdf),
  generic app guidance verified to resolve on November 29, 2026.
