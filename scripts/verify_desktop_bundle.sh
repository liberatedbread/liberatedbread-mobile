#!/usr/bin/env bash
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
#
# Opens a built macOS .app or Windows runner directory and asserts the Rust
# core is really in it — the macOS/Windows counterpart of
# scripts/verify_linux_bundle.sh, and for the same reason: a zero exit from
# `flutter build` says nothing about what landed in the bundle. The trap is
# the one that script's header records. Windows bundles an FFI plugin's
# library through the same generated_plugins.cmake variable Linux does
# (${liberated_bread_core_bundled_libraries}, from
# rust_builder/windows/CMakeLists.txt), and CMake expands a misnamed one to
# nothing: the build stays green, the DLL is simply absent, and lib/main.dart
# catches the failed RustLib.init() and carries on against the Dart mock. On
# macOS the library is a static archive force-loaded into the pod's framework
# (rust_builder/macos/liberated_bread_core.podspec), so the file is always
# there and the question is whether anything was linked into it.
#
# Deliberately smaller than the Linux and iOS verifiers. Those guard the
# targets that ship; these two exist so the app can run beside something else
# on a Mac or a Windows machine, and the checks are the ones that separate
# "builds" from "builds and can call Rust".
#
# Usage:
#   verify_desktop_bundle.sh macos   "build/macos/Build/Products/Debug/Liberated Bread.app"
#   verify_desktop_bundle.sh windows build/windows/x64/runner/Debug
#
# The symbol check is `nm` on macOS and a byte search on Windows: a PE export
# table stores its names as plain ASCII, and Git Bash — the shell this runs
# under there — ships grep but no reader of PE files.

set -euo pipefail

BINARY_NAME="liberated_bread_mobile"
MACOS_APP_NAME="Liberated Bread"
# The two entry points flutter_rust_bridge's generated Dart looks up first;
# the same pair verify_linux_bundle.sh requires.
FRB_SYMBOLS=(frb_pde_ffi_dispatcher_primary frb_get_rust_content_hash)
# A real build of the crate is megabytes; a stub link output is a few KB.
MIN_LIB_BYTES=65536

log()  { printf '\033[1;32m[verify-desktop]\033[0m %s\n' "$*"; }
FAILURES=0
fail() {
  printf '\033[1;31m[verify-desktop] FAIL:\033[0m %s\n' "$*" >&2
  FAILURES=$((FAILURES + 1))
}

if [[ $# -ne 2 ]]; then
  echo "Usage: $0 macos|windows <path-to-bundle>" >&2
  exit 2
fi
PLATFORM="$1"
BUNDLE="${2%/}"

if [[ ! -d "$BUNDLE" ]]; then
  fail "Bundle not found: $BUNDLE"
  exit 1
fi

# wc -c rather than stat: GNU and BSD stat disagree on the flag, and this
# runs under both.
size_of() { wc -c <"$1" | tr -d '[:space:]'; }

require_file() {
  if [[ -f "$1" ]]; then
    log "  ok  ${1#"$BUNDLE"/} ($(size_of "$1") bytes)"
  else
    fail "${1#"$BUNDLE"/} is missing — $2"
  fi
}

# Size floor, then every FRB entry point, found by the reader named in $2.
check_rust_lib() {
  local lib="$1" reader="$2" size sym
  if [[ ! -f "$lib" ]]; then
    fail "${lib#"$BUNDLE"/} is MISSING — the Rust core was not bundled, so every FFI call would fail at runtime. $3"
    return
  fi
  size="$(size_of "$lib")"
  if [[ "$size" -lt "$MIN_LIB_BYTES" ]]; then
    fail "${lib#"$BUNDLE"/} is only ${size} bytes (floor ${MIN_LIB_BYTES}) — a stub, not a build of the crate."
    return
  fi
  log "  ok  ${lib#"$BUNDLE"/} (${size} bytes)"
  for sym in "${FRB_SYMBOLS[@]}"; do
    if "$reader" "$lib" "$sym"; then
      log "  ok  exports $sym"
    else
      fail "${lib#"$BUNDLE"/} does not export $sym — the FFI entry points were not linked in."
    fi
  done
}

has_symbol_nm() {
  # Capture first: `nm ... | grep -q` under pipefail dies of SIGPIPE once
  # grep finds the symbol in the large symbol table, reading a linked library
  # as one that does not export it.
  local syms
  syms="$(nm -gU "$1" 2>/dev/null || true)"
  grep -q "$2" <<<"$syms"
}
has_symbol_bytes() { grep -a -q "$2" "$1"; }

log "Verifying $BUNDLE ($PLATFORM)"

case "$PLATFORM" in
  macos)
    if [[ "$(basename "$BUNDLE")" != "$MACOS_APP_NAME.app" ]]; then
      fail "Expected a bundle named '$MACOS_APP_NAME.app' — PRODUCT_NAME in macos/Runner/Configs/AppInfo.xcconfig changed, or this is the wrong path."
    fi
    require_file "$BUNDLE/Contents/MacOS/$MACOS_APP_NAME" \
      "the app has no executable."
    require_file "$BUNDLE/Contents/Frameworks/FlutterMacOS.framework/FlutterMacOS" \
      "the Flutter engine was not embedded."
    require_file "$BUNDLE/Contents/Frameworks/App.framework/Resources/flutter_assets/AssetManifest.bin" \
      "the Dart assets were not bundled."
    # CoreBluetooth on a Mac: without this framework the plugin registrant
    # would not have linked, but a pod dropped from the Podfile's install
    # list fails exactly this quietly on iOS (see verify_ios_pods.sh).
    require_file "$BUNDLE/Contents/Frameworks/flutter_blue_plus_darwin.framework/flutter_blue_plus_darwin" \
      "the Bluetooth plugin was not embedded, so the Mac build has no BLE."
    check_rust_lib \
      "$BUNDLE/Contents/Frameworks/liberated_bread_core.framework/liberated_bread_core" \
      has_symbol_nm \
      "Check rust_builder/macos/liberated_bread_core.podspec and that macos/Podfile still installs every plugin pod."
    ;;
  windows)
    require_file "$BUNDLE/$BINARY_NAME.exe" \
      "BINARY_NAME in windows/CMakeLists.txt changed, or the link step produced nothing."
    require_file "$BUNDLE/flutter_windows.dll" \
      "the Flutter engine was not bundled."
    require_file "$BUNDLE/data/flutter_assets/AssetManifest.bin" \
      "the Dart assets were not bundled."
    check_rust_lib "$BUNDLE/liberated_bread_core.dll" has_symbol_bytes \
      "Check that PROJECT_NAME and the *_bundled_libraries variable in rust_builder/windows/CMakeLists.txt both match the plugin name in rust_builder/pubspec.yaml (liberated_bread_core)."
    ;;
  *)
    echo "Unknown platform '$PLATFORM' — expected macos or windows." >&2
    exit 2
    ;;
esac

if [[ "$FAILURES" -gt 0 ]]; then
  printf '\033[1;31m[verify-desktop]\033[0m %d check(s) failed.\n' "$FAILURES" >&2
  exit 1
fi
log "All checks passed."
