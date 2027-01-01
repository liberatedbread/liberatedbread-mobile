# Amazon Echo Dot

> **Status**: Identify-only (untested)
> **Protocol**: WiFi (HTTP in setup mode)
> **Manufacturer**: Amazon
> **Manufacturer Status**: Active

## Overview

An Echo works through Amazon's cloud. **No way to play, speak or set the volume on
your own network is known.**

In setup mode an Echo runs a small local service. It can show the Echo's details
and move it to another Wi-Fi network. This page covers that service and how to
recognise an Echo.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, with an Amazon account |
| Method | `softap_http` |
| Confidence | medium |

Plug in the Echo and wait for an orange light ring. It makes its own Wi-Fi network.
The name contains `Amazon-`, `Echo-` or `DIRECT-dp-`.

**Factory reset**: the steps differ by generation. We have no source for them.

## Protocol Summary

The setup service is Apache Thrift in JSON form, over HTTP POST. The address is
one of these:

- `http://10.201.126.241:8080/OOBE`
- `http://192.168.11.1:8080/OOBE`

```json
[1,"getDeviceDetails",1,0,{}]
```

Other calls list the Wi-Fi networks, join one, forget one and close setup. The
Wi-Fi password is encrypted for the certificate that the Echo sends in its details.
The spec has the field numbers and result codes.

Joining a network does not tie the Echo to an account. That step needs Amazon's
cloud.

## Recognising one

On the home network, the Echo in one capture had a host name that starts `amazon-`
and the mDNS name `linux.local`. Its MAC started `4C:EF:C0`. Amazon uses many
prefixes, and other Amazon devices share them.

## How sure are we?

**Fairly sure.** The setup addresses, calls and field numbers. They are plain in
the Alexa app.

**Maybe.**

- Which generations still have this service.
- The order of the calls. We read it from the app and did not see it on the wire.
- The home network signs. They come from one 2018 capture, probably of a 2nd
  generation Echo Dot.

## References

- [Echo Dot (2nd generation) quick start guide (PDF)](https://d1ergij2b6wmg5.cloudfront.net/Alexa+Devices/Echo_Dot_2nd_Gen_QSG_US.pdf)
