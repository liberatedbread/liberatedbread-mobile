# Contributing to Liberated Bread Protocol Specs

First off -- thanks for wanting to help keep IoT devices alive!

## Documenting a New Device

The most valuable contribution. If you have an abandoned IoT device:

1. Copy `docs/devices/_template.md` to `docs/devices/your-device-name.md`
2. Fill in as much as you can -- partial documentation is still valuable
3. Add the page to `docs/devices/index.md` and to the nav in `mkdocs.yml`
4. If you can, add the machine-readable spec in `device-specs/devices/`.
   [AGENTS.md](AGENTS.md) describes the format and the clean-room rules
5. Open a PR with your findings

## Style Guide

- Use the device documentation template for consistency
- Include hex dumps and protocol byte layouts where possible
- Reference specific BLE UUIDs, HTTP endpoints, or MQTT topics
- Credit any existing research you're building on
- Put human reference material in top-level `helpful_urls` and
  `helpful_videos` entries. Each entry needs `title` and an HTTP(S) `url`;
  `description` is optional. Do not invent links, and verify that every link
  resolves before adding it.

## Code Contributions

1. Fork the repo
2. Create a feature branch
3. Run the checks listed in [AGENTS.md](AGENTS.md)
4. Submit a PR
