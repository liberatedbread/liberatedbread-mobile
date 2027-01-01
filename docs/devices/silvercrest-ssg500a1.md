# Silvercrest SSG 500 A1

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth LE
> **Manufacturer**: Silvercrest (Lidl)
> **Manufacturer Status**: Unsupported

## Overview

A fitness watch sold by Lidl.

Machine-readable spec: `device-specs/devices/silvercrest-ssg500a1.yaml`. Where this page and the spec
disagree, the spec wins.

## Identifying it

Name `SSG500A1`. After connecting, check for service `c3e6fea0-e966-1000-8000-be99c223df6a`. It was not in the
recorded advertisement.

## Initial Setup

Connect and bond. The watch asks for LE Secure Connections.

## How sure are we?

The message frame and its checksum fit 180 of 197 recorded messages. The rest are long answers with a
checksum of 00.

**Supported by a source**: the name, the services, the bonding, and that the app writes to `c3e6fea1-…` and listens on
`c3e6fea2-…`. All are from one recorded session.

**Maybe**:

- The time, battery and history messages are guesses from the same recording.
- After the session starts, all bytes are XORed with one value. How that value is agreed is not known, so a
  client cannot send commands yet.
- Whether the watch works without bonding was not tried.
