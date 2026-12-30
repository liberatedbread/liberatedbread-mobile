// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Built-in controllers for standard Bluetooth SIG profiles.
//!
//! These profiles have well-known UUIDs and data formats defined by the
//! Bluetooth specification, so they don't need YAML device specs.

mod audio;
pub mod automation_io;
pub mod battery;
mod cgm;
pub mod device_info;
pub mod sig;
mod simple;

use std::borrow::Cow;
use std::collections::HashMap;

use super::traits::DeviceProtocol;
use super::EncodedFrame;
use crate::error::ProtocolError;

/// The standard Bluetooth base UUID suffix.
/// 16-bit UUIDs are expanded to 128-bit as: 0000XXXX-0000-1000-8000-00805f9b34fb
const BT_BASE_UUID_SUFFIX: &str = "-0000-1000-8000-00805f9b34fb";

/// Build a full 128-bit UUID from a short hex form (e.g. "180f").
fn full_uuid(short: &str) -> String {
    format!("0000{short}{BT_BASE_UUID_SUFFIX}")
}

/// A single Device Information Service characteristic definition.
///
/// `field_name` is the decoded-value key used by [`device_info::DeviceInfoProtocol`];
/// `display_name` is the human-readable label for UI rendering.
pub(crate) struct DeviceInfoCharDef {
    pub short_uuid: &'static str,
    pub field_name: &'static str,
    pub display_name: &'static str,
    pub can_notify: bool,
}

pub(crate) const DEVICE_INFO_CHARS: &[DeviceInfoCharDef] = &[
    DeviceInfoCharDef {
        short_uuid: "2a29",
        field_name: "manufacturer_name",
        display_name: "Manufacturer Name",
        can_notify: false,
    },
    DeviceInfoCharDef {
        short_uuid: "2a24",
        field_name: "model_number",
        display_name: "Model Number",
        can_notify: false,
    },
    DeviceInfoCharDef {
        short_uuid: "2a25",
        field_name: "serial_number",
        display_name: "Serial Number",
        can_notify: false,
    },
    DeviceInfoCharDef {
        short_uuid: "2a27",
        field_name: "hardware_revision",
        display_name: "Hardware Revision",
        can_notify: false,
    },
    DeviceInfoCharDef {
        short_uuid: "2a26",
        field_name: "firmware_revision",
        display_name: "Firmware Revision",
        can_notify: false,
    },
    DeviceInfoCharDef {
        short_uuid: "2a28",
        field_name: "software_revision",
        display_name: "Software Revision",
        can_notify: false,
    },
    DeviceInfoCharDef {
        short_uuid: "2a23",
        field_name: "system_id",
        display_name: "System ID",
        can_notify: false,
    },
];

/// Known standard Bluetooth profiles.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StandardProfile {
    /// Battery Service (0x180F)
    BatteryService,
    /// Device Information Service (0x180A)
    DeviceInformation,
    /// Any other service [`sig::SERVICES`] describes.
    Sig(&'static sig::ServiceDef),
}

