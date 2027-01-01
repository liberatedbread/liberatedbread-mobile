# Elegoo 3D Printer (SDCP)

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (UDP 3000, WebSocket and HTTP on port 3030)
> **Manufacturer**: Elegoo
> **Manufacturer Status**: Active

## Overview

Elegoo printers with a Chitu control board speak SDCP on the home network. You can watch and
control prints, send files and turn the camera on, without an account.

Machine-readable spec: `device-specs/devices/elegoo-sdcp-printer.yaml`. Where this page and the spec
disagree, the spec wins.

## Hardware

| Printer | Protocol |
|---------|----------|
| Saturn 4 Ultra (resin) | SDCP, used by a community client |
| Centauri Carbon (filament) | SDCP with other status fields, used by community clients |
| Neptune 4, 4 Pro, 4 Plus, 4 Max | Klipper, not SDCP. See Moonraker (`moonraker-klipper-api.yaml`) |

Other brands with a Chitu board answer the same search.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | The printer's touch screen |
| Confidence | medium |

On a Saturn 4 Ultra open **Settings**, then **WiFi**, and choose your network. The device
information page shows the address.

**Factory reset**: we found none in the material we have.

**Rebinding to a new network**: choose the new network on the screen.

## Pairing

None, and no login. Anyone on the network can start a print or turn the camera on.

## Protocol

1. **Search**: broadcast the text `M99999` to UDP port 3000. Each printer answers with its
   name, model, address and `MainboardID`.
2. **Connect** to `ws://<address>:3030/websocket`.
3. **Send** a JSON message with a command number.

| Number | Command |
|--------|---------|
| 0, 1 | Status, details |
| 128, 129, 130, 131 | Start, pause, stop, continue |
| 132, 133 | Stop filling the tank, skip warming up |
| 258, 259 | List files, delete files |
| 320, 321 | Earlier prints |
| 386, 387 | Camera, time-lapse |

Files go to `http://<address>:3030/uploadFile/upload` in pieces of 1 MB.

Starting a print moves motors and turns on heat or a UV lamp. Look at the printer first.

## How sure are we?

**Well supported**: the board maker published the protocol.

**Maybe**:

- The document is for resin printers. The Centauri Carbon probably sends other status
  numbers and more temperatures. We do not have that list.
- We do not know which other Elegoo models have it.
- The document gives free space in bits. That is probably a slip for bytes.

We have not tried a printer ourselves.

## References

- [SDCP V3.0.0](https://github.com/cbd-tech/SDCP-Smart-Device-Control-Protocol-V3.0.0)
- [Elegoo wiki: Saturn 4 Ultra on the network](https://wiki.elegoo.com/saturn/saturn-4-ultra-how-to-enable-remote-printing-via-network-connection)
- [elegoo-homeassistant](https://github.com/danielcherubini/elegoo-homeassistant)
