# xTool O1 Omni (DT002)

> **Status**: Spec Available (identify-only; untested here)
> **Protocol**: Encrypted UDP discovery + TLS WebSocket RPC with CRC-framed JSON
> **Manufacturer**: xTool / Makeblock
> **Manufacturer Status**: Active

## Overview

The O1 Omni is a UV/DTG printer using xTool's V2 local protocol on Wi-Fi and
USB-network links. Discovery and control stay on the LAN after setup. The public
`ha-xtool` implementation and its author's live O1 evidence establish the
transport, button pairing, telemetry and two write families. This project did
not connect to a printer.

The confirmed profile reads identity, environment, doors/lid, consumables,
tasks, configuration and state/alarm pushes. It writes only fill-light on/off
and purifier on/off, which were read back on firmware `40.101.015.01.ht9`.
Print submission and other writes remain outside that profile.

## Hardware and applications

| Property | Value |
|----------|-------|
| Model / discovery code | O1 Omni / `DT002` |
| Printhead | Epson F1080, UV-LED curing |
| Variants | Single UV, Dual UV, UV + DT; ink roads and modes depend on SKU |
| Maximum print resolution | 720 × 1440 dpi; CIS/vision 1440 × 1200 dpi is separate |
| Desktop app | xTool Studio 1.12.8, DT002 module 0.8.6 |
| Android app | `com.makeblock.xcs` 2.2.1 (469); O1 resources download on demand |

## Initial setup and pairing

Factory Wi-Fi onboarding remains a vendor-app task. For local control:

1. Discover the printer and open
   `wss://<address>:28900/websocket?id=<fresh-ms-id>&function=instruction`.
2. Send `GET /v1/user/parity` with `userID:"mk-guest"`, the public WS-V2
   `userKey`, the local IANA timezone and the stored permanent token, or an
   empty token on first use.
3. If it returns `406`, press the printer button within about 15 seconds and
   poll `GET /v1/user/auth-status` once per second.
4. Code 0 supplies `token` and `sessionToken`. Store the permanent `token`
   securely by printer serial, and add `sessionToken` to every later request in
   that connection.

Code `410` means the button window expired; `409`/`503` means blocked. While
another client is pairing, `SecureConfirm` means send only the heartbeat: an
ordinary request from another client made O1 fail the pending pairing with 503.
Do not press the button before parity asks for it.

**Rejoining:** reuse the permanent token after ordinary reconnects and repeat
button pairing if it is rejected. Wi-Fi re-provisioning uses the vendor app.
Deleting a client token is not a factory reset.

**Factory reset:** no O1-specific procedure or effect on Wi-Fi, projects and
permanent tokens is established. Re-pair after reset or token rejection; do not
borrow another xTool model's reset sequence.

## Encrypted discovery

Send the `deviceFind` request to all four groups and correlate the encrypted
response by `requestId`:

| Group | Port | TTL |
|---|---:|---:|
| `224.0.0.251` | 5353 | 1 |
| `224.0.0.252` | 5354 | 1 |
| `239.0.1.251` | 25353 | 4 |
| `239.0.1.252` | 25354 | 4 |

Manual-IP unicast uses ports `25353` and **`25454`**. Requests are AES-256-CBC
with PKCS7 and a random 16-byte IV prepended. The public protocol constants are
`makeblockmakeblockmakeblock-2025` for request encryption and
`makeblocsdbfjssjkkejqbcsdjfbqlla` for response decryption; `data.key` carries
the latter. These are fixed discovery constants, not account credentials.

Require `deviceCode:"DT002"` or `deviceName:"xTool Omni Printer O1"`, then
retain `deviceSn`/`deviceId` privately for identity and pairing. Multicast
responses need receive sockets on all four groups; Docker/NAT and multi-NIC
setups can otherwise silently lose them.

## WS-V2 transport

The instruction socket carries binary messages. Each JSON payload has a
10-byte header:

```text
BA BE | payload_length:u24be | protocol/CRC flags:u8 |
payload_crc:u16be | header_crc:u16be | JSON payload
```

Instruction JSON uses protocol type 4 with CRC enabled. Both checksums are
CRC-16/ARC (reflected `0xA001`, initial zero, no final XOR); the header CRC
covers bytes 0–7. Buffer arbitrary WebSocket splits and coalescing, validate the
header CRC before waiting for the declared payload, then require the payload
CRC. Advance one byte after a bad record instead of discarding the rest. Raw
JSON text frames are ignored by the printer.

RPC requests carry `type:"request"`, an HTTP-like `method` and `url`, `params`,
`data`, epoch-millisecond `timestamp`, an incrementing `transactionId` below
65500, and the session token. Responses correlate by top-level or nested
`transactionId`. Every three seconds send `/v1/user/ping` with fixed ID 65510;
close after 11 seconds without its response.

