# BlackVue Dashcams

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (HTTP)
> **Manufacturer**: Pittasoft (BlackVue)
> **Manufacturer Status**: Active

## Overview

Dashcams that make their own Wi-Fi network and serve recordings and a live picture over plain
HTTP. No account is needed.

Recordings show where the owner drives. Treat them as private.

Machine-readable spec: `device-specs/devices/blackvue-dashcam.yaml`. Where this page and the
spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Join the camera's Wi-Fi |
| Network name | Contains `BlackVue`. Older ones look like `DR500GW-xxxxxx` |
| Camera address | `10.99.77.1` on its own network |
| Confidence | medium |

1. Press the Wi-Fi button on the camera.
2. Join its network. The name and password are on its label.
3. Open `http://10.99.77.1/accessible`. Status 200 means a newer model. Status 404 means an
   older one.

**Factory reset**: no steps were found.

## Pairing

The Wi-Fi password is the only lock. Older units share one default password, so change it.
One phone can be connected at a time.

## HTTP Endpoints

| Use | Older models | Newer Elite models |
|-----|--------------|--------------------|
| List recordings | `GET /blackvue_vod.cgi` | `GET /vodList` |
| Download | `GET /Record/<file>` | `GET /<file>` |
| Small picture and track | `.thm` and `.gps` beside the file | `POST /vodMetadata` |
| Motion data | `.3gf` beside the file | Not offered |
| Live picture (MJPEG) | `GET /blackvue_live.cgi` | The same |
| Model and firmware | `GET /Config/version.bin` | `GET /deviceInfo` |
| Set the clock | Binary socket | `POST /setTime` |
| Delete | `/blackvue_delete_file.cgi` | `DELETE /vodDelete` |
| **Erase the card** | `/format.cgi` | `GET /sdFormat` |

Add `?direction=R` to the live address for the rear camera, `I` for inside or `O` for an extra
one.

!!! danger
    `/sdFormat` erases the card on a plain GET. Do not open it and do not let a crawler find it.

File names are `YYYYMMDD_HHMMSS_<type><direction>.mp4`, for example `20181029_131513_NF.mp4`:
a normal recording from the front camera. The spec lists every type letter.

## How sure are we?

**Well supported**: the older list and download addresses. The maker's app and a community tool
with real users agree.

**From the app only**: the newer addresses, deletion, the clock and firmware upload.

**Maybe**:

- `s:` in the older list. The app reads it as the size. The community tool always shows 1000000.
- `/blackvue_livedata.cgi`, for live GPS. The current app does not use it.
- Port 9771 for the older binary socket. It comes from one community project.

## References

- [blackvuesync](https://github.com/acolomba/blackvuesync)
- [Maker's manuals](https://manual.blackvue.com/docs/)
- [DR900X-2CH manual](https://fccid.co/api/files/s1/yck_dr900x_2ch_usersmanual_4830307_6d7279c23f.pdf)
