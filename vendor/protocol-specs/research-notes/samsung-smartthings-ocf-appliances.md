# Samsung SmartThings Appliances (OCF local-control generation) — Research Notes

## What it is
The locally-controllable generation of Samsung's SmartThings home appliances:
the OCF (IoTivity-on-TizenRT) stack on roughly 2022-and-later boards, plus some
earlier models. They answer an authenticated **OCF / CoAP-over-DTLS** session on
the LAN and — unlike the newer OCF-PKI Bespoke AI Laundry Combo generation —
**accept** a fleet client certificate the community tooling can obtain. This is
the sibling of, and the counter-example to,
[`samsung-bespoke-ai-laundry-combo`](../docs/devices/samsung-bespoke-ai-laundry-combo.md).

This project did **not** own, onboard, authenticate against, or drive any of
these appliances. The notes transcribe public research for the next person. No
certificate, device UUID, PSK or unit network address is recorded.

## Why it's in the registry
It is the honest answer to the second half of the request that opened this
(“other Samsung home devices for local control”): these are the ones you
**can** control locally. Recording them as `local_access: native` with the
controlling software named (the new `local_access.software` field) lets a
downstream consumer decide whether to depend on that library — and the block to
stop firmware updates is genuinely low-cost here because local control survives.

## Confirmed board / firmware families
From SmartThings-Local `docs/appliance-compatibility.md` (“tested combinations”)
and the LocalThings README:

- `DA_WM_TP2_20_COMMON` (mnid 0AJT) — washers (WW11DG-class) and dryers
  (DV5000T / DV90T-class) **live-tested**, polled ~1 s with CoAP OBSERVE.
  Example model numbers WW80T654ALX, DV80T6220LX. Energy-counter quirk noted on
  this board (not a support exclusion).
- `DA_WM_TP1_21` — washers (WW11DB7B34GWU3-class; WW10FG5U34AE via the
  integration); resource map captured on a live unit, descriptor read-only.
- `TP1X_DA-KS-OVEN-0107X` (mnid 0AJT) — oven (NV7000BS-class) **live-tested**.
- `TP1X_REF_21K` — refrigerator (RF32CB532012EM-class) reported working for
  reads **and** writes through the Home Assistant integration.
- `ARTIK051_REF_17K` (DA-REF-ART-COMMON-1) — older fridge family, contributed,
  answers its DTLS session on UDP 49155.
- Dishwashers and ACs on the same families "almost certainly" speak it —
  unverified. `RF9000B`-class fridges use a different resource model.

## Local surface (OCF / CoAP-over-DTLS)
- Plaintext CoAP `GET /oic/res` on **UDP 5683** (multicast or unicast);
  `/oic/d` reports the OCF device type (e.g. `oic.d.washer`) and icv
  `core.1.1.0`. Accept 60 → OIC 1.1 form; Accept 10000 → OCF 1.0 form (secure
  `eps` entry). Plaintext reads authorise nothing.
- DTLS secure port is **per-unit and dynamic** (UDP 5684 / the 4915x range;
  49155 on the ARTIK051 fridge) and can move after a power cycle — discovered,
  not assumed. One connection at a time; a `max_fragment_length` workaround
  exists for units that drop Wi-Fi on large handshake flights.
- Cipher: `ECDHE-ECDSA-AES128-GCM-SHA256` (certificate path);
  `ECDHE-PSK-AES128-CBC-SHA256` over DTLS 1.2 (PSK path). CoAP OBSERVE (RFC
  7641) for push, block-wise (RFC 7959) for large responses.

## Credential model (the key difference from the OCF-PKI generation)
- The appliance grants a session to a client certificate whose **subject
  carries a well-known fleet UUID** its access list trusts; on tested units the
  **signer is not checked**. The community tooling obtains the public identifier
  with one anonymous read (no account); later appliances reuse it offline. The
  OCF-PKI laundry generation instead **refuses** this certificate (`unknown_ca`
  — "the OCF-PKI wall").
- A **minority** of appliances require a per-device OCF PSK the user must
  supply; the library does not acquire, derive or persist it, and treats
  credential discovery as out of scope.

### Deliberately not transcribed
The fleet UUID value, certificate material, and the per-device PSK / OwnerPSK
derivation. The upstream projects warn that writing to the appliance's OCF
security resources can brick it. The spec records only that the session exists
and points at the software that opens it; it is an interoperability pointer, not
a credential recipe.

## Blocking updates — the practical finding
- Firmware rides the standing SmartThings / Samsung-IoT link; no
  appliance-specific host confirmed (same as the sibling spec). Block the WAN
  (router_setup `i`) **or** DNS-redirect the cloud/update names — either works,
  and **local control survives** either (local GET/POST and cached state keep
  working; only cloud-pushed OBSERVE stops).
