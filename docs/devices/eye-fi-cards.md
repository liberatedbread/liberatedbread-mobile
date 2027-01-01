# Eye-Fi X2 / Mobi / Mobi Pro Wi-Fi SD Cards

> **Status**: Spec available; source/offline validated only
> **Protocol**: Card-initiated cleartext HTTP/SOAP on TCP 59278
> **Manufacturer**: Eye-Fi (services discontinued)

## What can be rescued

An **already-configured** Eye-Fi card can push photographs to a local receiver
without the retired Eye-Fi/Keenai services. The **card connects to the
receiver**: a phone, computer, router or NAS listens on TCP 59278. This is not
an outbound camera API and exposes no shutter, delete, format or firmware
command.

A receiver still needs Wi-Fi/listener configuration or working direct mode,
but configuration reset, camera format and FAT reformat do **not** by themselves
erase the raw-flash board record. On a board-intact X2, recover the existing
desktop/agent key and configure the receiver locally; no registration service
is needed. Only a truly keyless, erased or invalid board has no complete
owner-selected activation recipe in the reviewed evidence. The mobile app
currently has no secure Eye-Fi server transport; the spec is a host-
implementation contract.

## Receiver contract

| Step | Path / action | What the receiver does |
|---|---|---|
| StartSession | `POST /api/soap/eyefilm/v1`, `SOAPAction: "urn:StartSession"` | Read card MAC, client nonce and transfer fields; return credential, fresh server nonce and `upsyncallowed=false` |
| GetPhotoStatus | Same path, `SOAPAction: "urn:GetPhotoStatus"` | Verify second credential and item metadata; return `fileid` and `offset` |
| UploadPhoto | `POST /api/soap/eyefilm/v1/upload`, `SOAPAction: "urn:UploadPhoto"` | Require multipart parts in order: `SOAPENVELOPE`, `FILENAME`, `INTEGRITYDIGEST`; `FILENAME` is a TAR archive and the digest is 32 lowercase hex characters |
| MarkLastPhotoInRoll | Base path, matching SOAP action | Close/expire the roll using a capture-selected compatibility response |

For one file, all three calls arrive on one keep-alive connection. Every SOAP
reply is HTTP 200, including faults:

| Fault | Meaning |
|---|---|
| 1001 | No upload key for this card MAC |
| 1002 | Authentication failure |
| 1003 | No storage space |
| 1004 | No MAC in StartSession |
| 1005 | No client nonce in StartSession |

`transfermode` is a bit field sent as decimal text: `0x2` base, `0x20` video,
`0x200` RAW. Desktop receivers send 34, or 546 with RAW. Whether a card obeys a
locally set value is unverified. The YAML lists the full and optional fields.

Match XML elements by local name, not namespace prefix. Bound metadata and
request sizes; reject DTDs, external entities, duplicate fields, wrong-path
actions, malformed multipart bodies and replay after roll completion.

Roll completion differs by implementation: the community X2 server returns an
empty success, the reviewed Mobi server does not implement it, and historical
Windows receivers return SOAP fault 2 (`Last Photo`) before closing. Do not
choose one as universally correct without a card capture.

## Credentials and nonces

Concatenate the specified hexadecimal strings, **decode them to bytes**, MD5
those bytes and emit lowercase hex. Do not hash ASCII hex text. The card MAC is
12 hex characters without colons.

| Profile | StartSession response | GetPhotoStatus credential |
|---|---|---|
| X2 with owner upload key | `MD5_bytes(mac + cnonce + upload_key)` | `MD5_bytes(mac + upload_key + snonce)` |
| Reviewed Mobi receiver | Same, with 32 ASCII zeroes as the key | Same, with the same placeholder |

The Mobi placeholder decodes to 16 zero bytes; it is legacy behavior, not a
recommended secret. Mobi Pro infrastructure mode can use its real existing
upload key. Direct lowercase `o 0xfd` recovery is reported only for Mobi Pro
5.3008 (and X2 5.2010/5.2011 for X2 profiles), never as a generic key-writing or
offline-activation operation.

StartSession alone does not authenticate the card. Verify the second credential
in constant time, bind state to card/session/server nonce/item, use single-use
expiring nonces and define one outstanding transfer policy per card. Never log
owner keys, credential inputs, direct-mode passphrases or real MAC addresses.

The YAML and `tests/test_eye_fi_cards.py` carry synthetic X2/Mobi vectors
using a documentation-range MAC and invented keys.

## Uploads, resume and safe TAR handling

