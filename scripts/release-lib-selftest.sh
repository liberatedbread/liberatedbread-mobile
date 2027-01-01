#!/usr/bin/env bash
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
#
# Exercises the parts of scripts/release-lib.sh that decide WHAT gets released,
# without a phone, a store or a network: the prompts, the version and
# changelog parsing, the release record (and its shared copy, through a
# stand-in gh), tag resolution against a throwaway repo with a throwaway
# "origin", and a rehearsal of a whole release_main run. The guided release
# itself only runs a few times a year, so its own bugs would otherwise surface
# mid-release.
#
# Runs in scripts/test.sh and CI's gate job; needs bash, git and awk.

# shellcheck disable=SC2015,SC2030,SC2031,SC2034  # `a && pass || fail` is the idiom here; TAG/RELEASE_SHA are set in subshells on purpose; REMOTE is read by the sourced lib
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd)" || exit 1
# shellcheck source=release-lib.sh
source "$ROOT/scripts/release-lib.sh"

# shellcheck source=scripts/selftest-lib.sh
source "$ROOT/scripts/selftest-lib.sh"
expect() { check_eq "$@"; } # expect LABEL WANT GOT

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
# The shared record syncs through gh; only the cases below that stub gh for
# it turn it back on.
export LB_RELEASE_SHARED_RECORD=0

# ── prompts ──────────────────────────────────────────────────────────────────

expect "ask: empty line takes the default" "dflt" "$(ask q dflt <<<"" 2>/dev/null)"
expect "ask: an answer wins" "mine" "$(ask q dflt <<<"mine" 2>/dev/null)"
expect "ask_required: skips blank lines" "x" "$(printf '\n\nx\n' | ask_required q 2>/dev/null)"
expect "ask_required: end of input fails, not loops" 1 \
  "$( (x="$(ask_required q </dev/null 2>/dev/null)" || exit 1); echo $?)"
expect "ask_version: re-asks on junk, drops a v" "1.2.3" "$(printf 'junk\nv1.2.3\n' | ask_version 0.0.1 2>/dev/null)"
expect "ask_version: end of input fails, not loops" 1 \
  "$( (x="$(ask_version 0.0.1 </dev/null 2>/dev/null)" || exit 1); echo $?)"
confirm q y <<<"" 2>/dev/null && pass "confirm: default y" || fail "confirm: default y"
confirm q <<<"" 2>/dev/null && fail "confirm: default n" || pass "confirm: default n"
confirm q n <<<"YES" 2>/dev/null && pass "confirm: case-insensitive" || fail "confirm: case-insensitive"
expect "confirm: re-asks on junk" 0 "$(printf 'maybe\ny\n' | confirm q 2>/dev/null; echo $?)"
expect "choose: re-asks out of range" 2 "$(printf '0\n9\nx\n2\n' | choose q a b 2>/dev/null)"
(pause <<<"" 2>/dev/null; echo "after") | grep -q after && pass "pause: Enter continues" ||
  fail "pause: Enter continues"
expect "pause: q exits 0 without continuing" "" "$( (pause <<<"q" >/dev/null 2>&1; echo after) )"
expect "checklist: a no stops" 1 "$( (checklist a b <<<$'y\nn' >/dev/null 2>&1); echo $?)"

# ── parsing ──────────────────────────────────────────────────────────────────

expect "pubspec_version strips +N" "0.1.0" "$(printf 'name: x\nversion: 0.1.0+1\n' | pubspec_version)"
expect "pubspec_version without +N" "1.2.3" "$(printf 'version:   1.2.3\n' | pubspec_version)"
expect "build_number_from_log" "202611111830" \
  "$(printf 'x\n[release] flutter build ipa --release --build-number=202611111830\n' | build_number_from_log)"

cat >"$TMP/CHANGELOG.md" <<'EOF'
# Changelog

## [Unreleased]

## [0.2.0] - 2026-12-01

### Added

- two point oh

## [0.1.0] - 2026-11-20

### Fixed

- one

[0.1.0]: https://example.invalid
EOF
expect "changelog_heading finds the dated heading" "## [0.2.0] - 2026-12-01" \
  "$(changelog_heading 0.2.0 <"$TMP/CHANGELOG.md")"
expect "changelog_heading: dots are literal" "" "$(changelog_heading 0x2x0 <"$TMP/CHANGELOG.md")"
expect "changelog_section: body only, trimmed" $'### Added\n\n- two point oh' \
  "$(changelog_section 0.2.0 <"$TMP/CHANGELOG.md")"
expect "changelog_section: stops at link refs" $'### Fixed\n\n- one' \
  "$(changelog_section 0.1.0 <"$TMP/CHANGELOG.md")"
expect "changelog_section: missing version is empty" "" "$(changelog_section 9.9.9 <"$TMP/CHANGELOG.md")"

# ── version bump and CHANGELOG cut ───────────────────────────────────────────

