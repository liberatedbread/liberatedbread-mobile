# Sony PlayStation 4 (Second Screen)

> **Status**: Spec Available (untested)
> **Protocol**: WiFi/LAN (UDP and encrypted TCP)
> **Manufacturer**: Sony
> **Manufacturer Status**: Active

## Overview

Wake a PS4, put it to rest, press menu keys, type text and start games from your
network. The keys work in the menus, not inside games. The PS5 does not support
this. To stream games, or to wake a PS5, use
[chiaki-ng](https://github.com/streetpea/chiaki-ng).

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Network setup in the console's menu |
| Method | `device_ui` |
| Confidence | medium |

To wake the console, turn on **Enable Turning On PS4 from Network** in its rest
mode settings.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes: an eight digit PIN from the console |
| Security mode | `app_layer` |
| Confidence | medium |

You need two things:

1. **A user credential.** It belongs to a PSN account and never changes.
   pyps4-2ndscreen can catch it from Sony's app once. Keep it secret.
2. **A PIN.** On the PS4, open Settings, Mobile App Connection Settings, Add
   Device.

## Protocol Summary

| Step | Where |
|------|-------|
| Search and wake | UDP port 987, plain text |
| Control | TCP, on the port in the search reply (usually 997) |

A search reply with status 200 means on. 620 means rest mode.

Each TCP message has a length and a type, both 4 bytes, low byte first. From the
login message on it is AES-128-CBC. The client picks the key and wraps it with a
public key that is the same for every PS4.

| Type | Message |
|------|---------|
| 30 | Log in |
| 28 | Press a key |
| 26 | Rest mode |
| 10 | Start a game |
| 14 | Type text |

The spec has every message, the key codes, the login results and example packets.

## Take care

Rest mode and starting a game can close the running game. Unsaved progress is
lost.

## How sure are we?

**Well supported.** Search, wake, the login steps, encryption and message types.
Sony's app and two open clients agree.

**Maybe.**

- How the credential is made. One open client says it is a SHA-256 of the PSN user
  id.
- The login flags. Sony's app and pyps4-2ndscreen send different values.
- If login works with the console cut off from the internet.
- Remote Play facts for PS4 and PS5. They come from chiaki-ng only.

## References

- [pyps4-2ndscreen](https://github.com/ktnrg45/pyps4-2ndscreen)
- [ps4-waker](https://github.com/dhleong/ps4-waker)
- [chiaki-ng](https://github.com/streetpea/chiaki-ng)
- [PS4 User's Guide: turning the console on and off](https://manuals.playstation.net/document/en/ps4/basic/power.html)
