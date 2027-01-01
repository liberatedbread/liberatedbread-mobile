# Fujifilm X and GFX cameras

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Fujifilm
> **Manufacturer Status**: Active

## Overview

Fujifilm cameras accept a remote shutter and your location over Bluetooth. An open client does this with about twenty models.

The spec also lists the other characteristics that the vendor app names, such as camera Wi-Fi name and state. For most of them we do not know the values.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE and Wi-Fi |
| Advertised service | `117c4142-edd4-4c77-8696-dd18eebb770a`, `af854c2e-b214-458e-97e2-912c4ecf2cb8`, `a9d2b304-e8d6-4902-8336-352b772d7597`, `123d8f06-62a1-4935-9322-833c531ee225` |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | medium |

The open client does these steps. Keep the key of an older camera: you need it each time.

1. On the camera, open Bluetooth settings and choose pairing registration.
2. Older cameras: read the 4-byte key from the scan data, after 02. Write it to the pairing key characteristic.
3. Newer cameras: pair at Bluetooth level. Then read the 4-byte status, and write back its first 3 bytes followed by 20 (hex).
4. Write a name for your device to the device name characteristic. Expect: The camera shows the name.
5. Turn on the state notifications.

**Factory reset**: No reset steps were found.

**New phone or network**: Nothing ties the device to one phone as far as we know.

## Pairing

