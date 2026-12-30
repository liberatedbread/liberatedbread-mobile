# eufyMake E1 — local P2P control plane (observed)

Clean-room research note. Companion to
[`eufymake-e1-cloud-login.md`](eufymake-e1-cloud-login.md): that note covers the
cloud account login and the per-device-key (DSK) provisioning, recovered by
**static** inspection. This note covers the **local control plane** — the
command/reply vocabulary, the on-wire framing, the status model, the print-job
container and the maintenance/motion commands — recovered by **observing live
sessions** on an owner's own printer.

## Provenance and clean-room scope

The facts here were read from the **already-decrypted plaintext** at the
application's own crypto and P2P-SDK boundary on the owner's PC (a logging shim
in place of the shipped libraries), while the owner drove their own eufyMake E1
(internal model `V8260`, firmware `4.0.x`) from Anker Make Studio `5.2.1`. Four
short sessions covered a camera scan, a flatbed photo print, a relief-texture
print, a high-quality white-choke print, and a full round of maintenance
(cleans, white-ink recovery, jog, a built-in test print, a cartridge swap).

What is recorded below is **derived facts only**: the integer command
vocabulary, the message/framing structure, and the meaning of fields. What is
**not** recorded, per the clean-room rules: the owner's account/user id, the
printer serial, any session key, DSK or token, the LAN address/MAC/hostname of
the owner's network, the specific cartridge serials and dates, and the contents
of the printed design or the alignment photo. Those stay in the owner's private
capture; only the structure around them is written here. No vendor binary was
decompiled and no vendor class/method names are used — roles are paraphrased.

**Confidence.** The framing, the channel split, the status model, the command
vocabulary and the print-job container are **observed** directly in live
traffic — a real upgrade on the static note, where the whole control surface was
`reported`. The capture host was logged in to the cloud, so this note does **not**
re-establish the cloud-free bootstrap; that remains as the cloud-login note
leaves it. Items marked *(inferred)* line up by position/timing but were not
proven by an exact request/reply match.

## Transport and framing

Control rides the same ThroughTek P2P tunnel the cloud-login note describes
(LAN shortcut on-segment, relay off-LAN), split into logical channels:

| Channel | Carries |
|---|---|
| command (`ch0`) | commands and their replies |
| status (`ch2`) | asynchronous status / notify pushes |
| file (`ch4`) | bulk file transfer (scan results, the print job) |

- **Command framing:** `XZYH 0x3A9C` carries the session-handshake JSON;
  `XZYH 0x3A99` wraps encrypted `MA` command frames; `XZYH 0x3A98` carries file
  control. The older description of every XZYH message ending in a plain JSON
  body was too broad. See the cross-session layouts below.
- **File framing:** `AA BB` records carry a type, index, absolute file offset,
  payload length, payload and CRC16. They are not the `MA` fragment mechanism.
  Ordinary data chunks make a complete 1 MiB record after the 12-byte header
  and 2-byte CRC; final chunks vary.
- **Crypto boundary:** MA command frames are AES-256-CBC with PKCS7 padding
  under the cloud-MQTT `secret_key` and fixed IV. An independent client
  confirmed this on 2026-12-28 by opening the printer's pushes and having its
  own query answered (spec: `protocol_details.local_session`). The captures
  could not show it because they logged before encryption. Per-file keys are
  still not established, and the native ECDH events may belong to them. Do not
  substitute browser shareKey or TLS material for either.
- **Push mirroring:** many asynchronous status pushes arrive over both P2P and
  cloud MQTT in the same JSON shape in these sessions. This does not establish
  equivalent delivery, ordering or availability with the cloud blocked.

## Message shape

Commands are JSON carrying an integer **`commandType`** plus the owner's user id
and command-specific fields. Replies echo the `commandType` and add a `reply`
field (and often `value`). Asynchronous pushes (device → client) use the same
`commandType` space.

## Status model

The device emits a `1000` status push shaped `{state, step, ext}`:

