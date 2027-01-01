# Narwal Flow and Freo Robot Vacuums

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi
> **Manufacturer**: Narwal
> **Manufacturer Status**: Active

## Overview

Robot vacuums and mops with a base station. Many models take commands over an open WebSocket on the home network, without a password.

!!! warning "Safety"
    The robot moves by itself and anyone on the network can command it. Check that the floor is clear. The open socket also gives out the floor plan and, through a developer request, the Wi-Fi password, so keep the robot off shared networks.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | medium (not tried by this project) |

The Narwal app puts the robot on Wi-Fi. No local way was found. Control afterwards is local.

1. Add the robot in the Narwal app.

## Pairing

None.

## Protocol Summary

`ws://<robot>:9002`, binary frames, no password:

`01 <topic length + 2> 22 <topic length> <topic> <protobuf>`

The topic starts with a product key and the robot's own 32-digit id. Try the known product
keys (in the spec) with a wake request, and read the id from the topic of the first
broadcast. Answers carry no topic, so send one request at a time.

| Topic ending | Effect |
|---|---|
| `common/yell` | Robot speaks |
| `status/get_device_base_status` | Status |
| `task/pause`, `task/resume`, `task/force_end` | Pause, go on, stop |
| `supply/recall` | Back to the base |
| `clean/start_clean` | Start, with a task |

Freo X Ultra uses another port (6789) and only works through the cloud.

## How sure are we?

Good for the frame and the simple requests. The status fields are partly worked out by watching and differ between models.

Not known yet:

- Product keys of the models not in the spec's list.
- Detergent and bag levels on the newer base.
- How field 3 behaves on the Freo Z Ultra, where it lags.

See `device-specs/devices/narwal-robot.yaml` for the full spec.
