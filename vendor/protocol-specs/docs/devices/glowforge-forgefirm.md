# Glowforge with ForgeFIRM

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (HTTPS on port 443, Grbl on TCP port 23)
> **Manufacturer**: Glowforge
> **Manufacturer Status**: Active

## Overview

A CO2 laser cutter. As sold, it works only through Glowforge's cloud. **ForgeFIRM** is free
community firmware that adds local control to the Basic, Plus and Pro. This page is for a
machine with ForgeFIRM.

Machine-readable spec: `device-specs/devices/glowforge-forgefirm.yaml`. Where this page and the spec
disagree, the spec wins.

!!! danger "Laser"

    ForgeFIRM's own manual says that it could seriously maim or kill. Never run a job unless
    someone stands at the machine. Each job waits for a press of the button on the machine.
    Do not try to get around that.

## Hardware

| Machine | ForgeFIRM |
|---------|-----------|
| Basic, Plus, Pro | Yes, beta |
| Aura, Spark | No |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | Install ForgeFIRM over a cable, then use its web panel |
| Confidence | medium |

After installing, open `https://<address>/`, accept the warnings, press the button on the
machine and make an account. Make a token on the System page for each client.

**Factory reset**: choose **Factory restore** on the System page. It puts Glowforge's own
firmware back, and local control is gone.

**Rebinding to a new network**: we did not find the steps for ForgeFIRM. The factory recovery
mode can set Wi-Fi: hold the button while switching on.

## Pairing

There is no pairing. Reading is open until the owner turns that off. Moves and jobs need a
token, sent over HTTPS only.

## Protocol

| Request | Use |
|---------|-----|
| `GET /status` | State, position, temperatures, fans, switches |
| `GET /events` | Events as they happen |
| `GET /cam/stream?cam=lid` | Camera |
| `POST /job` | Run G-code |
| `POST /job/abort` | Stop it |
| `POST /motion/jog` | Short move with the laser off |

TCP port 23 takes ordinary Grbl 1.1 from programs such as LightBurn. It has no login, and a
new client pushes the old one out.

The spec also describes how a stock machine talks to Glowforge's cloud and what its job files
look like.

## How sure are we?

**Well supported**: ForgeFIRM is open, and we read its source and its manual.

**Maybe**:

- It is a beta, so paths and fields can change.
- The description of Glowforge's own cloud comes from the same community, not from
  Glowforge.

We have not tried a machine.

## References

- [ForgeFIRM documentation](https://docs.forgefirm.org/)
- [forgectrl source](https://github.com/openglow-org/forgectrl)
