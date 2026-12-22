#!/usr/bin/env bash
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
#
# Liberated Bread Mobile — build, run, install or copy on Android.
#
# WHERE it runs (target), pick one — default is "auto":
#   (default)     Use a connected device if one is online, otherwise boot the
#                 liberated_bread_test emulator. The everyday default.
#   --attached    A physical phone only. Never boots the emulator; errors if the
#                 only thing attached is one. This is "run on my actual phone".
#   --emulator    The liberated_bread_test emulator, booting it if needed, even
#                 when a phone is also plugged in.
#   --device <s>  A specific device serial (see --list).
#
# WHAT it does (action), pick one — default is "live":
#   (default)     `flutter run` on the target: TETHERED to this terminal — hot
#                 reload on save, logs stream here, quitting stops the app.
#   --sideload    Build an APK, `adb install` it, and launch it STANDALONE: it
#                 runs on its own, survives unplugging, and frees this terminal.
#                 The mode for BLE/Wi-Fi field testing away from the desk.
#   --copy        Build an APK and `adb push` the FILE to the phone's Download
#                 folder — no install. Install it yourself later, or hand it off.
#
# Modifiers:
#   --release     Release build (no hot reload).
#   --mock        Simulated BLE devices (--dart-define=LIBERATED_BREAD_MOCK=true).
#   --no-launch   With --sideload: install but do not open the app.
#   --side-by-side  Build the SIDELOAD variant: its own application id
#                 (ca.pigscanfly.liberatedbread.sideload), launcher name
#                 "LB Sideload" and an in-app SIDELOAD ribbon, so it installs
#                 NEXT TO the regular app instead of over it. What
#                 ./scripts/sideload.sh uses.
#   --list        List attached devices and exit.
#   -- <args...>  Passed through to `flutter run` (live action only).
#
# Examples:
#   ./scripts/run-android.sh                     # auto target, live (dev loop)
#   ./scripts/run-android.sh --attached          # live on my physical phone
#   ./scripts/run-android.sh --emulator --mock   # emulator, simulated devices
#   ./scripts/run-android.sh --attached --sideload   # install standalone on the phone
#   ./scripts/run-android.sh --attached --copy --release   # push a release APK to the phone
#   ./scripts/run-android.sh --list
#
# FIRST-TIME PHONE SETUP (physical device):
#   1. Settings → About phone → tap "Build number" 7× to unlock Developer options.
#   2. Developer options → enable "USB debugging".
#   3. Plug in over USB and accept the "Allow USB debugging?" prompt.

set -euo pipefail

FLUTTER_HOME="${FLUTTER_HOME:-$HOME/.flutter-sdk}"
export PATH="${FLUTTER_HOME}/bin:$HOME/.cargo/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

# Read only by android-emulator-boot.sh (sourced below); without the
# disable, shellcheck flags it as unused and the lint gate fails.
# shellcheck disable=SC2034
AVD_NAME="liberated_bread_test"
PACKAGE_ID="ca.pigscanfly.liberatedbread"

log()  { printf '\033[1;32m[android]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[android]\033[0m %s\n' "$*"; }
err()  { printf '\033[1;31m[android]\033[0m %s\n' "$*" >&2; }

# Auto-upgrades the repo-managed SDK at ~/.flutter-sdk to CI's pinned Flutter.
# shellcheck source=flutter-ensure-version.sh
source "$SCRIPT_DIR/flutter-ensure-version.sh"
source "$SCRIPT_DIR/regen-bindings.sh"
source "$SCRIPT_DIR/regen-spec-index.sh"

# ── parse args ───────────────────────────────────────────────────────────────

TARGET="auto"        # auto | attached | emulator (a --device overrides all)
ACTION="live"        # live | sideload | copy
RELEASE=false
MOCK=false
LAUNCH=true          # sideload: launch after install
SIDE_BY_SIDE=false   # build the .sideload variant (own id, name, ribbon)
LIST_ONLY=false
DEVICE=""            # explicit serial
PASSTHROUGH=()       # extra args to `flutter run`
SEEN_DDASH=false