version_valid 1.2.3 && pass "version_valid: X.Y.Z" || fail "version_valid: X.Y.Z"
version_valid 1.2.3-rc.1 && pass "version_valid: prerelease" || fail "version_valid: prerelease"
version_valid 1.2 && fail "version_valid: X.Y refused" || pass "version_valid: X.Y refused"
version_valid 1.2.3+4 && fail "version_valid: +N refused" || pass "version_valid: +N refused"
version_gt 0.10.0 0.9.9 && pass "version_gt: numeric, not string" || fail "version_gt: numeric, not string"
version_gt 1.0.0 1.0.0 && fail "version_gt: equal is not greater" || pass "version_gt: equal is not greater"
version_gt 1.0.0 1.0.0-rc1 && pass "version_gt: release beats prerelease" || fail "version_gt: release beats prerelease"
version_gt 1.0.0-rc2 1.0.0-rc1 && pass "version_gt: rc2 > rc1" || fail "version_gt: rc2 > rc1"
version_gt 0.9.0 1.0.0-rc1 && fail "version_gt: lower core" || pass "version_gt: lower core"
expect "version_bump patch" "0.3.8" "$(version_bump patch 0.3.7)"
expect "version_bump minor" "0.4.0" "$(version_bump minor 0.3.7)"
expect "version_bump major drops a prerelease" "2.0.0" "$(version_bump major 1.9.9-rc1)"
expect "pubspec_set_version keeps +N and the rest" $'name: x\nversion: 0.2.0+7 # c\nfoo: version: 1' \
  "$(printf 'name: x\nversion: 0.1.0+7 # c\nfoo: version: 1\n' | pubspec_set_version 0.2.0)"
expect "pubspec_set_version without +N" "version: 1.0.0" \
  "$(printf 'version:   0.9.0\n' | pubspec_set_version 1.0.0)"

cat >"$TMP/unrel.md" <<'EOF'
# Changelog

## Unreleased

### Added

- the new thing


## [0.1.0] - 2026-11-20

- one
EOF
expect "changelog_cut: entries move under a dated heading" "# Changelog

## Unreleased

## [0.2.0] - 2026-12-01

### Added

- the new thing

## [0.1.0] - 2026-11-20

- one" "$(changelog_cut 0.2.0 2026-12-01 <"$TMP/unrel.md")"
expect "changelog_cut: the result parses" $'### Added\n\n- the new thing' \
  "$(changelog_cut 0.2.0 2026-12-01 <"$TMP/unrel.md" | changelog_section 0.2.0)"
expect "changelog_cut: bracketed heading, last section, link refs kept" \
  $'## [Unreleased]\n\n## [1.0.0] - d\n\n- a\n\n[0.1.0]: https://example.invalid' \
  "$(printf '## [Unreleased]\n- a\n\n[0.1.0]: https://example.invalid\n' | changelog_cut 1.0.0 d)"
expect "changelog_cut: no blank line added at EOF" $'## Unreleased\n\n## [1.0.0] - d\n\n- a' \
  "$(printf '## Unreleased\n\n- a\n' | changelog_cut 1.0.0 d)"
expect "changelog_cut: placeholder only is empty (2)" 2 \
  "$(printf '## Unreleased\n\nNothing yet :p\n\n## [0.0.0] - x\n' | changelog_cut 0.1.0 d >/dev/null; echo $?)"
expect "changelog_cut: placeholder dropped beside entries" $'## Unreleased\n\n## [0.1.0] - d\n\n- real' \
  "$(printf '## Unreleased\n\nNothing yet.\n- real\n' | changelog_cut 0.1.0 d)"
expect "changelog_cut: existing section refused (3)" 3 \
  "$(changelog_cut 0.1.0 d <"$TMP/unrel.md" >/dev/null; echo $?)"
expect "changelog_cut: no Unreleased heading (4)" 4 \
  "$(printf '# C\n\n## [0.1.0] - x\n' | changelog_cut 0.2.0 d >/dev/null; echo $?)"

# ── release record ───────────────────────────────────────────────────────────

R="$TMP/record.txt"
expect "record_get on a missing file" "" "$(record_get "$R" A)"
record_set "$R" A 1
record_set "$R" B 'https://x/y?a=b&c=d'
record_set "$R" A 2
expect "record_set replaces in place" $'A=2\nB=https://x/y?a=b&c=d' "$(cat "$R")"
expect "record_get with & and / in the value" 'https://x/y?a=b&c=d' "$(record_get "$R" B)"
expect "record_get: prefix keys do not collide" "" "$(record_get "$R" AB)"

# ── phone preflight: the skip option ─────────────────────────────────────────
#
# A skip never counts as the step passing: it is recorded under its own key,
# and the platform hook (the phone runners) is not reached.

(
  parse_args --from-tag v1.0.0 --skip-device-tests
  expect "parse_args: --skip-device-tests" "true/existing/v1.0.0" "$SKIP_DEVICE_TESTS/$MODE/$TAG"
  parse_args --new-tag
  expect "parse_args: no skip by default" "false" "$SKIP_DEVICE_TESTS"
)
expect "release args: nothing physical" "--all --expect-lan-devices --no-printing" \
  "${RELEASE_DEVICE_TEST_ARGS[*]}"
preflight_case() { # preflight_case SKIP_FLAG STDIN — prints DONE/SKIPPED/hook
  (
    RECORD="$TMP/preflight-record.txt" PLATFORM_KEY=ANDROID PLATFORM_NAME=Android
    RELEASE_SHA=abc123 SHORT_SHA=abc123 SKIP_DEVICE_TESTS="$1"
    rm -f "$RECORD"
    hook=no
    # shellcheck disable=SC2329  # stubs: device_preflight calls them
    platform_device_tests() { hook=yes; }
    # shellcheck disable=SC2329  # (the same)
    require_clean() { :; }
    device_preflight <<<"$2" >/dev/null 2>&1
    printf '%s/%s/%s' "$(recorded PREFLIGHT_ANDROID_DONE_SHA)" \
      "$(recorded PREFLIGHT_ANDROID_SKIPPED_SHA)" "$hook"
  )
}
expect "device_preflight: --skip-device-tests skips without asking" "/abc123/no" \
  "$(preflight_case true "")"
