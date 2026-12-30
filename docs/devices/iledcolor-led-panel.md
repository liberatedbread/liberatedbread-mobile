# iLEDColor LED Matrix Panels

> **Status**: Minimally verified (Connect, TestPass, static and animated upload)
> **Protocol**: BLE
> **Manufacturer**: Shenzhen I-ledshow Technology Co., Ltd. (active)

## Overview

iLEDColor drives programmable RGB LED matrix panels, including recent LEDs 2 RAVE 4
DreamPanel v3 boards. It is a different protocol from SPOTLED, not a newer version of
it. A tested iLEDColor panel exposed no SPOTLED `0xFF20` service.

The vendor account is only needed for the online material library. Local discovery,
handshake and content upload work without an account. The protocol is recovered from
the vendor's published `led_bt_jl_ota` Flutter plugin, an independent Rust
implementation, and live owner-device validation on 2026-11-07.

## Hardware and identification

| Property | Value |
|----------|-------|
| Display | RGB LED matrix; geometry varies by panel |
| Geometry source | Big-endian width and height in manufacturer data |
| Tested geometry | 32×64, reported in the vendor field order; not a mounting-orientation claim |
| Radio | BLE |
| Companion app | iLEDColor (`com.led.iledcolor`) |
| Reset | Unknown |

Discovery needs the `iledcolor-` name prefix **and** an advertised
`0000af30-0000-1000-8000-00805f9b34fb`, or else one of the documented manufacturer-data
patterns. AF30 alone is not enough, because unrelated devices advertise it. It is also only
an advertisement signal: fresh GATT discovery on the tested unit exposed A950 and AE00, not
AF30. Do not send commands to AF30.

For DreamPanel v3, a horizontal serial-number display selects iLEDColor; vertical
selects SPOTLED. Always confirm the GATT services rather than assuming from the retail
name.

## Initial setup and pairing

No provisioning, vendor account or Bluetooth bond is required.

1. Power the panel, scan and connect.
2. Discover service `0000a950-0000-1000-8000-00805f9b34fb` and subscribe to A953.
3. Write Connect (`54 0d 00 03 00 00 64`) to A951 without response. Expect
   `54 0d 00 04 00 00 00 65` on A953.
4. Test the six-byte password. The factory-default request is
   `54 0f 00 08 00 00 00 00 00 00 00 6b`. Response status 1 means accepted, 2 wrong
   password and 3 no password configured. The tested unit returned 3.
5. Read panel width and height from the advertisement before rendering.

Panels can have a user-set six-byte application password. That is separate from
Bluetooth pairing. If one is configured, use the owner's normal app flow rather than
guessing it.

**Factory reset** is unknown. Uploaded-program persistence across power cycles and a
clear/reset procedure were not tested. **Rebinding** needs no reset: disconnect the old
client, rediscover and connect from the new one.

## Protocol summary

| UUID | Role | Live properties |
|------|------|-----------------|
| `0000a950-0000-1000-8000-00805f9b34fb` | Display service | Confirmed |
| `0000a951-0000-1000-8000-00805f9b34fb` | Commands | Write without response |
| `0000a952-0000-1000-8000-00805f9b34fb` | Bulk program data | Write without response |
| `0000a953-0000-1000-8000-00805f9b34fb` | Responses and transfer progress | Notify |
| `0000ae00-0000-1000-8000-00805f9b34fb` | JieLi OTA service | Enumerated, not used |
| `0000ae01-0000-1000-8000-00805f9b34fb` | OTA writes | Write without response |
| `0000ae02-0000-1000-8000-00805f9b34fb` | OTA responses | Notify |

A951 command packets are:

```text
[54] [handle:u8] [length:u16 BE = payload + 2] [payload…] [checksum:u16 BE]
```

The checksum is the simple sum of every preceding packet byte. Known handles include
Continue `0x00`, EndStream `0x01`, program item `0x03`, StartStream `0x06`, brightness
`0x09`, LedEnable `0x0a`, Connect `0x0d`, SetPass `0x0e` and TestPass `0x0f`.
EndStream's fixed frame is `54 01 00 03 01 00 59`; payload status 1 is success.
The source-derived Display Power switch uses LedEnable with eight zero padding
bytes: on is `54 0a 00 0b 01 00 00 00 00 00 00 00 00 00 6a`; off is
`54 0a 00 0b 00 00 00 00 00 00 00 00 00 00 69`. Both are 15 bytes with a valid
big-endian sum16. This control was not exercised on hardware, and neither A951
nor A952 gains a write-with-response property.

