# Samsung Bespoke AI Laundry Combo (OCF-PKI generation)

> **Status**: Identify-only. Local-protocol facts transcribed from public research on a sibling model; not driven by this project
> **Protocol**: OCF (CoAP over DTLS) on the LAN, gated by a per-appliance Samsung PKI credential; SmartThings/Samsung cloud for remote control and firmware
> **Manufacturer**: Samsung Electronics
> **Manufacturer Status**: Active

## Overview

The **Bespoke AI Laundry Combo** — Samsung's 18/11 kg heat-pump washer-dryer
with the 7-inch "AI Home" touchscreen, sold as **WD18DB8995BZT1** and regional
siblings (`…BZT2`, `…BZFA`, `…BZSA`) — is one of Samsung's newer **OCF-PKI**
laundry machines. They matter here for two reasons an owner runs into:

1. **A firmware update can take the machine down.** Owners reported in 2026
   that a Bespoke firmware update blanked the cycle screen and disabled the
   start button, and Samsung does not publish this firmware for manual
   flashing or rollback. A machine that cannot reach Samsung keeps the
   firmware it shipped with — so **blocking the update is the point of this
   page**.
2. **Local control is not (yet) open on this generation.** These speak OCF
   (CoAP over DTLS) on your network like older Samsung appliances, but the
   control surface is gated by a per-appliance credential, and the community
   certificate that opens 2022-era Samsung boards is **refused here** with a
   fatal DTLS `unknown_ca`. There is no supported, safe local client for this
   generation today.

The washer/dryer itself runs from the front panel with no network. What needs
Samsung is remote/app control, voice assistants, cloud automations — and the
firmware channel.

!!! warning "Don't un-pair it to stop updates"
    Removing a Samsung appliance from SmartThings makes it **reset its own
    Wi-Fi** the next time it reaches Samsung, and it then drops off your
    network until you re-add it in the app. Keep it paired and block its
    **internet** instead (below). Expect two side effects of a block on
    Samsung appliances: some units drop and rejoin Wi-Fi repeatedly while they
    cannot reach the cloud, and the energy total stops counting while offline.

## Hardware

| Property | Value |
|----------|-------|
| Model Number | WD18DB8995BZT1 / BZT2 / BZFA / BZSA (18–18.5 kg wash, 10–11 kg dry); US sibling WD53DBA900HZ[A1] |
| Platform | Tizen 7 / One UI 7 "AI Home" laundry combo (board family `AWM-US-M64-24-WD80`) |
| Radio | Wi-Fi (2.4/5 GHz) + Bluetooth (setup) |
| Category / hierarchy | `appliance` |
| Aliases | Bespoke AI Laundry Combo, Bespoke AI All-in-One, WD8000DK Combo, AI Home laundry |
| Companion apps | Samsung SmartThings (`com.samsung.android.oneconnect`) |

## Is yours one of these?

Go by the **model number** and the 7-inch screen — there is no local session to
probe for a positive ID:

- **Model number** is on the door-frame sticker and in SmartThings. The
  `WD18DB8995BZ*` family and the `WD53DBA900HZ[A1]` sibling are this
  generation.
- **Plaintext OCF.** These answer an unauthenticated CoAP `GET /oic/res` on
  **UDP 5683** (the directory names a laundry OCF device type and a secure
  DTLS endpoint). That read needs no credential and changes nothing.
- **DTLS refusal.** A client certificate that works on an older Samsung
  appliance is refused here with a fatal `unknown_ca`. That refusal is itself
  the generational fingerprint.

