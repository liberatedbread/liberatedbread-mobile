#!/usr/bin/env bash
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
#
# Liberated Bread Mobile — build and run on a connected physical iPhone
#
# Requires macOS with Xcode and a paired iPhone (USB or wireless).
# Supports hot reload via `flutter run --hot` (the default).
#
# Usage:
#   ./scripts/run-ios-device.sh                     # First paired iPhone found
#   ./scripts/run-ios-device.sh --mock              # Simulated BLE devices
#   ./scripts/run-ios-device.sh --release           # Release build (no hot reload)
#   ./scripts/run-ios-device.sh --device <id>       # Specific device UDID or name
#   ./scripts/run-ios-device.sh --list              # List paired iPhones and exit
#   ./scripts/run-ios-device.sh --mock -- --verbose # Pass extras to `flutter run`
#   ./scripts/run-ios-device.sh --sideload          # Untethered SIDELOAD play copy
#   ./scripts/run-ios-device.sh --sideload --no-launch
#
# --sideload builds a release app with the SIDELOAD ribbon
# (--dart-define=LIBERATED_BREAD_SIDELOAD=true), installs it with
# `xcrun devicectl` and launches it; it keeps running after you unplug. Release
# because a debug Flutter build will not start on iOS without a debugger. It
# keeps the regular bundle id: the multicast entitlement the Wi-Fi scan needs
# is granted per App ID (see ios/Runner/Runner.entitlements), so a separate
# ".sideload" id would sign without it. So on iOS it REPLACES a TestFlight or
# App Store install; the ribbon is what tells them apart.
#
# WIRELESS PAIRING (one-time setup on macOS):
#   1. Connect iPhone via USB.
#   2. Open Xcode → Window → Devices and Simulators.
#   3. Check "Connect via network" next to your device.
#   4. Unplug USB — the device stays paired over Wi-Fi.
#   After pairing, this script discovers the device automatically.

set -euo pipefail

FLUTTER_HOME="${FLUTTER_HOME:-$HOME/.flutter-sdk}"
export PATH="${FLUTTER_HOME}/bin:$HOME/.cargo/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

log()  { printf '\033[1;32m[ios-device]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[ios-device]\033[0m %s\n' "$*"; }
err()  { printf '\033[1;31m[ios-device]\033[0m %s\n' "$*" >&2; }

source "$SCRIPT_DIR/regen-bindings.sh"
source "$SCRIPT_DIR/regen-spec-index.sh"

# ── platform check ───────────────────────────────────────────────────────────

if [[ "$(uname -s)" != "Darwin" ]]; then
  err "iOS device builds require macOS with Xcode."
  err ""
  err "From this Linux environment, use one of these options:"
  err "  1. Remote Mac over SSH with auto hot reload: ./scripts/run-remote-mac.sh --host user@mac"
  err "  2. Push, then pull on your Mac and run: ./scripts/run-ios-device.sh"
  err "  3. Trigger a CI build: gh workflow run ios-adhoc.yml"
  err "  4. See docs/ios-from-linux.md for the full workflows."
  exit 1
fi

# ── parse args ───────────────────────────────────────────────────────────────

MOCK=false
RELEASE=false
DEVICE_ID=""
LIST_ONLY=false
SIDELOAD=false
LAUNCH=true
PASSTHROUGH=()
SEEN_DDASH=false

while (( $# > 0 )); do
  if [[ "$SEEN_DDASH" == "true" ]]; then
    PASSTHROUGH+=("$1"); shift; continue
  fi
  case "$1" in
    --mock)    MOCK=true; shift ;;
    --release) RELEASE=true; shift ;;
    --list)    LIST_ONLY=true; shift ;;
    --sideload)  SIDELOAD=true; shift ;;
    --no-launch) LAUNCH=false; shift ;;
    --device)
      [[ $# -lt 2 ]] && { err "--device requires a UDID or device name."; exit 1; }
      DEVICE_ID="$2"; shift 2 ;;
    --)        SEEN_DDASH=true; shift ;;
    *)         PASSTHROUGH+=("$1"); shift ;;
  esac
done

# ── tool checks ──────────────────────────────────────────────────────────────

for cmd in flutter xcode-select xcrun; do
  if ! command -v "$cmd" &>/dev/null; then
    err "$cmd not found. Install Xcode and the Xcode command-line tools."
    exit 1
  fi
done

if ! xcode-select -p &>/dev/null; then
  err "Xcode not installed. Install it from the App Store."
  exit 1
fi

# ── list or select device ────────────────────────────────────────────────────

# The picker is shared with scripts/run-ios-device-tests.sh, so both agree
# on what "a paired iPhone" is and where the JSON goes.
# shellcheck source=ios-device-select.sh
source "$SCRIPT_DIR/ios-device-select.sh"

