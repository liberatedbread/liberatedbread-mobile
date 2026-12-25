# Lenz heated-wear battery packs — clean-room research note

Date: 2026-12-24. Scope: the BLE control protocol of the rcB packs, from
offline analysis of the vendor's Android app. No pack, garment, account or
radio was used.

## Sources

- Vendor app `com.lenzproducts.heatapp2020` 1.61 (160008), SHA-256
  `78865c77631dbe27f27e57f4d91d55160f71855ae0d852fa755809e1f1efe154`.
- Vendor manual for the insole rcB 1200 pack: button use and pairing mode.
- Vendor help centre: nine app levels, three pack levels, packs without a radio.

## Method note

The app's screen logic is stored as compressed resources inside its native
library. A plain string search finds only the UUIDs, which led an earlier pass
to read `190d` as a characteristic of service `180d`. The decompressed logic
shows that both are services, one per pack generation, and that the control
characteristic is `2a37` in each. The native write path agrees: it binds either
service to the same slot, looks the characteristic up by UUID, encodes the
text as Latin-1 and writes with response.

## Confidence

- Reported: UUIDs, field order, value ranges, name grammar, polling cycle.
- Hypothesis: what command 1 (switch off) does; LED belt modes 1 and 2.
- Unknown: link-loss behaviour, units of four status fields, bonding.

## Related families with no protocol evidence

- Therm-ic Heat Control v2: store listing only, no app obtained. Do not assume
  it shares the Lenz protocol.
- Fieldsheer MW Connect: store listing only, no app obtained.
