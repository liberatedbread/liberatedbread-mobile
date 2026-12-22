# Backlog — deferred items from the 2026-08 weekly review

Findings the review chose NOT to fix in its pass, each with the reason it
waits and what unblocks it. Nothing here is forgotten-by-accident; deleting
an entry means either doing it or deciding it will never be done, in writing.

## Cross-repo: schema fields the handlers transcribe by hand (SPEC-GAP)

The five BLE image-upload/printer handlers carry twelve `SPEC-GAP` comments
— places where a device fact lives in a spec's prose (or in Rust) because
the schema has no field for it. Each is an upstream schema ask first and a
handler simplification second; grep `SPEC-GAP` in `rust/src/protocol/` for
the exact sites.

- `cdbwsoft_ecb` (Magic Display): the `link_flag` vocabulary is undeclared
  (hardcoded 0 — a daisy-chained display is a rebuild); WRITE2/WRITE3 are
  structurally identical and distinguished by matching the literal string in
  `characteristic.name` — wants a declared `channel_tag`. The 12-row panel
  type is refused by name (column-pair packing order undocumented).
- `cat_printer`: the whole command set is transcribed from prose (no
  `commands:` block to resolve); the energy byte order and fixed payload
  values are unstated in YAML.
- `fichero_d11`: command set in prose; the density (`nn`) and paper-type
  vocabularies are not declared fields, and both are user-facing settings.
- `idotmatrix`: the 4096-byte chunk payload and the static image's
  time/delay+speed header bytes are prose-only.
- `ledbadge_bitmap`: the slot-mode enumeration lives only in the vendored
  doc; the 8192-byte flash ceiling is not in the YAML.

## Mobile features waiting on protocol work

- **MQTT pairing flows.** The state-subscription plumbing and the credential
  store are in; what makes them fully live is the pairing that MINTS the
  credentials: Hisense's on-TV authorisation of a client id (the spec's
  `remoteapp_common.pairing`), Dyson's WiFi-credential key derivation.
  Until then the credentials card asks and a person types.
- **Samsung `client_name_encoding`.** The app hardcodes "standard base64 of
  the UTF-8 name" because the spec records that fact in prose
  (`protocol_details`); a declared encoding field would let a future set
  differ without a code change.
- **Glyph rendering + the `device.pairing` block.** Upstream now ships
  pairing/reset glyphs (`glyphs/`, Git LFS — a subtree pull carries 3-line
  pointer files by design) and a first-class `device.pairing` block that 115
  specs already carry (`enter_pairing_mode` procedures, `press_count`,
  `power_state`, `indicator_glyph`). The setup screen renders none of it
  yet. Rendering needs an art decision first: fetch LFS in
  `update-specs.sh` and bundle upstream's SVGs, or ship our own set keyed by
  the same names. Alt text lives in `glyphs/MANIFEST.yaml`.
- **Rachio Gen 3 local HTTPS (TCP 443).** Telemetry-only (no zone control —
  that stays HAP), behind a vendor-pinned CA (`Rachio Device CA`,
  `CN=*-rachio.local`), and the listener WEDGES until reboot under probe
  bursts — the spec says "probe gently" and means it. If implemented, it
  needs a custom trust anchor, its own resolver, and a strict request
  budget; it must never join generic spec-driven polling. Today the spec is
  deliberately inert to the app (no `commands:`, role-less entity) and must
  stay that way until this entry is done properly.

## Devices the Wi-Fi scan cannot find yet

`scripts/spec_coverage.sh` lists every UDP discovery probe the specs declare
and the scan does not perform, worked out from the specs themselves. These are
the notes behind the ones that need more than a line of explanation.

- **A reader for `binary:` reply fields** would add three devices. The scan
  skips a probe when it can read none of the reply's keys. Green Mountain
  Grills (:8080) is the simplest: the reply is ASCII "GMG" plus the serial.
  Slingbox (:5004) and BGH (:20910) answer with a struct whose offsets are in
  prose. BGH also needs :20911 bound, which the Home Assistant integration
  holds on a host running both.
- **A bound passive listener** that applies a spec's `response_match` before
  emitting anything would add Bambu Lab (:2021, an SSDP-style NOTIFY read
  through `header:` fields) and WeatherFlow Tempest (:50222, JSON).
- **Synology (:9999)** needs a capture upstream first: the spec says `tlv` and
  names the fields but gives neither the framing nor the field numbers. It also
  needs a listener bound to :9999 that tells its beacon from Kasa's by shape,
  the way :5678 already does for MikroTik and iRobot.
