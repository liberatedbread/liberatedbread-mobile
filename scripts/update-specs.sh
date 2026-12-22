#!/usr/bin/env bash
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
#
# Refresh — or verify — the vendored protocol-specs subtree.
#
# WHY THIS IS A SCRIPT AND NOT A DOCUMENTED COMMAND
#
# `vendor/protocol-specs/` is the single source of truth for both the device
# specs and the IEEE/SIG number registries, and pubspec.yaml bundles paths
# inside it directly — no copy in assets/, no sync step. That makes the pull
# cheap and makes a *wrong* pull invisible: nothing in the Dart build fails
# when `registries/ieee-oui36.tsv` stops existing, because a missing asset is a
# runtime rootBundle error on a code path most tests never reach. The app just
# quietly stops naming vendors.
#
# So the refresh is a script: it runs the ordinary `git subtree pull`, then
# asserts that everything pubspec.yaml promises to bundle actually arrived.
# The git plumbing is stock git-subtree throughout — this wrapper adds the
# preflight, the assertions and the error triage, and nothing else. Anything
# it does can be done by hand with `git subtree`. (It runs the pull as the two
# commands a pull is, `git fetch` then `git subtree merge`, so that it can look
# at what arrived before merging it.)
#
# Usage:
#   ./scripts/update-specs.sh                     # main, from the canonical remote
#   ./scripts/update-specs.sh some-branch         # a branch, tag or SHA
#   ./scripts/update-specs.sh some-branch --from ../liberatedbread-protocol-specs
#   ./scripts/update-specs.sh --from /path/to/checkout
#   ./scripts/update-specs.sh --check             # verify only: no network, no pull
#   ./scripts/update-specs.sh --rebuild-index     # build the spec index from the
#                                                 # vendored specs, here, now —
#                                                 # and so accept a stale one
#   ./scripts/update-specs.sh --no-rebuild-index  # never build it, whatever the source
#
# `--from` takes any git remote: a URL, or a path to a local checkout. Pulling
# from a local checkout is for iterating on a spec change alongside an app
# change without pushing first — see the warning it prints.
#
# `--check` is the half of this script that has nothing to do with pulling: it
# asserts the vendored tree still satisfies pubspec.yaml and that nobody has
# hand-edited it in this repo. It touches no network and works on a shallow
# clone, which is what makes it usable from CI.
#
# THE LOCAL INDEX REBUILD
#
# `device-specs/index.json` is the list the app's loader reads: a spec missing
# from it is a spec the app never loads. Upstream generates it in CI and commits
# it on main *after* a spec merges, so any upstream tree that is not a merged
# main commit — a spec branch, a local checkout with an uncommitted spec — has
# an index that predates the spec you are testing. Pull that and the new device
# simply is not there, which is a confusing way to spend an evening.
#
# So when the source is a local checkout, this script rebuilds the index from
# the specs it just vendored, by running upstream's own generator out of the
# subtree. `--rebuild-index` forces it for any source (useful right after a
# spec merges, before upstream CI has published the rebuilt index);
# `--no-rebuild-index` suppresses it.
#
# When it is not going to rebuild, it refuses a stale index BEFORE merging. The
# gap between a spec merging upstream and CI publishing the index is about a
# quarter of an hour, and a refresh inside it used to be merged, reported as
# broken, and followed by a second refresh carrying nothing but the index.
#
# The rebuild is deliberately left UNCOMMITTED. It is local-iteration state,
# not a change to this repo: committing it would make the next `git subtree
# pull` merge our index against upstream's and conflict on a generated file,
# which is the exact problem upstream moved the build into CI to end. The
# checks below tolerate that one file being dirty as long as it is byte-for-byte
# what the vendored specs generate, and a later pull silently discards it.

set -uo pipefail

# Resolved BEFORE the cd below. `$(dirname "$0")` after it pointed at the
# wrong directory whenever the script was started by a relative path from
# anywhere but the repo root (`./update-specs.sh` from scripts/,
# `../scripts/update-specs.sh` from lib/): the regen-* sources failed, the run
# exited 1 after the subtree pull had already committed, and Info.plist was
# left behind the catalogue. `--help` printed nothing for the same reason.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)" || exit 1
SCRIPT_PATH="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]:-$0}")"
cd "$SCRIPT_DIR/.." || exit 1

PREFIX="vendor/protocol-specs"
DEFAULT_REMOTE="https://github.com/liberatedbread/liberatedbread-protocol-specs.git"

REF="main"
REMOTE="$DEFAULT_REMOTE"
saw_ref=0
check_only=0
# auto: rebuild when the source is a local checkout. 1/0: forced on/off.
rebuild_index="auto"
INDEX_REL="device-specs/index.json"
INDEX_PATH="$PREFIX/$INDEX_REL"

# Print the header's usage block. Deliberately keyed off the "# Usage:" line
# rather than off line numbers: the previous `sed -n '5,28p'` silently started
# printing the wrong paragraph the first time anyone added a sentence above it.
usage() { awk '/^# Usage:/ {p=1} p && /^#/ {sub(/^# ?/, ""); print; next} p {exit}' "$SCRIPT_PATH"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --from)
      [ $# -ge 2 ] || { echo "::error::--from needs a URL or path" >&2; exit 2; }
      REMOTE="$2"; shift 2 ;;
    --from=*)
      REMOTE="${1#--from=}"; shift ;;
    --check)
      check_only=1; shift ;;
    --rebuild-index)
      rebuild_index=1; shift ;;
    --no-rebuild-index)
      rebuild_index=0; shift ;;
    -h|--help)
      usage; exit 0 ;;
    -*)
      echo "::error::unknown option $1" >&2; exit 2 ;;
    *)
      [ "$saw_ref" -eq 0 ] || { echo "::error::only one ref may be given" >&2; exit 2; }
      REF="$1"; saw_ref=1; shift ;;
  esac
