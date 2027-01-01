# xBloom Studio / Original Coffee Machine

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: xBloom
> **Manufacturer Status**: Active

## Overview

A pour-over machine with a grinder and a scale. Over Bluetooth you can read the weight and state, load a recipe and run it. Two open projects each did this on a Studio.

## Connecting

Look for a name that starts with `XBLOOM`. GoodWe solar inverters use the same service number, so the name matters.

| Part | UUID |
|---|---|
| Service | `0000e0ff-3c17-d293-8e48-14fe2e4da212` |
| To the machine | `0000ffe1-0000-1000-8000-00805f9b34fb`, write **without** response |
| From the machine | `0000ffe2-0000-1000-8000-00805f9b34fb` |

Send `580101A41F1400000001B900000001000000BDD1` first. Nothing else works before it.

## Messages

`58 01`, a type, a 2-byte code, a 4-byte length, `01`, data, and a CRC-16/KERMIT. Numbers have the low byte first. The codes and the recipe layout are in the spec.

Weight arrives about ten times a second, code 20501, as a float in grams at offset 10.

## Pairing

| Question | Answer |
|---|---|
| Is pairing required? | No |

## Careful with

`start_loaded_recipe` pours near-boiling water without asking at the machine. Loading a recipe alone only arms it.

## How sure are we?

**Well supported** (two projects, on hardware): connection, frame, weight, recipe, stop.

**Maybe**:

- The two projects start a brew in slightly different ways, and disagree on the ratio byte and on the grind value without grinding.
- Tare, pause and the unit commands were built from the frame rule and not seen in a capture.
- The Original model was not tried.

Nothing here was run on hardware by this project.

## References

- <https://github.com/brAzzi64/xbloom-ble>
- <https://github.com/Janczykkkko/xbloom-ble>
