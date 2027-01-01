# Living.AI AIBI pocket robot

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Living.AI
> **Manufacturer Status**: Active

## Overview

A small desk robot. The app talks to it in JSON over one Bluetooth characteristic.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low |

**Factory reset**: No reset steps were found.

## Pairing

Pairing required: Unknown. Security mode: `unknown`. No pairing step was found in the app.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `0000ffe0-0000-1000-8000-00805f9b34fb` | Messages | service |
| `0000ffe1-0000-1000-8000-00805f9b34fb` | Messages | write, notify |

### One message

To ask for the battery, take this text:

```
{"data":{"list":[12],"op":"query"},"type":"sta_req"}
```

Put `bb aa` and its length in two bytes (low byte first) in front. Split the result into packets that
fit the connection. The answer has type `sta_rsp`, and the level is in `data.battery.level`.

See `device-specs/devices/living-ai-aibi.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the service, the name and the frame
- **Well supported**: the request names
- **Well supported**: the field names in the answers
- **Maybe**: the frame for direct movement. The app has it but does not use it
- **Unknown**: the action numbers of the movement frame.
- **Unknown**: messages from the robot that start with `dd cc`.
- **Not tested**: none of this was run on a device by this project.

## References

- [AIBI app page](https://living.ai/aibi-app/)
- [AIBI guide](https://living.ai/play-with-aibi/)
