#!/usr/bin/env bash
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
#
# Shared by scripts/run-ios-device.sh and scripts/run-ios-device-tests.sh:
# find a paired PHYSICAL iPhone through `flutter devices --machine`. Sourced,
# not executed — it defines two functions and nothing else.
#
#   pick_ios_device [udid-or-name]   prints the UDID of the matching iPhone,
#                                    or of the first one (USB before wireless)
#                                    when no filter is given. Exit 2 when no
#                                    physical iPhone is paired, with the
#                                    reasons on stderr; exit 3 when a phone IS
#                                    paired but none matches the filter. The
#                                    two are different answers: --if-present
#                                    means "skip if there is no phone", not
#                                    "skip if the phone you named is absent",
#                                    and reporting the second as the first
#                                    told an unattended run that a suite it
#                                    never ran had passed.
#   list_ios_devices                 prints the paired iPhones, one per line.
#   provisioned_ios_udids            prints the UDIDs this Mac's installed
#                                    development profiles for the project's
#                                    team name, one per line (expired profiles
#                                    skipped). With no filter
#                                    pick_ios_device prefers those: a paired
#                                    phone the developer account has never
#                                    registered cannot be signed for, and
#                                    picking it failed both suites with
#                                    "Device isn't registered". A preference
#                                    only: with none listed the first phone
#                                    is picked as before. LB_IOS_PROVISIONED_UDIDS
#                                    (set, even empty) replaces the scan.
#
# A phone is `targetPlatform == "ios"` AND `emulator == false`. A BOOTED
# simulator also reports "ios" (only a shut-down one says "ios-simulator"),
# so the platform alone is not enough — the picker used to offer a running
# simulator as "the first paired iPhone". The Mac itself reports "darwin".
# `connectionInterface` is null in this Flutter, so USB-before-wireless is
# best-effort and the listing shows the SDK string instead.
#
# The device JSON travels in an environment variable rather than on stdin:
# stdin carries the heredoc Python program, so json.load(sys.stdin) would read
# the script itself.

provisioned_ios_udids() {
  command -v security >/dev/null 2>&1 || return 0
  local root="${PROJECT_DIR:-$(pwd)}"
  python3 - "$root/ios/Runner.xcodeproj/project.pbxproj" \
    "$HOME/Library/MobileDevice/Provisioning Profiles" \
    "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" <<'PY' 2>/dev/null || true
import datetime, glob, os, plistlib, re, subprocess, sys

try:
    with open(sys.argv[1], encoding="utf-8") as handle:
        teams = set(re.findall(r"DEVELOPMENT_TEAM = ([A-Z0-9]+);", handle.read()))
except OSError:
    teams = set()
# plistlib reads <date> as a naive UTC datetime.
now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
udids = set()
for directory in sys.argv[2:]:
    for path in glob.glob(os.path.join(directory, "*.mobileprovision")):
        try:
            raw = subprocess.run(["security", "cms", "-D", "-i", path],
                                 capture_output=True, timeout=20).stdout
            profile = plistlib.loads(raw)
        except Exception:
            continue
        if teams and not teams & set(profile.get("TeamIdentifier") or []):
            continue
        # An expired profile signs for nothing: the phones it names are not
        # provisioned any more unless a current profile names them too.
        expires = profile.get("ExpirationDate")
        if isinstance(expires, datetime.datetime) and expires <= now:
            continue
        udids.update(profile.get("ProvisionedDevices") or [])
print("\n".join(sorted(udids)))
PY
}

pick_ios_device() {
  local want="${1:-}" json provisioned
  json="$(flutter devices --machine 2>/dev/null)"
  provisioned=""
  # Only the unfiltered pick uses it, and the scan costs a second or two.
  [[ -n "$want" ]] || provisioned="${LB_IOS_PROVISIONED_UDIDS-$(provisioned_ios_udids)}"
  DEVICES_JSON="$json" PROVISIONED_UDIDS="$provisioned" python3 - "$want" <<'PY'
import json as _json, os, sys

want = sys.argv[1] if len(sys.argv) > 1 else ""
try:
    devices = _json.loads(os.environ["DEVICES_JSON"])
except Exception as e:
    sys.stderr.write(f"Failed to parse flutter devices output: {e}\n")
    sys.exit(1)

iphones = [
    d for d in devices
    if d.get("targetPlatform") == "ios" and not d.get("emulator")
]

if not iphones:
    sys.stderr.write("No physical iPhones found.\n")
    sys.stderr.write("Ensure your iPhone is:\n")
    sys.stderr.write("  - Trusted on this Mac (plugged in and 'Trust' tapped)\n")
    sys.stderr.write("  - OR paired wirelessly (Xcode -> Window -> Devices -> Connect via network)\n")
    sys.exit(2)

if want:
    matches = [d for d in iphones if d.get("id") == want or d.get("name") == want]
    if not matches:
        names = ", ".join(f"{d['name']} ({d['id']})" for d in iphones)
        sys.stderr.write(f"No iPhone matching {want!r}. Available: {names}\n")
        sys.exit(3)
    print(matches[0]["id"])
    sys.exit(0)

# No filter: a phone an installed development profile names before one that
# none does, then USB before wireless.
provisioned = set(os.environ.get("PROVISIONED_UDIDS", "").split())
iphones.sort(key=lambda d: (0 if d.get("id") in provisioned else 1,
                            0 if d.get("connectionInterface") == "usb" else 1))
skipped = [d for d in iphones[1:] if d.get("id") not in provisioned]
if provisioned and iphones[0].get("id") in provisioned and skipped:
    sys.stderr.write(
        "Picked %s: no installed development profile names %s (pass --device to override).\n"
        % (iphones[0].get("name"), ", ".join(str(d.get("name")) for d in skipped)))
print(iphones[0]["id"])
PY
}

list_ios_devices() {
  local json
  json="$(flutter devices --machine 2>/dev/null)"
  DEVICES_JSON="$json" python3 - <<'PY'
import json as _json, os, sys
try:
    devices = _json.loads(os.environ["DEVICES_JSON"])
except Exception:
    sys.exit(0)
iphones = [
    d for d in devices
    if d.get("targetPlatform") == "ios" and not d.get("emulator")
]
if not iphones:
    print("No physical iPhones found.")
else:
    print("Paired iPhones:")
    for d in iphones:
        detail = d.get("connectionInterface") or d.get("sdk") or "?"
        print(f"  {d['name']} ({d['id']})  [{detail}]")
PY
}
