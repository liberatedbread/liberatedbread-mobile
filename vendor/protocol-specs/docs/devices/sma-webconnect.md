# SMA Inverter (WebConnect)

> **Status**: Spec available, untested against hardware
> **Protocol**: Wi-Fi or Ethernet, JSON over HTTPS under `/dyn/`. Modbus TCP when turned on
> **Manufacturer**: SMA Solar Technology
> **Manufacturer Status**: Active

## Overview

Many SMA inverters show a web page on the home network. The page gets its numbers
from JSON requests, and a client can send the same ones with the owner's password.

The machine-readable contract is
[`sma-webconnect.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/sma-webconnect.yaml).

**Does mine fit?** Open the inverter's address in a browser. If a login page with
User and Installer appears, it should. The Sunny Boy 3.0 to 6.0 (1AV-41) is the
example in SMA's manual. ennexOS products such as the Sunny Tripower X, the Sunny
Home Manager and a separate Energy Meter do not fit.

## Reading values

1. Log in: `POST /dyn/login.json` with `{"right":"usr","pass":"<password>"}`.
   Use `istl` for the Installer. The reply has `result.sid`.
2. Read: `POST /dyn/getValues.json?sid=<sid>` with
   `{"destDev":[],"keys":["6100_40263F00","6400_00260100"]}`.
3. Log out: `POST /dyn/logout.json?sid=<sid>` with `{}`. The inverter allows few
   sessions, so do not skip this.

```json
{"result": {"<device-id>": {"6100_40263F00": {"1": [{"val": 4321}]}}}}
```

| Key | Meaning | Conversion |
|---|---|---|
| `6100_40263F00` | Power | W |
| `6400_00262200` | Energy today | Wh |
| `6400_00260100` | Energy in total | divide by 1000 for kWh |
| `6180_08214800` | Status | a tag: 307 OK, 303 off, 35 fault, 455 warning |
| `6102_40633E00` | Temperature | divide by 10 for °C |
| `6100_00295A00` | Battery charge | % |

The spec lists 118 keys. `null` for a power value means 0, because the sun is down.

`POST /dyn/getDashValues.json` with `{"destDev":[],"keys":[]}` gives a few values
without a password.

## Changing settings

`/dyn/setParamValues.json` starts and stops the inverter and sets power limits.
These are marked advanced: they cut production, and grid limits may be required by
the grid operator. Read the old value first.

## Modbus

Off when the inverter ships. Once an installer turns it on, TCP port 502 answers
with SMA's own registers at unit 3 and SunSpec at unit 126.

## Initial setup

| Property | Value |
|---|---|
| Setup required | Yes, normally by the installer |
| Setup Wi-Fi | `SMA` and the serial number |
| Setup password | `SMA12345` at first. After setup, or ten hours of feeding in, the WPA2-PSK on the label |
| Setup address | In the spec under `softap.gateway_ip`, or `SMA<serial>.local` |
| Confidence | Medium (SMA's manual, 2018) |

Tapping the lid twice turns on WPS for about two minutes.

**Forgotten password**: SMA gives out a PUK for the serial number. Type it in place
of the password.

**Factory reset**: not recorded.

**New router**: join the inverter's own Wi-Fi and choose the new network.

## Pairing

None. The client logs in with the User or Installer password.

## How sure are we?

**Well supported.** The login, the paths, the keys and their factors. They come
from the client that Home Assistant uses.

**Maybes.**

- Which models have this page.
- The certificate is probably self-signed.
- Log numbers and their units. One number has two names in the source.
- Writing settings: the client can do it, but which password it needs is not known.
- Modbus storage controls: probably missing on newer inverters.

## References

- [kellerza/pysma](https://github.com/kellerza/pysma)
- [Home Assistant: SMA Solar](https://www.home-assistant.io/integrations/sma/)
- [Operating manual (mirror)](https://www.solarrun.com.au/wp-content/uploads/2022/09/SMA-5kw-1P-SB5.0-1AV-41-Manual.pdf)