| `state` | meaning | `step` use |
|---|---|---|
| 0 | idle | — |
| 2 | printing (a user job) | job phase: queued → transferring → printing |
| 4 | printing (built-in / test print) | print phase |
| 5 | maintenance | selects the maintenance type (see below) |
| 7 | moving | jog / home |
| 8 | pre-print check | check phase |
| 10 | error | a fault is active (e.g. a cartridge removed) |

## Command vocabulary (observed)

Grouped by role. Exact payloads are given where a command was driven and its
body read; otherwise the row is *(inferred)* from position and timing.

### Status / query
| cmd | role |
|---|---|
| 1027, 1002, 1131, 1154, 1159 | startup status / feature-flag queries |
| 1100 | ink / consumable report (per-cartridge sn, `leftInk`, `manufactureTime`, `expired`, plus `ignoreExpired`) |
| 1130 | clean strategy / ICC info |
| 1156 | network info (IP / MAC) |
| 1118 | plate type query/push |
| 1152 | white-ink box type |
| 1153 | attachment detected (`attType`, `version`, `sn`) |
| 1133 | light state (`{light, light_level}`) |
| 1184 | maintenance-history query by epoch-ms date range |
| 1068 | print-history record, incl. `project_ext.print_setting_params` |

### Print flow
| cmd | role |
|---|---|
| 1105 | bed camera snapshot / substrate scan before a print (→ `state 8`) |
| 15000 | P2P file transfer. `mode:1` = autofill/scan result tar; `mode:0` = **print-job upload** (uploading the job is what starts the print) |
| 1202 | ICC / firmware pre-print check |
| 1187 | white-ink flush check (`need_flash`, `white_consume`, `white_seconds`) |
| 1209 | expired-ink waiver. `value:1` sets `ignoreExpired`; `value:0` at print start is a status query returning per-channel `expireInk` flags + `remind` |
| 1104 | pre-print checks — `check_type [1,0,0]` device, `[0,1,0]` plate |
| 1164 | pre-print step *(inferred)* |
| 1181 | reminder-dialog answer `{action, no_remind_days}` *(inferred)* |
| 1001 | print-progress push (`progress` in 1/100 %, `time` = seconds remaining) |
| 1057 | sent by the client at end of print, after the completion event |

### Maintenance / motion (the gap the captures filled)
| cmd | role | payload observed |
|---|---|---|
| 1102 | regular clean | `{value:1, area:[…]}` — `area` is a per-channel mask in `colorSort` order **C, M, Y, K, W, G** (confirmed by a mask that cleaned M/K/W/G only) |
| 1116 | ~9-minute clean | `{value:1, area:[…]}` |
| 1201 | enhanced clean (~3 min) | `{value:1, count:2}` |
| 1207 | 45-minute deep clean | `{value:1}` |
| 1188 | white-ink recovery | `{value:1}` |
| 1142 | jog an axis | `{value:{x|y|z: ±N}}` — accepted but no-ops at a travel limit; units unconfirmed |
| 1143 | home axes *(inferred)* | `{value:0}` |
| 1064 | built-in / test print | `{mode:4, value:0}` start, `value:1` stop; the completion push carries an `image_url` of the result photo |

Each maintenance op runs as `state 5` with a distinguishing `step` (regular
clean, ~3-min enhanced, ~9-min, 45-min deep, white recovery each differ).

## Print-job format

For the normal flatbed photo path, the job uploaded over the file channel
(`15000 mode:0`) is a **tar** containing:

- a camera **alignment JPEG** (a photo of the bed, for registration), and
- an **8-bit RGBA PNG** raster at the canvas size (about **720 dpi**).

So for this path **the printer performs the RIP / colour separation itself** —
the slicer sends an ordinary RGBA image, *not* pre-separated C/M/Y/K + White +
Gloss drop data. This removes the hardest part of a local re-implementation
(building a colour-managed halftone/drop engine) for flat prints.

Print parameters travel in the `1068` record's `print_setting_params`:

