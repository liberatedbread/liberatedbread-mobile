# igloohome Smart Locks

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: igloohome

## Overview

Smart locks such as the Deadbolt 2S and the OE1 retrofit lock. A client can
recognise one. We did not work out how to unlock it.

## Initial Setup

Pair the lock in the igloohome app. This needs the internet.

**Factory reset**: not recorded.

## Protocol Summary

The lock uses the service `5c3a1523-897e-45e1-b016-007107c96df6`. It has one
characteristic each for pairing, the owner, guests and key fobs. The owner key
comes from a pairing in four steps.

## How sure are we?

- **Read in the app's code**: the services, their use and the kinds of key.
- **Maybe**: what each characteristic allows.
- **Unknown**: the messages.

## References

- [igloohome developers](https://www.igloohome.co/developers)
- [keithle888/igloohome-api](https://github.com/keithle888/igloohome-api)
- [Home Assistant: igloohome](https://www.home-assistant.io/integrations/igloohome/)
- [Pair a Deadbolt 2S](https://support.igloohome.co/support/solutions/articles/35000079546-how-do-i-pair-deadbolt-2s-to-my-phone-)

See `device-specs/devices/igloohome-smart-lock.yaml` for the full spec.
