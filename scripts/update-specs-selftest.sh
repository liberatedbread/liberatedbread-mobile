#!/usr/bin/env bash
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
#
# Drives scripts/update-specs.sh against a throwaway upstream and a throwaway
# app repo. What it pins is the refusal: an upstream commit whose spec index has
# not been rebuilt is turned away BEFORE anything is merged. Refreshing inside
# that window used to leave a broken refresh in history and need a second one.
#
# No network, and no pyyaml or jsonschema: the stand-in upstream carries its own
# tiny generator and validator.
#
# Usage:
#   ./scripts/update-specs-selftest.sh

set -uo pipefail
cd "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd)" || exit 1
SCRIPTS="$PWD/scripts"

# Apple's git ships without git-subtree, and update-specs.sh says so itself. A
# skip is right on such a Mac and wrong in CI, where it would be a silent pass.
if [ ! -x "$(git --exec-path)/git-subtree" ] && ! command -v git-subtree >/dev/null 2>&1; then
  echo "update-specs selftest: SKIPPED, git-subtree is not installed" >&2
  [ -z "${CI:-}" ] || exit 1
  exit 0
fi

status=0
checks=0
pass() { checks=$((checks + 1)); printf '  ok    %s\n' "$1"; }
fail() { checks=$((checks + 1)); printf '  FAIL  %s\n' "$1" >&2; status=1; }
check_eq() { # label expected actual
  if [[ "$2" == "$3" ]]; then pass "$1"; else fail "$1: expected '$2', got '$3'"; fi
}
check_says() { # label needle
  if grep -qF -- "$2" <<<"$out"; then pass "$1"; else fail "$1: '$2' is not in: $out"; fi
}

# Resolved, because macOS hands out a symlinked temp directory.
WORK="$(cd "$(mktemp -d)" && pwd -P)" || exit 1
# shellcheck disable=SC2317,SC2329  # reached through the EXIT trap below, which shellcheck cannot see
cleanup() { rm -rf "$WORK"; }
trap cleanup EXIT

# None of the developer's own git settings: a signing key or a commit template
# would fail or stall every commit below.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=selftest GIT_AUTHOR_EMAIL=selftest@example.invalid
export GIT_COMMITTER_NAME=selftest GIT_COMMITTER_EMAIL=selftest@example.invalid
unset PYTHON PROJECT_DIR

# A python3 whose answer to "can you import yaml and jsonschema?" is ours.
# LB_STUB_DEPS=0 is the machine without them.
real_python="$(command -v python3)" || { echo "python3 is required" >&2; exit 1; }
mkdir -p "$WORK/bin"
cat > "$WORK/bin/python3" <<STUB
#!/usr/bin/env bash
if [ "\${1:-}" = "-c" ]; then [ "\${LB_STUB_DEPS:-1}" = "1" ]; exit; fi
exec "$real_python" "\$@"
STUB
chmod +x "$WORK/bin/python3"
cp "$WORK/bin/python3" "$WORK/bin/python"
export PATH="$WORK/bin:$PATH"

UPSTREAM="$WORK/upstream"
APP="$WORK/app"
DEVICES="$UPSTREAM/device-specs/devices"
PREFIX=vendor/protocol-specs

up() { git -C "$UPSTREAM" "$@"; }
app() { git -C "$APP" "$@"; }
spec() { # file name service-type
  printf 'device:\n  name: "%s"\n  mdns_service_type: "%s"\n' "$2" "$3" > "$DEVICES/$1.yaml"
}
publish_specs() { up add -A && up commit -qm "$1"; }
publish_index() {
  "$real_python" "$UPSTREAM/scripts/generate_index.py" >/dev/null &&
    publish_specs "chore: rebuild device-specs/index.json"
}

# --- the stand-in upstream -------------------------------------------------
git init -q -b main "$UPSTREAM"
mkdir -p "$DEVICES" "$UPSTREAM/device-specs/examples" "$UPSTREAM/scripts"
cat > "$UPSTREAM/scripts/generate_index.py" <<'PY'
import json, pathlib, re
root = pathlib.Path(__file__).resolve().parent.parent
entries = []
for path in sorted((root / "device-specs").rglob("*.yaml")):
    name = re.search(r'name: "(.*)"', path.read_text()).group(1)
    if name == "BROKEN":
        raise SystemExit(f"SKIP (invalid) {path.name}")
    entries.append({"name": name, "path": path.relative_to(root).as_posix()})
(root / "device-specs/index.json").write_text(json.dumps(entries, indent=2) + "\n")
PY
echo 'print("all specs passed.")' > "$UPSTREAM/scripts/validate_specs.py"
spec lamp "Lamp" "_lamp._tcp.local"
cp "$DEVICES/lamp.yaml" "$UPSTREAM/device-specs/examples/example-bulb.yaml"
publish_index

# --- the stand-in app ------------------------------------------------------
git init -q -b main "$APP"
mkdir -p "$APP/scripts" "$APP/ios/Runner"
cp "$SCRIPTS"/update-specs.sh "$SCRIPTS"/regen-spec-index.sh \
   "$SCRIPTS"/regen-bonjour-services.sh "$APP/scripts/"
cat > "$APP/pubspec.yaml" <<YAML
flutter:
  assets:
    - $PREFIX/device-specs/index.json
    - $PREFIX/device-specs/devices/