| field | meaning |
|---|---|
| `printModel` | `200` = normal, `124` = relief texture |
| `craft_mode` | `0` = normal, `6` = relief texture |
| `printQuality` | `1` = standard, `2` = high |
| `white_offset` | white-ink choke, in **mm** |

The desktop slicer still contains its own PRN/raster (Maintop-style) engine, so a
**separate** pre-separated-raster path very likely exists (offline, or for a
texture/2.5D mode). No P2P capture so far has carried pre-separated PRN — every
observed job was the RGBA tar — so whether any P2P path streams PRN is open.

## Consumables, cartridges and faults

- **Cartridge removal** raises a `1085` error push: `errorCode 0xFD01100000`
  with an `err_buf` code `0xFD011000(05 + slot)` — slot order **C=…05, M=…06,
  Y=…07, K=…08, W=…09, G=…0A** (matches the `area` mask order). While a cartridge
  is out, `state` is `10` and that slot's `ink.status` is `0`.
- **Print complete** is signalled by a `1085` event `0xFD01030012`, after which
  the client sends `1057` and `state` returns to `0`.
- **Expired-ink waiver** (`1209 value:1` → `ignoreExpired:1`) persists across a
  cartridge swap and across a session.
- **Consumable wear life is NOT on the P2P/MQTT channel.** The scraper and other
  wear-part life (`part_key`, `remaining_status`, `remaining_days`,
  `max_work_life`, `support_reset`, `maintenance`) is served by the **cloud over
  HTTPS**, not by the device locally. A fully local client therefore does not see
  wear-part state and would need the cloud (or a separate device probe) for it.

## Open questions

- Whether any P2P path streams pre-separated PRN (texture/2.5D or offline), or
  the device always rasterises from the uploaded RGBA.
- The alpha-channel meaning in the uploaded RGBA PNG (straight alpha vs a
  white/gloss-coverage encoding).
- Units for the `1142` jog values, and confirmation of `1143` as home.
- Exact meaning of a few pre-print steps (`1164`, the `1181` fields, `1209 value:2`).
- P2P session/file key and IV derivation, authenticated-encryption rules and
  direct-versus-relay behavior. The `AA BB` magic and record types are now
  mapped, but that does not close encryption or session setup.
- Whether a cached DSK + P2P id drive the printer with the cloud fully blocked
  (the capture host was logged in; not tested here).


## 2026-12-21 — Cross-session clarifications

A second pass over the same four sanitized sessions adds these bounded facts:

- `1064 mode:9` is the camera bed-scan path (`state:4 step:7`), distinct from
  `1064 mode:4` built-in test printing.
- Job upload `15000 mode:0` used `enableEncry:1` on file channel 4. Completion
  consistently followed `1085 0xFD01030012` → Studio `1057 value:0` → idle.
- Relief texture is `printModel:124`, `craft_mode:6`, `printQuality:2`,
  `white_offset:0.31`. The high-quality normal print is `printModel:200`,
  `craft_mode:0`, `printQuality:2`, `white_offset:0.12`; white choke is in mm.
- Maintenance can arrive as a push without a command from the local Studio
  instance; one deep clean was started from another computer. A pushed state
  does not prove a local request.
- Exact observed maintenance states include regular clean `5/1`, nine-minute
  clean `5/2`, enhanced clean `5/23`, 45-minute deep clean `5/24`, and white
  recovery `5/17`. The public monitor separately maps ink injection `5/3`,
  flash clean `5/7`, moisturizing `5/9`, automatic deep cleaning `5/10`,
  firmware update `6/1`, and post-maintenance states `13/0` and `13/1`.
- Unknown state/step pairs such as `2/5`, `2/7` and `8/2` stay unknown. The
  sessions establish their presence, not a reliable label. One monitor code
  table calls `2/5` Preparing print while its release notes leave it unknown,
  so that label remains unresolved.

### Telemetry units and accessory mappings

