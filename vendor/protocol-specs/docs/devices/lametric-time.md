# LaMetric TIME

> **Status**: Spec Available, untested against hardware
> **Protocol**: Wi-Fi, HTTP with JSON on port 8080, HTTPS on port 4343
> **Integration**: Local control with an API key
> **Manufacturer**: LaMetric (Smart Atoms)
> **Manufacturer Status**: Active

## Overview

LaMetric documents a local API for its pixel clock. You can show messages, set
brightness and volume, switch apps, and run the timer and radio. The contract
is in
[`lametric-time.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/lametric-time.yaml).
The LaMetric SKY light panels use the same API but are not covered.

## Get the API key

| Clock | Where |
|---|---|
| 2022 and later (`sa8`) | LaMetric app, Device, Settings, Device API Key. The key stays on the clock and works offline |
| Before 2022 (`LM 37X8`) | developer.lametric.com, User, My Devices. This needs an account |

If you have an older clock, copy the key now and keep it. We know no way to get
it without the website.

Log in with HTTP Basic. The user name is always `dev` and the password is the key.

## Show a message

```bash
curl -u dev:YOUR_KEY -H 'Content-Type: application/json' \
  -d '{"model":{"frames":[{"icon":"i298","text":"Hello"}]}}' \
  http://192.168.1.50:8080/api/v2/device/notifications
```

- `priority`: `info`, `warning` or `critical`. `critical` also shows at night.
- `cycles`: 0 keeps the message until someone dismisses it.
- A frame can also hold a goal bar (`goalData`) or a chart (`chartData`).
- The spec lists all sound names.

## Find it

- All models answer SSDP. Check for device type `urn:schemas-upnp-org:device:LaMetric:1` in the description file.
- Clocks from 2022 on also announce `_lametric-api._tcp` on mDNS. The key `md` is `sa8` for TIME and `sa5` for SKY.

## Factory reset

Switch the clock off. Hold the power button and volume up together until the
recovery menu shows. Go left or right to `RESET` and press the action button.
This erases all settings.

## How sure are we?

- **Well supported:** everything except streaming. It is the vendor's own documentation. We did not run it on a clock.
- **Fuzzy:** picture streaming over UDP 9999. The vendor describes it only for the SKY. The TIME may accept it when its mDNS key `ss` is 1.
- **Not known:** whether making a new key cancels the old one.

## References

- [LaMetric documentation source](https://github.com/lametric/Documentation)
- [User guide](https://lametric.com/user_guide.pdf)
