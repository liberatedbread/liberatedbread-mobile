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

---

## Ready in the repo (done + validated)

- **Export-compliance key** — `ios/Runner/Info.plist` declares
  `ITSAppUsesNonExemptEncryption = false`: the app uses only standard
  algorithms (AES, SHA, SRP, ECDH, RSA) and needs no export documentation while it
  is not distributed in France (see Step 6). `true` with no
  `ITSEncryptionExportComplianceCode` is rejected at upload with
  `409 Invalid Export Compliance Code` (0.0.3, 2026-12-20).
- **Privacy manifest ships** — `PrivacyInfo.xcprivacy` is wired into the Runner
  target (Copy Bundle Resources) and was confirmed inside the built `.app`.
- **App Store ExportOptions** — `ios/ExportOptions-appstore.plist`
  (`method=app-store-connect`, `teamID=GQ358PSWM3` [Pigs Can Fly Labs LLC],
  profile name `"Liberated Bread App Store"`).
- **Bluetooth / Local Network / Bonjour** usage strings + `NSBonjourServices`
  present and in sync with the specs.
- **First-launch Terms gate** links the disclaimer + privacy URLs and states the
  app is independent and unofficial. Deliberately does NOT say "experimental" or
  "beta": Guideline 2.2 rejects demos and betas, and reviewers act on that
  wording wherever they see it — first-run screen, screenshots, description.
- **Icons** — full set incl. the 1024 marketing icon (RGB, no alpha).
- **Build stamp** — `./scripts/release.sh ios` (Step 5) stamps
  `git describe` into the app, so Diagnostics and every copied bug report name
  the exact commit. A bare `flutter build ipa` ships as `dev build`. See
  [RELEASE.md](RELEASE.md).
- **Marketing version** stays `0.1.0` (to ship as 1.0.0 edit only
  `pubspec.yaml`'s `version:` — consider doing so, since a 0.x version alongside
  any "early"/"preview" wording is part of what reads as a beta under Guideline
  2.2). The **build number** (`CFBundleVersion`) must rise on every upload;
  `./scripts/release.sh ios` sets it from the clock, so the pubspec `+N` is
  ignored and needs no bump (see the note in Step 5 and
  [RELEASE.md](RELEASE.md)).

**On-Mac validation (Mac Mini, Xcode 26.3 / Flutter 3.44.8):**
- `flutter build ios --release --no-codesign` → builds clean (Runner.app 38.5 MB);
  Rust FFI links via cargokit (arm64 iOS, ~2174 symbols); `PrivacyInfo.xcprivacy`
  and `ITSAppUsesNonExemptEncryption=false` present in the built bundle.
- App **runs** on an iOS 26.3 Simulator (see the on-Mac test results at the
  bottom of this file).

The **only** thing between this and an uploadable build is code signing — i.e.
Steps 1–4.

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
then dead at runtime; re-add in 0.0.2. Ask me to stage that if needed.)*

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

## Step 5 — Build, upload and closed-test the signed IPA (on the Mac)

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
cd /path/to/liberatedbread-release-0.1.0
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
`pubspec.yaml`'s `version: 0.1.0+1` (`Info.plist` reads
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
   the export-compliance questions in Step 6 first. External groups can require
   Beta App Review; internal testers are enough for this release check.
2. Internal testers must already be App Store Connect users with access to this
   app. Add them under **Users and Access**, then add them to the internal group.
   For a tester who is not in the Apple team, use an external group instead and
   allow time for any required Beta App Review.
3. On each iPhone, install Apple's **TestFlight** app, accept the invitation, and
   install the selected build. This is the installation path for an App Store
   distribution IPA; it is not an ad-hoc IPA that can be sideloaded directly.