`filesize` is TAR bytes. Media is the first entry and an optional event log is
second. Community stubs returning `fileid=1, offset=0` do not prove the real
protocol lacks resume. Vendor receiver analysis establishes state keyed by
`filesignature`, reuse of its file ID, new-destination offsets rounded down to
4 KiB and `offset=filesize` for complete items. The `filesignature` algorithm
is unknown. Start with offset zero until an interruption capture exists.

`INTEGRITYDIGEST` is exactly 32 lowercase hexadecimal characters. The reported
algorithm covers each complete 512-byte TAR block: compute the 16-bit Internet
checksum over big-endian 16-bit words with end-around carry, invert it, and
serialize the result as two **big-endian** bytes. Concatenate those checksum
bytes in block order, append the authorized item's 16-byte upload key, then MD5
the result. A trailing partial block is not covered.

The YAML and `tests/test_eye_fi_cards.py` carry a reproducible synthetic
vector: bytes `00` through `ff` repeated twice produce block checksum `7f80`
and, with the invented X2 key, digest `9190630d60a776ce999f3e1563172826`.
This checks the transcription only; the wire algorithm remains capture-unverified.

Before returning success, match the upload metadata and TAR size to the item
authorized by GetPhotoStatus for this card/session, then recompute and compare
`INTEGRITYDIGEST` using that authorized item's upload key. Reject a mismatch;
do not reuse a key selected only from unverified upload metadata.

**Do not deploy the old extraction code on an untrusted network.** A first
receiver should be single-card and JPEG-only:

- Spool to a bounded temporary file and validate the entire archive before
  extracting anything.
- Accept only regular files/harmless directories. Reject absolute, traversal
  and backslash paths, links, devices, FIFOs, unknown types and normalized or
  case-folded collisions.
- Bound compressed request, expanded total, member count and member size.
  Require consistent JPEG size/start/end markers.
- Use exclusive creation in a controlled destination, never overwrite different
  content, and remove partial output on failure.
- Skip historical geolocation/log sidecars and do not invoke external services.

Return success only after complete safe storage.

## Setup and direct mode

For an already-configured card, back it up and read its existing receiver and
network configuration. X2 and Mobi Pro infrastructure profiles need the owner
upload key. Read the exact firmware first and use only the qualified direct or
dump route below; on 5.0020 or an unlisted build, stop rather than attempting a
generic key write. A historical `O 0x06` mounted-card record may allow listener
provisioning, but it is not first-party or hardware-verified; the spec records
its layout and does not automate it.

Mobi and X2 direct mode both use SSID `Eye-Fi Card ` (trailing space included)
plus the last six card-MAC hex digits, WPA2 with the card activation code and
DHCP from the card. The AP's BSSID starts with `00:18:56`. Join that existing network and run the restricted receiver. Listener
hints followed by bounded subnet candidates are reported, but the selected
receiver IP after DHCP is not established; do not scan indefinitely.

Changing routers/receivers may require mounted-card reconfiguration, not a
factory reset. Configuration reset, camera format and FAT reformat do not prove
key erasure. Exact low-level reset variants are uncaptured, so check raw-board
presence and validity rather than assuming either outcome; do not erase a
working card to test the retired cloud flow.

## Raw-board key and activation boundary

The reported live X2 board record is **0x94 bytes** in raw-flash slots and
redundant copies outside both the public and private FAT filesystems:

| Offset | Length | Meaning |
|---|---:|---|
| `+0x00` | 32 | ASCII card/registration key |
| `+0x20` | 32 | ASCII cloud upload key |
| `+0x40` | 32 | ASCII desktop/agent upload key, hex-decoded to the existing 16-byte key |
| `+0x60` | 32 | Firmware/version-related bytes |
| `+0x80` | 8 | Board marker `c0decafeaa526922` |
| `+0x88` | 1 | Board feature/flag byte |
| `+0x89` | 6 | Raw card MAC |
| `+0x8f` | 5 | Remaining unresolved board fields |

For a **board-intact** card, recover the existing `+0x40` key through the exact
firmware-qualified direct/dump route below, then configure a local receiver.
This is recovery, not key creation. For a **truly keyless, erased or invalid**
board with no recoverable original, no complete owner-controlled activation or
owner-selected key-install recipe is supported by the reviewed evidence. That
negative is unsolved rather than a proof of impossibility for every firmware.

Historical `/3/cards.json` activation most plausibly disclosed the existing
`+0x40` value to the host. Disclosure is **likely**, not confirmed by a
response/dump equality capture; server-side minting and factory entropy are
unresolved. An arbitrary host-side `agent_key` cannot rekey the card.

