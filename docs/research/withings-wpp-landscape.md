# Withings scales: who has worked out what

A reading, on 2026-12-29, of the public work on Withings' local protocol (WPP) and how
it lines up with the two specs here:
[Body Smart WBS13 / Body Comp WBS12](../devices/withings-body-smart-comp-ble.md) and
[Body / Nokia Body WBS06](../devices/withings-body-wbs06-classic.md).

Nothing on this page was tried on hardware by this project. Every row is somebody
else's published result, read at the commit given under [Sources](#sources). Check
`device-specs/devices/` before starting on a model listed as a candidate, because this
page is not updated as specs are added.

## Why this matters now

Since 2026-10-13 a new Withings account needs a paid plan for automatic sync to Apple
Health, Health Connect and third-party apps (see the
[weekly sweep](weekly-sweeps.md) that recorded it). That sweep knew of one write-up
with no code behind it. There are at least five codebases, and the two specs here
were written from only one of them.

## Model by model

| Model | Name | Model group | Local read on stock firmware | Who | Spec here |
|---|---|---|---|---|---|
| WBS13 | Body Smart | `0010` | BLE GATT, six-digit passkey bond, `kl` challenge | withings-local; esphome-withings-wpp (independent) | Yes |
| WBS12 | Body Comp | `0012` (FD77 data) | BLE GATT on the newer WITHINGS service | withings-local, one community scale | Yes |
| WBS06 | Body / Nokia Body | `0007` | Scale-initiated Bluetooth Classic RFCOMM to a BlueZ listener | withings-local, one scale | Yes |
| WBS05 | Body+ | `0005` | BLE GATT, Just Works bond, `kl` challenge | openwithings, firmware 1651, Raspberry Pi | **No** |
| WBS05S | Body+ (later revision) | `000d` | Not reported | Firmware route only (YourOwnWeigh) | No |
| WBS04 | Body Cardio | `0006` | Not reported; withings-local only recognises the name to log it | Firmware route only | No |
| WBS03 / WBS02 | WS-30 / WS-50 | none (Classic) | Not reported | Firmware route only; outbound Classic serial port | No |
| — | Body Scan 2 | model 19 | WPP inside a TLS 1.3 session over BLE; reads demonstrated | withings-ble-protocol-study | No |
| — | BeamO | — | Measurement list as on the scales, plus a queue of raw signals | Study; a community report in withings-local | No |
| — | BPM Vision, BPM Connect, Sleep | — | Provisioning and firmware studied; no reader published | Study | No |
| — | ScanWatch 2 | `005e` | Full Android client | withouthings | No |
| — | ScanWatch | `005d` | Demo script | scanwatch_ble | No |
| — | Steel HR | `0037` | Gadgetbridge support | Gadgetbridge | No ([backlog](missing-devices.md)) |

"Model group" is the fourth group of the advertised service
`000000SS-5749-5448-MMMM-…`, where `5749-5448` is ASCII `WITH`. Newer products use
the service `00000000-0000-5749-5448-494e47530000` (the tail is ASCII `WITHINGS`) and
announce their model in `0xFD77` service data instead.

There are two different ways off the vendor's cloud, and they should not be confused:

- **Read the scale as the phone would.** Stock firmware, the owner's existing
  association key, measurements over Bluetooth. This is what the specs here describe.
- **Point the scale somewhere else.** YourOwnWeigh patches the stock firmware so the
  scale uploads over Wi-Fi to a server the owner runs. It covers models nobody has a
  Bluetooth reader for (Body Cardio, WS-30, WS-50) and needs no Bluetooth host near
  the scale afterwards. It also means flashing a scale. The specs here point to
  it and do not reproduce its firmware transfer.

## What the projects agree on

Across four independent codebases and three scale models:

- The message is `01 | command:u16be | length:u16be | TLVs`, each TLV
  `type:u16be | length:u16be | value`, strings and byte arrays with a one-byte length.
- A scale that has an owner answers a probe with a 16-byte challenge and its MAC as a
  string. Each side proves itself with `SHA1(challenge || mac_string || kl)`.
- `kl` is 32 ASCII characters, made on the vendor's servers at association, and
  fetched once from the owner's account through the legacy account API.
- Stored weigh-ins are read with command 271: action 0 for the count, action 1 for
  everything, action 2 to delete.
- Every read returns the whole store. Only a delete empties it, and the vendor app
  sends one after it uploads.
- Body Smart and Body+ are reported to ignore the next connection if a session ends
  without `SYNC_OK`.

## Where they disagree, or one adds to another

These are the points that changed the two specs.

