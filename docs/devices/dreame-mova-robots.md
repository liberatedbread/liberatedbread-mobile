# Dreame and MOVA robots

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: Dreame
> **Manufacturer Status**: Active

## Overview

This page helps to recognise a Dreame or MOVA device that waits for setup. We do not know its setup messages. If you want local control of a vacuum, look at Valetudo.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE and Wi-Fi |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | Yes |
| Method | `cloud_account` |
| Passphrase protection | unknown |
| Confidence | low |

The app names a setup address, the fixed address in the spec, probably the device during setup. The kind of message is not known.

1. Put the device in Wi-Fi setup mode. Its manual says how.
2. Use the vendor app.

**Factory reset**: No reset steps were found.

**New phone or network**: Not checked. We expect that new Wi-Fi details can be given without a reset.

## Pairing

The device belongs to an account.

## Protocol Summary

Setup networks start with: `dreame-vacuum-`, `dreame-hold-`, `mova-vacuum-`, `mova-hold-`, `dreame_hold_`,
`trouver-vacuum-`, `trouver-hold-`, `trouver_hold_`.

See `device-specs/devices/dreame-mova-robots.yaml` for every field.

## How sure are we?

Well supported:

- The network names are in the app.

Maybes:

- The setup address (gateway_ip in the spec) and the Bluetooth service fe98.
- Everything about the setup message.

Still unknown:

- The setup messages.
- The use of fe98.

## References

- [Hypfer/Valetudo](https://github.com/Hypfer/Valetudo)
- [Tasshack/dreame-vacuum](https://github.com/Tasshack/dreame-vacuum)
