#!/usr/bin/env bash
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
#
# Which of CI's path-gated jobs does a pull request need? Reads changed file
# paths (one per line) on stdin and prints `key=true|false` lines, ready to
# append to $GITHUB_OUTPUT. ci.yml's `changes` job runs it and the gated jobs
# read the result. `analyze` is never gated: it lints and self-tests scripts/,
# which is all a launcher script needs.
#
#   code      the Dart and Rust suites (unit-tests, network-discovery, rust,
#             rust-coverage). False only when every path is INERT, below.
#   android   android-build and android-integration.
#   linux     linux-desktop.
#   ios       ios-build, the macOS job. macOS runners are the scarce ones:
#             queues of 15+ minutes that then give up, run after run. It runs
#             when the PR touches something only an iOS build can prove:
#             the Xcode project, the Rust crate it cross-compiles, the plugin
#             set, the integration suites it runs, or its own scripts.
#   windows   windows-desktop: a never-released side target. Runs when the
#             PR touches the Windows runner, the crate, the plugin set or the
#             launch-smoke suites.
#
# The two directions fail differently, on purpose. ios and windows are opt-IN:
# a path has to be listed to start them. code, android and linux are opt-OUT: a
# path nobody has classified starts all three, so a new directory costs runner
# minutes rather than coverage.
#
# Any native job implies code=true, and has to: they all `needs: rust`, and
# GitHub skips a job whose dependency was skipped.
#
# Gating only applies to PULL REQUESTS. A push to main and a manual dispatch
# always run everything, so a Dart-only change that breaks iOS still shows up
# on the commit that merged it, one merge late instead of never.
#
# Usage:
#   git diff --name-only BASE HEAD | ./scripts/ci-changes.sh
#   ./scripts/ci-changes.sh --all       # every key true: not a pull request
#   ./scripts/ci-changes.sh --selftest

set -euo pipefail

# Changes that reach every native build.
SHARED_RE='^(rust/|rust_builder/|packages/|integration_test/|pubspec\.(yaml|lock)$|\.github/workflows/ci\.yml$|scripts/ci-changes\.sh$|scripts/ci-retry\.sh$)'

# Scripts a person runs to launch the app, and what only those source. No test
# reads them and no job but `analyze` runs them; the selftest checks both.
INERT_SCRIPTS=(
  adb-maybe-bounce adb-maybe-bounce-selftest
  android-device-select device-select-selftest ios-device-select
  android-emulator-boot android-emulator-boot-selftest
  flutter-ensure-version
  run run-android run-ios run-ios-device run-linux run-macos run-remote-mac
)
INERT_RE="^(docs/|.*\.md$|scripts/($(IFS='|'; echo "${INERT_SCRIPTS[*]}"))\.sh$)"

# What belongs to one platform: its tree, and the scripts only its job runs.
# The Dart suite audits several of these as data, so they all mean code=true.
ANDROID_RE='^(android/|scripts/(ci-emulator-tests\.sh|verify_apk\.sh|verify_aab\.py)$)'
LINUX_RE='^(linux/|scripts/(ci-linux-tests|verify_linux_bundle)\.sh$)'
IOS_RE='^(ios/|scripts/(ci-ios-tests|verify_ios_app|verify_ios_pods)\.sh$)'
WINDOWS_RE='^(windows/|scripts/verify_desktop_bundle\.sh$)'
MACOS_RE='^macos/'   # macos-desktop is dispatch-only: nothing to start

emit() {
  echo "code=$1"
  echo "android=$2"
  echo "linux=$3"
  echo "ios=$4"
  echo "windows=$5"
}