Older cameras use a 4-byte key at app level. Newer cameras use a normal Bluetooth bond.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Pairing (older cameras) `91f1de68-dff6-466e-8b65-ff13b0f16fb8` | `aba356eb-9633-4e60-b73f-f52516dbd671` | write | Pairing key |
| Pairing (older cameras) `91f1de68-dff6-466e-8b65-ff13b0f16fb8` | `85b9163e-62d1-49ff-a6f5-054b4630d4a1` | write | Device name |
| Pairing (older cameras) `91f1de68-dff6-466e-8b65-ff13b0f16fb8` | `a80be3f8-8bcb-4add-a725-170b7a53adc9` | write | Phone is ready to receive |
| Pairing (older cameras) `91f1de68-dff6-466e-8b65-ff13b0f16fb8` | `763514e8-c627-4b9e-b7e8-89074ad3ccc7` | write | Error state of the phone |
| Pairing (older cameras) `91f1de68-dff6-466e-8b65-ff13b0f16fb8` | `7ede1988-b27e-43fc-80f4-6fec994f0552` | write | Reason of disconnect |
| Pairing (older cameras) `91f1de68-dff6-466e-8b65-ff13b0f16fb8` | `eb4166b0-9cca-445e-a4e4-75b3817fd57a` | write | Protocol version of the phone |
| Pairing (newer cameras) `123d8f06-62a1-4935-9322-833c531ee225` | `f557d96b-8284-4667-8793-b971c1deca2a` | read, write | Connection status |
| Pairing (newer cameras) `123d8f06-62a1-4935-9322-833c531ee225` | `85b9163e-62d1-49ff-a6f5-054b4630d4a1` | write | Device name |
| Pairing (newer cameras) `123d8f06-62a1-4935-9322-833c531ee225` | `a80be3f8-8bcb-4add-a725-170b7a53adc9` | write | Phone is ready to receive |
| Pairing (newer cameras) `123d8f06-62a1-4935-9322-833c531ee225` | `763514e8-c627-4b9e-b7e8-89074ad3ccc7` | write | Error state of the phone |
| Pairing (newer cameras) `123d8f06-62a1-4935-9322-833c531ee225` | `7ede1988-b27e-43fc-80f4-6fec994f0552` | write | Reason of disconnect |
| Pairing (newer cameras) `123d8f06-62a1-4935-9322-833c531ee225` | `eb4166b0-9cca-445e-a4e4-75b3817fd57a` | write | Protocol version of the phone |
| Remote control `6514eb81-4e8f-458d-aa2a-e691336cdfac` | `7fcf49c6-4ff0-4777-a03d-1a79166af7a8` | write | Shutter |
| Remote control `6514eb81-4e8f-458d-aa2a-e691336cdfac` | `861442ab-b94e-4935-90d9-41e291d91374` | write | Movie |
| Remote control `6514eb81-4e8f-458d-aa2a-e691336cdfac` | `600655e6-3637-42f1-8fb2-44efc5c63b13` | write | Start the Wi-Fi network for a function |
| Remote control `6514eb81-4e8f-458d-aa2a-e691336cdfac` | `fb15c357-364f-49d3-b5c5-1e32c0ded038` | write | Request the Wi-Fi network |
| Remote control `6514eb81-4e8f-458d-aa2a-e691336cdfac` | `43070f6c-51e0-4887-86a7-5f762bda5791` | write | Power off |
| Remote control `6514eb81-4e8f-458d-aa2a-e691336cdfac` | `b1307521-7ac5-4199-aaee-9d094781ce69` | write | Firmware update request |
| State `4c0020fe-f3b6-40de-acc9-77d129067b14` | `a68e3f66-0fcc-4395-8d4c-aa980b5877fa` | read, indicate | Wi-Fi network state |
| State `4c0020fe-f3b6-40de-acc9-77d129067b14` | `bd17ba04-b76b-4892-a545-b73ba1f74dae` | read, indicate | Transfer state |
| State `4c0020fe-f3b6-40de-acc9-77d129067b14` | `f9150137-5d40-4801-a8dc-f7fc5b01da50` | notify | Clock request |
| State `4c0020fe-f3b6-40de-acc9-77d129067b14` | `ad06c7b7-f41a-46f4-a29a-712055319122` | notify | Location request |
| State `4c0020fe-f3b6-40de-acc9-77d129067b14` | `049ec406-ef75-4205-a390-08fe209c51f0` | read, indicate | Firmware transfer state |
| State `4c0020fe-f3b6-40de-acc9-77d129067b14` | `34d8c8de-e2a9-43ff-822c-7d945dd8d8e1` | read | Card state |
| State `4c0020fe-f3b6-40de-acc9-77d129067b14` | `e6692c5c-b7cd-44f4-95fc-eda07ce32560` | notify | Unknown |
| Location `3b46ec2b-48ba-41fd-b1b8-ed860b60d22b` | `0f36ec14-29e5-411a-a1b6-64ee8383f090` | write | Location and time |
| Time `e872b11f-d526-4ae1-9bb4-89a99d48fa59` | `b9bfd37f-ccad-4d36-a1ee-018e792b3edf` | write | Date and time |
| Settings `4e941240-d01d-46b9-a5ea-67636806830b` | `bf6dc9cf-3606-4ec9-a4c8-d77576e93ea4` | read, notify | Name of the camera Wi-Fi network |
| Settings `4e941240-d01d-46b9-a5ea-67636806830b` | `e809256a-915c-4967-92e8-53b7d4cad213` | read | Password of the camera Wi-Fi network |
| Settings `4e941240-d01d-46b9-a5ea-67636806830b` | `bd45f887-a6be-4cb7-8565-390df38bf5bf` | read | Transfer after shooting |
| Settings `4e941240-d01d-46b9-a5ea-67636806830b` | `8814441b-1d7b-4046-891d-d8f80864cc8e` | read | Number of paired phones |
| Settings `4e941240-d01d-46b9-a5ea-67636806830b` | `c95d91ae-b247-4d6d-8661-7dd5d6a0f85b` | write, notify | Location interval |
| Camera information (older cameras) `117c4142-edd4-4c77-8696-dd18eebb770a` | `f398c909-9c5f-4865-b83a-7d0a35eaccbc` | read | Product name |
| Camera information (older cameras) `117c4142-edd4-4c77-8696-dd18eebb770a` | `e8e40d50-a625-4f1d-96ed-8cec034f5690` | read | Serial number |
| Camera information (older cameras) `117c4142-edd4-4c77-8696-dd18eebb770a` | `417cf7ff-54e3-442f-b77f-76e228252211` | read | Firmware version |
| Camera information (older cameras) `117c4142-edd4-4c77-8696-dd18eebb770a` | `389363e4-712e-4cf2-a72e-bfcf7fb6adc1` | read | Protocol version |
| Camera information (older cameras) `117c4142-edd4-4c77-8696-dd18eebb770a` | `49a12959-dfaa-4eb2-89ce-62548ad948f3` | read | Wi-Fi address |
| Camera information (older cameras) `117c4142-edd4-4c77-8696-dd18eebb770a` | `9c72c205-5740-4f17-9949-0d3fadf2f67a` | read | Wake-up mode |
| Camera information (older cameras) `117c4142-edd4-4c77-8696-dd18eebb770a` | `4bf16f6d-7264-4e76-b0d2-52cde16d2c7d` | read | Start-up value |
| Camera information (older cameras) `117c4142-edd4-4c77-8696-dd18eebb770a` | `cae8c738-4bb6-4605-98c1-58331c87f3b6` | read | Movie button |
| Camera information (newer cameras) `a9d2b304-e8d6-4902-8336-352b772d7597` | `f398c909-9c5f-4865-b83a-7d0a35eaccbc` | read | Product name |
| Camera information (newer cameras) `a9d2b304-e8d6-4902-8336-352b772d7597` | `e8e40d50-a625-4f1d-96ed-8cec034f5690` | read | Serial number |
| Camera information (newer cameras) `a9d2b304-e8d6-4902-8336-352b772d7597` | `417cf7ff-54e3-442f-b77f-76e228252211` | read | Firmware version |
| Camera information (newer cameras) `a9d2b304-e8d6-4902-8336-352b772d7597` | `389363e4-712e-4cf2-a72e-bfcf7fb6adc1` | read | Protocol version |
| Camera information (newer cameras) `a9d2b304-e8d6-4902-8336-352b772d7597` | `49a12959-dfaa-4eb2-89ce-62548ad948f3` | read | Wi-Fi address |
| Camera information (newer cameras) `a9d2b304-e8d6-4902-8336-352b772d7597` | `9c72c205-5740-4f17-9949-0d3fadf2f67a` | read | Wake-up mode |
| Camera information (newer cameras) `a9d2b304-e8d6-4902-8336-352b772d7597` | `4bf16f6d-7264-4e76-b0d2-52cde16d2c7d` | read | Start-up value |
| Camera information (newer cameras) `a9d2b304-e8d6-4902-8336-352b772d7597` | `cae8c738-4bb6-4605-98c1-58331c87f3b6` | read | Movie button |
| Lens `15ca59fe-620c-464d-a987-223fab660cde` | `68887a7a-10a7-4a4a-aadd-6f9db1abaa0e` | read | Lens name |
| Lens `15ca59fe-620c-464d-a987-223fab660cde` | `621a98d8-6314-4c3e-a683-eea1d6166606` | read | Lens firmware |

