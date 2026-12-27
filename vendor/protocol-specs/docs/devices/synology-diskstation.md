# Synology DiskStation NAS (identify-only)

> **Status**: Identify-only (discovery signature from public reverse-engineering; untested — no hardware)
> **Protocol**: findhostd (UDP 9999) — Synology Assistant discovery
> **Manufacturer**: Synology Inc.
> **Manufacturer Status**: Active — recognised and linked to DSM, not driven here

## Overview

Synology DiskStation/RackStation NAS units run DSM and are found on the local
segment by Synology Assistant and the web-based `find.synology.com` finder,
which talk to the on-device **findhostd** service over UDP 9999. This app
**identifies** the NAS — shows a NAS pictogram and deep-links to DSM — rather
than driving DSM (its web UI and APIs are fully capable and out of scope as home
infrastructure).

## Discovery Summary

- **findhostd**, UDP 9999 (also 9997/9998). Synology Assistant sends a
  broadcast query; findhostd answers with a broadcast + a unicast reply.
- Packet framing begins with an 8-byte magic ending in ASCII **`SYNO`**
  (`53 59 4E 4F`): plaintext `12 34 56 78 53 59 4E 4F`, encrypted
  `12 34 55 66 53 59 4E 4F`. This magic is Synology-specific, so a reply
  carrying it is an unambiguous identification.
- Payload after the magic is records of a one-byte type, a one-byte length and
  the value. The reply carries MAC, serial, model and hostname, but **no public
  source says which type is which**: only the packet type (`01`) and the two
  MAC addresses of a request (`19` and `7c`) are published. So a NAS can be
  recognised by the magic, and not yet told apart from another one.
- findhostd answers a solicitation (it does not beacon). The spec ships **no
  probe_hex** — the exact valid query TLV is not in our captures, so we do not
  publish unverified probe bytes; a consumer listens for broadcast replies or
  sends a valid Assistant query.

**Admin**: DSM at `https://<ip>:5001/` (HTTPS default) or `http://<ip>:5000/`
(HTTP default). Both are DSM defaults and commonly reconfigured.

## DSM's own API

The app does not use this. It is here for anyone writing a local client, and
comes from Synology's published login and File Station guides, not from a test.

1. Ask what is there: `GET /webapi/entry.cgi?api=SYNO.API.Info&version=1&method=query`.
   Older DSM uses `/webapi/query.cgi`. The reply gives each API's path and its
   lowest and highest version. Use those rather than fixed ones.
2. Log in with `SYNO.API.Auth`, method `login`. Send the password in a POST body
   over HTTPS, never in the URL. Accounts with two-step sign-in also need
   `otp_code`.
3. Send the returned `sid` with each request (`_sid`, or the cookie), and the
   `synotoken` as `SynoToken` if there was one.
4. Log out with method `logout`.

No Synology account or QuickConnect is needed on the LAN.

## References

- <https://kb.synology.com/en-us/DSM/tutorial/What_network_ports_are_used_by_Synology_services>
- <https://medium.com/@cq674350529/a-journey-into-synology-nas-part-2-analyzing-findhostd-service-2264e4fd21e9>
