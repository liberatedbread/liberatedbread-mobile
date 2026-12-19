# NETGEAR Orbi RBR20 — local session on firmware 2.7.6.6

> **Status**: Identify-only; reported firmware findings, untested on hardware
> **Protocol**: LAN HTTP fingerprint + HTTPS administrative SOAP session
> **Manufacturer**: NETGEAR
> **Manufacturer Status**: Active

## Overview

This page covers **only the Orbi RBR20 router running V2.7.6.6**. It documents
how an owner-authorized client can identify that exact build and use ordinary
local administrative `SOAPLogin` to mint a short-lived session. It does not
provide a general router-control integration.

The RBR20 2.7.6.6 image advertises `LoginMethod=2.0`. Nothing here applies to
RBS20, RBR750, RAX50, other Orbi or Nighthawk models, other RBR20 firmware, or
LoginMethod 3. In particular, this is not the cloud-relayed LoginMethod-3 token
flow.

**Evidence boundary:** no router was contacted and no project hardware login
was completed. Firmware supplied the session rules; the mobile client supplied
the normal local request flow. An isolated mint routine ran in a scratch
emulator, but full CGI login stopped at an unavailable router service and
returned no session. All timing, reboot and validation behavior below is
therefore `reported`, not a live measurement.

## Hardware and scope

| Property | Value |
|----------|-------|
| Exact model | RBR20 |
| Exact firmware | V2.7.6.6 |
| Category | Network router |
| Integration | `identify_only`; no router-control entities or commands |
| Fingerprint | HTTP/80 `GET /currentsetting.htm` on an owner-selected address |
| Session endpoint | HTTPS/443 `POST /soap/server_sa/` |
| Authorization | Existing local administrative username/password |
| Session credential | Opaque `jwt_local` cookie |
| Cloud required for this login | No |

## Initial setup and exact fingerprint

Start with an already configured RBR20 and an owner-known LAN address. Initial
router onboarding and WAN/Wireless provisioning are outside this page. No
model-specific broadcast, mDNS or SSDP discovery rule is established, so do
not auto-select a device merely because it is a NETGEAR web server.

Request:

```http
GET /currentsetting.htm HTTP/1.1
Host: <owner-selected-address>
```

This fingerprint read is **HTTP/80**, separate from the SOAP HTTPS port. Require
HTTP success and parse nonblank lines as case-sensitive `key=value` records,
accepting CR, LF or CRLF. Reject HTML/login pages and duplicate keys. Empty
values are permitted on non-required records such as `Region=`, but every one
of these required records must be present with an exact, nonempty whole value:

```text
Firmware=V2.7.6.6
Model=RBR20
SOAPVersion=3.76
LoginMethod=2.0
SOAP_HTTPs_Port=443
```

A prefix is not enough: `RBR20X`, `V2.7.6.60`, a different `LoginMethod`, or a
missing field must all reject the candidate. Do not proceed to login on a
wrong-model or wrong-firmware response.

**Factory reset:** not established and deliberately not documented. This page
contains no factory-reset, password-recovery or administrative-reset operation.

**Rebinding/network changes:** the RBR20 is the gateway, not a Wi-Fi client
being provisioned by this flow. Restore its owner-configured LAN reachability
and repeat the fingerprint. A reboot invalidates the previous session even if
the router returns at the same address.

## Pairing and credentials

| Property | Value |
|----------|-------|
| Client pairing | Existing local administrative login; no physical pairing mode |
| Security mode | `app_layer` |
| Bonding | None; the session is not a persistent client bond |
| Password source | Owner-chosen router admin credential |
| One client at a time | Unknown |
| Session recovery | Fresh `SOAPLogin` after HTTP 401 or SOAP ResponseCode 401; no recovery bypass |

Use HTTPS/443 from the validated `SOAP_HTTPs_Port`. Pin the router certificate
only after an owner-verified inspection. The reviewed client disabled ordinary
certificate checks; **do not copy that behavior**. The exact RBR20 certificate
chain was not captured.

Never log or commit the owner password or session cookie. The XML below uses a
synthetic password solely to show framing.

## Local session mint

Send the administrative login to the exact path and action recovered from the
normal local client flow:

| Property | Value |
|----------|-------|
| Method and path | `POST /soap/server_sa/` |
| Scheme and port | HTTPS, port `443` on this exact image |
| `SOAPAction` | `urn:NETGEAR-ROUTER:service:DeviceConfig:1#SOAPLogin` |
| SOAP service namespace | `urn:NETGEAR-ROUTER:service:DeviceConfig:1` |
| Body arguments | `Username`, then `Password`; XML-escape both values |

