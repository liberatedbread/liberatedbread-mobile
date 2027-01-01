# Zendure SolarFlow

> **Status**: Spec Available (untested)
> **Protocol**: BLE (JSON)
> **Manufacturer**: Zendure
> **Manufacturer Status**: Active

## Overview

SolarFlow hubs send their readings and take their limits as JSON over Bluetooth. Three open clients do this on the Hub 1200 and Hub 2000. Hyper 2000 is experimental, and the 800 Pro has extra properties.

## Connecting

| Part | UUID |
|---|---|
| Service | `0000a002-0000-1000-8000-00805f9b34fb` |
| To the hub | `0000c304-0000-1000-8000-00805f9b34fb` |
| From the hub | `0000c305-0000-1000-8000-00805f9b34fb` |

DJI power stations use the same UUIDs. Look at the name too: it starts with `Zen`.

1. Subscribe and wait for `{"deviceId":…,"method":"BLESPP"}`.
2. Answer `{"messageId":"1009","method":"BLESPP_OK"}`.
3. Send a `read` with `["getAll"]`.
4. Merge each later `report` into what you have. It only holds changes.

`outputPackPower` is **charging** and `packInputPower` is **discharging**, whatever the names suggest.

## Pairing

| Question | Answer |
|---|---|
| Is pairing required? | No |

The hub takes one connection. While you hold it, the vendor cloud gets no live data and the app's energy modes stop.

## Reset

From the manual, not tried here: hold the IoT button for 10 seconds to reset the hub and its batteries. Three seconds only resets the connection, so that the hub can be added again.

## Writing it

Output limit, input limit, charge levels and bypass are marked advanced. Keep the output limit within the inverter's rating.

## How sure are we?

**Well supported** (three open clients, and the app has the same service): connection, messages, main readings.

**Maybe**:

- Newer models may want a token first. The app sends one from the vendor cloud together with the Wi-Fi details.
- The name prefix `Zen` comes from the app and one client; another client uses `ZenHA`.
- Limits differ by model.

Nothing here was run on hardware by this project.

## References

- <https://github.com/danez/esphome-zendure-bridge>
- <https://github.com/krumpholz/esphome-solarflow-ble>
- <https://github.com/epicRE/zendure_ble>
