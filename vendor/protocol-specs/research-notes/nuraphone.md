# Nura Nuraphone — Research Notes

Date researched: 2026-08-03. Researcher: BT-Classic audio swarm.
Updated 2026-11-18 with the original-Nuraphone firmware-606 findings and the
graduated [`nura-nuraphone` spec](../device-specs/devices/nura-nuraphone.yaml).
Updated 2026-12-01 with official Android offline-gate, storage-fallback and
local-profile-path boundaries.

## Verdict
**Viable locally with an existing key; fresh recovery has a cloud caveat.**
The original over-ear Nuraphone uses GAIA-derived framing over Bluetooth Classic
RFCOMM (standard SPP UUID, normally channel 1), encrypted with a per-device
16-byte AES key. Three independent open-source clients exist. Ongoing local
control is offline **once the device key is known**; fresh recovery uses Nura's
owner-authenticated backend relay. No public offline enrollment flow or
replacement backend was established. The graduated spec is source-derived and
untested here, not a live confirmation by this project.

This note no longer generalizes the original model's commands to NuraLoop,
NuraTrue, NuraBuds or Denon PerL. Firmware-606 evidence excludes audiometer/tone,
capsense/fit, destructive, other-model and unconfirmed commands.

## Cloud / company status
- Nura (Melbourne) **acquired by Denon (Masimo) April 2023; Nura-branded
  products discontinued shortly after** ([Wikipedia: Nura (company)](https://en.wikipedia.org/wiki/Nura_(company))).
  NuraNow subscription program ended. Company defunct 2023.
- Official app `com.nuraphone.android` still listed on Play (v4.5.4 observed
  2026), but is a dead product's app — expect delisting. Nura backend
  (key provisioning, account, hearing-profile sync) is at-risk; opennura and
  jura docs both warn "back up your key; if the backend dies an existing key
  still works but no new key can be recovered".
- Existing hearing-profile slots are stored on the headphone and can be
  read/selected locally within the firmware-606 confirmed subset. That does
  **not** establish offline profile creation, and Jura found the firmware-606
  audiometer result poll absent. Official Android static review also found local
  selection and a local delete path without an offline gate; their full UI/runtime
  outcome was not exercised. The spec still exposes no audiometer, tone, fit or
  profile-delete command, but does not claim all profile management fails offline.

## Companion app / APK provenance
- **Package**: `com.nuraphone.android` ("nura")
- **Version**: 4.5.4 (versionCode 1410), XAPK splits
- **Source**: apkeep, apk-pure
- **arm64 split SHA-256**: `cb520a2bfa6262f2c55565f294ce74ef2ca13037540e9d11a5b8d01cc1d33975`.
  The older retained armv7 artifact is a different architecture variant, not a
  byte-identical XAPK with a conflicting hash.
- Static analysis covered the Kotlin transport and Flutter/native layers; no
  vendor source tree or internal symbol names are reproduced here.

## Transport (from static analysis + community)
- Bluetooth Classic **SPP/RFCOMM, standard SPP UUID `00001101-0000-1000-8000-00805f9b34fb`**,
  insecure control socket. Community reports GAIA service on **RFCOMM channel 1**
  (opennura); resolve SDP rather than treating that as universal. The vendor iOS
  path uses BLE GATT instead and is outside the graduated Classic spec.
- Quirk (both opennura + jura document this): the headphone "serves the wrong
  Bluetooth channel while streaming audio" — drop the A2DP link first, open the
  control channel, then resume audio. This was not reproduced in the November pack.
- Other Nura product families exist in the app, but their command maps are not
  interchangeable with the original Nuraphone's.

## Protocol
- **GAIA-derived framing**: normal eight-byte and extended nine-byte headers,
  vendor 0x6872 and big-endian commands/lengths, with **no trailing CRC**. Do not
  append a generic GAIA checksum.
- **Crypto layer**: AES-128-GCM with the persistent device key, fresh 12-byte
  nonce, direct 16-byte counter blocks, direction bit and tag before ciphertext.
  It is not safe to feed the direct counter block to a generic API as a non-96-bit
  nonce. Challenge-response authentication repeats for each new session.
- Controls bounded by firmware-606 CONFIRMED evidence: battery, ANC/Social/off,
  immersion, existing profile/name reads and selection, personalised vs neutral
  sound, sleep timeout, button-map read, and hearing-signature read. Raw cable
  and EU-attenuation reads are retained without inferred semantics. No profile
  rename/delete, button remap, tone, fit or reset operation is exposed.
- A response timeout drops the entire session. Rebuild with a fresh nonce rather
  than letting a late response shift the AES counters.

## Prior community reverse engineering (strong)
- [CallumCarmicheal/Nura-Windows](https://github.com/CallumCarmicheal/Nura-Windows) —
  full NuraLib SDK (auth, RFCOMM encrypted session, key provisioning), Apache-2.0.
- [jamesy0ung/opennura](https://github.com/jamesy0ung/opennura) — macOS/iOS client;
  Nuraphone primary, other model support partial. GPLv3. Older opcode/storage
  claims require the corrections in the November findings and are not inherited.
- [RohitJacob/jura_ai](https://github.com/RohitJacob/jura_ai) — macOS fork adding
  on-Mac key recovery via Nura backend relay and firmware-606 command status. GPLv3.

## One-time cloud dependency (explicit)
Fresh recovery needs the device key from Nura's owner-authenticated backend relay
or an owner-authorized export from a previously paired phone. Current backend
success is not independently confirmed. **After a valid key is saved, ongoing
local control is offline.** A second-hand unit without a usable key or backend
access has no established fresh offline enrollment path.

Official Android 4.5.4 adds two client-side gates to its own normal offline path:

- Server-set token expiry controls whether offline mode is offered; it must be in
  the future with a persisted user and required auth fields.
- A new offline connection requires `difference.inDays <= 30` from the stored
  last-online value. Rejection starts at exactly `31 × 24 hours`, not immediately
  after 30 days: `31 × 24 hours - 1 microsecond` still truncates to 30 days and is
  accepted. Future timestamps pass.

The last-online value is written after the server exchange and key write but
before headset challenge/GMAC authentication succeeds, so it is not a verified
successful-connection timestamp. Neither gate is a demonstrated active-session
timer or firmware lease. The reviewed Nura-Windows local-connect path does not
evaluate these official-app gates; that does not erase its separate NuraNow
provisioning-refresh policy.

Key storage and owner export:

- Official Android normally stores the key and last-online value as hex/text in
  Keystore-backed encrypted preferences, which are non-portable and not an owner
  export. No offline extraction was performed.
- A rare exception path can write/read the key in separate ordinary plaintext
  SharedPreferences. Attempted secure-storage deletion does not clear that file,
  so a prior plaintext fallback may survive and remain usable. Trigger frequency,
  deletion success and restore behavior are unknown; this is not a portable
  storage promise.
- Prefer reviewed third-party export of your own key while provisioning remains
  available rather than relying on preference backup/restore. Current OpenNura
  can write keys and auth tokens into a mode-0600 JSON config instead of keeping
  them only in Keychain. Nura-Windows also uses JSON and can log secrets at
  Debug/Trace levels; Jura uses one Keychain item. Treat the plaintext fallback,
  every config, export and debug log as sensitive and keep normal logs at
  Information or higher.

## Safety
- Both community projects warn about possible sudden loud output while
  experimenting. Test sound-changing commands attended, off-head with in-ear tips
  out, and stop after any loud or unusual noise. The graduated spec exposes no
  audiometer/tone operations.

## Remaining work
1. Confirm key/bond behavior across factory reset and whether the backend still
   issues a key for the owner's unit; do not invent an offline re-keying route.
2. Revalidate each command on firmware other than 606 and resolve the disputed
   immersion triplets without probing other-model opcodes.
3. Capture the original model's SDP/A2DP behavior and document the separate iOS
   BLE transport before claiming it as an independent-client alternative.