The device certificate is self-signed. The reference client disables
verification; an independent client should use owner-approved
trust-on-first-use and reject later changes. A separate third-party utility
also demonstrates that certificate pinning is practical.

### Read routes

All are `GET` RPC calls on the instruction channel:

| Route | Data |
|---|---|
| `/v1/platform/device/machine-info` | Identity, SKU and MR536/Motion/Printer/Scan controller firmware |
| `/v1/project/device/peripheral-status` | Front/rear doors, lid, filter and pallet; door/lid true means open |
| `/v1/project/device/ink-tank` | Both ink roads, serials, full/remaining ml, levels and white stirring |
| `/v1/project/device/maintenance-tank` | Moisturizing and waste tanks; waste level 2 means full |
| `/v1/project/device/temp-humity` | `temp` in °C and `humity` in %RH; spelling is intentional |
| `/v1/project/device/printer-head-param` | Per-head ink road/type, temperature in °C and work state |
| `/v1/project/task/list` | Active/history tasks, passes and processing/estimated seconds |
| `/v1/project/device/config/all` | Lifetime counters/settings; `data` is a JSON string, not an object |
| `/v1/project/device/fill-light` | On/off, auto-off, remaining seconds and suppression |

Cartridge colour comes from `serial[6:8]`: `U` UV or `D` DTG, then
C/M/Y/K/W/S/V/F for cyan, magenta, yellow, black, white, white, varnish and
moisturizing fluid. With valid volumes, remaining percent is
`remain_ml / full_ml * 100`, clamped to 0–100 and rounded to one decimal. Empty
slots have no percentage. Serials are owner identifiers, not fixture material.

State, alarm and peripheral updates use `REPORT`; task updates use `NOTIFY`;
job-process records use `NOTIFY-RECORD`. A process pause followed by
`/v1/project/clean/start` within about two seconds is an automatic maintenance
pause, not a user pause. Preserve unknown state names instead of mapping them
to idle.

### Confirmed writes

Only these four are in the bounded write profile on `40.101.015.01.ht9`:

| Operation | Request |
|---|---|
| Fill light on | POST `/v1/project/device/fill-light`, `{"action":"on"}` |
| Fill light off | POST `/v1/project/device/fill-light`, `{"action":"off"}` |
| Purifier on | PUT `/v1/platform/device/config`, `{"airPurifierSpeed":500}` |
| Purifier off | PUT `/v1/platform/device/config`, `{"airPurifierSpeed":0}` |

Avoid fill-light changes during `Scan`, `Measure` or `Calibration`, and verify
purifier settings through `config/all`. Job START/PAUSE/RESUME/CANCEL,
sleep-wakeup, beep, auto-off and offline-print settings are source-reported but
not confirmed with read-back.

A separate utility contains `/v1/device/ink_tank/set_volume`,
`/v1/device/ink_tank/set-info`, `/v1/device/moisture_tank/debug_write` and
`/v1/project/print/start-offline`. Those compiled routes are not proof of stock
firmware acceptance, safe cartridge-serial changes or an independent print
pipeline, and are deliberately not commands here.

## App parameter limits versus hardware support

DT002 0.8.6 exposes UV, grating, rotary, roll, DTF and DTG schemas;
`DTF_ROLL_PRINT` is hidden. General relief is 0.1–7 mm, but texture caps at
3 mm, rotary at 5 mm and roll at 1 mm. Roll canvas fields allow 100–325 mm wide
and 15–15000 mm long; the 15 m field limit is not a physical-roll rating.
Curing power is 0–100 UI units, default 50, not established watts or percent.
These are static app constraints, not proof every firmware accepts them.

An `.xs` project is an editable ZIP with project/settings/canvas/artwork JSON
and images. PRX/PRN are separate print-export formats whose writer and transport
remain unimplemented here.

## Firmware

The public update API offered O1 API version `40.101.015.09`, package V0.15.9.
The 272,212,486-byte ZIP has SHA-256
`86c11b591ceb7ed0f0199080cf5f83de30977a23dedefb25df24a34878c73618`.
Its ZIP CRC and four inner module MD5 checks passed. The package contains
MotionController, MR536, PrinterController and ScanController modules. No image
was installed or accepted by a device, and signing, rollback and power-loss
recovery remain unknown.

## References

- [ha-xtool implementation and live O1 protocol record (pinned)](https://github.com/thecodingdad/ha-xtool/tree/b9ed34eeb9eb7b562e5eaab8c8570527eaa4304c)
- [xTool O1 Omni user manual](https://support.xtool.com/article/3084)
- `research-notes/xtool-o1-omni.md` — clean-room evidence split, synthetic
  vectors and the boundary between live, app-derived and unverified facts.

## Contributors

- @thecodingdad — public WS-V2/O1 implementation and live O1 protocol evidence.