### Commands

| Name | Bytes (hex) or text | What it does | Evidence |
|---|---|---|---|
| `shutter_start` | `01 00` | First write of every shutter action. Send it before press, focus or release. | reported |
| `shutter_press` | `02 00` | Press the shutter all the way. Send shutter_start first. | reported |
| `shutter_focus` | `03 00` | Press the shutter half way to focus. Send shutter_start first. | reported |
| `shutter_release` | `00 00` | Let the shutter go. Send shutter_start first. | reported |

To take a picture, write `01 00`, `02 00`, `01 00`, `00 00` to the shutter characteristic, one after the other. To focus, use `03 00` in place of `02 00`.

See `device-specs/devices/fujifilm-x-gfx-cameras.yaml` for every field.

## How sure are we?

Well supported:

- Pairing, shutter and location. The open client uses them with real cameras.
- The names of the other characteristics and the services that hold them. The app has a table.
- The clock message and the numbers that start the Wi-Fi network. The app sends them.

Maybes:

- What `01 00` means alone. The app calls it a half press; the open client sends it before every action.

Still unknown:

- The value for power off.
- Picture transfer over Wi-Fi.
- How to clear the pairing list from outside. Use the camera menu.

## References

- [gkoh/furble](https://github.com/gkoh/furble)
- [petabyt/libfuji](https://github.com/petabyt/libfuji)