done

log()  { printf '\033[1;32m[update-specs]\033[0m %s\n' "$*"; }
# Warnings on stderr: scripts/test.sh runs `--check > /dev/null` to keep the
# success line out of its log, and on stdout a "skipping the schema check"
# vanished with it — a local mirror that silently validated nothing.
warn() { printf '\033[1;33m[update-specs]\033[0m %s\n' "$*" >&2; }

# The newest `git subtree ... --squash` commit in this history. `--grep` alone
# cannot find it: it matches anywhere in a message, so a squash-merged PR whose
# description quotes the trailer (any subtree bump reviewed as a PR does) is
# picked over the real squash commit. Only a commit carrying git-subtree-split
# in its *trailer block* — the last paragraph, the one git-subtree itself
# writes and reads back — counts, so use --grep merely to gather candidates
# and let git's trailer parser make the call.
newest_subtree_squash() {
  local c
  while IFS= read -r c; do
    [ -n "$(git log -1 --format='%(trailers:key=git-subtree-split,valueonly)' "$c" 2>/dev/null)" ] || continue
    printf '%s\n' "$c"
    return 0
  done < <(git log --format=%H --grep='^git-subtree-split:' 2>/dev/null)
  return 1
}

# The upstream commit the vendored tree is supposed to be at, read out of the
# newest squash commit. This is the same trailer git-subtree itself looks for,
# so if this comes back empty git-subtree is about to be unhappy too — except
# on a shallow clone, where the squash commit is simply not in the fetched
# history and nothing is wrong.
recorded_split() {
  local squash
  squash="$(newest_subtree_squash)" || return 0
  git log -1 --format='%(trailers:key=git-subtree-split,valueonly)' "$squash" | head -n1
}

# ---------------------------------------------------------------------------
# The spec index. Generated upstream, read by the app's loader, and the one
# vendored file this script is willing to write.
# ---------------------------------------------------------------------------

# An interpreter that can actually run upstream's generator. Both imports are
# upstream's, not ours: the generator validates every spec against schema.json
# on its way to building the index, which is why jsonschema is not optional.
#
# The probe imports Draft202012Validator, not merely `jsonschema`, and that
# distinction is the whole point. `import jsonschema` succeeds on jsonschema 3.x,
# which predates draft 2020-12 and has no such class — so an interpreter that
# passed the old probe went on to fail inside validate_specs.py with an
# ImportError, which check_specs_validate below then reported as
# "the vendored catalogue does not validate against its own schema".
#
# That is the worst shape a failure can take: it named the wrong culprit
# (upstream's specs), pointed at the wrong repo to fix it, and blocked
# ./scripts/test.sh at its gate. Observed on a Mac whose `python3` resolves to
# an Anaconda 3.8 — a common enough setup that "it works in CI" is no defence.
# Probing for the symbol the generator actually uses makes such an interpreter
# simply not a candidate, so the loop falls through to the next one and the
# no-python message (which names the fix) is what a developer sees.
python_for_specs() {
  local candidate
  for candidate in "${PYTHON:-}" python3 python; do
    [ -n "$candidate" ] || continue
    command -v "$candidate" >/dev/null 2>&1 || continue
    "$candidate" -c 'import yaml; from jsonschema import Draft202012Validator' \
      >/dev/null 2>&1 || continue
    printf '%s\n' "$candidate"
    return 0
  done
  return 1
}

no_python_error() {
  echo "::error::the vendored spec index needs upstream's generator to build, and that" >&2
  echo "::error::needs a python3 with pyyaml and jsonschema >= 4.0 (draft 2020-12;" >&2
  echo "::error::an older jsonschema imports fine but cannot validate these specs)." >&2
  echo "::error::Install them with:" >&2
  echo "::error::  python3 -m pip install -r $PREFIX/requirements.txt" >&2
  echo "::error::(or set PYTHON=/path/to/python). Nothing else in this repo needs them." >&2
}

# Build the index from the specs sitting in the subtree right now, in place.
# Left uncommitted on purpose — see the header.
rebuild_vendored_index() {
  local py before after err
  py="$(python_for_specs)" || { no_python_error; return 1; }

  before="$(git hash-object "$INDEX_PATH" 2>/dev/null || echo absent)"
  err="$(mktemp)"
  if ! "$py" "$PREFIX/scripts/generate_index.py" >/dev/null 2>"$err"; then
    echo "::error::upstream's generate_index.py failed over the vendored specs:" >&2
    sed 's/^/::error::  /' "$err" >&2
    rm -f "$err"
    return 1
  fi
  rm -f "$err"

  after="$(git hash-object "$INDEX_PATH")"
  if [ "$before" = "$after" ]; then
    log "spec index already matched the vendored specs; nothing rebuilt."
  else
    warn "rebuilt $INDEX_PATH from the vendored specs."
    warn "Deliberately left uncommitted: it is local-iteration state, and the next"
    warn "refresh discards it in favour of the index upstream CI publishes."
  fi
}

