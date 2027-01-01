# GL.iNet Routers

> **Status**: Spec Available (untested)
> **Protocol**: LAN HTTP (JSON-RPC)
> **Manufacturer**: GL.iNet

## Overview

GL.iNet travel, home and cellular routers. Firmware 4.x has a local JSON-RPC
interface. A client can read status and clients, and can reach Wi-Fi, VPN and
modem settings.

## Initial Setup

Set the admin password on the router's web page, usually `http://192.168.8.1`.
Then log in with that password.

**Factory reset**: hold the Reset button for 10 seconds, then let go. It erases every setting. This is from
the guides of the GL-MT3000 and the GL-B3000. A short press of 3 to 4 seconds repairs only the network
settings. Other models may differ.

## Protocol Summary

Everything is a `POST` to `/rpc`:

1. `challenge` for user `root` gives a salt, a nonce and the hash kinds.
2. `login` with the hash gives `sid`.
3. `call` with `[sid, object, method, {}]`, for example `system`, `get_status`.

The hash is taken over `root:crypted password:nonce`.

Firmware 3.x uses other paths, which are mostly unknown.

## How sure are we?

- **From an open client**: login, session and the object names.
- **From one forum post**: the firmware 3.x path.
- **Unknown**: how the app finds a router, and how methods differ by version.
- No router was tried.

## References

- [tomtana/python-glinet](https://github.com/tomtana/python-glinet)
- [Stored API description](https://raw.githubusercontent.com/tomtana/python-glinet/master/pyglinet/api/api_description.json)
- [HarvsG/ha-glinet4-integration](https://github.com/HarvsG/ha-glinet4-integration)
- [GL.iNet recovery guide](https://docs.gl-inet.com/router/en/4/faq/debrick/)
- [GL.iNet remote access guide](https://docs.gl-inet.com/router/en/4/faq/remote_access_web_admin_panel/)

See `device-specs/devices/glinet-routers.yaml` for the full spec.
