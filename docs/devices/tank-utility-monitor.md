# Tank Utility / Generac Propane Monitor

> **Status**: Identify-only (untested; needs a server of your own)
> **Protocol**: WiFi (HTTP, sent by the monitor)
> **Manufacturer**: Tank Utility (Generac)
> **Manufacturer Status**: Active; the service closed on 31 July 2025

## Overview

A battery-powered box that reads the dial of a propane tank. It never answers on the home
network: about once a day it wakes up and sends its readings to `in.tankutility.com` as
plain HTTP. Answer that name with the address of a small server of your own, and the
monitor works again with its original firmware.

The facts come from
[Tank Utility Local](https://github.com/bmwtecandy/tank-utility-local-public), an open
receiver whose author runs it with TLMW2 monitors. Other models may differ. This project
has not tried it.

Machine-readable spec: `device-specs/devices/tank-utility-monitor.yaml`. Where this page
and the spec disagree, the spec wins.

!!! warning "Keep reading the dial"
    Readings come once a day at best and can stop without a word. Keep a gas detector
    where the appliances are.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Setup address | `192.168.14.1` |
| Passphrase protection | plaintext |
| Confidence | medium (public source; not replayed) |

1. On your DNS server, answer `in.tankutility.com` with the address of your own server.
2. Block the monitor from the internet, but not from those two.
3. Put the monitor into set-up mode as its instructions say and join its network.
4. Read `http://192.168.14.1/longid` and note the 24 digits. Don't open `/config` or
   `/readingkey`: they can show the Wi-Fi password and a key.
5. Post the settings:

```bash
curl http://192.168.14.1/config -H 'Content-Type: application/json' \
  -d '{"bssid":"","ssid":"<name>","pass":"<password>","ip":"","mask":"","gw":"","dns1":"<DNS server>","dns2":"<DNS server>","phymode":""}'
# ok
```

The network has to be 2.4 GHz WPA2, with a password of 8 to 32 bytes. The first message
can take a day.

## Pairing

None. The monitor doesn't check who answers, and your server can only go by the sender's
address and the 24 digits.

## What your server has to answer

| Request | Body | Answer |
|---------|------|--------|
| `POST /api/debug` | Id, a short text and the monitor's clock | `{"error":"","statusCode":200}` |
| `POST /api/sendreading/<id>` | A list of up to 100 measurements | The long answer in the spec: `-1` leaves a setting alone, and both update fields stay `false` |

Send a correct `Date` header, because the monitor sets its clock from it. Send
`Content-Length` and `Connection: close`. Answer 200 only once the readings are saved:
without it, the monitor sends them again.

```json
[{"time":1794000000,"tank":52.8,"temperature":70.0,"voltage":6.0,"rssi":-61}]
```

`tank` is the level in percent, `temperature` is in degrees Fahrenheit, and `voltage` is
the battery. A `readingkey` field belongs to the monitor: never store it.

## If the electronics are dead

The gauge sensor on its own is still good. Owners connect it to
[an ESP32](https://github.com/bdwilson/esp-propane-sensor).

## References

- [Tank Utility Local](https://github.com/bmwtecandy/tank-utility-local-public)
- [Home Assistant forum: Generac 7005](https://community.home-assistant.io/t/1039437)
