#!/usr/bin/env bash
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
#
# Liberated Bread Mobile — run the integration suites on a PHYSICAL iPhone.
#
# The Simulator has no Bluetooth radio, no Local Network privacy and not the
# keychain a shipped app gets, so the CI device jobs prove the state machines
# in mock mode and nothing else. This script runs the suite that only a phone
# can answer — integration_test/device_hardware_test.dart, the shipping
# services against the real radio, Wi-Fi and keychain — and, with --all, the
# same mock-mode aggregate CI runs on the Simulator, so a regression that only
# shows on a device is caught on one.
#
# Usage:
#   ./scripts/run-ios-device-tests.sh                 # hardware suite, first paired iPhone
#   ./scripts/run-ios-device-tests.sh --all           # ...then ci_all_test.dart in mock mode
#   ./scripts/run-ios-device-tests.sh --all --allow-keychain-wipe  # ...including the keychain suite, which WIPES this phone's app keychain
#   ./scripts/run-ios-device-tests.sh --all --no-printing  # ...without printing_test.dart (the release runs this way)
#   ./scripts/run-ios-device-tests.sh --device HK16   # a specific UDID or name
#   ./scripts/run-ios-device-tests.sh --list          # paired iPhones, then exit
#   ./scripts/run-ios-device-tests.sh --if-present    # exit 0 (not 2) when no iPhone is paired
#   ./scripts/run-ios-device-tests.sh --expect-lan-devices   # a silent Wi-Fi scan is a FAILURE
#   ./scripts/run-ios-device-tests.sh --live-ble-name "SD-1234"  # also connect to that peripheral
#   ./scripts/run-ios-device-tests.sh --live-ble-any             # ...or to the nearest connectable one
#   ./scripts/run-ios-device-tests.sh --live-ble-sequence "GVH5075,Airthings"  # connect to each, in order, twice over (name prefixes)
#   ./scripts/run-ios-device-tests.sh --launcher flutter   # `flutter test -d`, see below
#   ./scripts/run-ios-device-tests.sh --launcher flutter -- --verbose  # extras for `flutter test`
#
# HOW THE SUITE REACHES THE PHONE
#
# By default (--launcher xcodebuild) each suite is built as the Runner app's
# Dart target and run through `xcodebuild test` on the RunnerTests XCTest
# target (ios/RunnerTests/RunnerTests.m hosts it): the Dart tests come back
# as individual XCTest cases, an .xcresult bundle lands under
# build/ios-device-tests/, and nothing needs Xcode.app. That matters because
# `flutter test -d <udid>` (--launcher flutter) attaches a debugger through
# Xcode.app on iOS 17+, which needs macOS to let this shell control Xcode —
# an Automation prompt that a script cannot answer, and a hang when it is
# never answered. The flutter lane still streams output live and is the one
# to use from a shell that has that permission.
#
# Either way, watch the phone: a fresh install raises the Bluetooth and Local
# Network alerts and the suite waits for you to answer them.
#
# THE MULTICAST ENTITLEMENT
#
# ios/Runner/Runner.entitlements declares com.apple.developer.networking.multicast,
# which Apple grants by manual request. Until the App ID carries it, no
# provisioning profile does either, and a signed device build FAILS at
# codesign ("doesn't include the ... entitlement"). So, by default, this
# script looks for a profile on this Mac that carries the entitlement and,
# finding none, builds with the entitlements file temporarily EMPTIED — the
# original is restored on every exit path, and `git status` is checked
# afterwards. The hardware suite is told (LB_MULTICAST_ENTITLED=false) so it
# treats a silent Wi-Fi scan as expected rather than as a finding.
#
#   --strip-multicast   always build without the entitlement
#   --keep-multicast    never touch the file (the grant has landed and the
#                       profile was regenerated)
#
# What a stripped build cannot test is exactly the thing the hardware
# checklist says needs the phone: whether an entitled scan hears the
# network. Everything
# else in the suite is unaffected.
#
# Exit codes: 0 all green; 1 a test failed or a build failed; 2 no iPhone
# paired (0 with --if-present).

set -euo pipefail

FLUTTER_HOME="${FLUTTER_HOME:-$HOME/.flutter-sdk}"
export PATH="${FLUTTER_HOME}/bin:$HOME/.cargo/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

log()  { printf '\033[1;32m[ios-device-tests]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[ios-device-tests]\033[0m %s\n' "$*"; }
err()  { printf '\033[1;31m[ios-device-tests]\033[0m %s\n' "$*" >&2; }

# shellcheck source=ios-device-select.sh
source "$SCRIPT_DIR/ios-device-select.sh"
source "$SCRIPT_DIR/regen-bindings.sh"
source "$SCRIPT_DIR/regen-spec-index.sh"