YAML
printf '<dict>\n\t<key>NSBonjourServices</key>\n\t<array>\n\t</array>\n</dict>\n' \
  > "$APP/ios/Runner/Info.plist"
echo "index-temp.json" > "$APP/.gitignore"
app add -A && app commit -qm "app"
app subtree add -q --prefix="$PREFIX" "file://$UPSTREAM" main --squash >/dev/null 2>&1 ||
  { echo "could not set up the stand-in app repo" >&2; exit 1; }

# A file:// URL is a remote to the script; a bare path is a local checkout.
# `before` is where the app repo stood, for the checks that nothing moved.
refresh() {
  before="$(app rev-parse HEAD)"
  out="$("$APP/scripts/update-specs.sh" "$@" 2>&1)"; rc=$?
}
from_remote() { refresh --from "file://$UPSTREAM" "$@"; }
split() { app log -1 --format='%(trailers:key=git-subtree-split,valueonly)' HEAD^2 2>/dev/null | head -n1; }
check_refused() { # label
  check_eq "$1: exits 1" "1" "$rc"
  check_eq "$1: no commit was made" "$before" "$(app rev-parse HEAD)"
  check_eq "$1: the tree is clean" "" "$(app status --porcelain)"
  check_says "$1: says nothing was merged" "Nothing was merged"
}

echo "a refresh with nothing new"
from_remote
check_eq "exits 0" "0" "$rc"
check_says "says so" "already at that ref"
check_eq "commits the iOS Bonjour list it brought up to date" \
  "Follow the refreshed specs in the iOS Bonjour list" "$(app log -1 --format=%s)"
if grep -q '_lamp._tcp' "$APP/ios/Runner/Info.plist"; then pass "...with the spec's service in it"; else fail "...but the service is missing"; fi

echo "a spec merged upstream, index not rebuilt yet"
spec kettle "Kettle" "_kettle._tcp.local"; publish_specs "Add a kettle"
from_remote
check_refused "new spec"
check_says "names the spec" "device-specs/devices/kettle.yaml"
check_says "says to wait for upstream" "Run this again once that commit is there"
LB_STUB_DEPS=0 from_remote
check_refused "new spec, no pyyaml"
from_remote --no-rebuild-index
check_refused "new spec, --no-rebuild-index"

echo "the index arrives"
publish_index
from_remote
check_eq "exits 0" "0" "$rc"
check_eq "vendors the commit that was checked" "$(up rev-parse HEAD)" \
  "$(app log --format='%(trailers:key=git-subtree-split,valueonly)' | grep -m1 .)"
check_eq "leaves the tree clean" "" "$(app status --porcelain)"

echo "a spec edited upstream, index not rebuilt yet"
spec kettle "Kettle Pro" "_kettle._tcp.local"; publish_specs "Rename the kettle"
from_remote
check_refused "edited spec"
check_says "says entries are out of date" "predate edits"

echo "--rebuild-index takes it anyway"
from_remote --rebuild-index
check_eq "exits 0" "0" "$rc"
check_eq "vendors upstream's commit" "$(up rev-parse HEAD)" "$(split)"
check_eq "leaves only the rebuilt index uncommitted" \
  " M $PREFIX/device-specs/index.json" "$(app status --porcelain)"

echo "a refusal with a locally rebuilt index in the tree"
spec fan "Fan" "_fan._tcp.local"; publish_specs "Add a fan"
from_remote
check_eq "exits 1" "1" "$rc"
check_eq "no commit was made" "$before" "$(app rev-parse HEAD)"
check_eq "the rebuilt index is still there" \
  " M $PREFIX/device-specs/index.json" "$(app status --porcelain)"

echo "the next good refresh discards it"
publish_index
from_remote
check_eq "exits 0" "0" "$rc"
check_eq "leaves the tree clean" "" "$(app status --porcelain)"

echo "specs upstream's own generator rejects"
spec fan "BROKEN" "_fan._tcp.local"; publish_specs "Break the fan"
from_remote
check_refused "broken spec"
check_says "passes on what the generator said" "SKIP (invalid) fan.yaml"
spec fan "Fan" "_fan._tcp.local"; publish_specs "Mend the fan"

echo "a ref that does not exist"
from_remote no-such-branch
check_eq "exits 1" "1" "$rc"
check_eq "no commit was made" "$before" "$(app rev-parse HEAD)"
check_says "says which ref" "could not fetch 'no-such-branch'"

echo "a stale branch, where no rebuilt index is coming"
up checkout -q -b spec-branch
spec toaster "Toaster" "_toaster._tcp.local"; publish_specs "Add a toaster"
from_remote spec-branch
check_refused "stale branch"
check_says "does not say to wait" "Upstream only rebuilds it on main"

echo "the same branch from a local checkout, for iterating on a spec"
refresh spec-branch --from "$UPSTREAM"
check_eq "exits 0" "0" "$rc"
if grep -q toaster "$APP/$PREFIX/device-specs/index.json"; then pass "...with an index built here"; else fail "...but the index does not name the new spec"; fi

echo
if [ "$status" -eq 0 ]; then
  echo "update-specs selftest: $checks checks passed"
else
  echo "update-specs selftest: FAILED" >&2
fi
exit "$status"
