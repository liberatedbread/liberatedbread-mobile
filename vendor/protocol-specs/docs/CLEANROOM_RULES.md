# Clean-room rules (legal + ethical)

## What we do NOT commit
- APK files (or split APK bundles)
- Decompiled Java/Kotlin sources, smali, resources.arsc outputs
- Vendor images, fonts, animations, strings copied from the vendor app/UI
- Vendor documentation text beyond short, fair-use quotations (prefer paraphrase)
- The vendor app's internal class, method and source-path names — even inside
  otherwise-derived prose — see
  [Paraphrase the vendor app's internals](#paraphrase-the-vendor-apps-internals)
- Identifiers belonging to the researcher's own network or unit — see
  [Scrub your own identifiers](#scrub-your-own-identifiers)

## What we MAY commit (derived facts)
- Hashes, package IDs, version codes, manifest-level permissions lists (summarized)
- BLE GATT service/characteristic UUIDs, characteristic properties
- Wire protocols: message formats, opcodes, CRCs, state machines
- Local network endpoints, ports, multicast discovery outputs (summarized)
- Test matrices and reproduction steps

## Paraphrase the vendor app's internals

Decompiling the vendor app is how much of this knowledge is found, and the
protocol facts it yields — GATT UUIDs, opcodes, message formats, endpoints —
are exactly what we are here to write down. The app's own *internal structure*
is not one of those facts. It is the vendor's expression, it identifies the
closed source rather than the device, and it teaches an implementer nothing the
protocol fact next to it does not already say.

**Scrub — do not name:**

- Class, interface and method names lifted from the decompiled app.
- Source-file and package paths (`com.vendor.app…`).
- Variable, constant and resource identifiers copied verbatim from the source.

**Replace with the role.** Describe what the code *does*, not what the vendor
called it: "the app's BLE scanner", not the scanner class's actual name; "the
write that starts a cycle", not the method's actual name. The role is the
derived fact, and it is the part an implementer can act on. Keeping a real
class name in the note adds nothing an implementer needs and drags the vendor's
protected expression into a public document.

**Citing *open-source* work by file is fine — that is attribution.** Naming a
public project and its files (`MatrixEditor/fsapi-tools`, a GitHub repo's
`README`) credits the author's own published work; that is the opposite of the
problem. The rule is about the vendor's *closed* app, where reproducing its
internal names both copies protected expression and buys the reader nothing.

## Scrub your own identifiers

Verifying against hardware means the evidence arrives full of values that
identify *your* house and *your* unit. They are not protocol facts, nobody can
reuse them, and a spec is a public document — replace them with a placeholder
before committing.

**Scrub:**

- LAN addresses a capture happened to assign — whatever your DHCP handed out
- Full BLE or Wi-Fi MACs of a specific unit
- Hostnames, mDNS instance names, SSIDs, and device names you set
- Serial numbers, Thing IDs, account emails, and anything key-shaped — user
  keys, bindkeys, tokens, pairing PINs. A key read off your own device is
  still a live credential.

**Keep — these are the fact, not your fingerprint:**

- OUI/MAC *prefixes*, which is how a scanner identifies the model at all
- Addresses fixed by the product rather than by your router: a SoftAP's
  `10.10.100.254`, a hub's factory default, a documented multicast group
- Ports, service types, and the *shape* of a reply

**Placeholders.** Prefer one already used here so the reader recognises it on
sight: `aa:bb:cc:dd:ee:ff` for a MAC, `192.168.1.50` for a LAN host,
`<serial>` / `<user-key>` for a secret. RFC 7042 reserves
`00:00:5E:00:53:00`–`00:00:5E:00:53:FF` for documentation if you want a MAC
that cannot be mistaken for real. Keep the *format* intact — the digit count
and separators are part of what an implementer needs.

An example is worth more than a redaction, so change the value and keep the
line: `ip,mac,module` with a placeholder still shows the reply's shape.

This applies to `research-notes/` and `docs/devices/` exactly as it does to
`device-specs/` — a verification note is as public as a spec.

## Glyphs are drawn, not derived

`glyphs/` holds line art of the buttons and indicators a reset or pairing step
points at. Everything above applies to it, and one thing needs saying
explicitly because the temptation is obvious: **vendor artwork is inadmissible
in any processed form.** Not a crop of a manual page, not a trace over a
product photo, not an app asset recoloured or simplified. Passing an image
through a drawing program does not change where it came from.

What IS fine, and is how these are made: read the manual, learn that the button
sits below the paddle, then draw a button below a paddle. The knowledge is a
derived fact like any other in this repository. The picture has to be yours.

`glyphs/MANIFEST.yaml` records both halves separately — `origin:
original_drawing` attests to the artwork, `drawn_from` records the factual
basis — and `scripts/validate_glyphs.py` accepts no other origin. See
[Instruction Glyphs](contributing/glyphs.md).

## Scope limitations
- Exclude safety-critical medical devices: anything whose output feeds a treatment decision
  or whose control keeps someone alive (insulin pumps, CGMs that drive one, CPAP, infusion
  equipment, implant programmers). Consumer health gadgets whose readings are a personal
  log — a fingerstick meter's history, a blood-pressure cuff, a fingertip oximeter — are in
  scope as read paths, and every `category: health` spec carries a `device.safety_advisory`
  stating that a reading which arrived through it is not a basis for a dose or a diagnosis
  (`scripts/test_device_specs.py` enforces the block). Everything in this repository warrants
  caution, and nothing in it is fit for a safety-critical decision; the advisory is where a
  client will show that sentence.
- Exclude tobacco/vape devices except PAX (explicitly allowed by project policy).
- Prefer local-first control; if a device is cloud-only, document that and deprioritize.

## Purpose: repair
This work exists to support repair cafés, owner maintenance and independent servicing. The
deliverable is not a museum piece — it is enough documented protocol for someone to fix a
device they or their neighbour owns. Maintenance functions that write to a device (service
interval resets, sensor ID programming, clearing recorded faults) are in scope and are the
point.

Functions that can brick a unit or leave a vehicle unusable — coding, flashing,
immobiliser and key operations, adaptation writes — are **documented and flagged
`advanced`**. Reviving neglected hardware needs them: a salvaged module has to be coded to
the machine it went into, and a half-written flash has to be finished. Flagging them means
a consumer warns and confirms; it does not mean we withhold the information. What the flag
asks for is a recovery path known in advance.

Genuinely excluded: falsifying recorded usage data such as odometers, and anything
performed on a vehicle in motion. Mechanically safety-critical procedures — brake bleeding,
for one — continue in the manufacturer's service manual; a protocol document is not a
substitute for it.

## Capability disclosure (writing the `advanced` flag)

How **Purpose: repair** above is applied when authoring a spec.

**Default: expose everything the protocol supports.** If we know an opcode, we document it.
We do not withhold a capability because it is powerful, and we do not quietly narrow a
device to its read-only surface. Withholding does not make anyone safer — it just sends
people to a worse-documented source with no warning attached.

**Keep it for real hazards.** The test is surprise: would someone who pressed the button
and got what its name says still be caught out? That means it can brick the device, erase
something for good, lock the owner out, move a safety limit nobody can see (the current
house wiring can carry), or do something other than what it says. SwitchBot's "find
device" moves the arm and presses whatever it is mounted on; a tilt command shares its
bytes with bike resistance. An effect nobody has established counts too.

A powerful command with an evident result does not. Lighting a grill, opening a garage
door or a lock, starting a mower, setting a heated jacket's temperature, switching a plug
and rebooting a hub are ordinary commands. A flag on those hides the main control and teaches
people to click through the warning that matters. Put anything worth knowing in `notes`,
and a hazard of the whole product in `device.safety_advisory`.

**A signpost, not a gate.** Consumers should put an advanced command behind a deliberate
action (a toggle, a confirmation) so nobody trips into one by accident, and show
`advanced_reason` at that moment. They should **not** hide the capability, require an
account, or nag.

**How to write `advanced_reason`.** State what changes, what the realistic consequence is,
and how to recover — the recovery path is the part the flag exists to demand. Concrete
beats scary:

- Good: "Raises the motor current limit. Above the motor's rating this can overheat the
  primary gear. Read and save the current block first so you can restore it."
- Bad: "Dangerous — advanced users only."

**No moralising.** Note consequences a reasonable owner would want to know — warranty,
legal classification, irreversibility — once, factually, then get out of the way. It is
their device. "There is almost never a legitimate reason to do this" is not our call to
make: someone restoring a serial number after a controller swap has a perfectly good
reason.

### Three separate axes — do not conflate them

The schema now carries three things that sound alike. A command can be any combination:

| Field | Question it answers | Where |
|-------|--------------------|-------|
| `advanced` (bool) | **Consequence** — how far past a normal consumer app does this go? | BLE commands |
| `command_class: basic \| advanced` | **Capability** — which adapter can even run this? | `obd.requests` |
| `verification` | **Confidence** — how sure are we that it works? | OBD facts |

A legislated single-frame OBD request is `command_class: basic` yet can still be
consequential; a `confirmed` opcode can still be advanced; a `hypothesis` read is usually
mundane. `obd.requests` additionally carries `writes` for "does this mutate state", which
is the OBD-side analogue of the consequence axis.

!!! note
    The word "advanced" currently means two different things — consequence on BLE commands,
    adapter capability on OBD requests. Renaming one of them (`command_class` →
    `adapter_class` is the better fit, since it really is about adapters) is an open
    decision.

### What this does not license

- **Do not invent opcodes.** Exposing everything means everything we actually know.
  Unverified bytes are labelled as unverified, never presented as usable fact.
- **Do not execute writes during discovery.** Autodetection stays scan-and-read only; an
  advanced command is something a user chooses, never something a scan triggers.
- **Do not auto-match on non-unique signals** when a spec carries advanced commands — a
  misidentified device means pointing a write at unrelated hardware.
- The scope limitations and exclusions above still apply.

## Consent + ownership
Reverse engineer only devices you own/control, on networks you own/control, or where you
have permission. At a repair café that means the owner's informed consent for each change,
and telling them afterwards what was changed.
