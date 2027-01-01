# QardioArm 2 (A200) Blood Pressure Monitor

> **Status**: Spec Available (untested; identify-only)
> **Protocol**: BLE (standard Blood Pressure Service + vendor control/status)
> **Direct firmware evidence**: A200 application 1.26.11
> **Manufacturer**: Qardio, Inc. (shut down; cloud offline)

## Scope: not the original QardioArm

This page covers **QardioArm 2, model A200**. The original
[QardioArm A100/A101](qardio-arm.md) has a separate spec, different physical
reset guidance and no established OTA path. Do not move the A200 firmware ZIP,
application-login rules or three-byte responses into that entry. Likewise, the
A100/A101 pinhole reset is not an A200 procedure.

No hardware, patient data, firmware update or device write was used. The
protocol comes from the November 26 static Android transport audit and the
November 27 static analysis of the app-bundled A200 image. Two independent
firmware reviews were reconciled. All byte examples below are synthetic.

## Integration and medical safety

The catalogue entry is **`identify_only`**. A generic consumer can recognise
the cuff, but it must not drive the control characteristic until a bespoke
handler implements encrypted legacy bonding, the conditional provisioned
application login, per-connection credential storage and the status
dispatcher. There are no generic entities.

!!! warning "Attended inflation only"
    `f1 01` inflates a real cuff. Use it only
    after correct fitting on a consenting adult who is sitting still, and stay
    until deflation. It is never a discovery or connectivity probe.

    `f1 02` requests cancellation. A
    bespoke handler must keep it immediately accessible throughout a
    measurement. A write acknowledgement is not proof that pressure was
    released; if the link fails, follow the A200 manual rather than repeatedly
    sending start. Readings are a personal log, not diagnosis, medical advice
    or a sole basis for medication decisions. The FDA's A200 indications cover
    adult use with a 22–47 cm upper-arm circumference.

## Discovery, setup and pairing

Scan for exact local name **`QardioARM 2`**, then connect and require Model
Number **A200**. Firmware Revision **1.26.11** is the only directly analysed
image; stop short of A200-specific writes on another version. Blood Pressure
Service `0x1810` alone is not an A200 identity signal.

The image configures legacy bonding with MITM and LE Secure Connections
disabled, no out-of-band data and **I/O capability 3 = No I/O**, consistent
with Just Works rather than DisplayYesNo. Vendor control writes separately
require an encrypted link. These are static configuration facts, not a
hardware-negotiated capture.

There is no Wi-Fi or network provisioning. If no application-login record
exists, the firmware treats that gate as satisfied after encryption. If a
record exists, normal commands wait for a per-connection login:
`00 <four provisioned bytes>` to the vendor control characteristic. Repeated
mismatches disconnect. The same five-byte shape can provision a first record,
but the owner-facing rollout, export and recovery flow is unknown, so the spec
does **not** make provisioning or login an executable generic command. Never
auto-provision during discovery, guess values, or treat pairing status as a
login-record query.

An optional single-device lock compares stored and current peer identifiers
and can disconnect a different peer. It is application logic, not proof of a
GAP whitelist or universal one-bond limit. Preserve the existing bond and any
provisioned credential when changing clients; no safe lock/reset bypass is
established.

## GATT map

