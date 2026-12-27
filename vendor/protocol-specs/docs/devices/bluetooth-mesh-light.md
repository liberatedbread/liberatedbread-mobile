# Bluetooth Mesh Lights (any brand)

> **Status**: Identify-only (not tested on hardware)
> **Protocol**: BLE (Bluetooth SIG Mesh)
> **Manufacturer**: Various
> **Manufacturer Status**: Active

## Overview

Bluetooth Mesh is a public standard, and lights that follow it take the same
commands whoever made them. This one spec covers them all: on/off, brightness,
colour temperature and colour. Sengled's Bluetooth bulbs (B11, B12) are one
example.

It works without an account, hub or internet. Whoever adds the light to a mesh
creates its keys.

The catch is the client. A mesh light ignores plain Bluetooth writes. The client
must set the light up, save its keys, count its messages and encrypt each one.
Until a client does that, this spec can only recognise the light.

Machine-readable spec: `device-specs/devices/bluetooth-mesh-light.yaml`. It has
every byte layout, and packets to test an implementation against. Where this page
and the spec disagree, the spec wins.

## Which lights this covers

| Advertised service | Meaning |
|--------------------|---------|
| `0x1827` | Waiting to be set up. Anybody nearby can add it. |
| `0x1828` | Already on somebody's mesh. |

A scan cannot say that a device is a light. Mesh plugs, switches and sensors use
the same two services. After setup, the device's composition data lists its maker
and what it can do.

Many older "mesh" lights use a private scheme and are **not** covered:

- [GE Cync / C by GE](ge-cync-ble-mesh.md), AwoX and EGLO (Telink)
- [Casambi](casambi-evolution-ble.md)
- BRmesh

Some lights join a standard mesh but are driven by their maker's own messages.
Lume Cube's newer lights do this for on/off. The steps below still set them up,
but the light commands may do nothing.

## Setting one up

1. Reset the light if it was ever used with another app. Bulbs usually count
   quick power cycles; the number depends on the maker.
2. Connect and subscribe to `0x2ADC`. Write setup messages to `0x2ADB`.
3. Ask for its capabilities, swap P-256 public keys, and check each other's
   confirmation. Most bulbs need no code.
4. Send it a network key and an address, encrypted. Both sides also work out a
   device key for this one light.
5. Reconnect on service `0x1828`, subscribe to `0x2ADE` and write to `0x2ADD`.
6. Read the composition data. Add an application key and bind it to each light
   model listed.

Save the network key, application key, device key, address and message counter.
If the keys are lost, every light needs a reset.

!!! warning "Keep the message counter"
    Lights silently ignore any message number they have already passed. A client
    that starts again from zero connects normally but controls nothing.

## Light commands

Numbers in these messages are little-endian. `count` goes up by one per command.
Each message is encrypted twice, with the application key and then the network
key, before it is written.

| Command | Opcode | Parameters |
|---------|--------|------------|
| On or off | `82 02` | state (0 or 1), count |
| Brightness | `82 4C` | lightness (2 bytes), count |
| Colour temperature | `82 5E` | lightness (2), kelvin (2), tint (2), count |
| Colour | `82 76` | lightness (2), hue (2), saturation (2), count |

Lightness, hue and saturation run from 0 to 65535. In a colour message, 32768 is
the full, pure colour and 65535 is white.

One connected light passes messages to the others, so a single connection can
control the whole mesh.

## Groups, scenes and schedules

- **Groups:** add a group address (`C000` to `FEFF`) to each light model with `80 1B`,
  then send light commands to that address.
- **Scenes:** `82 46` saves how a light looks now under a number, and `82 42` recalls it.
- **Schedules:** `60` stores a time, the weekdays and an action in one of 16 slots. A light
  only runs them if it knows the time, which `5C` sets.

Not every light has the scene, schedule and time models, so check its model list first.
The spec has the full layouts and a worked schedule.

## How far this is checked

The encryption reproduces the sample messages printed in the standard byte for
byte. The setup exchange follows the standard and was compared with BlueZ, but
has not been run against a light. No retail bulb has been tried.

## References

- [Mesh Protocol specification](https://www.bluetooth.com/specifications/specs/mesh-protocol/)
- [Mesh Model specification](https://www.bluetooth.com/specifications/specs/mesh-model-1-1/)
- [BlueZ mesh](https://github.com/bluez/bluez/tree/master/mesh), an open implementation for Linux
