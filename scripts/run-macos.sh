#!/usr/bin/env bash
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
#
# Liberated Bread Mobile — build and run as a macOS desktop app
#
# For when the work is on a Mac anyway and the app needs to sit beside it:
# no simulator to boot and no phone to pair. `flutter run -d macos` builds a
# native app with hot reload on the same Dart UI that ships on iOS. Android,
# iOS and Linux remain the targets the project is built around; this one is
# built and smoke-tested in CI (the macos-desktop job) and not released.
#
# BLE ON macOS is real: flutter_blue_plus_darwin drives CoreBluetooth, the
# same backend as iOS, with the Mac's own radio. The first scan raises the
# system Bluetooth prompt. The app is sandboxed; what it may reach is
# macos/Runner/*.entitlements (Bluetooth, the local network, serial cables,
# location).
#
# NO KEYCHAIN IN A DEBUG BUILD: the project signs ad-hoc, and macOS kills an
# ad-hoc build that claims the keychain entitlement, so debug builds leave it
# out. The Home Assistant token and hub credentials are not saved here unless
# you sign with a development team — docs/BUILD_AND_TEST.md, "Desktop targets".
#
# Usage:
#   ./scripts/run-macos.sh                 # Real BLE via CoreBluetooth
#   ./scripts/run-macos.sh --mock          # Simulated devices — no hardware
#   ./scripts/run-macos.sh --release       # Release build
#   ./scripts/run-macos.sh --mock -- --verbose
#                                          # Pass extra args to `flutter run`
#
# On Windows there is no script — Flutter's own command is the whole of it:
#   flutter run -d windows [--dart-define=LIBERATED_BREAD_MOCK=true]
# See docs/BUILD_AND_TEST.md, "Desktop targets: macOS and Windows".

set -euo pipefail

FLUTTER_HOME="${FLUTTER_HOME:-$HOME/.flutter-sdk}"
export PATH="${FLUTTER_HOME}/bin:$HOME/.cargo/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

log()  { printf '\033[1;32m[macos]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[macos]\033[0m %s\n' "$*"; }
err()  { printf '\033[1;31m[macos]\033[0m %s\n' "$*" >&2; }

# Auto-upgrades the repo-managed SDK at ~/.flutter-sdk to CI's pinned Flutter.
# shellcheck source=flutter-ensure-version.sh
source "$SCRIPT_DIR/flutter-ensure-version.sh"
# shellcheck source=regen-bindings.sh
source "$SCRIPT_DIR/regen-bindings.sh"
# shellcheck source=regen-spec-index.sh
source "$SCRIPT_DIR/regen-spec-index.sh"

usage() {
  cat <<'EOF_USAGE'
Usage: run-macos.sh [options] [-- <extra args for flutter run>]

Options:
  --mock            Use simulated BLE devices (no Bluetooth hardware needed).
  --release         Build in release mode instead of debug (no hot reload).
  -h, --help        Show this help.

Everything after `--` is passed straight through to `flutter run`.
EOF_USAGE
}

MOCK=false
RELEASE=false
PASSTHROUGH=()
SEEN_DDASH=false

while (( $# > 0 )); do
  if [[ "$SEEN_DDASH" == "true" ]]; then
    PASSTHROUGH+=("$1")
    shift
    continue
  fi
  case "$1" in
    --mock)     MOCK=true; shift ;;
    --release)  RELEASE=true; shift ;;
    -h|--help)  usage; exit 0 ;;
    --)         SEEN_DDASH=true; shift ;;
    *)          PASSTHROUGH+=("$1"); shift ;;
  esac
done

if [[ "$(uname -s)" != "Darwin" ]]; then
  err "This script targets the macOS desktop. On Linux use ./scripts/run-linux.sh;"
  err "on Windows, flutter run -d windows."
  exit 1
fi

if ! command -v flutter &>/dev/null; then
  err "Flutter not found. Run ./scripts/setup.sh first."
  exit 1
fi

# Follow CI's Flutter pin. (LB_FLUTTER_AUTO_UPGRADE=0 skips.)
flutter_ensure_ci_version

# The two things a Mac that has only ever built Android is missing, named
# here because xcodebuild's own errors for them are a long way down the log.
if ! xcodebuild -version &>/dev/null; then
  err "Full Xcode is required (the Command Line Tools alone cannot build a"
  err "macOS app). Install it from the App Store, then:"
  err "  sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
  exit 1
fi
if ! command -v pod &>/dev/null; then
  err "CocoaPods not found: sudo gem install cocoapods (or brew install cocoapods)."
  exit 1
fi

cd "$PROJECT_DIR"

# A rebuild that reflects the current Rust: regenerate the FFI bindings if the
# Rust API changed since they were last generated (no-op otherwise).
regen_frb_bindings
regen_spec_index

if [[ ! -d ".dart_tool" ]]; then
  log "Running flutter pub get..."
  flutter pub get
fi

FLUTTER_ARGS=("run" "-d" "macos")

if [[ "$RELEASE" == "true" ]]; then
  # Release.entitlements carries keychain-access-groups, a restricted
  # entitlement macOS only honours from a team-signed build. An ad-hoc signed
  # release app (no DEVELOPMENT_TEAM) is killed at exec with no window.
  if ! grep -qE '^[[:space:]]*DEVELOPMENT_TEAM = [A-Z0-9]+;' \
      "$PROJECT_DIR/macos/Runner.xcodeproj/project.pbxproj"; then
    err "A macOS release build needs a development team:"
    err "macos/Runner/Release.entitlements has keychain-access-groups, which macOS"
    err "refuses from an ad-hoc signature, so the app would be killed at launch."
    err "Sign the Runner target with your team in Xcode (macos/Runner.xcworkspace),"
    err "or run without --release for an ad-hoc debug build."
    exit 1
  fi
  FLUTTER_ARGS+=("--release")
fi

if [[ "$MOCK" == "true" ]]; then
  log "Mock mode enabled — using simulated BLE devices."
  FLUTTER_ARGS+=("--dart-define=LIBERATED_BREAD_MOCK=true")
else
  warn "Real BLE mode: scanning uses this Mac's Bluetooth through CoreBluetooth."
  warn "Allow the Bluetooth prompt on the first scan, or re-run with --mock."
fi

if (( ${#PASSTHROUGH[@]} > 0 )); then
  FLUTTER_ARGS+=("${PASSTHROUGH[@]}")
fi

log "Running: flutter ${FLUTTER_ARGS[*]}"
exec flutter "${FLUTTER_ARGS[@]}"
