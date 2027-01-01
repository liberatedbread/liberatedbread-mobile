# Awair Local API — Element, 2nd Edition, Omni and Surface Mount

> **Status**: Spec Available, untested against hardware
> **Protocol**: Wi-Fi, read-only HTTP/JSON on port 80
> **Integration**: Identify-only until a dedicated discovery/monitoring handler exists
> **Manufacturer**: Awair
> **Manufacturer Status**: Active

## Overview

The covered Awair monitors can serve their current air sample and configuration
on the LAN without an API token. This guide deliberately implements **only**
query-free `GET /air-data/latest` and the documented configuration reads. It has
no settings writes or other controls.

The machine-readable contract is
[`awair-local.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/awair-local.yaml).
It comes from Awair's public documentation and two independent public clients;
no monitor was contacted for this spec. Tests use wholly synthetic responses,
not retained device captures.

!!! warning "Enable consumer models before the cloud is needed"

    Element and 2nd Edition require **prior Local API activation** in the
    consumer app. The app's switch is an account-authorised command to Awair's
    cloud, with no LAN or Bluetooth equivalent in either vendor app. This
    document supplies no offline activation procedure and
    does not establish that a reset or never-activated unit can be enabled
    without the vendor service. Omni and Surface/In-Wall Mount are documented
    as default-enabled, but that does not prove cloud-free first-run onboarding.

## Compatibility and path routing

| Model | Local API precondition | Configuration read |
|---|---|---|
| Element | Enable in the consumer app first | `/settings/config/data` |
| 2nd Edition / R2 | Enable in the consumer app first | `/settings/config/data` |
| Omni 1.3.0 and earlier | Default-enabled | `/settings/config/data` |
| Omni 1.3.1 and later | Default-enabled | `/settings/data` |
| Surface Mount 1.0.1 and later | Default-enabled | `/settings/data` |

For a Surface Mount/backplate, compare the version in
`surface-mount.eth_fw_version`; keep it distinct from `omni.fw_version`.
Awair's article does not explicitly print the configuration path for Surface
Mount before 1.0.1. The spec retains `/settings/config/data` only as a
**hypothesis-level compatibility candidate**, not confirmed coverage.

Compare dotted versions numerically by component. If enterprise firmware is not
yet known, the two read-only candidates are `/settings/data`, then
`/settings/config/data`; accept either only after validating the returned model
and configuration shape. Consumer models get only their established path.

**Excluded:** Awair 1st Edition/v1, Glow and Glow C have no documented Local API
support and are outside this spec. The vendor app's Local API help text lists a
`MINT-` hostname, which suggests Mint support, but its activation and path
selection remain unestablished. Do not route either group by brand name alone.

## Setup, addressing and pairing

Initial network setup uses the official consumer or business app, depending on
the model. For an Omni on a Surface Mount, Awair also documents a wired first
setup: connect a PC directly to the mount's Ethernet port, open its
configuration page at the factory address (`surface_mount_wired_setup` in the
spec), save the IP settings, then set the mode switch to 2
(DHCP) or 3 (static). Awair says the Local API keeps serving there with cloud
and BACnet both disabled. This is untested here, and Awair recommends updating
the firmware online first. No app-free Wi-Fi setup is asserted. Once the Local API precondition is met, a monitoring client needs no account,
pairing, cookie, bearer token or key.

Prefer an address already known to the owner or found beside the intended
monitor in the router's DHCP/hostname list. Awair documents the names
`AWAIR-ELEM-`, `AWAIR-R2-`, `AWAIR-OMNI-` and, for the Surface Mount,
`AWAIR-SM-`, each followed by the last six characters of the MAC, which begins
`70:88:6B`. It describes `.local` addresses for the first three, but actual DNS-SD advertisements and unique TXT matchers
were not established. A hostname, OUI, open port 80 or generic `_http._tcp`
answer is therefore only a **candidate**, never proof of identity.

Validate a candidate with the model-routed configuration GET:

- flat form has a top-level `device_uuid`;
- backplate form has `omni.device_uuid` and may also have a `surface-mount`
  object containing Ethernet/backplate metadata;
- accept exactly the `awair-element_`, `awair-r2_` and `awair-omni_` prefixes;
- treat the suffix as opaque text, not a reusable credential or an integer;
- reject unsupported/malformed identities even if HTTP returns 200.

Do not send credentials during validation, and do not publish real device IDs,
SSIDs, MAC addresses or network addresses in retained notes.

## Read-only requests

For every request, use plain HTTP port 80, no request body or query string, and:

```text
Accept: application/json
```

Omit `Authorization`, cookies and API-key headers. For example, with an
owner-supplied address substituted locally:

```sh
curl -H 'Accept: application/json' 'http://<device-address>/air-data/latest'
curl -H 'Accept: application/json' 'http://<device-address>/settings/config/data'
# Current Omni/Surface route instead:
curl -H 'Accept: application/json' 'http://<device-address>/settings/data'
```

Decode the response as a JSON object regardless of whether its `Content-Type`
is `application/json` or `text/html`; both occur in public client fixtures. This
profile does not negotiate XML.

### Latest air sample

`GET /air-data/latest` returns one flat sample, normally updated about every 10
seconds. `timestamp` is the device clock's UTC ISO-8601 string and `score` is a
unitless 0–100 Awair score. Other keys vary by model:

| Key | Meaning | Unit |
|---|---|---|
| `dew_point`, `temp` | Dew-point and dry-bulb temperature, default scale | °C |
| `humid` | Relative humidity | % |
| `abs_humid` | Absolute humidity | g/m³ |
| `co2`, `co2_est` | Measured and TVOC-estimated carbon dioxide | ppm |
| `voc` | Total volatile organic compounds | ppb |
| `pm25`, `pm10_est` | PM2.5 and estimated PM10 concentration | µg/m³ |
| `lux` | Illuminance, on models that provide it | lx |
| `spl_a` | A-weighted sound pressure, on models that provide it | dBA |
| `co2_est_baseline`, `voc_baseline`, `voc_h2_raw`, `voc_ethanol_raw` | Sensor baselines/signals | unitless |

Missing measurements are unavailable, **not zero**. Preserve numeric values as
reported and do not invent missing fields. The spec uses only the documented
Celsius default. It does not send `temp_unit=f`, `current_time` or other query
parameters: Fahrenheit was still marked as forthcoming, a public local client
rejects it. Awair documents `current_time`, but a comment in `python_awair`
says any query parameter blanks the timestamp; which models and firmware do
that needs hardware evidence.

### Configuration reads

Configuration is read-only here and may include `device_uuid`, `fw_version`,
Wi-Fi/Ethernet addressing, SSID, timezone, display, LED, power and VOC feature
fields. These are not authentication credentials, but they are owner-specific
network data and must be redacted from public examples.

For a nested response, use the `omni` object as monitor identity and
`surface-mount` only as backplate metadata. Do not look for the monitor's UUID
inside `surface-mount`, and do not confuse the two firmware versions.

No display, LED, BACnet or other setting setter is declared.

## Other interfaces, recorded but not implemented

- **Modbus TCP and BACnet:** Awair documents both for an Omni on a Surface Mount
  with the Ethernet backpack. Modbus TCP listens on port 502; the register map
  is not recorded here.
- **Bluetooth setup:** the spec's `protocol_details.ble_provisioning` describes
  the JSON messages the vendor apps exchange during setup. They come from static
  analysis, have not been run, and are not a cloud-free setup method: the
  connection test and account claim need Awair's servers. The Wi-Fi password is
  sent without application-layer encryption.

## Factory reset and rebinding

Reset is not part of reading or activation recovery. The following physical
procedures come from model-specific vendor support pages and were not executed
for this spec:

- **Element:** while powered, hold the rear reset button beside the power cord
  for 15 seconds until the progress display reaches 100%; the monitor then
  returns to setup mode with a blue pulsing indicator.
- **2nd Edition:** hold the equivalent rear button for 15 seconds until the
  front blue LED appears, then re-onboard in the consumer app. Local preferences
  are cleared; the vendor account and cloud-held history are not deleted.
- **Omni:** remove it carefully from the mount and hold rear `RESET` with a pin
  for about 10 seconds until the Awair logo appears and disappears. This resets
  the Omni, not a separately documented backplate erase.

Vendor documentation says these routes clear local settings and disconnect
Wi-Fi while leaving cloud-held history. **Local API enable persistence across
reset, reboot and network changes is unknown.** Element/2nd Edition may need
activation again.

No in-place network rejoin was established. Reset-and-onboard is documented,
but this work does not prove reset is the only possible rejoin route. Do not
reset just to rediscover an address or recover a credential: Local HTTP issues
no client credential to recover.

## Explicit exclusions and evidence boundary

This spec does **not** implement or claim:

- sending BLE `set_mqtt_token`, arbitrary-token installation or device-side token
  acceptance;
- a device-local MQTT listener, broker credentials, topics or redirection;
- offline Local API activation or a tested cloud-free initial provisioning;
- recovery of a device token from an app backup;
- configuration writes, firmware update, local history, cloud APIs or controls.

The evidence is vendor documentation, static analysis of the two vendor apps
(for the Bluetooth and activation facts), plus
[`python_awair`](https://github.com/ahayworth/python_awair/tree/683cb0696cadf343391a4dc695adcf3cb73b9555)
and
[`homebridge-awair-local`](https://github.com/deanlyoung/homebridge-awair-local/tree/5eb20531be9d5355af8f9b1c4ba69e4bb0241b01).
The two clients corroborate token-free GETs and compatibility quirks; they are
not proof of behavior on every model/firmware.

`tests/test_awair_local_spec.py` uses synthetic Element, legacy Omni and
nested backplate fixtures on a loopback HTTP server. It checks version/path
selection, flat/nested identity parsing, JSON under `text/html`, exact supported
models, and that requests carry no authorization material. No external device
or network is contacted.

Open questions include real DNS-SD records, older Surface Mount routing, Mint,
first-run/rejoin alternatives, reset/reboot/cloud-outage persistence, timestamp
behavior, per-model field availability and future firmware changes.

## Model manuals and support

- [Awair Element Local API Feature](https://support.getawair.com/hc/en-us/articles/360049221014-Awair-Element-Local-API-Feature)
- [Awair 2nd Edition Local API Feature](https://support.getawair.com/hc/en-us/articles/360049985053-Awair-2nd-Edition-Local-API-Feature)
- [Awair Omni and In-Wall Mount Local API Feature](https://support.getawair.com/hc/en-us/articles/1500008118961-Awair-Omni-In-Wall-Mount-Local-API-Feature)
- [Setting Up Awair Element](https://support.getawair.com/hc/en-us/articles/360038743514-Setting-Up-Awair-Element)
- [Setting up Awair 2nd Edition](https://support.getawair.com/hc/en-us/articles/360006346893-Setting-up-Awair-2nd-Edition)
- [Awair Omni Quick Start Guide (PDF)](https://manual.awair.is/installation-manual/AWAIR_OMNI_QSG.pdf)
- [Awair Omni Surface Mount Kit Installation Guide](https://manual.awair.is/surface-mount-kit/)
- [Resetting Awair Element](https://support.getawair.com/hc/en-us/articles/1500001549362-Resetting-Awair-Element-to-Factory-Default-Settings)
- [Resetting Awair 2nd Edition](https://support.getawair.com/hc/en-us/articles/360006311874-Resetting-Awair-2nd-Edition)
- [Resetting Awair Omni](https://support.getawair.com/hc/en-us/articles/360052012354-Resetting-Awair-Omni)
- [Awair Legacy Device Support](https://support.getawair.com/hc/en-us/articles/9344877988631-Legacy-Device-Support)