usage() {
  awk 'NR > 4 && /^#/ { sub(/^# ?/, ""); print; next } NR > 4 { exit }' "${BASH_SOURCE[0]}"
}

# ── parse args ───────────────────────────────────────────────────────────────

DEVICE_ID=""
LIST_ONLY=false
RUN_ALL=false
ALLOW_KEYCHAIN_WIPE=false
NO_PRINTING=false
IF_PRESENT=false
EXPECT_LAN=false
LIVE_BLE_NAME=""
LIVE_BLE_ANY=false
LIVE_BLE_SEQUENCE=""
MULTICAST_MODE="auto"   # auto | strip | keep
LAUNCHER="${LB_IOS_LAUNCHER:-xcodebuild}"   # xcodebuild | flutter
TEST_TIMEOUT="${LB_TEST_TIMEOUT:-900s}"
PASSTHROUGH=()

while (( $# > 0 )); do
  case "$1" in
    --device)
      [[ $# -lt 2 ]] && { err "--device requires a UDID or device name."; exit 2; }
      DEVICE_ID="$2"; shift 2 ;;
    --list)              LIST_ONLY=true; shift ;;
    --all)               RUN_ALL=true; shift ;;
    --allow-keychain-wipe) ALLOW_KEYCHAIN_WIPE=true; shift ;;
    --no-printing)       NO_PRINTING=true; shift ;;
    --if-present)        IF_PRESENT=true; shift ;;
    --expect-lan-devices) EXPECT_LAN=true; shift ;;
    --live-ble-name)
      [[ $# -lt 2 ]] && { err "--live-ble-name requires the advertised name."; exit 2; }
      LIVE_BLE_NAME="$2"; shift 2 ;;
    --live-ble-any)      LIVE_BLE_ANY=true; shift ;;
    --live-ble-sequence)
      [[ $# -lt 2 ]] && { err "--live-ble-sequence requires a comma-separated list of advertised-name prefixes."; exit 2; }
      LIVE_BLE_SEQUENCE="$2"; shift 2 ;;
    --strip-multicast)   MULTICAST_MODE="strip"; shift ;;
    --keep-multicast)    MULTICAST_MODE="keep"; shift ;;
    --timeout)
      [[ $# -lt 2 ]] && { err "--timeout requires a value such as 900s."; exit 2; }
      TEST_TIMEOUT="$2"; shift 2 ;;
    --launcher)
      [[ $# -lt 2 ]] && { err "--launcher requires xcodebuild or flutter."; exit 2; }
      LAUNCHER="$2"; shift 2 ;;
    -h|--help)           usage; exit 0 ;;
    --)                  shift; PASSTHROUGH+=("$@"); break ;;
    *)                   err "unknown argument: $1"; usage >&2; exit 2 ;;
  esac
done
case "$LAUNCHER" in
  xcodebuild|flutter) ;;
  *) err "--launcher must be xcodebuild or flutter (got '$LAUNCHER')."; exit 2 ;;
esac
# The wipe opt-in only reaches keychain_accessibility_test.dart through the
# --all aggregate. Passed alone it defined nothing and said nothing, and an
# operator who typed it on purpose was left believing the suite had run.
if [[ "$ALLOW_KEYCHAIN_WIPE" == "true" && "$RUN_ALL" != "true" ]]; then
  err "--allow-keychain-wipe does nothing without --all: keychain_accessibility_test.dart runs only in the mock-mode aggregate."
  exit 2
fi
# The same for --no-printing: printing_test.dart runs only in the aggregate.
if [[ "$NO_PRINTING" == "true" && "$RUN_ALL" != "true" ]]; then
  err "--no-printing does nothing without --all: printing_test.dart runs only in the mock-mode aggregate."
  exit 2
