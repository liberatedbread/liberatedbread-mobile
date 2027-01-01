# ASUS routers and ZenWiFi mesh

> **Status**: Spec Available, untested against hardware
> **Protocol**: HTTP on port 80 or HTTPS on port 8443, with a session cookie
> **Integration**: Identify-only for generic clients. Reads and a few writes are documented
> **Manufacturer**: ASUS
> **Manufacturer Status**: Active

## Overview

ASUS routers answer the same calls that the ASUS Router app and the web page
use. Your router's own admin name and password are enough. No cloud account is
needed. The contract is in
[`asus-router.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/asus-router.yaml).

## Log in

1. Join `name:password`, encode it as base64, then URL-encode it.
2. `POST /login.cgi` with the body `login_authorization=<that text>`.
3. The JSON reply holds `asus_token`. Send it back as `Cookie: asus_token=<token>`.
4. When you are done, `GET /Logout.asp`. Some firmware allows one login at a time, and yours can lock the owner out of the web page.

base64 is not encryption. Use HTTPS if it is on. More than about ten wrong
passwords lock the login for a while.

## Read

`POST /appGet.cgi` with `hook=` and one or more calls joined by semicolons:

| Call | Gives |
|---|---|
| `cpu_usage(appobj)` | Counters. Take the change between two reads |
| `memory_usage(appobj)` | KiB |
| `netdev(appobj)` | Bytes since start, as hex text |
| `uptime()` | Time since start |
| `get_clientlist()` | Clients |
| `get_cfg_clientlist()` | Mesh nodes |
| `nvram_get(productid)` | One setting |

## Write

Settings go to `POST /applyapp.cgi`. Each write names a service to restart. All
writes are marked advanced. A wrong one can cut off the network.

Two sources disagree on the format. The app uses form pairs
(`action_mode=apply&rc_service=reboot`), while the library sends the same pairs
as URL-encoded JSON. Try it first with the lights
(`start_ctrl_led`, `led_val` 0 or 1).

## Reset

Hold the reset button for at least 5 seconds. Rescue mode is different: unplug
the router, then hold reset while you plug it back in. It is for repairing bad
firmware.

## How sure are we?

- **Well supported:** login, the reads, their units and the error codes. They come from a library that many people use. We did not run them.
- **Fuzzy:** the write format, because the sources disagree.
- **Not known:** the newer login (`login_v2.cgi`), the UDP 9999 search packet and the Bluetooth setup frames.

## References

- [asusrouter](https://github.com/Vaskivskyi/asusrouter) and [ha-asusrouter](https://github.com/Vaskivskyi/ha-asusrouter)
- [GT-AX11000 manual](https://dlcdnets.asus.com/pub/ASUS/wireless/GT-AX11000/E23420_GT-AX11000_UM_v3_WEB.pdf)