The public monitor at `2e124c6b5759826bfc0325e298d9834757aa356c` corroborates
these field rules:

- `1001.progress` is 0–10000 (0.01%); `time` is remaining seconds and
  `totalTime` elapsed seconds. Reaching 100% alone is not completion.
- `1100.ink.leftInk` is per-slot remaining estimate in C,M,Y,K,W,G order at
  0.01%. `expirationTimestamp` is UTC Unix seconds and `distanceExpiration`
  is days. Ink percentages are estimates, not a precision physical gauge.
- `wasteInk.leftInk` is remaining capacity at 0.01%; displayed fullness is
  `100 - remaining`. `cleaningRemaining` has no verified physical unit.
- `1105.height` is millimetres. Progress 1136/1148/1155 belongs respectively
  to ink injection `5/3`, flash clean `5/7`, and deep clean/moisturizing
  `5/10` or `5/9`.
- `1118.plateType`: 0 absent, 1 Standard, 2 Mini, 3 Rotary.
  `1153.attType`: 0 absent, 1 Mini, 2 Standard, 4 Rotary. Keep the sources
  independent and preserve unknown codes.
- `1133.light`: 0 off, 1 on. `1045.beep_level`: 0 low, 1 medium, 2 high.
  `1126.time`, `print_time`, `pump_time` are estimates in seconds.

The monitor expires ordinary live fields after 120 seconds without fresh data
or on disconnect. Saved expiration dates persist independently.

### Firmware offer

The captured V8260 firmware report is **4.0.36**. Studio offered
`ANKER_V8260_RELEASE_4.0.36_0001_20261202_8E6E42_ENCRYPT.bin`, 375,210,400
bytes, MD5 `bf22b2b33c4f3ed9c032e4850920de90`. The public package is now
preserved with SHA-256
`7bfcbca602dc3e2e03d5eca6a6b6adbab5f47b7be7d25c0e1740b674531be74b`.
It has not been decrypted or installed, and no update or rollback procedure
is established.


## 2026-12-22 — Cross-session wire layouts and offline boundaries

A new structural pass over all four sessions validated **6,318/6,318** `MA`
frames for declared length, AES-block alignment and XOR checksum, and
**66/66** complete `AA BB` records for CRC16. These hooks intentionally log
before transport encryption. They reveal record structure, not replayable
network datagrams, key material, direct-versus-relay routing or an independent
client.

### XZYH envelope

The outer header is 16 bytes:

| Offset | Size | Meaning |
|---:|---:|---|
| 0 | 4 | `XZYH` |
| 4 | 2 | Command LE: `0x3A99` MA wrapper, `0x3A9C` handshake, `0x3A98` file control |
| 6 | 4 | Body length LE; for `0x3A99`, the complete following MA frame |
| 10 | 1 | Fixed `03`, role unknown |
| 11 | 1 | Fixed `00` |
| 12 | 1 | `chan`, zero here; not the PPCS API channel |
| 13 | 1 | `sign_code`, cycling frame/index value |
| 14 | 1 | Inferred response flag: 0 request/wrapper, 1 complete response |
| 15 | 1 | `dev_type`, zero here |

Every session opens with `handshake` (timeout 10, millisecond timestamp and
redacted task ID), a printer response carrying matching IDs, `ap_open:0` and
three interface entries, then `handshake_result` with result 0. No captured
session is an AP-hotspot example, and the records do not prove direct LAN versus
relay routing.

### MA variants and the cloud distinction

| Field | Studio write | Printer read |
|---|---:|---:|
| M3 | 1 | 5 |
| M4 | 1 | 2 |
| M5 | 2 | 6 |
| M6 | **4** | **5** |
| M7 | `0x46` | `0x46` |
| Header | 64 bytes | 24 bytes |
| Packet type | `0xC0` | `0xC0` |
| Packet number | `01 00` | `01 00` |

