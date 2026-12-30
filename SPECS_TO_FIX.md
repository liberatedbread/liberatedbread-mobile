# SPECS_TO_FIX — problems whose fix lives upstream in liberatedbread-protocol-specs

`vendor/protocol-specs/` is a git subtree and is never edited here. Everything below is a change to open against
[liberatedbread-protocol-specs](https://github.com/liberatedbread/liberatedbread-protocol-specs), then pull with
`./scripts/update-specs.sh`. Where the app's parser could also be made stricter, the finding says so; that half
is tracked in the app-side audit notes, which are kept out of this repo.

Found by the 2026-09-15 review (one reader dedicated to the vendored catalogue against `rust/src/spec` and `rust/src/protocol`,
plus the finders' incidental spec notes). Verified items were put to an adversarial second reader; the rest are single-reader leads.

**Open from that review: 4 unverified leads** (R-192, R-170, R-219, R-221). The
verified items and most of the later asks were delivered upstream, through
#129 on 2026-12-01; what remains below is still open.

## Found 2026-12-30, checking what the app offers for every device

From reading the specs beside the app; single-reader leads, except where the
coverage report (`./scripts/spec_coverage.sh`) shows the same. The app draws
whatever an entity binds, so most of these need no app change.

**Most worth doing**

- hue-bridge: rooms and scenes have only bare GET endpoints, and there is no
  command for colour or white temperature though Set Light State documents
  `xy`, `ct`, `hue` and `sat`. `state.reachable` is not mapped, so a bulb
  switched off at the wall is drawn with a live switch. (The app's hub cards
  then need the new roles too: `hub_device_screen.dart`.)
- homewizard-energy-socket: no command switches the relay. homewizard-p1-meter
  declares reads and no entities.
- fronius-solar-api, grizzl-e-ev-charger, openevse, prusalink-local-api,
  kamado-joe-ikamand, flame-boss-controllers, actronconnect-module: readings
  name an endpoint and no `state_command` or `state_mapping`, so they show
  nothing. The fields are in the notes. openevse also binds no entity to
  `pause` and `resume`.
- valetudo: no pause, locate or fan speed, and no fields for the state reply.
- frigidaire-portable-ac, frigidaire-window-ac: every `state_topic` is
  `appliance/{device_id}/state`, which names no request.
- daikin-wifi-adapters is `identify_only`, but its commands are plain HTTP GETs
  the app can send. Worth lifting for the classic adapters.
- radiothermostat-ct50: the thermostat binds none of the set-point and off
  commands it declares, and `temp` has no bounds.
- Broadcast-only sensors (ruuvitag, b-parasite, mopeka, thermopro-tp357,
  inkbird-ibs-th, aranet4, victron and others): the offsets are given, but
  sign, byte order and "no reading" values are prose, and an entity cannot
  name a field of an advertisement. A schema for that would unlock them all
  with one decoder.
- Connected devices with the same missing entity-to-field link: jbd-xiaoxiang,
  renogy, vesc, ant-smart-bms, bluetti, dji-power, combustion, omron,
  openscale, nautilus-schwinn, euc-wheellog, ninebot, xiaomi-m365, sportstech,
  grundfos-alpha3, iopool-eco.

**TVs and audio**

- No TV spec can declare that Wake-on-LAN turns it on, so the app looks for the
  words anywhere in the file (`wake_on_lan_service.dart`), comments included.
  Wanted: a declared power-on method, and which field has the MAC address.
- sony-bravia: the Application select binds no command, and Set Active App and
  Set Text Form are endpoint prose. No absolute volume.
- vizio-smartcast: digits, captions, previous channel, picture mode and
  `launch_app` have no entity; the Input select has no options.
- samsung-tizen-tv, android-tv-remote: `launch_app` (and Android's `send_text`)
  have no entity, and nothing lists the apps.
- lg-webos: `insert_text` and `send_enter_key` have no `text` entity.
- bose-soundtouch: Volume binds no command; presets and next track no entity.
- denon-avr-s720w: `set_sleep_timer` takes a free string; it needs its values.
- frontier-silicon-fsapi: source and preset commands are unbound, and a preset
  needs `enable_navigation` first, which the schema cannot say.
- squeezebox-slimproto, airzone-local-api: commands and no entities.

**Lights**

- wled-controller: no commands for effect speed, intensity, palette, preset or
  nightlight, and `set_effect` names no source for `/json/eff`.
- twinkly-lights: commands do not say they need the login token, `verify` is
  not a command, and nothing says what `/xled/v1/led/effects` answers.
- wiz-wifi-light: no white temperature command and no scene names.
- limitlessled-milight-bridge: no command returns a bulb to white.
- philips-hue-bluetooth: `set_effect` has no labels, and allows 4 to 8, which
  `protocol_details.effects` skips.
- magic-home-zengge-wifi: the white channel cannot be driven.
- osram-lightify-gateway: on and off both bind `set_power` with no value.
- plum-lightpad, xyao-led-matrix: commands and no light entity. flowtoys-props:
  a light that binds none of its group commands.
- banlanx-sp6xxe: the mode names are prose. qh-happylighting: no mode table.
- sugarfur-lightdj: `set_music` has no default mode, so Music Mode has only Off.
- astral-hoops: string parameters with no bounds. admore-light-bar: nothing
  says how `cmd_id` and the message are framed.

**Printers**

- niimbot-d110, cat-printer-mxw01, fichero-d11-printer: battery and lid name no
  `state_command`, and these printers speak only when asked. Fichero's status
  bits have no format.
- cat-printer, cat-printer-mxw01: no `print_density`, so nothing records the
  safe ceiling (above 150 the MXW01 risks scorching).
- Those four: Print Feed is a cover that binds nothing; it wants a button.
- niimbot-d110, fichero-d11-printer: no label sizes.
- brother-ptouch-cube: the cut, mirror and chain bits are prose.
- epson-labelworks-lw600p: the job is described with no print feature or
  handler to name it.

**Others**

- ember-mug: Temperature Unit and Volume have one command per option, which a
  select cannot bind. One command with an `allowed` list would do.
- xiaomi-mi-scale: the unit command is only in the notes.
- am43-blind-motor, soma-smart-shades: nothing asks for the position. Soma's
  V2 has no entities.
- No clock command declares `source: phone_clock`, which the app honours.
- weber-igrill: clearing a probe's alarm has no entity. ibbq-meat-thermo: the
  target is split into two byte parameters.
- ecosense-radoneye-rd200: `set_display_unit` has no select.
- chef-iq-sense: `factory_reset` and `app_reboot` are not marked `advanced`.
- rabbit-air-purifier, getting a key by setting the purifier up:
  - Setup mode is "hold Speed/Wireless" in one place and "the wireless button"
    in others, with no hold time, and the reset is `verified: false`.
  - Whether a purifier set up by the vendor app keeps its Thing ID through that
    reset is not said. It decides whether a saved device survives.
  - That there is only one key slot is inferred. The app's warning that a new
    key locks the vendor app out rests on it.
  - The key write needs firmware 2.2 on Inventek units, and nothing
    machine-readable tells the two kinds of version apart, so the app checks
    only the ESP32 rule (`rabbit_air_provision_service.dart`).

## Found 2026-12-21, QA of the Wi-Fi scan labels

- matter-device claims `_matter._tcp` (and `_matterc._udp`) unnarrowed and
  without `platform_fallback`. Every Matter node advertises those types,
  including speakers and hubs that are only Matter *controllers*. A host
  advertising `_spotify-connect._tcp` beside `_matter._tcp` came back as a
  Strong "Matter Device". The app now drops a match whose only evidence is a
  Matter type when the host also advertises a service of its own
  (`withoutEcosystemOnlyMatches` in `lib/providers/network_scan_provider.dart`).
  The data fix: mark both mDNS methods `platform_fallback: true`. The matcher
  can then add the two types to `is_shared_service_type`, as it does for
  `_hap._tcp`, without a pure Matter node losing its name, and the app-side
  filter can go.

## Found 2026-12-28, refreshing the E1

- `docs/devices/eufymake-e1.md`, "Finding it on the LAN": the last paragraph
  still says a search sent from another port was not checked. The first step
  now says any port works.

## Found 2026-12-28, building LED panel uploads

The app already follows the public clients on each of these.

- iledcolor-led-panel, still pictures: the static example has a 20-byte item
  header, and is marked confirmed on a panel. Both sources the spec cites
  (`led_bt_jl_ota`, `iledcolor-rs`) use 22 bytes, as for an animation. Needed: the bytes that were sent.
- coolledx-led-sign gives the chunks of `set_image` and `set_animation` but not
  the pixel layout inside them, and declares no `image_upload` feature. The
  layouts are in `rust/src/protocol/coolledx.rs`. It also says the app sends
  `begin_transfer` first, without saying what the sign answers.
- pix-backpack needs an `image_upload` feature, whether a stored animation also
  needs a render-mode change after `clear_screen`, and how to tell which of its
  two base services a given pack has.

## Found 2026-12-28, building Bluetooth sessions

- meizu-myvu-glasses cannot be driven as written. `protocol_details.init_burst`
  says the glasses drop app messages without about 30 opening ones, whose
  content the spec leaves to an SDK asset (`captured_init.txt`).
  `payload_formats.StreamReq.ability_json` is not given in full: the second
  `airMapping` entry is only described, and nothing says which keys the glasses
  check. It is also not said which commands work over Bluetooth LE alone, or
  what the replies look like. Needed: the opening messages byte by byte, the
  whole ability JSON, and one captured reply per setting.
- ge-cync-ble-mesh has nothing a scan can match, so a light's type has to be
  picked by hand. Needed: what its advertisement carries (name, manufacturer
  data).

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

- led-shop-sp108e and magic-home write command bodies as spaced hex
  ("38 00 00 00 aa 83") and the schema never says a spaced-hex `body` is
  bytes. The app now reads a `tcp` body whose every token is a hex byte or a
  placeholder that way, on a device with no handler, no pairing and no
  encryption. SP108E also binds on and off to one toggle command, which the
  app draws as one toggle.

## Found 2026-12-22, giving every controllable device a control

None of this was checked against hardware. The app's readings are in the
files named.

- `rust/src/codec/types.rs`: a `framing:` block with `length_prefix: true` and
  no `scheme` means two opposite things. On ipixel-color-led-panel,
  idotmatrix and led-helmet-display the templates already hold the length; on
  coolledx-led-sign they are bare payloads and the encoder must add the
  length, the escapes and the delimiters. The app tells them apart by checking
  each template against its own declared length. A named `scheme` on coolledx
  would end the inference.
- magic-home-zengge-wifi: `set_color` is a top-level command the light entity
  does not bind, the 14-byte status reply is described only in prose, and
  there is no usable discovery (a placeholder mDNS type, and a 48899 probe
  that every Hi-Flying module answers). A `udp_broadcast` probe with a
  `response_match` on the model field would let a scan name it. Until then the
  app asks for the address. The reply layout is a table in
  `rust/src/protocol/plain_lan.rs`; the same goes for led-shop-sp108e.
- spotled-led-panel (`rust/src/protocol/spotled.rs`) names no handler, and
  does not say what the length in `sending_data_start` and
  `sending_data_finish` counts. Its two listed clients python-spotled and
  esp32-spotled both send the whole payload, 15-byte header included, and
  count a resume offset from the header; the app does the same. Its two
  control entities bind no commands: the app sends the type-14 and type-15
  records.
- ipixel-color-led-panel (`rust/src/protocol/ipixel.rs`) declares no
  `image_upload` feature although `send_png` and `send_gif` describe one, and
  says the acknowledgement is not fully documented. pypixelcolor accepts any
  5-byte notification opening with 0x05 and reads byte 4: 0 or 1 is "window
  received", 3 is "finished". It also maps device types up to 147
  (142 = 160x32, 143 = 192x32, 144 = 256x32, 145 = 320x32, 146 = 384x32,
  147 = 448x32), where the spec stops at 142 and gives it as 128x32.
- coolledx-led-sign describes text and pictures as commands but not how a
  bitmap is packed, so the app offers power, brightness and speed only.
- wyze-mesh-light-lan (`rust/src/protocol/wyze_mesh.rs`) describes the local
  API under `protocol_details.local_mesh_api` but declares no commands,
  entities or handler name, so the app builds all three from that block. It
  limits the API to two models "on firmware somebody has checked" without
  listing the versions, so the app can only ask the user to confirm.
- big-ass-fans-senseme (`rust/src/protocol/plain_tagged.rs`) tells its models
  apart by a `model_prefix` that only `get_device_id` answers. The app turns
  each into a `state_probe` on that command; the spec could state one itself.
- casambi-classic-ble and casambi-evolution-ble (`rust/src/protocol/casambi.rs`)
  bind no commands to their light entities, name no handler and declare no
  matcher, although `protocol_details.advertisements` holds everything a
  masked `manufacturer_data` matcher needs. Also:
  - Classic's startup payload `00 01 0b` reads as if it might include the
    sequence number. casambi-classic-ble sends sequence 1 and then those three
    bytes; the app does the same.
  - Evolution's client capability byte is 0x0d here and 0x01 in casambi-bt;
    the app sends 0x0d.
  - the cloud document's JSON field paths (`keyStore.keys`, `visitorKey`,
    `grid.cells`, `units`, `scenes`) are not stated; the app reads them the way
    the two clients do. Nor is it said which HTTP status a wrong password
    gets.

## Found 2026-12-23, forwarding to Home Assistant and switching groups

Found by running the app's own decoder and group resolver over the catalogue,
not on hardware.

- **A decoded field cannot say that it is not a reading.** A `format` block
  lays out every byte of a frame, and only prose says which of them are the
  packet's own. The app sends decoded fields to Home Assistant, so it goes by
  the name (`_packetField` in `lib/core/ha_sensor_mapping.dart`). That holds
  back 137 fields in 47 specs, none of them bound to an entity, and misses
  others: allpowers-r600 `vendor_envelope`, kinsa-thermometer `event_tag`,
  silkn-infinity `field_7`. Ask: an optional `role` on a `format` field, for
  reading what a parameter's `auto` is for writing. Without one it is a
  reading, as now.
  - `framing`: an opcode, length, counter, checksum or padding, or a byte
    nobody has identified.
  - `key_material`: a nonce, seed, salt, key or signature, which must not
    leave the app at all (crownstone-ble `validation_key`, ember-mug `udsk`,
    lippert-onecontrol-ble `seed`).
  - `identity`: a serial number, address or version, which says what the
    device is and not what it measures (ember-mug `serial_number`,
    yummly-smart-thermometer `probe_mac_reversed`).
  - `timestamp`: one part of when a record was taken (xiaomi-mi-scale `year`
    to `second`, beurer-po60-pulse-oximeter `start_year` to `end_second`).

  Two tests would keep it true: no entity binds a `framing` or `key_material`
  field, and a field named `checksum` or `reserved` states its role.
- **Nor can it say when it holds no reading.** The decoder has a state for
  that (`DecodedValue::Status`), and Home Assistant gets no value for it, but
  only `rust/src/protocol/ibbq.rs` uses it, for a raw -10. Elsewhere only the
  field's notes know, and the placeholder goes out as a reading. An Airthings
  Wave 2 fills the three sensors only a Wave Plus has with 0xFFFF, and Home
  Assistant gets 65535 ppm of CO₂, 65535 ppb of VOC and 131070 Pa.
  oral-b-io-smartbrush sends 65535 s left to brush and a battery current of
  -1 mA, and eurotronic-comet-blue 2550 min for each period not in use. Ask:
  on a `format` field, the raw values that mean it holds no reading, and the
  bits that do, which aranet4 needs. The rule in `ibbq.rs` could then be the
  spec's.
- **A switch does not say whether it is the device's own power.** A group's
  "Turn all on" and "Turn all off" press every switch whose commands the app
  can send, but for those on locks and vehicles. So they reach others too:
  Mute on denon-avr-s720w and samsung-wam-multiroom, Child Lock on
  philips-air-coap, Lock Remotes on ratgdo, and switches on
  acaia-coffee-scale, blackmagic-cinema-cameras, bose-sleepbuds-ii,
  even-g1-glasses, fisher-price-lumalou, humsienk-bms, ibbq-meat-thermo,
  ipixel-color-led-panel, led-helmet-display and sugarfur-lightdj. The schema
  has the words already: `key: power`, which seven TV specs carry, and
  `device_class: outlet`. Of 123 on/off switches, 113 have neither. Ask: one
  or the other on each switch that turns the device, or one of its outlets,
  on and off, and a word in `key`'s description that `power` is not only for
  remotes. The app could then leave the rest alone (`_controlActions` and
  `_networkControlEntities` in `lib/core/group_actions.dart`).
- **aranet4 names its scales without declaring them.** On f0cd3001,
  `temperature_c_x20` and `pressure_hpa_x10` have no `scale` or `unit`, though
  the device notes give both for the same readings in its advertisement
  (x0.05 °C, x0.1 hPa). So 23.5 °C reaches Home Assistant as 470. `co2_ppm`,
  `interval_s` and `ago_s` have no `unit`. The scales are not enough alone:
  notably while it calibrates, bit 15 of the CO₂ and the pressure and bit 14 of
  the temperature say that there is no reading, and what is sent then would
  arrive as 819 °C or more.

## Found 2026-11-16, reviewing the PAX status request

Not checked against hardware either way. The app's reading is in
`rust/src/protocol/pax.rs` (`encode_status_request`).

- pax-vape `request_status_update` says "type 0xFE followed by an 8-byte LE
  bitmask", which the app encrypts as 9 plaintext bytes (AES-OFB needs no
  padding) followed by the 16-byte IV. The reviewer reports that
  pax-romana's status-request message zero-pads that plaintext to 16 bytes
  before encrypting. Whether the firmware accepts, needs or ignores the
  padding is unknown. The spec should state the plaintext length (9, or
  padded to a 16-byte block with zeros) once a device has answered one or
  the other; the app keeps sending 9 until then.

## Found 2026-11-14, wiring the FOREO Peach 2 Pro-mode switch

Checked against a real PEACH2 (F.REV.K). The app's reading is in
`rust/src/protocol/ipl.rs` and `lib/services/ipl_setup_session.dart`.

- The Basic/Pro visibility rule (Go / Pro MAX always, plain Peach 2 unless the
  SW revision ends a–g, never Duo) and the busy / acknowledgement read-back
  rules live only in prose (`protocol_details.paywall`,
  `command_protocol`), so `ipl.rs` transcribes them. Structured fields would
  let the app read them instead.

## Found 2026-11-08, implementing static-key AES and the SEEBlue envelope

None of this was checked against hardware. The app's reading is in
`rust/src/protocol/static_ecb.rs` and `rust/src/protocol/seeblue.rs`.

- shining-glasses never states its own padding, and says two things about whose
  it shares: `device.notes` and its doc call the protocol identical to Shining
  Mask (random tail), while its `protocol_handler` comment says the framing is
  shared with Magic Display (zeros). The app sends zeros.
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

On a `YS525C…` (`EXYC-A#CXB3BRI7BTVOICE3`, firmware `V2.8.8#V01`, 64x64),
through the `popled_json` handler. Each contradicts or sharpens the catalogue;
the first two are worked around in `rust/src/protocol/popled.rs`.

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

One spec that declares a `udp_broadcast` probe still does not:
`synology-diskstation` (`limitlessled-milight-bridge` gained its token in
upstream #129). A device that answers such a probe appears on the Wi-Fi
screen, but nothing joins it back to the spec that found it.

The app stands the spec's `protocol_handler` in for a missing token only
when every probe says which product answered: a `response_match`, or no fixed
`probe_hex` (the bytes are the handler's own framed query). A declared token
is taken as stated. That leaves the bridge's case open: its token arrived in
#129, but its probes still carry no `response_match`, and
`HF-A11ASSISTHREAD` on 48899 is the Hi-Flying module's own assistant string,
answered by every module of that family (Magic Home strip controllers among
them). Every answering module is therefore tagged `limitlessled_legacy_8899`
and offered as a LimitlessLED bridge until the spec narrows the reply.

Ask: every spec declaring a `udp_broadcast` probe should also declare a
`lan_protocols` token for it. The probe and the token are two halves of one
fact, and a schema rule requiring the second where the first exists would keep
them together. A probe that a whole chipset family answers also needs a
`response_match` the bridge's reply alone satisfies (its module field, or a
legacy-only reply shape), or the token labels every module that answers.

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
2. Delivered: yeelight-wifi binds `get_state` and names `yeelight_lan`
   (upstream #127).
3. Minor, while there: the catalogue spells the white-point role two ways,
   Elgato's `color_temperature` and Yeelight's `color_temp`. The app reads
   both; the schema's role list names neither.


## Found 2026-11-08, while implementing `yeelight_lan`, `limitlessled_legacy_8899` and SenseME discovery

### yeelight-cube-lamp states the LAN Control toggle three ways

`protocol_details.yeelight_lan_protocol.authentication` says access "is gated
by the device's LAN-control setting", and `setup.credentials.notes` says the
port is unauthenticated "once LAN control is on"; `setup.notes` and the cloud
`local_alternative` call the same toggle an open question, with community
drivers connecting directly. yeelight-wifi says flatly that the port does not
answer until it is on. The app takes the cautious reading and names the toggle
when a connection fails. Settle it upstream once a cube has been asked.

### limitlessled-milight-bridge: the hue byte's range is stated two ways

`rgbw_commands.set_color` gives "0x00 .. 0xF0 in 0x10 steps", while
`payload_formats` and the `set_color` parameter give 0-255. The app computes on
the three anchors the spec names and sends any byte; if the steps turn out to be
real, it should round to them.

### limitlessled-milight-bridge: zones are prose, with no parameter (and S-21)

`arguments.command` is `"0x42 (all) or 0x45/0x47/0x49/0x4B (zone 1-4)"` and the
hue's addressing is a note, so the app parses that one sentence as a closed
grammar and carries the zone beside the declared parameters. A `zone` parameter
and a byte table would be data.

### limitlessled-milight-bridge: the HF-A11 probe cannot tell generations apart

The spec's own comment says later legacy firmware AND v6 bridges answer
`HF-A11ASSISTHREAD`, with the same CSV shape, and only legacy takes these frames.
A v6 bridge is therefore offered controls that send to a port it ignores, and
since the protocol is write-only nothing can notice. A distinguishing field in
the reply, or a harmless v6 session-init probe declared as data, would fix it.

### big-ass-fans-senseme: `response_format` cannot say delimited ASCII

`listen_port: 31415` is declared now (upstream #129). Still open:
`response_format` has no delimited-ASCII value, which is why the catalogue key
reads `31415/unspecified`.