expect "device_preflight: No at the prompt skips" "/abc123/no" "$(preflight_case false n)"
expect "device_preflight: Yes runs and marks done" "abc123//yes" "$(preflight_case false y)"

# ── resuming a build: only the bytes that passed verification may be reused ──

reuse_artifact_case() { # reuse_artifact_case CONTENT — build_and_verify's status
  (
    local dir="$TMP/reuse-$1" sum
    mkdir -p "$dir"
    printf 'original\n' >"$dir/app.aab"
    sum="$(sha256_of "$dir/app.aab")"
    RECORD="$dir/record.txt" RELEASE_SHA=abc SHORT_SHA=abc
    PLATFORM=android PLATFORM_KEY=ANDROID PLATFORM_NAME=Android
    BUILD_NUMBER_KEY=ANDROID_VERSION_CODE ARTIFACT_SHA_KEY=AAB_SHA256
    AUTO_SKIP=1
    record RELEASE_SHA abc
    record BUILD_ANDROID_DONE_SHA abc
    record ANDROID_VERSION_CODE 42
    record ANDROID_ARTIFACT "$dir/app.aab"
    record AAB_SHA256 "$sum"
    printf '%s\n' "$1" >"$dir/app.aab"
    # shellcheck disable=SC2329  # called indirectly on a cache miss
    platform_verify() { :; }
    build_and_verify >/dev/null 2>&1
  )
}
expect "build resume: an unchanged artifact can be reused" 0 \
  "$(reuse_artifact_case original; echo $?)"
expect "build resume: a changed artifact is refused" 1 \
  "$(reuse_artifact_case tampered; echo $?)"

# Declining publication is a stop, not a request for the manual fallback: the
# shared publish() would otherwise mark the release done after the fallback's
# pause. Evaluate the real platform hook, with only its store/API seams stubbed.
expect "Android publication: No stops before the manual fallback" 0 \
  "$( (
    PLATFORM_NAME=Android PLATFORM_KEY=ANDROID BUILD_NUMBER=42 TAG=v1.0.0
    PLAY_PUBLISH=unused PLAY_CONSOLE_URL=unused PLAY_NOTES_LIMIT=500
    PLAY_SERVICE_ACCOUNT=unused STORE_NOTES=unused
    # shellcheck disable=SC2329  # called by the evaluated platform hook
    store_notes() { :; }
    # shellcheck disable=SC2329  # called by the evaluated platform hook
    play_api() { return 0; }
    eval "$(sed -n '/^platform_publish()/,/^release_main /p' "$ROOT/scripts/release-android.sh" | sed '$d')"
    platform_publish <<<$'0.2\nn' >/dev/null 2>&1
  ); echo $?)"
expect "Apple publication: No stops before the manual fallback" 0 \
  "$( (
    VERSION=1.0.0 BUILD_NUMBER=42 TAG=v1.0.0
    # shellcheck disable=SC2329  # called by the evaluated platform hook
    version_state() { printf 'PREPARE_FOR_SUBMISSION\n'; }
    eval "$(sed -n '/^stop_unpublished()/,/^publish_by_hand()/p' "$ROOT/scripts/release-apple.sh" | sed '$d')"
    publish_through_api <<<n >/dev/null 2>&1
  ); echo $?)"

# ── require_clean: the generated-bindings hint ───────────────────────────────

# clean_out SETUP — in a throwaway repo holding both generated-binding paths
# and one source file, run SETUP, then print what require_clean says.
clean_out() {
  local repo="$TMP/clean-$RANDOM$RANDOM"
  mkdir -p "$repo/lib/src/rust" "$repo/rust/src" "$repo/lib/app"
  (
    cd "$repo" || exit 1
    git init -q . && git config user.email t@example.com && git config user.name t
    echo a >lib/src/rust/frb_generated.dart
    echo a >rust/src/frb_generated.rs
    echo a >lib/app/main.dart
    git add -A && git commit -qm init
    eval "$1"
    (require_clean "Here") 2>&1
  )
}
clean_hint() { # clean_hint SETUP — "hint" when the bindings hint appeared
  [[ "$(clean_out "$1")" == *"Only generated FRB bindings differ"* ]] && echo hint || echo none
}
expect "require_clean: unstaged Dart bindings get the hint" hint \
  "$(clean_hint 'echo b >lib/src/rust/frb_generated.dart')"
expect "require_clean: staged Dart bindings get the hint" hint \
  "$(clean_hint 'echo b >lib/src/rust/frb_generated.dart && git add -A')"
expect "require_clean: the Rust-side binding gets the hint" hint \
  "$(clean_hint 'echo b >rust/src/frb_generated.rs')"
expect "require_clean: both sides, staged and not, get the hint" hint \
  "$(clean_hint 'echo b >rust/src/frb_generated.rs && git add -A && echo c >lib/src/rust/frb_generated.dart')"
expect "require_clean: a source change among them gets none" none \
  "$(clean_hint 'echo b >lib/src/rust/frb_generated.dart && echo b >lib/app/main.dart')"
[[ "$(clean_out 'echo b >rust/src/frb_generated.rs && git add -A')" == \
  *"checkout HEAD -- lib/src/rust rust/src/frb_generated.rs"* ]] &&
  pass "require_clean: the hint restores both paths, staged or not" ||
  fail "require_clean: the hint restores both paths, staged or not"

