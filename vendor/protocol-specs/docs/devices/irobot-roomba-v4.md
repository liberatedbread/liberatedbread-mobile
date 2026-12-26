# iRobot Roomba V4 (105 / 205 / Combo 405)

> **Status**: Cloud protocol documented from static app analysis and public implementations; not replayed by this project
> **Protocol**: Gigya + `/v2/login` + MQTT over TLS/WebSocket with custom authorizer
> **Manufacturer**: iRobot (Picea Robotics since 2026-01)
> **Manufacturer Status**: Active

## Overview

The 2025 Roomba line uses the **V4 cloud protocol**. These models refuse local
BLID/password MQTT connections on TCP 8883, so the legacy
[iRobot Roomba local-MQTT spec](irobot-roomba.md) does not apply to them. That
holds even for one that answers its UDP discovery, as
[a 104 Combo does](https://community.home-assistant.io/t/1017110). Instead, V4
uses account login, deployment-specific AWS IoT, short-lived custom-authorizer
credentials and a separate command topic.

Public implementations report working login, custom-authorizer MQTT, mission
commands and shadow reads. Static analysis of iRobot Home 7.18.0 establishes
that the backend supplies the IoT signature: native login-response code only
copies it and contains no client-side derivation.

## Authentication flow

1. **Discover the deployment**

   ```http
   GET https://disc-prod.iot.irobotapi.com/v1/discover/endpoints?country_code=<CC>
   ```

   Read the Gigya API key/data-center domain and the selected deployment's
   `httpBase`, `mqttAts`, `irbtTopics` and `awsRegion`.

2. **Gigya account login**

   ```http
   POST https://accounts.<gigya_datacenter>/accounts.login
   Content-Type: application/x-www-form-urlencoded

   apiKey=<regional key>&loginID=<email>&password=<password>&targetEnv=mobile
   ```

   The initial password login has no session-secret `sig`; it uses the app key
   and HTTPS. A successful response carries `UID`, `UIDSignature` and
   `signatureTimestamp`.

3. **V4 login and credential issuance**

   ```http
   POST {httpBase}/v2/login
   Content-Type: application/json
   ```

   Include the Gigya assertion, published Android `app_id`,
   `assume_robot_ownership: "0"`, and
   `multiple_authorizer_token_support: true` where that response shape is
   wanted. `/v2/login` returns robot metadata plus:

   - `iot_token`, `iot_signature`, `iot_authorizer_name`, and client ID;
   - temporary Cognito `AccessKeyId`, `SecretKey`, `SessionToken`, `CognitoId`
     and `Expiration` for SigV4 HTTPS APIs.

   Cognito is **not** the MQTT credential. Use the custom authorizer below for
   MQTT.

4. **Select the robot/token**

   Accept both response shapes: top-level IoT fields in the held app and
   `connection_tokens` lists in newer clients. The selected token's `devices`
   must include the intended BLID, and its `clientid` claim must equal the MQTT
   client ID. The `password` in robot metadata belongs to the legacy protocol,
   not V4 MQTT.

Tokens live for roughly five minutes in the public implementation, which
refreshes `/v2/login` every four minutes. Treat those as observed timings, not a
guaranteed server policy.

## Authenticated Gigya requests

After a valid non-anonymous session exists, authenticated `accounts.*` calls add
`oauth_token`, a server-offset-adjusted timestamp and `sig`:

```text
baseUrl = lowercase(scheme) + "://" + lowercase(host) + optionalNonDefaultPort + path
canonical = UPPERCASE(method) + "&" + urlEncode(baseUrl) + "&" + urlEncode(encodedSortedQuery)
sig = base64Url(HMAC-SHA1(key = base64Decode(sessionSecret), message = canonical))
```

Sort query parameters before adding `sig`, and use the server offset learned
from response headers. Session token/secret are restored from account-managed
JSON; the inspected code is not an Android-Keystore storage demonstration.

AWS API calls separately use ordinary **AWS4-HMAC-SHA256**: exact body hash,
resource path/query, `X-Amz-Date`, `x-amz-security-token`, and the
`date/region/execute-api/aws4_request` credential scope. Refresh Cognito
credentials 600,000 ms before their expiration. These three systems—Gigya,
SigV4 and the IoT custom authorizer—are distinct.

## Custom-authorizer MQTT

Connect to the deployment's `mqttAts`:

| Property | Value |
|---|---|
| Transport | MQTT 3.1.1 over TLS/WebSocket |
| Port | 443 |
| ALPN | `x-amzn-mqtt-ca` |
| WebSocket path | `/mqtt` |
| Keepalive | 20 seconds |
| Client ID | `clientid` claim inside `iot_token` |

Send **exactly these three headers**:

```text
x-irobot-auth: <iot_token>
X-Amz-CustomAuthorizer-Name: <iot_authorizer_name>
X-Amz-CustomAuthorizer-Signature: <iot_signature>
```

Do not add a fourth `User-Agent` header. Public evidence reports a 256-byte
backend signature, consistent with RSA-2048 sizing, but the padding algorithm
and rotation policy are unknown. The separate RS256/PS256 JWT facility is not
evidence of the IoT signature scheme.

Serialize connection attempts with the same client ID and refresh/reconnect
before expiry; duplicate IDs can evict one another.

## Topics and commands

Commands use the deployment's prefix:

```text
{irbtTopics}/things/{blid}/cmd
```

`v011-irbthbu` is one observed production value, not a universal constant.
Payloads have the same shape as the legacy command envelope:

```json
{"command":"start","time":1700000000,"initiator":"localApp"}
```

`time` is the sender's current Unix seconds.

| Command | Effect |
|---|---|
| `start` | Begin cleaning |
| `pause` | Pause mission |
| `stop` | Stop without requesting a dock return |
| `resume` | Resume paused mission |
| `dock` | Return to dock |
| `find` | Audible locate beep |
| `evac` | Empty bin into a compatible Clean Base |
| `reset` | Soft reset; interrupts the mission/session |
| `StartOnDemandOta` | Request a vendor OTA check/update; advanced |

**V4 commands do not go to `shadow/update`.** Shadow topics remain for reading:

```text
$aws/things/{blid}/shadow/get
$aws/things/{blid}/shadow/update
$aws/things/{blid}/shadow/get/accepted
```

Merge partial shadow documents. Identified V4 sub-shadows are `ro-currentstate`,
`ro-stats`, `ro-configinfo`, `ro-services`, `rw-settings`, `rw-software`,
`rw-schedule` and `rw-constatus`. Map/room-cleaning payload schemas and
schedules remain open.

## Firmware update

`StartOnDemandOta` is identified by public implementations. The related
`irobot-explore` research documents signed `aPKG` packages with a Starfield
Class 2 CA in the metapackage. Public W155040 production 8.6.2 artifacts are
now preserved: the 154,677,454-byte package has SHA-256
`432492ac01ca5182e1f39c9433890013387510d8bbbca3bd5c7b3fa51060511d`,
and the 1,956-byte metapackage has SHA-256
`d80b19eb551ca2f72af3e401dfd8291ae846fa6749c2b15db445722a9e893bcd`.
Both have `aPKG` magic. This establishes public bytes and hashes, not
cryptographic signature validity, model compatibility or a third-party update,
rollback or power-loss recovery procedure. The command is advanced because a
vendor update can change protocol behavior and take the robot offline.

## Reset, rebinding and open questions

No V4-specific factory-reset procedure or credential-rotation rule was found.
Do not apply the legacy multi-button reset or local-password rotation claim to
V4 without new evidence. Reauthenticate after reset or account/network changes.
Deleting local session state and closing the MQTT client withdraws a client;
account unbind is separate.

Remaining work:

- Server-side IoT signature algorithm, padding, canonical input and rotation.
- A fresh test-account capture of Gigya signing, SigV4 and the custom
  authorizer upgrade with secrets redacted.
- Exact V4 model/firmware coverage and response-shape transitions.
- Map/room-cleaning payloads, schedules and advanced settings.
- Signed `aPKG` verification and recovery behavior.

## References

- [roomba-v4 public protocol and controller](https://github.com/lvigilantecorreo-commits/roomba-v4)
- [roombapy-prime](https://github.com/johnnyh1975/roombapy-prime/tree/c867d89f92e812d5e3644d33c7cdd32276987848)
- [irobot-explore](https://github.com/samm-git/irobot-explore)
- [dorita980, for pre-V4 local MQTT](https://github.com/koalazak/dorita980)

The full machine-readable spec is
`device-specs/devices/irobot-roomba-v4.yaml`.
