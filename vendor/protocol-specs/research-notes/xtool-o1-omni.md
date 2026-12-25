# xTool O1 Omni (DT002) — clean-room research note

Date: 2026-12-23. Scope: bounded local discovery, pairing, telemetry and two
write families. No printer, xTool account, cartridge or firmware write was used
by this project. Owner serials, addresses and tokens are excluded from all
examples.

## Evidence split

- **Public implementation:** `thecodingdad/ha-xtool` at
  `b9ed34eeb9eb7b562e5eaab8c8570527eaa4304c`. This is an open-source project
  and may be cited by file. It supplies the complete local WS-V2 handler.
- **Attributed live O1:** the same project's protocol record covers firmware
  `40.101.013.01.ht1`, pairing on `40.101.015.01.ht9`, and fill-light/purifier
  writes with read-back on `40.101.015.01.ht9`. Those results are not promoted
  to this project's `device.testing`; that remains `untested`.
- **Current app evidence:** xTool Studio 1.12.8 / DT002 0.8.6 supplies current
  parameter schemas and app modes. Static UI defaults do not prove firmware
  acceptance or mobile feature parity.
- **Independent utility analysis:** a compiled third-party utility supplies
  cartridge/debug route strings and certificate-pinning safeguards. Its native
  source is unpublished and its writes were not exercised, so those routes are
  not adopted as confirmed protocol operations.
- **Firmware preservation:** public O1 package V0.15.9 / API
  `40.101.015.09`, SHA-256
  `86c11b591ceb7ed0f0199080cf5f83de30977a23dedefb25df24a34878c73618`.
  ZIP and inner module checksums passed; no installation was attempted.

## Wire contract implemented by the spec

### Discovery

V2 uses four encrypted multicast targets: `224.0.0.251:5353`,
`224.0.0.252:5354`, `239.0.1.251:25353` and `239.0.1.252:25354`.
Manual-IP unicast uses `25353` and `25454`. Requests and replies use
AES-256-CBC/PKCS7 with `IV || ciphertext`; the request uses the fixed public
primary key and the response the distinct common key. `requestId` correlates
replies. Only `DT002` / `xTool Omni Printer O1` is accepted as this model.

The spec carries a synthetic request with requestId 305419896 and IV
`000102030405060708090a0b0c0d0e0f`. `scripts/test_xtool_o1_omni_spec.py`
reproduces its ciphertext using the public fixed key, not an owner credential.

### Instruction envelope

The primary RPC surface is `wss://<address>:28900/websocket` with
`function=instruction` and a shared millisecond client ID. JSON is wrapped in:

```text
BA BE | len:u24be | type/flags:u8 | payload_crc:u16be | header_crc:u16be | payload
```

Type 4 is JSON with CRC enabled. CRC-16/ARC uses reflected polynomial `0xA001`,
initial zero and no final XOR. The header CRC covers bytes 0–7. Parsers must
handle arbitrary splits/coalescing and resynchronize one byte after a bad
record. Raw JSON text frames are not accepted.

The spec's synthetic frame is an invented fill-light-on request with timestamp
1700000000000, transaction ID 1 and session token `synthetic-session`. Its
payload CRC is `0x1965` and header CRC `0x627a`; the independent test checks
the full frame and every split point, plus tamper rejection.

### Pairing and requests

Parity is `GET /v1/user/parity` with `userID:"mk-guest"`, public WS-V2
`userKey`, timezone and permanent token (empty on first use). Code 406 asks for
a physical button press; poll `/v1/user/auth-status` once per second. Code 0
returns the permanent token and per-connection sessionToken. Code 410 is
timeout; 409/503 is blocked. Other clients must send only heartbeat during
`SecureConfirm`, because ordinary traffic can make O1 fail the pending pair.

RPC requests carry `type`, HTTP-like `method`, `url`, `params`, `data`,
millisecond `timestamp`, incrementing `transactionId` below 65500 and
`sessionToken`. `/v1/user/ping` uses fixed ID 65510 every three seconds, with
an 11-second timeout. Push envelopes are REPORT, NOTIFY and NOTIFY-RECORD.
Automatic cleaning followed within about two seconds by `clean/start` is not a
user pause.

The reference client disables certificate verification. The spec recommends
owner-approved trust-on-first-use and rejection of certificate changes; the
independent utility demonstrates that this is implementable.

## Bounded O1 surface

Read routes cover machine identity/firmware, doors/lid/filter/pallet, both ink
roads, moisturizing/waste tanks, environment, printer heads, task history,
config counters and fill light. `config/all` returns a JSON string. Door/lid
true means open; ink level 1 means insufficient; waste level 2 means full.
Environment and head temperature use °C, humidity %RH, and task/counter times
use seconds where documented.

Cartridge colour is in `serial[6:8]` (U/D for UV/DTG, then
C/M/Y/K/W/S/V/F). Valid remaining percent is `remain_ml/full_ml*100`, clamped
0–100 and rounded to one decimal; empty/invalid slots have no percentage.
Synthetic examples use invented `XXXXXXUC` UV cyan and `XXXXXXDS` DTG white
prefixes with 50% volumes, never a genuine serial.

Only these writes were confirmed with read-back on `40.101.015.01.ht9`:

- Fill light: POST `/v1/project/device/fill-light`, `{"action":"on"}` or
  `{"action":"off"}`.
- Purifier: PUT `/v1/platform/device/config`, `{"airPurifierSpeed":500}` or
  `{"airPurifierSpeed":0}`.

Job control, wake/settings, cartridge volume/serial writes, debug operations,
maintenance automation and print submission are excluded. In particular, the
utility's `/v1/device/ink_tank/set_volume`, `set-info`,
`/v1/device/moisture_tank/debug_write` and
`/v1/project/print/start-offline` are unverified routes, not a license to
modify consumables or start jobs.

## App and format boundaries

DT002 0.8.6 exposes UV/grating/rotary/roll/DTF/DTG schemas; DTF roll is hidden.
General 7 mm relief does not apply to texture (3), rotary (5) or roll (1).
Roll canvas length up to 15000 mm is a UI field limit, not a hardware roll
rating. Curing power is 0–100 UI units, not proven watts or percent. These app
constraints do not establish independent print generation.

`.xs` is an editable project ZIP. PRX/PRN are different print-export formats
and still need a documented writer/transport. No print-ready file generator is
claimed.

## Remaining work

1. Project-run pairing, telemetry and the two writes on current O1 firmware.
2. Print-file generation and a safe job pipeline, including PRX/PRN.
3. Job-control and settings acceptance, cartridge/debug authorization and
   recovery on an owner-approved test unit.
4. Factory reset, per-client revocation and certificate-change behavior.
5. Firmware installation, signing/encryption, rollback and power-loss recovery.

The machine-readable implementation contract and all synthetic vectors are in
`device-specs/devices/xtool-o1-omni.yaml`; the owner-facing guide is
`docs/devices/xtool-o1-omni.md`.
