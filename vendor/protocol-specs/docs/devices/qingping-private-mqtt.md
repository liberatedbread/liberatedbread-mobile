# Qingping on a Private MQTT Broker

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (MQTT, JSON or binary)
> **Manufacturer**: Qingping (Cleargrass)
> **Manufacturer Status**: Active

## Overview

Qingping lets an owner point its Wi-Fi monitors at their own MQTT broker. This covers the Air Monitor, Air Monitor 2, Air Monitor Lite, the Bluetooth Gateway and the battery sensors. For their Bluetooth advertisements, see [Qingping stock BLE](qingping-stock-ble.md).

The switch is made once on the vendor's developer site, so an account is needed at the start.

## Hardware

| Property | Value |
|----------|-------|
| Radio | Wi-Fi |
| MAC prefix | `58:2D:34`, sometimes `04:CF:8C` |
| Open ports | None. The device is the MQTT client |
| Wired option | The Indoor Environment Monitor also has Modbus RTU |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Passphrase protection | unknown |
| Confidence | medium |

1. Set up the device in the Qingping+ app, so that it is on Wi-Fi and in an account.
2. Sign in at developer.qingping.co with the same account and create a private configuration: broker host, port, user, password, client ID, and the two topics.
3. Assign the configuration to the device and restart it. Expect: the device connects to your broker.
4. Subscribe to the device's upload topic. Expect: messages of type 12 or 17, or binary frames that start 43 47.

**Factory reset**: The binary protocol has a reset key. Button steps were not in the pages that were read.

## Pairing

The broker controls access. Use a password, because anyone who can publish to the device can move it to another broker.

## Protocol Summary

### JSON devices

The owner picks the topics. The vendor's example is `sensor/<mac>/up` and `sensor/<mac>/down`.

| Type | Direction | Meaning |
|---|---|---|
| 12 | up | Live readings |
| 17 | up | Stored readings. Answer with type 18 |
| 10 | up | Asks for the sub-device list. Answer with type 11 |
| 12 | down | Set the live rate |
| 17 | down | Change settings |
| 16 | down | Change the broker |

The Air Monitor Lite sends nothing until it gets its type 11 answer.

### Binary devices

```
43 47 | command | length u16 | items | sum u16
```

Each item is a key, a u16 length and a value. Numbers are low byte first.

See `device-specs/devices/qingping-private-mqtt.yaml` for every field.

## How sure are we?

Good. The facts come from the vendor's own pages, and its example packet passes the checksum. Two of those pages disagree about the scale of the offsets. The Modbus page prints the last two bytes of its example in the wrong order. Nothing was run on hardware.

Still unknown:

- How to set the broker without a vendor account.
- Which scale the offsets really use. Two vendor pages disagree.
- Whether TLS works with a private broker.

## References

- [Qingping MQTT protocol for air monitors](https://developer.qingping.co/private/communication-protocols/air-monitor/mqtt)
- [Qingping private deployment](https://developer.qingping.co/private)
- [qingping_cgs1](https://github.com/mash2k3/qingping_cgs1)
- [ha-qingping](https://github.com/bob-tm/ha-qingping)
- [qingping-air-monitor-mqtt](https://github.com/GreyEarl/qingping-air-monitor-mqtt)