# ── tag resolution against a throwaway origin ────────────────────────────────

git_q() { git -c user.name=t -c user.email=t@t -c init.defaultBranch=main "$@" >/dev/null 2>&1; }
git_q init --bare "$TMP/origin.git"
git_q clone "$TMP/origin.git" "$TMP/work"
cd "$TMP/work" || exit 1
printf 'version: 0.1.0+1\n' >pubspec.yaml
cp "$TMP/CHANGELOG.md" CHANGELOG.md
git_q add -A && git_q commit -m one && git_q push origin HEAD:main
git_q tag -a v0.1.0 -m v0.1.0
git_q tag -a v0.0.9 -m wrong
REMOTE=origin

resolve() { ( TAG="$1"; resolve_existing_tag <<<"" >/dev/null 2>&1 && echo "$RELEASE_SHA $TAG_ON_REMOTE" ); }
HEAD_SHA="$(git rev-parse HEAD)"
expect "existing tag, local only" "$HEAD_SHA 0" "$(resolve v0.1.0)"
expect "existing tag, version mismatch refused" "" "$(resolve v0.0.9)"
git_q push origin refs/tags/v0.1.0
expect "existing tag, on origin" "$HEAD_SHA 1" "$(resolve v0.1.0)"
# Someone moved the tag on origin: a refusal, never a pick.
git_q commit --allow-empty -m two
git_q tag -f -a v0.1.0 -m moved
expect "local and origin tag disagree: refused" "" "$(resolve v0.1.0)"

# ── preparing the release commit against the throwaway origin ────────────────

git_q reset --hard origin/main
cp "$TMP/unrel.md" CHANGELOG.md
printf 'name: x\nversion: 0.1.0+1\n' >pubspec.yaml
git_q add -A && git_q commit -m notes && git_q push origin HEAD:main
git_q fetch origin main --tags
RELEASE_SHA="$(git rev-parse origin/main)"
PROJECT_DIR="$TMP/work"
LB_RELEASE_PREP_WORKTREE="$TMP/prep"
TODAY="$(date +%F)"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
# The PR is the one outward step with no throwaway stand-in: record the call.
# shellcheck disable=SC2329  # called by the sourced lib, not here
# CI answers with GH_CI_CONCLUSION (green unless a case says otherwise).
gh() {
  printf '%s\n' "$*" >>"$TMP/gh.log"
  case "$1 $2" in
    "pr create") echo https://example.invalid/pr/1 ;;
    "run list") printf '7\tcompleted\thttps://ci.example/7\t%s\n' "${GH_CI_CONCLUSION:-success}" ;;
    "run view") printf '%s\n' "${GH_CI_BAD_JOBS:-}" ;;
  esac
}

# ios-build is continue-on-error: its failure leaves the run a "success".
expect "CI gate: a green run with every job green passes" 0 \
  "$( (ci_wait_green abc >/dev/null 2>&1); echo $?)"
expect "CI gate: a green run with a failed iOS job stops" 1 \
  "$( (GH_CI_BAD_JOBS="iOS build: failure" ci_wait_green abc >/dev/null 2>&1); echo $?)"

# git's v:refname sort ranks v0.1.0-rc1 above v0.1.0; latest_tag_version must not.
git_q tag v0.1.0-rc1 "$RELEASE_SHA"
expect "latest_tag_version: a release outranks its rc" "0.1.0" "$(latest_tag_version)"
expect "check_new_version: an rc below the release tag" 1 \
  "$( (check_new_version 0.1.0-rc2 >/dev/null 2>&1); echo $?)"
git_q tag -d v0.1.0-rc1
expect "check_new_version: not above the latest tag" 1 \
  "$( (check_new_version 0.0.5 >/dev/null 2>&1); echo $?)"
expect "check_new_version: an existing tag" 1 "$( (check_new_version 0.1.0 >/dev/null 2>&1); echo $?)"
VERSION=0.1.0
expect "suggest_version: next patch once tagged" "0.1.1" "$(suggest_version)"
VERSION=0.2.0
expect "suggest_version: an untagged bump already on main" "0.2.0" "$(suggest_version)"

# Answers: commit y, push and PR y. A subshell, since die exits.
( prepare_release_commit 0.2.0 && open_release_pr 0.2.0 ) <<<$'y\ny' >/dev/null 2>&1
expect "prep: branch pushed to origin" 1 \
  "$(git ls-remote --heads origin refs/heads/release/v0.2.0 | wc -l | tr -d ' ')"
expect "prep: pubspec bumped" "0.2.0" "$(git show release/v0.2.0:pubspec.yaml | pubspec_version)"
expect "prep: CHANGELOG dated today" "## [0.2.0] - $TODAY" \
  "$(git show release/v0.2.0:CHANGELOG.md | changelog_heading 0.2.0)"
expect "prep: one commit on top of main" "$RELEASE_SHA" "$(git rev-parse release/v0.2.0~1)"
expect "prep: only the two files change" $'CHANGELOG.md\npubspec.yaml' \
  "$(git diff --name-only "$RELEASE_SHA" release/v0.2.0)"
[[ ! -e "$TMP/prep" ]] && pass "prep: worktree removed after push" ||
  fail "prep: worktree removed after push"