impl StandardProfile {
    /// Human-readable name for the profile.
    pub fn name(self) -> &'static str {
        match self {
            StandardProfile::BatteryService => "Battery Service",
            StandardProfile::DeviceInformation => "Device Information",
            StandardProfile::Sig(def) => def.name,
        }
    }

    /// The standard 16-bit short UUID for this profile's service.
    pub fn short_uuid(self) -> &'static str {
        match self {
            StandardProfile::BatteryService => "180f",
            StandardProfile::DeviceInformation => "180a",
            StandardProfile::Sig(def) => def.uuid,
        }
    }

    /// Create a protocol controller for this profile.
    pub fn create_protocol(self) -> Box<dyn DeviceProtocol> {
        match self {
            StandardProfile::BatteryService => Box::new(battery::BatteryServiceProtocol::new()),
            StandardProfile::DeviceInformation => Box::new(device_info::DeviceInfoProtocol::new()),
            StandardProfile::Sig(def) => Box::new(sig::SigServiceProtocol(def)),
        }
    }

    /// The commands a characteristic of this profile takes.
    pub fn commands(self, char_uuid: &str) -> &'static [sig::CommandDef] {
        let StandardProfile::Sig(def) = self else {
            return &[];
        };
        def.characteristic(char_uuid).map_or(&[], |c| c.commands)
    }

    /// The characteristic to read before a command to `char_uuid`, in full:
    /// see [`sig::SigServiceProtocol::needs`].
    pub fn needs(self, char_uuid: &str) -> Option<String> {
        let StandardProfile::Sig(def) = self else {
            return None;
        };
        sig::SigServiceProtocol(def).needs(char_uuid).map(full_uuid)
    }

    /// See [`sig::SigServiceProtocol::exchange`].
    pub fn exchange(
        self,
        char_uuid: &str,
        command: &str,
        params: &HashMap<String, f64>,
        state: Option<&[u8]>,
    ) -> Result<Option<EncodedFrame>, ProtocolError> {
        match self {
            StandardProfile::Sig(def) => {
                sig::SigServiceProtocol(def).exchange(char_uuid, command, params, state)
            }
            _ => Ok(None),
        }
    }

    /// Characteristic metadata for this profile (uuid, name, can_read, can_write, can_notify).
    pub fn characteristics(self) -> Vec<ProfileCharacteristicInfo> {
        match self {
            StandardProfile::BatteryService => vec![
                ProfileCharacteristicInfo {
                    uuid: full_uuid("2a19"),
                    name: "Battery Level".to_string(),
                    can_read: true,
                    can_write: false,
                    can_notify: true,
                },
                ProfileCharacteristicInfo {
                    uuid: full_uuid("2bed"),
                    name: "Battery Status".to_string(),
                    can_read: true,
                    can_write: false,
                    can_notify: true,
                },
            ],
            StandardProfile::DeviceInformation => DEVICE_INFO_CHARS
                .iter()
                .map(|def| ProfileCharacteristicInfo {
                    uuid: full_uuid(def.short_uuid),
                    name: def.display_name.to_string(),
                    can_read: true,
                    can_write: false,
                    can_notify: def.can_notify,
                })
                .collect(),
            StandardProfile::Sig(def) => def
                .characteristics
                .iter()
                .map(|c| ProfileCharacteristicInfo {
                    uuid: full_uuid(c.uuid),
                    name: c.name.to_string(),
                    can_read: c.can_read,
                    can_write: !c.commands.is_empty(),
                    can_notify: c.can_notify,
                })
                .collect(),
        }
    }
}

/// Metadata about a characteristic within a standard profile.
#[derive(Debug, Clone)]
pub struct ProfileCharacteristicInfo {
    pub uuid: String,
    pub name: String,
    pub can_read: bool,
    pub can_write: bool,
    pub can_notify: bool,
}

/// The profiles with a module of their own; [`sig::SERVICES`] has the rest.
const ALL_PROFILES: &[StandardProfile] = &[
    StandardProfile::BatteryService,
    StandardProfile::DeviceInformation,
];

/// Look up a standard profile by service UUID.
///
/// Accepts both 16-bit short UUIDs ("180f") and full 128-bit UUIDs
/// ("0000180f-0000-1000-8000-00805f9b34fb"). Case-insensitive.
pub fn lookup(service_uuid: &str) -> Option<StandardProfile> {
    let normalized = normalize_uuid(service_uuid);
    ALL_PROFILES
        .iter()
        .find(|p| p.short_uuid() == normalized)
        .copied()
        .or_else(|| sig::service(&normalized).map(StandardProfile::Sig))
}

/// Strip leading zeros from a borrowed string slice, keeping at least one
/// character. Returns the borrowed slice when no zeros need stripping.
fn strip_leading_zeros(s: &str) -> &str {
    let trimmed = s.trim_start_matches('0');
    if trimmed.is_empty() {
        "0"
    } else {
        trimmed
    }
}

/// Normalize a UUID to its short hex form for comparison.
///
/// Borrowed return on the fast path (input already lowercase short UUID
/// with no leading zeros); allocates only when the input is the full
/// 128-bit form, has uppercase hex digits, or has leading zeros to strip.
///
/// - "180f" → "180f"  (borrowed)
/// - "0000180F-0000-1000-8000-00805F9B34FB" → "180f"  (allocated)
/// - "0000180f-0000-1000-8000-00805f9b34fb" → "180f"  (allocated)
/// - "000000f0-0000-1000-8000-00805f9b34fb" → "f0"  (allocated)
pub(crate) fn normalize_uuid(uuid: &str) -> Cow<'_, str> {
    // Fast path: short, all ASCII lowercase hex, no leading zeros.
    if uuid.len() <= 8
        && !uuid.contains('-')
        && uuid
            .bytes()
            .all(|b| b.is_ascii_digit() || matches!(b, b'a'..=b'f'))
        && !(uuid.len() > 1 && uuid.starts_with('0'))
    {
        return Cow::Borrowed(uuid);
    }

    let lower = uuid.to_ascii_lowercase();

    if let Some(prefix) = lower.strip_suffix(BT_BASE_UUID_SUFFIX) {
        Cow::Owned(strip_leading_zeros(prefix).to_string())
    } else if lower.len() <= 8 && !lower.contains('-') {
        Cow::Owned(strip_leading_zeros(&lower).to_string())
    } else {
        Cow::Owned(lower)
    }
}

