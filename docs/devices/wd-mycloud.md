# WD My Cloud NAS

> **Status**: Spec Available (untested)
> **Protocol**: WiFi/LAN (HTTP, XML and JSON)
> **Manufacturer**: Western Digital
> **Manufacturer Status**: Active

## Overview

A network disk: My Cloud, Mirror, EX2, EX2 Ultra, EX4, EX2100, EX4100, DL2100,
DL4100, PR2100, PR4100. Its web page uses a local API. With the administrator
password you can read disk health, space and share names. WD's own app needs WD's
cloud for everything. My Cloud Home and ibi are not covered.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, on the NAS web page |
| Method | `device_ui` |
| Confidence | low |

**Reset** (single disk model): hold the button on the back with a pin for 4
seconds while it is on. This clears the administrator password and network
settings. Files stay.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes: the administrator name and password |
| Security mode | `app_layer` |
| Confidence | medium |

The password crosses the LAN over plain HTTP. Use a network you trust.

## Protocol Summary

| System | Login | Then |
|--------|-------|------|
| OS 5 | `POST /nas/v1/auth`, JSON, password in base64 | `PHPSESSID` cookie |
| OS 2 | `POST /cgi-bin/login_mgr.cgi`, `cmd=wd_login` | Cookies and `X-CSRF-Token` |
| OS 3 | `GET /api/2.1/rest/local_login` | Cookies |

| Call on OS 5 | Gives |
|--------------|-------|
| `GET /xml/sysinfo.xml` | Disks, volumes, space |
| `POST /cgi-bin/status_mgr.cgi`, `cmd=resource` | Processor, memory |
| `POST /cgi-bin/system_mgr.cgi`, `cmd=cgi_get_device_info` | Name, serial |
| `POST /web/get_share_name_list.php` | Share names |

The spec also lists the API WD's app uses (`/sdk/v1` and later). It needs a token
from a WD account.

## How sure are we?

**Fairly well supported.** The logins and reads above, each from one community
client with readable code.

**Maybe.**

- `cmd=resource` on OS 5. The same project's notes name a different command.
- Units for sizes and memory.
- Whether OS 3 addresses still work on OS 5.
- Anything that writes to OS 5. No example is known.

## References

- [ha-mycloud](https://github.com/J-shw/ha-mycloud)
- [wdmc](https://github.com/okleinschmidt/wdmc)
- [My Cloud user manual (PDF)](https://documents.westerndigital.com/content/dam/doc-library/en_us/assets/public/wd/product/external-storage/my_cloud/my-cloud/user-manual-my-cloud-personal-storage.pdf)
