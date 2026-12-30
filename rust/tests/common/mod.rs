// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

//! The vendored spec catalogue, for the integration tests.
//!
//! Each file under `tests/` is its own crate and cannot see the library's
//! `test_fixtures`, so this is that module's counterpart: the one place here
//! that knows where `vendor/protocol-specs/device-specs` is and how it is
//! laid out. Pulled in with `mod common;` — a directory, not `common.rs`, so
//! cargo does not build it as a test binary of its own.

// No one test binary uses every helper.
#![allow(dead_code)]

use std::fs;
use std::path::PathBuf;

use liberated_bread_core::spec::parser::parse_device_spec;
use liberated_bread_core::spec::types::DeviceSpec;

/// The repo root: one level above this crate. Every path here hangs off it,
/// derived from the manifest dir (`<repo>/rust`) so the tests are
/// location-independent.
pub fn repo_root() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .expect("rust crate should have a parent repo dir")
        .to_path_buf()
}

/// The real catalogue: one file per device the app can drive.
pub fn devices_dir() -> PathBuf {
    repo_root().join("vendor/protocol-specs/device-specs/devices")
}

/// The bundled spec directories.
///
/// Two of them, because that is how upstream is laid out and the app bundles
/// it verbatim: `devices/` is the real catalogue and `examples/` holds the
/// bulb that mock mode and the widget tests depend on. `pubspec.yaml` lists
/// both.
pub fn assets_dirs() -> Vec<PathBuf> {
    vec![
        devices_dir(),
        repo_root().join("vendor/protocol-specs/device-specs/examples"),
    ]
}

/// The bundled path of one spec by filename.
///
/// The catalogue is split across `devices/` and `examples/`, so a caller that
/// knows only the filename cannot join a single directory any more. Panics
/// rather than returning an Option: every caller here names a spec that is
/// supposed to ship, and "the file moved" is exactly what these tests exist to
/// notice.
pub fn spec_path(file: &str) -> PathBuf {
    assets_dirs()
        .into_iter()
        .map(|dir| dir.join(file))
        .find(|p| p.exists())
        .unwrap_or_else(|| panic!("{file} should be bundled under device-specs/"))
}

/// Every `*.yaml` the app bundles.
pub fn vendored_yaml_paths() -> Vec<PathBuf> {
    let mut paths: Vec<PathBuf> = assets_dirs()
        .into_iter()
        .flat_map(|dir| {
            fs::read_dir(&dir)
                .unwrap_or_else(|e| panic!("{} should exist: {e}", dir.display()))
                .map(|e| e.expect("readable dir entry").path())
        })
        .filter(|p| {
            p.extension()
                .is_some_and(|ext| ext == "yaml" || ext == "yml")
        })
        .collect();
    paths.sort();
    paths
}

/// The text of one bundled spec, by file name (`"ember-mug.yaml"`).
pub fn vendored_yaml(file: &str) -> String {
    let path = spec_path(file);
    fs::read_to_string(&path).unwrap_or_else(|e| panic!("reading {}: {e}", path.display()))
}

/// One bundled spec, parsed. Panics naming the file when it does not parse.
pub fn vendored_spec(file: &str) -> DeviceSpec {
    parse_device_spec(&vendored_yaml(file)).unwrap_or_else(|e| panic!("{file} should parse: {e:?}"))
}
