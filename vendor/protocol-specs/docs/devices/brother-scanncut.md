# Brother ScanNCut

> **Status**: Identify-only (untested)
> **Protocol**: None known on the network; files on a USB stick
> **Manufacturer**: Brother Industries, Ltd.
> **Manufacturer Status**: Active

## Overview

A machine that cuts paper, vinyl and cloth. Over Wi-Fi it gets designs only through Brother's
server. Without the server, a file on a USB stick works. This page is about that file.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `none` |
| Confidence | medium (not tried here) |

1. Copy a `.fcm` file to a USB stick.
2. Open it on the machine.

## Pairing

None.

## Protocol Summary

An FCM file has a header with names and a preview, the size of the mat, and a table of pieces. A
piece has paths, and a path has lines and curves. Numbers have the low byte first. Lengths are in
hundredths of a millimetre.

Files that start `#FCM0100` are for cutting. Files that start `#VCM0100` are for cutting around
something already printed. The spec has the layout of every part.

## How sure are we?

- **Good:** the file layout. Two open-source readers agree, and one was tested on over a thousand
  files.
- **Not tried by us:** opening a made file on a machine.
- **Not known:** whether the machine answers on the home network, and how the USB cable works.

See `device-specs/devices/brother-scanncut.yaml` for the full spec.
