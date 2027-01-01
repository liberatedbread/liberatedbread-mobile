// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Which model of a family a device is, by the number it gives itself, and
//! what that model can do without its vendor.
//!
//! A scan matches a device to a spec by how it answers, and models that answer
//! alike can differ in everything after that: a Roomba of 2025 can answer the
//! older ones' probe and take none of their commands. Only the model number
//! tells them apart, so their specs list the numbers in `device.variants`.

use serde_yaml::Value;

use super::bindings::variant_entries;
use super::types::{name_has_prefix, DeviceSpec};

/// The entry in `device.variants` for the model with this number: the one with
/// the longest `identification.model_prefix` that the number starts with.
pub fn model_entry<'a>(spec: &'a DeviceSpec, number: &str) -> Option<&'a Value> {
    variant_entries(spec)
        .filter_map(|entry| {
            let prefix = entry.get("identification")?.get("model_prefix")?.as_str()?;
            name_has_prefix(number, prefix).then_some((prefix.len(), entry))
        })
        .max_by_key(|(length, _)| *length)
        .map(|(_, entry)| entry)
}

/// The specs that cover the models this one doesn't: every `spec` in
/// `device.variants`, which is the name of a spec's file without its extension.
pub fn other_specs(spec: &DeviceSpec) -> impl Iterator<Item = &str> {
    variant_entries(spec).filter_map(|entry| entry.get("spec")?.as_str())
}

/// What a model can do without its vendor. Its own `local_access` replaces the
/// spec's as a whole, and a model that has none has the spec's.
pub fn local_access<'a>(spec: &'a DeviceSpec, model: &'a Value) -> Option<&'a Value> {
    model
        .get("local_access")
        .or_else(|| spec.extensions.get("local_access"))
}