grep -q -- '--head release/v0.2.0' "$TMP/gh.log" 2>/dev/null && pass "prep: PR opened for the branch" ||
  fail "prep: PR opened for the branch"
expect "prep: the user's checkout is untouched" "" "$(git status --porcelain)"
expect "prep again: branch already on origin is status 1" 1 \
  "$( (prepare_release_commit 0.2.0 </dev/null >/dev/null 2>&1); echo $?)"

# Declining the commit leaves nothing behind.
( prepare_release_commit 0.3.0 ) <<<'n' >/dev/null 2>&1
git rev-parse -q --verify refs/heads/release/v0.3.0 >/dev/null &&
  fail "prep declined: branch discarded" || pass "prep declined: branch discarded"
[[ ! -e "$TMP/prep" ]] && pass "prep declined: worktree discarded" ||
  fail "prep declined: worktree discarded"

# Declining both the push to main and the PR leaves the commit in its
# worktree; preparing again (the next prompt's default) takes it up.
( prepare_release_commit 0.3.0 && open_release_pr 0.3.0 ) <<<$'y\nn' >/dev/null 2>&1
PREP_030="$(git rev-parse -q --verify refs/heads/release/v0.3.0)"
expect "prep again after declining the PR: reuses the commit" "0 $PREP_030" \
  "$( (prepare_release_commit 0.3.0 </dev/null >/dev/null 2>&1); echo $?) $(git rev-parse -q --verify refs/heads/release/v0.3.0)"
git worktree remove --force "$TMP/prep" 2>/dev/null
git_q branch -D release/v0.3.0

# main's version already tagged on an earlier commit (v0.1.0 is on "one",
# main is "notes"): no "Not ready" error and no version prompt; it commits the
# next patch, 0.1.1, straight onto main and carries on with it. Answers:
# commit y, push to main y, release v0.1.1 y.
# (The moved-tag case above left a local v0.1.0 that --tags would refuse.)
git_q tag -d v0.1.0
git_q fetch origin --tags
NOTES_SHA="$(git rev-parse origin/main)"
# A red CI on main stops before the bump is prepared, let alone pushed: main
# must not gain a dated [0.1.1] section for a release that cannot be cut.
: >"$TMP/gh.log"
( GH_CI_CONCLUSION=failure WANT_VERSION=""; resolve_new_tag && echo "RESOLVED=$TAG" ) \
  <<<$'y\ny\ny' >"$TMP/red.out" 2>"$TMP/red.err"
git_q fetch origin main
expect "red CI: stops before the release commit" "" "$(grep '^RESOLVED=' "$TMP/red.out")"
expect "red CI: origin/main untouched" "$NOTES_SHA" "$(git rev-parse origin/main)"
expect "red CI: no prep branch or worktree" "0 no" \
  "$(git branch --list 'release/v0.1.1' | wc -l | tr -d ' ') $([[ -e "$TMP/prep" ]] && echo yes || echo no)"
grep -q "run list.*--commit $NOTES_SHA" "$TMP/gh.log" && pass "red CI: asked about main's tip" ||
  fail "red CI: asked about main's tip"
: >"$TMP/gh.log"
( WANT_VERSION=""; resolve_new_tag && echo "RESOLVED=$TAG" ) <<<$'y\ny\ny' >"$TMP/auto.out" 2>"$TMP/auto.err"
git_q fetch origin main
expect "already tagged: carries on to release v0.1.1" "RESOLVED=v0.1.1" "$(grep '^RESOLVED=' "$TMP/auto.out")"
expect "already tagged: origin/main bumped to the next patch" "0.1.1" \
  "$(git show origin/main:pubspec.yaml | pubspec_version)"
expect "already tagged: one commit on top of the old main" "$NOTES_SHA" "$(git rev-parse origin/main~1)"
expect "already tagged: CHANGELOG dated on main" "## [0.1.1] - $TODAY" \
  "$(git show origin/main:CHANGELOG.md | changelog_heading 0.1.1)"
grep -q 'Not ready\|Prepare the release commit now' "$TMP/auto.err" &&
  fail "already tagged: no error, no extra question" || pass "already tagged: no error, no extra question"
expect "already tagged: no PR, no release branch left" "0 0" \
  "$(grep -c 'pr create' "$TMP/gh.log") $(git ls-remote --heads origin refs/heads/release/v0.1.1 | wc -l | tr -d ' ')"
expect "already tagged: the user's checkout is untouched" "" "$(git status --porcelain)"

# The CI gate skips release commits back to the one CI covers.
bump_only_commit origin/main && pass "bump_only_commit: the release commit" ||
  fail "bump_only_commit: the release commit"
bump_only_commit "$NOTES_SHA" && fail "bump_only_commit: a commit with code changes" ||
  pass "bump_only_commit: a commit with code changes"
git_q checkout -q -b other origin/main
printf 'name: y\nversion: 0.1.2+1\n' >pubspec.yaml
git_q commit -qam "pubspec edit beside the version"
bump_only_commit HEAD && fail "bump_only_commit: another pubspec line" ||
  pass "bump_only_commit: another pubspec line"
git_q checkout -q -

# ── store release notes ──────────────────────────────────────────────────────

