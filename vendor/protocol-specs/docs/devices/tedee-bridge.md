# tedee Bridge

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: tedee
> **Manufacturer Status**: Active

## Overview

The bridge puts tedee locks on the home network. Its HTTP API is documented by the maker
and works without the cloud. It can also call an address of yours when a lock changes,
so there is no need to poll.

Machine-readable spec: `device-specs/devices/tedee-bridge.yaml`. Where this page and the
spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Passphrase protection | unknown |
| Confidence | medium |

!!! warning
    These requests unlock and open a door. Keep the token private.

1. Add the bridge and pair the lock with it in the tedee app.
2. Open the settings of the bridge, switch on the local API, and note the address and
   the token.
3. GET /v1.0/bridge with the header api_token.

## Requests

| Request | Does |
|---------|------|
| `GET /v1.0/lock` | Lists the locks with state and battery |
| `POST /v1.0/lock/{id}/lock` | Locks |
| `POST /v1.0/lock/{id}/unlock` | Unlocks |
| `POST /v1.0/lock/{id}/pull` | Opens the door |
| `POST /v1.0/callback` | Adds an address for the bridge to call |

States: 2 unlocked, 4 unlocking, 5 locking, 6 locked, 7 spring pulled, 255 letting
the spring go.

## How sure are we?

- **Well supported:** all of it. The paths, codes and fields come from the maker's API description.
- **Not known:** whether the bridge announces itself. Look up its address in the app or the router.
- **Token:** sent plain only if the bridge is set for that. Otherwise send a hash of the token and the time, as the spec describes. That part comes from the aiotedee client.

## References

- [tedee Bridge API](https://docs.tedee.com/bridge-api): The maker's API description.
- [aiotedee](https://github.com/zweckj/aiotedee): Python client, used by Home Assistant.
