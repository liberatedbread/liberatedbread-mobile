# IQAir AirVisual Pro

> **Status**: Identify-only (untested; the spec format can't describe a file share yet)
> **Protocol**: WiFi (Windows file share, SMB)
> **Manufacturer**: IQAir
> **Manufacturer Status**: Active

## Overview

An indoor monitor with a screen for PM2.5, CO2, temperature and humidity. It was first sold
as the AirVisual Node. It keeps its readings in files and shares them on the home network.
No account is needed to read them.

Machine-readable spec: `device-specs/devices/iqair-airvisual-pro.yaml`. Where this page and
the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, WiFi |
| Method | Probably on the monitor's own screen |
| Confidence | low |

We have no record of the steps. The share's password is on the monitor's screen.

**Factory reset**: not recorded.

**Rebinding to a new network**: probably in the monitor's own settings.

## Pairing

None, apart from the share's user name `airvisual` and the password on the screen. Don't put
that password on a command line, where other users of the computer can see it.

## Reading the files

| File on the share `airvisual` | Content |
|-------------------------------|---------|
| `/latest_config_measurements.json` | The latest values |
| `*_AirVisual_values.txt` | History. Sort the names backwards; the first file that isn't empty is the newest |

The values are in `measurements`, which is an object or a list with one object.

| Field | Meaning |
|-------|---------|
| `pm25_ugm3`, `pm10_ugm3` | PM2.5 and PM10, µg/m³ |
| `pm01_ugm3` | PM1 or PM0.1, µg/m³. See below |
| `pm25_AQIUS`, `pm25_AQICN` | Air quality index, US and Chinese scale |
| `co2_ppm` | CO2, ppm |
| `temperature_C`, `temperature_F` | Temperature |
| `humidity_RH` | Humidity, % |
| `voc_ppb` | VOC, ppb. `-1` in every sample |

Numbers come as text. `-1` and `-202` mean that there is no value.

The file also holds serial numbers, network addresses and the owner's settings. Don't share
it whole.

## How sure are we?

**Well supported**, from two open clients and sample files: the share, the user name, the
file names and the fields.

**Maybe**:

- `pm01_ugm3` is PM0.1 in one client. It is probably PM1, which monitors like this measure.
- The SMB version and port are not recorded. Try 445 and 139. An old version may be refused
  by a modern computer.
- We don't know whether the files keep updating without internet.
- The app holds two Bluetooth identifiers. It uses them to set up air purifiers, so this
  monitor probably does not have them.

## References

- [AirVisual Pro in Home Assistant](https://www.home-assistant.io/integrations/airvisual_pro/)
- [pyairvisual](https://github.com/bachya/pyairvisual)
- [User manual on ManualsLib](https://www.manualslib.com/manual/2097563/Iqair-Airvisual-Pro.html)
