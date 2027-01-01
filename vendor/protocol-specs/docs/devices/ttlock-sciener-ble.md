# TTLock / Sciener BLE Locks

> **Status**: Spec Available (unverified; RE partial) — active platform, hundreds of OEM rebadges
> **Protocol**: BLE
> **Manufacturer**: Sciener (TTLock platform) — rebadged by hundreds of OEMs
> **Manufacturer Status**: Active

## Overview

TTLock is a white-label BLE lock stack by Sciener, rebadged by many OEMs (generic smart deadbolts, padlocks, cabinet locks). Sciener ships a closed SDK and a cloud but not the wire protocol; the community has partially reverse-engineered it. Local lock/unlock works once a client holds the lock's per-lock credential set from initialisation — the 16-byte AES key and the numeric unlock key, plus the admin passcode for admin operations such as passcode management — together with the lock's frame-header values (most V3 locks: protocol type 5, sub-version 3, scene 2, group 1, org 1). The maintained [ha-ttlock-ble](https://github.com/roquerodrigo/ha-ttlock-ble) integration reports working local control from such keys, including hand-entered ones with no TTLock account; it does not initialise locks itself. The older kind3r add-on that does pair/reset locally is unmaintained by its author's own account. A public cloud-side security teardown found severe flaws (see the spec's security advisory).

## Credential provenance and owner archival

In the inspected V3 stock-app flow, the **lock returns** the per-lock AES value;
the app creates the numeric admin/unlock values locally, and cloud binding
follows. The full app may first obtain a vendor token from cloud-cached CID
state, so this is not a universal cloud-free initialization claim. Whether the
returned AES value is fresh or preloaded, and whether reset/reinitialization
rotates it, remain unknown.

For an owner archive, preserve the original encoded `aesKeyStr`, `lockKey` and
`adminPwd` fields, the correctly decoded numeric `unlockKey` and `adminPs`
values, and `uid`, `lockFlagPos`, the complete `lockVersion` record, validity
and timezone metadata, `userType`, and admin/passcode material where available.
Keeping both encoded and decoded forms avoids mistaking one Base64 decode for
the complete numeric-field decoding. The reduced manual client's zero
`uid`/`lockFlagPos` and permanent-date defaults are implementation choices, not
universal protocol rules; its reduced path also does not honor imported
validity dates. Treat the complete archive as sensitive owner data, not as a
tested full-feature or time-limited-key recipe.

## Protocol Summary

GATT command write on 0000fff2, notify on 0000fff4 under service 0x1910. Battery Level 0x2A19 belongs to the separate standard Battery Service 0x180F, not the command service. Frame [12B header (magic 7F 5A)][data][CRC-8/MAXIM, with one altered table entry (see the spec)][CRLF]; data is AES/CBC/PKCS5 with IV=key on protocol type 5 sub-versions 3 and 4, with no XOR step before it. Older generations (type 3, 5/1, 10/1, 11/1) use an XOR codec instead of AES, and types below 5 use a 6-byte header. Advertised name encodes the reversed last-6-MAC. Manufacturer data reportedly carries the protocol type/sub-version/scene, bolt position and battery, so state can be tracked without connecting (reported byte layout in the spec's `identification.manufacturer_data`). The V3 opcodes and the lock/unlock and admin handshakes are under `protocol_details`, from static analysis and an open-source client, not run against a lock here. Firmware images are served per lock by the vendor cloud; no public image is known.

See `device-specs/devices/ttlock-sciener-ble.yaml` for the full machine-readable spec.

## References

- <https://github.com/Fusseldieb/ttlock-reverse-engineering>
- <https://nv1t.github.io/blog/the-weired-ble-lock/>
- <https://github.com/ttlock/Android_SDK_Demo>
- <https://github.com/roquerodrigo/ha-ttlock-ble>
- <https://github.com/kind3r/hass-addons> (historical; unmaintained)
