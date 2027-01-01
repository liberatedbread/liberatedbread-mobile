# Rapsodo MLM2PRO

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Rapsodo
> **Manufacturer Status**: Active

## Overview

A golf launch monitor. Battery, versions, signal and warnings can be read without logging in.

Shots need an encrypted session and a token from Rapsodo's web service. The keys that existing
clients carry belong to Rapsodo and are left out on purpose, so this spec alone is not enough
to get shots. Ask Rapsodo for access of your own.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No for battery and status. Shots need a Rapsodo subscription that includes third-party access |
| Method | `ble_direct` |
| Confidence | medium (from two open-source clients, not tried) |

Pair it in the computer's Bluetooth settings, then connect. Third-party access has to be renewed about every 24 hours.

## Pairing

Required, through the operating system. No pairing mode is described.

## Protocol Summary

The name starts with `MLM2-`. `62030e19-e702-4fa7-8d18-c9903af84875` gives hardware version
(2 bytes), firmware version (3 bytes) and battery percent, unencrypted.

The session uses AES-256 with a key the client makes up. The spec gives the order of steps and
the shot layout after decryption: club and ball speed, launch angles, spin axis, spin, carry
and total.

See `device-specs/devices/rapsodo-mlm2pro.yaml` for the full spec.
