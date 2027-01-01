# Pebble Smartwatch

> **Status**: Abandoned — Pebble closed 2016; firmware open-sourced 2025, revived by Rebble
> **Protocol**: BLE
> **Manufacturer**: Pebble Technology (defunct 2016; revived via Rebble + Core Devices)
> **Manufacturer Status**: Abandoned

## Overview

The original crowdfunded smartwatch line. Pebble shut down in 2016, but in 2025 the firmware was open-sourced 100%, Rebble runs the appstore, and Core Devices ships new compatible hardware. Full local control.

## Protocol Summary

Every Pebble Protocol frame is:

| Offset | Length | Description |
|--------|--------|-------------|
| 0–1 | 2 | Body length, **u16 big-endian**, excluding this four-byte header |
| 2–3 | 2 | Endpoint, **u16 big-endian** |
| 4 | `body_length` | Endpoint-specific body |

Fields inside bodies are big-endian by default unless their message definition
overrides that. Direct Bluetooth serial uses **115200 baud**, over
RFCOMM on the standard Serial Port Profile UUID
`00001101-0000-1000-8000-00805f9b34fb`; that is the original, Steel, Time, Time
Steel and Time Round, while the vendor app treats Pebble 2 as a BLE watch. A port-9000
WebSocket developer connection and QEMU are alternative libpebble2 transports.
Only one connection is supported at a time.

### Pairing service (BLE)

Before PPoGATT, the vendor app uses service
`0000fed9-0000-1000-8000-00805f9b34fb` to read the watch's pairing state and
start pairing. Its characteristics are on the Pebble base shown below. This
comes from reading the vendor's Android app, not from a watch.

| Characteristic | Use |
|----------------|-----|
| `00000001-…` | Connectivity status notifications: connected / paired / encrypted flags and a pairing error code |
| `00000002-…` | Pairing trigger, a one-byte flag write |
| `00000003-…` | MTU negotiation, for hosts that cannot request an ATT MTU |
| `00000005-…` | Connection parameters; missing on older firmware |

### PPoGATT transports

These UUIDs use the Pebble base `xxxxxxxx-328e-0fbb-c642-1aa6699bdada`, not
the Bluetooth SIG base. Only the V1/V2 watch-hosted entries below are watch
GATT services. Forward `10000000-…` is hosted by the phone and is therefore
documented as a host-aware transport, not as a service on the watch.

| Transport | Service and characteristics | Direction |
|-----------|-----------------------------|-----------|
| Forward, phone-hosted | Service `10000000-…`; data `10000001-…`; meta `10000002-…` | Watch reads meta and writes data to phone; phone notifies watch. Watch sends the first ResetRequest. |
| Pebble-2 watch-hosted V1 | Service `30000003-…`; notify `30000004-…`; meta `30000005-…`; write `30000006-…` | Phone reads meta, receives watch notifications, and writes the separate data-write characteristic. |
| Reversed watch-hosted V2 | Service `40000000-…`; notify `40000001-…`; write `40000003-…` | Phone subscribes then sends the first ResetRequest to `40000003`; watch replies on `40000001`. No meta characteristic exists. |

PPoGATT packets prepend a one-byte header containing sequence number in bits
3–7 and packet type in bits 0–2 (data 0, ack 1, ResetRequest 2, ResetComplete
3). The payload carries the Pebble Protocol stream above. Generation-specific
battery/GATT support and firmware-update transport/signing remain unresolved;
do not assume one watch generation's endpoints apply to every model.

See `device-specs/devices/pebble-smartwatch.yaml` for the full machine-readable spec.

## References

- <https://libpebble2.readthedocs.io/en/latest/protocol/>
- <https://rebble.io/>
- <https://ericmigi.com/blog/pebble-watch-software-is-now-100percent-open-source/>