fi
# Everything after `--` is `flutter test` arguments, and only the flutter lane
# has a `flutter test` to give them to. The xcodebuild lane never referenced
# PASSTHROUGH, so `-- --plain-name "live BLE"` on the DEFAULT launcher was
# parsed, stored and silently dropped: the full suite ran unfiltered and said
# nothing. Refused rather than ignored.
if (( ${#PASSTHROUGH[@]} > 0 )) && [[ "$LAUNCHER" != "flutter" ]]; then
  err "arguments after -- are passed to \`flutter test\`, which only --launcher flutter runs."
  err "Re-run with: --launcher flutter -- ${PASSTHROUGH[*]}"
  exit 2
fi

# ── platform and tools ───────────────────────────────────────────────────────

if [[ "$(uname -s)" != "Darwin" ]]; then
  err "Running on an iPhone needs macOS with Xcode. See docs/ios-from-linux.md."
  exit 1
fi
for cmd in flutter xcrun python3 security plutil; do
  if ! command -v "$cmd" &>/dev/null; then
    err "$cmd not found. Install Xcode and its command-line tools."
    exit 1
  fi
done

cd "$PROJECT_DIR"

if [[ "$LIST_ONLY" == "true" ]]; then
  list_ios_devices
  exit 0
fi

# ── the phone ────────────────────────────────────────────────────────────────

UDID=""
# `pick_rc=$?` MUST be read from a plain `|| pick_rc=$?`, never from inside
# `if ! UDID="$(pick_ios_device …)"`: the `!` inverts the pipeline's status, so
# `$?` in that branch is always 0 — which made `exit "$pick_rc"` exit 0 with no
# phone attached, reporting a run that could not happen as a pass.
pick_rc=0
UDID="$(pick_ios_device "$DEVICE_ID")" || pick_rc=$?
if (( pick_rc != 0 )); then
  # Exit 2 only. The picker also exits 1 when `flutter devices --machine` could
  # not be parsed — a broken or missing flutter, or one printing a banner ahead
  # of the JSON — and that is a toolchain failure, not an absent phone.
  # Swallowing it made an unattended --if-present run report success while
  # nothing could have run at all.
  # 2 only, never 3: exit 3 is "a phone is here, but not the one --device
  # named", which is a mistake to report, not hardware to skip. Swallowing it
  # said "no phone; nothing to run" with a phone plugged in and exited 0.
  if [[ "$IF_PRESENT" == "true" && "$pick_rc" -eq 2 ]]; then
    warn "No paired iPhone; nothing to run (--if-present)."
    exit 0
  fi
  exit "$pick_rc"
fi
log "iPhone: $UDID"

# ── the multicast entitlement ────────────────────────────────────────────────

ENTITLEMENTS="ios/Runner/Runner.entitlements"
MULTICAST_KEY="com.apple.developer.networking.multicast"

# Any installed profile that carries the entitlement. Deliberately not
# narrowed to this bundle id: Xcode regenerates the automatic profile as
# capabilities change, and the question is only whether Apple has granted
# the capability to this team at all.
profile_has_multicast() {
  local p decoded
  for p in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"/*.mobileprovision \
           "$HOME/Library/MobileDevice/Provisioning Profiles"/*.mobileprovision; do
    [[ -f "$p" ]] || continue
    # Read all of it into a variable rather than piping into grep -q: grep
    # exits at the first match, security takes SIGPIPE, and pipefail turns a
    # profile that DOES carry the key into a failed pipeline. Larger ad-hoc
    # profiles (many device UDIDs) exceed the pipe buffer and would lose the
    # entitlement detection.
    decoded="$(security cms -D -i "$p" 2>/dev/null || true)"
    if grep -q "$MULTICAST_KEY" <<<"$decoded"; then
      return 0
    fi
  done
  return 1
}

ENTITLEMENTS_BACKUP=""
restore_entitlements() {
  if [[ -n "$ENTITLEMENTS_BACKUP" && -f "$ENTITLEMENTS_BACKUP" ]]; then
    cp "$ENTITLEMENTS_BACKUP" "$ENTITLEMENTS"
    rm -f "$ENTITLEMENTS_BACKUP"
    ENTITLEMENTS_BACKUP=""
    log "Restored $ENTITLEMENTS"
  fi
}
trap restore_entitlements EXIT

strip_entitlements() {
  ENTITLEMENTS_BACKUP="$(mktemp)"
  cp "$ENTITLEMENTS" "$ENTITLEMENTS_BACKUP"
  cat > "$ENTITLEMENTS" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict/>
</plist>
PLIST
  plutil -lint "$ENTITLEMENTS" >/dev/null
  warn "Building WITHOUT $MULTICAST_KEY (no provisioning profile on this Mac carries it)."
  warn "The Wi-Fi scan will hear nothing; the suite has been told to expect that."
}

MULTICAST_ENTITLED=true
# What the tree looked like BEFORE anything below touches it, so the check at
# the end reports only what the BUILD changed — not edits the developer had in
# progress, and not the entitlements file the strip case rewrites (and the
# restore puts back): snapshotting after the strip made every auto/strip run
# end with a false "the build changed tracked files" naming Runner.entitlements,
# training the reader to ignore the one check meant to catch real drift.
TREE_BEFORE="$(git status --porcelain -- ios macos .gitignore pubspec.lock)"

case "$MULTICAST_MODE" in
  keep)  log "Keeping $ENTITLEMENTS as committed (--keep-multicast)." ;;
  strip) strip_entitlements; MULTICAST_ENTITLED=false ;;
  auto)
    if profile_has_multicast; then
      log "A provisioning profile with $MULTICAST_KEY is installed; keeping the entitlement."
    else
      strip_entitlements; MULTICAST_ENTITLED=false
    fi ;;
