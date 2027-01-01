# Concept2 Performance Monitor 5 (PM5)

> **Status**: Spec Available (unverified) — active; Concept2 publishes the BLE spec
> **Protocol**: BLE
> **Manufacturer**: Concept2, Inc.
> **Manufacturer Status**: Active

## Overview

The PM5 monitor on Concept2's RowErg/SkiErg/BikeErg. Concept2 publishes its BLE interface, so it is a friendly documented target — pure peer-to-peer BLE, no cloud.

## Protocol Summary

Custom base UUID CE06xxxx-43E5-11E4-..., where `xxxx` is the 16-bit identifier; Device Info (0x0010), Control (0x0020, CSAFE command/response), Rowing (0x0030, status notifications with power/pace/stroke rate), Heart Rate (0x0040, relays a heart-rate reading to the monitor on newer firmware). The multiplexed characteristic (0x0080) identifies its payload with the FIRST byte, and several of its payloads differ from the plain characteristics. Scan for the base UUID with `xxxx` = 0000, as the vendor app does, not for 0x0010. GAP name `PM5 <serial>`.

Workouts are set up with CSAFE frames: start 0xF1, stop 0xF2, a one-byte XOR checksum and byte stuffing. The spec carries the framing rules, the main commands and worked frames.

See `device-specs/devices/concept2-pm5.yaml` for the full machine-readable spec.

## References

- <https://www.concept2.com/service/monitors/pm5/software>