| UUID | Role | Properties / boundary |
|------|------|------------------------|
| `00001810-0000-1000-8000-00805f9b34fb` | Blood Pressure Service | Standard service plus vendor control |
| `00002a35-0000-1000-8000-00805f9b34fb` | Blood Pressure Measurement | Notify; standard optional-field parser |
| `00002a49-0000-1000-8000-00805f9b34fb` | Blood Pressure Feature | Read, two bytes; live value unknown |
| `583cb5b3-875d-40ed-9098-c39eb0c1983d` | Qardio control | Write and write-without-response; encrypted/login gated |
| `0000180f-0000-1000-8000-00805f9b34fb` | Battery Service | Standard |
| `00002a19-0000-1000-8000-00805f9b34fb` | Battery Level | Read, notify; uint8 percent |
| `0000180a-0000-1000-8000-00805f9b34fb` | Device Information | Standard plus vendor pairing status |
| `00002a29-0000-1000-8000-00805f9b34fb` | Manufacturer Name | Read; `Qardio, Inc` |
| `00002a24-0000-1000-8000-00805f9b34fb` | Model Number | Read; `A200` |
| `00002a25-0000-1000-8000-00805f9b34fb` | Serial Number | Read; private unit identifier, not reproduced |
| `00002a26-0000-1000-8000-00805f9b34fb` | Firmware Revision | Read; `1.26.11` in the bundled image |
| `00002a27-0000-1000-8000-00805f9b34fb` | Hardware Revision | Read; `1.02`, **not** Software Revision |
| `00002a28-0000-1000-8000-00805f9b34fb` | Software Revision | Conditional registration; value/presence unknown |
| `712f6949-6ce1-4447-994c-d85e078f6bf5` | Vendor pairing status | Read one byte; app labels 0/2/3, value 1 unknown |
| `712f0001-6ce1-4447-994c-d85e078f6bf5` | Vendor status/opaque-data service | A200-specific |
| `712f0003-6ce1-4447-994c-d85e078f6bf5` | Status and opaque notifications | Notify; only the exact status frames below are decoded |
| `0000181e-0000-1000-8000-00805f9b34fb` | Bond Management | Present; no generic operations |
| `00002aa5-0000-1000-8000-00805f9b34fb` | Bond Management **Feature** | Read; length 3, live value unknown |
| `00002aa4-0000-1000-8000-00805f9b34fb` | Bond Management **Control Point** | No commands or authorization value supplied |
| `0000fe59-0000-1000-8000-00805f9b34fb` | Nordic Secure DFU | Application registration only; read-only |

The firmware also registers `712f0002-…` and `712f1212-…` in the vendor
service, but their semantics are unresolved. The app's engineering UUID
`107efd5d-de10-4f30-8c1f-3730687fd3ef` is **not registered in this image** and
is not an A200 1.26.11 control surface. No Intermediate Cuff Pressure `0x2a36`
or Record Access Control Point `0x2a52` is registered, so the spec invents no
intermediate-pressure stream or history download.

The image targets an nRF52832-class chip (inferred) with nRF5 SDK 15.0.0 and is
based at `0x26000`. It requests a 15 ms connection interval, zero latency and a
4 s supervision timeout, and asks for an ATT MTU of 247. These are requests, not
negotiated values.

## Documentary commands and exact A200 responses

Writes go to `583cb5b3-875d-40ed-9098-c39eb0c1983d` only after the applicable
security gates:

| Bytes | Meaning | Consumer boundary |
|-------|---------|-------------------|
| `f1 01` | Start measurement | Attended inflation; bespoke handler only |
| `f1 02` | Cancel measurement | Safe-stop request; keep accessible |
| `03 01` | Request cuff size | Returns `00 03 <value>` |
| `05 01` | Request charging state | Returns `00 05 <value>` |

Both responses are **exactly three bytes** on
`712f0003-6ce1-4447-994c-d85e078f6bf5`. Byte 0 is `00`; byte 1 selects the
response type; byte 2 is the payload. Cuff size maps 0 to standard, 1 to large
and every other value to unknown. Charging maps 0 to not charging, 1 to
charging and every other value to unknown. Reject wrong lengths, prefixes and
response types rather than decoding them as these formats.

Synthetic examples: `00 03 00` = standard cuff, `00 03 01` = large cuff,
`00 05 01` = charging, and `00 05 02` = unknown charging state.

Factory/application erase, bond erase, login erasure/provisioning, BMS writes,
single-device-lock enable, engineering/factory modes and unknown opcodes are
not generic commands. No fixed BMS authorization value or application-login
value is reproduced.

## Blood Pressure Measurement

`0x2a35` uses the standard SIG layout: flags; systolic, diastolic and mean
arterial pressure as little-endian IEEE-11073 SFLOATs; then timestamp, pulse,
user ID and measurement status in flag order. The firmware encoder supports
those optional fields, but no live record established which ones production
readings enable.

Use the full optional-field walk in the spec, not the vendor app's fixed-offset
shortcuts. Reject reserved flag bits, truncated optional fields and trailing
bytes. SFLOAT special mantissas carry no value. Pressure units follow flags bit
0; kPa converts to mmHg with ×7.500617 only when explicitly requested. Publish
a result only when systolic and diastolic are finite, positive and systolic
exceeds diastolic; pulse presence alone is not a standard completion flag.

