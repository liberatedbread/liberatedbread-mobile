# Rainforest Automation EAGLE-200

> **Status**: Spec available, untested against hardware
> **Protocol**: Wi-Fi or Ethernet, HTTP with XML bodies on port 80
> **Manufacturer**: Rainforest Automation
> **Manufacturer Status**: Active

## Overview

The EAGLE-200 joins a utility's Zigbee smart meter and passes its readings to the
home network. The maker documents a local API, so reading it needs no cloud
account. It can also run a small Zigbee network of its own with plugs and
thermostats.

The machine-readable contract is
[`rainforest-eagle-200.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/rainforest-eagle-200.yaml).

This is for the EAGLE-200 (RFA-Z114, RFA-Z114-Z2). The older EAGLE (RFA-Z109) and
the EAGLE 3 use other commands.

## What you need from the label

| On the label | Used as |
|---|---|
| Cloud ID, 6 characters | User name, and part of the host name `eagle-<Cloud ID>.local` |
| Install Code, 16 hex digits | Password, and password of the setup Wi-Fi |

## Reading the meter

```bash
curl -s -u "<cloud-id>:<install-code>" -H 'Content-Type: text/xml' \
  -d '<Command><Name>device_list</Name></Command>' \
  http://eagle-<cloud-id>.local/cgi-bin/post_manager
```

Find the device whose `ModelId` is `electric_meter`. Then ask for all its values:

```xml
<Command><Name>device_query</Name>
  <DeviceDetails><HardwareAddress>0x0000000000000001</HardwareAddress></DeviceDetails>
  <Components><All>Y</All></Components>
</Command>
```

| Variable | Meaning |
|---|---|
| `zigbee:InstantaneousDemand` | Power now, such as `21.499 kW` |
| `zigbee:CurrentSummationDelivered` | Energy used in total |
| `zigbee:Price`, `zigbee:RateLabel` | From the utility, if it sends them |
| `zigbee:Message` | Text from the utility |
| `zigbee:Multiplier`, `zigbee:Divisor` | Often blank. Do not apply them |

Values are text with the unit inside. An empty value means missing, not zero.

## Plugs and thermostats

The gateway accepts a fixed list of models, given in the spec. `device_control`
switches a plug or sets a thermostat, and `device_add` lets a new one join. No
command to remove one is documented.

## Initial setup

| Property | Value |
|---|---|
| Setup required | Yes. The utility must first let the gateway join the meter |
| Method | Ethernet, or Wi-Fi through a setup page |
| Setup Wi-Fi | `eagle-<Cloud ID> (router)`, password is the Install Code |
| Confidence | Medium (the maker's manual) |

Wi-Fi is off when the gateway ships. Hold the switch in hole 1 (far left on the
back) for 5 seconds to open the setup network.

!!! warning "Leave hole 2 alone"

    The switch in hole 2 breaks the link to the meter. The utility then has to set
    it up again.

**Factory reset**: none documented. Hole 1 resets the Wi-Fi only.

**New router**: hold hole 1 again and repeat the Wi-Fi setup.

## Pairing

None. Each request carries HTTP Basic sign-in with the two values from the label.

## How sure are we?

**Well supported.** The address, the sign-in, and all commands come from the
maker's manual. Two open clients use the same reads.

**Maybes.**

- Total energy and price: their exact text was only seen in a simulator.
- `LastContact` is probably Unix time.
- Plug and thermostat control: from the manual alone.
- A JSON form of the API: the maker mentions it, without details.
- A push to a server of your own: mentioned in an older note, not in the manuals.

## References

- [EAGLE-200 Local API Manual](https://rainforestautomation.com/wp-content/uploads/2017/02/EAGLE-200-Local-API-Manual-v1.0.pdf)
- [EAGLE-200 User Manual](https://rainforestautomation.com/wp-content/uploads/2017/10/EAGLE-200-user-manual-1.00.pdf)
- [lrusak/py-eagle-200](https://github.com/lrusak/py-eagle-200)
- [nkaminski/eagle-api-ng](https://github.com/nkaminski/eagle-api-ng)
