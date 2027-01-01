# Anova Precision Oven

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi, through Anova's cloud
> **Manufacturer**: Anova Culinary (Electrolux)
> **Manufacturer Status**: Active

## Overview

Countertop steam oven, original (AN900) and 2.0. Anova documents a way for other
programs to control it through its cloud, with an access token the owner makes in the
app. The oven's own controls work without the cloud.

**Safety:** this can start an oven of up to 250 °C from another room. Start it only with
someone there. When a timer ends the oven keeps heating until it is told to stop.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | medium (Anova's documentation, not tried) |

1. Original oven: hold the Wi-Fi button for five seconds. Oven 2.0: tap the Wi-Fi icon,
   then Connect.
2. In the Anova Oven app choose **More > Connect My Oven** and enter the 4-digit code, or
   scan the QR code on the 2.0. The original needs 2.4 GHz Wi-Fi.
3. In the app choose **More > Developer > Personal Access Tokens** and create a token.

The app sets up the original oven over a temporary Wi-Fi network the oven creates, and the
2.0 over Bluetooth. Neither exchange is documented here.

An original oven needs firmware 2.0.11 or later. Versions 1.4.24 and lower used a service
that closed on 2023-08-15; Anova's support article on outdated firmware lists the hours in
which to connect such an oven so that it can update itself.

To change Wi-Fi network, connect the oven again. Factory reset steps were not found.

## Pairing

None for a client. The token is the only key, and it is part of the web address, so keep that address out of logs.

## Protocol Summary

Connect to `wss://devices.anovaculinary.io/?token=<token>&supportedAccessories=APO`. The
cloud sends the list of ovens, then their state. Commands are JSON:

| Command | Purpose |
|---|---|
| `CMD_APO_STOP` | Stop |
| `CMD_APO_START` | Start. The message differs between the original and the 2.0 |
| `CMD_APO_SET_TEMPERATURE_UNIT` | °C or °F on the display |

An `ok` reply comes from the cloud. The oven has the command once its `requestId` shows up
in `processedCommandIds` in the state.

The original oven can also be pointed at a local server through DNS. That is community
work, seen on firmware 2.1.16, and it cuts the oven off from Anova's app. It has not been
shown to work on the 2.0. Firmware before 2.0.11 does not use the redirected name.

Firmware updates are checked at `anovaculinary.io`, a different name, so a redirected oven
may still update itself (untested). Blocking exactly that name stops update offers and
leaves cooking and control alone. Do not block the names under it.

See `device-specs/devices/anova-precision-oven.yaml` for the full spec.
