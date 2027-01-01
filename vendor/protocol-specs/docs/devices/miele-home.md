# Miele@home Appliances

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi
> **Manufacturer**: Miele
> **Manufacturer Status**: Active

## Overview

Washing machines, dryers, ovens and other Miele appliances with Wi-Fi. They speak signed HTTP on the home network, and a client can enrol itself without the Miele cloud while the appliance is unclaimed.

!!! warning "Safety"
    These appliances heat, spin and hold water. Read only, unless somebody is at the appliance. Remote start also has to be allowed on the appliance itself.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Confidence | medium (not tried by this project) |

The appliance opens its own network, takes the home Wi-Fi details, then takes a key from the client.

1. Start Miele@home setup on the appliance.
2. Join the network Miele@home with the password secured-by-tls. If the name has a suffix, the password is the serial number on the type plate.
3. PUT /WLAN with {"SSID":"<name>","Sec":"WPA2","Key":"<password>"}.
4. On the home network PUT /Security/Commissioning with {"GroupID":"<16 hex>","GroupKey":"<128 hex>"} and the header Authorization: MielePairing:Pairing. Expect: A 200 answer. 403 means the appliance already has a key.

## Pairing

None.

## Protocol Summary

HTTP with a signature on every request and encrypted bodies. Read `/Devices`, then `/Devices/<serial>/State`.

`Authorization: MieleH256 <group id>:<HMAC-SHA256>`

## How sure are we?

Fairly sure of enrolment and signing, which an open client uses. Some appliances refuse with 403 from the factory. The app looks for the mDNS type
`_mieleathome._tcp.local.`.

Not known yet:

- The fields of the mDNS record.
- Which appliances refuse local enrolment from the factory.
- Meaning of most DOP2 attributes.

See `device-specs/devices/miele-home.yaml` for the full spec.
