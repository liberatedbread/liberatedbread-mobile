# Hive Heating Receivers and Sensors

> **Status**: Identify-only (untested)
> **Protocol**: Zigbee
> **Manufacturer**: Hive

## Overview

Hive heating receivers, sensors, plugs and bulbs. They use Zigbee, so your own
Zigbee coordinator can replace the Hive hub.

## Initial Setup

Take the batteries out of the wall thermostat and turn the receiver off and on.
Hold the Central Heating button until the light is white or pink. Hold it again
until it flashes amber. Heating control stops until the receiver has joined.

**Factory reset**: the steps above also remove the old Zigbee network, as far as
we know.

## Protocol Summary

The receivers use the standard Zigbee thermostat cluster. Heating is endpoint 5.
Hot water is endpoint 6 on the SLR2 kinds. A boost needs mode, target, hold and
hold time in one message.

## How sure are we?

- **From Zigbee2MQTT, which people use with real devices**: all of the above.
- **Nothing found**: a local way through the Hive hub.
- **Unknown**: the Zigbee maker name.

## References

- [Zigbee2MQTT: Hive SLR2](https://www.zigbee2mqtt.io/devices/SLR2.html)
- [Zigbee2MQTT: Hive SLT3](https://www.zigbee2mqtt.io/devices/SLT3.html)
- [Hive Home Local](https://github.com/gashwell/Hive-Home-Local)

See `device-specs/devices/hive-home.yaml` for the full spec.
