# Gigaset Elements Base and Cameras

> **Status**: Identify-only (untested)
> **Protocol**: HTTPS to a server, BLE setup (camera)
> **Manufacturer**: Gigaset

## Overview

An alarm system with a base station, DECT sensors and cameras. An open project can
take the place of the maker's server.

## Initial Setup

For the base, run the project's server at home and point
`api-bs.gigaset-elements.de` to it. **Save the rule files of your base first.** The
base deletes every rule that the server does not list.

**Factory reset**: not recorded. A reset also loses the rules.

## Protocol Summary

The base opens HTTPS connections to one name on port 443 and accepts any
certificate. It waits for events at `/api/v1/bs/events` and posts sensor messages
to `/api/v1/endnode/<type>/<id>/sink/<kind>`.

The Evo camera shows `Gigaset-C-` and its address during setup.

## How sure are we?

- **Tested by another developer on a real base**: the server requests.
- **Read in the app's code**: the camera setup and the Fusion paths.
- **Unknown**: whether the maker's server still runs, and the DECT messages.

## References

- [Gigaset Elements page](https://www.gigaset-elements.com/at.html)
- [Gigaset base source code](https://gitea.osmocom.org/dect/gigaset_elements_bl26_opensource)
- [Gigaset elements camera](https://github.com/AidenShaw2020/gigaset_elements_camera)

See `device-specs/devices/gigaset-elements.yaml` for the full spec.