| Topic | What one says | What another says | What the specs now do |
|---|---|---|---|
| Wi-Fi mode on Body Smart | withings-local: an unbonded scale in Wi-Fi mode never advertises after a weigh-in; bonded case untested | esphome-withings-wpp: its bonded scale stays in Wi-Fi mode, uploads, and is read locally | Bluetooth mode is the tested route, not a stated requirement; open question |
| BLE address of Body Smart | withings-local keys on it | esphome-withings-wpp: static-random, changes on reboot; the identity MAC is in the advertised UUID | Identity is the UUID's last twelve digits; address is a locator |
| Dedup key | withings-local: groups by `(time, first valid user ID)` | esphome-withings-wpp: `(time, type)` only, because identity fields change between reads | Kept the first key; documents that the unstable values were unused slots, and what to do if a valid ID moves |
| Types 177, 178, 189, 201–203, 207 | Both readers: unknown | YourOwnWeigh firmware notes: three impedance magnitudes, three phases, a status word | Recorded as reported, kept unpublished |
| Fat ratio (type 6) | In the app's list | Neither Body Smart capture description has it on the wire | Says so; a percentage is derived |
| Error −6 | Absent from withings-local's table | esphome-withings-wpp: wrong `kl`. Study: seen, cause unresolved | Added as authentication failed |
| Algorithm byte (TLV 299) | openwithings, Body+: 0 weight only, 3 impedance | esphome-withings-wpp, Body Smart: always 0 | Do not use it to tell the two apart on Body Smart |
| Setting the clock | withings-local: never | esphome-withings-wpp and openwithings: every connect | Documented as a write; the read session still leaves it out |
| Fetching `kl` | — | Needs a password login; two-factor must be off (status 239) | Stated in both specs |
| WBS06 over BLE | withings-local: Classic only | YourOwnWeigh reaches it over BLE at model group `0007` in setup mode | Recorded; not a claimed measurement path |
| Provisioning a reset scale | Specs said unsolved and forbade the commands | openwithings restores `kl` and users on Body+; the study documents the Body Smart exchange | The key restore and user-list writes are documented, flagged advanced, with their Body+ evidence |

One thing no project resolves: nobody has shown per-person attribution working on a
scale with several profiles from the wire alone. withings-local maps user IDs to
names from the account; the ESP32 reader's evidence is from a one-person household.

## Candidates for a spec

**Body+ (WBS05) is the obvious next one.** It is the model the paywall coverage
named, and openwithings documents it from a real unit with captures: service `00000020-5749-5448-0005-000000000000`,
characteristic `00000024-5749-5448-0005-000000000000`, Legacy Just Works bonding that
must be triggered by the scale's own refusal rather than started by the host, the
same challenge, and the full session. It differs from Body Smart in ways a shared
spec would hide:

- Just Works, not a passkey.
- It also advertises the Classic serial-port UUID, which makes BlueZ try BR/EDR
  unless the controller is set to LE only. An earlier entry in the
  [weekly sweeps](weekly-sweeps.md) recorded this scale as Bluetooth Classic on the
  strength of one write-up; openwithings and withings-local both say its weight sync
  is BLE GATT.
- It needs unusually patient connection settings (it answers in 250–500 ms).
- Its users, and therefore body composition, come from a "scale session" the app
  pushes down at every sync. Without it a Body+ gives weight only.
- A battery change is reported to wipe the bond, `kl` and the users.

openwithings also sets the clock, pushes the user list and, by default, deletes
what it has read. Those belong in a Body+ spec as documented writes, with the delete
and the user list flagged advanced, the same way the two existing specs now carry
them. An earlier version of those specs listed such commands as prohibited; that
came from one integration's design, not from this repository's rules, and has been
replaced.

After that, in rough order of how much is already public:

- **ScanWatch 2**, from withouthings: a complete client, not a spec's worth of prose
  yet. A watch is a much larger surface than a scale.
- **Body Scan 2**, from the study: reads are demonstrated but ride inside a TLS
  session whose credentials the study does not publish.
- **Body Cardio (WBS04)**: only the service UUID and the name are public. It needs
  an owner with a scale.

## Sources

Read by cloning each repository; nothing was run.

| Project | Commit | Licence | Covers |
|---|---|---|---|
| [pierosavi/withings-local](https://github.com/pierosavi/withings-local) | `320a7195f36bf1a5a78ebb9f2962f4e3e2650999` (specs pinned at v0.5.0, `52cfaa1f9157972373d34ce3021dbcd481c2f907`) | MIT | WBS13, WBS12, WBS06; Home Assistant |
| [NavistAuLabs/esphome-withings-wpp](https://github.com/NavistAuLabs/esphome-withings-wpp) | `4ec21409c9e522dfb007be74f877ecf4f9ee139a` (v0.2.0) | PolyForm Noncommercial (source-available) | WBS13 on an ESP32 |
| [totruok/openwithings](https://github.com/totruok/openwithings) | `6c782519f810703c5c9f2e06bff78e2e78e082a9` | MIT | WBS05 on Linux |
| [TomAnthony/YourOwnWeigh](https://github.com/TomAnthony/YourOwnWeigh) | `642296fcd59ed0270bcc24a1a249b7f7e93f17c8` | MIT | Replacement firmware and server for WBS02–WBS06 and WBS13 |
| [rworne/withings-ble-protocol-study](https://github.com/rworne/withings-ble-protocol-study) | `dac47c32de5de0e755eb6d90fe292c830f5444f8` | MIT | Body Smart, Body Scan 2, BeamO, BPM Vision, BPM Connect, Sleep |
| [DavidVentura/withouthings](https://github.com/DavidVentura/withouthings) | `05688e6f954d5134f760e268e5bab0b53bb67e65` | MIT-style | ScanWatch 2 |
| [SureshotM6/scanwatch_ble](https://github.com/SureshotM6/scanwatch_ble) | `090fc195801de534343ce8ec0fe41d3a9426a5c7` | MIT | ScanWatch |

Several of these were worked out from the vendor's app or firmware. Under the
[clean-room rules](../CLEANROOM_RULES.md) the protocol facts they publish are usable
and their own files can be cited; the vendor's internal names that some of them
quote are not carried into this repository. The noncommercial licence on the ESP32
reader covers its code, none of which is copied here.
