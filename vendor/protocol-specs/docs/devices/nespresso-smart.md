# Nespresso Vertuo Next, Vertuo Pop and Barista

> **Status**: Spec available (untested)
> **Protocol**: BLE
> **Manufacturer**: Nespresso
> **Manufacturer Status**: Active

## Overview

Connected Nespresso machines talk Bluetooth LE for setup, status and settings, and Wi-Fi for the cloud. Three families use three different sets of UUIDs with much the same roles. The Vertuo Next status layout is known. Brewing over Bluetooth was not found for these machines.

## Hardware

| Property | Value |
|----------|-------|
| Models | Vertuo Next, newer Vertuo machines, Barista |
| Radio | Bluetooth LE and 2.4 GHz Wi-Fi |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Connect directly |
| Confidence | low |

**Factory reset**: Restores the factory settings of the machine.
Vertuo Next button: Plug the machine in. Open and close the head, and leave the lever in the unlock position. Press the button five times within three seconds.

## Pairing

The app writes an eight-byte pairing key and then reads the key state: none, temporary or final. Before that it asks the machine to lower its radio power, so the phone must be very close. A machine that already holds a final key belongs to another app. Use the factory reset to clear it.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `06aa1910-f22a-11e3-9daa-0002a5d5c51b` | **Vertuo Next: identity and pairing** | |
| `06aa3a11-f22a-11e3-9daa-0002a5d5c51b` | Profile version | read |
| `06aa3a21-f22a-11e3-9daa-0002a5d5c51b` | Machine information | read |
| `06aa3a31-f22a-11e3-9daa-0002a5d5c51b` | Serial number | read |
| `06aa3a41-f22a-11e3-9daa-0002a5d5c51b` | Pairing key | write |
| `06aa3a51-f22a-11e3-9daa-0002a5d5c51b` | Pairing key state | read, notify |
| `06aa3a61-f22a-11e3-9daa-0002a5d5c51b` | Radio power request | write |
| `06aa1920-f22a-11e3-9daa-0002a5d5c51b` | **Vertuo Next: status and commands** | |
| `06aa3a12-f22a-11e3-9daa-0002a5d5c51b` | Machine status | read, notify |
| `06aa3a22-f22a-11e3-9daa-0002a5d5c51b` | Machine-specific values | read, notify |
| `06aa3a42-f22a-11e3-9daa-0002a5d5c51b` | Command | write |
| `06aa3a52-f22a-11e3-9daa-0002a5d5c51b` | Command answer | read, notify |
| `06aa1930-f22a-11e3-9daa-0002a5d5c51b` | **Vertuo Next: errors** | |
| `06aa3a13-f22a-11e3-9daa-0002a5d5c51b` | Error to show | read, write |
| `06aa3a23-f22a-11e3-9daa-0002a5d5c51b` | Error information | read, notify |
| `06aa1940-f22a-11e3-9daa-0002a5d5c51b` | **Vertuo Next: settings** | |
| `06aa3a44-f22a-11e3-9daa-0002a5d5c51b` | User settings | read, write, notify |
| `06aa1990-f22a-11e3-9daa-0002a5d5c51b` | **Vertuo Next: Wi-Fi setup** | |
| `06aa3a19-f22a-11e3-9daa-0002a5d5c51b` | Wi-Fi settings | write |
| `06aa3a29-f22a-11e3-9daa-0002a5d5c51b` | Current Wi-Fi | read, notify |
| `06aa3a39-f22a-11e3-9daa-0002a5d5c51b` | Scan request | write |
| `06aa3a49-f22a-11e3-9daa-0002a5d5c51b` | Scan result | read, notify |
| `06aa3a79-f22a-11e3-9daa-0002a5d5c51b` | Market name | read, write |
| `65241910-0253-11e7-93ae-92361f002671` | **Barista: identity and pairing** |  |
| `65243a11-0253-11e7-93ae-92361f002671` | Profile version | read |
| `65243a21-0253-11e7-93ae-92361f002671` | Machine information | read |
| `65243a31-0253-11e7-93ae-92361f002671` | Serial number | read |
| `65243a41-0253-11e7-93ae-92361f002671` | Pairing key | write |
| `65243a51-0253-11e7-93ae-92361f002671` | Pairing key state | read, notify |
| `65243a61-0253-11e7-93ae-92361f002671` | Radio power request | write |
| `65241920-0253-11e7-93ae-92361f002671` | **Barista: status and commands** | |
| `65243a12-0253-11e7-93ae-92361f002671` | Machine status | read, notify |
| `65243a22-0253-11e7-93ae-92361f002671` | Machine-specific values | read, write, notify |
| `65243a42-0253-11e7-93ae-92361f002671` | Command | write |
| `65243a52-0253-11e7-93ae-92361f002671` | Command answer | read, notify |
| `65241930-0253-11e7-93ae-92361f002671` | **Barista: errors** | |
| `65243a13-0253-11e7-93ae-92361f002671` | Error to show | read, write |
| `65243a23-0253-11e7-93ae-92361f002671` | Error information | read, notify |
| `65241990-0253-11e7-93ae-92361f002671` | **Barista: recipes** | |
| `65243a19-0253-11e7-93ae-92361f002671` | Recipe selection | read, write, notify |
| `65243a29-0253-11e7-93ae-92361f002671` | Recipe command | write |
| `65243a39-0253-11e7-93ae-92361f002671` | Recipe answer | read, notify |
| `65243a49-0253-11e7-93ae-92361f002671` | Recipe limits | read |
| `652419a0-0253-11e7-93ae-92361f002671` | **Barista: language** | |
| `65243a1a-0253-11e7-93ae-92361f002671` | Language | read, write, notify |
| `96600100-526e-4676-a11a-af1eb848165b` | **Newer Vertuo: identity** | |
| `96600101-526e-4676-a11a-af1eb848165b` | Profile version | read |
| `96600102-526e-4676-a11a-af1eb848165b` | Serial number | read |
| `96600103-526e-4676-a11a-af1eb848165b` | Pairing status | read, write, notify |
| `96600104-526e-4676-a11a-af1eb848165b` | Firmware versions | read |
| `96600105-526e-4676-a11a-af1eb848165b` | Machine token | write |
| `e0f00100-5c88-455f-98ba-cfe7db1a7d1d` | **Newer Vertuo: commands** | |
| `e0f00101-5c88-455f-98ba-cfe7db1a7d1d` | Request | write |
| `e0f00102-5c88-455f-98ba-cfe7db1a7d1d` | Answer | read, notify |
| `e0f00200-5c88-455f-98ba-cfe7db1a7d1d` | **Newer Vertuo: Wi-Fi setup** | |
| `e0f00201-5c88-455f-98ba-cfe7db1a7d1d` | Wi-Fi settings | write |
| `e0f00202-5c88-455f-98ba-cfe7db1a7d1d` | Current Wi-Fi | read, notify |
| `e0f00203-5c88-455f-98ba-cfe7db1a7d1d` | Scan request | write |
| `e0f00204-5c88-455f-98ba-cfe7db1a7d1d` | Scan result | read, notify |
| `e0f00205-5c88-455f-98ba-cfe7db1a7d1d` | Wi-Fi address | read |
| `e0f00206-5c88-455f-98ba-cfe7db1a7d1d` | Market name | read, write |
| `e0f00300-5c88-455f-98ba-cfe7db1a7d1d` | **Newer Vertuo: firmware update** | |
| `e0f00301-5c88-455f-98ba-cfe7db1a7d1d` | Update command | write |
| `e0f00302-5c88-455f-98ba-cfe7db1a7d1d` | Update status | read, notify |
| `e0f00500-5c88-455f-98ba-cfe7db1a7d1d` | **Newer Vertuo: state report** | |
| `e0f00501-5c88-455f-98ba-cfe7db1a7d1d` | Report header | read |
| `e0f00502-5c88-455f-98ba-cfe7db1a7d1d` | Report update | read, notify |