/// Services nearly every BLE peripheral exposes whatever it is — GAP, GATT,
/// Device Information, Battery — in [`normalize_uuid`] form.
///
/// A spec declaring one says nothing about which device this is, so the
/// matcher reports it and never admits on it (`match_axes`), and Dart's
/// `_infrastructureServices` (lib/providers/device_spec_match_provider.dart)
/// leaves the same four out of a GATT fingerprint. `vendored_assets.rs`
/// holds the two lists equal.
pub const INFRASTRUCTURE_SERVICE_UUIDS: &[&str] = &["1800", "1801", "180a", "180f"];

/// Whether `uuid` is one of [`INFRASTRUCTURE_SERVICE_UUIDS`], in any spelling.
pub(crate) fn is_infrastructure_service(uuid: &str) -> bool {
    INFRASTRUCTURE_SERVICE_UUIDS.contains(&normalize_uuid(uuid).as_ref())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalize_short_uuid() {
        assert_eq!(normalize_uuid("180f"), "180f");
        assert_eq!(normalize_uuid("180F"), "180f");
        assert_eq!(normalize_uuid("2A19"), "2a19");
    }

    #[test]
    fn normalize_short_lowercase_uuid_returns_borrowed() {
        // Already-normalized input shouldn't allocate.
        assert!(matches!(normalize_uuid("180f"), Cow::Borrowed(_)));
        assert!(matches!(normalize_uuid("2a19"), Cow::Borrowed(_)));
        assert!(matches!(normalize_uuid("f0"), Cow::Borrowed(_)));
    }

    #[test]
    fn normalize_uppercase_or_long_uuid_returns_owned() {
        // Anything that needs case-folding or zero-stripping allocates.
        assert!(matches!(normalize_uuid("180F"), Cow::Owned(_)));
        assert!(matches!(normalize_uuid("0000180f"), Cow::Owned(_)));
        assert!(matches!(
            normalize_uuid("0000180f-0000-1000-8000-00805f9b34fb"),
            Cow::Owned(_)
        ));
    }

    #[test]
    fn normalize_short_uuid_with_leading_zeros() {
        // "0000180f" (8-char short form) should normalize to "180f"
        assert_eq!(normalize_uuid("0000180f"), "180f");
        // Edge case: UUID where meaningful part starts with 0
        assert_eq!(normalize_uuid("00f0"), "f0");
        // All zeros should return "0", not empty string
        assert_eq!(normalize_uuid("0000"), "0");
    }

    #[test]
    fn normalize_full_uuid_with_leading_zeros_in_short_part() {
        // UUID "000000f0-..." should normalize to "f0", not ""
        assert_eq!(normalize_uuid("000000f0-0000-1000-8000-00805f9b34fb"), "f0");
        // All-zero short part
        assert_eq!(normalize_uuid("00000000-0000-1000-8000-00805f9b34fb"), "0");
    }

    #[test]
    fn normalize_full_uuid() {
        assert_eq!(
            normalize_uuid("0000180f-0000-1000-8000-00805f9b34fb"),
            "180f"
        );
        assert_eq!(
            normalize_uuid("0000180A-0000-1000-8000-00805F9B34FB"),
            "180a"
        );
        assert_eq!(
            normalize_uuid("00002A19-0000-1000-8000-00805F9B34FB"),
            "2a19"
        );
    }

    #[test]
    fn lookup_battery_service() {
        assert_eq!(lookup("180f"), Some(StandardProfile::BatteryService));
        assert_eq!(
            lookup("0000180f-0000-1000-8000-00805f9b34fb"),
            Some(StandardProfile::BatteryService)
        );
        assert_eq!(
            lookup("0000180F-0000-1000-8000-00805F9B34FB"),
            Some(StandardProfile::BatteryService)
        );
    }

    #[test]
    fn lookup_device_info() {
        assert_eq!(lookup("180a"), Some(StandardProfile::DeviceInformation));
        assert_eq!(
            lookup("0000180a-0000-1000-8000-00805f9b34fb"),
            Some(StandardProfile::DeviceInformation)
        );
    }

    #[test]
    fn lookup_unknown_service() {
        assert_eq!(lookup("fff0"), None);
        assert_eq!(lookup("0000fff0-0000-1000-8000-00805f9b34fb"), None);
    }

    #[test]
    fn profile_names() {
        assert_eq!(StandardProfile::BatteryService.name(), "Battery Service");
        assert_eq!(
            StandardProfile::DeviceInformation.name(),
            "Device Information"
        );
    }

    #[test]
    fn profile_characteristics_count() {
        assert_eq!(StandardProfile::BatteryService.characteristics().len(), 2);
        assert_eq!(
            StandardProfile::DeviceInformation.characteristics().len(),
            7
        );
    }
}