while [[ $# -gt 0 ]]; do
  if [[ "$SEEN_DDASH" == "true" ]]; then
    PASSTHROUGH+=("$1"); shift; continue
  fi
  case "$1" in
    --attached|--physical) TARGET="attached" ;;
    --emulator)            TARGET="emulator" ;;
    --device)              DEVICE="${2:-}"; [[ -n "$DEVICE" ]] || { err "--device needs a serial"; exit 2; }; shift ;;
    --device=*)            DEVICE="${1#--device=}" ;;
    --sideload)            ACTION="sideload" ;;
    --copy)                ACTION="copy" ;;
    --release)             RELEASE=true ;;
    --mock)                MOCK=true ;;
    --no-launch)           LAUNCH=false ;;
    --side-by-side)        SIDE_BY_SIDE=true ;;
    --list)                LIST_ONLY=true ;;
    --)                    SEEN_DDASH=true ;;
    -h|--help)             awk 'NR>=5 && /^#/ {sub(/^# ?/, ""); print; next} NR>=5 {exit}' "$0"; exit 0 ;;
    *)                     err "unknown option: $1 (use --help)"; exit 2 ;;
  esac
  shift
done

# ── tool discovery ───────────────────────────────────────────────────────────

if ! command -v flutter &>/dev/null; then
  err "Flutter not found. Run ./scripts/setup.sh first."
  exit 1
fi

# Follow CI's Flutter pin: upgrade ~/.flutter-sdk in place when it is stale, so
# a version bump in ci.yml doesn't turn into a confusing `flutter pub get`
# failure here. A Flutter installed elsewhere is left alone. (LB_FLUTTER_AUTO_UPGRADE=0 skips.)
flutter_ensure_ci_version

find_emulator() {
  command -v emulator &>/dev/null && { echo emulator; return; }
  [[ -n "${ANDROID_HOME:-}" ]] && [[ -x "${ANDROID_HOME}/emulator/emulator" ]] && { echo "${ANDROID_HOME}/emulator/emulator"; return; }
  [[ -x "$HOME/Android/Sdk/emulator/emulator" ]] && { echo "$HOME/Android/Sdk/emulator/emulator"; return; }
  [[ -x "$HOME/Library/Android/sdk/emulator/emulator" ]] && { echo "$HOME/Library/Android/sdk/emulator/emulator"; return; }
}

# find_adb, shared with run-android-device-tests.sh, which reinstalls the app
# through it after its suites.
# shellcheck source=android-device-select.sh
source "$SCRIPT_DIR/android-device-select.sh"

ADB="$(find_adb || true)"
if [[ -z "${ADB:-}" ]]; then
  err "adb not found. Install Android platform-tools or run ./scripts/setup.sh."
  exit 1
fi

# adb_maybe_bounce / adb_retry_after_bounce: when no device can be found, or
# an adb command against one fails, list what adb sees and, if that is
# nothing, offer to restart the adb server and retry.
# shellcheck source=adb-maybe-bounce.sh
source "$SCRIPT_DIR/adb-maybe-bounce.sh"

# ── Gradle-compatible JDK ────────────────────────────────────────────────────
#
# Shared with setup.sh: point Flutter at a JDK the Gradle wrapper can run
# under (17-24). Defines ensure_gradle_jdk, called before the build below.
# shellcheck source=ensure-gradle-jdk.sh
source "$SCRIPT_DIR/ensure-gradle-jdk.sh"

# ── device discovery ─────────────────────────────────────────────────────────

# One serial per online ("device" state) device.
list_online_devices() { "$ADB" devices 2>/dev/null | awk 'NR>1 && $2=="device" {print $1}'; }
# adb_devices_states ("serial state" for every attached device, whatever its
# state), report_unusable_devices, emulator_available, boot_emulator and
# auto_fallback_emulator live here, so a selftest can drive them.
# shellcheck source=android-emulator-boot.sh
source "$SCRIPT_DIR/android-emulator-boot.sh"
# `emulator-NNNN` is an emulator; anything else is a real phone or a network
# (`ip:port`) connection.
is_emulator() { [[ "$1" == emulator-* ]]; }
first_physical() { list_online_devices | while read -r s; do is_emulator "$s" || echo "$s"; done | head -n1; }
first_emulator() { list_online_devices | while read -r s; do is_emulator "$s" && echo "$s"; done | head -n1; }

