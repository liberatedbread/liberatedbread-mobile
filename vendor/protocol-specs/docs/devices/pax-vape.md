# PAX Vaporizer

> **Status**: Complete
> **Protocol**: BLE
> **Manufacturer**: PAX Labs
> **Manufacturer Status**: Server-dependent (BLE control works locally)

## Overview

Temperature-controlled vaporizer (PAX 3, PAX 3.5, Era, Era Pro). The PAX 3, PAX 3.5 and Era use AES-128 OFB encryption with a per-device key derived from the serial number. The Era Pro uses AES-256 CTR with a key exchanged after connecting. PAX is explicitly allowed by project policy.

## Hardware

| Property | Value |
|----------|-------|
| Models | PAX 3, PAX 3.5, PAX Era, PAX Era Pro |
| Chipset | Nordic nRF51822 (PAX 3, Era); nRF52832-class, inferred from the firmware image (Era Pro) |
| Radio | BLE 4.x |
| FCC ID | 2AJWD-PAX3, 2AJWD-X301 (PAX 3, 2020). 2AJWD-ERA and 2AJWD-ERA2 are from a company listing; which product each covers was not checked |

## Protocol Summary

### BLE Services

| UUID | Name | Description |
|------|------|-------------|
| `8e320200-64d2-11e6-bdf4-0800200c9a66` | PAX Service | Primary service (PAX 3, PAX 3.5, Era) |
| `8e320210-64d2-11e6-bdf4-0800200c9a66` | PAX Enrollment Service | Era Pro key exchange and commands |
| `64f50300-efdc-11e6-bc64-92361f002671` | Log service | Era, firmware 0.7.0 or later |
| `64f50310-efdc-11e6-bc64-92361f002671` | Log service | Era Pro |
| `0000180a-0000-1000-8000-00805f9b34fb` | Device Information | Manufacturer, model and serial number |

### Characteristics

| UUID (short) | Properties | Purpose |
|-------------|------------|---------|
| `...0201` | Read | Read encrypted data packets |
| `...0202` | Write | Send encrypted command packets |
| `...0203` | Read, Notify | Notification trigger (data ready to read) |
| `...0210` | -- | Era Pro service (key exchange and commands) |
| `...0212` | Write | Era Pro write (AES-256-CTR encrypted) |
| `...0213` | Read, Notify | Era Pro replies |

### Encryption (PAX 3, PAX 3.5, Era)

- **Algorithm**: AES-128 OFB (NoPadding)
- **Master key** (hex): `f7c866c38f78753086293bd57dd32540`
- **Master key** (bytes): `{0xF7, 0xC8, 0x66, 0xC3, 0x8F, 0x78, 0x75, 0x30, 0x86, 0x29, 0x3B, 0xD5, 0x7D, 0xD3, 0x25, 0x40}`
- **Key derivation**: Read 8-char serial -> duplicate to 16 bytes -> AES-128-ECB encrypt with master key -> per-device key
- **Write flow**: Fill the message to 16 bytes -> generate a random 16-byte IV -> AES-OFB encrypt -> append the IV -> write `[ciphertext (16)] + [IV (16)]`
- **Filler**: the vendor's Android app uses random bytes, its web app and pax-romana use zeros. No client found sends a shorter message
- **Read flow**: Last 16 bytes = IV, everything before = ciphertext -> AES-OFB decrypt with per-device key and extracted IV

### Encryption (Era Pro)

- **Algorithm**: AES-256 CTR (NoPadding) on service `...0210`, with a random 32-byte key made by the client
- **Nonce**: 16 bytes, carried in every packet
- **Key exchange**: five messages after connecting, before any command. The first one carries the key unencrypted. The spec's `era_pro_key_exchange` block has the byte layout
- **Fixed IV**: `deadbeefdeadbeefdeadbeefdeadbeef`, used with the stored key only for the advertisement of a paired Era Pro: to compute the service UUID it advertises and to decrypt its manufacturer data

This page used to describe the Era Pro path as AES-128 CTR with the fixed IV. Both vendor clients show otherwise. None of this has been tested on hardware.

### Message Types

| Byte | Name | Direction | Payload |
|------|------|-----------|---------|
| `0x01` | ActualTemp | Device->Host | uint16 LE, value/10 = degrees C (PAX 3 and PAX 3.5 only) |
| `0x02` | HeaterSetPoint | Bidirectional | uint16 LE, value/10 = degrees C |
| `0x03` | Battery | Device->Host | uint8, 0-100% |
| `0x06` | LockStatus | Bidirectional | uint8, 0=unlocked, 1=locked |
| `0x08` | PodInserted | Device->Host | uint8 (Era/Era Pro only) |
| `0x0A` | DisplayName | Bidirectional | Length-prefixed UTF-8 |
| `0x13` | DynamicMode | Bidirectional | uint8 heating profile |
| `0x18` | SupportedAttributes | Device->Host | uint64 LE bitfield |
| `0xFE` | StatusUpdate | Host->Device | uint64 LE bitmask of the attributes to read, bit N = attribute N |

### Next Steps

- Validate message types with HCI snoop capture
- Document remaining attributes (ColorTheme, HapticMode, Brightness)

## Tools Used

- [x] Community blog posts and source code
- [x] APK decompilation (jadx) -- master key found in the app's encryption code

## References

- [Reverse Engineering Bluetooth Vapes -- Part 1](https://blraaz.me/reverse-engineering/2021/08/29/bluetooth-reverse-engineering.html)
- [Part 2: Electric Boogaloo](https://blraaz.me/reverse-engineering/2021/10/04/pax-protocol-electric-boogaloo.html)
- [tristanseifert/pax-controller-test](https://web.archive.org/web/20240218133054/https://github.com/tristanseifert/pax-controller-test) (ISC license; archived copy, the repository is gone)
- [evertonstz/pax-romana](https://github.com/evertonstz/pax-romana) -- web client; its status request shows the 16-byte fill

## Contributors

- Tristan Seifert (blraaz.me) -- original reverse engineering