The spec's synthetic base example `04 78 00 50 00 5f 00 48 00` is independently
rebuilt as 120/80 mmHg, MAP 95 and pulse 72. A second synthetic vector includes
timestamp, unknown user and irregular-pulse status, and a NaN vector verifies
that in-progress records are not published as results.

## Opaque A200 data is not ECG

The app collects notifications from `712f0003-…` into an opaque blob in
addition to recognising the three-byte status responses. Neither the app nor
the image establishes sample width, rate, channel count, compression,
timestamping or waveform meaning. The spec therefore assigns no ECG label,
waveform format or patient-ready telemetry to that data.

## Nordic Secure DFU: package facts versus device policy

The Android app bundles a **QardioArm 2-only** resource: the A200 1.26.11
firmware package.
Its manifest names one application BIN and DAT and has no version field. The
image's Device Information Firmware Revision is **1.26.11**; the app's separate
`1.26.9` comparison constant is not the binary version, and DAT `fw_version =
2` is a different numeric namespace.

| Artifact | Size | SHA-256 |
|----------|------|---------|
| DFU ZIP | 156,771 bytes | `791a0ab934b0b8ede7185bc12a4ca35fc3c6b6eb47f7bf2a6a84ff1cf22cee65` |
| Application image (`.bin`) | 156,104 bytes | `a89b18a11369fd65bbe097468d3302c019d9d49d17bc3da9fb5768c413d167d9` |
| Init packet (`.dat`) | 141 bytes | `5eedb6b1d7d2e7af3d134411acf4259a4b65e191c3642ce9e3fcca93718a95a0` |
| `manifest.json` | 166 bytes | `2d231380bdfd121102ec82399f428899fba9e0fdd3dbdd27a7af13f953461691` |

The source-verified DAT is a Nordic `Packet.signed_command` containing an INIT
command. It declares application type 0, hardware version 52, SoftDevice
requirement 168 (S132 6.0.0), application size 156104, SHA-256 type 3, and
ECDSA-P256-SHA256 signature type 0 with a 64-byte signature slot. Its hash bytes
equal the **byte-reversed ordinary SHA-256 digest of the BIN**. Signature bytes
are intentionally not reproduced, and cryptographic signature verification was
not performed.

The application registers `0xfe59`, but no device-specific entry command is
asserted. In particular, do not copy the generic Nordic buttonless opcode from
stack documentation and call it established A200 behavior. No upload or reboot
operation is exposed; any future implementation must keep the whole operation
attended.

The installed bootloader, public verification key, signature enforcement,
anti-rollback policy, bank layout, update-mode name/address/services,
interruption recovery and live update success are **unknown**. The spec gives
no recovery procedure and attributes neither `DfuTarg` nor address+1 to A200.
No firmware, APK or decompiled assets are committed.

## Factory reset and rebinding

Destructive erase paths exist in the image, but their complete record scope,
completion/reboot behavior and safe owner recovery are unresolved. The spec
records that fact without publishing them as controls or inventing a physical
reset. Bond Management has deletion handlers, but its fixed authorization value
is withheld and no BMS write is offered. For a different client, preserve the
bond and any login credential and stop if the optional peer lock rejects you;
there is no documented generic reset route.

## References

- [QardioArm 2 (A200) user manual](https://manuals.plus/m/d1a4a5ac8b485997cfb89dab94947e675089f5de46d7b056df9d5d2dc40f380a)
- [FDA 510(k) K220106 — QardioArm 2](https://www.accessdata.fda.gov/cdrh_docs/pdf22/K220106.pdf)
- [Bluetooth SIG Blood Pressure Service](https://www.bluetooth.com/specifications/specs/blood-pressure-service-1-1-1/)
- [Nordic Secure DFU protobuf schema](https://raw.githubusercontent.com/NordicSemiconductor/pc-nrfutil/master/nordicsemi/dfu/dfu-cc.proto)

See `device-specs/devices/qardio-arm-2.yaml` for the machine-readable spec and
`tests/test_qardio_arm_2_spec.py` for independent standard-library parsers,
synthetic response/measurement vectors, and a synthetic Secure DFU container
round-trip that uses no vendor binary.