# Prints the attached devices; returns 1 when there are none.
print_device_list() {
  local found=false serial state kind model
  log "Attached Android devices:"
  while read -r serial state; do
    [[ -z "$serial" ]] && continue
    found=true
    kind=$(is_emulator "$serial" && echo emulator || echo physical)
    if [[ "$state" == "device" ]]; then
      model="$("$ADB" -s "$serial" shell getprop ro.product.model 2>/dev/null | tr -d '\r' || true)"
      printf '  %-24s %-9s ready         %s\n' "$serial" "$kind" "${model:-?}"
    else
      printf '  %-24s %-9s %s\n' "$serial" "$kind" "$state"
    fi
  done < <(adb_devices_states)
  [[ "$found" == "true" ]] && return 0
  warn "  (none attached — start an emulator or plug a phone in)"
  return 1
}

if [[ "$LIST_ONLY" == "true" ]]; then
  # Nothing listed may be a wedged adb server rather than nothing plugged in.
  if ! print_device_list && adb_maybe_bounce; then
    print_device_list || true
  fi
  exit 0
fi

# boot_emulator (android-emulator-boot.sh) is only reached when the target
# wants the emulator: explicitly, or as the auto fallback
# (auto_fallback_emulator) with nothing else online.

# Resolve DEVICE_ID from the chosen target, booting the emulator if that is what
# the target calls for.
resolve_device() {
  if [[ -n "$DEVICE" ]]; then
    list_online_devices | grep -qx "$DEVICE" && { DEVICE_ID="$DEVICE"; return; }
    err "device '$DEVICE' is not attached/online. See: $0 --list"; exit 1
  fi
  case "$TARGET" in
    attached)
      DEVICE_ID="$(first_physical)"
      if [[ -z "$DEVICE_ID" ]]; then
        # A plugged-in-but-unauthorized/offline phone is the usual reason.
        report_unusable_devices && exit 1
        if list_online_devices | grep -q .; then
          err "Only an emulator is online. --attached is for a physical phone;"
          err "drop the flag to use the emulator, or plug a phone in."
        else
          err "No physical device online. Enable USB debugging and plug in"
          err "(see this script's --help), then: $0 --list"
        fi
        exit 1
      fi
      ;;
    emulator)
      DEVICE_ID="$(first_emulator)"
      [[ -n "$DEVICE_ID" ]] || { boot_emulator; DEVICE_ID="$BOOTED_SERIAL"; }
      [[ -n "$DEVICE_ID" ]] || { err "No emulator serial visible to adb after boot."; exit 1; }
      ;;
    auto)
      # Prefer a connected device (physical first); boot the emulator only when
      # nothing usable is online.
      DEVICE_ID="$(first_physical)"
      [[ -n "$DEVICE_ID" ]] || DEVICE_ID="$(list_online_devices | head -n1)"
      if [[ -z "$DEVICE_ID" ]]; then
        auto_fallback_emulator
        DEVICE_ID="$BOOTED_SERIAL"
      fi
      [[ -n "$DEVICE_ID" ]] || { err "No device serial visible to adb."; exit 1; }
      ;;
  esac
}

# resolve_device (and the emulator boot it may call) exits 1 on failure, so it
# runs in a subshell that hands DEVICE_ID back through a file. On failure,
# adb_maybe_bounce lists the devices and, when adb sees none, offers to
# restart the adb server; if that brings a device up, resolve once more,
# this time in this shell so a second failure exits as it always did. An
# emulator the subshell launched keeps running and is the one the retry
# waits for.
resolved_file="$(mktemp)"
if ( resolve_device; printf '%s\n' "$DEVICE_ID" >"$resolved_file" ); then
  DEVICE_ID="$(cat "$resolved_file")"
  rm -f "$resolved_file"
else
  rc=$?
  rm -f "$resolved_file"
  adb_maybe_bounce || exit "$rc"
  resolve_device
fi
MODEL="$("$ADB" -s "$DEVICE_ID" shell getprop ro.product.model 2>/dev/null | tr -d '\r' || true)"
log "Device: $DEVICE_ID (${MODEL:-unknown})"

# Every Android action below runs Gradle; make sure it runs under a JDK it can.
ensure_gradle_jdk

# ── dart deps ────────────────────────────────────────────────────────────────

cd "$PROJECT_DIR"
# A rebuild that reflects the current Rust: regenerate the FFI bindings if the
# Rust API changed since they were last generated (no-op otherwise).
regen_frb_bindings
regen_spec_index
if [[ ! -d ".dart_tool" ]]; then
  log "flutter pub get..."
  flutter pub get
fi

DEFINES=()
if [[ "$MOCK" == "true" ]]; then
  log "Mock mode — simulated BLE devices."
  DEFINES+=("--dart-define=LIBERATED_BREAD_MOCK=true")
