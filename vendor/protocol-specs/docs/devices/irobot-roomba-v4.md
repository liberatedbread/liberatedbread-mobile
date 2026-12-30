# iRobot Roomba V4 family (the 2025 line)

> **Status**: Cloud and model-specific local protocols documented from static analysis and public implementations; not replayed by this project
> **Protocol**: Gigya + `/v2/login` + cloud custom authorizer; W155040 also has local MQTT
> **Manufacturer**: iRobot (Picea Robotics since 2026-01)
> **Manufacturer Status**: Active

## Overview

Apps control the 2025 Roombas through iRobot's cloud, with the **V4 cloud
protocol**, so **don't block one from the internet**. Reports for Roomba **104
Combo, 105, 205 and Combo 405** found no local BLID/password MQTT listener on TCP
8883, so the legacy [iRobot Roomba local-MQTT spec](irobot-roomba.md) does not
apply to them. That holds even for one that answers UDP discovery, as
[a 104 Combo does](https://community.home-assistant.io/t/1017110). Their V4
cloud path uses account login, deployment-specific AWS IoT, short-lived
custom-authorizer credentials and a separate command topic.

The result does not generalize to every 2025 robot. Public hardware-tested
research on **Roomba Max 705 Vac (W155040)** reports both this cloud path and a
[local BLID/password MQTT broker](#w155040-local-mqtt-and-ble-setup) on TCP 8883.
Its preserved 8.6.2 / host 3.8.126 firmware independently contains a local command
path. Model and firmware must therefore be identified before choosing a transport.

Public implementations report working login, custom-authorizer MQTT, mission
commands and shadow reads. Static analysis of iRobot Home 7.18.0 establishes
that the backend supplies the IoT signature: native login-response code only
copies it and contains no client-side derivation.

## Is yours one of these?

The start of iRobot's model number says so. A
[scan](../router-setup.md#look-around-first) shows it for a robot that is awake, and
[your iRobot account](../router-setup.md#roombas-ask-your-irobot-account) has it for
the others:

| Starts with | Roomba |
|---|---|
| `Q3` | 105 Vac |
| `Y3` | 104/105 Combo |
| `Q4` | 115 Vac |
| `Y4` | 115 Combo |
| `Q5` | 125 Vac |
| `U1` | 205 Vac |
| `L1` | 205 Combo |
| `F1` | Mini |
| `F2` | Mini |
| `G1` | 405 Combo |
| `G2` | 415 Combo |
| `K1` | 504 Vac |
| `N1` | 505 Combo |
| `N2` | 515 Combo |
| `R2` | 575 Combo |
| `V1` | 615/675 Combo |
| `W1` | 705 Vac |
| `X1` | 705 Combo |
| `W2` | 715 Vac |
| `W3` | 725 Combo |
| `X2` | 775 Combo |
| `Z1` | 875 |
| `Z2` | 925 |

Go by the number, not the name: the older Roomba 675 (`R675…`) works locally. So do
the Combo Essential, the Combo 10 Max and the others in
[the local spec](irobot-roomba.md). A number in neither list is one nobody has told
us about.

The list is from roombapy-prime. Owners have reported `G1`, `N1`, `W1`, `Y3` and
`Y4` from real robots. The rest comes from the vendor app.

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

Connect to the deployment's `mqttAts`. The app-compatible route is MQTT 3.1.1
over WebSocket/TLS:

| Property | Value |
|---|---|
| Transport | MQTT 3.1.1 over WebSocket/TLS |
| Port | 443 |
| WebSocket path | `/mqtt` |
| Keepalive | 20 seconds |
| Client ID | `clientid` claim inside `iot_token` |

A separate public implementation reports direct MQTT/TLS on port 443 with ALPN
`x-amzn-mqtt-ca`. Use that ALPN rule for the direct route, not as a reason to
combine direct MQTT with WebSocket framing.

For WebSocket, send **exactly these three headers**:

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

`time` is the sender's current Unix seconds. `initiator` is a label, not a
transport selector: public third-party cloud clients use `localApp`, while the
vendor app and room/region examples also document `rmtApp`.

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

## W155040 local MQTT and BLE setup

This section is limited to **Roomba Max 705 Vac (W155040)** and the public
8.6.2 / host 3.8.126 evidence. Do not apply it to 104/105/205/Combo 405.

- UDP 5678 discovery returns identity. TCP 8883 then provides standard MQTT
  3.1.1 over TLS with the BLID as client ID/username and the per-robot password.
- Don't expect the port to be open. roombapy-prime
  [reports](https://github.com/johnnyh1975/roombapy-prime) for the same firmware
  (`p25-705+9.3.6`, seen on a W155020 too) that Bluetooth setup opens it and a
  reboot closes it again.
- Local commands use topic `cmd` and
  `{"command":"start","time":1700000000,"initiator":"localApp"}`. Public tests
  cover start/clean/pause/resume/dock/stop/find/reset. Commands are
  fire-and-forget.
- A local identity read publishes `{"get":"discovery"}` to `wifictl` and
  returns identity/capabilities on `wifistat`. Battery and rich mission state
  still come from cloud shadows.
- The public client logs in once to retrieve the local password. It reports a
  TLS `CertificateVerify` key/certificate mismatch and uses a helper that skips
  that check. A stock-TLS recipe and safe trust policy remain open.
- BLE service `c74edd21-763c-4e54-85a8-43bb75035d75` carries provisioning and
  Wi-Fi re-provisioning fields with a physical-button gate. Public firmware
  analysis finds no dedicated provisioned-robot BLE motion channel; local
  motion uses MQTT.

That is one project's result on one model, so it is a lead to follow and no reason
to cut a 705 off from the internet.

## Firmware update

`StartOnDemandOta` is identified by public implementations. Public W155040
production 8.6.2 artifacts are preserved: the 154,677,454-byte package has
SHA-256 `432492ac01ca5182e1f39c9433890013387510d8bbbca3bd5c7b3fa51060511d`,
and the 1,956-byte metapackage has SHA-256
`d80b19eb551ca2f72af3e401dfd8291ae846fa6749c2b15db445722a9e893bcd`.

Offline analysis verifies both outer signatures with the production RSA-2048
public key embedded in the OTA component. The signed bytes are `aPKG header ||
payload`; RSA type-1 padding wraps a raw SHA-256 digest without DER
`DigestInfo`. The metapackage's Starfield certificate is self-signed and is not
the package-signing key. Gzip CRC, nested structure and all three nested block
MD5 checks also pass. These results validate the retained bytes, not an
independently anchored vendor chain, other-model compatibility or a
third-party update, rollback or power-loss recovery procedure. The command is
advanced because a vendor update can change protocol behavior and take the
robot offline.

## Reset, rebinding and open questions

The W155040 owner guide, page 18, documents this model-specific factory reset:
hold **HOME** for five seconds, then within five seconds hold **HOME + POWER**
for five seconds. It does not state the effect on registration, local passwords
or authorizer sessions. Procedures for 104/105/205/Combo 405 remain unknown;
do not apply the W155040 or legacy sequences across models. Reauthenticate and
obtain fresh credentials after a reset or account/network change. Deleting
local session state and closing the MQTT client withdraws a client; account
unbind is separate.

Remaining work:

- Server-side IoT signature algorithm, padding, canonical input and rotation.
- A fresh test-account capture of Gigya signing, SigV4 and the custom
  authorizer upgrade with secrets redacted.
- Exact V4 model/firmware/local-transport coverage and response-shape transitions.
- Map/room-cleaning payloads, schedules and advanced settings.
- A stock-TLS W155040 client, nested block-trailer verification, an independently anchored OTA production-key chain and recovery behavior.

## References

- [roomba-v4 public protocol and controller](https://github.com/lvigilantecorreo-commits/roomba-v4)
- [roombapy-prime](https://github.com/johnnyh1975/roombapy-prime/tree/c867d89f92e812d5e3644d33c7cdd32276987848),
  and [its current README](https://github.com/johnnyh1975/roombapy-prime) for the
  model numbers and the 705's local port
- [irobot-explore](https://github.com/samm-git/irobot-explore)
- [iRobot Roomba Max 705 Vac + AutoEmpty Dock Owner's Guide](https://images.thdstatic.com/catalog/pdfImages/eb/eb4b174d-3108-460c-ac68-a0c53dccf852.pdf)
- [dorita980, for pre-V4 local MQTT](https://github.com/koalazak/dorita980)

The full machine-readable spec is
`device-specs/devices/irobot-roomba-v4.yaml`.
