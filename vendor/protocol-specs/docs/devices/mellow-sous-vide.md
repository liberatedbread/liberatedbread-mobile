# Mellow Sous Vide Cooker

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi, vendor cloud only
> **Manufacturer**: Mellow Inc
> **Manufacturer Status**: Shut down

## Overview

This cooker worked only through Mellow's servers, and they are gone. **No way to control it locally is known.** This page keeps what the last app shows, for anyone who wants to revive one.

## What the phone sent to the cooker

Only one thing: the Wi-Fi name and password, by flashing the screen at the cooker (Electric Imp calls it BlinkUp). The packet is:

1. eight bytes `55`, then `2A`
2. the length of the fields
3. fields: type, length, value (1 is the Wi-Fi name, 6 the password)
4. a 2-byte checksum

The checksum is an unusual mix, and ready-made CRC functions give other results. The spec has the rule and two made-up examples.

## Pairing

| Question | Answer |
|---|---|
| Is pairing required? | No |

There is no Bluetooth or network link between phone and cooker.

## Could it be revived?

The app would accept a new server, because it reads the address over plain HTTP. But the cooker listens to Electric Imp's cloud, through code in Mellow's own account. A revival most likely means replacing the Wi-Fi module or the controller.

## How sure are we?

**Well supported**: the app has no local control, and its server name no longer exists (checked 2026-09-28).

**Maybe**: the flash packet was read from the app and never tried. A survey says the later Mellow Duo has Bluetooth; the app does not support that.

Nothing here was run on hardware by this project.

## References

- <https://www.slashgear.com/mellow-sous-vide-owners-get-unwelcome-subscription-surprise-27630842/>
