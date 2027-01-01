# ECHONET Lite node

> **Status**: Spec Available, untested against hardware
> **Protocol**: UDP 3610 on the LAN, big-endian frames, no auth
> **Manufacturer**: ECHONET Consortium (multi-vendor standard)
> **Manufacturer Status**: Active

## Overview

ECHONET Lite is the open standard behind most Japanese HEMS appliances — air
conditioners, smart meters, solar/battery systems, heat-pump water heaters and EV
chargers from Mitsubishi, Panasonic, Daikin, Sharp, Toshiba and others. A
controller reads and writes numbered **properties (EPC)** on numbered **objects
(EOJ)** inside a node, over UDP port 3610. The contract is in
[`echonet-lite.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/echonet-lite.yaml).

This is a protocol-level spec for the common LAN transport, not one appliance.

!!! caution "Unauthenticated, and writes act on real appliances"

    Base ECHONET Lite has no authentication: any host on the segment can read and
    write any node. Network isolation is the only control. Never write the
    identification-number (0xD7/0xD9) or cumulative-energy reset properties — they
    clear meter history.

## Find nodes

Send a **Get** of property `0xD6` (self-node instance list) on the node-profile
object `0x0EF001` to the IPv4 multicast group `224.0.23.0` (IPv6 nodes join
`ff02::1`). The probe frame is `10 81 00 01 05 ff 01 0e f0 01 62 01 d6 00`.
Replying nodes answer with Get_Res (0x72) carrying their instance list; many also
push an instance-list notification at boot.

## The frame

Big-endian, no checksum:

```
EHD1=10 EHD2=81 TID(2) SEOJ(3) DEOJ(3) ESV OPC {EPC PDC EDT}...
```

`ESV` is the service: Get `0x62`, SetC `0x61` (reply required), SetI `0x60` (no
reply). Replies: Get_Res `0x72`, Set_Res `0x71`. Errors end in …_SNA (Get_SNA
`0x52`, SetC_SNA `0x51`, SetGet_SNA `0x5E`). A Set_Res confirms **acceptance
only** — read the property back to confirm the physical change.

Property maps (0x9D/0x9E/0x9F) use two encodings: a count + EPC list when the
first byte ≤ 16, otherwise a 16-byte bitmap.

## How sure are we?

- **Well established:** framing, service codes, discovery and the property-map
  encoding — from the published standard and several interoperable open
  implementations (pychonet, node-echonet-lite).
- **Fuzzy / per-vendor:** how widely multi-property batching (OPC > 1) is
  honoured; reply-port behaviour; vendor EPC extensions beyond the standard
  tables.
- **Found error in the wild:** node-echonet-lite labels SetGet_SNA as `0x5F`; the
  standard value is `0x5E`.
- **Out of scope:** getting the appliance onto Wi-Fi (vendor-specific), the
  Route-B (Wi-SUN) smart-meter link, and the secure/TLS profile.

## References

- [ECHONET Lite Specification v1.14 (English)](https://echonet.jp/spec_v114_lite_en/)
- [pychonet](https://github.com/scottyphillips/pychonet)
- [node-echonet-lite](https://github.com/futomi/node-echonet-lite)
