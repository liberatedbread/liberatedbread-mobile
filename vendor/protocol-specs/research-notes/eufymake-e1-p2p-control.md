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

- **Command channel framing:** an ASCII magic `XZYH`, then a message id, a
  numeric message type, a body length, then a JSON body. A session opens with a
  `handshake` / `handshake_result` exchange before any command. (The `XZYH`
  magic was confirmed by direct inspection of the plaintext stream.)
- **File channel framing:** a short fixed header (a 2-byte magic, a 1-byte type —
  a *file-info/data* value vs an *ack* value — a reserved byte, and a
  little-endian `uint32` length), a file-info JSON record (`name`, `size`,
  `md5`, `mode`), then the payload in **1 MiB data blocks**, each acknowledged.
- **Crypto:** a per-session **ECDH P-256** exchange, then **AES-CBC** per
  message. This is the local transport's own encryption and is consistent with
  the AES/CBC tell in the static note; it is applied here at the P2P layer, in
  addition to the cloud MQTT path.
- **Push mirroring:** most asynchronous status pushes arrive over **both** the
  P2P status channel and the cloud MQTT path, in the same JSON shape — so a
  local-only client sees the full status stream without the cloud.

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
- The exact file-channel magic/type byte values and the AES-CBC IV handling.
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
bytes, MD5 `bf22b2b33c4f3ed9c032e4850920de90`. This is offer metadata only:
the package was not downloaded, decrypted or installed, and no update or
rollback procedure is established.