# Is the index on disk exactly what the vendored specs generate? Returns 0 yes,
# 1 no, 2 cannot tell (no usable interpreter). Restores the file either way, so
# asking the question never changes the answer.
index_is_generated_output() {
  local py saved rc=0
  py="$(python_for_specs)" || return 2
  [ -f "$INDEX_PATH" ] || return 1

  saved="$(mktemp)"
  cp "$INDEX_PATH" "$saved"
  if ! "$py" "$PREFIX/scripts/generate_index.py" >/dev/null 2>&1; then
    rc=1
  elif ! cmp -s "$saved" "$INDEX_PATH"; then
    rc=1
  fi
  cp "$saved" "$INDEX_PATH"
  rm -f "$saved"
  return "$rc"
}

# The `path` values the index lists, one per line, sorted. Takes the tree to
# look in: the vendored one, or an upstream commit not merged yet.
indexed_spec_paths() {
  grep -o '"path"[[:space:]]*:[[:space:]]*"[^"]*"' "$1/$INDEX_REL" \
    | sed 's/^.*:[[:space:]]*"//; s/"$//' \
    | sort
}

# The spec files actually in that tree, in the same repo-relative form the index
# uses. Same recursive view of device-specs/ that upstream's generator takes.
spec_paths_on_disk() {
  (cd "$1" && find device-specs \( -name '*.yaml' -o -name '*.yml' \) -print) | sort
}

# Compare the two lists. Silent and 0 when they agree; otherwise prints one line
# per spec only one side has, and returns 1.
index_name_gaps() {
  local indexed on_disk
  indexed="$(indexed_spec_paths "$1")"
  on_disk="$(spec_paths_on_disk "$1")"
  [ "$indexed" != "$on_disk" ] || return 0
  comm -13 <(printf '%s\n' "$indexed") <(printf '%s\n' "$on_disk") \
    | sed '/^$/d; s/^/in the tree but unindexed (never loads): /'
  comm -23 <(printf '%s\n' "$indexed") <(printf '%s\n' "$on_disk") \
    | sed '/^$/d; s/^/indexed but not in the tree (loader skips): /'
  return 1
}

# Refuse an upstream commit whose index is not the one its own specs generate,
# BEFORE merging it. The checks below ask the same question of the vendored
# tree, but by then the squash and merge commits exist and the only way forward
# is a second refresh.
#
# Two questions, cheap one first. Names need no interpreter and catch an added
# or removed spec. An EDITED spec changes no name, so that one takes upstream's
# generator, run from the commit itself over a throwaway copy.
check_incoming_index() {
  local commit="$1" tree gaps py err
  tree="$(mktemp -d)" || return 1
  # Only these two directories: the generator needs nothing else, and archiving
  # the glyphs would run a Git LFS download through their smudge filter.
  if ! git archive "$commit" device-specs scripts | tar -xf - -C "$tree" ||
     [ ! -f "$tree/$INDEX_REL" ]; then
    echo "::error::${commit:0:9} has no readable $INDEX_REL; not merging it." >&2
    rm -rf "$tree"
    return 1
  fi

  if gaps="$(index_name_gaps "$tree")"; then
    if ! py="$(python_for_specs)"; then
      warn "only checked that the incoming index names every spec: telling whether an"
      warn "edited spec was re-indexed needs a python3 with pyyaml and jsonschema"
      warn "(python3 -m pip install -r $PREFIX/requirements.txt)."
      rm -rf "$tree"
      return 0
    fi
    err="$tree/generate.err"
    cp "$tree/$INDEX_REL" "$tree/published.json"
    if ! "$py" "$tree/scripts/generate_index.py" >/dev/null 2>"$err"; then
      echo "::error::not merging ${commit:0:9}: its own generate_index.py fails over its specs:" >&2
      sed 's/^/::error::  /' "$err" >&2
      echo "::error::Nothing was merged; this tree is as it was." >&2
      rm -rf "$tree"
      return 1
    fi
    if cmp -s "$tree/published.json" "$tree/$INDEX_REL"; then
      rm -rf "$tree"
      return 0
    fi
    gaps="every spec is listed, but some entries predate edits to their specs"
  fi
  rm -rf "$tree"

  echo "::error::not merging ${commit:0:9}: its $INDEX_REL has not been rebuilt for its specs:" >&2
  printf '%s\n' "$gaps" | sed 's/^/::error::  /' >&2
  echo "::error::Nothing was merged; this tree is as it was." >&2
  if [ "$local_source" -eq 0 ] && [ "$REF" = "main" ]; then
    echo "::error::Upstream CI commits the rebuilt index to main some 15 minutes after a" >&2
    echo "::error::spec merges. Run this again once that commit is there." >&2
  else
    echo "::error::Upstream only rebuilds it on main, so '$REF' will not get one." >&2
  fi
  echo "::error::To take these specs now, with an index built here: add --rebuild-index" >&2
  return 1
}

# ---------------------------------------------------------------------------
# Assertions. These run after a pull and are the whole of `--check`.
# ---------------------------------------------------------------------------