### Commands

| Command | Bytes (hex) | Meaning |
|---------|-------------|---------|
| `factory_reset` | `03 07 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00` | Restore the factory settings. **Advanced.** |

The Vertuo Next status starts with two bytes of flags. The machine state is the low half of byte 1 plus the high half of byte 2. For example `00 82 00` is a closed machine that is ready.

The full machine-readable spec is `device-specs/devices/nespresso-smart.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The service tables of all three families.
- The status flags and state numbers of the Vertuo Next and the Barista. The two layouts differ.
- The Wi-Fi settings layouts and the Barista recipe layout.
- The button sequence for the factory reset, from the manual.

**Maybes**:

- Which machines use the newer UUID family. The app uses a code name.
- Whether status can be read without the pairing key.

**Not known**:

- Any command that brews a coffee.
- The text commands and the state report of the newer Vertuo family.
- The unit of the auto-off time.

## References

- [Vertuo Next user manual (PDF)](https://www.nespresso.com/shared_res/manuals/vertuo-next/Nespresso-Vertuo-Next_User-Manual_Cluster-2.pdf)
- [Vertuo Pop+ user manual (PDF)](https://www.nespresso.com/shared_res/manuals/vertuo-pop-plus/Nespresso-Vertuo-Pop+_Digital-User-Manual.pdf)
