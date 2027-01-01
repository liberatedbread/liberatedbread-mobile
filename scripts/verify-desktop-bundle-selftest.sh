#!/usr/bin/env bash
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
#
# Drive scripts/verify_desktop_bundle.sh against fake macOS and Windows
# bundles, with a stub nm whose symbol table is large enough to expose the
# SIGPIPE trap under pipefail.
#
# The check used to be `nm -gU "$lib" | grep -q "$symbol"`: grep exits at its
# first match, nm is still writing tens of thousands of symbols, nm takes
# SIGPIPE (141), and pipefail turns a library that DOES export the entry point
# into a failed bundle check. The match is printed first here and followed by
# plenty of noise, exactly as the real framework does it.

set -uo pipefail

cd "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd)" || exit 1

# shellcheck source=scripts/selftest-lib.sh
source scripts/selftest-lib.sh

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/bin"
cat > "$WORK/bin/nm" <<'STUB'
#!/usr/bin/env bash
if [[ "${NM_MODE:-full}" == "full" ]]; then
  printf '_frb_pde_ffi_dispatcher_primary\n'
  printf '_frb_get_rust_content_hash\n'
fi
awk 'BEGIN { for (i = 0; i < 40000; i++) print "_noise_symbol_" i }'
STUB
chmod +x "$WORK/bin/nm"

big() { head -c 70000 /dev/zero > "$1"; }

# macOS: a .app with the engine, assets, Bluetooth plugin and Rust framework.
app="$WORK/Liberated Bread.app"
mkdir -p "$app/Contents/MacOS" \
  "$app/Contents/Frameworks/FlutterMacOS.framework" \
  "$app/Contents/Frameworks/App.framework/Resources/flutter_assets" \
  "$app/Contents/Frameworks/flutter_blue_plus_darwin.framework" \
  "$app/Contents/Frameworks/liberated_bread_core.framework"
: > "$app/Contents/MacOS/Liberated Bread"
: > "$app/Contents/Frameworks/FlutterMacOS.framework/FlutterMacOS"
: > "$app/Contents/Frameworks/App.framework/Resources/flutter_assets/AssetManifest.bin"
: > "$app/Contents/Frameworks/flutter_blue_plus_darwin.framework/flutter_blue_plus_darwin"
big "$app/Contents/Frameworks/liberated_bread_core.framework/liberated_bread_core"

out="$(PATH="$WORK/bin:$PATH" ./scripts/verify_desktop_bundle.sh macos "$app" 2>&1)"
rc=$?
check_eq "macOS bundle exporting the FFI symbols passes (large nm output)" 0 "$rc"
if grep -q 'exports frb_pde_ffi_dispatcher_primary' <<<"$out"; then
  pass "...and reports the exported symbols"
else
  fail "macOS bundle output does not name the symbol check: $out"
fi

out="$(PATH="$WORK/bin:$PATH" NM_MODE=missing \
  ./scripts/verify_desktop_bundle.sh macos "$app" 2>&1)"
rc=$?
check_eq "macOS bundle without the FFI symbols fails" 1 "$rc"

# Windows: the runner directory, with the symbols as plain ASCII in the DLL.
win="$WORK/win"
mkdir -p "$win/data/flutter_assets"
: > "$win/liberated_bread_mobile.exe"
: > "$win/flutter_windows.dll"
: > "$win/data/flutter_assets/AssetManifest.bin"
{
  printf 'frb_pde_ffi_dispatcher_primary\0frb_get_rust_content_hash\0'
  head -c 70000 /dev/zero
} > "$win/liberated_bread_core.dll"

out="$(./scripts/verify_desktop_bundle.sh windows "$win" 2>&1)"
rc=$?
check_eq "Windows bundle exporting the FFI symbols passes" 0 "$rc"

out="$(./scripts/verify_desktop_bundle.sh windows "$WORK/absent" 2>&1)"
rc=$?
check_eq "a missing bundle fails" 1 "$rc"

selftest_finish verify-desktop-bundle