if [[ "$LIST_ONLY" == "true" ]]; then
  list_ios_devices
  exit 0
fi

# ── project dependencies ─────────────────────────────────────────────────────

cd "$PROJECT_DIR"
# A rebuild that reflects the current Rust: regenerate the FFI bindings if the
# Rust API changed since they were last generated (no-op otherwise).
regen_frb_bindings
regen_spec_index
if [[ ! -d ".dart_tool" ]]; then
  log "Running flutter pub get..."
  flutter pub get
fi

if [[ -f "$PROJECT_DIR/ios/Podfile" ]]; then
  if ! command -v pod &>/dev/null; then
    err "CocoaPods not installed. Run: sudo gem install cocoapods"
    exit 1
  fi
  if [[ ! -f "$PROJECT_DIR/ios/Podfile.lock" ]] \
    || [[ "$PROJECT_DIR/ios/Podfile" -nt "$PROJECT_DIR/ios/Podfile.lock" ]]; then
    log "Running pod install..."
    (cd "$PROJECT_DIR/ios" && pod install)
  fi
fi

# ── select device ────────────────────────────────────────────────────────────

UDID="$(pick_ios_device "$DEVICE_ID")"
if [[ -z "$UDID" ]]; then
  err "Could not select an iPhone."
  exit 1
fi

# Print the human name alongside the UDID for clarity.
DEVICE_NAME_DISPLAY="$(flutter devices --machine 2>/dev/null \
  | python3 -c "
import json, sys
udid = '$UDID'
try:
    ds = json.load(sys.stdin)
    for d in ds:
        if d.get('id') == udid:
            print(d.get('name', udid))
            sys.exit(0)
except Exception:
    pass
print(udid)
" 2>/dev/null || echo "$UDID")"

log "Target device: $DEVICE_NAME_DISPLAY ($UDID)"

# ── sideload: build, install, launch (untethered) ────────────────────────────

if [[ "$SIDELOAD" == "true" ]]; then
  (( ${#PASSTHROUGH[@]} > 0 )) && \
    warn "Ignoring passthrough args ${PASSTHROUGH[*]} with --sideload."
  BUNDLE_ID="ca.pigscanfly.liberatedbread"
  build_stamp="$(git -C "$PROJECT_DIR" describe --tags --always --dirty 2>/dev/null || echo dev)"
  BUILD_ARGS=("build" "ios" "--release"
              "--dart-define=LIBERATED_BREAD_SIDELOAD=true"
              "--dart-define=LIBERATED_BREAD_BUILD=${build_stamp}-sideload")
  [[ "$MOCK" == "true" ]] && BUILD_ARGS+=("--dart-define=LIBERATED_BREAD_MOCK=true")
  warn "iOS sideload keeps the bundle id $BUNDLE_ID: it REPLACES a TestFlight or"
  warn "App Store install on this phone (look for the SIDELOAD ribbon)."
  log "Running: flutter ${BUILD_ARGS[*]}"
  flutter "${BUILD_ARGS[@]}"
  APP="build/ios/iphoneos/Runner.app"
  [[ -d "$APP" ]] || { err "Expected $APP after the build."; exit 1; }

  # devicectl ships with Xcode 15, which this Flutter already requires.
  log "Installing $APP on $DEVICE_NAME_DISPLAY..."
  xcrun devicectl device install app --device "$UDID" "$APP"
  if [[ "$LAUNCH" == "true" ]]; then
    log "Launching $BUNDLE_ID..."
    xcrun devicectl device process launch --device "$UDID" "$BUNDLE_ID" \
      || warn "Installed, but could not auto-launch — open it from the home screen."
  fi
  log "Installed. It runs on its own now; you can unplug."
  exit 0
fi

# ── build flutter args ───────────────────────────────────────────────────────

FLUTTER_ARGS=("run" "-d" "$UDID")

if [[ "$RELEASE" == "true" ]]; then
  FLUTTER_ARGS+=("--release")
  log "Release build — hot reload disabled."
else
  # Debug mode enables Dart VM service for hot reload/restart.
  FLUTTER_ARGS+=("--hot")
  log "Debug build — hot reload enabled (r = reload, R = restart, q = quit)."
fi

if [[ "$MOCK" == "true" ]]; then
  log "Mock mode — simulated BLE devices."
  FLUTTER_ARGS+=("--dart-define=LIBERATED_BREAD_MOCK=true")
fi

if (( ${#PASSTHROUGH[@]} > 0 )); then
  FLUTTER_ARGS+=("${PASSTHROUGH[@]}")
fi

log "Running: flutter ${FLUTTER_ARGS[*]}"
exec flutter "${FLUTTER_ARGS[@]}"
