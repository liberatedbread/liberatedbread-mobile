# SPECS_TO_FIX — problems whose fix lives upstream in liberatedbread-protocol-specs

`vendor/protocol-specs/` is a git subtree and is never edited here. Everything below is a change to open against
[liberatedbread-protocol-specs](https://github.com/liberatedbread/liberatedbread-protocol-specs), then pull with
`./scripts/update-specs.sh`. Where the app's parser could also be made stricter, the finding says so; that half
is tracked in the app-side audit notes, which are kept out of this repo.

Found by the 2026-09-15 review (one reader dedicated to the vendored catalogue against `rust/src/spec` and `rust/src/protocol`,
plus the finders' incidental spec notes). Verified items were put to an adversarial second reader; the rest are single-reader leads.

**Open: 2 verified, 9 unverified.** Five more were delivered upstream; see
below.

## Found 2026-12-01, building Wi-Fi setup beyond Wemo and LIFX

- No `softap_http` / `softap_mqtt` / `smartconfig` setup block states a
  complete credential hand-over, so the app can only show a guide for all
  21 specs. Most describe it in prose ("submit the home Wi-Fi
  credentials"); tplink-kasa says the `set_stainfo` payload was never
  captured; mi-light's form field names are marked not captured. WLED is
  the one structured request (`POST /settings/wifi`, `CS`, `PW0`) and tags
  neither field as SSID or passphrase, with a note not to treat the form
  as a stable API. What a consumer needs to drive a hand-over: the request
  with role-tagged arguments (`ssid`, `passphrase`), what fields left
  unsent do, and the success signal. WLED's `/json/cfg` is the candidate
  its own notes point to.

## Found 2026-12-01, adding plain UDP-JSON and TCP-line senders

- wiz-wifi-light declares `get_state` (getPilot) and `set_rgb` and binds
  neither, so the light opens on "state unknown" with no colour. **Fix
  pushed upstream** as PR #128 (`state_command`, `is_on: result.state`,
  `brightness: result.dimming`, `set_color` role); delete once merged and
  the subtree is refreshed.
- led-shop-sp108e and magic-home write command bodies as spaced hex
  ("38 00 00 00 aa 83") and the schema never says a spaced-hex `body` is
  bytes, so the app refuses them rather than send the text. SP108E also
  binds on and off to one toggle command.
- haiku-senseme: every command needs a `target` learned from an earlier
  reply. Give it `default: "ALL"`, or define a `source: state:` parameter.

## Found 2026-11-30, installing the default spec pack on an iPhone

Not in the vendored subtree yet (it is newer than c98b21bb): the file comes
from upstream `main` through the default pack, and the app skips it.

- blackmagic-cinema-cameras `set_legacy_gain.parameters.gain` is `type:
  "int8"` with `allowed: [1, 2, 4, 8, 16, 32, 64, 128]`. 128 does not fit an
  int8 (-128..=127), so the parser rejects the whole spec ("lists allowed
  value 128, outside its effective bounds") and every install of the default
  pack is one device family short. The manual's 128x is the byte 0x80:
  declare the parameter `uint8`, or drop the 128 choice. Upstream's own
  validation should catch an `allowed`/`default` outside the type's range,
  as the app's does. **Fix pushed upstream** as branch
  `blackmagic-legacy-gain-uint8` (uint8, plus that check in
  `validate_specs.py`); delete this entry once it merges.
- yeelight-wifi names no `protocol_handler`, binds no `state_command` and
  leaves its declared `set_rgb` / `set_color_temp` commands off the entity
  (S-29, item 2, below). The app speaks the framing
  (`rust/src/protocol/yeelight.rs`, handler `yeelight_lan`) but cannot tell
  from the file that it applies, so every Yeelight bulb, strip and ceiling
  light is identify-only. **Fix pushed upstream** as branch
  `yeelight-wifi-handler-and-state` (handler, `state_command: get_state`
  with the cube lamp's mapping, `set_color` / `set_color_temperature`
  roles); delete this entry once it merges and the subtree is refreshed.

## Found 2026-11-14, wiring the FOREO Peach 2 Pro-mode switch

Checked against a real PEACH2 (F.REV.K). The app's reading is in
`rust/src/protocol/ipl.rs` and `lib/services/ipl_setup_session.dart`.

- foreo-peach-2 `set_removal_mode_pro.advanced_reason` is the text the app
  shows at the opt-in, and it tells the end user to "read the mode back with
  get_removal_mode" — a client instruction, not something a person can act
  on. That sentence belongs in `description`.
- The Basic/Pro visibility rule (Go / Pro MAX always, plain Peach 2 unless the
  SW revision ends a–g, never Duo) and the busy / acknowledgement read-back
  rules live only in prose (`protocol_details.paywall`,
  `command_protocol`), so `ipl.rs` transcribes them. Structured fields would
  let the app read them instead.

## Found 2026-11-08, implementing static-key AES and the SEEBlue envelope

None of this was checked against hardware. The app's reading is in
`rust/src/protocol/static_ecb.rs` and `rust/src/protocol/seeblue.rs`.

- The `encryption` schema has no way to state block padding, which is how
  `static_ecb` comes to key it on `protocol_handler`. A `padding` field would
  let the specs say it.
- shining-glasses never states its own padding, and says two things about whose
  it shares: `device.notes` and its doc call the protocol identical to Shining
  Mask (random tail), while its `protocol_handler` comment says the framing is
  shared with Magic Display (zeros). The app sends zeros.
- shining-glasses `device.notes` says its key "matches the published family key
  (same cdbwsoft codebase as Magic Display)". Its key is `32672f79…`, the mask's;
  Magic Display's is `34522a5b…`.
- `docs/devices/shining-mask.md` gives FC and BC as R,B,G; the YAML says R,G,B
  and calls the R,B,G reading dead. `docs/devices/shining-glasses.md` spells
  ANIM as `'A',0x35,'I',0x34` and IMAG as `'I',0x34,'A',0x47`; the YAML has the
  real ASCII.
- seeblue-motorcycle-led tells a client to send a post-connect handshake on
  protocol 0x00 "to be safe" but declares no command for it, so a spec-driven
  client cannot. It also gives no captured frame and no first `message_index`.

## Found 2026-11-10, implementing the Even G1 BMP and P-touch Cube printing

None of this was checked against hardware. The app's reading is in
`rust/src/protocol/even_g1.rs` and `rust/src/protocol/brother_pt.rs`.

- even-g1-glasses and brother-ptouch-cube name no `protocol_handler`. The app
  adopts each by the commands it declares (the four BMP commands; the PT job
  commands on `rfcomm`) under `even_g1_bmp` and `brother_pt_raster`. Naming
  a handler in the spec would end the inference.
- even-g1-glasses fixes the BMP's header and palette sizes but not the palette
  order, which index lights a pixel, or the row direction. The app sends
  palette 0 black, 1 white (set bit = lit) and bottom-up rows, the BMP
  defaults. It also says 576 x 135 (vendor samples) and 576 x 136 (README);
  the app sends the feature's 136.
- even-g1-glasses `bmp_end` says to retry up to 10 times on a 3 s timeout;
  nothing in the schema can state a retry, so the app tries once.
- brother-ptouch-cube `test_vectors.job_24mm_two_lines` is a 2-line page,
  but the PT-P710BT surface it is a 128-dot example for declares
  `min_length_dots: 31`. The app pads to 31 blank lines; the vector should
  say which model it is for, or that it ignores the minimum.
- brother-ptouch-cube gives the PT-P300BT no `print_width_dots` below 12 mm,
  so the app refuses 3.5, 6 and 9 mm tape on that model rather than guess.
- brother-ptouch-cube states the PT-P910BT's last-page byte (2) and its
  `ESC i A` only in `protocol_details.model_differences` prose. The app sends
  page 0 and no `ESC i A` on every model; a per-variant field would let it
  follow.
- brother-ptouch-cube `right_margin_dots` does not say which end of the line
  it counts from ("which physical edge ... is pin 0 ... is not stated"). Every
  tape is symmetric except the PT-P910BT's 36 mm (45 / 61); the app counts
  from the line's first bit.
- brother-ptouch-cube variants carry no `identification`, so the app reads the
  variant from the inquiry name: the longest `model` the name begins with.

## LOY SPACE panels: facts measured on a real backpack, 2026-11-08

On a `YS525C110340` (`EXYC-A#CXB3BRI7BTVOICE3`, firmware `V2.8.8#V01`, 64x64),
through the `popled_json` handler. Each contradicts or sharpens the catalogue;
the first three are worked around in `rust/src/protocol/popled.rs`.

- autobaba-led-backpack `resource_chunk_count: "big-endian uint16"` — it is
  little-endian. A four-chunk upload was accepted and shown as `04 00`.
- nyan-bt-image-controller and led-space say BLE writes carry an outer u16-LE
  length prefix. None does, and the panel answers frames without one. The
  autobaba spec (`length_prefix: false`) has this right.
- `power_toggle` is not a toggle: `c1 02 04 02 00 <00|01>` states the power, and
  repeating it changes nothing. The entity could declare `turn_on`/`turn_off`
  from it, which would let the group on/off buttons reach these panels.
- `set_brightness` could state its range in `parameters`; the handler supplies
  1-15. Brightness and power also read back: `c1 03 06 00` answers
  `81 83 06 02 00 <level>`, `c1 03 04 00` answers `81 83 04 02 00 <state>`.
- Display commands can move from `remaining_unknowns` and `testing` to verified.

## LED space over Wi-Fi: built from the spec, not yet heard

`rust/src/protocol/popled_udp.rs` drives led-space.yaml's UDP path as the spec
words it. Nothing here has met a panel; these are the places the spec is
silent, contradicts itself, or contradicts the bench.

- **Outer length prefix (risk).** `popled_wifi_protocol.transport.udp.framing`
  says each UDP datagram carries a u16-LE length ahead of the frame, and the
  app sends one. The same spec's BLE `framing.length_prefix: true` said the same
  of BLE writes, and the backpack measured otherwise (above). If a Wi-Fi panel
  ignores the prefixed probe, the prefix is the first thing to drop. Replies
  are read with or without it.
- **The probe's bytes live in prose.** The softap method prints
  `aa 55 ff ff 08 00 01 00 c1 03 0a 00 d4 03` and calls it "the same probe as
  the AUTOBABA backpack" — the bare BLE frame — while the framing block puts a
  prefix ahead of every datagram. The app sends `0e 00` + those bytes. Ask: a
  `probe_hex` stating the datagram exactly (sequence 1 makes it fixed), and an
  `identity_mapping` for the reply.
- **What 180 counts.** "Split into 180-byte chunks" does not say whether the
  2-byte prefix is inside the 180, nor whether a split frame's later pieces
  each carry their own prefix. The app puts 180 frame bytes behind each prefix.
- **The dev_info reply has no `name`.** `discovery.identity.display: "name"`,
  but the backpack's answer is one comma-separated record (`id_dev`, model,
  firmware, …) with no name in it. The app shows the id.
- **Image upload is unbuildable as stated.** `features[0].format: "zlib-bmp"`
  rides inside a `pkts_program` JSON whose TLV serialisation is never given.
  The app sends the backpack's GIF upload instead (slot 59, 960-byte chunks,
  commit, select), which is the same board family and frame but is NOT what the
  spec says this app sends; untested over Wi-Fi. Either a capture of the
  program TLVs or a note that the GIF path works on Wi-Fi panels would close
  this.
- **Power is not on the entity.** As on BLE, `power_toggle` states the power;
  the app gives the Wi-Fi light `turn_on`/`turn_off` from it so the screen and
  group buttons can reach it. The spec could bind them itself.
- **Retry pacing.** The vendor resends up to ten times 8 s apart; the app
  waits 2 s and tries three times, so a missing panel is reported in seconds.

## Delivered by the 2026-09-26 catalogue refresh

Closed here on 2026-09-27 against the vendored tree; each line names what
resolves it, so nobody reopens them as upstream PRs.

- **R-141 / R-214** (xkglow-chrome `set_rgb_color` declared both `value` and
  `template`) — `set_rgb_color` is template-only (its description notes the
  "previous revision" that also carried a fixed `value`), `zone` has
  `default: 0`, and fixed `turn_on_white` / `turn_off_black` commands exist;
  the light entity binds `turn_on: turn_on_white`, `turn_off: turn_off_black`,
  `set_color: set_rgb_color` (xkglow-chrome.yaml ~245-300, 368-370). Still
  open as an idea: a schema rule forbidding `value` and `template` on one
  command.
- **R-151** (magic-home-zengge-wifi `auto: "sum_checksum"`) — now
  `auto: "checksum"` (magic-home-zengge-wifi.yaml:237).
- **R-213** (yeelight-cube-lamp claimed `_miio._udp` unnarrowed) — the spec
  declares no `mdns_service_type`, deliberately (yeelight-cube-lamp.yaml:82).
- **R-223** (three popled_json specs tied on `local_name_prefix: "YS"`) —
  only autobaba-led-backpack.yaml:47 declares the YS/TL family fallback;
  led-space matches on its Wi-Fi `ssid_prefix` and nyan-bt-image-controller
  documents the tie instead of matching on it.
- **R-192, half of it** — bambu-lab-lan.yaml:163 now declares
  `transport_security: "tls"`; hisense-vidaa.yaml still does not (below).

## Verified

### R-216 — sony-bravia and divoom-pixoo `state_command` names resolve to no endpoint or command; Sony's JSON-RPC state reads also need a POST body the http renderer drops

`vendor/protocol-specs/device-specs/devices/sony-bravia.yaml:1179` · **medium** · spec-upstream · found by spec-vs-code · verified by 1 adversarial reader

**Evidence.**

sony-bravia.yaml:1179 `state_command: "getPowerStatus"` (also
getVolumeInformation, getPlayingContentInfo) — but `http_endpoints` are named
"Power Status" / "Volume Information" / "Playing Content Info" and `commands`
are `press_*`; `render_state_request` (rust/src/protocol/http.rs:409-437)
tries endpoint name, command name, then a bare `/path`, and otherwise returns
CommandNotFound. Even with the right name, the endpoint is `method: POST,
path: /sony/system` with `request_body.example: {"method": "getPowerStatus",
...}` and `endpoint_request` (http.rs:277-293) returns only (method, path) —
the body is dropped, so the JSON-RPC call is unrenderable. divoom-pixoo.yaml
has the same shape (`state_command: Channel/GetOnOff`, `Device/GetListV2` vs
endpoints `divoom_api`/`post_api`). Meanwhile `state_binding`
(bindings.rs:1311-1315) admits any `state_command` string unchecked, and
Sony's `press_power_on/off` SOAP commands resolve, so the Power switch is
drawn.

**Scenario.**

A discovered Sony Bravia shows Power / Volume / Now Playing cards; every state
poll fails with CommandNotFound(http_endpoints, getPowerStatus), so the cards
never show a value while the send buttons work — the dead-control case the
surface rule exists to prevent.

**Fix.**

Upstream: point each `state_command` at the `http_endpoints` entry name
("Power Status", "Volume Information", "Playing Content Info"; `divoom_api`
for Pixoo) and give those endpoints a machine-readable `body` (the JSON-RPC /
`{"Command": ...}` document) rather than only `request_body.example`. App side
(portable): (a) in `rust/src/spec/bindings.rs` make `state_binding` return
`StateBinding::Command` only when `http::endpoint_request(spec, name)` or
`spec.commands.get(name)` resolves, so `on_network_surface` hides the entity
instead of drawing it — and count it in `hidden_names`; (b) extend
`http::endpoint_request` / `render_state_request` to carry the endpoint's
`body` (and `request_body.content_type`) so a JSON POST read is renderable
once the spec declares one; (c) add a catalogue test beside
`every_state_topic_in_the_catalogue_resolves_or_is_a_known_backlog_item` in
`rust/tests/vendored_assets.rs` that iterates every `state_command` and
asserts it resolves via the http or soap renderer, with an explicit known-
backlog list, so the next spec with this shape fails CI; (d) in
`lib/screens/network_device_screen.dart` `_refreshState`, catch per-command
render failures so one unreadable state command does not turn `_load` into a
whole-screen error for a device whose send buttons work.

**Verifier's note.**

Every literal claim checks out on this branch.  1. The names do not resolve.
`vendor/protocol-specs/device-specs/devices/sony-bravia.yaml:1179` has
`state_command: "getPowerStatus"` (and :1447/:1453/:1459 for the three
sensors). The `http_endpoints` entries are named "Power Status", "Volume
Information", "Playing Content Info" (lines 535, 578, 611); the only
`commands` entries are `press_*` SOAP keys (line 724 onward).
`rust/src/protocol/http.rs:409-435` (`render_state_request`) tries
`endpoint_request` by name, then `spec.commands.get`, then a leading-`/` bare
path, then returns `CommandNotFound{uuid:"http_endpoints"}`.
`rust/src/protocol/soap.rs:182-190` does the same name lookup via
`find_endpoint` (:219-226) and also returns `CommandNotFound`. divoom-
pixoo.yaml:502/510/515/520 name `Channel/GetOnOff` and `Device/GetListV2`; its
endpoints are named `divoom_api`/`post_api` and its commands are
`screen_on`/`screen_off`/`set_brightness` — `Channel/GetOnOff` appears only in
a comment.  2. The body is dropped. `endpoint_request` (http.rs:277-293)
returns only `(method, path)`; the http `render_state_request` fills `body:
String::new()`. So even a corrected name would render a bodyles

### R-218 — 17 BLE specs declare sensor entities on characteristics with no `format:` block, so their readings can never render (LYWSD03MMC temperature/humidity/battery, iBBQ, Onewheel, Concept2, Fardriver, Spider Farmer, ...)

`vendor/protocol-specs/device-specs/devices/xiaomi-lywsd03mmc.yaml:500` · **medium** · spec-upstream · found by spec-vs-code · verified by 1 adversarial reader

**Evidence.**

Programmatic pass over all 203 specs: sensor/binary_sensor entities whose
`state_characteristic` is declared in `services` but carries no `format:` and
the spec has no protocol_handler: astral-hoops (Battery Level), chef-iq-sense
(Internal/Ambient Temperature), concept2-pm5 (Power, Stroke Rate, Distance),
fardriver-controller (9 sensors), gerbing-thermogauge (Battery 2a19),
hotwired-heated-gear (Battery, Internal Temperature), ibbq-meat-thermo
(Temperature, Battery), itag-ble-tracker (Button, Battery 2a19), motool-
slacker, niimbot-d110 (Battery, Lid, Paper), onewheel-ble (Battery, Speed,
Voltage), spider-farmer-ggs (Temperature, Humidity, VPD), switchbot-ble
(Battery 2a19), ttlock-sciener-ble (Battery 2a19), xiaomi-lywsd03mmc
(Temperature 2a6e, Humidity 2a6f, Battery 2a19 at yaml:500-520), xiaomi-mi-
scale(-s400) (Weight, Impedance). The app carries them across as `has_format:
false` (rust/src/api/device_api.rs:1238-1243) and shows 'awaiting spec
update'; only 180f Battery has a built-in profile (profiles/mod.rs) and that
is not consulted for entity cards. Several are trivially describable SIG
characteristics (2a19 uint8 %, 2a6e int16 scale 0.01 C, 2a6f uint16 scale 0.01
%).

**Scenario.**

A user pairs an LYWSD03MMC thermometer: the app recognises it and lists
Temperature/Humidity/Battery cards that never show a number.

**Fix.**

Upstream: add `format:` blocks for the SIG characteristics (2a19: offset 0
length 1 uint8; 2a6e: int16 scale 0.01 unit C; 2a6f: uint16 scale 0.01 unit %)
and for the vendor ones whose layout the spec's own notes already describe
(iBBQ fff4 int16 LE x0.1, Onewheel e659f303 uint16 BE %). App side could
additionally fall back to the SIG profile decoder for 2a19/2a6e/2a6f when the
spec omits a format.

**Verifier's note.**

Literally true on this branch. (1) vendor/protocol-specs/device-
specs/devices/xiaomi-lywsd03mmc.yaml:459-501 declares 2a6e/2a6f/2a19 with
`properties:` only, no `format:`; entities at :500-520 bind to them; the file
has no protocol_handler. (2) rust/src/api/device_api.rs:1238-1243 sets
`has_format` false when the bound characteristic has no non-empty format. (3)
lib/widgets/entity_value.dart:62-68 short-circuits to
EntityValueStatus.unavailable before any read when `!entity.hasFormat`, and
lib/widgets/entity_sensor_card.dart:252-260 renders "No format block in the
spec yet, so this reading cannot be decoded." (the finding's "awaiting spec
update" is a paraphrase of that text). (4) No SIG-profile fallback on the card
path: `_decodeAndSet` always passes `specYaml`, and
rust/src/protocol/dispatch.rs `select_protocol` returns GenericProtocol
whenever spec_yaml is Some, only consulting `profiles::lookup` when spec_yaml
is None. (5) No advertisement/BTHome decoding exists in the app (no consumer
of `parse_rules`/service data in rust/src or lib), so the spec's advertisement
table does not rescue the entities. (6) Re-ran the programmatic pass: exactly
17 specs, 42 entities, matching the re

## Unverified leads

### R-192 — hisense-vidaa.yaml declares an MQTT broker without mqtt.transport_security, so the app infers TLS from the port number

(Narrowed 2026-09-27: bambu-lab-lan.yaml now declares `transport_security:
"tls"`. The evidence below is as first reported.)

`lib/services/mqtt_session.dart:142` · **low** · spec-upstream · found by ios-native-and-boundary · unverified (low; reported by one reader)

**Evidence.**

`MqttConnect mqttConnectorFor(int port) => port == 1883 ? plainConnect :
tlsConnect;` with the comment 'Deriving transport security from the port is a
CONVENTION, not a spec declaration' (142-155);
`selectMqttConnector(declared:…)` only uses the declaration when present
(161-166). `grep -rln transport_security vendor/protocol-specs/device-
specs/devices` returns only dyson-air-purifier.yaml (line 246:
`transport_security: "plaintext"`, with the note 'the spec rather than
inferring it from the port number'); hisense-vidaa.yaml and bambu-lab-lan.yaml
(both 8883/TLS) do not declare it.

**Scenario.**

A Hisense or Bambu firmware that moves its broker to a non-1883 plaintext
port, or a spec pack that adds an MQTT device on 1884, gets a TLS handshake
against a plaintext broker and a 'TLS handshake failed' error with no spec-
level fix available.

**Fix.**

Upstream in liberatedbread-protocol-specs: add `mqtt.transport_security:
"tls"` to hisense-vidaa.yaml (and make the schema
require it for every mqtt block); then drop mqttConnectorFor's port heuristic
here once the catalogue is complete.

### R-170 — Five printer/display specs carry their wire contract in prose, so the encoders hardcode opcodes, payload values and channel names the spec should declare

`rust/src/protocol/cat_printer.rs:48` · **low** · spec-upstream · found by rust-proto-ble · unverified (low; reported by one reader)

**Evidence.**

Each handler flags it: cat_printer.rs:47-55 ("the TX characteristic declares
no `commands:` block — so every opcode, fixed payload and default below is
transcribed from device.notes"), 98 (energy byte order unstated), 106-108
(A3/BE/A9 payload byte values guessed as 0x00); fichero_d11.rs:59-66 and
108-117 (density/paper-type vocabularies); ledbadge_bitmap.rs:74-78 (mode
nibble table only in a doc) and 83-85 (8192-byte ceiling);
cdbwsoft_ecb.rs:105-108 (link_flag vocabulary) and 118-126 (bulk channel
chosen by the string "WRITE2" in `name`); idotmatrix.rs:79-84
(`max_chunk_size` declared on the app-proven-unused 0xFEE9 characteristic, not
on 0xFA02) and 87-91 (header time/speed bytes). cat-printer.yaml:47-53
confirms the sequence is prose only.

**Scenario.**

An upstream correction (e.g. apply_energy's byte, set_energy endianness, a
renamed WRITE2) lands in the YAML and the app keeps sending the transcribed
constants; conversely a sibling device on the same family cannot be added as a
spec edit — contradicting the project's spec-driven principle. The cat
printer's guessed A3/BE/A9 payloads and LE energy are also unverified against
hardware (rbaron's client uses `BE 00` for image mode, consistent, but nothing
pins it).

**Fix.**

Upstream: add `commands:` blocks (get_device_state, set_energy with
`endianness`, apply_energy, draw_bitmap, feed_paper;
set_density/set_paper_type/enable/stop; write_badge_data `modes:`;
`framing.max_chunk_size` on 0xFA02; `channel_tag`/role on WRITE2;
`frame_header_defaults`). Here: resolve by name and fall back to the constants
only for pre-key packs, as daniao.rs already does.

### R-219 — Twelve SPEC-GAP comments: cat-printer, fichero-d11, idotmatrix, led-name-badge and magic-display protocol facts live only in prose or in Rust constants, not in the spec's command templates

`vendor/protocol-specs/device-specs/devices/cat-printer.yaml:1` · **low** · spec-upstream · found by spec-vs-code · unverified (low; reported by one reader)

**Evidence.**

rust/src/protocol/cat_printer.rs:48-57 (whole opcode set
A1/A2/A3/A4/A6/A9/AF/BD/BE, lattice markers, DPI 50, speed 32, energy 0x3000
transcribed from device.notes; the 0xAE01 TX characteristic declares no
`commands:`), :98 (energy byte order unstated), :106 (state/apply/update
payload byte values unstated); fichero_d11.rs:59-66 (10 FF opcodes, wake-up,
GS v 0, form feed all prose), :108 (density vocabulary), :116 (paper-type
vocabulary); idotmatrix.rs:79-84 (4096-byte chunk stated only on the app-
unused 0xFEE9 char), :87-92 (header time/delay + speed/type bytes unstated);
cdbwsoft_ecb.rs:105 (DATS link_flag vocabulary), :118 (WRITE2 vs WRITE3
distinguishable only by name); ledbadge_bitmap.rs:74-79 (mode enumeration only
in docs), :83-86 (8192-byte payload ceiling only in docs). Also brother_ql.rs
hardcodes the raster language from `payload_hex` prose. These are the owner's
own arch principle inverted: bytes that should be spec data are Rust
constants, so a sibling device (Lujiang-class D11, GB03 variant) is a code
change.

**Scenario.**

A Lujiang-class label printer or a cat-printer variant with a different energy
default cannot be supported by a spec edit; a wrong transcription (e.g. the
unstated energy endianness) prints blank labels with no error.

**Fix.**

Upstream: give each of these characteristics a `commands:` block
(get_device_state, set_dpi_as_200, set_speed, set_energy, apply_energy,
update_device, start_lattice, end_lattice, draw_bitmap, feed_paper;
set_density, set_paper_type, wake_up, enable_printer, form_feed, stop_print),
state the missing byte orders/values, declare `framing.max_chunk_size` on
0xFA02, and add `print_density`/`paper_type`/`modes`/`max_payload_bytes`
fields on the image_upload feature; then delete the Rust constants in favour
of resolving by name (as idotmatrix already does for enter_diy_mode).

### R-220 — divoom-pixoo identification is unusable: comma-joined `local_name_prefix` string and a non-schema `local_name_contains` key

`vendor/protocol-specs/device-specs/devices/divoom-pixoo.yaml:51` · **low** · spec-upstream · found by spec-vs-code · unverified (low; reported by one reader)

**Evidence.**

divoom-pixoo.yaml:51 `local_name_prefix: Pixoo16-WiFi,Pixoo16WiFi,Pixoo64,Di-
Da` — one string, so `Identification::local_name_prefixes()` (types.rs) yields
a single needle 'Pixoo16-WiFi,Pixoo16WiFi,Pixoo64,Di-Da' that no advertisement
starts with; :52 `local_name_contains:` is not in the schema's identification
property list and nothing reads it. The spec's discovery block is `none:`
prose and it declares no default_port, so `match_network_axes` returns empty
before names are consulted.

**Scenario.**

A Pixoo that does advertise over BLE is never recognised; the identification
block is dead weight either way.

**Fix.**

Upstream: rewrite as `local_name_prefixes: [Pixoo16-WiFi, Pixoo16WiFi,
Pixoo64, Di-Da]` and move the contains needle into
`discovery.methods[].ble.local_name: {match: contains, value: PixooLCDWIFI}`;
declare `default_port: 9000` so the network path can at least hear the name.

### R-221 — hotwired-heated-gear, spider-farmer-ggs and gerbing-thermogauge put advertised names under keys the schema and app do not read (advertisement_names, local_name, local_name_contains)

`vendor/protocol-specs/device-specs/devices/hotwired-heated-gear.yaml:42` · **low** · spec-upstream · found by spec-vs-code · unverified (low; reported by one reader)

**Evidence.**

hotwired-heated-gear.yaml:42 `advertisement_names: [BT-912, BT-712]` (should
be `local_names`), no discovery block, so the only identifier is
`0000ffb0-...` (`Identification` sweeps the key into `extensions`,
types.rs:1573-1580); spider-farmer-ggs.yaml:132 `local_name: "SF-GGS-CB"` and
gerbing-thermogauge.yaml:96 `local_name_contains: [Gerbing, Gyde]` are
likewise unread — those two survive only because their
`discovery.methods[].ble.local_name` restates the rule. The schema's
identification block has no `additionalProperties: false`, so validation
passes.

**Scenario.**

A Hotwired controller that does not advertise 0xffb0 in its scan response is
never recognised, and after the post-connect UUID bug is fixed its match is
only 'Strong by a 0xFFxx squat UUID' with no name corroboration.

**Fix.**

Upstream: rename to the schema's `local_names` / `local_name_prefixes`, and
add `additionalProperties: false` (or a lint) to `identification` so stray
keys fail validation.

### R-224 — Commands that can never render: logitech-harmony-hub http commands without path/method, tuya-wifi-gas-sensor heartbeat without body, tuya-bt-soil-tester `transport: ble` top-level commands without a characteristic

`vendor/protocol-specs/device-specs/devices/logitech-harmony-hub.yaml:213` · **low** · spec-upstream · found by spec-vs-code · unverified (low; reported by one reader)

**Evidence.**

logitech-harmony-hub.yaml:213 `get_config: {transport: http}` (also
start_activity, power_off, send_command) with no `path`/`method`;
`qualify_network` (bindings.rs:1090-1100) requires both and declines. tuya-
wifi-gas-sensor `heartbeat: {transport: tcp-json, command: "0x09
(HEART_BEAT)"}` has no `body` (bindings.rs:1130). tuya-bt-soil-tester
`pair`/`dp_query` declare `transport: ble` in the top-level block, a value no
transport arm handles (bindings.rs:1155 `_ => return None`).

**Scenario.**

These commands parse, validate against the schema, and silently resolve to
nothing; the entities that bind them are counted as hidden with no hint why.

**Fix.**

Upstream: give the Harmony commands their real transport (WebSocket on 8088
with `path`/frame), the Tuya heartbeat a `body`, and move the soil-tester's
BLE commands onto the 2b11 characteristic's `commands:`; schema-side, require
`path`+`method` when transport is http and `body` when tcp-json.

### R-222 — Four ONVIF camera specs claim the identical SSDP target urn:schemas-onvif-org:service:Media, which ONVIF devices do not announce over SSDP, so the target is both dead and ambiguous

`vendor/protocol-specs/device-specs/devices/onvif.yaml:75` · **low** · spec-upstream · found by spec-vs-code · unverified (low; reported by one reader)

**Evidence.**

onvif.yaml:75, amcrest-dahua-camera, hikvision-isapi-camera and reolink-camera
all declare `ssdp_search_targets: [urn:schemas-onvif-org:service:Media]`;
ONVIF discovery is WS-Discovery on UDP 3702 (the onvif spec's own
identity_mapping uses `wsdiscovery:uuid`), and the app's scanner only speaks
SSDP M-SEARCH (real_network_scan_service.dart:1758-1780). If a device did
answer, all four tie at Strong (`is_shared_service_type` does not list it, and
SSDP targets have no platform_fallback), with the generic `onvif` spec unable
to stand aside.

**Scenario.**

No ONVIF camera is ever identified by this target; a hypothetical responder is
badged as Amcrest, Hikvision, Reolink and generic ONVIF simultaneously.

**Fix.**

Upstream: drop the SSDP target from the three vendor specs (identify them by
`_http._tcp` txt/`server` header or MAC prefix) and mark the generic onvif
spec as the WS-Discovery platform fallback; add a `ws_discovery` discovery
method type to the schema.

### R-033 — Vizio spec's `arguments` do not describe the wire body its own `example_body` shows, and the byte-for-byte example diff only runs for Hue

`vendor/protocol-specs/device-specs/devices/vizio-smartcast.yaml:597` · **low** · spec-upstream · found by net-control-http · unverified (low; reported by one reader)

**Evidence.**

`arguments: {CODESET: 11, CODE: 1, ACTION: "KEYPRESS"}` (line 597) but
`example_body: {"KEYLIST": [{"CODESET": 11, ...}]}` (line 598-599).
rust/src/protocol/http.rs:124-143 `render_body` emits a flat object from
`arguments`, so the rendered body is
`{"CODESET":11,"CODE":1,"ACTION":"KEYPRESS"}`. The only assertion that a
rendered body matches a published example,
rust/tests/network_control_http.rs:129-155
`every_command_with_an_example_renders_it_byte_for_byte`, loads the Hue spec
only (`assert_eq!(diffed, 4)`).

**Scenario.**

Any spec author who publishes an `example_body` that the flat-`arguments`
renderer cannot reproduce ships a command the app renders wrong, and CI never
notices because the diff is per-spec opt-in. Vizio is the concrete case today.

**Fix.**

Upstream: give the Vizio commands a body shape the renderer can produce (e.g.
`arguments: {KEYLIST: [{...}]}` if nested literals are allowed, or a
`body_template`). Here: turn the byte-for-byte test into a catalogue-wide walk
in rust/tests/vendored_assets.rs — for every vendored spec, every http command
with an `example_body` must render to it (with placeholder values from the
spec's parameter examples) — so a mismatch fails CI rather than a user's TV.

### R-032 — vizio-smartcast key commands declare neither their `AUTH` credential nor their `Content-Type`, so the app cannot authenticate a press; the schema has no `headers` key for a command to declare them under

**Where.** vendor/protocol-specs/device-specs/devices/vizio-smartcast.yaml:583-1000
(every `press_*` command), :285 (`smartcast_common.request_format.http.headers`,
prose only); device-specs/schema.json `commands.additionalProperties.properties`
(no `headers`).

**Evidence.**

The app's HTTP transport now sends per-command headers: the Rust renderer
reads `headers:` off a command (name → value, `{name}` placeholders filled
from `parameters` exactly as a `body` template's are, a `source:
credential:<name>` parameter resolving from the stored credential), and the
sender puts them on the wire, a declared `Content-Type` replacing the one it
infers from the body. Nothing in the vendored catalogue declares one yet. The
Vizio spec states its needs in prose — "Content-Type: application/json on
PUTs; AUTH: <token> on authenticated calls" — but its twenty-two `press_*`
commands and three state paths declare no header and no credential, so
`credentials_for_device` returns nothing, no card asks for the token, and
every press still goes out unauthenticated.

**Fix (upstream).**

1. schema.json: add `headers` to the command object — `{"type": "object",
   "additionalProperties": {"type": "string"}}`, "request headers this
   command sends; values may carry `{name}` placeholders filled from
   `parameters`" — the same shape `websocket.connect.headers` already has.
2. vizio-smartcast.yaml: on every authenticated command declare
   `headers: {Content-Type: "application/json", AUTH: "{auth_token}"}` and
   `parameters: {auth_token: {type: string, source: "credential:auth_token",
   description: "The AUTH_TOKEN pairing issued."}}`; on the pairing
   endpoints, `Content-Type` alone. The `issues_credentials` entry for
   `auth_token` should name `pair_confirm` and its reply path
   `ITEM.AUTH_TOKEN` so the pairing flow, not the person, fills it.
3. The state reads (`/state/device/power_mode`, `/app/current`, the current
   input) are bare `state_topic` paths and can carry no header; declare each
   as a `commands` entry with the `AUTH` header and point the entity's
   `state_command` at it.
4. Render the `KEYLIST` wrapper — R-033 above.

## App-side status of the verified items (2026-09-16)

- **R-141 / R-214 (xkglow-chrome `set_rgb_color`)** — the app lets
  `template` win when a command declares both, so the zone/RGB sliders work.
  Upstream has since delivered the rest (see "Delivered by the 2026-09-26
  catalogue refresh" above): the light entity's `turn_on` resolves through
  the fixed `turn_on_white` command, so nothing here is outstanding.
- **R-211 (hisense-vidaa)** — its only identification axis is the shared
  `MediaRenderer:1`, which the matcher now treats like a SIG-assigned UUID
  (reported, never promoting), so the spec matches nothing on the network scan
  until it names a vendor-specific axis: the manufacturer / modelDescription
  descriptor narrowing its prose describes, or an mDNS type / TXT rule the
  matcher executes.
- **R-152 / R-153** — no spec change needed: the renderer now honours literal
  `body:` templates and the BLE-vocabulary numeric type names (`uint8`,
  `float`, ...) on http arguments.


## From the R-138 / R-140 fix round (2026-09-17)

The app now parses and executes what these two keys promise — `path_fallback`
/ `state_topic_fallback` ride the rendered request and the sender retries on a
404, and `initialization` blocks are resolved into an ordered connect-time
handshake — so these are what the CATALOGUE still gets wrong or cannot say.

### S-01 — `$defs/initialization` does not admit the keys six specs already use

**Where.** vendor/protocol-specs/device-specs/schema.json `$defs/initialization`
(properties: `characteristic`, `write`, `read`, `delay_ms`);
smartdawn-smart-lights.yaml:435-439 (`subscribe: true` ×2),
schlage-smart-locks.yaml:400-430 (`description` ×5),
kingsmith-walkingpad.yaml:497-512 and xkglow-chrome.yaml:153-156 (`notes`).

**Evidence.**

The step object is open, so the extra keys parse — but they are not
documented, which means nothing says what a consumer must do with them, and
two of them change what a step IS. `subscribe: true` is an operation
(SmartDawn opens both DDP notify channels before anything is sent, and a
consumer that only knew `write`/`read` would run neither step). A step with
only `description` is the opposite: prose, not an instruction — schlage's
session resumption is a fresh SPAKE2 exchange per connect whose bytes no YAML
can hold, and a consumer that treated it as an executable step would send
nothing and believe it had handshaked.

**Fix (upstream).**

Add to `$defs/initialization`'s item properties: `subscribe` (boolean, "open
notifications on this characteristic in this step"), `description`/`notes`
(string). Say in the array's description that a step with none of `write`,
`read` or `subscribe` is documentation of a handshake a client must implement
itself, not a step it can execute — the app reports those separately and
declines to run them.

### S-02 — kingsmith-walkingpad's initialization characteristic belongs to no declared service, and its "before EACH command" rule is prose a consumer cannot execute

**Where.** vendor/protocol-specs/device-specs/devices/kingsmith-walkingpad.yaml:497-512.

**Evidence.**

The block hangs off the FTMS service `00001826-…`, but its
`characteristic: d18d2c10-c44c-11e8-a355-529269fb1459` is declared in no
service in the file (the spec's own note says the parent service UUID "must be
captured from hardware"). A consumer resolving a step's service from the
catalogue therefore has only the block's owner, which is the wrong service —
the write will fail at the platform on an MC-21 unit. Separately, the same
note says KS Fit "sends this fixed 8-byte frame before EACH Control Point
command, not just once per connection", and the schema has no way to say that
as data: `initialization` is defined as "executed after connecting and before
normal commands", so a client honouring the block literally runs the preamble
once and every later Control Point write still gets CONTROL_NOT_PERMITTED.

**Fix (upstream).**

1. Capture the vendor service UUID and declare `d18d2c10-…` as a
   characteristic under it, so the step is addressable.
2. Give the schema a way to state the cadence — e.g. `when: "connect" |
   "before_each_command"` on a step, defaulting to `connect` — and mark this
   step `before_each_command`; or, failing that, declare the preamble as a
   `framing`/prefix on the Control Point characteristic, which is where a
   per-write rule belongs.

Until one of those lands the app runs this handshake once per connection and
an MC-21 unit will still refuse the second and later commands.

### S-03 — hyperice-hypervolt-plus states its handshake characteristic in upper case

**Where.** vendor/protocol-specs/device-specs/devices/hyperice-hypervolt-plus.yaml:209-211
(`characteristic: "31CB4570-3c31-4e56-8c2b-e8f479d2b056"`) against :224
(`uuid: "31cb4570-3c31-4e56-8c2b-e8f479d2b056"`).

**Evidence.**

Cosmetic but load-bearing for a consumer that compares UUID strings: the app
matches case-insensitively, so this resolves, but the file is inconsistent
with itself and with the rest of the catalogue, which is lower-case
throughout.

**Fix (upstream).** Lower-case it.

### S-04 — a BLE command parameter's code table is written `values:`, which the schema does not declare

**Where.** `device-specs/schema.json`, the BLE command parameter block
(`services[].characteristics[].commands.*.parameters.*`), against
`devices/elk-bledom-led-strip.yaml` (`set_light_on_off.state`,
`set_scheduler.on_off`, `set_mic_on_off.state`), `devices/lotuslamp-x.yaml`
(`set_timer.timer_type`) and `devices/wl-smartled-pixel-strips.yaml`
(`set_brightness.light_mode`, `set_channel_mask.state`, `set_mic_on_off.state`,
`set_timer.mode`, `query_timer.mode`).

**Evidence.**

Nine parameters across three specs carry `values: {0: off, 1: on}` — a raw →
label code table, the same shape the schema DOES declare on a `format` field
and on a network command's parameter. The BLE parameter block declares no such
key: its vocabulary for an enumeration is `allowed` (the values) plus `labels`
(their names, paired by index). The block does not set
`additionalProperties: false`, so all nine validate, and a consumer that
implemented only what the schema declares saw a parameter with no constraint
at all and drew a 0..255 slider over a two- or four-value switch.

Both spellings say the same thing, and the schema says one of them twice: the
code table is `values` for a reading and `allowed`+`labels` for a write, which
is a difference in direction, not in meaning.

**Fix (upstream).** Either:

1. Declare `values` on the BLE command parameter, with the same description
   the `format` field's carries, and say how it relates to `allowed`/`labels`
   (values IS the set; labels name what allowed lists); or
2. Rewrite the nine parameters as `allowed` + `labels` and say in the block's
   description that `values` is a decode-side key with no meaning here.

The app reads both today (`Parameter::allowed_with_labels`), preferring
`allowed` where a parameter writes both, so either fix is compatible with what
ships.

### S-05 — `state_command`'s own example names something the spec describes nowhere

**Where.** `device-specs/schema.json`, `entities[].state_command`, against
`devices/divoom-pixoo.yaml:502,510,515,520` and
`devices/sony-bravia.yaml:1179,1447,1452,1457`.

**Evidence.**

The key's description ends "Names a command in the spec's own
`http_endpoints`/command vocabulary" — and its example, `'Channel/GetOnOff'`,
is a Divoom WIRE command that appears in neither of those places in
divoom-pixoo.yaml. Sony's four sensors do the same with JSON-RPC method names
(`getPowerStatus`, `getPlayingContentInfo`, `getVolumeInformation`), which the
spec's own notes describe as a transport gap.

A consumer that believes the sentence cannot render a request for any of the
eight: there is no method, path or body to build one from. A consumer that
believes the example has to invent the envelope the vendor's API wants, which
is per-device knowledge the spec exists to carry. The app takes the sentence,
so those eight entities no longer claim a state poll.

**Fix (upstream).** Pick one and make the other conform:

1. If `state_command` is a NAME, give each of the eight an `http_endpoints`
   entry (or a `commands` entry) carrying the method, path and request body
   that fetches it, and point `state_command` at that name. Divoom's is one
   POST to `/post` with `{"Command": "Channel/GetOnOff"}` — the spec already
   documents that envelope for its write commands; and replace the key's
   example with one that resolves.
2. If it is a wire-protocol token to be posted to `state_endpoint`, say so in
   the description, and define how a consumer builds the request around it
   (which is a per-API question the schema would then have to answer).

Sony's four are additionally blocked on the JSON-RPC-plus-auth-header
transport their own notes name; the entities can stay declared, but a
consumer should not be told a poll exists that nothing can issue.

### S-06 — a BLE discovery `manufacturer_data.pattern` does not say whether it starts at the company-id bytes

**Where.** `device-specs/schema.json`,
`discovery.methods[].ble.manufacturer_data` (`match`, `pattern`, `mask`),
against `devices/ideal-led.yaml`, `devices/magic-display.yaml`,
`devices/shining-glasses.yaml`, `devices/shining-mask.yaml` on one reading and
`devices/banlanx-sp6xxe.yaml`, `devices/braun-silk-expert-pro5.yaml`,
`devices/emazinglights-spectra.yaml` on the other.

**Evidence.**

Nine vendored matchers declare a `pattern`, and they measure it from two
different places. The four `company_id: 21076` specs write patterns that
INCLUDE the company-id bytes: ideal-led's `54520061` is "TR" (0x5254
little-endian = 21076) followed by `00 61`, and its own description says the
payload "starts with 0x54 0x52 0x00 0x61". banlanx-sp6xxe and
braun-silk-expert-pro5 say the opposite in as many words — "match on the
payload after the two company-ID bytes" — and their two-byte patterns only
make sense that way; emazinglights-spectra's `48554231` ("HUB1") is likewise
the payload after company `0x454C` ("LE").

The schema says nothing about the origin, so a consumer must guess, and either
guess mismatches half the set. This matters most for exactly the specs that
NEED the pattern: the four sharing company id 21076 are distinguishable by
nothing else, so a scan either ranks all four equally or, with the wrong
origin, matches none of them.

**Fix (upstream).** State the origin in `pattern`'s description — the natural
reading is "the manufacturer-specific AD payload AFTER the two company-id
bytes, since `company_id` already matched those" — and rewrite whichever group
disagrees with it (the four 21076 patterns become `0061`, `0027`, `0041`,
`004e` under that reading). While there: say that `mask` must be the same
length as `pattern`, and that a `masked` match compares
`payload & mask == pattern & mask`.

The app executes none of these today; the ambiguity is why.

### S-07 — lg-webos publishes no per-command `example_body`, so its 32 frames have nothing to diff against while Samsung's 38 do

**Where.** `devices/lg-webos.yaml`, `commands` (all 32), against
`devices/samsung-tizen-tv.yaml`, which publishes `example_body` on 38 of its
39 commands.

**Evidence.**

Samsung declares the exact wire frame for every WebSocket command it carries
(`example_body: '{"method":"ms.remote.control","params":{...}}'`), which is
what lets `rust/tests/websocket_control.rs` compare the renderer's output with
the catalogue byte for byte — the discipline Hue, Roomba and Wemo already
have. LG declares none. It publishes ONE frame, in prose:
`protocol_details.remote_common.request_format.example`
(`'{"id": 12, "type": "request", "uri": "ssap://audio/volumeUp", "payload": {}}'`),
which the same test file diffs — but that covers one command out of 32, and it
is a prose example rather than a field a consumer can enumerate.

The gap is not cosmetic for this spec in particular. LG is the two-socket
device: nine of its commands ride a `pointer` channel that speaks
line-structured plain text (`type:button\nname:HOME\n\n`) on a socket the TV
hands out at runtime, and the other twenty-three ride the JSON `ssap` socket.
A command that lands on the wrong socket is accepted and ignored, which on a
TV is indistinguishable from broken hardware. The test can only assert the
SHAPE of those frames today (it checks the channel, the `type:button` prefix
and the trailing blank line); with `example_body` it could assert the frames.

**Fix (upstream).** Add `example_body` to each of lg-webos.yaml's commands,
spelled exactly as Samsung's are — the rendered JSON for the ssap commands
(with a pinned `id`, as the prose example uses 12), and the literal text frame
including its `\n\n` terminator for the nine pointer buttons. The app side
needs no change: `rust/tests/websocket_control.rs` already enumerates
`example_body` for Samsung and would pick LG's up the moment they exist.

While there: the prose example in `request_format` and the per-command bodies
should agree on the `id` they use, so a reader is not left wondering whether
12 means something.

### S-08 — `payload_formats.V1Envelope` states its shape as prose, so no decoder can follow it

`device-specs/devices/hue-bridge.yaml:344` declares the CLIP v1 outcome
envelope with a `parse_rules:` list of six English sentences: which shape is an
envelope, what a `success` element means, what an `error` element carries, and
which three error types a client has to treat specially (101 keep polling, 1
re-pair, 201 write `on` alongside `bri`). Every one of those is a decision a
decoder has to make, and none of them is expressed in a form a decoder can
read — so the rules are transcribed by hand into
`lib/services/hub_http_client.dart` (`checkV1Envelope`, `parseV1Envelope`),
which is the one piece of device knowledge in a transport class that otherwise
only moves bytes (R-053).

The ask: give the schema a way to state an outcome envelope — the container
shape, where the error type and description live, and which types are
retryable, terminal, or a documented precondition — so the envelope can be
decoded from the spec rather than mirrored in a client. Hue is the only
catalogue entry that needs it today, but "the HTTP status says nothing, read
the outcome from the body" is a common REST shape and the next such device
would otherwise be transcribed by hand too.

### S-09 — a spec cannot say "these devices are driven through a controller, and here is the controller"

`lib/screens/wifi_scan_screen.dart` holds a list of Ubiquiti platform prefixes
(`UNVR`, `UDM`, `UCKP`, `UCK-G2`) and the pictograms that mean "camera", so the
Wi-Fi tab can tell the user a camera it found is managed in UniFi Protect and
point at the controller on the same network. Those are product facts about one
vendor's hardware, sitting in a screen: a new Ubiquiti model is a spec refresh
everywhere else in this app and a Dart edit here (R-086).

The ask: a way for a spec to declare that its devices are driven through a
controller rather than individually, and how to recognise that controller among
discovered devices — something like a `managed_by:` block naming the
controller's search target and a platform pattern. Rust could then answer "is
this device driven elsewhere, and where is elsewhere" from the catalogue, the
way it answers every other identification question, and the client would hold
no vendor list at all. Ubiquiti is the case in hand; anything with a hub or an
NVR has the same shape.

---

## Audit, 2026-09-17: knowledge in the app that belongs in the catalogue

A read-only sweep of `lib/` and `rust/src/` for device, vendor or protocol
knowledge hard-coded in the app rather than declared by a spec. Ten findings
where the knowledge could realistically move; the sweep also separated out the
cases that are genuinely platform or transport concerns, and the ones whose
code comment already explains why they cannot move, so this list is only the
actionable part. Ordered by how much each would reduce "adding a device means
editing the app".

### S-10 — `discovery.methods[].udp_broadcast` was declared by ten specs and executed by none

**Partly addressed in the app.** The blocks are now read as data and the
probes that carry a payload are sent (`CatalogueHandle::udp_broadcast_probes`,
and the catalogue transport in `real_network_scan_service.dart`). What remains
below is what the SPEC still has to change. The count is also corrected: the
original filing said thirteen, counting three specs that mention
`udp_broadcast` but declare no method — both `frigidaire-*-ac` name a SoftAP
provisioning port under `provisioning_local_only`, and `squeezebox-slimproto`
describes a player finding a server, which is not a probe this app sends.

Ten specs carry a real block (`irobot-roomba`, `tplink-kasa-smart-plug`,
`ubiquiti-unifi-device`, `mikrotik-routeros`, `tuya-generic-device`,
`tuya-wifi-gas-sensor`, `unifi-protect-camera`,
`limitlessled-milight-bridge`, `aqara-hub`,
`synology-diskstation`). Rust read `discovery.methods[]` only for
`ble_scan.local_name` and the mDNS keys; `spec/types.rs` says the rest is
"preserved unexecuted".

So eight vendor probes are written in Dart instead —
`real_network_scan_service.dart` holds the ports (LIFX 56700, Ubiquiti 10001,
MNDP 5678, Tuya 6666/6667, Kasa 9999, Yeelight 1982, Govee 4001→4002, Roomba
5678), the broadcast addresses, the reply parsers with their TLV type bytes,
and the `Roomba-`/`iRobot-` hostname prefixes. The probe payloads are Rust
constants (`roomba::DISCOVERY_PROBE = b"irobotmcs"`, and the Kasa and LIFX
equivalents). A comment in that file states that the Roomba transport "takes
its probe from the spec"; it does not — that was verified.

Two consequences, both live today. Six of the thirteen specs declare a probe
the app cannot run, so those devices are undiscoverable however well their
spec is written. And two probes the app does run emit lan-protocol tokens no
spec declares (`govee-lan`, `yeelight-ssdp`), so they can never promote a
match even though eight Govee and Yeelight specs exist.

The schema mostly already covers it: the arm carries `port`,
`broadcast_address`, `probe_hex`, `passive_ok`, `response_format` and
`identity_mapping`, and Kasa already ships its XOR-ciphered probe as
`probe_hex`. To cover the rest it needs `multicast_group` and a `listen_port`
distinct from the send port (Govee sends to 4001 and listens on 4002; Yeelight
is multicast), and a TLV dialect for `identity_mapping.source` — which that
key's own description already contemplates as `tlv:0x0005`.

**Related, and worth fixing in the same pass:** `discovery.methods[].ble
.manufacturer_data.{pattern,mask,match}` is likewise parsed and never
executed — Rust matches company id equality only. S-06 covers the ambiguity
about where the pattern starts; this is the separate fact that nothing reads
it at all.

### S-11 — the "this identifier proves nothing" list is a Rust `matches!`, not a registry

`is_shared_service_type` in `device_api.rs` holds twenty service types and
search targets that must never promote a match on their own: `upnp:rootdevice`,
`ssdp:all`, the three generic UPnP device types, `_hap`, `_airplay`, `_raop`,
`_companion-link`, `_googlecast`, `_http`, `_https`, `_ipp`, `_ipps`,
`_printer`, `_pdl-datastream`, `_workstation`, `_device-info`,
`_services._dns-sd._udp`. It affects every Wi-Fi spec in the catalogue.

Its BLE twin already does this the right way: `is_sig_assigned_service` reads
`registries/bluetooth-service-uuids.tsv` from this repo, and its doc comment
calls the two halves of one rule. The ask is the sibling asset —
`registries/shared-service-types.tsv`, one type per line with a reason column,
pulled by `update-specs.sh` and read the same way. **No schema change at all.**

Why it is worth doing: R-211 was a defect whose fix was adding two strings to
that `matches!`, which shipped as an app release rather than a spec refresh. A
new ecosystem type — `_matter._tcp`, `_meshcop._udp` — is a Rust edit today.

### S-12 — a `format:` field cannot state its device class, so the app guesses from English

`ha_sensor_mapping.dart` decides the Home Assistant device class a reading is
permanently registered under by testing the field's NAME for the substrings
`battery`, `humid`, `temp`, `lux`, `illumin`, `pressure`. The same guessing
feeds icon choice and sensor banding. It affects every BLE sensor spec: 92
bundled `format:` fields, 69 of which carry no unit either.

The file says so itself: "The class is inferred from the field name — the
spec's `format:` block has no device-class vocabulary of its own — but the
UNIT is the spec's to state."

The ask is one additive key: `device_class` on
`services[].characteristics[].format[]`. The vocabulary already exists at
`entities[].device_class`; it is simply not available where a BLE reading is
described. Verified against the schema: `device_class` appears only under
`/properties/entities/items/properties`.

### S-13 — `entities[].commands` can name a command but cannot bind an argument to a role

A role maps to a command NAME and nothing else, so a device whose verbs are
one opcode plus an argument byte cannot express itself. FTMS is the case in
hand: stop and pause are both `stop_or_pause`, distinguished by `action: 1`
versus `action: 2` — and those two bytes are consequently written into a
Flutter widget (`treadmill_control_card.dart`).

That widget also carries a fallback list of eighteen vendor command names
(KingSmith's `start_belt`/`stop_belt`, UREVO's five `ur_*` verbs, an `ft_*`
class, FTMS's three) and uses `unit == 'km/h'` to decide which parameter is the
speed. The code is honest about this being a legacy path — the entity layer
wins wherever it resolves, and the names are "the fallback for specs that
predate the entity bindings" — so half the fix is specs declaring
`entities[].key`. The other half needs the schema.

Ask: let a role's value be either a string or `{command: <name>, values:
{<param>: <literal>}}`. General rather than treadmill-shaped — any device with
one opcode and a selector argument needs it.

### S-14 — the `image_upload` feature cannot state a palette ceiling, so one device's limit is applied to twelve others

The LED editor quantizes every panel to sixteen colours. That number belongs to
exactly one codec: SmartDawn's TUTU run-length format packs its palette index
into a nibble, which is intrinsic and genuinely cannot be a spec number *for
that codec*. But it is applied unconditionally to all thirteen specs that reach
the editor, including seven 1-bit bitmap devices whose real limit is two
(`cat-printer`, `cat-printer-mxw01`, `fichero-d11-printer`, `niimbot-d110`,
`brother-ql-1110nwb`, `bluetooth-led-name-badge`, `magic-display`) and five
whose formats have no palette constraint at all (`autobaba-led-backpack`,
`nyan-bt-image-controller`, `led-space`, `idotmatrix`).

Ask: `features[].max_palette_colors` on the `image_upload` feature, absent
meaning no constraint. This folds into the same "more fields on the
image_upload feature" ask R-219 already makes.

### S-15 — Brother QL print geometry and the DK media table are Rust constants, though the spec states them

`render_brother_ql_test_label` hard-codes a 1296-dot head, a 44-dot right dead
zone, 300 dpi as `mm * 3000 / 254`, a die-cut undershoot of one eighth, and a
400-row continuous strip. `brother-ql-1110nwb.yaml` already declares every one
of those under `protocol_details.brother_ql_raster_protocol.geometry` (`dpi`,
`bytes_per_row`, `head_dots`, `invalidate_bytes`, `min_length_dots`,
`max_length_dots`, `additional_offset_right_dots`) and gives exact dot counts
per DK roll under `media.rolls[]` — the table the millimetre arithmetic is
approximating.

Ask: promote `geometry` and `media.rolls` out of untyped `protocol_details`
into a declared block (`features[].print_geometry` and `features[].media[]`)
so Rust can resolve them by key. Distinct from R-219's brother_ql line, which
is about the raster opcodes; this is geometry and media.

The narrow-media caveat should stay in code: `brother_ql.rs` explains that
getting it exactly right is a hardware-calibration question nobody has driven,
which is a fair reason for that one number and not for the rest.

### S-16 — Rabbit Air's GATT addresses live in Rust because its spec declares no `services:` block

`rabbit_air_ble.rs` holds the service and command-characteristic UUIDs and the
framing scheme (a two-byte little-endian length prefix, then fixed chunks), and
exposes them as spec-less FFI calls. The facts do exist in the spec, but as
`protocol_details.ble.gatt` — a vendor-named prose block nothing parses. A
comment in `rabbit_air_setup_screen.dart` claims the GATT addresses "come from
the spec"; they do not.

Ask: declare the pair as an ordinary `services[].characteristics[]` entry with
`properties: [write, indicate]` and a `framing:` block. The framing vocabulary
already exists and is exercised; it needs one new named scheme value,
`length_prefixed_le16`, registered beside `daniao_fragment`.

### S-17 — a device whose control surface is a byte stream is admitted by naming its handler

`network_control_provider.dart` keeps a raster label printer from being dropped
by the empty-entity check with `protocolHandler == 'brother_ql_raster'`. The
reasoning is right — such a device resolves no entities because its surface is
a raster stream — but the predicate names one handler for what is a class:
Niimbot, the cat printers, any future raw-stream device.

Ask: `features[].type: raster_print` (the enum is already
`image_upload|firmware_update|audio_upload|stored_upload`, so this is one more
value), or a capability flag Rust surfaces, so the question becomes "does this
device have a non-entity control surface".

### S-18 — LIFX's white range is declared by the spec and ignored by the code

`lifx.rs` fixes `KELVIN_MIN 1500`, `KELVIN_MAX 9000`, `KELVIN_DEFAULT 3500` and
builds the user-facing slider from them, mirrored again in
`network_light_card.dart`. `lifx-z.yaml` already declares
`set_color.parameters.kelvin: {min: 1500, max: 9000, default: 3500}`.

No schema change needed — this is the clean case where the spec says it and
the code does not look. A LIFX White 800 (2700–6500 K) is a Rust edit today.
The file's broader argument for hard-coding is sound and should be left alone:
the wire layout, field offsets and HSBK packing are not in the YAML and cannot
be. A per-product limit is not wire layout.

### S-19 — air-quality verdict bands are one vendor's shipped defaults applied to every device

`sensor_reading_level.dart` bands radon at 100/150 Bq/m³, CO₂ at 800/1000 ppm,
VOC at 250/2000 ppb, humidity at 25/30/60/70 %, PM2.5 at 10/25, PM10 at 20/50
and battery at 20/10 %. The file records that four of the seven are Airthings'
shipped defaults, transcribed from that spec's own UI-settings notes.

Ask: `entities[].bands: [{level: fair, above: 100}, {level: poor, above: 150}]`,
with a two-sided form for humidity. Worth noting the Airthings device reports
its own thresholds over `griffin_ui_settings`, so a declarative version would
be strictly more honest than a transcription. Lowest priority of these — the
current numbers are defensible — but it is the same shape as the rest.

### S-20 — the Aqara hub's probe payload is not expressible, so it lives in prose

`aqara-hub.yaml` declares a `udp_broadcast` method with `port: 10008`, a
multicast `broadcast_address: 230.0.0.1`, `passive_ok: false` — and no
`probe_hex`. It is the only block in the catalogue that says neither what to
send nor that the device speaks first, so a client reading the schema alone
gets nothing it can act on.

The reason is in the notes, and it is a real limit rather than an omission: the
datagram is `{"command":"whois","address":"<your LAN IP>","port":"<your UDP
listen port>"}`, so the payload depends on the sending phone. No fixed hex
string can stand for it.

Ask: a templated payload alongside `probe_hex` — say `probe_template` with a
small set of substitutions the client fills in (`{local_ip}`, `{listen_port}`),
and a `response_port` for the unicast reply the hub sends back. Two other
blocks would use the same mechanism if it existed; Govee sends to 4001 and
listens on 4002, which S-10 already asks for.

Also worth stating: this is the catalogue's only `broadcast_address` that is a
multicast group rather than a broadcast address. A client has to JOIN it, not
broadcast to it, and nothing in the block says which. A `multicast: true` flag,
or the `multicast_group` key S-10 asks for, would settle it.

### S-21 — a spec can declare a probe but no token to recognise the answer by

`identification.lan_protocols` is what a device that answered a vendor probe is
matched on: the app tags the discovered device with the token and the matcher
treats it as a strong, never-shared identifier. Eight specs declare one.

Two specs that declare a `udp_broadcast` probe do not:
`limitlessled-milight-bridge` and `synology-diskstation`. The app can now send
their probes and read the MAC and module out of the reply, and the device
appears on the Wi-Fi screen — but nothing joins it back to the spec that found
it, so it is listed as an unidentified host rather than as a MiLight bridge.

Ask: every spec declaring a `udp_broadcast` probe should also declare a
`lan_protocols` token for it. The probe and the token are two halves of one
fact, and a schema rule requiring the second where the first exists would keep
them together.

### S-22 — `identity_mapping.source: tlv:<name>` names a field the spec never defines

Four probes read their identity out of a TLV reply and name the field by a
word: `tlv:mac`, `tlv:serial`, `tlv:hostname` on `synology-diskstation`, and
the same shape on the Ubiquiti pair. Nothing anywhere says which TLV tag number
carries `mac`. The app's Ubiquiti and MikroTik parsers know, because the tag
numbers are hardcoded in `real_network_scan_service.dart` from vendor
documentation; a client with only the spec cannot follow.

This is why the generic reader executes `json:`, `csv:` and `payload` sources
and refuses `tlv:` outright. Reading a MAC from a guessed offset is worse than
finding no MAC, because the MAC is what the device is remembered by.

Ask: either name the tag number in the source (`tlv:0x0005`, which the schema's
own description for that key already contemplates) or give the spec a
`tlv_fields:` table mapping name to tag. The Synology block is the sharper case
— its notes say the reply carries a `SYNO` magic and that the project has never
driven a unit, so the field names appear to be aspirational rather than
observed. Until it says how to recognise a `findhostd` datagram, that probe
cannot be executed safely: it is `passive_ok`, so honouring it means binding UDP
9999 and treating whatever arrives as a NAS.

## Found 2026-09-26, while stopping Apple devices matching as a Nuki

### S-26 — emazinglights-spectra's Apple-ID prefix disagrees with its own prose

`discovery.methods[].ble.manufacturer_data` on emazinglights-spectra.yaml
declares `additional_company_ids: [76]` beside `pattern: "48554231"` (`HUB1`),
so under Apple's 0x004C the matcher looks for a payload starting `HUB1` —
while the block's prose says that under 0x004C the payload reads `EHUB1`.
The app implements the schema's meaning (an additional id is an equivalent
alternative, same pattern), which is inert in practice — no Apple Continuity
message type is 0x48 — but the spec should either give 0x004C its own
matcher with the `EHUB1` prefix or drop the additional id.

## Found 2026-09-24, while catching up with upstream #61

S-23 (DIAL in `shared-service-types.tsv`), S-24 (what `labels` name beside a
`min`..`max` range) and S-25 (`key` on the TV specs' remaining remote keys)
were all delivered by the 2026-09-26 refresh (upstream 70634ce06): the
registry lists both DIAL search targets, upstream's own test suite now checks
that a labelled range carries one label per value, and the TV specs carry
`power_toggle`, `play`/`pause`/`stop`/`previous`/`next`/`record`, `num_0`…
`num_9` and the colour keys. Closed here on 2026-09-26; what remains is the
extension below.

### Also worth extending an existing ask

S-09 (devices driven through a controller) should also cover the sixteen
Ubiquiti platform prefixes that map to glyph tokens in
`real_network_scan_service.dart`. Its stated reason — that the platform is only
known at discovery, from the wire — explains when the value arrives, not why
the MAP lives in the app. A `platform_pictograms:` table on the UniFi spec
would close it.

## Found 2026-11-07, while reading Wi-Fi state by role

The app now reads every role an entity's `state_mapping` names, not only
`value` (`read_network_entity_roles`), walks a path that steps into an array
inside the JSON text the flatteners keep for it (R-043), and seeds the light,
cover and switch cards and the group runner's power check from those roles.
These are the Wi-Fi entities that still read nothing, because the spec
does not say where their state is in a form a consumer can follow.

### S-27 — wled-controller maps its readings as paths into `GET /json`, but polls `/json/state` and `/json/info`; and names its power `on` and its readings `state`

**Where.** vendor/protocol-specs/device-specs/devices/wled-controller.yaml:886-913
(the three entities), against the same file's `/json/state` endpoint
(:380-418) and `/json/info` (:460-); and `device-specs/schema.json`, the
`state_mapping` description.

**Evidence.**

All three entities poll a `state_topic`: the light and "Realtime source
active" `/json/state`, "Uptime" `/json/info`. The spec's own `/json/state`
endpoint is "The state object alone": `on`, `bri`, `transition`, `ps`, `pl`,
`nl`, `udpn`, `live`, `lor` and `seg` at the root, so a real reply reads
`{"on":true,"bri":128,"seg":[{"col":[[255,160,0],[0,0,0],[0,0,0]],"fx":0,…}],"live":false,…}`.
The mappings are written as if the reply were `GET /json`'s envelope, where
that object sits under `state`: `"on": "state.on"`, `brightness: "state.bri"`,
`rgb: "state.seg[0].col[0]"`, `effect: "state.seg[0].fx"`, `state:
"state.live"` — and Uptime's `state: "info.uptime"` against a `/json/info`
reply whose `uptime` is at its root. The schema says a mapping path is
"resolved from the response root", so none of the six resolves. The schema's
own example for HTTP paths (`'state.on'`, `'state.bri'`) is the `/json` shape,
which is likely where these came from.

The role names miss too. The light's power is `"on"` (quoted, since YAML 1.1
reads a bare `on` as `true`) where the schema's vocabulary and every other
light in the catalogue write `is_on`; the binary sensor and the sensor name
their reading `state` where the schema's "the reading itself" is `value`, as
ratgdo's binary sensors and every Envoy sensor write it.

Checked against the app on 2026-11-07: `read_network_entity_roles(wled,
"WLED", {on: "true", bri: "128", live: "false", seg: "[…]"})` — the reply
above as the flattener keys it — answers no roles, and `read_network_entity`
for "Realtime source active" answers None. The WLED light card opens with its
power and brightness unknown, and the realtime and uptime tiles never read.

**Fix (upstream).**

Write the paths from the root of the reply the entity polls, with the
catalogue's role names:

```yaml
state_mapping:
  is_on: "on"
  brightness: "bri"
  rgb: "seg[0].col[0]"
  effect: "seg[0].fx"
```

`value: "live"` on "Realtime source active" and `value: "uptime"` on
"Uptime". (Polling `/json` instead and keeping the `state.` prefix would also
resolve, but the spec itself calls `/json` wasteful as a poll.) And reword the
schema's `state_mapping` example so it does not teach the `/json` envelope for
a `/json/state` poll: the paths are relative to what the entity's own
`state_command` or `state_topic` returns.

What the app needs: `is_on` is the role the light card and a group turn-off
read power from (a JSON boolean needs no `on_when`/`on_value`); `brightness`
is the slider's; `value` is what a sensor and a binary sensor read. A path
into `seg` needs nothing new — the app walks `[n]` and `.name` inside the
array text the flattener keeps under `seg`.

### S-28 — sengled-wifi-bulb's light declares no `state_mapping`; its state rules are prose the vocabulary cannot yet hold

**Where.** vendor/protocol-specs/device-specs/devices/sengled-wifi-bulb.yaml:968-987
(the entity), :449 (the reply envelope), :469-473 (`state_decoding`),
:519-546 (`payload_formats.SearchDevicesReply`), :723-732 (`get_state`,
`get_brightness`).

**Evidence.**

The light names `state_command: "get_state"` (search_devices) and no
`state_mapping`, so a consumer has nothing to read its state by. The rules
are in prose: power is on when ANY of R, G, B, W reports `freq == 0` (white
bulbs carry W alone); brightness is "best read with get_brightness", a
different command (`result.brightness`, 0-100); colour and colour temperature
are not readable back and should be cached. Two of these the `state_mapping`
vocabulary cannot say today: a power rule over several paths (a role is one
path, which `on_when`/`on_value` compare), and a role read from a command
other than the entity's own `state_command`. The reply also wraps its fields
in `result` (`{"func":"search_devices","result":{"R":{"freq":0,"value":255},…}}`,
line 449), while SearchDevicesReply names them relative to it (`R.freq`), so
a mapping copied from that table would miss by one level.

Judgement: a spec (and schema) gap, though not what blocks the bulb in this
app today. Its commands are plain JSON over `udp`, and the app's only `udp`
handler is Rabbit Air's, admitted by `protocol_handler`, which this spec does
not declare — so the entity is hidden and counted. When a Sengled handler
exists it will still have no state to read.

**Fix (upstream).**

1. Give the schema an any-of power rule — e.g. `is_on_any: [<path>, …]`
   beside `on_value`, "on when any listed path reads as on" — and a way for a
   role to name its own command (`brightness: {command: get_brightness,
   path: result.brightness}`), or say which of the two the catalogue would
   rather do instead.
2. Map the light with them: `is_on_any: ["result.R.freq", "result.G.freq",
   "result.B.freq", "result.W.freq"]`, `on_value: 0`, and brightness from
   `get_brightness`'s `result.brightness`.
3. Declare a `protocol_handler` naming the plain-UDP JSON framing, as
   tplink-kasa-smart-plug names `tplink_smarthome`, so a consumer can tell
   whose framing this `udp` is.

### S-29 — Yeelight's state mapping names `get_prop`'s request parameters, not paths into its positional reply; yeelight-wifi maps no state at all

**Where.** vendor/protocol-specs/device-specs/devices/yeelight-cube-lamp.yaml:426-460
(`get_prop` and its `returns`), :621-650 (the entity), :277
(`protocol_handler`); yeelight-wifi.yaml:252-265 (`get_state`, the entity).

**Evidence.**

`get_prop` is `tcp-json`: one CRLF-terminated line,
`{"id":1,"method":"get_prop","params":["power","bright","ct","rgb","hue","sat","color_mode","name"]}`,
answered `{"id":1,"result":["on","100","4000","16711680","359","100","2","Desk"]}`
— the values in request order, keyed by nothing. The cube lamp maps
`is_on: "power"`, `brightness: "bright"`, `color_rgb: "rgb"`, `color_temp:
"ct"`: the request's parameter names. A mapping path is "resolved from the
response root", where there is no `power`, only `id` and `result`. The
entity's notes say the reply is positional and leave the zip to the consumer
("track the request's own order"), and `returns:`, which does list the eight
in order, is documented as descriptive ("What the call answers with, when
that is worth stating"), not as a positional decoder.

yeelight-wifi.yaml is a step behind: its `get_state` command exists, but the
"Yeelight" light names neither a `state_command` nor a `state_mapping`.

Judgement: spec gaps, both. Separately there is an app gap, and it is what
hides both lights today: the app frames `tcp-json` only for TP-Link
(`protocol_handler: tplink_smarthome`). The cube lamp names `yeelight_lan`,
which the app does not implement yet; yeelight-wifi names no handler at all,
so even an app that spoke Yeelight's CRLF framing could not tell from that
file that it applies.

**Fix (upstream).**

1. Write the cube lamp's paths from the reply root, by position in the
   request: `is_on: "result[0]"` (keeping `on_value: "on"`), `brightness:
   "result[1]"`, `color_temp: "result[2]"`, `color_rgb: "result[3]"`. The
   app walks `[n]` inside the array text its flatteners keep under `result`,
   so these read as written. Or, if names are preferred, let the schema state
   that a command's `result` array lines up with its `returns`, and that a
   mapping path may name a `returns` entry.
2. yeelight-wifi: bind `state_command: "get_state"` and the same mapping, and
   declare `protocol_handler: "yeelight_lan"` as the cube lamp does.
3. Minor, while there: the catalogue spells the white-point role two ways,
   Elgato's `color_temperature` and Yeelight's `color_temp`. The app reads
   both; the schema's role list names neither.


## Found 2026-11-07, while implementing Enphase XBee status reads

### enphase-iqbattery-ble reverses the relay frame IDs in its prose

`vendor/protocol-specs/device-specs/devices/enphase-iqbattery-ble.yaml:121`,
:202, :222-223, :233, :239-240 and :252-253 call `0xAD` the client-to-radio
frame and `0x2D` the response. Digi's public packet classes say the opposite:
[`UserDataRelayPacket`](https://github.com/digidotcom/xbee-java/blob/master/library/src/main/java/com/digi/xbee/api/packet/relay/UserDataRelayPacket.java)
is `0x2D`, with a frame ID and destination interface;
[`UserDataRelayOutputPacket`](https://github.com/digidotcom/xbee-java/blob/master/library/src/main/java/com/digi/xbee/api/packet/relay/UserDataRelayOutputPacket.java)
is `0xAD`, with a source interface and no frame ID.

The app therefore sends `0x2D` with destination SERIAL and the Enphase
`[type, 0]` status request, and accepts `0xAD` replies whose source byte is
followed by the response payload. Reverse these descriptions upstream;
the destination/source fields and the simple request/response payload layout
are otherwise correct. This is a documentation correction, not a reason to
edit the vendored subtree or to reverse a working client's frame IDs.

Resolved upstream in liberatedbread/liberatedbread-protocol-specs#84 (merged
2026-11-08) and pulled into this repository by the normal subtree refresh in
liberatedbread/liberatedbread-mobile#96.


## Found 2026-11-08, while implementing `yeelight_lan`, `limitlessled_legacy_8899` and SenseME discovery

### yeelight-cube-lamp states the LAN Control toggle three ways

`protocol_details.yeelight_lan_protocol.authentication` says access "is gated
by the device's LAN-control setting", and `setup.credentials.notes` says the
port is unauthenticated "once LAN control is on"; `setup.notes` and the cloud
`local_alternative` call the same toggle an open question, with community
drivers connecting directly. yeelight-wifi says flatly that the port does not
answer until it is on. The app takes the cautious reading and names the toggle
when a connection fails. Settle it upstream once a cube has been asked.

### yeelight-wifi names no handler, so plain bulbs stay dark (S-29 fix 2)

Still open, and it now has a visible consequence: the handler works, and the one
thing keeping a bulb's own spec from using it is that field. A bulb that answers
`wifi_bulb` is meanwhile offered the cube spec first, on catalogue order, because
the `yeelight-ssdp` token cannot tell them apart and nothing executes the cube's
`response_match` on the `support` header. The app reads that header only to
decide whether to draw per-row colour.

### limitlessled-milight-bridge: the hue byte's range is stated two ways

`rgbw_commands.set_color` gives "0x00 .. 0xF0 in 0x10 steps", while
`payload_formats` and the `set_color` parameter give 0-255. The app computes on
the three anchors the spec names and sends any byte; if the steps turn out to be
real, it should round to them.

### limitlessled-milight-bridge: zones are prose, with no parameter (and S-21)

`arguments.command` is `"0x42 (all) or 0x45/0x47/0x49/0x4B (zone 1-4)"` and the
hue's addressing is a note, so the app parses that one sentence as a closed
grammar and carries the zone beside the declared parameters. A `zone` parameter
and a byte table would be data. S-21's missing `lan_protocols` token is worked
around by matching on the spec's own `protocol_handler`; declaring the token
makes that fallback unused without further change here.

### limitlessled-milight-bridge: the HF-A11 probe cannot tell generations apart

The spec's own comment says later legacy firmware AND v6 bridges answer
`HF-A11ASSISTHREAD`, with the same CSV shape, and only legacy takes these frames.
A v6 bridge is therefore offered controls that send to a port it ignores, and
since the protocol is write-only nothing can notice. A distinguishing field in
the reply, or a harmless v6 session-init probe declared as data, would fix it.

### big-ass-fans-senseme: the probe's local port is prose

The `udp_broadcast` notes say to send from local UDP 31415 and that the block has
no slot for it, but the schema has `listen_port`. Stating it would let the app
drop its dialect-keyed fallback. `response_format` has no delimited-ASCII value,
either, which is why the catalogue key reads `31415/unspecified`.

