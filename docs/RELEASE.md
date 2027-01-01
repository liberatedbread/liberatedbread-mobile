# Releasing

How a build gets to Google Play and the App Store, and how a bug report from it
gets back to its commit. The Apple account side (certificates, profiles, App
Store Connect, export compliance, listing copy) is in
[APP_STORE_SUBMISSION.md](APP_STORE_SUBMISSION.md); this page does not repeat it.

## Before you press submit

Everything here needs a person: a store console, the website, a phone, or
a decision only the account holder can make. No script does any of it, and
the guided scripts only ask whether it is done. The list comes from the
pre-submission audit of 2026-12-30. Where it says *confirm*, the audit worked
from memory or from a search summary, not from the store's own page, so read
what the console shows and believe that.

Decided by the owner on 2026-12-30, and written into the runbooks, so
nothing here waits on them:

- **Encryption answer (iOS):** `ITSAppUsesNonExemptEncryption` stays
  `false`; the reasoning and the list of schemes are in
  [Apple runbook Step 6](APP_STORE_SUBMISSION.md#step-6--export-compliance-questionnaire-when-app-store-connect-asks).
- **Brother MFi (iOS):** the accessory protocol is out of the build until
  Brother issues a PPID
  ([Apple runbook](APP_STORE_SUBMISSION.md#brother-mfi-not-declared-yet)).
- **Version:** whatever the release script sets, which is the next patch
  after the highest tag unless it is given `--new-tag X.Y.Z`
  ([Versions, tags, build numbers](#versions-tags-build-numbers)).
- **Health readings** stay in both store builds, so Play's Health apps
  declaration is filled in ([below](#google-play-the-first-time)) and
  Apple's age-rating answers are the ones in Apple runbook Step 9.
- **Public betas** on both stores come before store review
  ([Public betas](#public-betas)).

Still to decide:

- [ ] **Vendor sign-ins.** Whether to give App Review a throwaway iRobot,
      eufyMake or Casambi account, and whether to declare the email address
      and account id in Play's Data safety form
      ([below](#google-play-the-first-time)). We hold no written permission
      from the three makers; [Review](#review) has the prepared answer.

Not blocking, but nobody else can do it:

- [ ] Apply to Brother for the PPID
      ([Apple runbook](APP_STORE_SUBMISSION.md#brother-mfi-not-declared-yet)).
      Brother's label printers over Bluetooth Classic stay off iPhone and
      iPad until it arrives.

Website (`liberatedbread.com`, a separate repository; state as fetched on
2026-12-30):

- [ ] Remove the "Under construction" footer badge from every page. Both
      stores treat placeholder pages as unfinished (App Review Guideline
      2.1(a)).
- [ ] The support URL has a visible way to reach you. `/about/` carried the
      support address on that date and the home page did not, so the listings
      below use `/about/`.
- [ ] `/privacy/` says everything in the [Websites](#websites) list. On that
      date it had nothing on the microphone, the camera or photos, said "the
      US state or states" with no Canadian provinces, and said Send report
      "also opens your mail app" (the mail app is offered only when the send
      fails). Confirm it still names the iRobot, eufyMake and Casambi
      sign-ins and what goes to eufyMake's service, add a dated line under
      Changes, and deploy before submitting.
- [ ] Put the two beta links on the site once they exist: a "Join the iPhone
      beta" button to the TestFlight public link and a "Join the Android
      beta" button to Play's open-testing opt-in link
      ([Public betas](#public-betas)). Keep the word "beta" to those buttons
      and out of both store listings.

The build:

- [ ] `ci.yml` is green for the exact release commit
      ([Step 1](#1-finalize-and-gate-the-source)). A run that is red only
      because the iOS job was cancelled with no steps ("The job was not
      acquired by Runner of type hosted") needs a re-run, not a fix:
      `gh run rerun <run-id> --failed`, then wait until the iOS job has
      really run. A re-run updates the same run, so the scripts' CI gate then
      passes.
- [ ] On the release Mac, `xcodebuild -version` prints Xcode 26 or later
      (confirm on Apple's *Upcoming Requirements* page what uploads need
      today).
- [ ] [Step 6](#6-validate-the-exact-store-artifacts) passes on a real
      iPhone and a real Android phone, from the TestFlight and Internal
      testing installs. This has not happened yet for iOS: the 0.0.4 upload
      skipped the phone preflight, and the last paragraph of the Apple
      runbook still says real-device validation is outstanding. Replace that
      paragraph with the date, phone and build once it passes, not before.
- [ ] Record the review video while doing it ([Review](#review)).

Store text and art:

- [ ] Write each store's "What's new" by hand when the script opens
      `notes-appstore.txt` and `notes-play.txt`. The CHANGELOG section they
      start from is many times over both limits and says "Not yet tried on
      real hardware" wherever that is true; none of that wording, and no
      "early", "preview" or "beta", belongs in a store. The script points out
      "tried" and "untested" but cannot write the summary.
- [ ] Recapture the screenshots on the release commit. Those in
      `assets/promo/screenshots/` are from 2026-12-18, before 0.0.4 and all
      of the screens added since (`assets/promo/README.md`; Apple runbook
      Step 8 for the iPhone and iPad sets). The caption "No account. No cloud
      relay." in `tool/branding/generate_promo.py` says more than the
      description does ("no account required, no cloud relay of ours");
      change it when regenerating.
- [ ] Paste the [Play listing copy](#play-listing-copy) and the App Store
      description (Apple runbook, the paste-ready copy) after reading them:
      both carry the health disclaimer now.

Consoles:

- [ ] Play Console: every item under
      [Google Play, the first time](#google-play-the-first-time), the Health
      apps declaration among them. Android has never been uploaded, so all
      of it is outstanding.
- [ ] App Store Connect: the age-rating questionnaire, the France territory
      (Apple runbook Step 6), the Digital Services Act trader status and App
      Review Information (Apple runbook Step 9 A). Leave "Sign-in required"
      unticked.
- [ ] Open the two public betas and leave the build in them for real-device
      use before either store review: an external TestFlight group with a
      public link, and Play's Open testing track
      ([Public betas](#public-betas)).

## Versions, tags, build numbers

- **Version**: the `X.Y.Z` in `pubspec.yaml`'s `version:` line. That is the
  only place it lives, and the release script is what sets it: the next
  patch after the highest tag, or the one given with `--new-tag X.Y.Z`
  ([the guided scripts](#the-guided-scripts)). No runbook names the version
  being released; where one says `X.Y.Z`, read it from `pubspec.yaml` at
  the tag. It must be above every existing tag, and it becomes the public
  version in both stores.
- **Tag**: `vX.Y.Z`, on the commit you ship. Never move a tag once a build from
  it has been uploaded.
- **Build number**: both stores need it to rise on every upload.
  `scripts/release.sh` reads it off the clock in UTC (minutes since the epoch
  on Android, `YYYYMMDDHHMM` on iOS), so nobody bumps it and the pubspec `+N`
  is ignored. UTC, because a local-time stamp repeats an hour when clocks
  fall back and App Store Connect refuses a number that does not rise.
- **Stamp**: the app's record of which build it is. `scripts/release.sh`
  passes in `git describe --tags --always --dirty` as `AppConstants.appVersion`.

| Stamp | Means |
| --- | --- |
| `vX.Y.Z` | built from the tag |
| `vX.Y.Z-3-g1a2b3c4` | three commits after `vX.Y.Z`, at commit `1a2b3c4` |
| `…-dirty` | built with uncommitted changes, so no commit fully describes it |
| `1a2b3c4` | a bare commit: no tag reachable. Cut a tag before a store upload |
| `dev build` | not built by `release.sh`, e.g. a `flutter run` or a CI smoke build |

The stamp appears at the top of Diagnostics, on line one of **Copy for a bug
report**, and as the app version on the user's Home Assistant device page.
Neither store shows users a commit, so the stamp is how a report gets back to
source.

Ad-hoc IPAs from `.github/workflows/ios-adhoc.yml` carry the same
`git describe` stamp, so a tester's report names the commit instead of
`dev build`. That checkout is shallow: a tagged ref stamps as its tag, any
other ref as its bare SHA.

## Where the release goes

There are three different destinations, and uploading to one does not publish
anywhere else:

- **Android AAB:** open [Play Console](https://play.google.com/console) →
  **Liberated Bread** → **Testing** → **Internal testing** → **Releases**, and
  upload `build/app/outputs/bundle/release/app-release.aab` there. After
  that check, promote the release to **Open testing** for the
  [public beta](#public-betas), and from there to **Production**, all in the
  same console and all the same bundle.
- **iOS IPA:** on the release Mac, upload `build/ios/ipa/*.ipa` with
  **Transporter**. It arrives in [App Store
  Connect](https://appstoreconnect.apple.com/) → **Apps** → **Liberated Bread**
  as a build. **TestFlight** is where that build is beta-tested, first by the
  internal group and then through the [public link](#public-betas); it is not
  the public release. To publish it, select the same build in the app's **App Store
  version**, submit that version to App Review, then release the approved
  version. Step 7 below and Apple runbook Step 9 walk through those screens.
- **Source tag and notes:** `git push origin "$TAG"` publishes the tag to GitHub;
  a [GitHub Release](https://github.com/liberatedbread/liberatedbread-mobile/releases)
  publishes the notes. Neither uploads an app binary to either store.

Before starting, confirm that the release manager can push to the GitHub
repository, create Internal testing and Production releases in Play Console,
and access the correct Apple team. Apple permits a **Developer** to upload
builds, but submission for review requires **Account Holder**, **Admin**, or
**App Manager**. The release Mac, Android upload key, Apple distribution
certificate/profile, both test phones and a supported LAN device must be
available; a green build alone is not a release sign-off.

Keep a release record outside the worktree, starting with these fields. Fill in
the store links and numbers as they appear so nobody has to reconstruct which
binary was tested and published later:

```text
VERSION=<X.Y.Z, from pubspec.yaml at the tag>
TAG=v<X.Y.Z>
RELEASE_SHA=<full commit SHA>
CI_RUN_URL=<green CI run for that exact SHA>
ANDROID_VERSION_CODE=<from release.sh / Play Console>
IOS_BUILD_NUMBER=<from release.sh / App Store Connect>
AAB_SHA256=<artifact hash>
IPA_SHA256=<artifact hash>
PLAY_INTERNAL_RELEASE_URL=<internal-track release>
PLAY_OPEN_TESTING_LINK=<public opt-in link, for the website>
TESTFLIGHT_BUILD_URL=<processed TestFlight build>
TESTFLIGHT_PUBLIC_LINK=<public link, for the website>
APP_STORE_VERSION_URL=<version submitted to App Review>
PRODUCTION_RELEASE_DATE=<YYYY-MM-DD, after actual publication>
```

## Cutting a release

### The guided scripts

Two interactive scripts walk this whole checklist, one per store:

```bash
./scripts/release-android.sh   # Google Play (Linux or macOS)
./scripts/release-apple.sh     # App Store (the release Mac)
```

Each asks first whether to **cut a new tag** (pubspec.yaml's version on the
CI-green tip of `origin/main`) or **build an existing tag**, for example one the
other platform's script already cut. `--new-tag` and `--from-tag vX.Y.Z` answer
that question up front. Then each script:

- does Step 1.1 when you give it a new version (`--new-tag X.Y.Z`, or the
  "release a new version" answer when it asks), or when `origin/main` is not
  ready to tag. In a scratch worktree of `origin/main` it sets
  `pubspec.yaml`'s version, moves every entry
  under CHANGELOG.md's **Unreleased** heading into `## [X.Y.Z] - <today>`
  (dropping a "Nothing yet" placeholder, leaving the Unreleased heading
  empty), shows the diff, and offers `$EDITOR` to curate the notes. It waits
  for CI on the commit the bump will sit on first, and stops if that run is
  not green, so a red `main` never gains a dated release section. After you
  confirm it commits and pushes that one commit straight onto `main`, with no
  PR: it changes only the version line and the CHANGELOG, so the CI gate
  takes the green run of the commit it sits on (below). Then it continues
  with the new version. If `main` refuses the push (branch protection, or
  someone pushed first), it offers a `release/vX.Y.Z` PR instead and waits for
  you to merge it. Your own checkout is never touched. The version must be
  above every existing tag. An empty Unreleased section stops it until you
  write the entries.
  When `origin/main`'s version is already tagged on an earlier commit (the
  usual state between releases), it does not stop to ask: it takes the next
  patch after the highest tag (0.0.0 → 0.0.1) and goes straight to preparing
  that commit. `--new-tag X.Y.Z` overrides the pick;

- runs every step a shell can run: fetch, the CI gate (it watches a running
  CI run), the clean worktree, the phone preflight, the local tag,
  `release.sh`, the artifact checks (`jarsigner` plus `verify_aab.py`, or
  `verify_ios_app.sh` plus the ITMS-91053 preflight), hashes, the tag push,
  and the GitHub Release from the CHANGELOG section;
- does not rerun `test.sh` and the netdisco suites by default: the CI gate
  already requires a green `ci.yml` run of these same suites for the release
  commit. It asks (default No), and `--host-tests` runs them without asking,
  for instance after a toolchain change on the release machine;
- stops for every step that happens in a store console or on a phone, says
  exactly what to do, and waits for Enter (`q` stops the run);
- runs the phone preflight with nothing physical acted on (below), and lets you
  skip it: answer No when it asks, or pass `--skip-device-tests`. A skip is
  recorded as `PREFLIGHT_<PLATFORM>_SKIPPED_SHA`, never as passed, so a re-run
  of the same commit asks again;
- asks before anything outward-facing: creating the tag, pushing it, and
  publishing the GitHub Release;
- keeps the release record below in
  `../liberatedbread-release-records/<version>/`, along with the build logs
  and a copy of each uploaded artifact, and mirrors it to the other
  platform's machine (below). A re-run of the same commit lists what already
  passed and skips all of it on one answer (No asks step by step, where a
  rebuild can be chosen), so a release that waits days for App Review is
  resumed with `--from-tag`;
- writes each store's "What's new" text from the CHANGELOG section as plain
  text (`notes-play.txt`, `notes-appstore.txt` in the record directory),
  checks it against the store's limit (Play 500 characters, App Store 4000),
  and offers `$EDITOR` until it fits. A hand edit is kept across re-runs;
- remembers the extra phone-runner arguments you gave (`--device ...`) as the
  next run's default (`-` for none; `LB_RELEASE_DEVICE_ARGS` presets them).

`--status [X.Y.Z]` prints the record as a table of steps per platform (the
newest record without a version), merged with the shared copy, and exits; it
works on a machine that has no local record.

A failed check stops the script; nothing in it sets the `release.sh`
overrides. The steps below are what the scripts do, and they still work by
hand.

#### Store APIs

With credentials set up once, the store-console steps that need no judgement
run through the stores' APIs. Without them, or whenever an API refuses, the
script falls back to saying what to click, as before.

- **Google Play**: `scripts/play_publish.py`, with a service account. Create
  one in Google Cloud, give it access in Play Console → Users and permissions
  (Release apps to testing tracks, and Release to production), download its
  JSON key, and put it at `~/.config/liberatedbread/play-service-account.json`
  (or point `LB_PLAY_SERVICE_ACCOUNT` at it; keep it `chmod 600`, out of every
  checkout). The script then uploads the AAB to Internal testing with the
  notes, and later promotes that same versionCode to Production as a staged
  rollout at the fraction you give. Widen or finish it afterwards with
  `python3 scripts/play_publish.py rollout --version-code N --user-fraction 0.5`
  (or `--complete`, or `--halt`). Before the app's first publication Play only
  accepts draft releases; the script creates them as drafts and says what to
  roll out by hand. Before creating a release it reads the target track: a
  versionCode the track already serves counts as done (a re-run), and one
  below the versionCode the track serves stops with an explanation. Those are
  the two cases Play Console refuses as "does not add or remove any app
  bundles" and "doesn't allow any existing users to upgrade". A bundle an
  earlier run already uploaded is released rather than uploaded again.
- **App Store Connect**: `scripts/asc_api.py`, with the same API key `altool`
  uploads with (`ASC_KEY_ID`, `ASC_ISSUER_UUID`, `AuthKey_<KEYID>.p8` as in
  the Apple runbook Step 5; the IDs are kept in the record). After the upload
  it polls until the build is processed (no waiting for Apple's email, and a
  Missing Compliance state is reported at once), adds it to the internal
  TestFlight group, creates the App Store version, selects the build and sets
  What's New, then, after you finish the metadata and confirm, submits it for
  review and, once approved, releases it. It reads the version's state on
  every run, so stopping with `q` during review and re-running resumes there.

Both clients use only the Python standard library and `openssl`, and their
selftests run in CI against loopback fakes of the APIs. They have not yet been
run against the live services; the first release with them is the check, and
every step has the manual fallback.

#### Building in GitHub Actions

`--ci-build` (or `LB_RELEASE_BUILD=ci`, or the answer when the build step
asks) builds the signed artifact in `.github/workflows/release-build.yml`
instead of on the release machine. The script dispatches it with the tag,
commit and platform, watches it, downloads the artifact, and checks the
SHA-256 and the build-provenance attestation (`gh attestation verify
--signer-workflow`) before its own checks run on it as on a local build. The
workflow verifies that the commit is on `main` and matches the tag's version,
and tags it only inside its own checkout; the tag is still pushed by the
script, after the checks.

The signing material lives in repository secrets, listed in the workflow's
header (the Android upload keystore and its passwords; the Apple Distribution
`.p12` and the App Store profile). Put them in an Environment named `release`
with required reviewers so that every dispatch waits for a person. Then the
release machine needs neither `android/key.properties` nor the Distribution
certificate: an Android bundle built in CI is checked against the upload key
certificate's SHA-256 (recorded by any local build, or entered once from Play
Console → App integrity). Attestations need a public repository, or GitHub
Enterprise Cloud for a private one.

#### One release, two machines

The Android half usually runs on Linux and the iOS half on the release Mac.
The record is mirrored to a **draft** GitHub Release tagged
`release-record-X.Y.Z`, holding only `release-record.txt`: drafts are visible
only to people with push access and create no tag. Never publish it. Each
machine merges the other's keys at the start and after every finished step,
so the CI gate and GitHub Release done on one count on the other (the
one-time gates are confirmed per platform).
Machine paths (artifacts, logs) are not shared. A shared record for a
different commit stops the run: that would be two builds of one version.
`LB_RELEASE_SHARED_RECORD=0` keeps the record local.

### By hand

This is the release manager's end-to-end checklist. The examples read the
version from `pubspec.yaml` and write it as `X.Y.Z`. A store build must use
**neither** `LB_RELEASE_UNTAGGED=1` nor `LB_RELEASE_DIRTY=1`.

### 1. Finalize and gate the source

1. Edit `pubspec.yaml` if the marketing version is changing. Move everything
   under `CHANGELOG.md`'s **Unreleased** heading into a dated
   `## [X.Y.Z] - YYYY-MM-DD` section, leave a new empty **Unreleased** section,
   and prepare the stores' release notes from it. Do not date the section until
   the release is actually being cut.
2. Finish the one-time gates before building:
   - the required [websites](#websites) resolve and the support page has a
     visible contact method;
   - Android's upload key is backed up, and the Play listing, Health apps
     declaration, Data safety, ads, location declaration, content rating and
     the other App content forms below are complete;
   - Apple runbook Steps 1–4 are done, including a distribution profile that
     carries multicast, and the Step 6–9 metadata has been reviewed;
   - the privacy policy, App Privacy answers and `PrivacyInfo.xcprivacy` still
     describe the app's actual outbound connections;
   - every box under [Before you press submit](#before-you-press-submit) that
     can be ticked before a build exists is ticked.
3. Commit those changes and push the release commit to `main`. Record its full
   SHA and require the CI run for **that SHA**, not an older green `main`, to
   complete successfully:
   ```bash
   git fetch origin main --tags
   export RELEASE_SHA="PASTE_THE_FULL_RELEASE_COMMIT_SHA"
   test "$(git rev-parse origin/main)" = "$RELEASE_SHA"
   gh run list --workflow ci.yml --commit "$RELEASE_SHA" --limit 20
   ```
   Every required job in that commit's CI run must be green. Read the jobs, not
   just the run: a failed `ios-build` leaves the run itself green. A running or failed
   job is a stop, not something to explain away in the release notes. The one
   exception: a release commit that changes nothing but `pubspec.yaml`'s
   `version:` line and `CHANGELOG.md` needs no PR or CI run of its own. Gate
   on the run for its parent (`$RELEASE_SHA^`), which built and tested every
   other line. The guided scripts do this themselves and record the commit
   they gated on as `CI_GATE_SHA`. Steps 3–4 still run the phone suites and the
   build on the release commit itself.

### 2. Create and test a clean worktree

Build both platforms on the release Mac where possible. Start from the exact CI-
green commit, not a dirty working copy or a moving branch. Run
`./scripts/setup.sh` first on a new release machine:

```bash
git fetch origin main --tags
test "$(git rev-parse origin/main)" = "$RELEASE_SHA"  # main has not moved
# The version is the release commit's own, not one typed here.
export VERSION="$(git show "$RELEASE_SHA:pubspec.yaml" |
  sed -n 's/^version:[[:space:]]*\([^+[:space:]]*\).*/\1/p')"
test -n "$VERSION"
export TAG="v$VERSION"
export RELEASE_DIR="$PWD/../liberatedbread-release-$VERSION"
test -z "$(git tag --list "$TAG")"       # never reuse a release tag
git worktree add --detach "$RELEASE_DIR" "$RELEASE_SHA"
cd "$RELEASE_DIR"
test "$(git rev-parse HEAD)" = "$RELEASE_SHA"
test "$(sed -n 's/^version:[[:space:]]*\([^+[:space:]]*\).*/\1/p' pubspec.yaml)" = "$VERSION"
test -z "$(git status --porcelain)"
flutter pub get --enforce-lockfile
# Optional: CI's green run for $RELEASE_SHA already ran these same suites.
# Run them again after a toolchain change on this machine.
./scripts/test.sh
./scripts/ci-netdisco-tests.sh
```

Stay in this worktree for every later step. If anything source-controlled
changes, stop: commit it, get the new SHA through CI, and start again with a new
clean worktree.

### 3. Run the physical-phone preflight, then tag

From the release worktree, use an Android phone and an iPhone on a LAN with at
least one supported device. These commands exercise the phone's real Bluetooth
stack, Wi-Fi discovery and the mock end-to-end flows against `$RELEASE_SHA`,
without acting on anything physical around the phone:

```bash
./scripts/run-android-device-tests.sh --all --expect-lan-devices --no-printing
./scripts/run-ios-device-tests.sh --all --expect-lan-devices --no-printing --keep-multicast
```

`--no-printing` leaves `printing_test.dart` out of the mock-mode aggregate. The
release deliberately does not pass `--live-ble-any`, which connects to whichever
BLE peripheral is strongest in range (a lock, a printer, a meter) and reads every
readable characteristic; add it, or `--live-ble-name NAME` for a peripheral of
your own, when that is wanted. The Wi-Fi scan only sends discovery datagrams;
nothing it finds is connected to. The guided scripts ask for extra arguments,
which is where either goes.

`--keep-multicast` is valid only after the iPhone's development profile includes
the entitlement. Do not add `--allow-keychain-wipe` unless every credential the
app holds on that phone is disposable. See
[BUILD_AND_TEST.md](BUILD_AND_TEST.md#integration-tests-on-a-physical-iphone)
for device selection, named BLE devices and the test builds these runners leave
installed. These tests are the preflight; the exact store artifacts get their
own check below.

When every suite passes, confirm that the runners restored the source tree and
create the local tag:

```bash
test -z "$(git status --porcelain)"
git tag -a "$TAG" -m "Liberated Bread $VERSION"
```

The build script needs this tag. It stays local until the artifacts pass their
static checks in Step 4.

### 4. Build and inspect the artifacts

For Android, install `android/key.properties` in the release worktree as
described under [Android signing](#android-signing), using an absolute path to
the backed-up upload keystore. It is gitignored deliberately.
`release-android.sh` installs it for you: it offers to copy the main
checkout's file into the release worktree. It checks that git ignores the
path there before the copy and checks again after it. If the first check
fails, nothing is written. If the second fails, it deletes the copy it just
made. Before the build, it also signs a throwaway jar with the file's
keystore, alias and both passwords. Gradle's `:app:signReleaseBundle` fails on
a missing password or an alias the keystore lacks with a bare
`NullPointerException`, minutes into the build. The probe fails in seconds and
jarsigner says which value is wrong. This check must succeed: without the file Gradle silently falls back to the shared debug key,
and Play will reject the AAB:

```bash
test -s android/key.properties
```

For iOS, the runbook's Steps 1–4 must already be complete. Then build and verify:

```bash
./scripts/release.sh android   # -> build/app/outputs/bundle/release/app-release.aab
./scripts/release.sh ios       # -> build/ios/ipa/*.ipa
./scripts/verify_ios_app.sh build/ios/ipa/*.ipa
(
  set -e
  read -r -s -p 'Android upload keystore password: ' \
    ANDROID_UPLOAD_STORE_PASSWORD
  printf '\n'
  export ANDROID_UPLOAD_STORE_PASSWORD
  jarsigner -verify --strict \
    -keystore /absolute/path/to/upload-keystore.jks \
    -storepass:env ANDROID_UPLOAD_STORE_PASSWORD \
    build/app/outputs/bundle/release/app-release.aab upload
)
```

For `jarsigner`, use `storeFile`, `storePassword` and `keyAlias` from
`android/key.properties`; replace the example path and trailing `upload` if
yours differ. The keystore is the trust source for the self-signed upload
certificate, and the alias makes a bundle signed by another key fail the check.
The subshell keeps the password out of shell history and command arguments,
then discards it. Without the keystore, `--strict` rejects the self-signed
certificate even though its signature is valid.

Then check the bundle's contents, as `verify_ios_app.sh` does the IPA's:

```bash
python3 ./scripts/verify_aab.py build/app/outputs/bundle/release/app-release.aab \
  --expect-version-code <build number> --expect-version-name "$VERSION"
```

It checks the Rust core in every ABI, 16 KB page alignment of every 64-bit
native library (Play requires apps targeting Android 15+ to support 16 KB
pages), the merged manifest's package id and permissions, and the bundle's
versionCode and versionName.

Record each artifact's SHA-256 and the build number printed by `release.sh`.
The iOS verifier checks the bundle id, permission declarations, Rust FFI symbols
and signed multicast entitlement. It does not prove that LAN discovery works;
the phone checks below do.

The release script refuses these unsafe release builds:

- **HEAD carries no tag.** The stamp would name a commit (`vX.Y.Z-N-g<sha>`, or
  a bare SHA before the first tag), not a release. `LB_RELEASE_UNTAGGED=1`
  overrides for a throwaway build.
- **Uncommitted changes.** `-dirty` names no commit, and an untracked source
  file leaves no trace at all. `LB_RELEASE_DIRTY=1` overrides.
- **An Android build without `android/key.properties`.** Gradle would fall back
  to the debug signing config with only a warning, and Play rejects a
  debug-signed bundle. `LB_RELEASE_DEBUG_SIGNED=1` overrides for a local smoke
  test of the build itself.
- **The tag disagrees with `pubspec.yaml`.** One version in the listing, another
  in every bug report. No override: fix the version and cut a new tag.
- **Untracked or ignored files under `device-specs/devices/` or
  `device-specs/examples/`.** pubspec bundles those directories, so they ship,
  and the stamp cannot see them. No override: remove them, or land them
  upstream. (`assets/radio/` is listed file by file, so nothing stray there
  ships.)

Before it looks, the script deletes `device-specs/examples/index-temp.json`,
the gitignored local index that `run-*.sh` rebuilds on every launch and the app
prefers over `index.json`, so a release always reads the committed index. It
deletes a Finder `.DS_Store` in either directory for the same reason: ignored,
so the guard would refuse it, and written by merely opening the folder on the
Mac that builds for iOS. The three overrides are for throwaway builds on a
branch; a store upload should need none of them.

### 5. Publish the tag and upload to closed testing

Only after the static checks pass:

```bash
git push origin "$TAG"
```

**Android — Play Console:**

1. Open [Play Console](https://play.google.com/console) → **Liberated Bread** →
   **Testing** → **Internal testing** → **Releases**. Create a release and upload
   `build/app/outputs/bundle/release/app-release.aab`.
2. Add the release notes, review the release, and start the rollout to **Internal
   testing**. This reaches testers, not Production.
3. Add the test Google account as a tester, open the track's tester link on the
   Android phone, and install the release from Play.

**iOS — Transporter and TestFlight:**

1. On the release Mac, open **Transporter** and sign in with an Apple ID that has
   access to the Pigs Can Fly Labs LLC team. Choose **Add App**, select
   `build/ios/ipa/*.ipa`, then choose **Deliver**. This uploads to App Store
   Connect; it does not publish the app.
2. Open [App Store Connect](https://appstoreconnect.apple.com/) → **Apps** →
   **Liberated Bread** → **TestFlight**. Wait for the processing-complete email.
   If the build says compliance information is missing, answer the export-
   compliance questions in Apple runbook Step 6.
3. Add the processed build to an internal tester group. On the iPhone, open the
   tester invitation in **TestFlight** and install that build. The external
   group and its public link come after Step 6 ([Public betas](#public-betas)).

An AAB is not an APK, and an App Store distribution IPA is not an ad-hoc IPA;
neither can be installed directly with the usual phone installer. These closed
tracks are how to test the exact artifacts before production.

Uploading freezes the tag. If a source fix is needed after an upload, do not
move or reuse the tag to make the stamp point somewhere else: bump the version,
cut a new tag and repeat the checklist. Store build numbers must rise on every
re-upload, including a rejection or a failed closed-test build. A packaging or
upload retry with **no source change** keeps the same tag, but still needs a new
build number. Both timestamps have minute resolution, so compare the new logged
number with the store's previous upload and wait until the next minute if they
would be identical.

### 6. Validate the exact store artifacts

On each phone, using the Internal testing / TestFlight install:

- [ ] Diagnostics shows exactly `vX.Y.Z` — not `dev build`, a bare SHA, another
      tag, or `-dirty` — and the store shows the build number just recorded.
- [ ] A fresh launch presents the current Terms, and its privacy and disclaimer
      links open the required pages.
- [ ] Bluetooth permission, scan, connect and a safe read or control work on a
      real peripheral.
- [ ] Local-network permission and Wi-Fi discovery work, and a supported LAN
      device can be opened and controlled. On iOS this also exercises the signed
      multicast entitlement in the real sandbox.
- [ ] Location-based repeater suggestions and every other feature changed since
      the previous release get a real-device smoke test.
- [ ] For an upgrade rather than the first release, install over the previous
      store version and confirm saved devices and credentials survive.

Do not substitute a debug build, a simulator, or a different commit for these
checks. Any failure stops submission and publication.

### Public betas

Every release has a public beta on both stores before it goes to store
review. More people on more devices find more, and a build that has been
used on real hardware loses less time to App Review. It is the same binary
throughout: what the beta testers ran is what gets promoted, never a
rebuild.

The guided scripts do not work the beta tracks. They upload to Internal
testing and TestFlight's internal group (Step 5) and later submit that same
build (Step 7); in between, when the script reaches "Submit and publish", it
says so and can be stopped there, to be re-run with `--from-tag vX.Y.Z` once
the beta has run. Everything below is done in the two consoles.

The numbers and labels here were read on Apple's and Google's help pages on
2026-12-30. Where one was not found there it says *at the time of writing*;
believe the console.

#### iPhone and iPad: TestFlight with a public link

1. App Store Connect → **Apps** → **Liberated Bread** → **TestFlight**.
   Next to **External Testing**, add a group (for example "Public beta").
2. Fill in **Test Information** before adding a build, since TestFlight App
   Review reads it: a feedback email and the contact for the reviewer, and,
   in the fields the dialog had at the time of writing, a short description
   of the beta and the review notes from [Review](#review), the same ones
   the App Store submission uses, with the link to the device video. No
   sign-in is required.
3. Add the internally checked build (Step 6) to the group and write **What
   to Test**: what changed, and that the app needs the tester's own
   Bluetooth or Wi-Fi devices. It may say plainly that this is a beta; the
   App Store listing may not (Apple runbook, *First-launch Terms gate*).
4. Submit it. The first build of a version sent to external testers has a
   full TestFlight App Review. Later builds of the same version might not
   need one, so a fix within a version reaches testers faster than a new
   version does. One build of a version can be in review at a time. A build
   marked **Missing Compliance** cannot be submitted: answer Apple runbook
   Step 6 first.
5. Open the group's **Testers** tab and choose **Create Public Link**,
   open to anyone. Testing through it starts once the build is approved.
   The link takes at most 10,000
   testers, which is also TestFlight's limit of external testers for an
   app; a lower limit can be set, and the link can be switched off at any
   time. It looks like `https://testflight.apple.com/join/…`. Record it as
   `TESTFLIGHT_PUBLIC_LINK`.
6. Put the link on the website as a "Join the iPhone beta" button
   ([Before you press submit](#before-you-press-submit)). The site is a
   separate repository.
7. A build can be tested for 90 days and then stops opening. Keep the beta
   alive by adding a newer build to the group before that; the testers on
   the link get it as an update.
8. When the build has had real-device use and its feedback and crash
   reports are clean, select **that same build** on the App Store version
   and send it to App Review (Step 7, Apple runbook Step 9). The public
   link stays open for the next version.

#### Android: Play's Open testing track

1. Finish every form under
   [Google Play, the first time](#google-play-the-first-time) first, with
   the listing, since an open test is visible on Google Play: Google's page
   says a new app's open test can be found by searching the store, and to
   have the app and its listing ready for that.
2. Play Console → **Testing** → **Open testing**. Choose the countries,
   then **Promote release** from the Internal testing release that passed
   Step 6, so that the open test carries the same AAB and versionCode. Do
   not upload a second bundle. (`python3 scripts/play_publish.py promote
   --version-code N --from internal --to beta` asks the API for the same
   thing; `beta` is its name for Open testing. Like the rest of that
   script it has not been run against the live service.) Leave the number
   of testers unlimited (a limit, if set, must be at least 1,000).
3. Send the release for review. Open-testing releases are reviewed like
   production ones *at the time of writing*, so allow for the same wait as a
   first production review.
4. The opt-in link is shown on the track's page only once the app's
   status is **Published**, that is, after this first review. Each tester
   opts in through it. Record it as `PLAY_OPEN_TESTING_LINK` and put it on
   the website as a "Join the Android beta" button.
5. This developer account is about ten years old, so Play's rule that a
   personal account created after 13 November 2023 must first run a closed
   test with 12 testers for 14 days does not apply to it.
6. When the release has had real-device use and Android vitals are clean,
   promote **the same release** to Production (Step 7). The guided script
   promotes that versionCode from Internal testing, which is the bundle the
   open test has been serving.

Testers on an open test can send private feedback but cannot leave public
reviews, so a rough beta does not cost the listing its rating.

### 7. Submit and publish

Both halves start from the build that has been through its
[public beta](#public-betas).

#### Google Play

1. In Play Console, open the tested **Open testing** release and choose
   **Promote release** → **Production**. This carries forward the same AAB; do
   not rebuild it or substitute an APK. (The guided script promotes the same
   versionCode from Internal testing, which comes to the same bundle.)
2. Check the release notes and store forms, review the Production release, and
   start its rollout. Use a staged rollout when available.

#### Apple App Store

TestFlight is beta distribution only; there is no "promote TestFlight to the App
Store" button. Publish the tested build as follows (also expanded in Apple
runbook Step 9):

1. Open [App Store Connect](https://appstoreconnect.apple.com/) → **Apps** →
   **Liberated Bread**. Under **App Store**, open the existing **Prepare for
   Submission** version, or choose **+ Version**. The version is the pubspec
   `X.Y.Z`, without `+N` and without the clock-derived build number.
2. Complete Apple runbook Steps 6–8. In the version's **Build** section, choose
   **Select Build** and select the exact TestFlight-validated build, checking
   its build number against the release record.
3. Under **Version Release**, choose **Manually release this version** to control
   launch timing, or automatic release if approval should publish it directly.
4. Choose **Add for Review**, create the submission, then open that submission
   and choose **Submit for Review**. These are two separate actions; the first
   alone sends nothing to Apple. Wait for the status to become **In Review**.
5. If manual release was selected, approval leaves the version in **Pending
   Developer Release**. Open it and choose **Release This Version** to publish.
   With automatic release, Apple publishes after approval instead.

For a later app update, Apple also offers phased release for automatic updates.
That is an update rollout control, not the way to publish the app's first
version. See [Apple's submission
guide](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app/)
for the current review UI.

#### Release record, public smoke test and cleanup

1. On the release Mac, hash the exact uploaded files and put the output in the
   release record:
   ```bash
   shasum -a 256 \
     build/app/outputs/bundle/release/app-release.aab \
     build/ios/ipa/*.ipa
   ```
   If the directory contains more than one IPA, match each hash to its build
   number before recording it; never guess which artifact was uploaded.
2. Preserve the AAB, the selected IPA, their hashes, the build logs and the
   completed release record in the team's release archive. Record the Play
   `versionCode`, Apple `CFBundleVersion`, closed-test links, review submission
   and actual publication date as each happens.
3. Open [GitHub Releases](https://github.com/liberatedbread/liberatedbread-mobile/releases)
   → **Draft a new release**. Choose the already-pushed `$TAG` (do not create a
   different tag), title it `Liberated Bread $VERSION`, paste the curated notes
   from the matching CHANGELOG section, and choose **Publish release**. Store
   uploads and App Review do not depend on this step.
4. Install each public store build on a real phone. Check Diagnostics for the
   tag, repeat a BLE and LAN smoke test, and confirm the public listing's version
   and release notes. Watch Play's release/vitals pages, App Store Connect's
   analytics/crash reports, TestFlight feedback and incoming bug reports.
5. Only after preserving the artifacts and record, leave the release worktree
   and remove it from the original checkout:
   ```bash
   cd /path/to/the/original/liberatedbread-mobile
   git worktree remove "$RELEASE_DIR"
   ```
   If Git says the worktree is not clean, inspect what remains rather than using
   `--force`; the keystore properties, artifacts or an accidental source edit may
   still need to be preserved.

## Android signing

Release builds sign with the upload key named in `android/key.properties`,
which is gitignored:

```properties
storeFile=/absolute/path/to/upload-keystore.jks
storePassword=…
keyAlias=upload
keyPassword=…
```

`keyPassword` is optional and defaults to `storePassword`. In a PKCS12
keystore, the format `keytool` has created by default since JDK 9, the two are
the same password anyway (`keytool -list -keystore …` prints the type). Set it
only for a JKS keystore whose key has its own password.

Without that file the build falls back to Android's shared debug key and logs a
warning, and Play rejects the result. Create the key once:

```bash
keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 \
  -validity 10000 -alias upload
```

Enrol in Play App Signing so Google holds the app-signing key and can reset a
lost upload key. Back the upload key up off every build machine anyway.

## Google Play, the first time

Android has not been uploaded yet, so every form here is still to do. Play
Console will not send a release for review while an **App content** task is
unanswered, so none of these can be skipped by accident; what can go wrong is
a wrong answer. Work down the list in Play Console → **Policy** → **App
content** (the menu has moved between releases of the console; search for the
form's name if it is not there), then the store listing.

Items marked *confirm* were not read on Google's own pages for the audit of
2026-12-30. Answer what the console asks, in its wording.

- [ ] **Play App Signing** is enrolled and the upload key is backed up
      ([Android signing](#android-signing)).
- [ ] **Privacy policy**: `https://liberatedbread.com/privacy/`.
- [ ] **App access**: all functionality is available without special access.
      The app has no login of its own. The iRobot, eufyMake and Casambi forms
      are optional sign-ins to the user's own account with that device
      maker, not a way in to the app. If the form has a notes field, add the
      no-hardware sentences from [Review](#review).
- [ ] **Ads**: answer *yes*. The banner is a promotion of ours whose link is
      an affiliate one, and declaring "no ads" while shipping it is a policy
      violation. It is not an ad network: `lib/services/ad_banner_service.dart`
      fetches one JSON file from `liberatedbread.com`, and `pubspec.yaml`
      links no advertising SDK.
- [ ] **Advertising ID**: *no*. Nothing in the app reads it, and the source
      manifest has no `com.google.android.gms.permission.AD_ID`. A plugin can
      merge one in, so read the permission list `verify_aab.py` prints for
      the bundle you upload before answering. *Confirm* that the console
      still asks every app.
- [ ] **Content rating**: answer the IARC questionnaire truthfully. No
      violence, sexual content, gambling or user-to-user communication. If
      it asks about health or medical information, the app shows readings
      and reference ranges from the user's own devices. Accept the rating
      that results.
- [ ] **Target audience and content**: adults (18 and over; 13 and over is
      the youngest that fits). Never a group under 13: the app is not
      directed at children and has an ad.
- [ ] **Health apps declaration**: fill it in. It is required for every
      app on a closed, open or production track, whether or not it has
      health features (Google's help answer 14738291, read 2026-12-30), and this app has them: it
      reads blood pressure cuffs, pulse oximeters, glucose meters,
      thermometers, scales and heart-rate straps over the standard Bluetooth
      profiles, keeps blood-pressure, oximeter, weight, body-temperature and
      breath-alcohol history on the phone, and shows reference ranges. Answer:
  - *Medical ▸ Diseases and Conditions Management*: **ticked**, for reading
    and logging the user's own readings on the phone: blood pressure,
    oximetry, body temperature and breath alcohol.
  - *Health and fitness ▸ Activity and Fitness*: **ticked**, for the
    treadmills and walking pads.
  - *Health and fitness ▸ Nutrition and Weight Management*: **ticked**, for
    the scale readings the app keeps and charts. *Confirm* the label.
  - "My app doesn't provide any health features": **not ticked**.
  - The medical-device option: **not ticked**. That is for regulated apps,
    and this is not one.
  - Nothing else, unless a label describes something the app does.

  The first two labels are the form's as the audit recorded them; the
  console's wording may differ at the time of filing, so tick the entries that say
  the same thing. The declaration brings a listing requirement with it: the
  disclaimer and hardware sentences in the
  [Play listing copy](#play-listing-copy). Write down what was ticked in the
  release record.
- [ ] **Data safety**: see [the answers below](#data-safety).
- [ ] **Government apps**, **Financial features**, **News apps**: *no* to
      each (not a government app, no financial features, not a news app).
      *Confirm* which of these the console shows; answer any other pending
      declaration on that page the same way, from what the app does.
- [ ] **Foreground service**: nothing to declare. The app's manifest
      requests no `FOREGROUND_SERVICE` permission. `geolocator_android`
      merges a `<service>` with `foregroundServiceType="location"` and no
      permission, which the app never starts. If a `FOREGROUND_SERVICE_*`
      permission ever shows up in the list `verify_aab.py` prints, the
      console will ask for a declaration and a video.
- [ ] **Location permission declaration**: see
      [below](#location-permission-declaration); file early if asked.
- [ ] **Target API level and 16 KB pages**: nothing to answer.
      `android/app/build.gradle` takes `targetSdk` from the pinned Flutter
      (36), which is what Play asked of new apps and updates when the audit
      read its page, and `verify_aab.py` fails a bundle whose 64-bit
      libraries are not aligned for 16 KB pages
      ([Step 4](#4-build-and-inspect-the-artifacts)). It does not check
      `targetSdk`, so look at the bundle's details in Play Console after the
      upload.
- [ ] **Open testing**: set the track up for the
      [public beta](#public-betas). The developer account is about ten years
      old, so the closed test of 12 testers for 14 days that Play asks of
      personal accounts created after 13 November 2023 does not apply.
- [ ] **Main store listing**: the [Play listing copy](#play-listing-copy)
      below, a 512×512 icon, a 1024×500 feature graphic, and at least two
      phone screenshots. The art is in `assets/promo/` (see its README to
      regenerate or recapture it); the screenshots there are stale, see
      [Before you press submit](#before-you-press-submit).

### Data safety

- **Microphone** (`RECORD_AUDIO`): used only for lights that follow music, and
  processed on the device. Play does not count that as collected, so it is not
  in the data safety form.
- **Health readings**: not in the form either. They are kept on the phone
  (and in its backups if those are on), are never part of a device report,
  and are not sent to us. The user can share them as a file.
- **Declare Approximate location**, collected and shared
  with third parties (RepeaterBook, myGMRS), optional, processed ephemerally,
  purpose *App functionality*; then the two report entries below, and
  nothing else unless the email decision after them goes the other way.
  Since the Radio tab's "Suggest channels near me" (PR #67), a repeater
  search the user starts reads one position on the phone, works out the US state(s) or Canadian province(s) in range on the phone
  (`lib/services/us_state_resolver.dart`), and sends those state codes to
  each directory the user has turned on: RepeaterBook with the user's own
  access token, myGMRS anonymously. Coordinates never leave the phone; the
  app remembers the last position on the phone only, rounded to about 1 km,
  until the user taps *Forget location* on the Repeater sources screen.
  Declaring is the choice that cannot be wrong: the user-initiated and
  ephemeral-processing exemptions might cover it, but the RepeaterBook request
  is not anonymous (it carries the user's token), so the app cannot vouch for
  what that directory keeps. The RepeaterBook token and the iRobot, eufyMake
  and Casambi sign-ins are the user's own credentials sent to the service that
  issued them, disclosed where they are entered, the same way the App Store
  runbook treats them. The banner check is anonymous.
  **Also declare** *App info and performance ▸ Diagnostics*:
  - collected: **yes**; shared: **no**;
  - processed ephemerally: **no** (reports are stored for triage);
  - required or optional: **"Users can choose whether this data is
    collected"**. This is Play's own wording for user-initiated collection,
    and it is accurate: nothing is sent without a tap;
  - purpose: **App functionality**.

  **And declare** *App activity ▸ Other user-generated content*, with the
  same answers (collected, not shared, not ephemeral, users can choose,
  App functionality). This is the optional note a user may type in the
  report's details box.

  These cover the device or radio report a user chooses to send from the
  "unexpected services" / "unexpected response" banner to
  `svc-reports.liberatedbread.com`,
  our own server. It carries no identifier. Play has no exemption for
  user-initiated data that reaches the developer, so it is declared, and the
  optional answer is where Play lets you say it is user-initiated. The iOS
  side is the App Store runbook's Step 7.
- **Email address and account id: an owner decision, still open.** After a
  eufyMake sign-in, and while a eufyMake E1 is on screen away from its own
  network, the user's eufyMake account id and email log in to eufyMake's
  broker (`lib/services/uv/e1_link.dart`). The iRobot and Casambi sign-ins
  send their credentials once. Google's form defines "collected" as data
  the app transmits off the device, and its page does not say how a user
  signing in to their own account with someone else counts; its nearest
  example, a user uploading to their own cloud account, points towards not
  declaring. Two honest answers:
  - *Keep it out*, as the paragraph above does: the credentials go to the
    service that issued them, never to us. Then write that sentence here,
    with the date, as the decision.
  - *Declare it*, the conservative answer: *Personal info ▸ Email address*
    and *Personal info ▸ User IDs*, collected **yes**, shared **no**,
    "Users can choose whether this data is collected", not ephemeral,
    purposes *App functionality* and *Account management*.

  Data safety answers are checked against the app after publication rather
  than at first review, so a wrong one surfaces later, not at submission.
- **Security practices** (the form's last questions):
  - *Is all of the user data encrypted in transit?* **Yes**: the report goes
    to `svc-reports.liberatedbread.com` over https, and both repeater
    directories are https.
  - *Do you provide a way for users to request that their data is deleted?*
    **No**: a report carries no identifier, so there is nothing to find a
    user's report by. The last position is deleted on the phone with
    *Forget location*.

### Location permission declaration

- The app requests
  `ACCESS_FINE_LOCATION` (foreground only, never background). Check first
  whether Play still asks for the declaration: its location form is about
  background access, which this app does not request. If it does ask, file
  early, since review can take days to weeks, and name both uses:
  - Android 11 and earlier need location permission for any BLE scan;
  - on the Radio tab, "Suggest channels near me" reads one position when the
    user taps it, in the foreground, to find repeaters in range. Only the US
    state(s) or Canadian province(s) derived from it are sent, to the directories the user turned on.

  There is no fallback that keeps the radio feature. `neverForLocation` on
  `BLUETOOTH_SCAN` with the location permissions capped at API 30 fixes the
  BLE half, but geolocator then finds no location permission in the manifest
  on Android 12+ and the repeater search fails there; the cap means dropping
  location-based suggestions on Android.

### Play listing copy

*Draft: read it before pasting, as with the App Store copy.* Play Console →
**Grow users** → **Store presence** → **Main store listing**. It is the App
Store description with two changes Play's Health Content and Services policy
asks of an app with health features that is not a medical device (Google's
help answer 16679511, read 2026-12-30): the disclaimer sentence, in Google's
words, with a reminder to consult a healthcare professional, and a plain
statement of the external hardware the readings need. Keep device makers'
names out of the title and the short description.

**App name (≤30 chars):** Liberated Bread

**Short description (≤80 chars):**
> Control your own Bluetooth and Wi-Fi devices directly. No account needed.

**Full description (≤4000 chars; paste each paragraph as one line):**
> Liberated Bread is a universal remote for the devices on your own network. It
> talks to them directly, over Bluetooth Low Energy and your local Wi-Fi, with
> no account required, no cloud relay of ours, and nothing collected unless you
> choose to send it.
>
> It ships with a catalogue of device profiles and can discover and control a
> wide range of gear, including smart plugs and bulbs, media players and TVs,
> air purifiers, robot vacuums, treadmills and walking pads, label printers,
> cameras, handheld radios and more, plus a bridge to your own Home Assistant
> server. The app controls hardware you already own: without a supported
> device nearby there is nothing for it to find.
>
> Health readings: Liberated Bread can show, and keep on your phone, the
> readings of a compatible Bluetooth device that you own, such as a blood
> pressure cuff, pulse oximeter, glucose meter, thermometer, scale or heart
> rate strap. That external device is required; the phone measures nothing
> itself. Liberated Bread is not a medical device and does not diagnose,
> treat, cure, or prevent any medical condition. Always consult a healthcare
> professional for medical advice, diagnosis, or treatment.
>
> Privacy by design: when we can, we route commands locally, and nothing about
> them is reported to us on its own. We prioritise compatibility, so in some
> cases the app may use a device maker's cloud: one UV printer is controlled
> on your own network when your phone is on it, and through its maker's cloud,
> under your own account, when it is not. The app makes no account. The only
> connections it opens beyond your own devices are ones you can see and
> choose: an anonymous check for an in-app banner, downloading a
> device-profile pack if you install one, your own Home Assistant server if
> you configure it, and, if you pick the account route for a robot vacuum, a
> UV printer or a Bluetooth lighting network, a sign-in to its maker's cloud
> to read the password or key it needs. When you ask for radio channels near
> you, only the US state(s) or Canadian province(s) within your search radius
> go to the repeater directories you have turned on (myGMRS, and RepeaterBook
> with your own access token); your position stays on your phone. And if a
> device does something its profile doesn't describe, the app offers to send
> us a diagnostics report so we can fix the profile, with a note if you want
> to add one. It is only ever sent when you tap Send, it shows you exactly
> what it contains first, and it carries no addresses or identifiers, and no
> name you gave the device (a Bluetooth device's own advertised name is
> included).
>
> The banner inside the app is a promotion of ours and its link is an
> affiliate link.
>
> This is independent, community-maintained software provided as-is, not
> affiliated with or endorsed by any device maker. Please read the in-app
> terms and the disclaimer at https://liberatedbread.com/disclaimer/ before
> use. Some supported devices (for example light-based beauty devices) can
> cause harm if used incorrectly; always follow the manufacturer's own safety
> guidance. Do not rely on the app for anything safety-critical: a reading it
> shows is a personal log, never a basis for a medication dose, and an
> alarm's own buzzer, not a notification, is what warns you.

**Release notes (≤500 chars):** `notes-play.txt`, written by hand
([Before you press submit](#before-you-press-submit)).

## Websites

These must resolve for as long as the listings exist. The first-launch Terms
gate links `/privacy/` and `/disclaimer/`, so those two must be live before
anyone opens a store build. None of them may look unfinished: on 2026-12-30
every page carried an "Under construction" badge in its footer, which has to
go before a reviewer opens the support or privacy link
([Before you press submit](#before-you-press-submit)).

| URL | Needed by |
| --- | --- |
| `liberatedbread.com/privacy/` | both stores (required), the Terms gate |
| `liberatedbread.com/disclaimer/` | the Terms gate, the App Store description |
| `liberatedbread.com/about/` | App Store support URL: it must show a way to reach you (it had the support address on 2026-12-30; the home page did not) |
| `liberatedbread.com/` | App Store marketing URL, Play website |
| `liberatedbread.com/app/banner.json` | the app (live; keep it https) |
| `liberatedbread.com/shop/` | the banner's link (live) |

The privacy page should say what the code does:

- no accounts, analytics or tracking;
- device control stays on Bluetooth and the local network, except for a
  eufyMake E1 that is not on the phone's network (below);
- the only connections beyond the user's own devices are:
  - the anonymous banner check;
  - spec-pack downloads the user starts;
  - their own Home Assistant server;
  - a one-time sign-in to iRobot's cloud, only if the user picks that route
    for a robot vacuum, to read the robot's local password;
  - a one-time sign-in to eufyMake's cloud, only if the user picks that route
    for a eufyMake printer, to read each printer's keys;
  - eufyMake's MQTT broker, after that sign-in and only while a eufyMake E1 is
    on screen and was not reached on the local network, which is tried
    first: the user's account id and email, the printer's status and the
    tasks the user starts;
  - a one-time sign-in to Casambi's cloud, only if the user picks that route
    for a Casambi light, to read the key of its lighting network;
  - a repeater search the user starts on the Radio tab: the US state(s) or Canadian province(s) in
    range, never coordinates, to myGMRS (`api.mygmrs.com`, anonymous) and,
    once the user pastes their own access token, to RepeaterBook
    (`www.repeaterbook.com`, with that token; saving the token also checks it
    there once). Each directory can be turned off;
  - a diagnostics report about a device that did something its profile does
    not describe (an unexpected service, or a response the app could not
    read: a Wi-Fi reply's field names, never their values, or up to 32 bytes
    of a Bluetooth value that would not decode), sent to
    `svc-reports.liberatedbread.com` and/or by email to
    `svc-reports@liberatedbread.com`, **only when the user taps Send**. It
    shows its contents first, carries no addresses, names or identifiers,
    and the server keeps no IP address. A radio's report names its
    programming profile and what the radio answered, never its id, name or
    memory. If the user types a note in the optional details box, the note
    goes too;
- the last position used for a repeater search stays on the phone, rounded to
  about 1 km, until the user forgets it;
- microphone: used only while "Follow music with this phone" is switched on.
  Each piece of sound becomes a loudness and a colour on the phone and is
  dropped; nothing is recorded, stored or sent;
- camera and photos: a picture the user takes or picks is used only to print
  on their label printer or show on their LED panel. It goes to that device
  and nowhere else. The app adds a picture to the photo library only when
  the user picks "Save Image" for a print file they exported;
- health readings (blood pressure, pulse oximetry, weight, body temperature,
  breath alcohol and the like) that a device hands over are kept on the phone, and in its backups if those are
  on. They are never part of a report and are not sent to us. The user can
  share them as a file, to an app of their choosing;
- the banner is an affiliate link.

`ios/Runner/PrivacyInfo.xcprivacy` and Step 7 of
`docs/APP_STORE_SUBMISSION.md` make the same claims; keep all three in step.
A new outbound client means a new bullet in each (and
`test/platform/ios_privacy_manifest_test.dart` fails until the manifest has
one).

## Review

The likeliest first rejection is that **the reviewer has no IoT devices**.
Under Guideline 2.1, an app that controls hardware the reviewer does not own
looks like it does nothing. The second likeliest is a question about
something the reviewer can open without hardware: a sign-in form, a
permission prompt, the Device Spec Packs screen. The notes below answer
both. Every sentence was checked against the code when it was written
(2026-12-30); check it again if the feature it describes has changed, and
paste nothing that is no longer true.

In App Store Connect → **App Review Information**, leave **Sign-in
required** unticked, and say in the notes:

- the app controls the user's own Bluetooth and local-network devices.
  "No devices found" is correct behaviour on a network with no supported
  hardware, and the attached video shows the app with real devices;
- the app has no account of its own and nothing to sign in to. Three forms
  are optional sign-ins to the user's existing account with a device maker:
  "iRobot sign-in" and "eufyMake sign-in" in the More menu, and the Casambi
  network sign-in on a Casambi light's page. Each sends the credentials
  straight to that maker, to read the password or key the user's own device
  needs, and says so on the form. Nothing else in the app depends on them.
  No demo account is supplied because these are other companies' accounts
  tied to hardware the user owns;
- the app has no server of its own for device control. Its one server,
  `svc-reports.liberatedbread.com`, receives a diagnostics report only when
  the user taps Send on a banner about a device that did something its
  profile does not describe. The report is shown first. That is
  user-initiated, and declared as Other Diagnostic Data and, for the
  optional note, Customer Support;
- what each permission is for:
  - Bluetooth and Local Network: finding and controlling the user's
    devices (and reaching their Home Assistant server, if they set one up);
  - Location: only when the user taps "Suggest channels near me" on the
    Radio tab. The position stays on the phone; only the US state(s) or
    Canadian province(s) in range go to the repeater directories the user
    turned on;
  - Microphone: only while "Follow music with this phone" is switched on
    for a light. Nothing is recorded, stored or sent;
  - Camera and Photos: only to take or pick a picture to print on a label
    printer or show on an LED panel; and to add an exported print file to
    Photos when the user picks "Save Image" in the share sheet;
- "Export tokens & passwords" (More menu) shows the user the secrets the
  app already holds for their devices and copies them to the clipboard or
  hands a file to the system share sheet. It opens no connection and sends
  nothing to us;
- the banner is a promotion of ours with an affiliate link (a general one,
  or one for supplies that suit a device the user has), read from a JSON
  file on `liberatedbread.com` by an anonymous request. There is no
  advertising SDK and no advertising identifier;
- device-profile packs (More menu → Device Spec Packs) are declarative YAML
  data read by the app's built-in engine: how a device identifies itself
  and which messages it understands. They are downloaded only when the user
  asks, contain no executable code or scripts, and cannot add screens or
  capabilities beyond those compiled into the binary (Guideline 2.5.2);
- health readings: the app is not a medical device and is paired with no
  particular one. For a blood pressure cuff, pulse oximeter, glucose meter
  or similar device that implements the standard Bluetooth health profiles,
  it displays the reading the user's own device already measured. It keeps
  readings on the phone, charts them over time, and hands them to the system
  share sheet as a CSV file only when the user taps Share; nothing is sent to
  us. The phone measures nothing and the app suggests no dose. The reference ranges it
  shows are general categories from the sources it links, labelled as not
  a diagnosis, with a line telling the user to contact their healthcare
  provider, and the first-launch Terms say a number from the app must never
  decide a dose. We do not make any such hardware and hold no regulatory
  clearance for it;
- the Radio tab plans channels for the user's own handheld radio, which is
  programmed over the radio's own Bluetooth, as its manufacturer's software
  does. The phone transmits nothing on those frequencies itself, and
  widening a radio's transmit range sits behind a dialog that says
  transmitting there without authorisation is unlawful.

Two things the notes do not say, and when that changes:

- **MFi.** Nothing. The build declares no accessory protocol
  ([Brother MFi: not declared yet](APP_STORE_SUBMISSION.md#brother-mfi-not-declared-yet)).
  When Brother has issued a PPID and the key is back, add: "MFi PPID: …
  (Brother P-touch and QL label printers, protocol `com.brother.ptcbp`)".
- **Vendor accounts.** Still open
  ([Before you press submit](#before-you-press-submit)). If the owner
  decides to lend App Review a throwaway account with one of the three
  makers, give it here and change the "no demo account" sentence to match.

The same notes go into TestFlight's Test Information for the
[public beta](#public-betas), whose review comes first.

If App Review asks under Guideline 5.2.2 whether the app is permitted to
use the makers' services: the user signs in to their own account to fetch
the key for hardware they own, nothing is relayed through a server of ours,
and we have no agreement with the makers and hold no written permission.
The fallback, if Apple requires one, is to ship iOS without the account
routes, as GE Cync is already left out of the iOS build. A robot vacuum and
a Casambi network can still be set up by typing the password or key in by
hand; a eufyMake printer has no such route, so it would go with its
sign-in.

**The video.** Record the store build (the TestFlight install) on a real
iPhone, early enough to give TestFlight App Review the link too, with a Bluetooth device and a device on the local network in frame:
launch, the Terms, the permission prompts, a scan, a connection, one
control. Do it during [Step 6](#6-validate-the-exact-store-artifacts). Put
it at a stable URL and give the link in the notes. A mock-mode recording
from a Simulator (`xcrun simctl io booted recordVideo demo.mp4`) may go
with it, labelled as showing simulated devices, but it is not a substitute:
the store build has no demo mode (mock mode is a compile-time switch the
release scripts never set), so what the reviewer installs cannot show what
that recording shows.

The rest of the Apple side, including the Guideline 2.2 wording rules, is
in the runbook. Play's **App access** form takes the first two bullets.

## When a bug report arrives

Line one of the report is the stamp. `git checkout` the tag, or the SHA after
`-g`, and reproduce there. The vendored specs are a subtree, so that checkout
has the device catalogue that shipped. A bare SHA is an untagged commit, from
an ad-hoc IPA or an `LB_RELEASE_UNTAGGED=1` build: check it out directly.
`-dirty` means no commit matches the build exactly. `dev build` means it did
not come from a release, so ask where it came from.
