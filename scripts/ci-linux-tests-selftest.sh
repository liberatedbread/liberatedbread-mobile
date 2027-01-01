#!/usr/bin/env bash
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
#
# has_file_tag in scripts/ci-linux-tests.sh decides whether an integration
# suite is skipped (e2e) or deferred to the virtual BlueZ pass (bluez). It
# used to fold newlines with `tr | grep -q` under pipefail: grep exits at the
# first match, tr takes SIGPIPE on a large file, and a tagged file reads as
# untagged. This drives the real function over a file larger than the pipe
# buffer, with the tag at the top and at the end.

set -uo pipefail

cd "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd)" || exit 1

# shellcheck source=scripts/selftest-lib.sh
source scripts/selftest-lib.sh

eval "$(sed -n '/^has_file_tag()/,/^}/p' scripts/ci-linux-tests.sh)"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

{
  printf '@Tags([\n  const <String>["e2e"],\n])\n'
  awk 'BEGIN { for (i = 0; i < 40000; i++) print "// filler $i" }'
} > "$tmp/e2e_test.dart"
has_file_tag "$tmp/e2e_test.dart" e2e
check_eq "a large e2e-tagged file is recognised" 0 "$?"
has_file_tag "$tmp/e2e_test.dart" bluez
check_eq "the same file is not mistaken for bluez-tagged" 1 "$?"

{
  awk 'BEGIN { for (i = 0; i < 40000; i++) print "// filler $i" }'
  printf "@Tags(['bluez'])\n"
} > "$tmp/bluez_test.dart"
has_file_tag "$tmp/bluez_test.dart" bluez
check_eq "a bluez tag after a large body is recognised" 0 "$?"

selftest_finish ci-linux-tests
