# Onewheel (BLE)

> **Status**: Spec Available (unverified) — active but hostile; firmware unlock handshake
> **Protocol**: BLE
> **Manufacturer**: Future Motion
> **Manufacturer Status**: Active

## Overview

The Onewheel self-balancing board (V1/+/XR/XR Classic/Pint/Pint X/GT/GT S-Series) is controlled over BLE with a per-attribute GATT. Future Motion is hostile — firmware ≥ 4034 won't stream telemetry until the client answers a keyed challenge — so the community pOneWheel app implements the published unlock handshake.

Riding data and settings travel over local BLE, but the board is not cloud-free. The vendor app needs the internet to activate a board and to download firmware. On board firmware ≥ 4141 it also gets the telemetry-unlock answer from the vendor cloud, then stores it for later connections. This comes from static analysis of the vendor app and has not been tested on a board.

## Protocol Summary

Service e659f300-…; per-attribute chars (f303 battery %, f30b speed RPM, f316 voltage, f311 firmware). Unlock (FW 4034 up to 4140): read challenge from f3fe, write CRX + MD5(challenge + published static key) + XOR checksum to f3ff. From FW 4141 the answer written to f3ff is issued by the vendor cloud, and no local computation is known.

See `device-specs/devices/onewheel-ble.yaml` for the full machine-readable spec.

## References

- <https://github.com/ponewheel/android-ponewheel>
