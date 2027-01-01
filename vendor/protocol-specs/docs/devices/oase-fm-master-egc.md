# OASE InScenio FM-Master EGC

> **Status**: Spec available (untested)
> **Protocol**: WiFi
> **Manufacturer**: OASE
> **Manufacturer Status**: Active

## Overview

An outdoor power strip with three switched sockets and one dimmer. It can also control pumps on its EGC cable. Control is local. The client asks over UDP, and the strip then calls back to the client over TLS.

## Hardware

| Property | Value |
|----------|-------|
| Models | InScenio FM-Master EGC, Home and Cloud |
| Radio | 2.4 GHz Wi-Fi |
| Outputs | Three sockets, one dimmer, EGC cable |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | OASE app |
| Confidence | low |

**Factory reset**: Not found in our sources.

## Pairing

The client sends the app password inside TLS. It is the password set in the OASE app, padded with zeros to 64 bytes.

## Protocol Summary

Turn on socket 1:

```
5c234f41 0d000000 02 01 00c4 00 00 0000 04 00000000 00000000 64 02 00 ff
```

The strip calls back to the client, so the firewall must let port 5999 in.

The full machine-readable spec is `device-specs/devices/oase-fm-master-egc.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- Ports, packets, password check and socket control. Two open-source clients use them.
- Pump on/off and power, on an AquaMax 5000.

**Maybes**:

- The same steps on the Cloud model.
- Power parameter on other pumps.

**Not known**:

- The setup requests on the own Wi-Fi network.
- Whether other EGC pumps use the same power parameter.

## References

- [oase-fm](https://github.com/berkinet/oase-fm)
- [Indigo OASE plug-in](https://github.com/berkinet/Indigo-OASE-FM-Plugin)
- [pyoase](https://github.com/deltasystems-pl/pyoase)
