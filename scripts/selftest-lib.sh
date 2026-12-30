#!/usr/bin/env bash
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
#
# The assertion helpers the script selftests share. Sourced, never run:
#
#   source scripts/selftest-lib.sh      # or "$ROOT/scripts/selftest-lib.sh"
#   check_eq "exits 0" 0 "$rc"
#   if ...; then pass "label"; else fail "label: why"; fi
#   selftest_finish my-script
#
# Each selftest used to declare its own copy of these, and only three of the
# ten counted their checks. The count is the point of sharing them: a selftest
# whose every assertion sits behind a gate that did not open (a missing tool,
# a loop over an empty list) printed "all passed" having asserted nothing.
# selftest_finish refuses that.
#
# pass and fail count in the shell that calls them, so a check made inside a
# `( ... )` subshell neither counts nor fails the run. Assert on what the
# subshell printed, from outside it.
#
# It has a shebang and the execute bit only because scripts/ci-shellcheck.sh
# requires both of every scripts/*.sh.

status=0
checks=0
pass() { checks=$((checks + 1)); printf '  ok    %s\n' "$1"; }
fail() { checks=$((checks + 1)); printf '  FAIL  %s\n' "$1" >&2; status=1; }
check_eq() { # label expected actual
  if [[ "$2" == "$3" ]]; then pass "$1"; else fail "$1: expected '$2', got '$3'"; fi
}

# selftest_finish NAME: the closing line and the exit status. A selftest with
# a legitimate way to assert nothing (a platform skip) writes its own ending.
selftest_finish() {
  if [[ "$status" -ne 0 ]]; then
    echo "$1 selftest: FAILED" >&2
  elif [[ "$checks" -eq 0 ]]; then
    echo "$1 selftest: FAILED, it asserted nothing" >&2
    status=1
  else
    echo "$1 selftest: all $checks checks passed"
  fi
  exit "$status"
}