An older Samsung washer, dryer, fridge, oven or AC (roughly 2022-era boards and
some earlier units) instead **answers** a local session via
[LocalThings](https://github.com/mbillow/localthings) — so identify the
generation before assuming either outcome.

## Local control

| Property | Value |
|----------|-------|
| Pairing required | Yes — an OCF client credential the appliance's access list trusts |
| Local status | **None known** on this OCF-PKI generation |
| Transport | OCF: CoAP over DTLS 1.2 (UDP); secure port 5684 / the 4915x range, kernel-assigned |
| Cipher | `ECDHE-ECDSA-AES128-GCM-SHA256` on authenticated paths |

On the LAN the appliance presents an OCF server with a Samsung-PKI leaf
(`CN=OCF Device: … (<uuid>)`, `OU=OCF HA Device`, `O=Samsung Electronics`,
chained to a Samsung OCF Root CA) and requires a client credential its
on-device access list already trusts. The fleet certificate that authorises a
client on older appliances is **rejected** here (`unknown_ca`), and
`/oic/sec/doxm` advertises ownership-transfer methods `2`
(`oic.sec.doxm.mfgcert`) and `0xFF02` (`x.org.iotivity.conmfgcert`).

Public research ([SmartThings-Local](https://github.com/QuiteYellow/SmartThings-Local)
issue #16 and `docs/ocf-pki-laundry.md`, on the WD53 sibling) describes a
manufacturer-OTM + per-appliance OwnerPSK route to a working session. **Its own
authors flag that route as not a supported public workflow and not safe to run
against a stock, SmartThings-paired machine** — it touches the appliance's OCF
security state. This project records that the route exists and points you to
the source; it does not reproduce it and does not recommend running it on a
machine you depend on. If a safe, owner-preserving local path appears upstream,
this device becomes locally controllable and the internet block below becomes
plainly safe.

## Blocking firmware updates

Firmware is **ordered and delivered over the appliance's standing SmartThings /
Samsung-IoT connection**, not fetched from a separate, neatly blockable update
host the way a TP-Link plug is. Two routes reach the same result — a **DNS
redirect** of the appliance's Samsung cloud/update names, or a **firewall rule**
on the appliance — and either one works. Pick whichever your router makes easy;
both leave the LAN reachable, so any future local control keeps working.

1. **Keep it paired in SmartThings** — both routes need this. (See the warning
   above: un-pairing resets its Wi-Fi.)

2. **Redirect its cloud/update names in DNS.** Point them at a sinkhole, or at
   your own responder with `--sinkhole <address>`. The generated
   [`updates` list](../blocking-vendor-updates.md) writes this for you:

    ```bash
    python scripts/generate_blocklists.py --format dnsmasq --profile updates \
        --device samsung-bespoke-ai-laundry-combo
    ```

    Clean and reversible. The Samsung-specific catch is **coverage, not the
    technique**: the OTN names this list carries (`samsungotn.net`,
    `otn.samsungcloudcdn.com`) are **unconfirmed for laundry appliances** (they
    come from Samsung TV captures), so the redirect is only as complete as the
    list — and a unit already holding a live cloud link, or reconnecting to a
    cached/literal IP, can outrun a name change until it next looks the name up.
    The `cloud` profile is the wider net if you want to sever the standing link
    itself (that also ends remote control, exactly as the firewall does).

3. **Or block its internet at the router.** This needs **no hostnames** — it
   cuts the link at the IP layer regardless of DNS — which is why [Router
   Setup](../router-setup.md) offers it as the zero-guesswork option: run it and
   pick **`i`** (block internet) for the machine. The router keeps answering the
   appliance's clock and DNS so its schedules don't drift. For UniFi, OPNsense
   and others, follow
   [liberatedbread.com/firewall](https://liberatedbread.com/firewall/).

Use either, or both.

!!! note "Help confirm the real hosts"
    A capture of this appliance's own DNS lookups at your router is worth more
    than any list found online. If you run one, the firmware/cloud names it
    reveals would turn the `hypothesis` egress entries in the spec into
    confirmed ones —
    [tell us](https://github.com/liberatedbread/liberatedbread-protocol-specs/issues).

## Setup, factory reset and rebinding

**Setup** is the ordinary SmartThings onboarding (or the on-appliance AI Home
screen), which joins the machine to Wi-Fi and binds it to your Samsung account;
there is no supported local-only onboarding on this generation.

**Factory reset** effects on this generation's OCF credential state are not
established, and a reset is **not** the way to stop updates — see the warning
about un-pairing. **Rebinding** to a new network is a SmartThings-app task; a
machine kept paired but firewalled stays on the LAN, so re-check its fixed
address after a network change.

## Other Samsung home devices

The "other Samsung devices" worth knowing about split by generation:

- **Older Samsung appliances** (≈2022-era `DA_WM_TP2_20_COMMON` /
  `TP1X` boards and some earlier washers, dryers, fridges, ovens and ACs) do
  answer a local OCF session today — see
  [Samsung SmartThings appliances (OCF local-control generation)](samsung-smartthings-ocf-appliances.md),
  which points at [LocalThings](https://github.com/mbillow/localthings) (Home
  Assistant) on the
  [`smartthings-local`](https://github.com/QuiteYellow/SmartThings-Local)
  library — local control with no cloud account after setup.
- **Samsung's oldest non-SmartThings Wi-Fi appliances** (the "Smart
  Appliance" air conditioners on TCP 2878) lost their cloud service on
  2026-12-01; see the [legacy AC spec](samsung-legacy-ac.md).
- **The update-blocking method on this page applies to any SmartThings
  appliance**: keep it paired, block its WAN access at the router, and expect
  the drop-off/energy-counter side effects.

## References

- [SmartThings-Local — OCF-PKI laundry findings (issue #16)](https://github.com/QuiteYellow/SmartThings-Local/issues/16)
- [SmartThings-Local — docs/ocf-pki-laundry.md](https://github.com/QuiteYellow/SmartThings-Local/blob/main/docs/ocf-pki-laundry.md)
- [LocalThings — Home Assistant local control of Samsung appliances](https://github.com/mbillow/localthings)
- [Samsung WD18DB8995BZT1 product/support page](https://www.samsung.com/ie/washers-and-dryers/washer-dryer-combo/wd8000dk-combo-all-in-one-combo-super-speed-18kg-gray-wd18db8995bzt1)

The full machine-readable spec is
`device-specs/devices/samsung-bespoke-ai-laundry-combo.yaml`.