classify() {
  local code=false android=false linux=false ios=false windows=false path
  while IFS= read -r path; do
    [[ -z "$path" ]] && continue
    # SHARED before INERT: a README inside rust/ is not worth a special case.
    if [[ "$path" =~ $SHARED_RE ]]; then
      emit true true true true true
      return
    fi
    [[ "$path" =~ $INERT_RE ]] && continue
    code=true
    if   [[ "$path" =~ $ANDROID_RE ]]; then android=true
    elif [[ "$path" =~ $LINUX_RE   ]]; then linux=true
    elif [[ "$path" =~ $IOS_RE     ]]; then ios=true
    elif [[ "$path" =~ $WINDOWS_RE ]]; then windows=true
    elif [[ "$path" =~ $MACOS_RE   ]]; then :
    else android=true; linux=true
    fi
  done
  emit "$code" "$android" "$linux" "$ios" "$windows"
}

selftest() {
  local fails=0
  # check "<keys expected true>" path...
  check() {
    local want="$1" got
    shift
    got="$(printf '%s\n' "$@" | classify | sed -n 's/=true$//p' | paste -sd' ' -)"
    if [[ "$got" != "$want" ]]; then
      echo "FAIL: [$*] -> '$got', want '$want'" >&2
      fails=$((fails + 1))
    fi
  }
  local all="code android linux ios windows"
  check ""                              # no files at all
  check "" scripts/run-linux.sh README.md docs/BUILD_AND_TEST.md CHANGELOG.md
  check "" scripts/run.sh scripts/adb-maybe-bounce-selftest.sh
  check "code android linux" lib/app.dart README.md
  check "code android linux" scripts/run-linux.sh lib/app.dart
  check "code android linux" scripts/sideload.sh       # unlisted script
  check "code android linux" scripts/run-ios-device-tests.sh  # a test reads it
  check "code android linux" some/new/thing.txt        # unclassified
  check "code android" android/app/build.gradle
  check "code linux" linux/my_application.cc scripts/run-linux.sh
  check "code linux windows" linux/main.cc windows/runner/main.cpp
  check "code" macos/Runner/MainFlutterWindow.swift
  check "code ios" ios/Runner/Info.plist
  check "code ios" scripts/ci-ios-tests.sh
  check "code windows" windows/runner/main.cpp
  check "$all" rust/src/lib.rs
  check "$all" lib/app.dart pubspec.lock
  check "$all" integration_test/app_launch_test.dart
  check "$all" .github/workflows/ci.yml
  check "$all" packages/flutter_blue_plus_darwin/x.swift
  # Anchored: a lib/ file that merely mentions ios/ is not the ios/ tree.
  check "code android linux" lib/ios/thing.dart test/windows/x.dart

  # INERT_SCRIPTS has to stay true: the day a test or a CI job starts using one
  # of them, a pull request changing it must stop skipping that test or job.
  local root name path users
  root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  for name in "${INERT_SCRIPTS[@]}"; do
    path="scripts/$name.sh"
    if [[ ! -f "$root/$path" ]]; then
      echo "FAIL: INERT_SCRIPTS names $path, which does not exist" >&2
      fails=$((fails + 1))
      continue
    fi
    users="$(grep -rlF "$path" "$root/test" "$root/integration_test" || true)"
    # The selftests are run by `analyze`, which is never skipped.
    if [[ "$name" != *-selftest ]] \
      && grep -vE '^[[:space:]]*#' "$root/.github/workflows/ci.yml" | grep -F "$path" >/dev/null; then
      users+=" ci.yml"
    fi
    if [[ -n "$users" ]]; then
      echo "FAIL: $path is in INERT_SCRIPTS but is used by: $users" >&2
      fails=$((fails + 1))
    fi
  done

  if (( fails > 0 )); then
    echo "ci-changes selftest: $fails failure(s)" >&2
    return 1
  fi
  echo "ci-changes selftest: ok"
}

case "${1:-}" in
  --selftest) selftest ;;
  --all)      emit true true true true true ;;
  "")         classify ;;
  *)          echo "usage: $0 [--all|--selftest] < changed-paths" >&2; exit 2 ;;
esac