esac

# ── build inputs ─────────────────────────────────────────────────────────────

regen_frb_bindings
regen_spec_index
if [[ ! -d ".dart_tool" ]]; then
  log "flutter pub get"
  flutter pub get
fi

# ── run ──────────────────────────────────────────────────────────────────────

DEFINES=(
  --dart-define=LB_HARDWARE=true
  --dart-define=LB_MULTICAST_ENTITLED="$MULTICAST_ENTITLED"
)
[[ "$EXPECT_LAN" == "true" ]] && DEFINES+=(--dart-define=LB_EXPECT_LAN_DEVICES=true)
[[ -n "$LIVE_BLE_NAME" ]] && DEFINES+=(--dart-define=LB_LIVE_BLE_NAME="$LIVE_BLE_NAME")
[[ "$LIVE_BLE_ANY" == "true" ]] && DEFINES+=(--dart-define=LB_LIVE_BLE_ANY=true)
[[ -n "$LIVE_BLE_SEQUENCE" ]] && DEFINES+=(--dart-define=LB_LIVE_BLE_SEQUENCE="$LIVE_BLE_SEQUENCE")

LOG_DIR="build/ios-device-tests"
mkdir -p "$LOG_DIR"

# Both lanes point ios/Flutter/Generated.xcconfig at the suite
# (FLUTTER_TARGET, DART_DEFINES): the xcodebuild lane's --config-only build
# and the flutter lane's `flutter test -d`, which builds through Xcode. It is
# gitignored and Flutter rewrites it on every build, but an Xcode GUI build
# in between (the Product > Profile the exit advice names) would otherwise
# build the test app instead of the real one — so put it back on exit.
XCCONFIG="ios/Flutter/Generated.xcconfig"
XCCONFIG_BACKUP=""
restore_xcconfig() {
  if [[ -n "$XCCONFIG_BACKUP" && -f "$XCCONFIG_BACKUP" ]]; then
    cp "$XCCONFIG_BACKUP" "$XCCONFIG"
    rm -f "$XCCONFIG_BACKUP"
    XCCONFIG_BACKUP=""
  fi
}
# Both lanes leave the suite's build installed as the app: the xcodebuild
# lane's Profile Runner (which launches from the home screen) and the
# flutter lane's debug one, each with the suite as its Dart entrypoint and
# its dart-defines compiled in. Opening that from the icon reruns the suite
# against the app's real data, the keychain wipe included when
# --allow-keychain-wipe put LB_KEYCHAIN_WIPE_OK into it. Nothing here
# reinstalls the real app (that needs a signed build of lib/main.dart), so
# say so on every exit, Ctrl-C included, once a suite has been installed.
TEST_BUILD_ON_PHONE=false
# "true" only while every xcodebuild run so far stopped at a build or signing
# error, before anything could be installed (an unregistered phone, a missing
# profile). The warning below is then false, and it sent the operator to
# reinstall an app nothing had replaced. Anything else, a run cut short
# included, leaves it "false" and the warning stands.
NOTHING_INSTALLED=false
TEST_BUILD_ON_PHONE_RUNS=0
BUILD_STOPPED_RE="isn't registered in your developer account|No profiles for '|requires a provisioning profile|The following build commands failed|No Account for Team"
# shellcheck disable=SC2317,SC2329  # reached through the trap below, which shellcheck cannot see (SC2317 is 0.9's code for it, the runner's version)
warn_test_build_left() {
  [[ "$TEST_BUILD_ON_PHONE" == "true" ]] || return 0
  [[ "$NOTHING_INSTALLED" != "true" ]] || return 0
  warn "The phone is left on the TEST build: its app icon runs the integration suite, not the app, against the app's real data."
  if [[ "$ALLOW_KEYCHAIN_WIPE" == "true" ]]; then
    warn "That build has LB_KEYCHAIN_WIPE_OK compiled in: launching it from the icon WIPES the app's keychain again."
  fi
  # --release, not the default --hot: since iOS 14 a debug build will not
  # start from the icon once flutter detaches, so the advice would swap a
  # wiping test build for one that does not open at all.
  warn "Put the app back before opening it: ./scripts/run-ios-device.sh --device $UDID --release (a debug build does not launch from the icon), or Product > Profile in Xcode, which installs a Release build (its plain Run builds Debug, and Archive installs nothing)."
}
# shellcheck disable=SC2317,SC2329  # reached through the trap below, which shellcheck cannot see (SC2317 is 0.9's code for it, the runner's version)
cleanup() { stop_keep_awake; restore_xcconfig; restore_entitlements; warn_test_build_left; }
trap cleanup EXIT