Studio writes carry epoch seconds at offset 12 LE; printer reads carry
timestamp/variant data. The final byte XORs every preceding byte. No MB or
C1–C3 variant appeared. P2P's M6 direction pair is
different from the older cloud summary, so do not apply the cloud mapping
blindly. The 48 post-timestamp bytes in the 64-byte form remain incompletely
decoded.

Ciphertext is AES-block aligned. It is AES-256-CBC with PKCS7 padding under
the cloud-MQTT `secret_key` and fixed IV, confirmed by an independent client
on 2026-12-28; there is no session key on this path. Eight native ECDH events
are 32 bytes each and are not MA keys; they may belong to file transfer.
TLS-derived secrets are unrelated.

### AA BB records and checksum

```text
AA BB | type:u8 | index:u8 | pos:u32le | len:u32le | payload[len] | crc:u16le
```

The CRC is **CRC-16/XMODEM**: polynomial `0x1021`, initial value zero, no
reflection and no final XOR, covering bytes 2 through the payload (not the AA BB
magic). A complete record is `12 + len + 2` bytes. Some capture entries contain
only the header; those are logging omissions, not malformed network records.

Observed types are `01` normal data, `02` completion, `03` transfer boundary,
`04` metadata (redacted task ID and sensitive 65-byte hex key), `05` a 240-byte
control block, `06` large content, and `80` acknowledgement with status 00 in
all 36 examples. Ordinary `01` records have `len = 1,048,562`, making a complete
1 MiB record. The `15000 frameSize` hint is 1,048,690, not a literal record
size. Final size must come from the completion record rather than the largest
chunk.

A synthetic vector with no owner data is:

```text
CRC input: 01 01 00 00 00 00 03 00 00 00 01 02 03
CRC:       ffa5, transmitted a5 ff
Frame:     aa bb 01 01 00 00 00 00 03 00 00 00 01 02 03 a5 ff
```

All eight `15000` transfers have `enableEncry:1`, `encryRatio:10`,
`frameSize:1048690`, `timeout:50` and `retryCount:1`. Mode 0 uploads a print;
mode 1 downloads an autofill/scan TAR. File/session key relationships,
authenticated encryption, type 03/05/06 semantics, retry timing and transfer
boundary overhead remain open. Discovery, session setup, command framing and
an independent read-only query are now in the spec
(`protocol_details.local_session`) and needed no DSK. File transfer is what
still has no implementation-ready description.

### AP hotspot and local-content operation

Android 5.2.1 documents a restricted offline path:

1. While online, use the intended bound/shared account and save required
   projects and processing content locally, including independent `.empf`
   backups.
2. Press the printer power button **three times quickly** to enter AP mode.
3. Connect the computer to the printer hotspot and open the local project in
   Studio.
4. Repeat the three-press sequence to leave AP mode.

Only bound/shared accounts may connect. Cloud content is unavailable after AP
mode starts. Studio can open/edit local `.empf` projects without the
cloud-project login flow; its application-to-native WebSocket handoff is not a
raw printer protocol. AP SSID/DHCP/discovery, AP-specific authentication and
wire formats, automatic exit, credential expiry and reconnect/synchronization
behavior remain uncaptured. Cached startup with every cloud endpoint blocked is
also unverified.

For printhead maintenance during an outage, Android says to restore power
within one hour after an outage longer than 15 minutes, or follow the vendor's
manual printhead-chamber procedure.

### App print-quality boundaries

The official maximum remains **1440 DPI**. Draft, High Quality and Ultra High
Quality are tier names; editor `imgQuality` values 100/200/300 are not DPI and
have no established one-to-one mapping to captured `printQuality` 1/2. Ultra is
gated to supported non-Flat craft modes on the flatbed. Do not infer 2880 DPI.

Bidirectional options include both, color-only, white-only and unidirectional.
The relevant vendor UI claims about 20–40% time savings for the both option,
with calibration required before use and after reset/head replacement. Roll
media in Android, rotary, soft white ink, and unsupported beds/modes/firmware
are excluded. These are vendor claims and gating rules, not measured print-time
or output-quality results.
