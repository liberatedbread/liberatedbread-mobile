# Sena smart cycling helmets

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth LE and Bluetooth Classic
> **Manufacturer**: Sena Technologies
> **Manufacturer Status**: Active

## Overview

Cycling helmets with an intercom and speakers, such as the R1, R2, C1, M1 and X1.

Machine-readable spec: `device-specs/devices/sena-cycling-helmet.yaml`. Where this page and the spec
disagree, the spec wins.

## Identifying it

A headset that is not connected advertises `5052494d-2dab-0341-6972-53454e41424c`, with manufacturer
data under company number 2400. After connecting, the app uses service
`5052494d-2dab-0341-6972-6f6861424c45`.

Services that start with `27aec9b2-658c-4170-` are served by the phone. Do not look for them on the
helmet. The ones with `3382` are for the headset to connect to. The one with `3390` passes headset
details from one phone to another for group pairing.

## Initial Setup

On the R2: hold the centre and plus buttons for 1 second when on, or 5 seconds when off. Choose R2
on the phone. The PIN is 0000 if asked. Pairing mode lasts 3 minutes.

**Factory reset** (R2): hold for 15 seconds, tap twice, tap once. The guide shows which buttons.

## How sure are we?

**Supported by a source**: the services and the outer shape of the messages, from the app. The
button steps, from the R2 guide. Other models differ.

**Maybe**:

- The app is built from the motorcycle one, so which helmets have the service is not known. Motorcycle headsets probably share it.
- What the messages mean was not decoded.
- Service 4dab8e36-… is probably for a Wi-Fi accessory, not a helmet.