# Keep a passcode phone awake between the unlock and the test.
#
# RunnerTests.m disables the idle timer, but only once the test app is up.
# Before that comes a build of two or three minutes, and between two suites
# another: longer than a 2-minute Auto-Lock, and a phone that locks there
# parks xcodebuild at "Unlock … to Continue" with nobody watching. Launching
# an app resets the phone's idle timer, so foreground Settings every
# LB_KEEP_AWAKE_INTERVAL seconds — except while the test Runner is running,
# which would be pushed to the background by it (and keeps itself awake).
#
# The same launch is refused on a locked phone, so this cannot unlock
# anything: it only stops an unlocked phone from locking. LB_KEEP_AWAKE=false
# turns it off.
KEEP_AWAKE_PID=""
# The log of the suite xcodebuild is running now (empty between suites), and
# a record of every time the loop touched the phone, for a run that needs
# explaining afterwards.
KEEP_AWAKE_SUITE_LOG="$LOG_DIR/.keep-awake-suite-log"
KEEP_AWAKE_TRACE="$LOG_DIR/keep-awake.log"
# shellcheck disable=SC2317,SC2329  # reached through the trap above, which shellcheck cannot see (SC2317 is 0.9's code for it, the runner's version)
stop_keep_awake() {
  if [[ -n "$KEEP_AWAKE_PID" ]]; then
    # Its `sleep` first: an orphaned one would hold this script's stdout
    # open, and whatever is reading it, for the rest of the interval.
    pkill -P "$KEEP_AWAKE_PID" 2>/dev/null || true
    kill "$KEEP_AWAKE_PID" 2>/dev/null || true
    wait "$KEEP_AWAKE_PID" 2>/dev/null || true
    KEEP_AWAKE_PID=""
  fi
}
# Whether the test app is, or is about to be, on the phone's screen: the loop
# must not launch Settings over it, which suspends the app and with it the
# suite.
#
# The suite's own log is the signal. From the moment xcodebuild has finished
# building Runner.app (its "Validate …/Runner.app" step) the install and the
# launch follow within the Auto-Lock interval, and once the app has logged a
# line ("Runner[pid:tid]") it is up until xcodebuild exits and keeps itself
# awake (RunnerTests.m).
#
# The phone's process list is NOT a signal, in either direction. A query
# that failed used to read as "no Runner": devicectl does fail now and then
# while xcodebuild holds the phone, Settings came to the front in the middle
# of printing_test, and xcodebuild gave up five minutes later with "The test
# runner timed out while preparing to run tests". And a Runner in the list
# may be the real app, left in the background by run-ios-device.sh: read as
# "the test is up", it kept the loop quiet through a whole build and the
# phone locked.
test_app_may_be_up() {
  local current=""
  [[ -f "$KEEP_AWAKE_SUITE_LOG" ]] && current="$(cat "$KEEP_AWAKE_SUITE_LOG" 2>/dev/null || true)"
  [[ -n "$current" && -f "$current" ]] || return 1
  grep -qE ' Runner\[[0-9]+:[0-9]+\] |^Validate .*/Runner\.app ' "$current" 2>/dev/null
}
phone_is_locked() {
  xcrun devicectl device info lockState --device "$UDID" 2>/dev/null \
    | grep -q 'passcodeRequired: true'
}
keep_awake_loop() {
  local interval="${LB_KEEP_AWAKE_INTERVAL:-50}"
  while true; do
    if ! test_app_may_be_up; then
      # --terminate-existing: bringing forward an app that is already in
      # front is no activity at all, and the phone locked on schedule with
      # Settings "launched" every minute. A fresh launch is one. The launch
      # also SUCCEEDS on a locked phone (it happens behind the lock screen),
      # so it says nothing about the lock: lockState does, and the trace
      # records which it was.
      if xcrun devicectl device process launch --device "$UDID" \
          --terminate-existing com.apple.Preferences >/dev/null 2>&1; then
        if phone_is_locked; then
          printf '%s phone is LOCKED (Settings relaunched behind the lock screen)\n' "$(date +%H:%M:%S)" >>"$KEEP_AWAKE_TRACE"
        else
          printf '%s relaunched Settings\n' "$(date +%H:%M:%S)" >>"$KEEP_AWAKE_TRACE"
        fi
      fi
    fi
    sleep "$interval"
  done
}
start_keep_awake() {
  [[ "${LB_KEEP_AWAKE:-true}" == "true" ]] || return 0
  [[ -z "$KEEP_AWAKE_PID" ]] || return 0
  keep_awake_loop >/dev/null 2>&1 &
  KEEP_AWAKE_PID=$!
  log "Keeping $UDID awake between suites (Settings is brought to the front every ${LB_KEEP_AWAKE_INTERVAL:-50}s while no test is running; LB_KEEP_AWAKE=false to disable)."
}

