#!/usr/bin/env bash
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
#
# Regenerate the flutter_rust_bridge bindings so that the output does not
# depend on which rustc ran. Use this, not a bare
# `flutter_rust_bridge_codegen generate`.
#
# The codegen writes a header comment listing the trait methods it did not
# bind, taking the names from derive expansions. `#[derive(Eq)]` expands to
# `assert_receiver_is_total_eq` on older rustc (1.94) and
# `assert_fields_are_eq` on newer (1.97). So two machines rewrote each other's
# committed files over a comment, and because the run-*.sh scripts regenerate
# by themselves, `git pull` then refused to overwrite "local changes" nobody
# had made. The older spelling is the canonical one here.
#
# Usage:
#   ./scripts/generate-bindings.sh               # generate, then normalize
#   ./scripts/generate-bindings.sh --normalize   # only fix the comment
#   ./scripts/generate-bindings.sh --check       # fail if it needs fixing

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

HEADER='^// These function are ignored because they are on traits'

# Generated Dart files whose header comment has the newer spelling.
stale_files() {
  grep -rlE --include='*.dart' "$HEADER.*assert_fields_are_eq" lib/src/rust || [[ $? -eq 1 ]]
}

normalize() {
  local file
  # Only files that need it, so an untouched file keeps its mtime. perl, not
  # `sed -i`, whose flag differs between GNU and macOS.
  stale_files | while IFS= read -r file; do
    HEADER="$HEADER" perl -pi -e \
      's/\bassert_fields_are_eq\b/assert_receiver_is_total_eq/g if /$ENV{HEADER}/' "$file"
  done
}

case "${1:-}" in
  "")
    flutter_rust_bridge_codegen generate
    normalize
    ;;
  --normalize) normalize ;;
  --check)
    stale="$(stale_files)"
    if [[ -n "$stale" ]]; then
      echo "Generated bindings carry a rustc-dependent comment:" >&2
      printf '%s\n' "$stale" | sed 's/^/  /' >&2
      echo "Fix with: ./scripts/generate-bindings.sh --normalize" >&2
      exit 1
    fi
    ;;
  *) echo "usage: $0 [--normalize|--check]" >&2; exit 2 ;;
esac
