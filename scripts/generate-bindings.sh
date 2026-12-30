#!/usr/bin/env bash
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
#
# Regenerate the flutter_rust_bridge bindings so that the output does not
# depend on which rustc ran. Use this, not a bare
# `flutter_rust_bridge_codegen generate`.
#
# The codegen writes a header comment listing the trait methods it did not
# bind, taking the names from derive expansions, which are rustc internals.
# `#[derive(Eq)]` alone has been `assert_receiver_is_total_eq` (1.94),
# `assert_fields_are_eq` (1.97) and nothing at all (1.102 nightly). So two
# machines rewrote each other's committed files over a comment, and because
# the run-*.sh scripts regenerate by themselves, `git pull` then refused to
# overwrite "local changes" nobody had made. Nothing reads the list, so it is
# dropped rather than translated: no future rustc can bring this back.
#
# Usage:
#   ./scripts/generate-bindings.sh               # generate, then normalize
#   ./scripts/generate-bindings.sh --normalize   # only drop the lists
#   ./scripts/generate-bindings.sh --check       # fail if any list is left
#   ./scripts/generate-bindings.sh --verify-committed
#                                # generate, then fail if the result is not
#                                # what is committed (CI and scripts/test.sh)

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

HEADER='^// These function are ignored because they are on traits'

# Generated Dart files whose header comment still has its list of names.
stale_files() {
  grep -rlE --include='*.dart' "$HEADER.*: \`" lib/src/rust || [[ $? -eq 1 ]]
}

normalize() {
  local file
  # Only files that need it, so an untouched file keeps its mtime. perl, not
  # `sed -i`, whose flag differs between GNU and macOS.
  stale_files | while IFS= read -r file; do
    HEADER="$HEADER" perl -pi -e 's/: `.*$/./ if /$ENV{HEADER}/' "$file"
  done
}

case "${1:-}" in
  "")
    # On exit, so a generate that fails or is interrupted part-way does not
    # leave the lists behind in the files it had already written.
    trap normalize EXIT
    flutter_rust_bridge_codegen generate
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
  --verify-committed)
    # In a child, not here: the lists are dropped by the EXIT trap above, so
    # only once that process has ended are the files what a commit would hold.
    ./scripts/generate-bindings.sh
    # Exact, whatever rustc this runs on: the one comment that varies with it
    # is gone.
    git diff --exit-code lib/src/rust/ rust/src/frb_generated.rs
    # `git diff` is blind to brand-new (untracked) files, so a first-ever
    # generated file would pass the check above.
    untracked="$(git status --porcelain --untracked-files=all \
      lib/src/rust rust/src/frb_generated.rs | grep '^??' || true)"
    if [[ -n "$untracked" ]]; then
      echo "FRB generated files that are not committed:" >&2
      printf '%s\n' "$untracked" >&2
      exit 1
    fi
    ;;
  *) echo "usage: $0 [--normalize|--check|--verify-committed]" >&2; exit 2 ;;
esac