# Give up on a suite whose phone stays locked.
#
# xcodebuild waits at "Unlock … to Continue" for as long as it is allowed,
# and what it is allowed is the suite bound: an hour. An unattended --all run
# on a locked phone spent two of them saying nothing. Watch the log instead,
# and once that line has stood for LB_LOCKED_GIVE_UP seconds with no test
# started, stop the run: bounded-run.pl passes the TERM on to xcodebuild's
# whole group, the same teardown its own alarm uses.
locked_watchdog() {
  local logfile="$1" limit="${LB_LOCKED_GIVE_UP:-300}" locked_for=0 step=10
  while true; do
    sleep "$step"
    if grep -q "Test Case '-\[RunnerTests " "$logfile" 2>/dev/null; then
      return 0
    fi
    if grep -q 'Unlock .* to Continue' "$logfile" 2>/dev/null \
        && xcrun devicectl device info lockState --device "$UDID" 2>/dev/null \
          | grep -q 'passcodeRequired: true'; then
      locked_for=$((locked_for + step))
    else
      locked_for=0
    fi
    if (( locked_for >= limit )); then
      err "The phone has been locked for ${limit}s with xcodebuild waiting on it (LB_LOCKED_GIVE_UP); stopping this suite."
      pkill -TERM -f "scripts/bounded-run.pl .* xcodebuild test" 2>/dev/null || true
      return 0
    fi
  done
}

# Wait until the phone is unlocked, because xcodebuild will not.
#
# Its preflight checks the lock state ONCE. A phone that auto-locks during the
# build — which takes a couple of minutes, and the default Auto-Lock is well
# under that — leaves xcodebuild parked on "Unlock <device> to Continue"
# forever: unlocking afterwards does not wake it, and the run has to be killed
# and started again. So the check happens here, where it can be repeated, and
# the build is already done by the time it matters.
#
# `devicectl` answers `passcodeRequired: false` for an unlocked phone. A device
# with no passcode at all answers the same way, which is the right answer for
# it too.
wait_for_unlock() {
  local waited=0 interval=5 limit="${LB_UNLOCK_WAIT:-600}"
  while true; do
    if ! xcrun devicectl device info lockState --device "$UDID" 2>/dev/null \
        | grep -q 'passcodeRequired: true'; then
      [[ "$waited" -gt 0 ]] && log "Thanks — $1 is unlocked; starting."
      return 0
    fi
    if [[ "$waited" -eq 0 ]]; then
      warn "UNLOCK $1 AND KEEP IT AWAKE."
      warn "Set Settings > Display & Brightness > Auto-Lock to Never for the"
      warn "run: xcodebuild checks the lock once and waits forever if it is"
      warn "locked at that moment, and answering the permission prompts needs"
      warn "the screen anyway."
    elif (( waited % 60 == 0 )); then
      warn "still locked after ${waited}s; waiting up to ${limit}s."
    fi
    if (( waited >= limit )); then
      err "$1 was still locked after ${limit}s; nothing was run."
      return 1
    fi
    sleep "$interval"
    waited=$((waited + interval))
  done
}

# The seconds in a `flutter test --timeout` value such as 900s or 15m, for
# xcodebuild's per-test allowance.
timeout_seconds() {
  local v="$1"
  case "$v" in
    *ms) echo $(( ${v%ms} / 1000 )) ;;
    *s)  echo "${v%s}" ;;
    *m)  echo $(( ${v%m} * 60 )) ;;
    *h)  echo $(( ${v%h} * 3600 )) ;;
    *)   echo "$v" ;;
  esac
}

