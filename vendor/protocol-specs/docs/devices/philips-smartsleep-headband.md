# Philips SmartSleep Deep Sleep Headband

> **Status**: Identify only (untested)
> **Protocol**: BLE
> **Manufacturer**: Philips
> **Manufacturer Status**: Product ended

## Overview

A headband that reads sleep and plays tones. It talks over a byte stream on one Bluetooth service. Philips uses this service in several products, so it shows the maker and not the model. The data is read by name, like a small web server.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Connect directly |
| Confidence | low |

**Factory reset**: Not found in our sources.

## Pairing

The sources do not show whether the device asks for a bond.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `e50ba3c0-af04-4564-92ad-fef019489de6` | **Philips byte stream** | |
| `e50b0001-af04-4564-92ad-fef019489de6` | Data to the device | write_without_response |
| `e50b0002-af04-4564-92ad-fef019489de6` | Receipts from the device | notify |
| `e50b0003-af04-4564-92ad-fef019489de6` | Data from the device | notify |
| `e50b0004-af04-4564-92ad-fef019489de6` | Receipts to the device | write_without_response |
| `e50b0005-af04-4564-92ad-fef019489de6` | Settings of version 3 | read |
| `e50b0006-af04-4564-92ad-fef019489de6` | Answer to the set-up | notify |
| `e50b0007-af04-4564-92ad-fef019489de6` | Set-up | write_without_response |

Every packet has one header byte: channel, handshake mark and a number from 0 to 63. Each side sends receipts with the number of the last good packet. The spec has the set-up steps.

The messages inside start with `fe ff`, a kind, and a length. They name a product and a port as text and carry JSON.

The full machine-readable spec is `device-specs/devices/philips-smartsleep-headband.yaml`.

## How sure are we?

**Well supported** (read in the app's code, not run on hardware by us):

- The service, the role of each characteristic, the packet form and the message form.

**Not known**:

- Whether the headband uses version 3 or 4 of the stream.
- Whether the device asks for a bond.
- The layout of the sleep records.

## References

- [FCC filings](https://fccid.co/company/2AICS)
