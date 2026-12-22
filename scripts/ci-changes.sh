#!/usr/bin/env bash
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
#
# Which of CI's path-gated jobs does a pull request need? Reads changed file
# paths (one per line) on stdin and prints `key=true|false` lines, ready to
# append to $GITHUB_OUTPUT. The analyze job runs it and the gated jobs read
# the result.
#
#   ios       ios-build, the macOS job. macOS runners are the scarce ones:
#             queues of 15+ minutes that then give up, run after run. It runs
#             when the PR touches something only an iOS build can prove:
#             the Xcode project, the Rust crate it cross-compiles, the plugin
#             set, the integration suites it runs, or its own scripts.
#   windows   windows-desktop: a never-released side target. Runs when the
#             PR touches the Windows runner, the crate, the plugin set or the
#             launch-smoke suites.
#
# Gating only applies to PULL REQUESTS. A push to main and a manual dispatch
# always run everything, so a Dart-only change that breaks iOS still shows up
# on the commit that merged it, one merge late instead of never.
#
# Usage:
#   git diff --name-only BASE HEAD | ./scripts/ci-changes.sh
#   ./scripts/ci-changes.sh --selftest

set -euo pipefail

# Shared by both: changes that reach every native build.
SHARED_RE='^(rust/|rust_builder/|packages/|integration_test/|pubspec\.(yaml|lock)$|\.github/workflows/ci\.yml$|scripts/ci-changes\.sh$|scripts/ci-retry\.sh$)'
IOS_RE='^(ios/|scripts/(ci-ios-tests|verify_ios_app|verify_ios_pods)\.sh$)'
WINDOWS_RE='^(windows/|scripts/verify_desktop_bundle\.sh$)'

classify() {
  local ios=false windows=false path
  while IFS= read -r path; do
    [[ -z "$path" ]] && continue
    if [[ "$path" =~ $SHARED_RE ]]; then ios=true; windows=true; fi
    [[ "$path" =~ $IOS_RE ]] && ios=true
    [[ "$path" =~ $WINDOWS_RE ]] && windows=true
  done
  echo "ios=$ios"
  echo "windows=$windows"
}

selftest() {
  local fails=0
  check() {
    local want="$1" got
    shift
    got="$(printf '%s\n' "$@" | classify | tr '\n' ' ')"
    if [[ "$got" != "$want " ]]; then
      echo "FAIL: [$*] -> '$got', want '$want'" >&2
      fails=$((fails + 1))
    fi
  }
  check "ios=false windows=false" lib/app.dart README.md
  check "ios=false windows=false" scripts/sideload.sh docs/BUILD_AND_TEST.md
  check "ios=false windows=false"            # no files at all
  check "ios=true windows=false" ios/Runner/Info.plist
  check "ios=true windows=false" scripts/ci-ios-tests.sh
  check "ios=false windows=true" windows/runner/main.cpp
  check "ios=true windows=true" rust/src/lib.rs
  check "ios=true windows=true" lib/app.dart pubspec.lock
  check "ios=true windows=true" integration_test/app_launch_test.dart
  check "ios=true windows=true" .github/workflows/ci.yml
  check "ios=true windows=true" packages/flutter_blue_plus_darwin/x.swift
  # Anchored: a lib/ file that merely mentions ios/ is not the ios/ tree.
  check "ios=false windows=false" lib/ios/thing.dart test/windows/x.dart
  if (( fails > 0 )); then
    echo "ci-changes selftest: $fails failure(s)" >&2
    return 1
  fi
  echo "ci-changes selftest: ok"
}

case "${1:-}" in
  --selftest) selftest ;;
  "")         classify ;;
  *)          echo "usage: $0 [--selftest] < changed-paths" >&2; exit 2 ;;
esac
