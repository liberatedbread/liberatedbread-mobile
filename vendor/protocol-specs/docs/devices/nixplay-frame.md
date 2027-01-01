# Nixplay Photo Frame

> **Status**: Identify-only (untested)
> **Protocol**: WiFi, cloud only
> **Manufacturer**: Nixplay (Creedon Technologies)
> **Manufacturer Status**: Active

## Overview

Photo frames that get their pictures from Nixplay's cloud. No local control is known. Inside
they are small Android computers, and owners have put their own slideshow on some models.

Machine-readable spec: `device-specs/devices/nixplay-frame.yaml`. Where this page and the spec
disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, with a Nixplay account |
| Method | On the frame's screen |
| Confidence | high |

1. Choose your WiFi network on the frame and type the password.
2. Wait for the update. The frame shows a 16-digit serial number.
3. Add the frame in the Nixplay app with that number.

**Factory reset**:

1. Remove the frame from your account. Without this, the reset does not work properly.
2. Unplug the frame. Press the button in the reset hole with a paper clip.
3. Keep it pressed and plug the frame in.
4. Let go when a red box with a blue bar appears, or a clock with gears.

The hole is in a different place on each model. The spec lists them.

**Rebinding to a new network**: choose the network on the frame.

## Pairing

None, apart from the serial number for the account.

## Use without the cloud

| Model | What works |
|-------|------------|
| Original (W08A, W12A, W15A, W18A) | USB stick or SD card |
| W13D | Another app, over adb. You have to open the case |
| W10P | Another app, over USB and the reset button |
| W10K | Linux starts, with a broken picture |
| Edge, Seed, Iris | Nothing known |

Writing to the chip can break the frame for good. Save everything first.

## How sure are we?

**From Nixplay**: setup and reset.

**From one owner each**: the ways in for the W13D, W10P and W10K.

**Maybe**:

- The W10P probably has an RK3126 chip, going by its USB id. The write-up suggests an RK3288.
- The app has no local protocol. Whether a frame opens a port by itself, nobody has looked.

## References

- [How to unpair and reset](https://www.nixplay.com/blogs/faq/how-can-i-unpair-and-re-set-my-nixplay-frame-to-its-original-factory-settings)
- [Digital frame hacking](https://ezhart.com/posts/digital-frame-hacking-1), on the W13D
- [Jailbreak a Nixplay W10P](https://micropipes.com/2025/09/14/jailbreak-a-nixplay-w10p-photo-frame/)
- [nixpwned](https://github.com/NixVegas/nixpwned), on the W10K
- [ClearFrame](https://github.com/hartez/ClearFrame), a slideshow app