# shellcheck disable=SC2016  # backticks are Markdown here
notes_in='### Added
- **Bold** thing with `code` ([#118](https://github.com/x/y/pull/118))
  * nested item (#12, #13)
- [a link](https://example.com) and __under__


- after a gap

[Unreleased]: https://example.com/compare'
notes_want='Added
• Bold thing with code
  • nested item
• a link and under

• after a gap'
expect "store_notes_text: Markdown to plain text" "$notes_want" \
  "$(store_notes_text <<<"$notes_in" | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}')"
expect "char_count: characters, not bytes" 3 "$(printf '•é!\n' | char_count)"

notes_say_untried <<<$'• A sign shows seven colours. Not\n  yet tried on real hardware.' &&
  pass "notes_say_untried: across a wrapped line" || fail "notes_say_untried: across a wrapped line"
notes_say_untried <<<"• Most have not been tried on real hardware." &&
  pass "notes_say_untried: 'not been tried'" || fail "notes_say_untried: 'not been tried'"
notes_say_untried <<<"• Untested on the Pro model." &&
  pass "notes_say_untried: 'untested'" || fail "notes_say_untried: 'untested'"
notes_say_untried <<<"• A preview of the label; tried and true fixes." &&
  fail "notes_say_untried: ordinary feature text" || pass "notes_say_untried: ordinary feature text"

# store_notes itself, on notes that are already there: no git, no CHANGELOG.
notes_home="$TMP/notes"
mkdir -p "$notes_home"
printf '• New panels. Not yet tried on real hardware.\n' >"$notes_home/notes-play.txt"
printf '• New panels.\n' >"$notes_home/notes-appstore.txt"
notes_run() { # notes_run STORE STDIN — store_notes' messages, then STORE_NOTES
  (RELEASE_HOME="$notes_home" VERSION=1.0.0 EDITOR="" VISUAL=""
   store_notes "$1" 500 <<<"$2" 2>&1 && echo "NOTES=$STORE_NOTES")
}
got="$(notes_run play "")"
[[ "$got" == *"untried or untested"*"Press Enter"*"NOTES=$notes_home/notes-play.txt" ]] &&
  pass "store_notes: untried wording warns and waits" ||
  fail "store_notes: untried wording warns and waits: $got"
expect "store_notes: untried wording is pointed out once, not in a loop" 1 \
  "$(grep -c "untried or untested" <<<"$got")"
got="$(notes_run play "q")"
[[ "$got" == *"untried or untested"* && "$got" != *"NOTES="* ]] &&
  pass "store_notes: q at the warning stops the run" ||
  fail "store_notes: q at the warning stops the run: $got"
got="$(notes_run appstore "")"
[[ "$got" != *"untried"* && "$got" != *"Press Enter"* && "$got" == *"NOTES="* ]] &&
  pass "store_notes: clean notes are not held up" ||
  fail "store_notes: clean notes are not held up: $got"

# ── the shared record ────────────────────────────────────────────────────────

printf '# header\nVERSION=1.0.0\nCI_DONE_SHA=aaa\nANDROID_ARTIFACT=/a.aab\n' >"$TMP/local.txt"
printf 'CI_DONE_SHA=other\nIOS_BUILD_NUMBER=7\nIOS_ARTIFACT=/mac/x.ipa\nIOS_BUILD_LOG=/mac/l\nDEVICE_TEST_ARGS_IOS=-d UDID\n' >"$TMP/other.txt"
record_merge "$TMP/local.txt" "$TMP/other.txt"
expect "record_merge: a key here keeps its value" aaa "$(record_get "$TMP/local.txt" CI_DONE_SHA)"
expect "record_merge: the other machine's key is added" 7 "$(record_get "$TMP/local.txt" IOS_BUILD_NUMBER)"
expect "record_merge: the other machine's paths are not" "" \
  "$(record_get "$TMP/local.txt" IOS_ARTIFACT)$(record_get "$TMP/local.txt" IOS_BUILD_LOG)"
expect "record_merge: the other machine's phone ids are not" "" \
  "$(record_get "$TMP/local.txt" DEVICE_TEST_ARGS_IOS)"
# The Mac imported Android's build 100; Android then rebuilt as 101. The Mac
# must take 101, not push its stale 100 back, and keeps its own iOS keys.
printf 'ANDROID_VERSION_CODE=100\nIOS_BUILD_NUMBER=7\nCI_DONE_SHA=aaa\n' >"$TMP/mac.txt"
printf 'ANDROID_VERSION_CODE=101\nIOS_BUILD_NUMBER=6\nCI_DONE_SHA=bbb\n' >"$TMP/shared.txt"
( PLATFORM_KEY=IOS; record_merge "$TMP/mac.txt" "$TMP/shared.txt" )
expect "record_merge: the other platform's newer value replaces a stale copy" \
  "101/7/aaa" \
  "$(record_get "$TMP/mac.txt" ANDROID_VERSION_CODE)/$(record_get "$TMP/mac.txt" IOS_BUILD_NUMBER)/$(record_get "$TMP/mac.txt" CI_DONE_SHA)"
expect "record_key_owner: platform keys and shared ones" "ANDROID/IOS/IOS/" \
  "$(record_key_owner UPLOAD_ANDROID_BUILD)/$(record_key_owner ASC_KEY_ID)/$(record_key_owner APP_STORE_VERSION_ID)/$(record_key_owner GITHUB_RELEASE_URL)"

# A stand-in gh with file-backed releases, for the shared record and for the
# rehearsal below: CI is always green for any commit asked about. The gh
# function above (the prep cases' recorder) would shadow it.
unset -f gh
mkdir -p "$TMP/bin" "$TMP/ghstate"
cat >"$TMP/bin/gh" <<'GH'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$GH_STATE/calls.log"
args=("$@")
opt() { local i; for ((i = 0; i < ${#args[@]}; i++)); do [[ "${args[i]}" == "$1" ]] && { printf '%s' "${args[i+1]}"; return 0; }; done; return 1; }
case "$1 $2" in
  "auth status") exit 0 ;;
  "run list") printf '101\tcompleted\thttps://ci.example/101\tsuccess\n' ;;
  "run view") echo ;;   # no job that failed
  "release view")
    [[ -d "$GH_STATE/rel/$3" ]] || exit 1
    if opt --json >/dev/null; then echo "https://gh.example/releases/$3"; fi ;;
  "release create")
    [[ ! -d "$GH_STATE/rel/$3" ]] || exit 1
    mkdir -p "$GH_STATE/rel/$3"
    for a in "${args[@]:3}"; do [[ -f "$a" ]] && cp "$a" "$GH_STATE/rel/$3/"; done
    for a in "${args[@]}"; do [[ "$a" == --draft ]] && touch "$GH_STATE/rel/$3/.draft"; done
    exit 0 ;;
  "release upload")
    [[ -d "$GH_STATE/rel/$3" ]] || exit 1
    for a in "${args[@]:3}"; do [[ -f "$a" ]] && cp "$a" "$GH_STATE/rel/$3/"; done
    exit 0 ;;
  "release download")
    f="$GH_STATE/rel/$3/$(opt -p)"
    [[ -f "$f" ]] || exit 1
    cp "$f" "$(opt -D)/" ;;
  *) echo "stub gh: unexpected: $*" >&2; exit 1 ;;
