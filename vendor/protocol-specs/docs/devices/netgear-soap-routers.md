# NETGEAR Nighthawk and Orbi Routers

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi / LAN (SOAP)
> **Manufacturer**: NETGEAR
> **Manufacturer Status**: Active

## Overview

NETGEAR home routers answer requests on the local network. With the router's admin
password a client can list attached devices, read the traffic meter, block a device,
switch guest Wi-Fi and restart the router. Which calls work depends on the model.

The [Orbi RBR20](netgear-orbi-rbr20.md) has its own page for one exact firmware version.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No, for a router that already works |
| Method | `none` |
| Confidence | medium (from an open source library and the vendor's app, not tried) |

Open `http://<router>/currentsetting.htm`. If it lists `Model=` it is a NETGEAR router.
Then log in as `admin` with the password of the router's web page.

**Factory reset:** hold the Reset button with a paper clip for 10 seconds, until the Power
light blinks white (R7000 and RAX80 manuals). This erases all settings.

## Pairing

None. The admin password is the only check.

## Protocol Summary

Requests are SOAP, sent with POST to `/soap/server_sa/`.

| `LoginMethod` | Login |
|---|---|
| Missing or below 2 | `Authenticate`. The router remembers the client's address |
| 2.x | `SOAPLogin`. Send the returned cookie with every call |
| 3 | Untested. The app gets its login token through NETGEAR's cloud |

Some models, such as the R7000P and an R7000 with firmware older than 1.0.9.58, need
`Authenticate` whatever `LoginMethod` says. The spec lists them. If one login is refused,
try the other once, then stop.

If `SOAP_HTTPs_Port` is present and not 0, use HTTPS on that port. Otherwise try HTTP on
80, then 5000. The HTTP status is 200 even when a call fails, so read `ResponseCode` in
the reply: `000` is success, `401` means log in again, `423` means stop trying. Wrap each
change between `ConfigurationStarted` and `ConfigurationFinished`. To block a device, first
switch access control on with `SetBlockDeviceEnable`.

See `device-specs/devices/netgear-soap-routers.yaml` for the full spec.
