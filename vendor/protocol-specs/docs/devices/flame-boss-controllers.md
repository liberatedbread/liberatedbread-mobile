# Flame Boss Controllers

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (MQTT on the controller), Bluetooth on some models
> **Manufacturer**: Flame Boss
> **Manufacturer Status**: Active

## Overview

A fan that holds a charcoal grill at a set temperature: Flame Boss 200, 300, 400 and
500, and Big Green Egg's EGG Genius. The controller has a small MQTT broker of its own,
and Flame Boss publishes
[how to use it](https://github.com/flameboss/fb-api-doc). Nothing needs the cloud.

In April 2024 Flame Boss announced that the FB200 would
[lose its cloud and app](https://support.flameboss.com/support/solutions/articles/14000150044-fb200-cloud-and-app-connectivity-to-be-discontinued).
Its support pages tell an FB200 from an FB200v2, and its notes on the broker say only
"200". The first request below shows whether yours has it.

This project has not tried any of this on a controller.

Machine-readable spec: `device-specs/devices/flame-boss-controllers.yaml`. Where this
page and the spec disagree, the spec wins.

!!! warning "It feeds a charcoal fire"
    A higher target makes the grill burn hotter. Stay inside the limits that the
    controller reports in `set_temp_limits`.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Setup AP | `FB-` and the controller's number, controller at `192.168.4.1` |
| Passphrase protection | plaintext |
| Confidence | medium (maker's support pages; not replayed) |

1. Switch the controller to Access Point mode. On a 200, 300 or 500 that is in the Wi-Fi
   menu, under WiFi Mode. On a 400 or EGG Genius, press the reset button for one second.
2. Join the network whose name starts with `FB-`.
3. Open `http://192.168.4.1/`. Fill in **Configure WiFi** at the bottom and submit.
4. Note the ID and the PIN from the settings screen, or from the phone app on models
   with no display.

**Factory reset**: on a 400 or EGG Genius, hold the reset button for five seconds. On a
300, go to Factory Reset in the menu and press Up three times.

## Pairing

The user name is `fb` and the password is the controller's PIN. It travels as readable
text.

## Connecting

A 200, 300 or 500 runs either its web page or its broker. It starts with the web page, so
ask for the broker first:

```bash
curl http://<controller>/switch
# Switched to Flame Boss Protocol
sleep 2
mosquitto_sub -h <controller> -u fb -P <PIN> -k 5 -t 'flameboss/#'
```

If the request fails, try port 1883 all the same: the controller may have switched
already. After a power cut or a Wi-Fi drop it is back on the web page.

The controller drops a client that is silent for about 10 seconds. It accepts only a few
local clients at once.

It announces itself as `_flameboss._tcp`, with the host name `fb-<ID>.local`.

## Messages

| Topic | Direction |
|-------|-----------|
| `flameboss/<ID>/send/data` | From the controller |
| `flameboss/<ID>/recv` | To the controller |

Every message is a JSON object with a `name`. Temperatures are tenths of a degree
Celsius, and -32767 means no probe.

| To send | Meaning |
|---------|---------|
| `{"name":"sync"}` | Report every setting and reading |
| `{"name":"temps"}` | Report the temperatures now |
| `{"name":"set_temp","value":1070}` | Hold 107 °C (225 °F) |
| `{"name":"alarm_ack"}` | Silence whatever is sounding |

```json
{"name":"temps","cook_id":0,"sec":1794000000,"temps":[1072,655,-32767,-32767],"set_temp":1070,"blower":2500}
```

Here the pit is at 107.2 °C, the first meat probe at 65.5 °C, and the fan runs at 25 %.

Older firmware needs no login and writes the same text as hexadecimal digits.

## References

- [Flame Boss API notes](https://github.com/flameboss/fb-api-doc)
- [Home Assistant integration (local)](https://github.com/jsttylr/flameboss-ha)
- [Flame Boss Hub, a replacement for the app](https://github.com/jsttylr/flameboss-hub)
- [OpenBoss](https://github.com/sampscl/open_boss)