esac
GH
printf '#!/usr/bin/env bash\nexit 0\n' >"$TMP/bin/flutter"
chmod +x "$TMP/bin/gh" "$TMP/bin/flutter"
export GH_STATE="$TMP/ghstate"

(
  # shellcheck disable=SC2030  # PATH and the rest are this subshell's own
  PATH="$TMP/bin:$PATH" LB_RELEASE_SHARED_RECORD=1 VERSION=9.9.9 RELEASE_SHA=sha1
  RECORD="$TMP/shared-a.txt"
  printf 'VERSION=9.9.9\nRELEASE_SHA=sha1\nANDROID_ARTIFACT=/x\nDEVICE_TEST_ARGS_ANDROID=-d SERIAL\nCI_DONE_SHA=sha1\n' >"$RECORD"
  record_push
  expect "record_push: creates a draft release" yes \
    "$([[ -f "$GH_STATE/rel/release-record-9.9.9/.draft" ]] && echo yes)"
  expect "record_push: machine paths stay here" "" \
    "$(record_get "$GH_STATE/rel/release-record-9.9.9/release-record.txt" ANDROID_ARTIFACT)"
  expect "record_push: phone ids in the device-test args stay here" "" \
    "$(record_get "$GH_STATE/rel/release-record-9.9.9/release-record.txt" DEVICE_TEST_ARGS_ANDROID)"
  expect "record_push: shared keys still go" sha1 \
    "$(record_get "$GH_STATE/rel/release-record-9.9.9/release-record.txt" CI_DONE_SHA)"
  RECORD="$TMP/shared-b.txt"
  printf 'VERSION=9.9.9\nRELEASE_SHA=sha1\nIOS_BUILD_NUMBER=5\n' >"$RECORD"
  record_pull
  expect "record_pull: the other machine's keys arrive" sha1 "$(recorded CI_DONE_SHA)"
  record_push
  expect "record_push: both machines' keys end up shared" "sha1/5" \
    "$(record_get "$GH_STATE/rel/release-record-9.9.9/release-record.txt" CI_DONE_SHA)/$(record_get "$GH_STATE/rel/release-record-9.9.9/release-record.txt" IOS_BUILD_NUMBER)"
  RELEASE_SHA=sha2
  expect "record_pull: a shared record for another commit stops the run" 1 \
    "$( (record_pull >/dev/null 2>&1); echo $?)"
  record_push 2>/dev/null
  expect "record_push: never overwrites another commit's record" sha1 \
    "$(record_get "$GH_STATE/rel/release-record-9.9.9/release-record.txt" RELEASE_SHA)"
)

# ── rehearsal: release_main end to end ───────────────────────────────────────
#
# A whole guided release, in its own bash, against a throwaway repository and
# origin, with the platform hooks stubbed and gh/flutter stood in for. It is
# here because the release runs a few times a year, and its last bugs (a
# spurious "unexpected failure" from a subshell; prompts answered for the
# wrong step) only showed mid-release.

