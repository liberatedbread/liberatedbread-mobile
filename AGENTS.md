# Agent guide — Liberated Bread Mobile

Guidance for AI coding agents (Claude Code and others) working in this repo.
Humans: see [README.md](README.md) and [CONTRIBUTING.md](CONTRIBUTING.md).

## What this is

A cross-platform **Flutter + Rust** app for discovering and controlling
locally-controllable IoT devices **without the vendor cloud**. It speaks two
transports from one catalogue of YAML device specs:

- **BLE** — GATT scan, connect, read/write, standard SIG profiles.
- **Wi-Fi/LAN** — discovery over mDNS/DNS-SD and SSDP/UPnP, control over HTTP
  and SOAP.

It also programs handheld radios, which are not spec-driven: each radio family
has its own codec in `rust/src/protocol/radio/`, reached over the radio's own
Bluetooth or a **USB serial** programming cable.

It lays out artwork and relief for UV printers, which are not spec-driven
either: `rust/src/uv_art.rs` turns images into colour and height rasters, and
every make of printer extends `UvPrinterController`
(`lib/services/uv/uv_printer_controller.dart`) behind one studio and one
controls screen. All of it is hidden until there is a printer: a eufyMake E1
of the account signed in to, or the simulated ones of mock mode
(`LIBERATED_BREAD_MOCK`). The E1 is **the one device here that can be driven
through a vendor's cloud**, and only as a fallback: `openE1Link`
(`lib/services/uv/e1_link.dart`) tries the printer's own network first
(`E1LocalLink`, over `PpppLink` and `rust/src/protocol/pppp.rs`), and the
screen says which way it went. `docs/BACKLOG.md` has what the local way does
not do yet.

Flutter owns the UI, transports, and permissions; the Rust core
(`rust/src/`, wired via `flutter_rust_bridge`) owns all protocol logic — spec
parsing, byte codecs, BLE profiles, and rendering the HTTP/SOAP requests that
drive Wi-Fi devices. Both transports run through the same spec-driven pipeline,
so a change that only touches one transport should still leave the other whole.

**One deliberate exception: desktop serial ports live in Rust.** On Linux,
macOS and Windows, `rust/src/serial.rs` (bridged by `rust/src/api/serial_api.rs`) opens,
reads and writes ports through the `serialport` crate — the way to a port there
without an LGPL library. libserialport, the usual Dart route, is LGPL-3.0, with
its obligation to let users relink the app against a modified copy;
`serialport` is MPL-2.0, whose copyleft covers only its own files. It is a
transport and nothing more: the radio conversation stays in the Dart
programmer, sending frames `radio_api` computes, exactly as over BLE. Android's
serial path is Dart (`usb_serial`, over the USB host stack), and iOS has none.
Don't move either "back" to match the rule above.

## Setup

- **Local:** `./scripts/setup.sh` (Linux/macOS) installs Flutter, Rust, FRB
  codegen, and the platform toolchains. Windows has no setup script: see
  "Desktop targets" in [docs/BUILD_AND_TEST.md](docs/BUILD_AND_TEST.md).
- **Claude Code on the web:** `.claude/hooks/session-start.sh` provisions the
  session automatically (Flutter + host Rust always; Linux-desktop deps and the
  Android SDK/emulator when the machine can use them). Toolchain versions are
  read from `.github/workflows/ci.yml` by `scripts/ci-versions.sh` — never pin
  them here.

## Targets

Android, iOS and Linux are what the app is built around and what CI covers in
depth. **macOS and Windows are side-by-side desktops**: committed, built and
launch-smoked in CI (`macos-desktop`, `windows-desktop`), never released.
`macos-desktop` only runs by hand (Actions → CI → Run workflow) because macOS
runners are scarce, and `windows-desktop` runs on PRs only when
`scripts/ci-changes.sh` says the change can reach it.
Don't trade anything on the three main targets for them. Windows has **no
BLE** — the pinned BSD `flutter_blue_plus` has no Windows backend, so
`bleServiceProvider` hands out `UnsupportedBleService` there — but keeps
Wi-Fi/LAN, USB serial and mock mode. Neither can be built from Linux; a change
to `macos/`, `windows/` or `rust_builder/{macos,windows}` is only proven by
those two CI jobs, so dispatch the workflow by hand for a `macos/` change.

