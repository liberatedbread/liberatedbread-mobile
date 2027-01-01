# PicoBrew PicoStill direct telemetry

> **Status**: Spec Available, untested
> **Protocol**: Wi-Fi, read-only HTTP
> **Integration**: Identify-only until a bespoke monitoring consumer exists
> **Manufacturer**: PicoBrew Inc.
> **Manufacturer Status**: Shutdown / receivership

## Overview

The PicoStill exposes a direct plain-HTTP telemetry route on its own LAN
address. This guide covers **only read-only `GET /data`**. It does not cover
heating, pumping, distillation control, recipe execution, firmware operations,
or emergency stop.

The replacement-server analysis comes from
[`chiefwigms/picobrew_pico`](https://github.com/chiefwigms/picobrew_pico/tree/36acae3003845b72568ef5f7d6cf168acb6f9b69).
No appliance was contacted for this spec, and no firmware-version compatibility
claim is made. The machine-readable version is
[`picobrew-picostill.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/picobrew-picostill.yaml).

!!! danger "Heat, pressure, and no network emergency stop"

    Telemetry cannot show that a fault is safe or prove that a heater or pump
    stopped. `picoChangeState`, closing a session log, and receiving any HTTP
    response are not emergency-stop mechanisms. Keep physical power isolation
    and the appliance's own safety controls available and use them for a fault.

## Setup, discovery, and rebinding

No client onboarding is needed for the recovered direct poller. Obtain the
PicoStill's address from the router or its trusted replacement-server
registration and request:

```text
GET http://<still-address>/data
```

The poller sends no HTTP credential or pairing token, so the trusted LAN is the
only gate shown by the source. There is no documented mDNS/SSDP discovery
protocol. Do not scan or actuate other PicoBrew models to find a still.

### Joining Wi-Fi

These routes come from the vendor's manual and troubleshooting guide. Neither
has been run for this project.

**Without a Pico or Z:**

1. Turn on the still and wait for the LEDs to stop blinking. Solid green and
   yellow means it is waiting for Wi-Fi details. Solid green alone means it
   already has them, so skip to step 4.
2. Join the access point `PicoStill_` plus 12 characters, password `12345678`.
3. Open `http://192.168.4.1`, enter the home network and password, and submit.
   Within a couple of minutes, solid green means accepted. Red then yellow
   blinks mean the join failed; press the power button and start again.
4. Join the access point again, reopen the page and note the LAN address shown.
5. Press **Connect** and return your own device to the home network.

The password travels as a plain form field over HTTP. The factory-reset box is
on the same page, so submit only the Wi-Fi form.

**From a Pico or Z** that is already on the network: wait for solid green and
yellow on the still, then choose **Utilities**, **PicoStill** and follow the
prompts.

| LEDs | Meaning |
|---|---|
| All three blinking | Booting |
| Green and yellow solid | Waiting for Wi-Fi details |
| Green solid | Joined, waiting for a Pico or Z |
| Green blinking | Ready |
| Yellow blinking | Updating firmware |
| One red blink, then one yellow | Network name not found |
| One red blink, then two yellow | Wrong Wi-Fi credentials |
| One red blink, then three yellow | Connection timed out |
| One red blink, then four yellow | No internet; effect on `/data` unknown |

### Factory reset and changing networks

A reset deletes the Wi-Fi credentials and cancels any ongoing session. Do not
reset an appliance merely to obtain telemetry or end a session. From page 69 of
the manual, not tested here:

1. Unplug the still.
2. Hold the Power button and plug the still back in.
3. All LEDs flash once and go off for about 4 seconds. Then green and yellow
   turn on and stay on.
4. Release the button.

For a still that cannot join, the vendor's advice is to reset it and set it up
again. Whether it accepts new Wi-Fi details without a reset is untested.
Changing a replacement server's DNS or registration does not prove a Wi-Fi
rejoin. Original server authorization is not established.

## Nine-field response

Parse the response as text independently of the HTTP `Content-Type` header; the
actual MIME type is unestablished. The response is one `#...#` record with
exactly nine comma-separated fields:

```text
#t1,t2,t3,t4,pres,ok,d1,d2,errmsg#
```

| Index | Field | Unit | Meaning |
|---:|---|---|---|
| 0 | `t1` | °F | Coil inlet: vapor at the top of the condenser column |
| 1 | `t2` | °F | Coil outlet: distillate leaving the coil |
| 2 | `t3` | °F | Pot: temperature of the wash |
| 3 | `t4` | °F | Ambient |
| 4 | `pres` | psi, absolute | Internal pressure: about 14.5 at rest, normally 4 or less when running |
| 5 | `ok` | | Opaque status string, not a proven boolean |
| 6 | `d1` | | Unassigned raw string |
| 7 | `d2` | | Unassigned raw string |
| 8 | `errmsg` | | Opaque message string; may be empty |

**The units are reported, not measured here.** The still's own data page reads
`/data` and prints the values as °F and psi without converting them. Precision, ranges
and sentinel values are unknown, so keep the values as strings and do not create
unit-bearing entities yet.

The manual says the vacuum pump stops when T2 rises above 95 °F and restarts
below 90 °F. That is the appliance's own behaviour. Do not rely on it, or on a
`t2` reading, for safety.

Parser procedure:

1. Strip surrounding HTTP whitespace and require both outer `#` delimiters.
   Requiring the trailing one is this spec's choice; the community poller
   checks only the leading `#`.
2. Remove exactly those two characters and split the interior on commas.
3. Require exactly nine fields. Missing or additional fields are invalid.
4. Preserve every value as a string, including leading zeros and an empty
   `errmsg`. Do not round, coerce, or make a safety decision from it.
5. No escaping for a comma inside `errmsg` is documented. Such a record has
   more than nine fields and must be rejected rather than silently repaired.

An invented example that demonstrates string preservation, not real telemetry:

```text
#01.20,02.30,03.40,04.50,05.60,1,07.80,08.90,OK#
```

## Appliance-to-replacement-server role

Community replacement servers implement additional PicoStill and PicoBrew
routes, but those routes run **on the trusted replacement server**, and the
appliance calls them. They are not routes on the PicoStill and are not direct
appliance-local control:

| Case-sensitive route | Actual role |
|---|---|
| `/API/PicoStill/getFirmwareAddress` | Appliance asks the replacement server for a firmware address, sending `uid` and `version`. The reply is `#<firmware URL>#`, or `#-1#` for no update. The server also learns the still's LAN address from this request |
| `/firmware/picostill/<file>` | Appliance downloads a file from the replacement server; deliberately not invoked here |
| `/API/pico/picoChangeState` | Pico S/C/Pro route on the replacement server; current handler only returns blank CRLF and performs no action |

!!! warning "Do not probe other paths on the still"

    The still also answers unauthenticated GET routes that start and stop a
    program, switch the fan and erase its settings. They are deliberately left
    out of the spec. A stray GET may start a program or erase the Wi-Fi
    settings.

Do not bind the replacement-server paths to the still's IP. Do not add firmware, heater, pump,
recipe, or session start/stop commands to this read-only spec. Ending a
Pico/Zymatic session or closing a ZSeries session finalizes a server log, not
proof of a safe hardware stop.

A local recovery setup normally maps `picobrew.com` and, where needed,
`www.picobrew.com` to the trusted server. Scope that DNS override to the
appliance/LAN and do not expose the replacement server's unauthenticated
admin/restart/shutdown routes. UIDs, registration tokens, and recipe IDs are
identifiers, not proof of cryptographic authentication.

## Verification and unknowns

`tests/test_picobrew_picostill_spec.py` checks the delimiter parser against
valid, malformed, and string-preservation cases, verifies route direction and
case sensitivity, and asserts that no command, firmware, actuation, or
unit-bearing entity binding exists. No hardware calls are made.

Open questions include value precision and ranges, `ok`/`errmsg` vocabulary,
`d1`/`d2`, comma escaping, discovery, and actual fault behavior. Firmware
images 0.0.30 to 0.0.35 are preserved, but which versions shipped is unknown.

## References

- [Community replacement server](https://github.com/chiefwigms/picobrew_pico)
- [Direct still poller](https://github.com/chiefwigms/picobrew_pico/blob/36acae3003845b72568ef5f7d6cf168acb6f9b69/app/main/still_polling.py)
- [PicoStill replacement-server routes](https://github.com/chiefwigms/picobrew_pico/blob/36acae3003845b72568ef5f7d6cf168acb6f9b69/app/main/routes_picostill_api.py)
