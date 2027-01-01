# Samsung SmartThings Home Appliances (OCF local-control generation)

> **Status**: Identify-only in this project, but **locally controllable** — a third-party stack speaks the protocol; local facts transcribed from public research, not driven here
> **Protocol**: OCF (CoAP over DTLS) on the LAN, with a fleet client certificate the appliance accepts; SmartThings/Samsung cloud for onboarding, remote control and firmware
> **Manufacturer**: Samsung Electronics
> **Manufacturer Status**: Active

## Overview

This page covers the **locally-controllable** generation of Samsung's
SmartThings-connected home appliances — roughly the 2022-and-later boards
(washers, dryers, combos, refrigerators, ovens, ranges, cooktops, microwaves,
dishwashers, air conditioners, and more), plus some earlier models. They speak
**OCF (CoAP over DTLS)** on your home network, and — unlike the newer
[Bespoke AI Laundry Combo (OCF-PKI) generation](samsung-bespoke-ai-laundry-combo.md) —
this generation **accepts** a fleet client certificate that community tooling
can obtain. So an authenticated local session works **without the vendor
cloud**.

Two things follow, and they are the opposite of the OCF-PKI laundry page:

1. **You can control these locally today.** Not through this project's own app —
   it does not ship an OCF/DTLS client — but through a mature community stack
   (see [Local control](#local-control)). This project **identifies** the
   appliance and hands you off to that software; the spec records local access
   as `native` because the appliance genuinely speaks a usable local protocol.
2. **Blocking the cloud is low-cost here.** Because local control survives a
   block, cutting the appliance off from Samsung costs only remote/app features
   — not the ability to run the machine from your network. Contrast the OCF-PKI
   laundry generation, where a block costs everything.

## Is yours one of these?

Tell this generation apart from the locked OCF-PKI laundry machines three ways:

- **Model / firmware.** The board families public research has driven or
  captured are `DA_WM_TP2_20_COMMON` and `DA_WM_TP1_21` (washers/dryers),
  `TP1X_DA-KS-OVEN-0107X` (ovens), `TP1X_REF_21K` and the older
  `ARTIK051_REF_17K` (refrigerators). Many other appliances on the same
  SmartThings OCF platform are expected to work; dishwashers and ACs are
  reported as "almost certainly" but unconfirmed.
- **Plaintext OCF.** These answer an unauthenticated CoAP `GET /oic/res` on
  UDP 5683; `/oic/d` reports the OCF device type (for example `oic.d.washer`).
  That read needs no credential and changes nothing.
- **DTLS acceptance.** Where the OCF-PKI laundry generation **refuses** the
  community certificate with a fatal `unknown_ca`, this generation **completes**
  the DTLS session. That difference is the generational fingerprint.

If your machine is a `WD18DB8995BZ*` / `WD53DBA900HZ` Bespoke AI Laundry Combo
with the 7-inch "AI Home" screen, it is the **other** generation — see
[its page](samsung-bespoke-ai-laundry-combo.md).

## Local control

Local control is delivered by two community projects (MIT-licensed, unofficial,
not affiliated with Samsung). This project points at them rather than
re-implementing them:

- **[`smartthings-local`](https://github.com/QuiteYellow/SmartThings-Local)**
  (Python) — the protocol library: OCF discovery on UDP 5683, the per-unit DTLS
  secure port, the fleet-certificate session, and reading/writing OCF resources.
- **[LocalThings](https://github.com/mbillow/localthings)** (Python) — a Home
  Assistant integration built on that library, exposing power, program/mode,
  start/pause/stop, temperatures and setpoints, time-remaining and finish time,
  door and child-lock, energy, filter status and alarms, plus appliance-specific
  extras.

For most appliances the only thing you supply is the appliance's **LAN IP
address**; on this generation the client certificate is obtained automatically
(a one-time anonymous read of a public identifier, no account). A **minority**
of appliances instead need a per-device pre-shared key that the tooling cannot
obtain and the user must supply.

!!! tip "Give it a fixed address"
    The secure DTLS port is assigned per unit and can move after a power cycle,
    so a client discovers it; but a DHCP reservation for the appliance keeps its
    LAN address stable for whatever local client you point at it.

The machine-readable spec records this software under the new
`local_access.software` field, so a downstream consumer can decide whether to
depend on the library — or, later, implement it — without reading prose. None of
the credential material (certificate, device UUID, PSK) is reproduced here, and
the upstream projects' warning against writing to the appliance's OCF security
resources (brick risk) stands.

## Blocking firmware updates

Same two routes as the [OCF-PKI laundry page](samsung-bespoke-ai-laundry-combo.md#blocking-firmware-updates),
and the same shared guidance in [Blocking Vendor Updates](../blocking-vendor-updates.md)
— a **DNS redirect** of the appliance's Samsung cloud/update names, or a
**firewall rule** on the appliance ([Router Setup](../router-setup.md) option
`i`). The difference is cost: here, **local control keeps working** with the
cloud blocked (only cloud-pushed update notifications stop).

!!! warning "Keep it registered in SmartThings"
    Whichever route you pick, **do not remove the appliance from SmartThings.**
    Removing it makes the appliance reset its own Wi-Fi the next time it reaches
    Samsung and drop off your network until you re-onboard it — the community
    integration reports this can happen even when the appliance's internet is
    blocked most of the time. Block its WAN (or redirect its names) with it
    **still registered**.

No source read reports a firmware update *closing* local access on one of these
boards — but the newer OCF-PKI generation proves Samsung can and does close the
fleet-certificate path, so withholding updates also protects the local path you
have.

## Setup, factory reset and rebinding

**Setup** is the ordinary SmartThings onboarding (app or on-appliance), which
joins the machine to Wi-Fi and binds it to your account; local control is then
available on the LAN through the community software above. **Factory reset**
effects on the OCF credential state are not established here, and a reset is
**not** the way to stop updates — see the warning about un-registering.
**Rebinding** to a new network is a SmartThings-app task; an appliance kept
registered but firewalled stays on the LAN, so re-check its address afterwards
(a local client keys on the OCF device id, not the address).

## Other Samsung home devices

- **Newer Bespoke AI Laundry Combo (OCF-PKI) generation** (`WD18DB8995BZ*` /
  `WD53DBA900HZ`): the same transport, but the certificate is refused and there
  is **no supported local path yet**. See
  [its page](samsung-bespoke-ai-laundry-combo.md).
- **Oldest non-SmartThings Wi-Fi appliances** ("Smart Appliance" ACs on
  TCP 2878): cloud service ended 2026-12-01; see the
  [legacy AC spec](samsung-legacy-ac.md).
- **A still-older local interface** (HTTPS on TCP 8888 with a device-issued
  token) exists on some pre-OCF washers, ACs and ovens; the LocalThings
  integration supports it, but it is a different protocol and is noted in the
  spec only as a pointer.

## References

- [`smartthings-local` — OCF/CoAP-over-DTLS library](https://github.com/QuiteYellow/SmartThings-Local)
- [LocalThings — Home Assistant local control of Samsung appliances](https://github.com/mbillow/localthings)
- [Bespoke AI Laundry Combo (OCF-PKI) generation](samsung-bespoke-ai-laundry-combo.md)
- [Blocking Vendor Updates](../blocking-vendor-updates.md)

The full machine-readable spec is
`device-specs/devices/samsung-smartthings-ocf-appliances.yaml`.