- **Keep it registered in SmartThings.** The LocalThings README
  (“Keep appliances registered in SmartThings”) says removing the appliance
  makes it reset its Wi-Fi the next time it reaches Samsung and drop off the
  network — and that this can happen even when internet is blocked most of the
  time. No source reports a firmware update closing local access on a working
  board, but the OCF-PKI generation shows Samsung can close the cert path.

## Controlling software (for the `local_access.software` field)
- `smartthings-local` (QuiteYellow, MIT, Python) — the protocol library;
  role `controller`.
- LocalThings (mbillow, MIT, Python) — the Home Assistant integration built on
  it; role `bridge_daemon`. **Actively developed**, which is the main argument
  against transcribing its surface into static YAML (it would lag the library).
- Neither is transcribed into this spec's own commands yet
  (`transcribed: false`). That transcription is the path to
  `integration: supported`, and is proposed as a **separate** piece of work.

## Consuming this locally — and the phone-app question
The `local_access.software` entries are Python. That is the right tool for a
Home Assistant user (HA runs Python on a hub), but it is **not** directly usable
by a Dart/Flutter phone app, which cannot practically run the library in
process. Three ways a consumer could actually drive these appliances locally:

- **(a) Embed CPython + the library.** Python 3.13 is the first release to add
  iOS (PEP 730) and Android (PEP 738) as official (Tier 3) CPython *build
  targets*, so embedding no longer means maintaining a patched fork — but Tier 3
  is a build-target guarantee, not turnkey embedding or official third-party
  wheels. Caveats for *this* library: a Dart↔Python bridge (FFI or a platform
  channel) and ~tens of MB of interpreter + stdlib per platform; on iOS no JIT
  and no runtime `pip` (everything bundled at build time); and the real long
  pole is packaging the library's native-backed crypto dependencies (the
  `cryptography` / pyOpenSSL stack) for arm64 iOS/Android — Tier 3 covers
  CPython itself, not third-party wheels with compiled code. Stays coupled to
  the library's churn.
- **(b) Native reimplementation.** The "specs are the product" path: the app
  speaks OCF/CoAP + the DTLS-client-cert handshake itself, no Python. But the
  spec carries only the transport and the credential/discovery *model* — it
  deliberately omits both the credential material (the fleet certificate, UUID
  and PSK derivation) and the per-appliance resource→entity maps
  (`transcribed: false`). So from the YAML alone a client understands the
  protocol and how to discover, but still needs separately sourced credentials
  to authenticate and separately sourced per-appliance maps to drive the
  controls. It decouples from the library and works everywhere the app runs,
  but the handshake is the hard part — and Dart's `SecureSocket` is TLS-over-TCP
  only,
  with no built-in DTLS-over-UDP, so even a Dart path needs a native plugin
  (mbedTLS/OpenSSL) for the DTLS layer. That native-DTLS need is the one place
  (a) is competitive, since embedding Python brings its own DTLS stack.
- **(c) Bridge / daemon.** The phone talks to something that runs the Python
  elsewhere. LocalThings is a Home Assistant *integration*, not a phone-facing
  API, so in practice the app talks to Home Assistant's own REST/WebSocket API
  (and handles its token auth), and HA hosts the integration. No OCF/DTLS work
  in the app, but it trades that for the HA API boundary and needs a hub running
  Home Assistant (or another separately exposed daemon).

So the transcription question below is really an architecture choice, not a docs
chore. Whatever the path, the genuinely reuse-everywhere part is the **protocol
core** — the ports, the DTLS cipher and client-cert model, and the OCF resource
conventions already in the spec's `protocol_details` — which barely changes; the
per-appliance resource→entity maps are the churny part a static copy would have
to chase.

## Open questions
- Is a static YAML transcription of the control surface worth it given how
  active LocalThings is? (The reason `transcribed` is false and a second PR is
  only "maybe".)
- Which additional appliance types on these boards actually answer locally
  (dishwashers, ACs reported as "almost certainly").
- A full spec of the legacy HTTPS-on-8888 token interface, if worth adding.
- A router DNS capture to confirm the real Samsung cloud/update hostnames
  (fills `cloud.egress`).
- Any supported, safe route for the PSK-gated minority (none upstream today).

## Sources
- QuiteYellow/SmartThings-Local: README, `docs/appliance-compatibility.md`,
  `docs/firmware-families.md`, `docs/certificates.md`. (MIT; unofficial, not
  affiliated with Samsung.)
- mbillow/localthings: README (supported appliances and boards, setup/credential
  flow, keep-registered behaviour, exposed entities, the legacy-8888 interface).
- The sibling OCF-PKI findings in
  [`research-notes/samsung-bespoke-ai-laundry-combo.md`](samsung-bespoke-ai-laundry-combo.md).
