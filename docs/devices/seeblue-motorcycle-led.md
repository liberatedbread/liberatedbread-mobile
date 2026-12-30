# SeeBlue Motorcycle LED

> **Status**: Spec available
> **Protocol**: BLE
> **Manufacturer**: SeeBlue

## Overview

SeeBlue Bluetooth motorcycle LED lighting controller.

Machine-readable spec: `device-specs/devices/seeblue-motorcycle-led.yaml`.

## Starting a session

1. Connect and turn on notifications on `0xFFE4` (service `0xFFE0`).
2. Write the handshake to `0xFFE9` (service `0xFFE5`): protocol `0x00`,
   packet `00` and six bytes that identify your client.
3. Wait for a reply on protocol `0x02`. Its packet is the message index you
   used, `00`, then `60 60` if the controller accepts you. The vendor apps
   treat any other result as a refused connection.

Every message is `95 <packet length> <message index> <protocol> <packet>
<checksum>`. The checksum makes the bytes after `95` add up to zero modulo
256. The message index starts at 0 and goes up by one for each new message.

Example, with the made-up client id `01 02 03 04 05 06`:
`95 07 00 00 00 01 02 03 04 05 06 E4`.

All of this comes from reading the vendor apps. Nothing here has been tried on
a controller.