fi
if [[ "$SIDE_BY_SIDE" == "true" ]]; then
  # android/app/build.gradle reads this same define to add the .sideload
  # application-id suffix and the "LB Sideload" label; Dart reads it for the
  # ribbon. The build stamp names the commit, shown on the Diagnostics screen.
  build_stamp="$(git -C "$PROJECT_DIR" describe --tags --always --dirty 2>/dev/null || echo dev)"
  DEFINES+=("--dart-define=LIBERATED_BREAD_SIDELOAD=true"
            "--dart-define=LIBERATED_BREAD_BUILD=${build_stamp}-sideload")
  PACKAGE_ID="${PACKAGE_ID}.sideload"
  log "Sideload variant: installs as $PACKAGE_ID, next to the regular app."
fi

# ── live: flutter run (tethered) ─────────────────────────────────────────────

if [[ "$ACTION" == "live" ]]; then
  ARGS=("run" "-d" "$DEVICE_ID")
  [[ "$RELEASE" == "true" ]] && ARGS+=("--release")
  (( ${#DEFINES[@]} > 0 )) && ARGS+=("${DEFINES[@]}")
  (( ${#PASSTHROUGH[@]} > 0 )) && ARGS+=("${PASSTHROUGH[@]}")
  log "Live (hot reload). Press r to reload, q to quit."
  log "flutter ${ARGS[*]}"
  exec flutter "${ARGS[@]}"
fi

# ── sideload / copy: both build an APK ───────────────────────────────────────

(( ${#PASSTHROUGH[@]} > 0 )) && \
  warn "Ignoring passthrough args ${PASSTHROUGH[*]} — they only apply to the live action."

BUILD_TYPE=$([[ "$RELEASE" == "true" ]] && echo release || echo debug)
APK="build/app/outputs/flutter-apk/app-${BUILD_TYPE}.apk"

log "Building the ${BUILD_TYPE} APK..."
BUILD_ARGS=("build" "apk" "--${BUILD_TYPE}")
# Guarded like the live path: an empty array under `set -u` is "unbound" on
# bash 3.2 (macOS /bin/bash), which killed every --sideload/--copy without
# --mock before the build started.
(( ${#DEFINES[@]} > 0 )) && BUILD_ARGS+=("${DEFINES[@]}")
flutter "${BUILD_ARGS[@]}"
[[ -f "$APK" ]] || { err "Expected APK not found at $APK after the build."; exit 1; }

if [[ "$ACTION" == "copy" ]]; then
  # Push the FILE, do not install. Timestamped so repeated copies don't clobber.
  stamp="$(date +%Y%m%d-%H%M%S 2>/dev/null || echo build)"
  variant=""
  [[ "$SIDE_BY_SIDE" == "true" ]] && variant="sideload-"
  dest="/sdcard/Download/liberated-bread-${variant}${BUILD_TYPE}-${stamp}.apk"
  log "Copying $APK to the phone..."
  adb_retry_after_bounce "$ADB" -s "$DEVICE_ID" push "$APK" "$dest"
  log "Copied to $dest on $DEVICE_ID."
  log "Install on the phone: Files → Download → that .apk (allow \"install"
  log "unknown apps\" for your file manager the first time)."
  log "The same APK is on this machine at: $APK"
  exit 0
fi

# sideload: install → (optionally) launch, standalone.
log "Installing $APK on $DEVICE_ID (reinstall, keep data)..."
# -r reinstall keeping data; -d allow a version-code downgrade during dev.
adb_retry_after_bounce "$ADB" -s "$DEVICE_ID" install -r -d "$APK"

if [[ "$LAUNCH" == "true" ]]; then
  log "Launching $PACKAGE_ID..."
  # monkey + the LAUNCHER category resolves and starts the main activity
  # without hardcoding its name.
  "$ADB" -s "$DEVICE_ID" shell monkey -p "$PACKAGE_ID" \
    -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 \
    || warn "Installed, but could not auto-launch — open it from the app drawer."
  log "Installed and launched. It runs on its own now; you can unplug."
else
  log "Installed (not launched). Open it from the app drawer when ready."
fi
log "Logs, if you want them: $ADB -s $DEVICE_ID logcat --pid=\$($ADB -s $DEVICE_ID shell pidof $PACKAGE_ID)"
