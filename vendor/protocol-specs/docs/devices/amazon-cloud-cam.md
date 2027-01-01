# Amazon Cloud Cam

> **Status**: Spec Available
> **Protocol**: BLE (setup only)
> **Manufacturer**: Amazon
> **Model**: PB04JL
> **Manufacturer Status**: Service ended 2022-12-02

!!! danger "Amazon says to stop using this camera"
    [CVE-2025-6031](https://aws.amazon.com/security/security-bulletins/AWS-2025-013/):
    with its servers gone, the camera can be put on a network someone else
    controls, and it will not be fixed. If you keep one for research, give it a
    network of its own with no internet and nothing else on it.

## Overview

The camera only ever streamed to Amazon. **There is no way to get video from it
today.** What still works is its Bluetooth setup link: it can be recognised, asked
whether it is registered, and given Wi-Fi details.

The facts come from [cloudcam-rescue](https://github.com/dvdcastro/cloudcam-rescue),
whose author read them from a real camera, and from the vendor app. This project has
not tried them.

Machine-readable spec: `device-specs/devices/amazon-cloud-cam.yaml`. Where this page
and the spec disagree, the spec wins.

## Finding it

The name starts `Pecan-` and it advertises service
`31d84500-42e1-11e5-882e-0002a5d5c51b`. It does so for 10 to 30 minutes after it
starts, then goes quiet. Seeing it does not mean it is in setup mode.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, for Wi-Fi |
| Method | `ble_provisioning` |
| Passphrase protection | device_encrypted |
| Confidence | low (not replayed; registration needs dead servers) |

1. Restart the camera and connect within a few minutes.
2. Swap P-256 public keys, as JSON. The session key is the first 16 bytes of
   SHA-256 of the shared secret.
3. Send the Wi-Fi name and password as JSON, encrypted with AES-128-GCM and a
   16-byte nonce.

## What a rescue still needs

Someone has to record what the camera asks its servers for. cloudcam-rescue has an
MQTT broker and a video receiver ready to test against that. Both rest on an
assumption: nobody has seen a camera use MQTT or Kinesis Video Streams. What was seen
is one camera retrying a TLS connection to `dp-gw-na.amazon.com` about every 5 seconds.

## References

- [cloudcam-rescue](https://github.com/dvdcastro/cloudcam-rescue)
- [AWS-2025-013](https://aws.amazon.com/security/security-bulletins/AWS-2025-013/)
