# Anki Vector Robot

> **Status**: Research — protocol fully documented, local-first tools available
> **Protocol**: Wi-Fi (gRPC + protobuf over TLS) + BLE (CLAD + NaCl encryption)
> **Manufacturer**: Anki (2016–2019) → Digital Dream Labs (2019–~2023)
> **Manufacturer Status**: Effectively defunct but still billing — the five older OTA/firmware hosts failed when tested on 2026-07-31 (newer ones are untested), while anki.bot continues to sell $11.99/mo or $99.99/yr subscriptions; community local replacements (wire-pod, WireOS) are the supported path

## Overview

Vector is a small AI-powered companion robot with an expressive face display,
treads, a lift arm, and a 4-microphone array. Originally from Anki, later sold
by Digital Dream Labs (DDL), now effectively abandoned by the vendor (see
Vendor context below). The protocol is fully open: Apache 2.0 licensed `.proto`
files, open-source BLE protocol implementation, and a community-maintained local
voice server replacement (wire-pod).

The robot can be fully controlled locally over Wi-Fi via gRPC after a one-time
BLE onboarding, with zero cloud dependency when using wire-pod.

## Hardware

| Property | Value |
|----------|-------|
| Model | Vector 1.0 / Vector 2.0 |
| Chipset | Qualcomm APQ8009 (Snapdragon 212), quad-core Cortex-A7 @ 1.3 GHz |
| RAM | 1 GB |
| Storage | 8 GB eMMC |
| Display | 184 × 96 IPS color |
| Camera | HD (720p) |
| Microphones | 4-mic array |
| Sensors | Touch, 4× drop, IMU, cliff |
| Motors | 2× treads, 1× head tilt, 1× lift arm |
| Wi-Fi | 802.11n 2.4 GHz |
| Bluetooth | 4.0 BLE |
| Battery | Li-Po (dock-charged) |
| FCC ID | 2AKKJ-VEC1 |

## Protocol Summary

Vector uses a **dual-stack** protocol:

### 1. Wi-Fi gRPC (port 443, primary control)

