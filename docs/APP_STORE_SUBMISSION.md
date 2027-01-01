# App Store submission runbook

iOS submission for **Liberated Bread** — `ca.pigscanfly.liberatedbread`. App ID
owner: **Pigs Can Fly Labs LLC — Team ID `GQ358PSWM3`** (the `ca.pigscanfly.*`
bundle belongs to this org team).

> ✅ **Steps 1-4 are done** (2026-12-18): the multicast grant, the Apple
> Distribution certificate for `GQ358PSWM3` in the release Mac's login
> keychain, the App Store Connect record (app id `6807332977`), and the
> `Liberated Bread App Store` profile carrying multicast. An App Store Connect
> API team key is on the release Mac under `~/.appstoreconnect/private_keys/`.
> They stay below for a new Mac, an expired certificate or a regenerated
> profile.

`./scripts/release-apple.sh` drives Steps 5-9 and stops wherever a person has
to act; this file is what it refers to. The first upload attempt (0.0.3,
2026-12-20) was refused over export compliance: see Step 6.

> **Before you press submit:** the things only a person can do or decide,
> for both stores, are gathered in one list at the top of
> [RELEASE.md](RELEASE.md#before-you-press-submit). The owner's decisions
> of 2026-12-30 are written into this runbook where they apply: the Brother
> accessory protocol is [not declared yet](#brother-mfi-not-declared-yet),
> the encryption answer is recorded in Step 6, the version is whatever the
> release script sets, and a build goes to a
> [public TestFlight beta](RELEASE.md#public-betas) before App Review.

---

## Ready in the repo (done + validated)

- **Export-compliance key** — `ios/Runner/Info.plist` declares
  `ITSAppUsesNonExemptEncryption = false`, the owner's recorded decision
  (Step 6): everything in the build is a published algorithm. Step 6 also
  has the France territory item to check in App Store Connect. `true` with no
  `ITSEncryptionExportComplianceCode` is rejected at upload with
  `409 Invalid Export Compliance Code` (0.0.3, 2026-12-20).
- **Privacy manifest ships** — `PrivacyInfo.xcprivacy` is wired into the Runner
  target (Copy Bundle Resources) and was confirmed inside the built `.app`.
- **App Store ExportOptions** — `ios/ExportOptions-appstore.plist`
  (`method=app-store-connect`, `teamID=GQ358PSWM3` [Pigs Can Fly Labs LLC],
  profile name `"Liberated Bread App Store"`).
- **Usage strings** for Bluetooth, Local Network, Location (when in use),
  Camera, Photos (read, and add-only), and Microphone are present, with
  `NSBonjourServices` in sync with the specs;
  `test/platform/ios_info_plist_test.dart` and `scripts/verify_ios_app.sh`
  pin them between them. The plist does not declare
  `UISupportedExternalAccessoryProtocols`
  ([Brother MFi: not declared yet](#brother-mfi-not-declared-yet)).
- **First-launch Terms gate** links the disclaimer + privacy URLs and states the
  app is independent and unofficial. Deliberately does NOT say "experimental" or
  "beta": Guideline 2.2 rejects demos and betas, and reviewers act on that
  wording wherever they see it — first-run screen, screenshots, description.
- **Icons** — full set incl. the 1024 marketing icon (RGB, no alpha).
- **Build stamp** — `./scripts/release.sh ios` (Step 5) stamps
  `git describe` into the app, so Diagnostics and every copied bug report name
  the exact commit. A bare `flutter build ipa` ships as `dev build`. See
  [RELEASE.md](RELEASE.md).
- **Marketing version** is the `X.Y.Z` in `pubspec.yaml`'s `version:` line,
  which the release script sets when it cuts the tag; nothing in this file
  fixes it. Left alone, the script takes the next patch after the highest
  tag; `--new-tag X.Y.Z` picks another
  ([RELEASE.md](RELEASE.md#the-guided-scripts)). A 0.x number is not a
  rejection reason by itself; what reads as a beta under Guideline 2.2 is
  "early"/"preview"/"not yet tried" wording, and a 0.x version next to such
  wording makes it worse. The **build number** (`CFBundleVersion`) must rise
  on every upload;
  `./scripts/release.sh ios` sets it from the clock, so the pubspec `+N` is
  ignored and needs no bump (see the note in Step 5 and
  [RELEASE.md](RELEASE.md)).

**On-Mac validation (Mac Mini, Xcode 26.3 / Flutter 3.44.8):**
- `flutter build ios --release --no-codesign` → builds clean (Runner.app 38.5 MB);
  Rust FFI links via cargokit (arm64 iOS, ~2174 symbols); `PrivacyInfo.xcprivacy`
  and `ITSAppUsesNonExemptEncryption=false` present in the built bundle.
- App **runs** on an iOS 26.3 Simulator (see the on-Mac test results at the
  bottom of this file).

Steps 1–4 (code signing) are done. What remains before submission is Steps
5–9, with the public beta between Steps 5 and 9, and the list in
[RELEASE.md](RELEASE.md#before-you-press-submit).

---

## App ID capabilities — what to enable, now vs later

When you **Register an App ID** (Explicit, `ca.pigscanfly.liberatedbread`), enable
**none** of the capabilities in that list. The app's one special entitlement,
**Multicast Networking**, is *not* in the list — it's request-gated (Step 1) and
appears only after Apple grants it. Everything else the app does on iOS today —
Bluetooth, mDNS/SSDP discovery, viewing a Wi-Fi camera's MJPEG feed in local mode
— uses **Info.plist** keys (usage strings + `NSBonjourServices`) + multicast, not
App-ID capabilities.

Capabilities are not a one-time decision: you can enable more on the App ID
later and regenerate the profile in minutes (only multicast is slow). A natural
moment to add any future ones is when you enable **Multicast Networking** on the
App ID after its grant (you're regenerating the profile then anyway).

**Realistic future capabilities for this app** (add when the feature actually
ships; keep them OUT of `Runner.entitlements` until then, or App Review will ask
why an unused entitlement is present):

- **Access Wi-Fi Information** + **Hotspot** (Hotspot Configuration) — *only* if
  you add **iOS onboarding of a new Wi-Fi device via its own SoftAP** (e.g.
  getting a Wi-Fi camera onto the network the first time). Note two iOS realities:
  (1) *using* a Wi-Fi device already on the LAN needs neither — that's plain LAN
  HTTP, already covered; (2) iOS has **no public API to list nearby SSIDs**, so
  the Android scan-and-match flow (`WifiNetworkScanner`, `visibleSsids()`) is
  inert on iOS — an iOS onboarding flow must *join a known SSID/prefix* via
  `NEHotspotConfiguration` (Hotspot) and read the *current* SSID via
  `CNCopyCurrentNetworkInfo` (Access Wi-Fi Information).
- **In-App Purchase** — if you monetize (paid spec packs / remove ads).
- **Associated Domains** — if liberatedbread.com should deep-link into the app.
- **Push Notifications** — only with a backend doing remote push (local
  notifications need no capability).

**Do NOT enable** (common misfires for a "controls home devices" app): HomeKit,
Matter/Thread/Media Device Discovery (the app uses its own BLE/LAN protocols, not
Apple's ecosystem); Network Extensions / Custom Network Protocol / Multipath /
Personal VPN (those are VPN/filter/system-network providers, not app sockets);
Wireless Accessory Configuration (needs MFi); Wi-Fi Aware; iCloud / App Groups /
Sign In with Apple. Background BLE is not here anyway — it's an Info.plist
`UIBackgroundModes` (`bluetooth-central`) key, only if you need BLE with the
screen off.

---

## Step 1 — File the multicast entitlement request  ✅ *(granted — the development profile carries the entitlement)*

The app's Wi-Fi discovery (mDNS + SSDP) needs `com.apple.developer.networking.multicast`.
It's declared in `ios/Runner/Runner.entitlements`, but Apple grants it by manual
review, and a signed distribution build **fails to sign** until it's granted and
baked into the App Store profile (Step 4).

1. Go to https://developer.apple.com/contact/request/networking-multicast
2. Describe the use: *"The app discovers the user's own local smart-home / IoT
   devices on their LAN via mDNS (Bonjour) and SSDP, to let them control those
   devices directly without a cloud account."*
3. When granted: in the Developer portal, edit the App ID
   `ca.pigscanfly.liberatedbread` and enable **Multicast Networking**, then
   regenerate the distribution profile (Step 4) so it includes the entitlement.

*(Fallback if the grant is denied/slow and you must ship: remove the multicast
line from `Runner.entitlements` to ship a BLE-only build — Wi-Fi discovery is
then dead at runtime; re-add in the next version.)*

## Step 2 — Apple **Distribution** certificate

Create an **Apple Distribution** cert **under Pigs Can Fly Labs LLC
(GQ358PSWM3)**:
Xcode ▸ **Settings ▸ Accounts** ▸ select the *Pigs Can Fly Labs LLC* team ▸
**Manage Certificates ▸ + ▸ Apple Distribution**. (Or developer.apple.com ▸
Certificates, with the LLC team selected top-right.)

## Step 3 — App Store Connect app record

App Store Connect ▸ **Apps ▸ + ▸ New App**:
- Platform iOS, Bundle ID `ca.pigscanfly.liberatedbread` (register it under
  Identifiers first if it isn't listed).
- Name: **Liberated Bread** · Primary language: English (U.S.) · SKU:
  `liberatedbread-ios` (any unique string).

## Step 4 — App Store distribution provisioning profile

<https://developer.apple.com/account/resources/profiles/list> (**Profiles**, not
Identifiers: the App ID under Identifiers is not a profile) ▸ **+ ▸ App Store
Connect** distribution, for the
bundle id, using the Step-2 cert, **including the multicast entitlement** (needs
Step 1 granted). Name it `Liberated Bread App Store` to match
`ExportOptions-appstore.plist` (or rename that string): the export finds it by
that exact name, and a correct profile under any other name counts as missing.
Download it onto the
build Mac, or let Xcode manage it. The Step-2 certificate and its private key
belong in the login keychain; Xcode manages the provisioning profile separately.

## Brother MFi: not declared yet

**Decided by the owner, 2026-12-30: the Brother accessory protocol is out of
the build until Brother issues a PPID.**

Brother's Bluetooth Classic label printers (P-touch Cube, QL-1110NWB) are
Apple-certified (MFi) accessories. iOS opens a Classic connection to one
only for an app whose `Info.plist` lists the maker's protocol string under
`UISupportedExternalAccessoryProtocols`; Brother's is `com.brother.ptcbp`.
Brother's developer pages (its iOS SDK getting-started guide and its *MFi
Approval* page, read 2026-12-30) say an App Store app for those printers
needs a **PPID** (Product Plan ID) that Brother issues, entered in the
review notes, and developer-forum threads show App Review holding a
submission until the PPID is in the notes or the key is gone. We do not
have a PPID, so the key is not declared.

What the tree does without it:

- `ios/Runner/Info.plist` has no `UISupportedExternalAccessoryProtocols`
  key. A comment stands in its place with these same steps.
  `test/platform/ios_external_accessory_test.dart` fails if the key comes
  back without the rest.
- On iPhone and iPad the "Bluetooth label printers" card on the Nearby tab
  has no button and reads "Brother label printers that use Bluetooth
  Classic are not available on iPhone or iPad yet." The page of such a
  printer, if one is opened some other way (one saved by an earlier build),
  says the same and has no pairing button. Every other label
  printer is unaffected, and so are Android and Linux. Keep that card out
  of the store screenshots (Step 8).
- `ExternalAccessoryHandler` stays in `ios/Runner/AppDelegate.swift` so
  that it comes back with the key, and `import ExternalAccessory` with it.
  We found nothing that makes linking the framework without the key a
  review matter: the key is what declares an MFi accessory, and a build
  without it declares none.
  `AppDelegate` does not start the handler while no protocol is declared,
  so the running app never calls the framework.
- The review notes say nothing about MFi ([RELEASE.md § Review](RELEASE.md#review)).

To get the PPID and bring the feature back:

1. Apply at Brother's MFi approval portal, on its developer site, giving
   the bundle id `ca.pigscanfly.liberatedbread` and the printer models
   supported (P-touch Cube family, QL-1110NWB). Brother's process is
   written for apps built on its SDK and this app has its own
   implementation, so Brother may ask about that or decline; weeks were
   reported for an answer.
2. When the PPID arrives, put it in App Store Connect → **App Review
   Information** → **Notes**: "MFi PPID: … (Brother P-touch and QL label
   printers, protocol `com.brother.ptcbp`)".
3. Restore, in one commit:
   - `ios/Runner/Info.plist`: the `UISupportedExternalAccessoryProtocols`
     key and its one-string array, in place of the comment (the comment
     quotes them);
   - `lib/services/external_accessory_spp_service.dart`:
     `brotherAccessoryDeclared` to `true`. That alone gives iOS the
     certified-accessory service and the card its button again;
   - `test/platform/ios_external_accessory_test.dart`: turn the first group
     round, to pin the key with exactly that string and the flag as `true`;
   - `test/widgets/certified_accessories_card_test.dart`: the "is told so"
     case goes when `brotherClassicNotOnIos` does;
   - `CHANGELOG.md`: a line under Unreleased;
   - this section, the MFi line in [RELEASE.md § Review](RELEASE.md#review)
     and Step 9 A.6 below.
4. The iAP2 session has never been run against a printer
   (`ExternalAccessorySppService` says so). Try one from TestFlight before
   that build goes to review.

## Step 5 — Build, upload and test the signed IPA (on the Mac)

`./scripts/release-apple.sh` does this step, and Steps 6–9's waits, from
start to finish, prompting where App Store Connect needs a person (see
[RELEASE.md](RELEASE.md#the-guided-scripts)). With an App Store Connect API
key it also waits for processing, adds the build to TestFlight, selects it on
the version, sets What's New, submits and releases through the API
([RELEASE.md § Store APIs](RELEASE.md#store-apis)); `--ci-build` builds and
signs the IPA in GitHub Actions instead of on the Mac. The manual route
follows.

Use the clean release worktree and build flow in
[RELEASE.md](RELEASE.md#2-create-and-test-a-clean-worktree) Steps 2–4. Do not
clone `main` and build its moving tip; `release.sh` requires an exact tag whose
version matches `pubspec.yaml`:

```sh
# release.sh puts the repo-managed SDK (~/.flutter-sdk, or FLUTTER_HOME) first
# on PATH and upgrades it to CI's pinned Flutter, so the SDK on PATH here is
# not the one that builds; ./scripts/setup.sh installs that SDK.
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:$PATH"
cd /path/to/liberatedbread-release-X.Y.Z
git describe --tags --exact-match   # must print the intended vX.Y.Z
test -z "$(git status --porcelain)"

# Preflight: without this declaration App Store Connect rejects the upload
# with ITMS-91053 for the Rust core's file-timestamp API use.
grep -q NSPrivacyAccessedAPICategoryFileTimestamp ios/Runner/PrivacyInfo.xcprivacy
flutter pub get --enforce-lockfile
./scripts/release.sh ios   # timestamp build number, App Store export plist,
                           # and the git-describe build stamp
./scripts/verify_ios_app.sh build/ios/ipa/*.ipa
```

**`--build-number` is not optional on a re-upload.** `release.sh` always
passes one (a UTC `YYYYMMDDHHMM` timestamp), so the pubspec `+N` is ignored.
Without it, a bare `flutter build ipa` takes `CFBundleVersion` from
`pubspec.yaml`'s `version: X.Y.Z+N` (`Info.plist` reads
`$(FLUTTER_BUILD_NUMBER)`), which nothing bumps. The first upload succeeds; the
second — a TestFlight build after a rejection, or the re-export once the
multicast entitlement is granted — is refused by App Store Connect for a
duplicate build number, and the refusal arrives by email after the upload, not
during it. Any monotonic value works; the script's timestamp needs no state.
`.github/workflows/ios-adhoc.yml` uses `github.run_number` for the same reason.

The build needs the Step-2 certificate and private key in the keychain, and the
Step-4 multicast-bearing profile available to Xcode. After
`verify_ios_app.sh` passes, push the release tag as in
[RELEASE.md](RELEASE.md#5-publish-the-tag-and-upload-to-closed-testing) Step 5.

### Upload the IPA to App Store Connect

The recommended route is **Transporter**, not the App Store Connect web UI:

1. Install and open **Transporter** from the Mac App Store. Sign in with an Apple
   ID that has access to **Pigs Can Fly Labs LLC (`GQ358PSWM3`)**.
2. Choose **Add App**, select `build/ios/ipa/*.ipa`, and choose **Deliver**.
   Transporter uploads that exact IPA to App Store Connect; it does not submit or
   publish it.
3. Open [App Store Connect](https://appstoreconnect.apple.com/) → **Apps** →
   **Liberated Bread** → **TestFlight**. Wait for Apple's processing-complete
   email; the build cannot be tested until processing finishes.

The command-line alternative uploads the same IPA using an App Store Connect API
key stored at `~/.appstoreconnect/private_keys/AuthKey_<KEYID>.p8`:

```sh
export ASC_KEY_ID="PASTE_THE_KEY_ID"
export ASC_ISSUER_UUID="PASTE_THE_ISSUER_UUID"
xcrun altool --upload-app -f build/ios/ipa/*.ipa -t ios \
  --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_UUID"
```

To obtain those values, open App Store Connect → **Users and Access** →
**Integrations** → **App Store Connect API** → **Team Keys**. Someone with
permission to manage team keys may need to create the key first. A key with
**Developer** access can upload builds. The page shows the **key ID** and
**issuer ID**; Apple offers the `.p8` private-key download only once. Store it at
the path above with owner-only access, and never commit it, paste it into the
runbook, or print its contents into CI logs.

### Closed-test the uploaded build

1. Under **TestFlight**, create or open an **Internal Testing** group and add the
   processed build to it. If Apple marks the build **Missing Compliance**, answer
   the export-compliance questions in Step 6 first. Internal testers need no
   review, so this is the first check of every build.
2. Internal testers must already be App Store Connect users with access to this
   app. Add them under **Users and Access**, then add them to the internal group.
   Anyone outside the Apple team joins through the public beta below.
3. On each iPhone, install Apple's **TestFlight** app, accept the invitation, and
   install the selected build. This is the installation path for an App Store
   distribution IPA; it is not an ad-hoc IPA that can be sideloaded directly.
4. Complete the real-phone checklist in
   [RELEASE.md](RELEASE.md#6-validate-the-exact-store-artifacts) Step 6. Passing
   TestFlight testing still does **not** publish the app: Step 9 selects this
   same build for App Review and public release.

### Open the public beta

Once the internal check passes, the same build goes to an external
TestFlight group with a public link, and stays there for real-device use
before Step 9. The console steps, what to put in the Beta App Review
fields and how long to leave it are in
[RELEASE.md § Public betas](RELEASE.md#public-betas); they are not repeated
here. Two things from this runbook apply to it: the build must be past
**Missing Compliance** (Step 6) before it can be submitted to TestFlight
App Review, and the notes for that review are the ones in
[RELEASE.md § Review](RELEASE.md#review).

### If the build or invitation does not appear

- Check that Transporter finished **Deliver**, that you are viewing the Pigs Can
  Fly Labs LLC team, and that the IPA's bundle id is
  `ca.pigscanfly.liberatedbread`. Then wait for Apple's processing email; a build
  cannot be assigned to testers before processing completes.
- Check the email for an upload or processing rejection. A duplicate
  `CFBundleVersion` is reported there rather than by a usable new TestFlight
  build. Rebuild the unchanged source with a higher build number; do not select
  an older build or overwrite the tag. See RELEASE.md Step 5 about timestamp
  resolution.
- **Missing Compliance** means the build exists but needs Step 6's answers, not
  that the upload vanished. For a missing invitation, confirm the tester belongs
  to the group and that this specific build is assigned to that group.
- If processing fails, use Apple's message to fix the signing or package issue,
  rerun `verify_ios_app.sh`, and upload a higher build number. Do not submit a
  different, untested build to App Review just to keep moving.

## Step 6 — Export-compliance questionnaire (when App Store Connect asks)

App Store Connect can request these answers while processing a TestFlight build
as well as during App Store submission; do not wait until Step 9 if it is
blocking testers.

### The recorded decision

**`ITSAppUsesNonExemptEncryption` stays `false`.** Decided by the owner,
2026-12-30:

- every scheme in the iOS build is a public, published algorithm. XOR
  under a fixed, repeating or running key is a textbook operation with
  nothing proprietary or secret about it, and the keys and constants are
  written down in the public device specs;
- everything else is a standard published primitive (AES in ECB, CBC, CTR,
  CCM and GCM modes, CMAC, SHA, MD5, HMAC, PBKDF2, SRP-6a, ECDH and EC-JPAKE
  on P-256, RSA), used the way a device maker's protocol arranges it. A
  maker choosing the order of standard primitives does not make a new
  algorithm.

That matches the definition Apple's *Overview of export compliance* page
gives (read 2026-12-30): non-standard cryptography is "proprietary or
unpublished cryptographic functionality", meaning algorithms or protocols
that no recognised standards body has adopted and that "haven't otherwise
been published". Nothing in the build is unpublished.

So the answers are the ones under [The answers](#the-answers) below, the
`Info.plist` key needs no compliance code, and the annual self-classification
email at the bottom of this file is the only filing.

### What the iOS binary contains

The crypto the app links is listed with its reasons in `rust/Cargo.toml`
(and `crypto` in `pubspec.yaml`). It is implemented in the Rust core and a
few Dart hashes, not taken from iOS, which is what the France item below is
about.

Schemes a device maker arranged, which the app reproduces to talk to that
maker's device, and the published algorithm each one is:

| Scheme | File | Published algorithm | In the iOS build |
| --- | --- | --- | --- |
| TP-Link Kasa | `rust/src/protocol/kasa.rs` | XOR autokey: each byte XORed with the previous output byte, starting from the fixed byte 0xAB. A textbook autokey cipher; the file itself calls it obfuscation | yes |
| UV-17Pro radio family, RT-950 Pro | `rust/src/protocol/radio/uv17pro.rs` | repeating-key XOR over the programming stream, with a four-byte key written in the file. The RT-950 Pro's transport reuses it and adds no cipher | yes |
| Hunter NODE-BT | `rust/src/protocol/hunter_node.rs` | XOR: to log in, the owner's PIN XORed with the controller's challenge, each byte then XORed with a constant. Every message after is plain JSON | yes |
| Magic Display / AiTURE (`cdbwsoft_ecb`) | `rust/src/protocol/cdbwsoft_ecb.rs` | AES-128-ECB (FIPS 197, NIST SP 800-38A), one block per packet, under a static key published in the device spec | yes |
| Casambi | `rust/src/protocol/casambi.rs` | ECDH on P-256 (NIST SP 800-56A), AES-128-CTR (SP 800-38A) and AES-CMAC (RFC 4493), in the order Casambi's handshake and packets use them | yes |
| Wyze local light API | `rust/src/protocol/wyze_mesh.rs` | AES-128-CBC (SP 800-38A). Only the bytes that fill the last block are Wyze's own (always 0x05) | yes |
| Easee | `rust/src/protocol/ble_session/easee.rs` | EC-JPAKE (RFC 8236) on P-256, SHA-256 and AES-256-GCM (SP 800-38D) | yes |
| Orbit B-hyve | `rust/src/protocol/ble_session/bhyve.rs` | AES-128 in counter mode (SP 800-38A) | yes |
| Rabbit Air (LAN UDP and BLE) | `rust/src/protocol/rabbit_air.rs`, `rust/src/protocol/rabbit_air_ble.rs` | AES-128-CBC with PKCS#7 padding (SP 800-38A) under the device's 16-byte user key, with a fresh random 16-byte IV per message carried after the ciphertext | yes |
| Wemo SoftAP setup | `rust/src/protocol/wemo_setup.rs` | MD5 (RFC 1321) over the device key material and salt to derive the 16-byte key, then AES-128-CBC with PKCS#7 padding (SP 800-38A), transcribed from the spec's public test vectors | yes |
| Philips air purifier (encrypted CoAP) | `rust/src/protocol/philips_air.rs` | MD5 (RFC 1321) key/IV derivation, AES-128-CBC/PKCS7 (SP 800-38A), SHA-256 (FIPS 180-4) envelope digest | yes |
| Tuya LAN control and discovery | `rust/src/protocol/tuya_control.rs`, `rust/src/protocol/tuya.rs` | AES-128-ECB with PKCS#7 padding (FIPS 197, SP 800-38A); HMAC-SHA-256 (RFC 2104) for protocol 3.4; the discovery broadcast key is MD5("yGAdlopoPVldABfn"), the fixed key published in every open Tuya client | yes |
| Mattel MPID (Fisher-Price Lumalou) | `rust/src/protocol/mattel_mpid.rs` | ECDH on P-256 (NIST SP 800-56A), a 100-round AES-128-CTR stretch of the shared X coordinate (SP 800-38A), and AES-128-CTR per frame | yes |
| Apple AirPort ACP | `rust/src/protocol/apple_acp.rs` | SRP-6a (RFC 5054, SHA-1), PBKDF2-HMAC-SHA1 (RFC 8018), AES-128-CTR (SP 800-38A), and a fixed-key XOR header keystream | yes |
| IKEA TRÅDFRI gateway (CoAP/DTLS) | `rust/src/protocol/dtls_psk.rs`, `rust/src/protocol/tradfri.rs` | DTLS 1.2 PSK with AES-128-CCM-8 (RFC 6347, RFC 4279, RFC 6655), SHA-256 and HMAC-SHA-256 (FIPS 180-4, RFC 2104) | yes |
| Android TV Remote v2 | `rust/src/protocol/android_tv.rs` | RSA-2048 self-signed certificate signed with SHA-256 and PKCS#1 v1.5 (RFC 8017), used as a TLS client certificate; TLS itself is Dart's BoringSSL | yes |
| Enphase Envoy (XBee 3) | `rust/src/protocol/enphase.rs` | SRP-6a (RFC 5054, SHA-256) and AES-256-CTR (SP 800-38A) | yes |
| PAX 3 / Era | `rust/src/protocol/pax.rs` | AES-128-ECB key derivation and AES-128-OFB (FIPS 197, SP 800-38A) | yes |
| eufyMake E1 (cloud and local frames, cloud sign-in) | `rust/src/protocol/eufy_frame.rs`, `rust/src/api/eufy_api.rs` | ECDH on P-256 (SP 800-56A) + AES-256-CBC/PKCS7 (SP 800-38A) for the account password; E1 frames are AES-256-CBC/PKCS7 under the printer's key and the spec's fixed IV | yes |
| Spec-declared static-key commands (`static_ecb`: ideal-led, magic-display, shining-glasses, shining-mask) | `rust/src/protocol/static_ecb.rs` | AES-128-ECB (FIPS 197, SP 800-38A) under a static key published in the device spec; the same primitive as the Magic Display row, in the generic spec-driven encoder | yes |
| Dyson local MQTT credential derivation | `rust/src/api/device_api.rs` | base64 of SHA-512 (FIPS 180-4) over the sticker password, as the spec's `derivation: base64_sha512` states | yes |
| Dart-side protocol hashes | `lib/services/ecp2_control_service.dart`, `lib/services/eufy_cloud_service.dart` | ECP2 SHA-1 (RFC 3174) challenge-response over a published client-id transform; eufy `Gtoken` MD5 (RFC 1321) | yes |
| GE Cync (Telink mesh) | `rust/src/protocol/ble_session/telink.rs` | AES-128 underneath, with Telink's own sign-in, key derivation and packet sealing | **no**: `rust/src/protocol/ble_session/mod.rs` compiles it out with `#[cfg(not(target_os = "ios"))]`, so it is no part of this answer |

Checksums and digests used for framing or integrity (CRC-8, CRC-32,
Adler-32, XOR check bytes, and the SHA-256 digests of image uploads) are not
ciphers and add no key or confidentiality scheme. The certificate pins in
`lib/services/tls_trust.dart` and `lib/services/hub_http_client.dart` are
SHA-256 digests of the peer certificate (FIPS 180-4), not an encryption
scheme of their own.

Review every new entry in `rust/Cargo.toml`, and every new protocol module
that hides or seals bytes, against this table, and add a row naming the
published algorithm. A scheme that has no such name, a maker's secret cipher
that is published nowhere, is the case the last section of this step is for
(and the rule in [AGENTS.md](../AGENTS.md)). Bringing GE Cync to iOS means
giving its row the same look first.

### France

A console item, not an open decision. Apple's *Export compliance
documentation for encryption* reference page (read 2026-12-30) asks nothing
of an app whose standard algorithms are its own implementation, as this
app's are, except a French encryption declaration, and that only "if you're
distributing your app on the App Store in France". So one of these two is
true at every submission:

- [ ] In App Store Connect → **Pricing and Availability**, France is not
      among the territories (Step 9 A.3). This is the state the `false` in
      `Info.plist` describes, and nothing else is needed; or
- [ ] France is ticked, and the French declaration has been obtained and
      uploaded under **App Information → App Encryption Documentation**,
      with `ITSAppUsesNonExemptEncryption` set to `true` and the
      `ITSEncryptionExportComplianceCode` Apple then issues added beside it.

Nothing checks this at upload, so look at the territory list each time.

### The answers

When prompted: **Yes**, uses encryption → **standard
algorithms** (AES-128/256, RSA-2048, ECDH P-256, SRP-6a, SHA-1/SHA-2, MD5,
PBKDF2, HMAC) → **qualifies for exemption** under EAR **740.17(b)(1)**
(mass-market,
self-classification; no CCATS/compliance code). Apple asks for documentation, and
issues a code that must go in `Info.plist` as
`ITSEncryptionExportComplianceCode` with the key set to `true`, only if the app
is made available in France; until then the key stays `false`. Then file the **annual**
self-classification report — a once-a-year email (template at the bottom) to
`crypt@bis.doc.gov` and `enc@nsa.gov`. Set a yearly calendar reminder.

### If a genuinely proprietary scheme is ever added

A cipher, KDF or key agreement that is secret or published nowhere (not
XOR, and not a published primitive in a maker's arrangement, which the
decision above covers) changes the filing. Before the build that ships it:

1. Re-answer the App Store Connect encryption questionnaire (App Information
   → App Encryption Documentation), selecting the proprietary / non-standard
   option rather than "standard algorithms".
2. Upload whatever documentation Apple then asks for (it may include a BIS
   classification rather than self-classification, and a French encryption
   declaration if the app is distributed in France).
3. In `ios/Runner/Info.plist`, set `ITSAppUsesNonExemptEncryption` to `true`
   and add the `ITSEncryptionExportComplianceCode` Apple issues — `true`
   with no code is refused at upload (`409`, as 0.0.3 was).
4. Re-check that 740.17(b)(1) and ECCN 5D992.c still apply, and update the
   annual self-classification email template below to describe the new
   scheme.

Or leave the module out of the iOS build, as GE Cync's is.

## Step 7 — App Privacy (ASC ▸ App Privacy)

- **Privacy Policy URL:** `https://liberatedbread.com/privacy/` (matches the
  in-app link).
- **Data collection:** answer **"Data Collected"**, with exactly two types,
  each used for **App Functionality** only, **not** linked to the user's
  identity, and **not** used for tracking:
  - **Diagnostics ▸ Other Diagnostic Data**: the device or radio report a
    user chooses to send from the "unexpected services" / "unexpected
    response" banner (last bullet below);
  - **User Content ▸ Customer Support**: the optional note the user may type
    in that banner's details box, which travels with the report.

  Both are **user-initiated**: never sent in the background, shown verbatim
  before they are sent, and sent again only on another tap. The App
  Privacy form has no field for "optional" or "user-initiated", so say it in
  the description (Step 8) and the review notes (`docs/RELEASE.md`
  § Review), and make sure the privacy policy says it too.

  The rationale, which must match the description below and the comment in
  `ios/Runner/PrivacyInfo.xcprivacy` word for word in substance: no account
  is required, no analytics or advertising SDK is linked, and nothing about
  what the user controls is reported anywhere on its own. These are the
  connections the app opens beyond the user's own devices, every one
  optional or anonymous, and none but the last a collection of data by this
  app:
  - an anonymous GET for the promotional banner config;
  - a device-profile pack download, if the user installs one — from GitHub or
    a URL they enter (`lib/services/spec_pack_service.dart`);
  - the user's own Home Assistant server, if they configure it;
  - a one-time sign-in to iRobot's cloud, only if the user picks the account
    route for a robot vacuum instead of typing its details in by hand
    (`lib/services/irobot_cloud_service.dart`) — their vendor account
    credentials go to the vendor to read the robot's local password, which is
    what makes local control possible afterwards; the password is used once
    and not stored. Disclosed on the form that asks for them.
  - a one-time sign-in to eufyMake's (Anker's) cloud, only if the user picks
    the account route for a eufyMake printer
    (`lib/services/eufy_cloud_service.dart`) — their vendor account
    credentials go to the vendor to read each printer's keys; the account
    password is sealed with the vendor's own key, sent once, and not stored.
    Disclosed on the form that asks for them, the same as the iRobot route.
  - eufyMake's MQTT broker (`make-mqtt.ankermake.com`, or `-eu`), after that
    sign-in and only while a eufyMake E1 is on screen and was not reached on
    the local network (`lib/services/uv/e1_link.dart`; the local link is
    tried first). It is the user's own printer on their own
    account: the account id and email log in to the broker, and what crosses is
    the printer's status and the tasks the user starts. Disclosed on the same
    form.
  - a one-time sign-in to Casambi's cloud, only if the user picks that route
    for a Casambi light instead of typing the network's key in by hand
    (`lib/services/casambi_cloud_service.dart`) — the network's ID and
    password go to the vendor to read the network's key and the names of its
    lights, which is what makes control over Bluetooth possible afterwards;
    the password is used once and not stored. Disclosed on the form that asks
    for it.
  - a repeater search the user starts on the Radio tab ("Suggest channels near
    me"): the US state(s) or Canadian province(s) in range, worked out on the phone from one position,
    go to each directory the user has turned on — myGMRS (`api.mygmrs.com`,
    `lib/services/mygmrs_client.dart`) anonymously, and RepeaterBook
    (`www.repeaterbook.com`, `lib/services/repeaterbook_client.dart`) only
    once the user pastes their own access token, with that token. Saving the
    token checks it with RepeaterBook once. Coordinates never leave the
    phone; the last position is remembered on the phone only, rounded to
    about 1 km, until the user taps *Forget location*. Stated in the location
    purpose string.
  - a device report ("unexpected services" / "unexpected response"), only
    when the user taps the banner's Send report or Email only
    (`lib/widgets/unexpected_services_banner.dart`).
    Send report POSTs to `svc-reports.liberatedbread.com`, **our** server
    (backend: liberatedbread-web-django); if that fails, it offers the mail
    app addressed to `svc-reports@liberatedbread.com`. The payload is shown verbatim
    beforehand. It names the matched spec, the services it does not
    describe and/or the responses the app could not read (a Wi-Fi reply's
    key names only; at most 32 bytes of a BLE value that would not decode),
    the app version, the platform and, over BLE, the device's own
    advertised name, and carries no identifier
    (`lib/models/svc_report.dart`). A radio's report names its programming
    profile and what the radio answered (its ident, a reply header, an
    acknowledgement byte, a block address), never the radio's id, name or
    memory (`lib/services/radio_programmer.dart`). Anything the user types
    in the optional details box goes with it. The server keeps no IP
    address.

  Declared rather than claimed under Apple's *optional disclosure*
  exemption. That exemption fits in most respects: user-initiated,
  infrequent, clear about what is sent. But it also expects the user's name
  or account on the submission form, and this app has neither. Declaring is
  the answer that cannot be wrong. If the report ever carries an identifier
  or is linked to an account, the "Linked" answer changes with it.

  If App Review asks how the narrow answer squares with a sign-in form, the
  answer is the iRobot, eufyMake and Casambi bullets: the credentials are sent to the
  vendor, not to us, and no identifier leaves the device for this app's
  benefit.

  If App Review asks under Guideline 5.2.2 whether the app is permitted to
  use those services, the prepared answer is in
  [RELEASE.md § Review](RELEASE.md#review). It is an honest one: we have no
  agreement with the makers and hold no written permission, and the
  fallback is an iOS build without the account routes.

  If App Review asks how it squares with a location permission, the answer is
  the repeater bullet, and it is a decision, not an oversight (recorded in the
  manifest comment too): **no Location entry**. Apple counts data as collected
  when the developer or a third-party partner acting for the app can keep it
  beyond servicing the request. Precise location never leaves the phone. The
  state goes to a directory the user chose, with none of its code in the app
  and nothing sent to us; the token is the user's own credential for an
  account they already hold there. If either directory ever ships code in the
  app, or a request ever passes through a server of ours, answer Coarse
  Location (App Functionality, not linked, not tracking) instead, and change
  `NSPrivacyCollectedDataTypes` and its test in the same commit. Google Play's
  Data safety form is answered differently, on purpose — see
  `docs/RELEASE.md`.

## Step 8 — Listing metadata + screenshots (ASC)

Draft copy below — **review/edit before pasting**, especially brand names and the
safety wording. Then add screenshots for the required sizes. Google Play's
copy is the same text with Play's field limits, in
[RELEASE.md](RELEASE.md#play-listing-copy); change the two together.

**Microphone.** "Follow music with this phone" listens while its switch is on
and stops when the app goes to the background. Each piece of sound becomes a
loudness and a colour on the device and is dropped: nothing is stored or sent,
so there is no Audio Data entry to declare. The permission is asked for when
the switch is first turned on.

**Photo library, add only.** The share sheet offers "Save Image" for the PNG
print files the UV studio exports, and iOS ends the app there without
`NSPhotoLibraryAddUsageDescription`. The app writes a picture only when the
user picks that row and reads nothing back, so it changes no form answer.

If App Review asks about the **Export tokens & passwords** screen (settings
menu → `lib/screens/secrets_export_screen.dart`), it changes no form answer:
it reads what the app already holds and either copies it to the clipboard or
writes a scratch file and hands it to the system share sheet, where the user
alone chooses the destination. It opens no connection and sends nothing to us;
the scratch file lives in the cache directory and is swept on the next visit
and when the screen closes. Nothing is collected by this app — the user is
moving their own secrets off the device on purpose.

**Saved health readings** change no form answer either. The app keeps the
readings a health device or scale hands over on the phone, charts them, and
hands them to the system share sheet as a CSV file only when the user taps
Share. The file is written to the cache directory, which is not backed up, and
replaced by the next one. Nothing is sent to us.

**Screenshots** (Apple requires a 6.9" iPhone set, and a 13" iPad set because
the app runs on iPad). The walkthrough takes them from the app in mock mode:
```sh
xcrun simctl list devices available | grep -E 'Pro Max|iPad Pro 13'   # the two UDIDs
./scripts/e2e-walkthrough.sh --store --udid <iPhone Pro Max UDID> --out ~/lb-shots/iphone-6.9
./scripts/e2e-walkthrough.sh --store --udid <iPad Pro 13 UDID>    --out ~/lb-shots/ipad-13
```
`--store` hides the DEBUG and DEMO ribbons, pins the status bar to 9:41 and
writes JPEGs with no alpha channel (App Store Connect refuses PNGs that have
one) under `<out>/store/`. Upload a few real screens from there (the device
list, a control card, readings) — App Review dislikes empty placeholder shots.

Leave out any shot of the Nearby tab that shows the "Bluetooth label
printers" card: on iOS it says what is not available
([Brother MFi: not declared yet](#brother-mfi-not-declared-yet)), which is
no use in a listing.

Take them again for every submission, on the release commit: screenshots
have to show the app as it is. Any set taken before the current
`CHANGELOG.md` Unreleased section landed is out of date (the committed Play
set in `assets/promo/screenshots/` is from 2026-12-18). This is a step for
a person at the Mac; no script checks it.

## Step 9 — Create the App Store version, submit and release

TestFlight testing is not App Store submission. Use the same processed build,
but attach it to an App Store version and send that version through review.
Submission and release require **Account Holder**, **Admin**, or **App Manager**
access. A **Developer** can upload builds, but may not see the submission and
release controls; ask a role holder to complete this step rather than uploading
another build in the hope that the buttons appear.

### A. Prepare the version

1. Open [App Store Connect](https://appstoreconnect.apple.com/) → **Apps** →
   **Liberated Bread**. In the **App Store** section, open the existing
   **Prepare for Submission** version, or choose **+ Version** to create one.
2. Enter the marketing version: the `X.Y.Z` of the tag the build was made
   from, which is what `pubspec.yaml` says at that tag and what Diagnostics
   shows. Read it there, not from this file. Do not include the pubspec `+N`; the clock-derived integer is
   the separate **build number**, not the public App Store version.
3. Confirm Steps 6–8 are complete: export compliance, App Privacy, description,
   keywords, support/marketing URLs, screenshots and What's New. Under **Pricing
   and Availability**, set the app's price and destination territories.
   - [ ] **France is unticked**, unless Step 6's France paragraph has been
         followed to the end (the French declaration is uploaded).
   - [ ] **EU territories: trader status.** If any EU country is ticked,
         confirm in App Store Connect's Business section (Agreements, Tax,
         and Banking) that the account's Digital Services Act trader status
         is declared and verified. Apple's *Upcoming Requirements* page, read
         2026-12-30, says it does not accept submissions for the EU without
         it and removes apps that lack it. The app carries an affiliate
         banner, so the publisher is probably a trader; that is the account
         holder's declaration to make. Whether it is already made cannot be
         seen from the repository. Without it, untick the EU countries.
4. Set **Category** to **Utilities** (primary) and **Lifestyle** (secondary).
   Keep both outside Health & Fitness and Medical. Then complete the
   age-rating questionnaire, truthfully, and accept the rating it gives; do
   not aim for 4+. The questionnaire's wording was not read for the audit,
   so match these facts to what it asks:
   - **Medical or treatment information: infrequent**, not none. The app
     displays blood pressure, SpO₂, glucose, breath alcohol and similar
     readings from the user's own Bluetooth devices, some with reference
     ranges and a history, on those devices' screens only.
   - **Alcohol**: if asked, the app only shows and keeps a breathalyser's
     readings.
   - **Advertising**: if asked, yes: the app has a promotional banner with
     an affiliate link.
   - No violence, sexual content or gambling.
   - **Regulated medical device status.** Apple asks for this declaration
     (since 26 March 2026, per its developer news, read as a search summary)
     when a category is Health & Fitness or Medical, or when the medical
     answer above is "frequent". With the answers here it should not
     appear. If it does, answer **No**: the app is not a regulated medical
     device.
   - Apple's App Review page says that an app that works with medical
     hardware should be ready to provide the hardware's regulatory
     clearance. The app holds none, being the maker of none of it; the
     review-note sentence for that is in
     [RELEASE.md § Review](RELEASE.md#review). A reviewer may still ask.
     The health profiles stay in the iOS build (decided 2026-12-30), so
     have that sentence ready.
5. Scroll to **Build**, choose **Select Build**, and pick the exact build that
   passed TestFlight validation and was in the public beta. Check the displayed build number against the
   number recorded from `release.sh`; do not rebuild or select an older IPA.
6. Complete **App Review Information** with contact details, the review notes
   and the device demo video described in [RELEASE.md](RELEASE.md#review).
   Leave **Sign-in required** unticked. The build declares no MFi
   accessory protocol, so the notes carry no PPID and say nothing of MFi
   ([above](#brother-mfi-not-declared-yet)).
7. Under **Version Release**, choose:
   - **Manually release this version** — recommended for a controlled launch; or
   - automatic release, if Apple should publish as soon as the version is
     approved.

### B. Send it to App Review

1. Choose **Add for Review** at the top right and create a new submission (or add
   the version to an intentional existing draft). The status becomes **Ready for
   Review**; Apple has not received it yet.
2. Open the draft submission and choose **Submit for Review**. This second action
   is required. The status becomes **In Review**. See
   [Apple's submission guide](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app/)
   if the current console labels differ.
3. A metadata-only rejection can be corrected and resubmitted with the same
   build. If the code changes, follow RELEASE.md's new-version/new-tag rule and
   upload, closed-test and select the replacement build instead.

### C. Publish after approval

- For **manual release**, approval moves the version to **Pending Developer
  Release**. Open the App Store version and choose **Release This Version**.
  This is the action that makes the app public in the selected territories.
- For **automatic release**, Apple publishes the approved version without that
  final button.
- For a **later update**, App Store Connect also offers phased release for
  automatic updates. It is an update rollout option, not the initial app launch;
  the first public release uses the manual or automatic path above.

After public release, install from the App Store, check Diagnostics for the
release tag, and complete the release record in RELEASE.md Step 7.

## Step 10 — (optional, not blocking)

Deploy `banner.json` v2 to `https://liberatedbread.com/app/banner.json`.

---

## Paste-ready App Store Connect copy  *(DRAFT — review before use)*

**Name:** Liberated Bread
**Subtitle (≤30 chars):** Control your local devices
**Support URL:** https://liberatedbread.com/about/ (the page with the support
address; confirm it still has one)
**Marketing URL:** https://liberatedbread.com/
**Privacy Policy URL:** https://liberatedbread.com/privacy/

**Promotional text (≤170 chars):**
> Control the smart devices on your own network — directly over Bluetooth and
> Wi-Fi, with no account required. Open source.

**Description:**
> Liberated Bread is a universal remote for the devices on your own network. It
> talks to them directly — over Bluetooth Low Energy and your local Wi-Fi — with
> no account required, no cloud relay of ours, and nothing collected unless you
> choose to send it.
>
> It ships with a catalogue of device profiles and can discover and control a
> wide range of gear on your LAN, including smart plugs and bulbs, media players
> and TVs, air purifiers, robot vacuums, treadmills and walking pads, label
> printers, cameras, and more — plus a bridge to your own Home Assistant server.
>
> Privacy by design: when we can, we route commands locally, and nothing about
> them is reported to us on its own. We prioritize compatibility, so in some
> cases the app may use a device maker's cloud: one UV printer is controlled
> on your own network when your phone is on it, and through its maker's
> cloud, under your own account, when it is not. The app makes no account. The only
> connections it opens beyond your own devices are ones you can see and
> choose: an anonymous check for an in-app banner, downloading a
> device-profile pack if you install one, your own Home Assistant server if
> you configure it, and — if you pick the account route for a robot vacuum, a
> UV printer or a Bluetooth lighting network — a sign-in to its
> maker's cloud to read the password or key it needs. When you ask for radio
> channels near you, only the US state(s) or Canadian province(s) within your search radius go to the
> repeater directories you have turned on (myGMRS, and RepeaterBook with your
> own access token); your position stays on your phone. And if a device does
> something its profile doesn't describe, the app offers to send us a
> diagnostics report so we can fix the profile, with a note if you want to add
> one. The same goes for a radio that answers in a way its programming profile
> doesn't expect. It is only ever sent when you tap Send, it shows you exactly
> what it contains first, and it carries no addresses or identifiers, and no
> name you gave the device (a Bluetooth device's own advertised name is
> included).
>
> Health readings: Liberated Bread can show, and keep on your phone, the
> readings of a compatible Bluetooth device that you own, such as a blood
> pressure cuff, pulse oximeter, glucose meter, thermometer, scale or heart
> rate strap. That external device is required; the phone measures nothing
> itself. Liberated Bread is not a medical device and does not diagnose,
> treat, cure, or prevent any medical condition. Always consult a healthcare
> professional for medical advice, diagnosis, or treatment.
>
> This is independent, community-maintained software provided as-is. Please read the in-app terms and
> the disclaimer at https://liberatedbread.com/disclaimer/ before use — some
> supported devices (for example light-based beauty devices) can cause harm if
> used incorrectly; always follow the manufacturer's own safety guidance. Treat
> every reading and control with care, and do not rely on the app for anything
> safety-critical: a reading it shows is a personal log, never a basis for a
> medication dose, and an alarm's own buzzer, not a notification, is what warns
> you.

**Keywords (≤100 chars, comma-separated):**
> smart home,bluetooth,local network,LAN,IoT,device control,remote,home
> automation,ble,offline

**What's New (first version):**
> First release. Local control for Bluetooth and Wi-Fi devices on
> your own network.

For any later version the script drafts `notes-appstore.txt` from the
CHANGELOG section; rewrite it by hand
([RELEASE.md](RELEASE.md#before-you-press-submit)).

> ⚠️ Trademark check: the description lists device *categories*, not brand names,
> to avoid implying affiliation. If you add brand names for discoverability,
> confirm you're comfortable with Apple's third-party-trademark guidance first.

---

## Export-compliance annual self-classification email  *(send once a year)*

> To: crypt@bis.doc.gov, enc@nsa.gov
> Subject: Annual self-classification report — Liberated Bread (iOS)
>
> Please find our annual self-classification report under License Exception ENC,
> EAR 740.17(b)(1).
> - Manufacturer: Holden Karau
> - Product: Liberated Bread (iOS app, bundle id ca.pigscanfly.liberatedbread)
> - Item: mass-market mobile app using standard published encryption (AES,
>   RSA, ECDH, SRP-6a, SHA-1/SHA-2, MD5, PBKDF2, HMAC) for local device
>   interoperability. ECCN 5D992.c.
> - Availability: Apple App Store.
> (Adjust to the current BIS reporting format/spreadsheet before sending.)

---

## On-Mac test results

Run on the Mac Mini (Xcode 26.3, Flutter 3.44.8, Rust arm64, iOS 26.3 Simulator /
iPhone 16e). Summary: **the app builds, launches, and runs on iOS**.

> **Corrected 2026-09-03.** This section previously called every failure below
> environmental. Three of them were not, and saying so hid real bugs for a
> release cycle. A failure that only reproduces on one machine is not thereby
> environmental — it is a failure that only one machine is positioned to see,
> which is the opposite of harmless when that machine is the only one that
> builds for the platform you ship. The audit that found them is kept out of
> the repo; ask a maintainer for it.

- **iOS build:** `flutter build ios --release --no-codesign` ✅ — Runner.app
  38.5 MB; Rust FFI linked via cargokit; `PrivacyInfo.xcprivacy` +
  `ITSAppUsesNonExemptEncryption=false` present in the built bundle.
- **Runs on the Simulator:** ✅ launches to the first-run Terms gate (screenshot
  captured); the banner fetch fails gracefully offline as designed.
- **Integration tests on the iOS Simulator:**
  - ✅ `app_launch`, `mock_flow`, `error_flow`, `group_flow`, `native_core` — all pass.
  - ✅ `e2e_walkthrough` — 7/7, 30 screenshots (2026-09-16, iPhone 17
    simulator). It was 3 pass / 4 fail for a release cycle, and the cause was
    the test, not the environment: four steps pumped `LiberatedBreadApp`
    without overriding `sharedPreferencesProvider` (they now go through the
    same `_pumpApp` main() does), and the device step still looked for the
    raw "Control Service" / "Power on" view that a matched light stopped
    rendering when the entity cards arrived. The step now waits for the card
    and screenshots before asserting, so a future failure leaves a picture.
  - `linux_virtual_ble` — not run on iOS (Linux-only harness).
- **Rust (`cargo test`) on macOS arm64:** ✅ all suites pass.
- **Dart unit/widget suite on the macOS host:** 1863 pass / 13 skip / **2 fail**
  (was 4; two were fixed by this audit):
  - `platform/deployment_targets_test` — **fixed.** It asserted a
    `MinimumOSVersion` key in `ios/Flutter/AppFrameworkInfo.plist` that the
    pinned toolchain *deletes on every iOS build* and no longer ships in its
    template. The committed plist was the stale artifact, not the Mac working
    copy — the earlier note here had it backwards. Linux CI stayed green only
    because it never builds for iOS.
  - `services/real_ble_service_emulated_test` — **fixed 2026-09-15** (F-019).
    It was never "no CoreBluetooth device": the emulated harness needs no
    radio. The one failing case held an enable in flight by withholding the
    CCCD ack, which resolves at the service's confirmation timeout — 3 s on
    Linux, 15 s everywhere else — so it only ever passed on Linux. The
    emulated peripheral can now ack late (`cccdConfirmDelay`), which is the
    real-world shape and the same on every host.
  - `services/multicast_lock_test` (×2) — genuinely environmental: real UDP
    send on :5353 returns `No route to host (errno 65)` under the macOS host
    sandbox.

Bottom line: the app builds and runs on iOS. The privacy manifest declares the
Rust core's required-reason file-timestamp APIs (ITMS-91053), and `release.sh`
keeps the build number rising per upload (Step 5). The two native Bluetooth
crashers found in that audit are now guarded in the local BSD plugin override:
`NSNull` options are ignored instead of being messaged as booleans, and a nil or
unsupported descriptor value is returned as an empty value instead of being
inserted into an `NSDictionary` literal (not as `NSNull`, which the Dart side
cannot decode, so a failed read would never report back). `test/platform/ble_native_patch_test.dart` pins
both guards and a release iOS build compiles and links them. Real-device BLE and
LAN validation is still outstanding: both paired iPhones rejected the developer
disk image before the hardware suite could start, so do not read that as a
runtime pass.