# Runs one Dart suite on the phone; $1 is the file, the rest are defines.
run_suite() {
  local suite="$1"; shift
  local name; name="$(basename "$suite" .dart)"
  local stamp; stamp="$(date +%Y%m%d-%H%M%S)"
  local logfile="$LOG_DIR/$name-$stamp.log"

  # Before either lane builds: both rewrite Generated.xcconfig, so a backup
  # taken only on the xcodebuild lane left the flutter lane's suite (and its
  # keychain-wipe define) as what Xcode's Product > Profile builds next.
  if [[ -z "$XCCONFIG_BACKUP" && -f "$XCCONFIG" ]]; then
    XCCONFIG_BACKUP="$(mktemp)"
    cp "$XCCONFIG" "$XCCONFIG_BACKUP"
  fi

  if [[ "$LAUNCHER" == "flutter" ]]; then
    # --no-uninstall: flutter's default removes the app when the run ends,
    # which drops its SharedPreferences but not its keychain; the next real
    # launch then counts as a fresh install and reconcileInstall wipes the
    # keychain --allow-keychain-wipe exists to protect.
    flutter test "$suite" -d "$UDID" --no-uninstall \
      --timeout "$TEST_TIMEOUT" "$@" \
      "${PASSTHROUGH[@]+"${PASSTHROUGH[@]}"}" 2>&1 | tee "$logfile"
    return "${PIPESTATUS[0]}"
  fi

  # PROFILE, not debug, and that is load-bearing.
  #
  # A Flutter app built in debug mode calls `ptrace(PT_TRACE_ME)` on startup
  # and refuses to create its engine if that fails — "Cannot create a
  # FlutterEngine instance in debug mode without Flutter tooling or Xcode".
  # `xcodebuild test` does not attach a debugger, so a debug build dies on
  # launch there however the device is set up; it is Xcode.app and
  # `flutter run` that satisfy the check. Profile keeps the VM service and
  # the tooling this suite needs without the ptrace requirement. (Flutter's
  # own guide for running integration tests on real devices in CI says the
  # same thing, in release.)
  log "flutter build ios --config-only --profile -t $suite"
  if ! flutter build ios --config-only --profile -t "$suite" "$@" >"$logfile" 2>&1; then
    err "flutter build ios --config-only failed; see $logfile"
    return 1
  fi

  # Named the way the operator named it, falling back to the UDID.
  if ! wait_for_unlock "${DEVICE_ID:-$UDID}"; then
    return 1
  fi

  local bundle="$LOG_DIR/$name-$stamp.xcresult"
  local allowance; allowance="$(timeout_seconds "$TEST_TIMEOUT")"
  # The allowance below bounds only XCTest's synthesized pass/fail methods.
  # INTEGRATION_TEST_IOS_RUNNER runs the WHOLE Dart suite inside
  # +testInvocations — test enumeration, before any XCTest method exists —
  # with FLTIntegrationTestRunner spinning the runloop until results arrive,
  # and the Dart binding's default timeout is Timeout.none. So a hung Dart
  # test (a connect that never completes, RustLib.init stuck) hung
  # `xcodebuild test` forever, no .xcresult, and an unattended run never
  # came back. This is the bound the script owns: scripts/bounded-run.pl —
  # every Mac has perl, none has GNU timeout — which sends xcodebuild SIGTERM
  # when it fires (so the on-device host and the CoreDevice tunnel it spawned
  # are torn down and the .xcresult finishes writing), SIGKILL ten seconds
  # later if it is still there, and exits 142 either way. A bare alarm on the
  # process used to kill it outright and orphan the app on the phone: the
  # next run on the same UDID found the device busy. The grace is pinned on
  # the command line, not inherited: an LB_BOUNDED_GRACE left exported from
  # poking the selftest (which uses two seconds) would otherwise KILL
  # xcodebuild before the on-device host was torn down.
  #
  # The bound also covers xcodebuild's own build-and-install phase, and a
  # cold Profile build of the Rust core plus Flutter on a Mac mini can take
  # most of half an hour on its own — so the default is an hour, and a
  # LEGITIMATELY long first run is not killed as a hang.
  local suite_bound="${LB_SUITE_TIMEOUT:-3600}"
  log "xcodebuild test -scheme Runner -destination id=$UDID (log: $logfile)"
  # Only the lines a reader acts on reach the terminal: what the suite
  # measured, each test's verdict, and anything that went wrong. The full
  # log is in $logfile and the per-test record in the .xcresult bundle.
  local rc=0 nothing_before="$NOTHING_INSTALLED"
  [[ "$TEST_BUILD_ON_PHONE_RUNS" == 0 ]] && nothing_before=true
  TEST_BUILD_ON_PHONE_RUNS=$((TEST_BUILD_ON_PHONE_RUNS + 1))
  NOTHING_INSTALLED=false
  printf '%s\n' "$logfile" >"$KEEP_AWAKE_SUITE_LOG"
  locked_watchdog "$logfile" &
  local watchdog=$!
  {
  LB_BOUNDED_GRACE=10 perl scripts/bounded-run.pl "$suite_bound" xcodebuild test \
      -workspace ios/Runner.xcworkspace \
      -scheme Runner \
      -configuration Profile \
      -destination "id=$UDID" \
      -only-testing:RunnerTests \
      -resultBundlePath "$bundle" \
      -test-timeouts-enabled YES \
      -default-test-execution-time-allowance "$allowance" \
      -maximum-test-execution-time-allowance "$allowance" \
      -allowProvisioningUpdates \
      2>&1 | tee -a "$logfile" \
      | grep --line-buffered -E \
          '\[hardware\]|Test Case|Test Suite .*(passed|failed)|error:|\*\* TEST|Executed [0-9]+ test|xcodebuild: error|Failing tests|Testing failed|Unable to|Unlock .* to Continue|destination is not ready' \
      | grep --line-buffered -vE 'DVTDeveloperAccountManager|Xcode-Username' \
      | sed -E 's/^.*Unlock (.*) to Continue.*$/UNLOCK THE PHONE: xcodebuild is waiting until \1 is unlocked (it carries on by itself once it is)./'
    rc="${PIPESTATUS[0]}"
  } || true
  pkill -P "$watchdog" 2>/dev/null || true
  kill "$watchdog" 2>/dev/null || true
  wait "$watchdog" 2>/dev/null || true
  : >"$KEEP_AWAKE_SUITE_LOG"
  if [[ "$nothing_before" == true ]] && (( rc != 0 && rc != 142 )) &&
     ! grep -q "Test Case '-\[RunnerTests " "$logfile" &&
     grep -qE "$BUILD_STOPPED_RE" "$logfile"; then
    NOTHING_INSTALLED=true
  fi
  if (( rc == 142 )); then
    err "xcodebuild test exceeded ${suite_bound}s (LB_SUITE_TIMEOUT) and was stopped: a test on the phone never completed. See $logfile"
    return 1
  fi
  # The `|| true` MUST stay outside the group and the read of PIPESTATUS MUST
  # stay inside it. `cmd | … || true` runs `true`, which is itself a pipeline,
  # and that overwrites PIPESTATUS with (0) before the next line can read it —
  # so `rc` was always 0 and a failing xcodebuild run was reported as a pass.
  # Only the `grep` below stood between a red hardware suite and "All device
  # suites passed", and a failing XCTest run still prints `Test Case '-[…`, so
  # it did not stand there at all.
  if ! grep -q "Test Case '-\[RunnerTests " "$logfile"; then
    if grep -q "Unlock .* to Continue" "$logfile"; then
      err "The phone stayed locked, so no test ran. Unlock it and run again; see $logfile"
    else
      err "No Dart test reached XCTest (the app may not have launched); see $logfile"
    fi
    return 1
  fi
  return "$rc"
}