StartStream's 11-byte payload is `[item CRC32C:4][stream body length:u32 BE][00 00 00]`,
framed with handle 0x06, the normal u16 packet length and checksum. The length counts only
the stream body sent in chunks on A952. It leaves out the StartStream and EndStream packets
and the chunk framing.

Worked request, for three solid 32×64 frames (red, green, blue):
`54 06 00 0d 35 e2 5a f4 00 00 48 34 00 00 00 03 48`. That is CRC32C `35e25af4`, length
`0x4834` = 18,484, three zero bytes and checksum `0x0348`.

Bulk chunks on A952 are complete `0x54` packets with a sequence, chunk length, data and
checksum. The validated static and animated uploads used 492-byte data chunks at MTU
517. StartStream status is not a chunk count; EndStream status is at response byte 4.
EndStream is written to A952 after the last chunk, like the chunks themselves, in both the
vendor plugin and the Rust client.

Each chunk gets an 11-byte Continue reply with its status at byte 8: 1 = send the next
chunk, 0 = failed, 2 = device error, 3 = data error. Its length field reads **5**, not the
usual payload + 2, so do not reject it for that.

### Item header

Every item starts with the same 22 bytes, whether it is a still, an animation or text:

| Offset | Field | Still example |
|--------|-------|---------------|
| 0 | left, top, width, height (u16 BE each) | `0000 0000 0020 0040` |
| 8 | three zero bytes | `000000` |
| 11 | item type (0 text, 1 still, 2 animation) | `01` |
| 12 | frame count (u16 BE) | `0001` |
| 14 | effect, speed, stay time, frame type, light (one byte each) | `00 01 32 00 64` |
| 19 | three zero bytes | `000000` |

A still has one frame and no duration tail. One 32×64 frame gives 22 + 6144 = 6166
item bytes and a 6190-byte stream. The layout comes from the vendor plugin and the
`iledcolor-rs` notes.

This project's own still uploads sent a 20-byte header instead. Rebuilding both streams
from the kept pictures confirms it. The panel accepted them, and the second one visibly
replaced the old text, but the photographs could not show whether the picture moved by
two bytes. Use the 22-byte header. It has not yet been sent to a panel from here.

### Geometry and upload evidence

The tested manufacturer value reported width 32 and height 64. The spec's
`resolution_advertisement` offsets index the manufacturer value after its two-byte
company ID. Width and height are big-endian u16 fields at value bytes 5-6 and
3-4; the schema reads one byte per dimension, so the spec points at the low bytes
(offsets 6 and 4), which caps an advertised side at 255.

- A 6164-byte RGB static program completed StartStream, 13 acknowledged chunks and
  EndStream. Its stream had a CRC32C prefix and 6188 bytes total. Its item header was
  20 bytes, which is two short; see below.
- An eight-frame, 200 ms-per-frame GIF-container upload completed four acknowledged
  chunks and EndStream, but restored the old program. It is transport evidence only,
  not proof of active animation.
- A corrected vendor-native three-frame animation used item type 2, a 22-byte item
  header (geometry, type, frame count, effect, speed, dwell, border and brightness),
  three 6144-byte raw row-major RGB frame buffers, then three two-byte big-endian
  frame-rate values (`00 01` = one frame per second). It completed 38 chunks and
  stayed active; a static RGB fallback also visibly replaced the old text. This is the
  path clients should implement for animation.
- That layout gives 22 + 18,432 + 6 = 18,460 item bytes. A four-byte item CRC,
  four-byte programme header and 16-byte partition address table make the 18,484-byte
  stream body: 37 chunks of 492 bytes and one of 280.
- The live upload's item was 18,480 bytes (CRC32C `b8a8bd77`, announced length 18,504),
  20 more than the layout gives. Its stream was not kept, so those bytes are
  unexplained. The spec's worked example follows the vendor plugin and has not itself
  been sent to a panel.
- These are protocol and visual confirmations for one panel, not universal geometry or
  maximum resource-size claims.

Brightness, playlist management, password changes, maximum resource size, old-protocol
framing, factory reset and OTA remain untested. The OTA service is enumerated only; no
image format, entry command or recovery path is asserted.

## References

- [Vendor `led_bt_jl_ota` plugin](https://pub.dev/packages/led_bt_jl_ota)
- [Independent `iledcolor-rs` implementation](https://github.com/akkaisinabin/iledcolor-rs)
- [JieLi Android OTA SDK](https://github.com/Jieli-Tech/Android-JL_OTA)
- [LEDs 2 RAVE 4 controller-generation guidance](https://leds2rave4.com/blogs/animated-gifs/new-batch-of-v3-s-now-use-iledcolor-app)
- [SPOTLED protocol](spotled-led-panel.md), for the earlier incompatible generation
