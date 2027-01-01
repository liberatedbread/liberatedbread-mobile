# Sense home energy monitor

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth LE, for setup
> **Manufacturer**: Sense Labs
> **Manufacturer Status**: Active

## Overview

A monitor in the electrical panel that measures the whole home. Readings go to the maker's cloud.

Machine-readable spec: `device-specs/devices/sense-energy-monitor.yaml`. Where this page and the spec
disagree, the spec wins.

## Identifying it

The app scans for service `1eeb698c-d313-40f5-bb29-51c656299c5d` during setup.

## Initial Setup

Have it installed in the panel, then follow the Sense app through Wi-Fi and an account.

!!! warning
    The sensors go in a mains panel. This is a job for an electrician.

## How sure are we?

**Supported by a source**: the scan filter and the setup characteristics, from the app, and the steps, from the install guide.

**Maybe**:

- The setup messages are encrypted MessagePack. The outer frame and the four characteristics are in the
  spec. The commands were not decoded.
- The app also has a fixed web address. It belongs to a smart meter with Sense inside, not to this monitor.
