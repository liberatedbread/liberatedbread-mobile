# Humane Ai Pin with PenumbraOS

> **Status**: Spec Available (untested)
> **Protocol**: LAN HTTP
> **Manufacturer**: Humane

## Overview

Humane closed its cloud in February 2025. The community software PenumbraOS puts a
local web API on the Pin. Without it there is no local control.

## Initial Setup

Install PenumbraOS over USB as the project describes. Then open
`http://penumbra.local:8080/api/health`.

**Factory reset**: not recorded.

## Protocol Summary

Plain JSON over HTTP on port 8080. `/api/device` gives names and versions,
`/api/memories` lists photos and notes, `/api/settings` has the settings.

## How sure are we?

- **Read in the project's open source**: all paths.
- **Unknown**: whether newer versions ask for a login.

## References

- [PenumbraOS center](https://github.com/PenumbraOS/center)
- [PenumbraOS documents](https://github.com/PenumbraOS/docs)
- [PenumbraOS](https://penumbraos.com)

See `device-specs/devices/humane-ai-pin.yaml` for the full spec.
