# Radio Thermostat CT30/CT50/CT80

> **Status**: Shutdown — vendor cloud discontinued 2023-05-15
> **Protocol**: WiFi
> **Manufacturer**: Radio Thermostat Company of America
> **Manufacturer Status**: Shutdown

## Overview

Wi-Fi thermostats (and the 3M Filtrete 3M50 rebrand) with a documented local REST API. The vendor cloud is dead, so the local API is the only thing keeping these smart — a textbook rescue.

## Protocol Summary

Plain HTTP JSON on port 80, no auth: `GET/POST /tstat` (tmode/fmode/temp/t_heat/t_cool), `/tstat/program/...`, and `POST /cloud {"enabled":0}` to stop the dead-cloud callbacks. Discovery is Marvell's WM-DISCOVER, which shares SSDP's multicast group and port (239.255.255.250:1900) but not its message format, so a normal SSDP search does not find it.

Wi-Fi comes from a plug-in USNAP module. The Marvell-based one is set up from its own web page: join the `tstat-…` network, open the module's setup page (address in the spec), and confirm with the PIN on the thermostat's display. The RESET button only restarts the thermostat; the CT50 guides document no factory reset.

See `device-specs/devices/radiothermostat-ct50.yaml` for the full machine-readable spec.

## References

- <https://www.openhab.org/addons/bindings/radiothermostat/>
- <https://github.com/mhrivnak/radiotherm>