```xml
<?xml version="1.0" encoding="UTF-8"?>
<v:Envelope xmlns:v="http://schemas.xmlsoap.org/soap/envelope/" xmlns:m="urn:NETGEAR-ROUTER:service:DeviceConfig:1"><v:Header><SessionId>A7D88AE69687E58D9A0</SessionId></v:Header><v:Body><m:SOAPLogin><Username>admin</Username><Password>synthetic-password-not-for-hardware</Password></m:SOAPLogin></v:Body></v:Envelope>
```

The `SessionId` element above is the fixed SOAP-envelope constant used by the
reviewed vendor client; it is **not** the minted `jwt_local` session. That
19-character value is unverified: the open-source pynetgear client
(`pynetgear/const.py` at `d9b34149`) sends `<SessionID>A7D88AE69687E58D9A00</SessionID>`
instead, with one more trailing `0` and different element casing. Which form the
RBR20 requires is listed under the spec's `remaining_unknowns`. A successful response
sets a cookie of the form:

```text
Set-Cookie: jwt_local=<opaque-value>
```

Send that exact value on later SOAP requests as:

```text
Cookie: jwt_local=<opaque-value>
```

Only issuance of this cookie is established. The complete success SOAP body
and cookie attributes such as `Path`, `Secure`, `HttpOnly` or `Max-Age` were
not captured, so do not invent them.

## Session acceptance and lifetime

The token is an **opaque router-backed session key**, not a standalone bearer
credential that a client may manufacture. The firmware's current-build
validator requires all of the following against one volatile session entry in
`/tmp/soap_sessions`:

1. The request client MAC matches the recorded MAC case-insensitively.
2. The entry remains valid.
3. The cookie token matches that entry's token exactly and case-sensitively.

A self-signed or otherwise standalone value is insufficient without this
router entry. Decoding claims, changing an embedded expiry or producing a
valid-looking signature does not create a session. This page deliberately
publishes no token-construction or signing route.

The two lifetime bounds use **router uptime in whole seconds**:

| Event | Idle deadline | Absolute deadline |
|-------|---------------|-------------------|
| Successful `SOAPLogin` at uptime `t` | `t + 300` | `t + 3600` |
| Each subsequent accepted request at uptime `t` | Replace with `t + 300` | **Unchanged** |
| Request when `t` is greater than either deadline | Reject | Reject |

The static comparison accepts at exact deadline equality and rejects on the
next whole second. Activity therefore provides a 300-second sliding idle
window, but even continuous activity cannot carry a session beyond 3,600
seconds from mint. Do not substitute wall-clock time or a token's embedded
expiry for these router session-table checks.

A reboot clears the volatile session entries and resets uptime. Every
pre-reboot cookie then requires a fresh administrative login, regardless of
how unexpired its contents appear.

### Handling HTTP 401 or SOAP ResponseCode 401

Treat either an HTTP 401 status or a SOAP `<ResponseCode>401</ResponseCode>` as
an authentication failure requiring a fresh login. A SOAP 401 can arrive inside
an **HTTP 200** response, so checking only the transport status is insufficient.

1. Discard the rejected cached cookie and mark that local session unusable.
2. Perform normal administrative `SOAPLogin` again with the owner credential.
3. Store the newly returned `jwt_local` value.
4. Retry the original request **at most once**. A second HTTP or SOAP 401 in
   either form stops the flow.

Do not retry in a loop, switch to a different model's login method, or attempt
password recovery/reset. No such fallback is part of this specification.

## What remains unknown

Exact-model hardware work still needs to establish:

- the live `currentsetting.htm` byte format, including line endings and any
  regional firmware suffix;
- the SOAP TLS certificate and an owner-verified pinning procedure;
- the complete successful login response and cookie attributes;
- deadline equality, sliding refresh, absolute expiry and reboot behavior;
- client-MAC changes and concurrent-client eviction policy.

Other hardware and firmware, including all LoginMethod-3 behavior, require
separate evidence and are not open questions this page attempts to answer by
analogy.

## References and evidence

- [NETGEAR RBR20 firmware V2.7.6.6](https://www.downloads.netgear.com/files/GDC/RBR20/RBR20-V2.7.6.6.zip) —
  exact image analyzed. ZIP SHA-256:
  `652fbf9012d4747075a3954a6d685c91b8f8490f86acc04c21504afab87e4a73`.
- [Orbi Router Model RBR20 Quick Reference Guide](https://www.downloads.netgear.com/files/GDC/RBR20/RBR20_QRG_EN.pdf) —
  vendor hardware/setup guide; it does not document this SOAP session behavior.

The extracted IMG SHA-256 is
`4e514f1008afe4196367be23bdf652af2d5de6232941d8b6bbb4389744fd62f5`;
the analyzed `soap-api` SHA-256 is
`c48be7f95a6adf0b0e1fac3e4674c881576f071be61ba05511897b0bb75b8154`.
No firmware binary, router credential, real token or owner-specific identifier
is included here.