status=0

# The flutter lane holds a debugger on the app for the whole run and builds
# through Xcode.app; only the xcodebuild lane has the unattended gaps.
[[ "$LAUNCHER" == "flutter" ]] || start_keep_awake

TEST_BUILD_ON_PHONE=true
log "Hardware suite: integration_test/device_hardware_test.dart"
log "(watch the phone: a fresh install raises the Bluetooth and Local Network alerts, and the suite waits for you to answer them)"
if ! run_suite integration_test/device_hardware_test.dart "${DEFINES[@]}"; then
  err "Hardware suite failed."
  status=1
fi

if [[ "$RUN_ALL" == "true" ]]; then
  log "CI aggregate in mock mode: integration_test/ci_all_test.dart"
  # keychain_accessibility_test.dart's fresh-install case runs the store's
  # sweep — deleteAll, no accessibility constraint — against THIS phone's
  # keychain, which outlives the app: on a phone the operator has used the
  # shipping app on, that is their credentials. The suite refuses a physical
  # iPhone unless LB_KEYCHAIN_WIPE_OK is defined, and only this flag defines it.
  aggregate_defines=()
  if [[ "$ALLOW_KEYCHAIN_WIPE" == "true" ]]; then
    warn "--allow-keychain-wipe: keychain_accessibility_test.dart WILL DELETE every keychain item under ca.pigscanfly.liberatedbread on this phone."
    aggregate_defines=(--dart-define=LB_KEYCHAIN_WIPE_OK=true)
  else
    log "keychain_accessibility_test.dart will skip on the phone (its fresh-install case wipes the app's keychain); pass --allow-keychain-wipe on a phone whose credentials are disposable."
  fi
  if [[ "$NO_PRINTING" == "true" ]]; then
    log "--no-printing: printing_test.dart will skip (LB_SKIP_PRINTING)."
    aggregate_defines+=(--dart-define=LB_SKIP_PRINTING=true)
  fi
  if ! run_suite integration_test/ci_all_test.dart --dart-define=LIBERATED_BREAD_MOCK=true "${aggregate_defines[@]+"${aggregate_defines[@]}"}"; then
    err "Mock-mode aggregate failed on the device."
    status=1
  fi
fi

restore_xcconfig
restore_entitlements

# A device build must leave the tree as it found it. The Flutter 3.44.8
# project migration is committed, so any diff here is new and worth a look.
TREE_AFTER="$(git status --porcelain -- ios macos .gitignore pubspec.lock)"
if [[ "$TREE_AFTER" != "$TREE_BEFORE" ]]; then
  warn "The build changed tracked files (before -> after):"
  diff <(printf '%s\n' "$TREE_BEFORE") <(printf '%s\n' "$TREE_AFTER") >&2 || true
fi

if [[ "$status" -eq 0 ]]; then
  log "All device suites passed on $UDID."
fi
exit "$status"