- **Tapo (:20002, and :20004 for battery devices)**: the declared packet is a
  synthetic-key test vector. A live client makes its own RSA-2048 key and
  recomputes length, serial and CRC, and the reply needs a TDP codec (16-byte
  header, CRC32, then JSON).
- **Brother embroidery (:161)** is an SNMP query whose request id changes per
  datagram, so it needs an SNMP reader rather than fixed bytes.
- **Aqara hub (:10008)** wants a multicast send to 230.0.0.1 carrying this
  phone's address and a listen port, plus a bound socket for the reply. Its
  mDNS method already works.
- **Tuya gas sensor (:6666)** is declared AES where the generic Tuya spec, and
  every published client, says that port is plaintext. One spec is wrong; until
  upstream settles it, a sensor beaconing AES there is dropped.
- **Furbo (:32761) and eufyMake E1 (:32108)** use ThroughTek's LAN search, whose
  probe and reply bytes neither spec recovered. Both ports are the stack's
  usual one rather than an observation, and a reply carries only a P2P id, so
  the cloud device list is still needed to name the device. An E1 of a stored
  sign-in is looked for by that id outside the scan (`PpppLink.find`), with the
  bytes published for the protocol on IP cameras; not yet tried on a printer.

## eufyMake E1 without its maker's cloud

The app finds an E1 on the local network and can open a P2P session with it
(`PpppLink`), from the stored sign-in alone. It cannot say anything over that
session yet, so status and care go through the cloud, and printing does not
work at all. The spec has the outline of what comes next
(`eufymake-e1.yaml`, `local_control_observed`) and is missing:

- the `XZYH` header: its fields, their sizes, and the message types;
- the fields of the handshake, and how the AES key comes out of it, the stored
  P2P login key (DSK) included if that is part of it;
- where the IV of a message is;
- the header of the file channel, which only printing needs.

An ordinary packet capture of eufyMake's own software starting up next to the
printer should show all but how the key is made. `cargo run --example
pppp_capture -- capture.pcapng`, in `rust/`, prints those parts and leaves out
what is private; the example's own header says how to record one. The capture
itself holds the owner's ids and stays out of this repo. How the key is made
can then be tried out on a printer: a wrong guess does not decrypt to JSON.

With those, P2P is an `E1Link` next to `E1CloudLink`, tried before it. The
driver (`E1Printer`) speaks the same messages over either.

Also open: whether the printer takes a stored DSK while the cloud is away.

## Deliberate refactor deferral

- **W15: the ×5-duplicated handler plumbing.** `resolve_tx_characteristic`
  is verbatim-identical between the two printers; the
  `max_payload_per_write` guard and the `row[x/8] |= 0x80 >> (x%8)` raster
  loop repeat across all five upload handlers. Deferred on purpose: it is a
  pure refactor across byte-level encoders whose tests are hardware-shaped
  pins, the highest regression-risk-per-benefit item the review found. Do
  it as its own change, moving the pinned tests with it, or not at all.

## Admitted limitations carried in commit messages

Sixteen limitations the original authors stated when landing the work, kept
here so they outlive `git log` archaeology: the uploader-characteristic
heuristic remains as documented fallback (391faa9); `set_cover_position` is
deliberately not filtered for stateless entities (a0f3a45); `auto: sequence`
has no ceiling of its own (4259b20); the MQTT topic catalogue rides
`extensions` rather than a typed field (e503bf0); `macos/` and `web/` are
committed but unsupported (145c08d); mDNS narrowing drops a
`txt_match`/`platform_fallback` naming a different service type (3d392d6);
`load_device_spec` and `soft_ap_profiles` deliberately stay off the spec
cache (1672bed); two threads missing the same YAML both parse it, as the
accepted cost of releasing the lock (8f50027); and the per-handler items the
SPEC-GAP section above absorbs.

## Follow-up chores

- **Refresh the vendored specs** — mostly delivered by the September
  refreshes (latest ddbca535): ignis-pixel no longer auto-matches the shared
  Nordic UART UUID (it declares no identification block, deliberately), and
  samsung-tizen-tv's connect path spells `{samsung_token}`. Not rechecked on
  2026-09-27: whether hello-fairy's variant matcher narrowed and whether the
  clean-room placeholder scrub landed. Drop this bullet once those are
  confirmed.
- Dependabot [#55](https://github.com/liberatedbread/liberatedbread-mobile/pull/55)
  (cargo aes/cbc/getrandom/md-5/base64) is superseded: 36c19302 made those
  bumps and migrated the call sites. Close the PR if it is still open.
