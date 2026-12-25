# CLAUDE.md

The full agent guide for this repo lives in **[AGENTS.md](AGENTS.md)** — read it
first. It covers the project's two transports (BLE and Wi-Fi/LAN), setup, and
the build/test/lint commands.

The rules most likely to bite if skipped:

- **Never edit `vendor/protocol-specs/`** — it's a git subtree; edit specs
  upstream and refresh with `./scripts/update-specs.sh`.
- **Never hand-edit generated FRB bindings** (`lib/src/rust/**`,
  `rust/src/frb_generated.rs`) — regenerate with
  `./scripts/generate-bindings.sh`, not a bare `flutter_rust_bridge_codegen generate`.
- Mirror CI before you're done: `./scripts/test.sh`. Running `flutter test`
  directly, pass `--exclude-tags=netdisco` (as `test.sh` and CI do) — the
  local-network discovery suites are declared but not skipped by default and
  bind ports 5353/1900. Run them with `./scripts/ci-netdisco-tests.sh` when you
  touch the Wi-Fi path.
