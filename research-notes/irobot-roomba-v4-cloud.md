# iRobot Roomba V4 — cloud custom-authorizer research

## Scope and evidence

Static analysis of iRobot Home 7.18.0, plus independent public implementations.
The principal additions are the backend-issued custom-authorizer model, exact
WebSocket headers, deployment/response shapes and V4 command topic. No account,
robot or cloud session was used by this project.

Sources:

- `lvigilantecorreo-commits/roomba-v4`: public discovery/login, working custom
  authorizer, mission commands, shadow reads and refresh loop.
- `johnnyh1975/roombapy-prime` at
  `c867d89f92e812d5e3644d33c7cdd32276987848`: exact three-header transport,
  response-shape handling and topic builders.
- `samm-git/irobot-explore`: token claims, 256-byte server signature, MQTT
  topics and signed `aPKG` research.
- Native 7.18.0 service-discovery analysis: authoritative for the held app's
  top-level response fields.

## Security layers are separate

1. **Gigya password login.** The initial call has no session-secret `sig`; it
   uses the app API key and HTTPS and returns a session token/secret.
2. **Authenticated Gigya requests.** Valid non-anonymous sessions sign a
   canonical method/base URL/sorted query with HMAC-SHA1 keyed by the decoded
   session secret. Timestamps include the learned server offset.
3. **AWS SigV4.** `/v2/login` also returns temporary Cognito credentials for
   HTTPS APIs, with ordinary AWS4-HMAC-SHA256 and an execute-api scope. These
   credentials do not authenticate the custom-authorizer MQTT session.
4. **IoT custom authorizer.** The backend supplies `iot_token`,
   `iot_signature` and `iot_authorizer_name`. Native code copies those fields;
   it does not calculate them. Public evidence reports 256-byte signatures,
   but exact padding and rotation are unresolved. The separate RS256/PS256 JWT
   facility is not proof of this signature's algorithm.

## Login and response shapes

- Discover regional deployment data at `/v1/discover/endpoints`.
- Gigya `accounts.login` returns UID/signature/timestamp.
- `/v2/login` with the assertion and published app ID returns robot metadata,
  short-lived IoT fields and temporary Cognito credentials.
- Held app 7.18.0 exposes top-level IoT fields. Newer implementations request
  `multiple_authorizer_token_support: true` and iterate `connection_tokens`.
- Select the entry whose `devices` includes the BLID. The token's `clientid`
  claim must equal the MQTT client ID. roombapy-prime takes the first entry
  when none lists the robot, and reads `devices` as optional: it has confirmed
  the field only in replies for robots from before V4. The spec does the same,
  unless the token itself leaves the robot out. irobot-explore documents that a
  token is good only for the robots in its own `devices`, an object keyed by
  BLID.
- Clients that don't request the list read the same fields at the top level,
  where the client ID is `iot_clientid`.
- An entry names no deployment. The robot's own is `robots.<blid>.svcDeplId`.
  irobot-explore takes the broker, topic prefix, region and REST address from
  it, and roombapy-prime only the prefix. roombapy-prime reports a Combo 105
  that had moved to `v011` while `v007` was still the current deployment: it
  acknowledged commands under `v007`'s prefix and ignored them.
- Reported token lifetime is about 300 seconds, with refresh every 240 seconds.
  These are implementation timings, not a guaranteed server policy.

## WebSocket transport

Use the `mqttAts` of the robot's deployment on TLS port 443, ALPN `x-amzn-mqtt-ca`, path
`/mqtt` and keepalive 20 seconds. Send exactly:

```text
x-irobot-auth: <iot_token>
X-Amz-CustomAuthorizer-Name: <iot_authorizer_name>
X-Amz-CustomAuthorizer-Signature: <iot_signature>
```

Do not add `User-Agent`. Serialize connects with the same client ID and refresh
before expiry.

## Commands and reads

Mission commands go to `{irbtTopics}/things/{blid}/cmd` with
`{"command":...,"time":...,"initiator":"localApp"}`. `v011-irbthbu` is an
observed deployment prefix, not a constant.

Confirmed public command vocabulary: `start`, `pause`, `stop`, `resume`,
`dock`, `find`, `evac`, `reset` and `StartOnDemandOta`. Reset is a soft reset;
OTA is an advanced vendor operation.

Reads still use AWS shadows:

```text
$aws/things/{blid}/shadow/get
$aws/things/{blid}/shadow/update
$aws/things/{blid}/shadow/get/accepted
```

Do not publish mission commands to `shadow/update`. V4 sub-shadows include
`ro-currentstate`, `ro-stats`, `ro-configinfo`, `ro-services`, `rw-settings`,
`rw-software`, `rw-schedule` and `rw-constatus`.

## Legacy boundary

A 104 and a 105 refused local BLID/password MQTT on 8883. The HOME-button password
disclosure and one-local-client model do not apply, and an answer to the legacy
UDP discovery proves nothing. The metadata's legacy `password` is not a V4 cloud
MQTT password. On a 705 Vac, one project got basic commands through 8883 with it
and a changed TLS library (irobot-explore, 2026-08). No local-only path is known.

## Open questions

- Server-side signature algorithm/padding, canonical input and rotation.
- A fresh test-account capture of Gigya signing, SigV4 and the authorizer
  upgrade, redacted after validation.
- Exact model/firmware coverage and response-shape transitions.
- Map/room-cleaning, schedules and advanced settings.
- V4-specific factory reset and its effect on registration/tokens.
- Signed `aPKG` verification, rollback and power-loss recovery.