The `/public/eyefibrd.bin` path remains research-only: it requires an all-`ff`
current board MAC and exactly 4096 bytes, and copies only the first 0x94 bytes
into the live record. Its 20-byte digest at `+0xfec` also depends on an
unresolved additional 60-byte runtime input. No valid reference image or
generator was recovered, so this document gives **no owner-write procedure**.

## Mounted-card configuration and key recovery

The public configuration utility uses four 16384-byte zero-padded files under
`EyeFi/`, not one XML file:

| Record | Role |
|---|---|
| `reqm` | Host request buffer |
| `reqc` | Request sequence |
| `rspm` | Card response buffer |
| `rspc` | Response sequence/status |

An information request is ASCII `o` plus a one-byte subcommand. The one-byte
write shape is ASCII `O`, subcommand, length `01`, value, but that does not
prove a generic key-writing operation. For each transaction, read
`RSPC`; if it is zero **or `0xffffffff`**, use `0x1234` as the next `REQC`.
Otherwise increment the previous response as u32. Never wrap `0xffffffff` to
zero: firmware treats sequence zero as no request. Poll `rspc` up to 50 times
at 300 ms intervals and accept only a fresh matching nonzero response. The
reference Linux utility treats sequence values as native u32/little-endian;
do not generalize that representation without checking.

Read tokens include MAC `01`, firmware `02`, registration key `03`, upload API
`04`, product features `0f`, transfer mode `11`, direct-mode SSID/passphrase
`22`/`23`, timers `24`/`25` and selective marking `27`. The YAML also lists the
tokens 5.0020 accepts for writing and the known command letters. Read the
firmware before attempting `0xfd`; existing-key recovery is not generic:

| Firmware / card | Lowercase `o 0xfd` | Recovery boundary |
|---|---|---|
| X2 5.0018 / 5.0019 | Empty | Ordinary reboot saves board data; recover the existing key from the dump |
| X2 5.2010 / 5.2011 | Returns existing key | Direct read is the preferred route |
| Mobi Pro 5.3008 | Returns existing key | Direct read works; no dump was obtainable in the reported tests |
| X2 4.5166 | Not established | On one card, keys were recovered from existing dumps and one worked for real local uploads ([`eyefi-uploadkey`](https://github.com/attikov/eyefi-uploadkey)); the `?` trigger for a new dump is static analysis only |
| 5.0020 | No key/read | Uppercase `O 0xfd` is rejected; no generic key write, dump or owner-selected activation route for a truly keyless board |

These are upstream **reported** results, not this project’s hardware
verification. Do not infer behavior on Pro X2, plain Mobi or unlisted builds.
An empty lowercase read does not prove that the raw-board key is absent.

Formatting can remove the `EyeFi/` mailbox without establishing raw-board
erasure. Recreating the directory and four zero-filled control files restores
the request channel so direct/dump operations can recover an **existing** key.
It does not create or assign a key, activate a truly keyless card, recover
erased photos or replace activation services.

Network changes, AP start, reboot and command sweeps remain unverified except
for the exact upstream reports above. Back up and obtain owner consent. The
original utility also has a compiler-reported mount-path lifetime warning.
See [RamSet/eyefi-recovery](https://github.com/RamSet/eyefi-recovery).

## Security and firmware boundaries

Use an isolated direct-mode network or trusted segmented LAN. Never expose TCP
59278 publicly. Photographs are private: avoid content logs, onward sync and
unbounded retention. Set `upsyncallowed=false` for a local-only receiver.

A receiver can reportedly offer `fwversion`, after which the card requests
`GET /api/firmware/<MAC>`, with separators in the MAC. Signed-image enforcement is reported but untested;
no image, compatibility or recovery claim is made. This is an advanced card-pull
mechanism, not a generic update command.

Remaining evidence needed: real X2/Mobi/Mobi Pro sessions, roll completion,
receiver-IP selection, `filesignature`, nonzero resume, concurrent cards,
RAW/video variants, exact low-level reset/board-erasure semantics, truly-
keyless-board activation and the board image's unresolved integrity input.

## References

- [Archived Eye-Fi Mobi quick guide](https://archive.org/download/manualzilla-id-6177979/6177979.pdf)
- [Eye-Fi Pro X2 manual](https://www.manualslib.com/manual/1565254/Eyefi-Pro-X2.html)
- [`eyefiserver2`](https://github.com/dgrant/eyefiserver2)
- [`node-eyefimobiserver`](https://github.com/michaelbrandt/node-eyefimobiserver)
- [`eyefi-config`](https://github.com/hansendc/eyefi-config)
