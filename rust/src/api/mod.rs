// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

pub mod ble_session_api;
pub mod casambi_api;
pub mod classic_api;
pub mod device_api;
pub mod dohm_api;
pub mod enphase_api;
pub mod eufy_api;
pub mod ferrite_api;
pub mod health_api;
pub mod ht_w01_api;
pub mod hunter_api;
pub mod ipl_api;
pub mod lan_crypto_api;
pub mod mock_api;
pub mod mpid_api;
pub mod philips_air_api;
pub mod pppp_api;
pub mod print_api;
pub mod radio_api;
pub mod readonly_api;
pub mod sdp_api;
pub mod serial_api;
pub mod spec_handle;
pub mod uv_print_api;

/// Runs once, when Dart calls `RustLib.init()` — flutter_rust_bridge's
/// generated `executeRustInitializers` calls every `#[frb(init)]`.
///
/// Without this the core had no logger and only std's default panic hook,
/// both of which write to stderr — which iOS discards. A panic reached Dart
/// as a `PanicException` (FRB catches it) and left no trace in the device
/// console, so the only record of a Rust failure was whatever the Dart
/// caller chose to log. `setup_default_user_utils` routes the `log` macros to
/// os_log on Apple platforms and logcat on Android, and turns
/// `RUST_BACKTRACE` on; the hook below then puts the panic message itself
/// through that logger before handing on to FRB's own hook (which captures
/// the backtrace it attaches to the exception).
#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
    let previous = std::panic::take_hook();
    std::panic::set_hook(Box::new(move |info| {
        log::error!("Rust panic: {info}");
        previous(info);
    }));
}