4. Complete the real-phone checklist in
   [RELEASE.md](RELEASE.md#6-validate-the-exact-store-artifacts) Step 6. Passing
   TestFlight testing still does **not** publish the app: Step 9 selects this
   same build for App Review and public release.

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
blocking testers. When prompted: **Yes**, uses encryption → **standard
algorithms (AES-128)** → **qualifies for exemption** under EAR **740.17(b)(1)**
(mass-market,
self-classification; no CCATS/compliance code). Apple asks for documentation, and
issues a code that must go in `Info.plist` as
`ITSEncryptionExportComplianceCode` with the key set to `true`, only if the app
is made available in France; until then the key stays `false`. Then file the **annual**
self-classification report — a once-a-year email (template at the bottom) to
`crypt@bis.doc.gov` and `enc@nsa.gov`. Set a yearly calendar reminder.

> **If we introduce a non-standard encryption scheme, these settings must
> change.** Everything above holds only while the app uses standard, published
> algorithms. A proprietary scheme, or one not accepted by a standards body
> (IETF, IEEE, ITU, NIST…) — including a device vendor's home-grown cipher we
> reimplement for interoperability — means, before the build that ships it:
>
> 1. Re-answer the App Store Connect encryption questionnaire (App Information
>    → App Encryption Documentation), selecting the proprietary / non-standard
>    option rather than "standard algorithms".
> 2. Upload whatever documentation Apple then asks for (it may include a BIS
>    classification rather than self-classification, and a French encryption
>    declaration if the app is distributed in France).
> 3. In `ios/Runner/Info.plist`, set `ITSAppUsesNonExemptEncryption` to `true`
>    and add the `ITSEncryptionExportComplianceCode` Apple issues — `true`
>    with no code is refused at upload (`409`, as 0.0.3 was).
> 4. Re-check that 740.17(b)(1) and ECCN 5D992.c still apply, and update the
>    annual self-classification email template below to describe the new
>    scheme.
>
> **RT-950 Pro support does not add a new cipher.** The Radtel transport reuses the
> vendor XOR already implemented in `rust/src/protocol/radio/uv17pro.rs` for
> the existing radio support. No second encryption implementation or new
> exemption claim was introduced by this feature. Include that existing scheme
> in the review above when shipping the RT-950 Pro profile; this paragraph is not a
> declaration that it qualifies under the standard-algorithm answer.
>
> **The Hunter NODE-BT login masks a PIN; it encrypts nothing.** The controller
> has the phone answer a random challenge with its owner's PIN, both XORed with a
> fixed byte (`rust/src/protocol/hunter_node.rs`), and every message after that
> is plain JSON. It is authentication by a vendor's own obfuscation, so include
> it with the XOR above in the review; this paragraph is not a declaration that
> it qualifies.
>
> **Unusual padding is not a non-standard scheme.** The Wyze local light API
> (`rust/src/protocol/wyze_mesh.rs`) is standard AES-128-CBC, and only the
> bytes that fill up the last block are Wyze's own (always 0x05). The cipher
> is what counts, so the answers above stand.
>
> **Easee and B-hyve are standard; Cync is left out of the iOS build.** An
> Easee charger's session (`rust/src/protocol/ble_session/easee.rs`) is
> EC-JPAKE (RFC 8236) on P-256, SHA-256 and AES-256-GCM. A B-hyve timer's
> (`bhyve.rs`) is AES-128 in counter mode. GE Cync's mesh (`telink.rs`) runs on
> AES-128, but its sign-in, key derivation and packet sealing are Telink's own,
> published by no standards body, so `ble_session/mod.rs` compiles it out for
> iOS. Do the four steps above before removing that `cfg`.
>
> The crypto the app links is listed with its reasons in `rust/Cargo.toml`
> (and `crypto` in `pubspec.yaml`); review a new entry there against this note.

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
    sign-in and only while a eufyMake E1 is on screen
    (`lib/services/uv/e1_link.dart`). It is the user's own printer on their own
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
safety wording. Then add screenshots for the required sizes.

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
2. Enter the marketing version `X.Y.Z` from `pubspec.yaml` (`0.1.0` for the
   current draft). Do not include the pubspec `+N`; the clock-derived integer is
   the separate **build number**, not the public App Store version.
3. Confirm Steps 6–8 are complete: export compliance, App Privacy, description,
   keywords, support/marketing URLs, screenshots and What's New. Under **Pricing
   and Availability**, set the app's price and destination territories.
4. Set **Category** to **Utilities** (primary) and **Lifestyle** (secondary), and
   complete the age-rating questionnaire honestly; no objectionable content is
   expected, so the anticipated rating is **4+**.
5. Scroll to **Build**, choose **Select Build**, and pick the exact build that
   passed TestFlight validation. Check the displayed build number against the
   number recorded from `release.sh`; do not rebuild or select an older IPA.
6. Complete **App Review Information** with contact details and the review notes
   and mock-device video described in [RELEASE.md](RELEASE.md#review).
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
**Support URL:** https://liberatedbread.com/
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
> cases the app may use a device maker's cloud: one UV printer works that way
> for now, and while it is on screen, its status and your commands go through
> there, under your own account. The app makes no account. The only
> connections it opens beyond your own devices are ones you can see and
> choose: an anonymous check for an in-app banner, downloading a
> device-profile pack if you install one, your own Home Assistant server if
> you configure it, and — if you pick the account route for a robot vacuum, a
> UV printer or a Bluetooth lighting network — a one-time sign-in to its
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
> - Item: mass-market mobile app using standard published encryption (AES-128)
>   for local device interoperability. ECCN 5D992.c.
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
