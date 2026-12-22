#!/usr/bin/env bash
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
#
# Drives scripts/e2e-walkthrough.sh --store against stub xcrun, flutter,
# python3, curl, open, sips and uname, so what it leaves behind on the
# simulator is asserted without a Mac: the store run pins the status bar to
# 9:41, and that override must be cleared however the run ends — a failed
# walkthrough included — or every later screenshot and manual session on that
# simulator keeps the frozen clock.
#
# Needs bash only.

# shellcheck disable=SC2015,SC2016  # `a && pass || fail` is the idiom here; the stub bodies expand when the stubs run
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd)" || exit 1
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin"

status=0
pass() { printf '  ok    %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1" >&2; status=1; }

stub() { # stub NAME BODY
  printf '#!/usr/bin/env bash\n%s\n' "$2" >"$T/bin/$1"
  chmod +x "$T/bin/$1"
}
stub uname 'echo Darwin'
stub open ':'
stub sips ':'
stub curl 'exit 0'
# The screenshot server: alive until the script kills it.
stub python3 'exec sleep 30'
stub xcrun 'echo "xcrun $*" >>"$E2E_SELFTEST_CALLS"'
# Passes after writing a shot when E2E_SELFTEST_FLUTTER=pass, else fails.
# The shot must be strictly newer than the script's run stamp, which it makes
# moments before: file times tick coarsely (a few ms on Linux, a second on
# some filesystems), so without the pause the two can share a timestamp, the
# shot does not count as new, and the pass case fails about one run in three.
stub flutter 'if [[ "$E2E_SELFTEST_FLUTTER" == pass ]]; then
  sleep 1; : >"$E2E_SELFTEST_OUT/shot.png"; exit 0
fi
exit 1'

# run OUTCOME — run a store walkthrough whose flutter test passes or fails;
# prints the script's exit status, then every xcrun call it made.
run() {
  local calls="$T/calls-$1" out="$T/out-$1"
  : >"$calls"
  E2E_SELFTEST_CALLS="$calls" E2E_SELFTEST_OUT="$out" E2E_SELFTEST_FLUTTER="$1" \
    FLUTTER_HOME="$T" PATH="$T/bin:$PATH" \
    "$ROOT/scripts/e2e-walkthrough.sh" --store --udid SIM-1 --out "$out" >/dev/null 2>&1
  echo "exit $?"
  cat "$calls"
}

for outcome in pass fail; do
  got="$(run "$outcome")"
  want_exit="exit 0"
  [[ "$outcome" == fail ]] && want_exit="exit 1"
  [[ "$got" == "$want_exit"* ]] && pass "$outcome: exits as the walkthrough did" ||
    fail "$outcome: exits as the walkthrough did: $(head -1 <<<"$got")"
  [[ "$got" == *"simctl status_bar SIM-1 override"* ]] &&
    pass "$outcome: the status bar is pinned" ||
    fail "$outcome: the status bar is pinned"
  clears="$(grep -c 'simctl status_bar SIM-1 clear' <<<"$got")"
  [[ "$clears" == 1 ]] && pass "$outcome: the override is cleared once" ||
    fail "$outcome: the override is cleared once (cleared $clears times)"
done

if [[ "$status" == 0 ]]; then echo "e2e-walkthrough selftest: all passed"; fi
exit "$status"
