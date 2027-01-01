# Shark robot vacuum

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth LE and Wi-Fi
> **Manufacturer**: SharkNinja
> **Manufacturer Status**: Active

## Overview

Robot vacuums used with the SharkClean app, which works through the cloud. The open project
[sharklocal](https://github.com/sharkiqlibs/sharklocal) controls some robots locally. Most of them
use MQTT on port 1883 with protobuf messages in base64. One known model uses plain GET requests on
port 443 or 8080, such as `/get/status` and `/set/go_home`. The spec lists the models, topics and paths.

Machine-readable spec: `device-specs/devices/sharkclean-robot.yaml`. Where this page and the spec
disagree, the spec wins.

## Identifying it

No safe Bluetooth match is known. The app uses service `fcbb`, which is short and may be shared. In
setup mode the robot has a Wi-Fi network whose name starts with `Shark`.

## Initial Setup

Put the robot on its base, then add it in the app on a 2.4 GHz network.

## How sure are we?

**Supported by a source**: the Bluetooth identifiers and the network name, from the app.

**Maybe**:

- The local API comes from the sharklocal code. We have not tried it. Models that are not listed may differ.
- The Bluetooth setup messages are encrypted. How the key is made was not traced.
