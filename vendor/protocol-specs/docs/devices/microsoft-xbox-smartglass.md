# Microsoft Xbox Console (SmartGlass)

> **Status**: Spec Available (untested)
> **Protocol**: WiFi/LAN (UDP)
> **Manufacturer**: Microsoft
> **Manufacturer Status**: Active

## Overview

Find and wake an Xbox on your network. After an encrypted connection you can also
press buttons, control media, type, see the running app and turn the console off.

The facts come from OpenXbox, an open-source project for the Xbox One. We do not
know which newer consoles and updates still answer.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, on the TV or in the Xbox app |
| Account | Microsoft account |
| Confidence | medium |

To wake the console, set its power option to **Sleep**. In Shutdown mode it does
not wake.

**Factory reset**: Settings, System, Console info, Reset console. You can choose
to keep games and apps.

## Protocol Summary

Everything is on UDP port 5050. Numbers have the high byte first.

| First bytes | Packet |
|-------------|--------|
| `DD 00`, `DD 01` | Search and reply |
| `DD 02` | Power on |
| `CC 00`, `CC 01` | Connect and reply |
| `D0 0D` | Encrypted message |

**To find a console**, broadcast `dd00000a000000000000000800000002`. The reply has
its name, a UUID and a certificate.

**To wake it** you need its Live ID. This is the subject name in the certificate.
Read it once while the console is on, and keep it.

**To control it**, make a shared key with the public key in the certificate. The
spec has the key steps, message types, buttons and media commands. The console may
also want an Xbox Live login, depending on its settings.

## Take care

Power off can end a running game. Unsaved progress may be lost.

## How sure are we?

**Well supported for the Xbox One.** Packet layouts. OpenXbox includes test
packets, and ours match them for search and power on.

**Maybe.**

- Xbox Series X and S, and recent updates. Nothing we read shows that they answer.
- Connecting with no login.
- The newest Xbox app. We saw no sign of this protocol in it. It seems to use the
  cloud.

**Not known.** What the Xbox app sends to `192.168.137.1:10248` during first setup.

## References

- [xbox-smartglass-core-python](https://github.com/OpenXbox/xbox-smartglass-core-python)
- [Xbox: about power options](https://support.xbox.com/en-US/help/hardware-network/power/learn-about-power-modes)
- [Xbox manuals](https://support.xbox.com/en-US/help/hardware-network/console/manuals-specs)