# The paths pubspec.yaml bundles out of the subtree, read from pubspec.yaml
# rather than repeated here. The list used to be hardcoded, which meant the
# assertion covered whatever was true on the day it was written: a registry
# added to `assets:` afterwards was bundled by Flutter and checked by nobody,
# which is exactly the hole this script exists to close.
pubspec_subtree_assets() {
  awk '
    /^flutter:/ { in_flutter = 1; next }
    # Any other top-level key ends the flutter: block.
    /^[^[:space:]#]/ { in_flutter = 0; in_assets = 0; next }
    in_flutter && /^[[:space:]]+assets:[[:space:]]*$/ { in_assets = 1; next }
    # A sibling key at any indent ends the asset list.
    in_assets && /^[[:space:]]*[A-Za-z_-]+:/ { in_assets = 0 }
    in_assets && /^[[:space:]]*-[[:space:]]*[^[:space:]#]/ {
      sub(/^[[:space:]]*-[[:space:]]*/, "")
      sub(/[[:space:]]+#.*$/, "")
      gsub(/^["'\'']|["'\'']$/, "")
      if ($0 != "") print
    }
  ' pubspec.yaml | grep "^$PREFIX/"
}

check_bundled_assets() {
  local missing=0 path count specs assets
  assets="$(pubspec_subtree_assets)"

  # An empty list is a failure, not a pass. If pubspec.yaml is restructured so
  # this parse stops matching, a check that silently asserts nothing is worse
  # than no check at all — it reports success over an unexamined tree.
  if [ -z "$assets" ]; then
    echo "::error file=pubspec.yaml::no $PREFIX/ paths found under flutter: assets: — either the" >&2
    echo "::error file=pubspec.yaml::subtree stopped being bundled, or this script can no longer read the list." >&2
    return 1
  fi

  while IFS= read -r path; do
    case "$path" in
      */)
        # Flutter bundles a directory as whatever it contains at build time, so
        # a directory that has become empty ships as nothing at all rather than
        # as an error. Under device-specs/ the contents have to be YAML for the
        # catalogue loader to find anything.
        if [ ! -d "$path" ]; then
          echo "::error file=pubspec.yaml::$path is missing, but pubspec.yaml bundles it." >&2
          missing=1
        elif case "$path" in */device-specs/*) true ;; *) false ;; esac; then
          if [ -z "$(find "$path" -name '*.yaml' -print -quit 2>/dev/null)" ]; then
            echo "::error file=pubspec.yaml::$path has no specs, but pubspec.yaml bundles it." >&2
            missing=1
          fi
        elif [ -z "$(find "$path" -type f ! -empty -print -quit 2>/dev/null)" ]; then
          echo "::error file=pubspec.yaml::$path is empty, but pubspec.yaml bundles it." >&2
          missing=1
        fi ;;
      *)
        if [ ! -s "$path" ]; then
          echo "::error file=pubspec.yaml::$path is missing or empty, but pubspec.yaml bundles it." >&2
          missing=1
        fi ;;
    esac
  done <<< "$assets"

  [ "$missing" -eq 0 ] || return 1

  count=$(printf '%s\n' "$assets" | wc -l | tr -d ' ')
  specs=$(find "$PREFIX/device-specs" -name '*.yaml' 2>/dev/null | wc -l | tr -d ' ')
  log "$specs spec(s) vendored; all $count bundled path(s) present."
}

# The subtree is vendored *unmodified* — that is the property that lets the app
# read the upstream index.json as-is and lets a refresh be one `git subtree
# pull`. An edit made under the prefix here breaks it silently: the change is
# invisible upstream, and the next pull either conflicts with it or quietly
# reverts it. Catch it in the gate instead, where the fix is still "move the
# change upstream" rather than "work out which of these two trees is right".
#
# This compares CONTENT, not commits. A squash commit's tree *is* the subtree's
# content — `git subtree` builds it with `commit-tree` over the upstream rev's
# tree — so one hash comparison answers the question for every way the prefix
# can drift. Walking the commits that touched the prefix does not: a conflict
# resolved during the subtree merge is recorded in the merge commit itself, and
# a later merge can carry a change that belongs to neither parent. Both leave
# the prefix disagreeing with upstream while every individual commit looks
# innocent, which is the whole failure this is here to prevent.
check_subtree_pristine() {
  local squash merge want have edits dirty
  squash="$(newest_subtree_squash)" || squash=""
  if [ -z "$squash" ]; then
    warn "no subtree squash commit in this history (shallow clone?); skipping the pristine check."
    return 0
  fi

  want="$(git rev-parse --verify --quiet "$squash^{tree}")"
  have="$(git rev-parse --verify --quiet "HEAD:$PREFIX")"
  if [ -z "$want" ] || [ -z "$have" ]; then
    warn "could not read $PREFIX or squash commit ${squash:0:9}; skipping the pristine check."
    return 0
  fi

  if [ "$want" != "$have" ]; then
    echo "::error::$PREFIX no longer matches the upstream commit it was vendored from:" >&2
    git diff --stat "$want" "$have" | sed 's/^/::error::  /' >&2
    # A hint, not the check. The merge that brought the squash commit in is the
    # point after which nothing should have touched the prefix — but an edit
    # made *while resolving* that merge lives in the merge commit, which no
    # range starting after it can name. Say so rather than printing an empty
    # list and leaving someone hunting for a commit that is not there.
    merge="$(git rev-list --parents HEAD | awk -v s="$squash" '$3 == s { print $1; exit }')"
    edits=""
    [ -n "$merge" ] && edits="$(git log --no-merges --oneline "$merge..HEAD" -- "$PREFIX")"
    if [ -n "$edits" ]; then
      echo "::error::Commits since the subtree merge that touch it:" >&2
      printf '%s\n' "$edits" | sed 's/^/::error::  /' >&2
    else
      echo "::error::No later commit touches it, so the change is in the subtree merge" >&2
      echo "::error::itself — a conflict resolved by editing the spec rather than by" >&2
      echo "::error::taking upstream's side." >&2
    fi
    echo "::error::The subtree is vendored unmodified. Make the change in" >&2
    echo "::error::liberatedbread-protocol-specs and re-run this script — or, while" >&2
    echo "::error::iterating, pull the branch you are writing it on with --from." >&2
    return 1
  fi

  # HEAD is right; the files on disk still might not be. Untracked counts: an
  # unstaged YAML dropped into device-specs/devices/ is bundled by Flutter at
  # build time exactly like a real one.
  dirty="$(git status --porcelain -- "$PREFIX")"
  [ -n "$dirty" ] || return 0

  # One exception, and it is narrow: the spec index, rebuilt from the specs
  # vendored right here. That is not an edit to upstream's content — it is
  # upstream's own generator run over upstream's own specs, which is why it can
  # be verified rather than trusted. Anything else under the prefix, including
  # an index that merely looks plausible, still fails.
  if [ "$(printf '%s\n' "$dirty" | cut -c4-)" = "$INDEX_PATH" ]; then
    index_is_generated_output
    case $? in
      0)
        warn "$INDEX_PATH is locally rebuilt (uncommitted) and matches the vendored specs."
        warn "Fine while iterating; do not commit it — the next refresh discards it."
        return 0 ;;
      2)
        echo "::error::$INDEX_PATH is modified and cannot be verified here." >&2
        no_python_error
        echo "::error::Or discard it: git checkout -- $INDEX_PATH" >&2
        return 1 ;;
    esac
  fi

  echo "::error::$PREFIX has uncommitted changes:" >&2
  printf '%s\n' "$dirty" | sed 's/^/::error::  /' >&2
  echo "::error::Spec changes belong upstream, not in this working copy." >&2
  return 1
}

# The index is the list the app's loader reads, so a spec it does not name is a
# spec the app does not have. A refresh refuses such a commit before merging it
# (check_incoming_index); this is the same question about the tree already here,
# for `--check` and for a subtree pulled by hand.
# Cheap, exact, and no interpreter required: compare the two path lists.
check_index_covers_specs() {
  local gaps
  if [ ! -f "$INDEX_PATH" ]; then
    echo "::error::$INDEX_PATH is missing; the app's catalogue loader has nothing to read." >&2
    return 1
  fi

  gaps="$(index_name_gaps "$PREFIX")" && return 0
  echo "::error::$INDEX_REL disagrees with the specs vendored beside it:" >&2
  printf '%s\n' "$gaps" | sed 's/^/::error::  /' >&2
  echo "::error::Usually this means the index upstream published predates these specs —" >&2
  echo "::error::a branch, or a main commit whose index CI has not committed yet. Either" >&2
  echo "::error::refresh again once it has, or build it here: ./scripts/update-specs.sh --rebuild-index" >&2
  return 1
}

# The catalogue has to be valid against its OWN schema, and this is the only
# place that can notice.
#
# The Rust parser is deliberately tolerant — it ignores keys it has not heard
# of, so that a spec using a construct this app predates still loads rather than
# taking the whole device down. That tolerance is right, and it means the app
# cannot tell a forward-compatible spec from a broken one. The proof arrived
# whole: the wave that added fifty specs was vendored while nineteen of them
# failed upstream's own `validate_specs.py`, and every mobile-side signal was
# green — cargo parsed all 188, `flutter analyze` was clean, this script's other
# three checks passed. Sixteen of the nineteen had a bespoke block sitting at
# the top level where the schema had since closed it, so their protocol facts
# were somewhere no reader would look for them; three carried a `websocket:`
# block in a shape the schema had replaced, so nothing could execute it.
#
# Upstream CI does run this, which is what makes the gap a WINDOW rather than a
# hole: a spec branch, a local checkout, or a main whose CI has not finished can
# all be vendored here in the meantime. Running the vendored validator against
# the vendored specs closes it — the validator ships in the subtree, so it is
# always the one that matches the catalogue beside it.
#
# Skipped, with a warning, when the interpreter cannot import PyYAML and
# jsonschema: this script's other checks need no interpreter at all and work on
# a shallow clone, and that is worth keeping. CI installs both (see the
# "Check the vendored protocol-specs subtree" job), so the gate is real where it
# is enforced.
check_specs_validate() {
  if [ ! -f "$PREFIX/scripts/validate_specs.py" ]; then
    warn "no validator in the subtree; skipping the schema check."
    return 0
  fi
  local python
  if ! python="$(python_for_specs)"; then
    warn "no python3 with pyyaml and a jsonschema new enough for draft"
    warn "2020-12 (>= 4.0); skipping the schema check. An older jsonschema"
    warn "imports fine but has no Draft202012Validator, so it is not a"
    warn "candidate. CI runs this check."
    warn "Here: python3 -m pip install -r $PREFIX/requirements.txt"
    warn "(or set PYTHON=/path/to/a/newer/python3)"
    return 0
  fi

  local output
  if output="$(cd "$PREFIX" && "$python" scripts/validate_specs.py 2>&1)"; then
    log "$(printf '%s\n' "$output" | tail -n 1)"
    return 0
  fi

  # A non-zero exit is not proof that a spec is invalid. The validator also
  # exits non-zero when it cannot run at all — a missing import, an unreadable
  # schema — and blaming upstream's catalogue for our own broken toolchain
  # sends someone to the wrong repository entirely. A real validation failure
  # always prints at least one `FAIL <path>` line, so require one before
  # claiming the specs are at fault.
  # Here-string, not `printf | grep -q`: see ci-format-selftest.sh — an early
  # grep exit SIGPIPEs printf, and under pipefail that reads as "no FAIL".
  if ! grep -q '^FAIL' <<<"$output"; then
    echo "::error::could not RUN the vendored validator ($python). This says" >&2
    echo "::error::nothing about whether the specs are valid — the tool did not" >&2
    echo "::error::get far enough to judge them. Its output was:" >&2
    printf '%s\n' "$output" | sed 's/^/::error::  /' >&2
    echo "::error::If that is an ImportError, install upstream's requirements:" >&2
    echo "::error::  python3 -m pip install -r $PREFIX/requirements.txt" >&2
    echo "::error::(or set PYTHON=/path/to/a/newer/python3)." >&2
    return 1
  fi

  # Each failure is a `FAIL <path>` line followed by its indented reasons, and
  # the validator prints a PASS line for everything else. Reproduce exactly the
  # failing stanzas: `grep -A n` guesses a stanza length and trails whatever
  # PASSed next into the error output.
  printf '%s\n' "$output" |
    awk '/^FAIL/ {p=1} /^PASS/ {p=0} p' |
    sed 's/^/::error::  /' >&2
  echo "::error::The vendored catalogue does not validate against its own schema." >&2
  echo "::error::These specs are broken UPSTREAM, not here — the app loads them anyway" >&2
  echo "::error::(the Rust parser ignores keys it does not know), so the damage is a" >&2
  echo "::error::construct that silently does nothing rather than a visible failure." >&2
  echo "::error::Fix them in liberatedbread-protocol-specs and refresh again." >&2
  return 1
}

# The local index used to be written to device-specs/index-temp.json, before
# it moved under examples/ — the directory pubspec bundles, where it is
# gitignored (see regen-spec-index.sh). A tree that ran the old generator
# still has one at the old path: untracked, read by nothing, and, being an
# uncommitted file inside the subtree, enough on its own to fail the pristine
# check and stop a refresh. It is this repo's generated output, never
# upstream's content, so it is removed rather than reported. Only when
# untracked: an index-temp.json upstream ever commits is theirs, and the
# checks judge it like any other vendored file.
LEGACY_INDEX_TEMP="$PREFIX/device-specs/index-temp.json"
sweep_legacy_index_temp() {
  [ -e "$LEGACY_INDEX_TEMP" ] || return 0
  git ls-files --error-unmatch -- "$LEGACY_INDEX_TEMP" >/dev/null 2>&1 && return 0
  rm -f -- "$LEGACY_INDEX_TEMP" || return 1
  log "removed the stale $LEGACY_INDEX_TEMP (the local index now lives under examples/)"
}

run_checks() {
  local rc=0
  sweep_legacy_index_temp || rc=1
  check_bundled_assets || rc=1
  check_index_covers_specs || rc=1
  check_subtree_pristine || rc=1
  check_specs_validate || rc=1
  return "$rc"
}

# ---------------------------------------------------------------------------
# --check: verify the tree we already have. No network, no pull, no git state.
# ---------------------------------------------------------------------------
if [ "$check_only" -eq 1 ]; then
  [ "$saw_ref" -eq 0 ] || { echo "::error::--check takes no ref" >&2; exit 2; }
  split="$(recorded_split)"
  if [ -n "$split" ]; then
    log "vendored at upstream ${split:0:9}"
  else
    warn "no recorded upstream commit found in this history."
  fi
  # `--check --rebuild-index` is the "make this tree consistent without
  # touching the network" combination: the specs are already here, so the index
  # for them can be built from them. Explicitly asked for, so it is not a
  # surprise write from a command that otherwise only reads.
  if [ "$rebuild_index" = "1" ]; then
    rebuild_vendored_index || exit 1
  fi
  run_checks || exit 1
  exit 0
fi

# ---------------------------------------------------------------------------
# The pull.
# ---------------------------------------------------------------------------

# git-subtree ships in contrib/, so it is packaged separately or omitted
# entirely on some installs (Apple's git being the one people actually hit).
# Without this the failure is `git: 'subtree' is not a git command`, which
# reads like a typo in this script rather than a missing package.
if [ ! -x "$(git --exec-path)/git-subtree" ] && ! command -v git-subtree >/dev/null 2>&1; then
  echo "::error::git-subtree is not installed. It ships with git on most distros;" >&2
  echo "::error::on macOS use Homebrew's git (Apple's does not include it)." >&2
  exit 1
fi

# A locally rebuilt index is this script's own doing, and the pull is about to
# overwrite it with upstream's anyway. Dropping it is what keeps the rebuild
# from ever becoming a merge: the tree that meets the merge is the tree upstream
# last gave us. Only when it verifies as generator output — anything else is
# someone's edit, and the clean-tree check below should say so. Decided here,
# done just before the merge: a run that stops in between keeps the rebuild.
drop_local_index=0
if [ -n "$(git status --porcelain -- "$INDEX_PATH")" ]; then
  if index_is_generated_output; then
    drop_local_index=1
  else
    warn "$INDEX_PATH is modified and is not what the vendored specs generate."
    warn "If it is a stale local rebuild: git checkout -- $INDEX_PATH"
  fi
fi

# `git subtree pull` merges, so it refuses to start on a tree with local
# changes — and it refuses *after* fetching, with a message about the merge
# rather than about the working copy. Say it plainly first.
#
# TRACKED changes, repo-wide. That is git-subtree's own bar (its ensure_clean
# is `git diff-index HEAD` plus the cached form), and it has to be repo-wide
# for a second reason: the merge commit this pull writes takes whatever is in
# the index, so a staged change anywhere else would be swept into a commit
# labelled "Update vendored protocol-specs".
#
# UNTRACKED files, under the prefix ONLY. This check used to be a bare `git
# status --porcelain`, which refused to pull over a scratch file in the repo
# root or an untracked fixture three directories away — stricter than
# git-subtree itself and for nothing: a merge does not touch a file git has
# never heard of. Under the prefix it is a different matter and the narrow
# check stays: an unstaged YAML dropped into device-specs/ is bundled by
# Flutter at build time exactly like a vendored one, and the pull would leave
# it sitting there looking vendored.
if [ "$drop_local_index" -eq 1 ]; then
  dirty_tracked="$(git status --porcelain --untracked-files=no -- . ":(exclude)$INDEX_PATH")"
else
  dirty_tracked="$(git status --porcelain --untracked-files=no)"
fi
if [ -n "$dirty_tracked" ]; then
  echo "::error::tracked files have uncommitted changes; commit or stash before refreshing the subtree." >&2
  printf '%s\n' "$dirty_tracked" >&2
  exit 1
fi

sweep_legacy_index_temp || exit 1
untracked_in_prefix="$(git ls-files --others --exclude-standard -- "$PREFIX")"
if [ -n "$untracked_in_prefix" ]; then
  echo "::error::untracked files under $PREFIX; the subtree is vendored unmodified," >&2
  echo "::error::and Flutter bundles these exactly like a vendored spec. Remove them" >&2
  echo "::error::(or move the change upstream) before refreshing:" >&2
  printf '%s\n' "$untracked_in_prefix" | sed 's/^/::error::  /' >&2
  exit 1
fi

# A local checkout can be at a commit that exists nowhere else. The subtree
# squash records that SHA in its message, so a teammate who tries to trace the
# vendored content back finds nothing. Fine while iterating, worth saying.
local_source=0
case "$REMOTE" in
  *://*|git@*)
    # A remote branch other than main is the trap AGENTS.md describes:
    # upstream squash-merges, so the branch tip this pull records vanishes
    # when the PR lands, and every later pull degrades into a full-tree
    # squash. Fine for UNCOMMITTED iteration, never for a committed refresh.
    if [ "$REF" != "main" ]; then
      warn "pulling upstream's '$REF', not main: its tip disappears when the PR"
      warn "squash-merges and the split commit recorded here will dangle."
      warn "Do not commit this refresh; re-pull main once the spec PR lands."
    fi ;;
  *) local_source=1
     warn "pulling from a local checkout ($REMOTE) — the recorded upstream"
     warn "commit will not exist for anyone else until that branch is pushed." ;;
esac

# With --squash we keep none of upstream's objects, so the previously recorded
# split commit is usually absent locally — and git-subtree needs it to write
# the "changes from X..Y" message. git 2.42+ fetches it itself; older git dies
# with "could not rev-parse split hash" and no hint that the fix is a fetch.
# Doing it here makes the script work on the git people actually have, and
# turns "upstream rewrote history and dropped that commit" into a warning
# printed before the pull rather than a cryptic failure during it.
BEFORE_SPLIT="$(recorded_split)"
if [ -n "$BEFORE_SPLIT" ] && ! git cat-file -e "${BEFORE_SPLIT}^{commit}" 2>/dev/null; then
  if ! git fetch --no-tags "$REMOTE" "$BEFORE_SPLIT" >/dev/null 2>&1; then
    warn "$REMOTE no longer has the recorded upstream commit ${BEFORE_SPLIT:0:9};"
    warn "if the pull fails on it, see the recovery note it prints."
  fi
fi

BEFORE="$(git rev-parse HEAD)"
log "pulling $PREFIX from $REMOTE @ $REF"

# `git subtree pull --squash` is a fetch and then a merge. They are run apart so
# the index can be checked in between, and the merge takes the very commit that
# was checked: a pull would fetch the ref again and could get a newer one.
# Output is tee'd rather than swallowed so it still scrolls past live — the
# copy is only read to tell the failure modes apart.
pull_log="$(mktemp)"
trap 'rm -f "$pull_log"' EXIT
INCOMING=""
if git fetch --no-tags "$REMOTE" "$REF" 2>&1 | tee "$pull_log"; then
  INCOMING="$(git rev-parse --verify --quiet 'FETCH_HEAD^{commit}')"
fi
if [ -z "$INCOMING" ]; then
  echo "::error::could not fetch '$REF' from $REMOTE; the tree is unchanged." >&2
  echo "::error::Check that it exists there." >&2
  # The one that actually bites: git refuses to fetch a branch out of a
  # shallow clone, and says so in terms of "shallow roots" rather than in
  # terms of the thing you asked for.
  if [ "$local_source" -eq 1 ]; then
    echo "::error::A shallow local checkout cannot be fetched from — push" >&2
    echo "::error::the branch and pull from the remote instead." >&2
  fi
  exit 1
fi

# Whether this run will build the index itself, which is the one reason to take
# a commit whose own index is stale. A local checkout is the case that needs it
# by default: its index is whatever upstream CI last published on main, so on
# any branch — or on any tree with an uncommitted spec — it predates the spec
# being iterated on, and the app would load a catalogue without it. Forced with
# --rebuild-index for the same situation on a remote ref, which is the window
# between a spec merging and CI committing the index.
will_rebuild=0
if [ "$rebuild_index" = "1" ] || { [ "$rebuild_index" = "auto" ] && [ "$local_source" -eq 1 ]; }; then
  will_rebuild=1
fi
[ "$will_rebuild" -eq 1 ] || check_incoming_index "$INCOMING" || exit 1

if [ "$drop_local_index" -eq 1 ]; then
  git checkout --quiet -- "$INDEX_PATH" || exit 1
  log "discarded the locally rebuilt index; the pull brings upstream's."
fi

if ! git subtree merge --prefix="$PREFIX" --squash \
     -m "Update vendored protocol-specs

Refreshed from $REF via scripts/update-specs.sh." "$INCOMING" 2>&1 | tee "$pull_log"; then
  # Very different failures reach here and the advice differs for each, so ask
  # git which one it was rather than guessing. An unresolved merge leaves
  # MERGE_HEAD behind; one that never started leaves the tree untouched, and
  # telling someone to resolve conflicts they do not have sends them looking
  # for a merge that is not there.
  if [ -e "$(git rev-parse --git-dir)/MERGE_HEAD" ]; then
    echo "::error::the subtree merge hit conflicts. Resolve them, 'git add' them," >&2
    echo "::error::and commit — the merge is in progress." >&2
  elif grep -q 'could not rev-parse split hash' "$pull_log"; then
    # Upstream force-pushed or garbage-collected the commit we recorded, so
    # there is no common point to diff against any more. Re-adding is the
    # documented way out and it is not destructive: the next commit records a
    # fresh baseline and the vendored files are unchanged by it.
    echo "::error::the recorded upstream commit is gone from $REMOTE — history there" >&2
    echo "::error::was rewritten. Re-baseline the subtree with the ordinary commands:" >&2
    echo "::error::  git rm -r --quiet $PREFIX && git commit -m 'Re-baseline vendored specs'" >&2
    echo "::error::  git subtree add --prefix=$PREFIX $REMOTE $REF --squash" >&2
  else
    echo "::error::the subtree merge failed before it started; the tree is unchanged." >&2
  fi
  exit 1
fi

changed=1
if [ "$(git rev-parse HEAD)" = "$BEFORE" ]; then
  changed=0
  log "already at that ref; checking the bundled paths anyway."
fi

AFTER_SPLIT="$(recorded_split)"
if [ -n "$AFTER_SPLIT" ]; then
  if [ "$AFTER_SPLIT" != "$BEFORE_SPLIT" ] && [ -n "$BEFORE_SPLIT" ]; then
    log "upstream ${BEFORE_SPLIT:0:9} -> ${AFTER_SPLIT:0:9}"
  else
    log "vendored at upstream ${AFTER_SPLIT:0:9}"
  fi
fi

# Build the index the specs we just vendored actually deserve; see will_rebuild.
if [ "$will_rebuild" -eq 1 ]; then
  rebuild_vendored_index || exit 1
fi

# Run even when the pull was a no-op: the question these answer is "does the
# tree satisfy pubspec.yaml", and that can stop being true without the subtree
# moving at all.
run_checks || exit 1

# Rebuild the LOCAL index-temp.json so a build off THIS checkout sees every
# vendored spec even though the committed index.json lags (CI rebuilds it on
# main; a local-checkout pull cannot). Gitignored; the app prefers it. The
# run-*.sh scripts also regenerate it, so this just makes a bare `update-specs`
# self-sufficient. See scripts/regen-spec-index.sh.
# shellcheck source=regen-spec-index.sh
source "$SCRIPT_DIR/regen-spec-index.sh" || exit 1
regen_spec_index || exit 1

# Rewrite the iOS Bonjour allow-list from the catalogue. Unlike the index this
# output is COMMITTED — it ships in the iOS bundle. The subtree pull above has
# already written its squash and merge commits, so a changed plist gets a
# commit of its own below: test/platform/ios_bonjour_catalogue_test.dart fails
# the unit job without it, and leaving it for the caller to notice once put a
# red refresh on main. Doing it here is what makes a new Wi-Fi spec
# discoverable on iOS without anyone remembering to edit a plist. See
# scripts/regen-bonjour-services.sh.
# shellcheck source=regen-bonjour-services.sh
source "$SCRIPT_DIR/regen-bonjour-services.sh" || exit 1
# `|| exit 1` like every other generated artefact here, and for the reason that
# function's own header states: this script runs under `set -uo pipefail` with
# no `-e`, so a bare call discards the status. A malformed spec, a permissions
# error on the temp plist or a renamed NSBonjourServices key all made the
# heredoc print a traceback that scrolled past inside a subtree pull, the
# success trailer print anyway, and the run exit 0 — leaving the committed
# allow-list silently behind the catalogue, which is the exact iOS invisibility
# this mechanism exists to prevent. `--check` cannot catch it either: it does
# not re-derive the plist.
regen_bonjour_services || exit 1

# Whether or not this pull moved anything: a run stopped by the checks above
# leaves the regeneration to the next one. The script refuses to start with
# tracked changes in the tree, so a plist that differs now is the line above's.
if ! git diff --quiet -- ios/Runner/Info.plist; then
  git commit --quiet -m "Follow the refreshed specs in the iOS Bonjour list

Regenerated by scripts/update-specs.sh." -- ios/Runner/Info.plist || exit 1
  log "committed the iOS Bonjour list, which follows the catalogue."
fi

if [ "$changed" -eq 1 ]; then
  log "Now run ./scripts/test.sh. A new spec should need no edit here: a failure"
  log "means the app would mishandle one. ./scripts/spec_coverage.sh lists what"
  log "the specs describe that the app does not use yet."
fi
