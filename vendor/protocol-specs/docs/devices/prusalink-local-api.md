# PrusaLink (Prusa MK4 / XL / Mini)

> **Status**: Spec Available (unverified) — active; vendor-documented OpenAPI
> **Protocol**: WiFi
> **Manufacturer**: Prusa Research
> **Manufacturer Status**: Active

## Overview

PrusaLink is Prusa's on-printer web server (MK4, MK3.9, XL, Mini) with a published OpenAPI spec. Local HTTP, no cloud.

PrusaLink also exists as separate host software, typically on a Raspberry Pi, for the MK2.5, MK2.5S, MK3, MK3S and MK3S+. Its port is configurable. This page is about the version built into the printer.

## Protocol Summary

HTTP /api/v1 (info, status, job, storage, transfer, files upload/print/delete) over HTTP Digest (maker + password) or an X-Api-Key header. A legacy OctoPrint-compatible /api/ surface exists for older clients. Prusa's /api/v1 document lists Digest only; the key header is in the legacy document.

See `device-specs/devices/prusalink-local-api.yaml` for the full machine-readable spec.

## References

- <https://github.com/prusa3d/Prusa-Link-Web/blob/master/spec/openapi.yaml>
- <https://github.com/prusa3d/Prusa-Link-Web/blob/master/spec/openapi-legacy.yaml>
