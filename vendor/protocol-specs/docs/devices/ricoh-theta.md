# Ricoh Theta

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth LE, with control over Wi-Fi
> **Manufacturer**: Ricoh
> **Manufacturer Status**: Active

## Overview

A 360-degree camera. Ricoh publishes both its web API, used on the camera's own Wi-Fi, and its
Bluetooth API.

Machine-readable spec: `device-specs/devices/ricoh-theta.yaml`. Where this page and the spec
disagree, the spec wins.

## Identifying it

Scan for service `f74d1ba5-bc52-4f10-99c0-85e785ebe43f`, as the app does. On the THETA V and Z1 the
Bluetooth name is the digits of the serial number, so it does not help.

## Taking a picture over Bluetooth

In service `1d0f3602-8dfb-4340-9045-513040dad991`:

1. Write `00` to `e8f0edd1-6c0f-494a-95c3-3244ae0b9a01` (still format).
2. Write `00` to `78009238-ac3d-4370-9b6f-c9ce2f4e3ca8` (still mode).
3. Write `01` to `fec1805c-8905-4477-b862-ba5e447528a5`. It notifies `00` when the file is saved.

To wake the camera, write `01` to `b58ce84c-0666-4de9-bec8-2d27b27b3211` in service
`8af982b1-f1ff-4d49-83f0-a56db4c431a7`.

## Initial Setup

The THETA V and Z1 want to know the client first:

1. Join the camera's Wi-Fi.
2. Register an identifier of your own with `camera._setBluetoothDevice`.
3. Turn Bluetooth on with the option `_bluetoothPower`.
4. Connect and write the same identifier to characteristic `ebafb2f0-0e0f-40a2-a84f-e2f098dc13c3`.

The THETA X does not need this. The camera does not use Bluetooth pairing.

## How sure are we?

**Supported by a source**: the setup and shutter steps, from Ricoh's own documents, and the services, from the app.

**Maybe**:

- Newer services in the app are not all in Ricoh's documents. Their contents were not traced.