## Build, test, lint

```bash
./scripts/test.sh          # local CI mirror (format, analyze, flutter test, clippy)
flutter test --exclude-tags=netdisco,live_ble,live_radio,live_wifi,hardware   # Dart unit + widget tests (builds host Rust lib on demand)
cd rust && cargo test      # Rust unit tests
flutter analyze --fatal-infos
cd rust && cargo clippy --all-targets --all-features --locked -- -D warnings
```

Pass `--exclude-tags=netdisco` — as `scripts/test.sh` and CI do (they also
exclude `live_ble,live_radio,live_wifi,hardware`, the real-device suites). The
local-network discovery suites (`@Tags(['netdisco'])`) are only *declared* in
`dart_test.yaml`, not skipped by default, so a bare `flutter test` runs them;
they bind ports 5353/1900 and wait real seconds for real datagrams, and fail on
a machine already running avahi/systemd-resolved. Run them deliberately, on
their own, backed by the stdlib responder `scripts/net_virtual_device.py`:

```bash
./scripts/ci-netdisco-tests.sh          # what CI's Local-network discovery job runs
```

Testing devices without hardware (fakes, mock mode, emulated BLE peripherals,
virtual BlueZ, and the network responder) is documented in
[CONTRIBUTING.md](CONTRIBUTING.md#testing-ble-without-hardware). Tests are not
optional here — they're a feature.

## Getting a PR to green

When asked to get a PR to green, **it is OK to skip the iOS build when macOS
runners are short**: if `ios-build` is still queued with no runner once every
other check has passed, treat the PR as green and say in the PR that iOS did
not run. That covers a job that never started, not one that ran and failed: an
iOS failure is still a failure. Never edit the workflow or its path filter to
skip it.

## Load-bearing rules

- **Never edit `vendor/protocol-specs/`.** It is a git subtree vendored
  unmodified from
  [liberatedbread-protocol-specs](https://github.com/liberatedbread/liberatedbread-protocol-specs).
  Edits are invisible upstream and CI fails the PR. To change a spec, open a PR
  against that repo, then refresh here with `./scripts/update-specs.sh`.
  **Committed refreshes come from upstream `main` only.** Upstream squash-merges
  its PRs, so a PR-branch tip vanishes the moment it merges — a subtree pulled
  from one records a `git-subtree-split` that dangles, every later pull
  degrades into a full-tree squash, and (this happened) the vendored catalogue
  quietly stops corresponding to anything upstream can name. Iterating on a
  spec and the app together, refresh from your local checkout — that path is
  for UNCOMMITTED iteration:
  `./scripts/update-specs.sh my-branch --from ../liberatedbread-protocol-specs`,
  then re-pull `main` once the spec PR lands and commit that.
  Upstream tracks its glyph artwork (`glyphs/**`) in Git LFS; a plain clone or
  subtree pull carries 3-line pointer files, which is the intended state here —
  the app bundles the YAML, not the artwork. If a local `git lfs` install
  starts failing the pull's checkout, `git lfs install --local --skip-smudge`.
  Upstream's `device-specs/index.json` — the list the app's loader reads — is
  built by upstream CI *after* a spec merges, some 15 minutes later. The script
  refuses a commit whose index has not caught up, before merging anything; wait
  for upstream's "rebuild device-specs/index.json" commit and run it again. A
  local checkout's index never names the spec you are writing, so there the
  script rebuilds it from the vendored specs instead (`--rebuild-index` forces
  that for any source), leaving it
  uncommitted on purpose: it is local state, and committing it would put the
  next subtree pull back into conflict on a generated file. Needs a python3
  with `pyyaml` + `jsonschema`; nothing else here does.
- **Never hand-edit generated FRB bindings** (`lib/src/rust/**`,
  `rust/src/frb_generated.rs`). Regenerate with
  `./scripts/generate-bindings.sh` after changing `rust/src/api/**`, not a bare
  `flutter_rust_bridge_codegen generate`: its output varies with the rustc version,
  which leaves diffs that block the next `git pull`. CI fails if the bindings
  are out of sync.
- **After changing `rust/Cargo.lock`**, run
  `python3 scripts/regen-rust-licenses.py`: the in-app licence page lists the
  linked crates from a generated file, and a test fails when it is out of date.
- **Keep both transports in mind.** BLE lives in `*ble_service.dart` /
  `rust/src/protocol/profiles/`; Wi-Fi lives in `*network_scan_service.dart`,
  `*_control_service.dart` (HTTP/SOAP), and `rust/src/protocol/{http,soap}.rs`.
  Radios live in `rust/src/protocol/radio/` (codecs), `*_programmer.dart`
  (sessions: serial, and the radio's own BLE in `baofeng_ble_programmer.dart`,
  all implementing `RadioProgrammer`) and `*serial_port_service.dart` (cables).
  Bluetooth Classic serial devices live in `rust/src/protocol/rfcomm.rs` (what
  a spec says) and `*classic_link_service.dart` (sockets, Android and Linux).
- **Nothing about one make of UV printer goes in the screens.** A driver
  extends `UvPrinterController`: it declares what its printer has (beds,
  layers, options, tasks, calibrations), `report`s how it is and `send`s what
  it is told. The screens draw what is declared, and the base class holds back
  what makes no sense yet, so neither is a driver's to work out. Adding the
  driver's printers to `uvPrintersProvider` is what makes the feature appear.
  They are made and disposed of in a provider of the driver's own
  (`e1PrintersProvider`), so that a change to one make leaves the rest alone.
- **A non-standard encryption scheme changes the iOS export-compliance
  filing.** `ios/Runner/Info.plist` sets `ITSAppUsesNonExemptEncryption = false`,
  which holds only while the app uses *standard, published* algorithms. Before merging a cipher, KDF or key agreement
  that is proprietary or unpublished — adopted by no standards body (IETF,
  IEEE, ITU, NIST…) and published nowhere else, a vendor's secret cipher
  included —
  update the vendor settings per
  [docs/APP_STORE_SUBMISSION.md](docs/APP_STORE_SUBMISSION.md) Step 6 and say
  so in the PR. A vendor's XOR obfuscation, or its own arrangement of
  published primitives, is covered by the decision recorded there: add its
  row to that step's table, naming the published algorithm.
- Bundled specs are discovered from the subtree's `device-specs/index.json`,
  not a list in Dart: adding a device is a spec refresh, never a Dart edit.
  `rust/tests/vendored_assets.rs` fails if `device_spec_provider.dart` names a
  spec file directly (the example bulb is the one permitted fallback literal).
- **A spec refresh must not need a test edit.** A check that sweeps the whole
  catalogue fails only when the app would do something *wrong* with a spec: not
  load it, claim another device, send a request off the device. A spec
  describing something the app does not support yet is not a failure and gets no
  hand-kept exception list; add it to the report instead
  (`rust/examples/spec_coverage/gaps.rs`, printed by
  `./scripts/spec_coverage.sh`).
- Follow existing style: `dart format` / `cargo fmt`, lines ~80 cols, and keep
  `clippy -- -D warnings` clean.

## More

- [docs/BUILD_AND_TEST.md](docs/BUILD_AND_TEST.md) — build/run/test guide
- [docs/RELEASE.md](docs/RELEASE.md) — releasing: build store artifacts with
  `./scripts/release.sh`, which stamps `git describe` into
  `AppConstants.appVersion`; [docs/APP_STORE_SUBMISSION.md](docs/APP_STORE_SUBMISSION.md)
  is the Apple-side runbook
- [docs/WALKTHROUGH.md](docs/WALKTHROUGH.md) — E2E architecture + spec format
- [docs/ios-from-linux.md](docs/ios-from-linux.md) — iPhone workflows from Linux
- [SPECS_TO_FIX.md](SPECS_TO_FIX.md) — problems whose fix is upstream in the
  vendored spec catalogue; never patched here
- [docs/GROUP_CONTROL_AND_VOICE.md](docs/GROUP_CONTROL_AND_VOICE.md) — design
  note: group ops across both transports, and a Siri/Shortcuts surface
- [docs/LINUX_DIRECT_ATT.md](docs/LINUX_DIRECT_ATT.md) — the Linux raw-ATT
  path for peripherals bluetoothd cannot enumerate, and how to delete it
