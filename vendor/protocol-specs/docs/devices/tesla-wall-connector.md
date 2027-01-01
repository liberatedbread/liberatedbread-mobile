# Tesla Wall Connector Gen 3

> **Status**: Spec available, untested against hardware
> **Protocol**: Wi-Fi, read-only HTTP/JSON on port 80. RS485 (Modbus RTU) for an energy meter
> **Manufacturer**: Tesla
> **Manufacturer Status**: Active

## Overview

The Gen 3 Wall Connector is a car charger with Wi-Fi. It answers four read
requests on the home network without a sign-in. Nothing is known that starts,
stops or limits a charge over Wi-Fi.

The machine-readable contract is
[`tesla-wall-connector.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/tesla-wall-connector.yaml).
Gen 2 has no network connection, and the Universal Wall Connector was not studied.

## Finding it

Look in the router's list for a host named `TeslaWallConnector_` and six hex
digits. Then check it:

```bash
curl -s http://192.168.1.50/api/1/version
```

## Reading it

| Path | What it gives |
|---|---|
| `/api/1/vitals` | State, session, voltages, currents, temperatures |
| `/api/1/lifetime` | Counters and total energy |
| `/api/1/version` | Firmware, part number, serial number |
| `/api/1/wifi_status` | Network name, signal, address |

Three things trip up a client:

- The JSON can contain the bare word `nan`, and its last `}` can be missing.
  Repair both before parsing.
- The reply can take several seconds to begin. Allow 15 seconds.
- There is no power field. With three phases, add up volts times amps for each
  phase. With one phase or split phase, use `grid_v` times `vehicle_current_a`.

`evse_state` says what the charger is doing:

| Value | Meaning | Value | Meaning |
|---|---|---|---|
| 0 | Booting | 7 | Error |
| 1 | Not connected | 8 | Charging finished |
| 2 | Connected | 9 | Waiting for the car |
| 4 | Ready | 10 | Charging (reduced) |
| 6 | Negotiating | 11 | Charging |

3 and 5 are not known.

## The meter input on RS485

The charger can ask a Neurio (Generac) energy meter how much current the house
uses, and lower its own. People have put a small computer in the meter's place
to steer the charger. The spec lists the registers under
`protocol_details.rs485_meter_input`.

!!! danger "Mains wiring"

    The RS485 terminals are inside the charger. Connecting to them is work for an
    electrician. Do not rely on an imitated meter to protect a fuse.

## Initial setup

| Property | Value |
|---|---|
| Setup required | Yes |
| Method | Setup page on the charger's own Wi-Fi, or the Tesla One app |
| Setup address | In the spec, under `softap.gateway_ip` |
| Setup Wi-Fi password | On the quick-start guide and the label |
| Home Wi-Fi | 2.4 GHz with WPA2 |
| Confidence | Medium (Tesla's manuals) |

Hold the button on the charging handle for 5 seconds to open the setup network.
It stays open for 15 minutes. The October 2026 manual uses Tesla One, which
needs an installer account.

**Factory reset**: none found in the manuals.

**New router**: open the setup network again and choose the new Wi-Fi.

## Pairing

None. Anyone on the network can read the charger.

## How sure are we?

**Well supported.** The four paths, the field names and the lack of a sign-in:
three open clients agree. The setup steps come from Tesla's manuals.

**Maybes.**

- Whether the newest firmware still answers these requests.
- The names of the `evse_state` values. They are Home Assistant's.
- The units of `wifi_signal_strength` and `wifi_snr`.
- The RS485 input. Two projects agree on the registers, but both learned them
  from the same source. They disagree about firmware 26.2 and later: one says
  limits are ignored during a charge, the other that the charger backs off when
  the reported current is about 1.1 to 1.2 A over its limit.

## References

- [einarhauks/tesla-wall-connector](https://github.com/einarhauks/tesla-wall-connector)
- [Home Assistant integration](https://www.home-assistant.io/integrations/tesla_wall_connector/)
- [Klangen82/tesla-wall-connector-control](https://github.com/Klangen82/tesla-wall-connector-control)
- [Gen 3 manual (2026)](https://energylibrary.tesla.com/docs/Public/Charging/WallConnector/Gen3/Install/1PNA/g3_wc_install_1pna.pdf)
