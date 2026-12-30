#!/usr/bin/env bash
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
#
# Run every script selftest: each scripts/*-selftest.sh and each
# scripts/*_selftest.py.
#
# WHY THE LIST IS A GLOB
#
# CI's `analyze` job and scripts/test.sh each used to name the selftests one
# by one, seventeen entries in two files. Adding a selftest meant editing
# both, and nothing noticed one that was wired into neither: it sat in
# scripts/ looking like coverage and never ran. Now a file with the right
# name IS in the list, for the job and for the mirror alike.
#
# What each selftest guards, and why it is worth a CI step, is in its own
# header.
#
# All of them run even after one fails, and the failures are named at the
# end: one red selftest should not hide a second. Under GitHub Actions each
# is a collapsible group in the step's log.
#
# Without python3 the .py selftests, and update-specs-selftest.sh (which
# builds its throwaway upstream with it), are skipped with a warning; under
# GitHub Actions that is an error instead, since a skip there would be a
# silent pass.
#
# Not here: `ci-changes.sh --selftest`, which is a mode of that script and
# runs in CI's `changes` job and in test.sh's gate.
#
# Usage:
#   ./scripts/ci-selftests.sh

set -uo pipefail

cd "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd)" || exit 1

in_actions=0
[[ "${GITHUB_ACTIONS:-}" == "true" ]] && in_actions=1
have_python=1
command -v python3 >/dev/null 2>&1 || have_python=0

ran=0
failed=""
skipped=""
for f in scripts/*-selftest.sh scripts/*_selftest.py; do
  [[ -f "$f" ]] || continue # a glob that matched nothing is left as itself
  name="${f#scripts/}"
  if (( ! have_python )) \
    && [[ "$f" == *.py || "$name" == update-specs-selftest.sh ]]; then
    skipped+=" $name"
    continue
  fi
  if (( in_actions )); then echo "::group::$name"; else echo "── $name"; fi
  t=$SECONDS
  if [[ "$f" == *.py ]]; then python3 "./$f"; else "./$f"; fi
  rc=$?
  (( in_actions )) && echo "::endgroup::"
  ran=$((ran + 1))
  if (( rc == 0 )); then
    echo "$name: ok ($((SECONDS - t))s)"
  else
    # After the group has closed, so it shows without expanding anything.
    if (( in_actions )); then
      echo "::error::$name failed (exit $rc)" >&2
    else
      echo "$name: FAILED (exit $rc, $((SECONDS - t))s)" >&2
    fi
    failed+=" $name"
  fi
done

status=0
if [[ -n "$skipped" ]]; then
  if (( in_actions )); then
    echo "::error::no python3, so these selftests could not run:$skipped" >&2
    status=1
  else
    echo "SKIPPING, no python3:$skipped. CI still runs them." >&2
  fi
fi
if (( ran == 0 )); then
  echo "::error::Found no selftests to run — the layout moved and this check is silently passing." >&2
  status=1
fi
if [[ -n "$failed" ]]; then
  echo "Script selftests FAILED:$failed" >&2
  status=1
elif (( status == 0 )); then
  echo "Script selftests: all $ran passed."
fi
exit "$status"