R="$TMP/rehearsal"
mkdir -p "$R/out"
git_q init --bare "$R/origin.git"
git_q clone "$R/origin.git" "$R/repo"
mkdir -p "$R/repo/scripts"
cp "$ROOT/scripts/release-lib.sh" "$R/repo/scripts/"
cat >"$R/repo/scripts/release-fake.sh" <<'FAKE'
#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/release-lib.sh"
PLATFORM=android PLATFORM_KEY=ANDROID PLATFORM_NAME=Android
BUILD_NUMBER_KEY=ANDROID_VERSION_CODE ARTIFACT_SHA_KEY=AAB_SHA256 ARTIFACT_EXT=aab
platform_preflight() { :; }
platform_gates() { :; }
platform_device_tests() { echo "DEVICE TESTS RAN" >&2; }
platform_build() { ARTIFACT="$REHEARSAL_OUT/app.aab"; printf 'aab\n' >"$ARTIFACT"; BUILD_NUMBER=42; }
platform_verify() { :; }
platform_upload() { echo "UPLOADED" >&2; }
platform_closed_test() { :; }
platform_publish() { :; }
release_main "$@"
FAKE
chmod +x "$R/repo/scripts/release-fake.sh"
(
  cd "$R/repo" || exit 1
  printf 'name: x\nversion: 1.0.0+1\n' >pubspec.yaml
  printf '# Changelog\n\n## [Unreleased]\n\n## [1.0.0] - 2026-11-01\n\n- First.\n' >CHANGELOG.md
  git_q add -A && git_q commit -m "one" && git_q push origin HEAD:main
  git_q tag -a v1.0.0 -m "Liberated Bread 1.0.0"
)
rehearse() { # rehearse HOME ANSWERS ARGS... — stderr+stdout of one run
  local home="$1" answers="$2"
  shift 2
  # shellcheck disable=SC2031
  # FLUTTER_HOME: release-lib.sh puts its bin/ first on PATH, which would
  # put the real SDK ahead of the stub.
  (cd "$R/repo" && PATH="$TMP/bin:$PATH" LB_RELEASE_TEST_STDIN=1 LB_RELEASE_SHARED_RECORD=1 \
    LB_RELEASE_HOME="$home" LB_RELEASE_WORKTREE="$R/wt" REHEARSAL_OUT="$R/out" \
    FLUTTER_HOME="$R/no-flutter-sdk" \
    VISUAL="" EDITOR="" ./scripts/release-fake.sh "$@" <<<"$answers" 2>&1)
}
# Answers, in order: the two one-time gates; host suites again? (No); push
# the tag; the six validation items; publish the GitHub Release; the public
# smoke test, its date, the archive; remove the worktree (No: the re-run
# below reuses it).
first="$(rehearse "$R/rec" $'y\ny\n\n\ny\ny\ny\ny\ny\ny\n\n\n\n\nn' --from-tag v1.0.0 --skip-device-tests --local-build)"
rc=$?
# REHEARSAL_DEBUG=1 shows the run itself, prompts and all.
[[ -z "${REHEARSAL_DEBUG:-}" ]] || printf '%s\n' "$first" >&2
expect "rehearsal: a full run exits 0" 0 "$rc"
[[ "$first" != *"unexpected failure"* ]] && pass "rehearsal: no 'unexpected failure' on the happy path" ||
  fail "rehearsal: no 'unexpected failure' on the happy path: $(grep -m3 'unexpected failure' <<<"$first")"
[[ "$first" != *"DEVICE TESTS RAN"* ]] && pass "rehearsal: --skip-device-tests ran no phone suite" ||
  fail "rehearsal: --skip-device-tests ran no phone suite"
expect "rehearsal: the tag reached origin" 1 \
  "$(git -C "$R/repo" ls-remote --tags origin refs/tags/v1.0.0 | wc -l | tr -d ' ')"
expect "rehearsal: published, host suites and preflight noted as skipped" \
  "$(git -C "$R/repo" rev-parse 'v1.0.0^{commit}')/yes/yes" \
  "$(record_get "$R/rec/release-record.txt" PUBLISHED_ANDROID_DONE_SHA)/$([[ -n "$(record_get "$R/rec/release-record.txt" HOST_TESTS_SKIPPED_SHA)" ]] && echo yes)/$([[ -n "$(record_get "$R/rec/release-record.txt" PREFLIGHT_ANDROID_SKIPPED_SHA)" ]] && echo yes)"
expect "rehearsal: GitHub Release recorded" "https://gh.example/releases/v1.0.0" \
  "$(record_get "$R/rec/release-record.txt" GITHUB_RELEASE_URL)"
expect "rehearsal: the shared record has the run, without local paths" "42/" \
  "$(record_get "$GH_STATE/rel/release-record-1.0.0/release-record.txt" ANDROID_VERSION_CODE)/$(record_get "$GH_STATE/rel/release-record-1.0.0/release-record.txt" ANDROID_ARTIFACT)"

# The same commit again: one answer skips everything already done.
second="$(rehearse "$R/rec" $'y\n\n\n\n\n\ny' --from-tag v1.0.0 --skip-device-tests --local-build)"
rc=$?
expect "rehearsal re-run: exits 0" 0 "$rc"
[[ "$second" == *"Skip all of that?"* && "$second" != *"in an earlier run. Skip it?"* ]] &&
  pass "rehearsal re-run: one question, not one per step" ||
  fail "rehearsal re-run: one question, not one per step"
[[ "$second" != *UPLOADED* ]] && pass "rehearsal re-run: the upload is not repeated" ||
  fail "rehearsal re-run: the upload is not repeated"
[[ "$second" != *"unexpected failure"* ]] && pass "rehearsal re-run: no 'unexpected failure'" ||
  fail "rehearsal re-run: no 'unexpected failure'"

# --status on "the other machine": no local record, only the shared one.
third="$(rehearse "$R/rec-mac" "" --status 1.0.0)"
[[ "$third" == *"Published"*"done"* && "$third" == *"iOS"* ]] &&
  pass "--status: reads the shared record on a machine without one" ||
  fail "--status: reads the shared record on a machine without one: $third"

# Its own ending rather than selftest_finish: some checks above are made in
# subshells, which the shared count does not see, so "all N" would be wrong.
if [[ "$status" == 0 ]]; then echo "release-lib selftest: all passed"; fi
exit "$status"
