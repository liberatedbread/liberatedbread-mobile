# Samsung Bespoke AI Laundry Combo (OCF-PKI generation) — Research Notes

## What it is
Samsung's 7-inch "AI Home" Bespoke AI Laundry Combo washer-dryer, on Tizen 7 /
One UI 7 (board family `AWM-US-M64-24-WD80`). Sold as **WD18DB8995BZT1** (IE/UK,
18/11 kg heat pump, dark steel) and regional siblings `…BZT2` (EU), `…BZFA`
(ZA), `…BZSA` (AU/NZ, 18.5/10 kg). The US sibling **WD53DBA900HZ[A1]** is the
unit two independent public researchers actually connected to; the protocol
facts below come from that work, reported as equivalent across the family but
not independently confirmed on a `WD18…` unit.

This project did **not** own, onboard, authenticate against, control, or run an
ownership transfer against any of these machines. The notes are a transcription
of public research plus owner reports, kept for the next person.

## Why it's in the registry
Two owner problems, both from the user request that opened this:

1. **Updates can brick it.** Owner reports in 2026 describe a Bespoke firmware
   update that blanked the "more cycles" screen and disabled the start button;
   SmartThings showed remote control off even when the machine showed it on.
   Samsung does not publish this Tizen firmware for manual flashing or
   rollback, and the fixes offered are power-cycling or a technician. So
   *withholding* the update matters more than undoing it.
   - Secondary coverage: SamMobile / Sammy Fans (2026-04-01), BestForAndroid.
   - Samsung Community laundry threads (e.g. "No washer functions on Bespoke
     Combo washer dryer after software update").

2. **Local control is not open on this generation.** See below.

## Local surface (OCF / CoAP-over-DTLS)
Transcribed from QuiteYellow/SmartThings-Local (`docs/ocf-pki-laundry.md`,
issues #16 and #20) and `docs/appliance-compatibility.md` / `firmware-families.md`:

- The appliance answers an **unauthenticated plaintext CoAP `GET /oic/res` on
  UDP 5683**, reporting a laundry OCF device type and a secure DTLS endpoint;
  72 hrefs enumerated on the WD53. `/oic/sec/doxm` and `/oic/sec/pstat` read
  with redacted security state. These reads change nothing.
- A **DTLS server on UDP 5684 / the 4915x range** (kernel-assigned, moves
  across reboots and deep sleep). Authenticated paths accept only
  `ECDHE-ECDSA-AES128-GCM-SHA256`.
- Server leaf under Samsung OCF PKI: `CN=OCF Device: … (<uuid>)`,
  `OU=OCF HA Device`, `O=Samsung Electronics`, chained to `Samsung Electronics
  OCF Root CA`. The washer's `CertificateRequest` lists CAs
  `Samsung Electronics OCF Root CA` / `… TEST`.
- **The community AC14K_M client certificate is refused with a fatal
  `unknown_ca`.** `/oic/sec/doxm` advertises ownership-transfer methods `2`
  (`oic.sec.doxm.mfgcert`) and `0xFF02` (`x.org.iotivity.conmfgcert`,
  `oxmsel: 0xFF02`). Primary software version seen: `20260416.215549`;
  appliance stack `5.0.47`.

### Deliberately not transcribed
SmartThings-Local's `ocf-pki-laundry.md` describes a manufacturer-OTM +
per-appliance OwnerPSK route to a working session (serial/user-id hash proof
requests, OwnerPSK derivation). **Its own authors flag it as not a supported
public workflow and not safe for a stock, SmartThings-paired appliance** — it
moves the appliance's OCF security state into an unowned window. The spec and
docs reference the source and do not reproduce the steps; this is an
interoperability note for an owner, not a seize-the-device recipe.

## Blocking updates — the practical finding
- Firmware is **ordered/delivered over the standing SmartThings/Samsung-IoT
  link**, not a separate blockable update host. No appliance-specific firmware
  hostname is confirmed; the TV-era OTN names (`samsungotn.net`,
  `otn.samsungcloudcdn.com`) are unverified for appliances.
- So **firewall the appliance's WAN** (router_setup `i`), keep it **paired**.
  Un-pairing from SmartThings makes a Samsung appliance reset its Wi-Fi and
  drop off the network (LocalThings README). Some units drop/rejoin Wi-Fi while
  offline; energy totals freeze offline.
- The generated `updates`/`cloud` blocklists for this device carry the
  hypothesis OTN/cloud names as a second layer only.

## "Other Samsung home devices" (for the request's breadth)
- **Older Samsung appliances** (≈2022 `DA_WM_TP2_20_COMMON`, `TP1X` and some
  earlier washers/dryers/fridges/ovens/ACs) *do* answer a local OCF session via
  [LocalThings](https://github.com/mbillow/localthings) on
  [`smartthings-local`](https://github.com/QuiteYellow/SmartThings-Local) — a
  candidate future `supported`/`native` spec family if someone captures one.
- **Oldest non-SmartThings Wi-Fi appliances** (TCP 2878 "Smart Appliance" ACs):
  cloud service ended 2026-12-01; see `samsung-legacy-ac`.
- SmartThings API free tier for Home Assistant ended mid-December 2026
  (paywall), which is driving owners toward local control — context, not a
  protocol fact.
- **Unvalidated:** standalone washer `WW11BB534DAWS6` / dryer
  `DV90BB5245AWS6` (SmartThings-Local issue #20) fail the handshake differently
  (`handshake_failure`, not `unknown_ca`) — possibly a different profile.

## Open questions
- A router-side DNS capture from a `WD18…` unit to confirm the real
  firmware/cloud hosts and replace the hypothesis egress names.
- Whether a paired-but-firewalled block reliably and durably withholds the
  update on `WD18DB8995BZ*`.
- Whether the `WD18…` units match the WD53 OCF profile and `unknown_ca`
  refusal exactly (reported equivalent, not confirmed).
- Any safe, owner-preserving local-authorisation path for this generation
  (none upstream today).

## Sources
- QuiteYellow/SmartThings-Local: README, `docs/ocf-pki-laundry.md`,
  `docs/appliance-compatibility.md`, `docs/firmware-families.md`,
  `docs/certificates.md`, `docs/appliance-resources.md`, issues #16 and #20.
  (MIT; independent, unofficial, not affiliated with Samsung.)
- mbillow/localthings README (keep-registered-in-SmartThings behaviour;
  supported generations).
- Samsung product/support pages for the WD18DB8995BZ* family.
- Owner reports of the 2026 Bespoke update (SamMobile/Sammy Fans,
  BestForAndroid, Samsung Community laundry forum).