- **Serialization**: Protobuf 3 (proto3)
- **Transport**: gRPC over HTTP/2 over TLS
- **Authentication**: TLS certificate pinning (robot self-signed cert) + GUID bearer token
- **mDNS discovery**: `_ankivector._tcp.local.` → `Vector-XXXX.local`
- **REST gateway**: Many RPCs also exposed as `POST /v1/<endpoint>` JSON endpoints
- **Protocol version**: Current version = 5 (2019.03.12)
- **Proto source**: [anki/vector-python-sdk](https://github.com/anki/vector-python-sdk) (Apache 2.0)

### 2. BLE RTS Protocol (onboarding/setup/recovery)

- **Serialization**: CLAD (Compact Language for Anki Devices) — tag-length-value, little-endian
- **Encryption**: libsodium — Curve25519 key exchange (`crypto_kx`), PIN mixed into session keys, XChaCha20-Poly1305 session cipher after the handshake
- **Protocol versions**: message sets exist for v2–v5, but robot firmware 1.6.0 and 2.0.1 implements only v2, v4 and v5 (the robot source refuses v3); newer client-side versions (v6, v7) exist
- **Source**: [digital-dream-labs/vector-bluetooth](https://github.com/digital-dream-labs/vector-bluetooth)

### BLE Service and Characteristics

Onboarding service `0000fee3-0000-1000-8000-00805f9b34fb` is present in both
1.6.0.3331d and 2.0.1.6079 onboarding firmware:

| UUID | Name | Properties |
|------|------|-------------|
| `30619f2d-0f54-41bd-a65a-7588d8c85b45` | RTS Read/Notify (robot → client) | Read, notify, indicate |
| `7d2a4bda-d29b-4152-b725-2491478c5cd7` | RTS Write (client → robot) | Write |

Published clients name these from the robot's side, so their "write" constant
is the one a client subscribes to. An earlier version of this page had the two
directions swapped.

Advertised name pattern: `Vector XXXX`, with a **space**, where the suffix is
letter-digit-letter-digit (`Vector A1B2`). Only the hostname and mDNS name use a
dash. The
latest locally verified official production image is **2.0.1.6079**, proven by
its signed OTA manifest and extracted OS version; this does not reconstruct
the vendor's complete server history.

### BLE Framing

Each frame is at most 20 bytes: one header byte plus up to 19 payload bytes.
Header bit 7 marks the start of a message, bit 6 the end (both set = single
frame, neither = middle), and bits 0–5 hold the payload length. Messages are
encrypted whole and then split.

### BLE RTS Handshake Sequence

The robot leads; the client answers.

```
1. ROBOT  → CLIENT:  version message      (0x01 + uint32 LE version)
2. CLIENT → ROBOT:   version message      (same form, version the client will speak)
3. ROBOT  → CLIENT:  RtsConnRequest       (32-byte Curve25519 public key)
4. CLIENT → ROBOT:   RtsConnResponse      (0 first pairing / 1 reconnection + 32-byte public key)
5. ROBOT  → CLIENT:  RtsNonceMessage      (24-byte to-robot nonce + 24-byte to-device nonce)
                     On a first pairing the robot shows the PIN here.
6. CLIENT → ROBOT:   RtsAck               (0x03, plaintext; encryption starts after it)
7. ROBOT  → CLIENT:  RtsChallengeMessage  (uint32 challenge)
8. CLIENT → ROBOT:   RtsChallengeMessage  (challenge + 1)
9. ROBOT  → CLIENT:  RtsChallengeSuccessMessage (empty)
```

After step 6, all messages are encrypted with XChaCha20-Poly1305, and each
nonce increments once per message. From step 3 on, every message starts with
`0x04`, the RTS version and the message tag; the tag table is in the
[device spec](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/vector-robot.yaml)
under `protocol_details.protocols.ble_onboarding`.

### BLE Message Catalog (RTS v2–v5)

| Message | Direction | Description |
|---------|-----------|-------------|
| `RtsConnRequest` | R→C | Curve25519 public key |
| `RtsConnResponse` | C→R | Connection type + client public key |
| `RtsNonceMessage` | R→C | 24-byte to-robot + to-device nonces |
| `RtsAck` | C→R | Acknowledges a message by its tag |
| `RtsChallengeMessage` | Both | uint32 challenge; the client returns it plus 1 |
| `RtsChallengeSuccessMessage` | R→C | Crypto established |
| `RtsWifiScanRequest` | C→R | Request WiFi scan |
| `RtsWifiScanResponse[_2,_3]` | R→C | WiFi AP list with signal/auth/hidden/provisioned |
| `RtsWifiConnectRequest` | C→R | SSID, password, auth type, timeout, hidden |
| `RtsWifiConnectResponse[_3]` | R→C | WiFi state + connect result |
| `RtsWifiForgetRequest` | C→R | Delete one or all WiFi networks |
| `RtsWifiForgetResponse` | R→C | Did delete + SSID |
| `RtsWifiIpRequest` | C→R | Request IP info |
| `RtsWifiIpResponse` | R→C | IPv4/IPv6 address info |
| `RtsWifiAccessPointRequest` | C→R | Enable/disable AP mode |
| `RtsWifiAccessPointResponse` | R→C | AP SSID + password |
| `RtsStatusRequest` | C→R | Request status |
| `RtsStatusResponse[_2,_3,_4,_5]` | R→C | WiFi/BLE/battery/version/ESN/owner/cloud-auth |
| `RtsCloudSessionRequest[_5]` | C→R | Cloud session token → get GUID |
| `RtsCloudSessionResponse` | R→C | Cloud authorization status |
| `RtsOtaUpdateRequest` | C→R | OTA URL, which the robot downloads itself |
| `RtsOtaUpdateResponse` | R→C | OTA status and progress (current/expected) |
| `RtsOtaCancelRequest` | C→R | Cancel OTA |
| `RtsLogRequest` | C→R | Request logs |
| `RtsSdkProxyRequest` | C→R | Proxy gRPC call over BLE |
| `RtsSdkProxyResponse` | R→C | gRPC proxy response |
| `RtsSshRequest` | C→R | Deploy SSH key (OSKR only) |
| `RtsSshResponse` | R→C | SSH key deployment result |
| `RtsCancelPairing` | C→R | Cancel pairing |
| `RtsForceDisconnect` | C→R | Force BLE disconnect |
| `RtsAppConnectionIdRequest` | C→R | Set app connection ID |
| `RtsAppConnectionIdResponse` | R→C | Connection ID confirmation |
| `RtsFileDownload` | R→C | File download chunks |
| `RtsResponse` | R→C | Error response |

### Authentication Flow

```
ONBOARDING (one-time):
1. Robot advertises BLE: "Vector XXXX" (with a space)
2. App connects, PIN displayed on Vector's screen
3. NaCl key exchange (Curve25519) → encrypted channel
4. App requests WiFi scan → user selects network
5. App sends RtsWifiConnectRequest(SSID, password)
6. Robot connects to WiFi, starts gRPC server on port 443
7. App retrieves robot's session certificate via BLE
8. App authenticates with cloud (or wire-pod) → session token
9. App sends RtsCloudSessionRequest(token) → robot returns client_token_guid
10. App stores: cert + GUID + IP → ready for gRPC sessions

NORMAL OPERATION (subsequent connections):
1. Discover robot via mDNS: _ankivector._tcp.local.
2. Open TLS connection to robot:443
3. Pin TLS to stored robot certificate
4. Set Authorization: Bearer <guid> header
5. Call ProtocolVersion RPC to negotiate
6. Open EventStream for status updates
7. Open BehaviorControl stream for motor control
```

### gRPC Service: ExternalInterface (69 RPCs)

Complete catalogue from `external_interface.proto`. All listed with their REST gateway
endpoints where available.

#### Version & Authentication
| RPC | REST | Description |
|-----|------|-------------|
| `ProtocolVersion` | `POST /v1/protocol_version` | Negotiate protocol version |
| `SDKInitialization` | `POST /v1/sdk_initialization` | SDK version info |
| `UserAuthentication` | `POST /v1/user_authentication` | Authenticate with cloud token, get GUID |

#### Motor Control
| RPC | REST | Description |
|-----|------|-------------|
| `DriveWheels` | — | Set wheel speeds and accelerations |
| `MoveHead` | — | Move head by degrees |
| `MoveLift` | — | Move lift arm |
| `StopAllMotors` | — | Emergency stop all motors |
| `DriveStraight` | — | Drive straight (distance + speed) |
| `TurnInPlace` | — | Rotate in place |
| `SetHeadAngle` | — | Absolute head angle |
| `SetLiftHeight` | — | Absolute lift height |

#### Animation & Display
| RPC | REST | Description |
|-----|------|-------------|
| `PlayAnimation` | — | Play animation by name |
| `PlayAnimationTrigger` | — | Play animation by trigger |
| `ListAnimations` | `POST /v1/list_animations` | List available animations |
| `ListAnimationTriggers` | `POST /v1/list_animation_triggers` | List triggers |
| `DisplayFaceImageRGB` | `POST /v1/display_face_image_rgb` | Show image on face screen |
| `SetEyeColor` | `POST /v1/set_eye_color` | Change eye color |

#### Navigation
| RPC | REST | Description |
|-----|------|-------------|
| `GoToPose` | `POST /v1/go_to_pose` | Drive to (x, y, angle) |
| `DockWithCube` | `POST /v1/dock_with_cube` | Approach and dock with cube |
| `DriveOffCharger` | `POST /v1/drive_off_charger` | Leave charger |
| `DriveOnCharger` | `POST /v1/drive_on_charger` | Return to charger |

#### Vision & Faces
| RPC | REST | Description |
|-----|------|-------------|
| `FindFaces` | `POST /v1/find_faces` | Look around for faces |
| `LookAroundInPlace` | `POST /v1/look_around_in_place` | Scan environment |
| `EnableFaceDetection` | `POST /v1/enable_face_detection` | Toggle face detection |
| `EnableMarkerDetection` | `POST /v1/enable_marker_detection` | Toggle marker detection |
| `EnableMotionDetection` | `POST /v1/enable_motion_detection` | Toggle motion detection |

#### Face Enrollment
| RPC | REST | Description |
|-----|------|-------------|
| `CancelFaceEnrollment` | `POST /v1/cancel_face_enrollment` | Cancel enrollment |
| `RequestEnrolledNames` | `POST /v1/request_enrolled_names` | List enrolled faces |
| `UpdateEnrolledFaceByID` | `POST /v1/update_enrolled_face_by_id` | Rename a face |
| `EraseEnrolledFaceByID` | `POST /v1/erase_enrolled_face_by_id` | Delete one face |
| `EraseAllEnrolledFaces` | `POST /v1/erase_all_enrolled_faces` | Delete all faces |
| `SetFaceToEnroll` | `POST /v1/set_face_to_enroll` | Start face enrollment |

#### Object Interaction
| RPC | REST | Description |
|-----|------|-------------|
| `TurnTowardsFace` | — | Turn towards a face |
| `GoToObject` | — | Drive to specified object |
| `RollObject` | — | Roll a cube |
| `PopAWheelie` | — | Pop a wheelie with cube |
| `PickupObject` | — | Pick up an object |
| `PlaceObjectOnGroundHere` | — | Place object on ground |

#### Cube Control
| RPC | REST | Description |
|-----|------|-------------|
| `ConnectCube` | `POST /v1/connect_cube` | Connect to a cube |
| `DisconnectCube` | `POST /v1/disconnect_cube` | Disconnect cube |
| `CubesAvailable` | `POST /v1/cubes_available` | List visible cubes |
| `FlashCubeLights` | `POST /v1/flash_cube_lights` | Flash cube lights |
| `SetCubeLights` | — | Program cube LED pattern |
| `ForgetPreferredCube` | `POST /v1/forget_preferred_cube` | Reset cube preference |
| `SetPreferredCube` | `POST /v1/set_preferred_cube` | Set preferred cube |
| `RollBlock` | `POST /v1/roll_block` | Roll block |

#### Custom Objects
| RPC | REST | Description |
|-----|------|-------------|
| `DeleteCustomObjects` | `POST /v1/delete_custom_objects` | Clear custom objects |
| `CreateFixedCustomObject` | `POST /v1/create_fixed_custom_object` | Add fixed object |
| `DefineCustomObject` | `POST /v1/define_custom_object` | Define custom marker |

#### Audio
| RPC | REST | Description |
|-----|------|-------------|
| `SayText` | `POST /v1/say_text` | Text-to-speech |
| `SetMasterVolume` | — | Volume control |

#### Streaming Feeds
| RPC | REST | Description |
|-----|------|-------------|
| `EventStream` | `POST /v1/event_stream` | Server-push status/event stream |
| `BehaviorControl` | — | Bidirectional AI override stream |
| `AssumeBehaviorControl` | `POST /v1/assume_behavior_control` | Take control unary variant |
| `AudioFeed` | `POST /v1/audio_feed` | Robot mic audio stream |
| `CameraFeed` | `POST /v1/camera_feed` | Robot camera stream |
| `NavMapFeed` | `POST /v1/nav_map_feed` | Navigation map stream |
| `ExternalAudioStreamPlayback` | — | Bidirectional audio playback stream |

#### Status & Control
| RPC | REST | Description |
|-----|------|-------------|
| `BatteryState` | `POST /v1/battery_state` | Voltage, enumerated level + independent charging booleans |
| `VersionState` | `POST /v1/version_state` | Firmware/OS/ESN info |
| `EnableMirrorMode` | `POST /v1/enable_mirror_mode` | Mirror display mode |
| `EnableImageStreaming` | `POST /v1/enable_image_streaming` | Toggle image streaming |
| `IsImageStreamingEnabled` | `POST /v1/is_image_streaming_enabled` | Query streaming state |
| `CancelActionByIdTag` | `POST /v1/cancel_action_by_id_tag` | Cancel queued action |

`battery_level` is **not a percentage**: 0 = unknown, 1 = low, 2 = nominal,
3 = full. Accept both those numeric values and `BATTERY_LEVEL_UNKNOWN`,
`BATTERY_LEVEL_LOW`, `BATTERY_LEVEL_NOMINAL`, and `BATTERY_LEVEL_FULL`.
`battery_volts` is a separate float voltage. `is_charging` and
`is_on_charger_platform` are separate booleans.

#### Photos
| RPC | REST | Description |
|-----|------|-------------|
| `PhotosInfo` | `POST /v1/photos_info` | List stored photos |
| `Photo` | `POST /v1/photo` | Get a full photo |
| `Thumbnail` | `POST /v1/thumbnail` | Get a photo thumbnail |
| `DeletePhoto` | `POST /v1/delete_photo` | Delete a photo |
| `CaptureSingleImage` | `POST /v1/capture_single_image` | Take a photo |

## Discovery

### mDNS (Wi-Fi)
- Service type: `_ankivector._tcp.local.`
- Hostname: `Vector-XXXX.local.` (the BLE name with a dash)
- Port: `443`
- TXT record: none (checked in the 1.6.0 and 2.0.1 service definitions)
- Use `vector_discover.py` for automatic discovery

### BLE
- Advertised name: `Vector XXXX`, with a space
- Onboarding service: `0000fee3-0000-1000-8000-00805f9b34fb`
- BLE address: random resolvable (Anki BLE stack)
- Read/notify UUID: `30619f2d-0f54-41bd-a65a-7588d8c85b45`
- Write UUID: `7d2a4bda-d29b-4152-b725-2491478c5cd7`
- Pairing: PIN displayed on screen (6 digits)

### Cloud Infrastructure (optional)

Vector's cloud services are voice-processing-only and replaceable:

| Service | Purpose | Replacement |
|---------|---------|-------------|
| **chipper** | Voice intent processing (ogg→intents) | [wire-pod](https://github.com/kercre123/wire-pod) |
| **jdocs** | JSON document store (settings/state) | wire-pod / escape-pod |
| **TMS** | Token management service | wire-pod |
| **vector-cloud** | Cloud services orchestration | [digital-dream-labs/vector-cloud](https://github.com/digital-dream-labs/vector-cloud) |

## Local Voice Server: wire-pod (the current path)

[wire-pod](https://github.com/kercre123/wire-pod) is a mature, MIT-licensed
local server built on DDL's open-sourced vector-cloud. It restores voice
commands ("Hey Vector" intents) on **any Vector 1.0 or 2.0 — including
regular production robots — with no DDL subscription** (778 GitHub stars,
actively maintained as of 2026-08-04). Speech recognition runs locally
(Vosk by default); no audio needs to leave the LAN.

### What it replaces

- **chipper** — voice intent processing, locally via Vosk (or a configured remote STT)
- **TMS** — issues the onboarding session token / `client_token_guid` locally
- **jdocs** — settings/state document store
- Web UI for bot setup, settings, and customization (served on port 8080)

### Installers

Packaged installers ship from the separate
[kercre123/WirePod releases](https://github.com/kercre123/WirePod/releases)
repo (v1.2.18, 2026-05-10):

- **Windows 10/11**: `WirePodInstaller-*.exe` (SmartScreen "Run Anyway" expected — unsigned)
- **macOS 11+**: `WirePod-*.dmg` (unidentified-developer approval required)
- **Debian/Ubuntu**: `wirepod_*-*.deb` for amd64, arm64, armhf (arm64 required for Raspberry Pi 5)
- **Android 4.4+**: `WirePod-*.apk` (unknown-sources + Play Protect bypass; early-stage but full-featured)
- **Docker compose** and source build (`setup.sh`) also supported

### Production-robot flow (per the [installation wiki](https://github.com/kercre123/wire-pod/wiki/Installation))

1. Put Vector on the charger, hold the backpack button ~15 s into
   **recovery mode**. He turns off partway through; keep holding until the
   lights come back on (shows `anki.com/v` / `ddl.io/v`; keeps user data).
2. In **Chrome/Chromium with Web Bluetooth**, open `https://wp.pvic.xyz/`, the
   page the current wiki links, and pair with the robot.
   ([wpsetup.keriganc.com](https://wpsetup.keriganc.com/) is the earlier
   address, not re-checked.)
3. The page flashes DDL's **production-signed Escape-Pod-compatible "ep"
   firmware** OTA (free — no Escape Pod purchase; firmware string ends in
   `ep`). Works from any starting firmware version.
4. **Clear user data** via the diagnostics menu (double-press button,
   lift/wheel navigation to CLEAR USER DATA → CONFIRM) — technically
   optional but strongly recommended; skipping it causes "weird behaviour".
5. **Authenticate** against the local wire-pod instance (via the same web
   page or, on some builds, wire-pod's inbuilt BLE): ACTIVATE, then save
   settings. The wiki warns this step commonly needs several retries
   (~20 s apart).

OSKR/dev-unlocked bots skip the firmware flash entirely and can alternatively
run the fully open [WireOS](https://github.com/os-vector/wire-os).

### Remaining friction points

- Web Bluetooth is Chrome/Chromium-only; some builds need
  `chrome://flags` → "experimental web platform features", and Linux users
  may need the system Bluetooth panel actively discovering while pairing.
- All packaged installers are unsigned: SmartScreen, macOS Gatekeeper,
  Android unknown-sources and Play Protect warnings are part of the
  documented flow.
- The authentication step is flaky by the wiki's own admission and may need
  repeated attempts; "Error logging in. The bot is likely unable to
  communicate with your wire-pod instance" is usually a router/NAT issue.
- The original companion app (`com.anki.victor`) is effectively gone:
  APKPure still lists the package id but serves zero versions, and
  APKMirror/APKCombo have no copy (checked 2026-08-04). A later app,
  `com.anki.vector` 3.0.5 (Play listing updated 2025-09-26, seen 2026-09-22),
  contains a BLE onboarding client, so the Web Bluetooth setup pages are not
  the only route; the app has not been tested against a robot here.
- Robots on the `ep` firmware look for `escapepod.local`, so the wire-pod host
  needs that hostname or an mDNS alias for it.
- wire-pod does not check who connects to it: it asks for a client certificate
  but accepts a connection without a valid one, and the setup page can change
  your robot's settings. Keep it on your home network and do not forward its
  ports.
- Only one wire-pod instance per network, and no other host may be named
  `escapepod` (mDNS hostname collision).

### Vendor context (why this path matters)

- DDL still charges **$11.99/month or $99.99/year per robot** for the
  Vector AI Subscription (voice commands, ChatGPT connectivity) —
  [support.anki.bot article 344](https://support.anki.bot/article/344-all-about-memberships),
  [anki.bot product page](https://anki.bot/products/vector-robot), verified 2026-08-04.
- In **September 2024** the Pennsylvania Attorney General
  [sued Digital Dream Labs and CEO Jacob Hanchar](https://www.attorneygeneral.gov/wp-content/uploads/2024/09/DDL-Combined-Complaint-for-FIling-1.pdf)
  over more than **$4M in unfulfilled robot orders** (~14,000 orders,
  Nov 2020–Jan 2024, mostly unfulfilled). Allegations, not a final
  adjudication. The five older official OTA hosts failed when tested on
  2026-07-31; the hosts newer firmware and the current app name
  (`vectorfirmware.ddl.io`, `vectorfirmware.ddlbot.ai`) are untested, so
  wire-pod/WireOS remain the update path to rely on.

## Tools Used

- [x] Source proto files (Apache 2.0 licensed, from `anki/vector-python-sdk`)
- [x] BLE RTS protocol source (from `digital-dream-labs/vector-bluetooth`)
- [x] Community open-source implementations (wire-pod, escape-pod)
- [ ] HCI snoop log (requires physical robot)
- [ ] gRPC decrypted capture (requires physical robot + cert)
- [ ] mDNS capture (requires robot on network)

## Local Tooling

| Tool | Path | Description |
|------|------|-------------|
| `vector_discover.py` | `scripts/vector_discover.py` | mDNS discovery, finds robots on local network |
| `vector_status.py` | `scripts/vector_status.py` | gRPC status client (battery, version, robot state) |

### Using the Tools

```bash
# Discover robots on the local network
python scripts/vector_discover.py --timeout 5

# Get robot status (requires cert + GUID from BLE onboarding)
python scripts/vector_status.py 192.168.1.50 \
  --cert ~/.anki_vector/Vector-A1B2-00e00000.cert \
  --guid YOUR_CLIENT_TOKEN_GUID
```

## Protocol Gaps

| Gap | Details | Workaround |
|-----|---------|------------|
| Certificate extraction via BLE | RtsCloudSessionRequest flow not implemented in our tools | Use official anki_vector SDK once for onboarding, then extract cert |
| gRPC BehaviorControl stream | Full bidirectional stream not yet implemented | REST endpoints cover most status RPCs |
| OSKR-specific BLE messages | RtsSshRequest/RtsSshResponse not tested | Requires OSKR firmware |
| Vector 2.0 protocol differences | Not yet characterized | Assumes Vector 1.0 protocol applies |
| Proto stub compilation | Not compiled — REST gateway used instead | Compile with grpcio-tools for native gRPC performance |
| Dynamic observation | No live robot capture yet | Protocol derived from open-source SDK sources |

## References

- [anki/vector-python-sdk](https://github.com/anki/vector-python-sdk) — Official Python SDK, proto files (★601)
- [digital-dream-labs/vector](https://github.com/digital-dream-labs/vector) — Full robot OS source (★117)
- [digital-dream-labs/chipper](https://github.com/digital-dream-labs/chipper) — Voice processing proxy (★58)
- [digital-dream-labs/vector-bluetooth](https://github.com/digital-dream-labs/vector-bluetooth) — BLE RTS protocol (★13)
- [digital-dream-labs/vector-cloud](https://github.com/digital-dream-labs/vector-cloud) — Cloud services (★37)
- [digital-dream-labs/vector-web-setup](https://github.com/digital-dream-labs/vector-web-setup) — Web BLE onboarding (★79)
- [digital-dream-labs/escape-pod-extension](https://github.com/digital-dream-labs/escape-pod-extension) — Plugin protocol (★33)
- [kercre123/wire-pod](https://github.com/kercre123/wire-pod) — Local voice server (chipper/TMS/jdocs replacement) for production and unlocked robots (★778, MIT, 2026-08-04)
- [kercre123/WirePod releases](https://github.com/kercre123/WirePod/releases) — Packaged wire-pod installers: Windows .exe, macOS .dmg, Debian/Ubuntu .deb, Android .apk (v1.2.18)
- [wire-pod installation wiki](https://github.com/kercre123/wire-pod/wiki/Installation) — Production-bot recovery-mode + Web Bluetooth + ep-firmware flow
- [os-vector/wire-os](https://github.com/os-vector/wire-os) — Open firmware for unlocked (OSKR/dev) robots
- [codaris/Anki.Vector.SDK](https://github.com/codaris/Anki.Vector.SDK) — .NET SDK (★92)
- [developer.anki.com/vector/docs/](https://developer.anki.com/vector/docs/) — Official SDK docs (archived)
- [Protocol target spec](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/targets/vector-robot.md) — Full RE target spec

## Contributors

- @liberatedbread — protocol consolidation, local-first tools
