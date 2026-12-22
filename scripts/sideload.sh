#!/usr/bin/env bash
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
#
# Liberated Bread Mobile — sideload a play copy onto the attached phone.
#
# Builds the SIDELOAD variant, installs it on whichever physical Android phone
# or iPhone is attached, and launches it untethered: it keeps running after you
# unplug, and this terminal is free again. It is easy to tell apart from the
# regular install:
#
#   Android  its own application id (ca.pigscanfly.liberatedbread.sideload)
#            and launcher name "LB Sideload", so it installs NEXT TO the
#            Play / regular install, with its own data.
#   iOS      same bundle id (the Wi-Fi scan's multicast entitlement is granted
#            per App ID), so it REPLACES a TestFlight / App Store install.
#   Both     a purple SIDELOAD ribbon in the app's top corner, and a build
#            stamp of `<git describe>-sideload` on the Diagnostics screen.
#
# Usage:
#   ./scripts/sideload.sh               # whichever phone is attached
#   ./scripts/sideload.sh --android     # force the platform when both are
#   ./scripts/sideload.sh --ios         #   attached (iOS needs macOS)
#   ./scripts/sideload.sh --device <id> # adb serial, or iPhone UDID / name
#   ./scripts/sideload.sh --mock        # simulated BLE devices
#   ./scripts/sideload.sh --debug       # Android only: debug APK (slower,
#                                       #   but assertions on)
#   ./scripts/sideload.sh --no-launch   # install, but do not open it
#   ./scripts/sideload.sh --uninstall   # Android: remove the sideload copy
#
# Builds release by default: it is for playing with, so it should feel like the
# real thing. Without android/key.properties the Android release build is
# signed with the debug key (Gradle warns); that is fine for a sideload.
#
# The per-platform work is scripts/run-android.sh --sideload --side-by-side
# and scripts/run-ios-device.sh --sideload; this only picks the phone.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

log()  { printf '\033[1;32m[sideload]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[sideload]\033[0m %s\n' "$*"; }
err()  { printf '\033[1;31m[sideload]\033[0m %s\n' "$*" >&2; }

SIDELOAD_PACKAGE="ca.pigscanfly.liberatedbread.sideload"

PLATFORM=""     # android | ios; empty = detect
DEVICE=""
MOCK=false
DEBUG=false
LAUNCH=true
UNINSTALL=false

while (( $# > 0 )); do
  case "$1" in
    --android)   PLATFORM="android" ;;
    --ios)       PLATFORM="ios" ;;
    --device)    DEVICE="${2:-}"; [[ -n "$DEVICE" ]] || { err "--device needs an id"; exit 2; }; shift ;;
    --device=*)  DEVICE="${1#--device=}" ;;
    --mock)      MOCK=true ;;
    --debug)     DEBUG=true ;;
    --no-launch) LAUNCH=false ;;
    --uninstall) UNINSTALL=true ;;
    -h|--help)   awk 'NR>=5 && /^#/ {sub(/^# ?/, ""); print; next} NR>=5 {exit}' "$0"; exit 0 ;;
    *)           err "unknown option: $1 (use --help)"; exit 2 ;;
  esac
  shift
done

FLUTTER_HOME="${FLUTTER_HOME:-$HOME/.flutter-sdk}"
export PATH="${FLUTTER_HOME}/bin:$HOME/.cargo/bin:$PATH"

# find_adb
# shellcheck source=android-device-select.sh
source "$SCRIPT_DIR/android-device-select.sh"

# Physical Android phones adb has online; emulators are not "attached devices".
android_phones() {
  local adb
  adb="$(find_adb 2>/dev/null)" || return 0
  "$adb" devices 2>/dev/null \
    | awk 'NR>1 && $2=="device" && $1 !~ /^emulator-/ {print $1}'
}

# Paired physical iPhones (macOS only), via the shared picker.
ios_phones() {
  [[ "$(uname -s)" == "Darwin" ]] || return 0
  command -v flutter >/dev/null 2>&1 || return 0
  # shellcheck source=ios-device-select.sh
  source "$SCRIPT_DIR/ios-device-select.sh"
  # Only "is there one?" here; the provisioning-profile preference is left to
  # run-ios-device.sh's own pick, so skip its scan.
  LB_IOS_PROVISIONED_UDIDS="" pick_ios_device "" 2>/dev/null || true
}

if [[ -z "$PLATFORM" ]]; then
  if [[ -n "$DEVICE" ]] && android_phones | grep -qx "$DEVICE"; then
    PLATFORM="android"
  elif [[ -n "$DEVICE" ]]; then
    PLATFORM="ios"
  else
    have_android="$(android_phones | head -n1)"
    have_ios="$(ios_phones | head -n1)"
    if [[ -n "$have_android" && -n "$have_ios" ]]; then
      err "Both an Android phone ($have_android) and an iPhone ($have_ios) are attached."
      err "Pick one: $0 --android   or   $0 --ios"
      exit 2
    elif [[ -n "$have_android" ]]; then
      PLATFORM="android"
    elif [[ -n "$have_ios" ]]; then
      PLATFORM="ios"
    else
      err "No attached phone found."
      err "  Android: enable USB debugging and plug in (./scripts/run-android.sh --list)."
      if [[ "$(uname -s)" == "Darwin" ]]; then
        err "  iPhone:  plug in and tap Trust (./scripts/run-ios-device.sh --list)."
      else
        err "  iPhone:  needs macOS; see docs/ios-from-linux.md."
      fi
      exit 1
    fi
  fi
fi

case "$PLATFORM" in
  android)
    if [[ "$UNINSTALL" == "true" ]]; then
      adb="$(find_adb)" || { err "adb not found."; exit 1; }
      dev_args=()
      [[ -n "$DEVICE" ]] && dev_args=(-s "$DEVICE")
      log "Uninstalling $SIDELOAD_PACKAGE (the regular install is untouched)..."
      exec "$adb" "${dev_args[@]+"${dev_args[@]}"}" uninstall "$SIDELOAD_PACKAGE"
    fi
    args=("--sideload" "--side-by-side")
    if [[ -n "$DEVICE" ]]; then args+=("--device" "$DEVICE"); else args+=("--attached"); fi
    [[ "$DEBUG" == "true" ]] || args+=("--release")
    [[ "$MOCK" == "true" ]] && args+=("--mock")
    [[ "$LAUNCH" == "true" ]] || args+=("--no-launch")
    log "Android: sideloading as $SIDELOAD_PACKAGE (\"LB Sideload\" in the launcher)."
    exec "$SCRIPT_DIR/run-android.sh" "${args[@]}"
    ;;
  ios)
    if [[ "$UNINSTALL" == "true" ]]; then
      err "--uninstall is Android-only: the iOS sideload shares the regular bundle id."
      err "Delete it from the home screen (or reinstall from TestFlight / the App Store)."
      exit 2
    fi
    [[ "$DEBUG" == "true" ]] && warn "--debug ignored on iOS: a debug Flutter app will not start without a debugger."
    args=("--sideload")
    [[ -n "$DEVICE" ]] && args+=("--device" "$DEVICE")
    [[ "$MOCK" == "true" ]] && args+=("--mock")
    [[ "$LAUNCH" == "true" ]] || args+=("--no-launch")
    log "iOS: sideloading a release build with the SIDELOAD ribbon."
    exec "$SCRIPT_DIR/run-ios-device.sh" "${args[@]}"
    ;;
esac
