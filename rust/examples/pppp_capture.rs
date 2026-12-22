// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Describe how a device talks over PPPP (`protocol::pppp`), from a packet
//! capture, without repeating what was said.
//!
//!     cargo run --example pppp_capture -- capture.pcapng
//!
//! It is for the eufyMake E1, whose spec has the outline of its handshake and
//! not the bytes. To get a capture with those in it, record in Wireshark on
//! the computer that runs eufyMake's own software, with the printer on the
//! same network and this capture filter, and only then start that software:
//!
//!     udp and host <the printer's address>
//!
//! A key exchange has to begin in the clear, so no key is needed to read that
//! much. What comes out is sizes, headers, and the names of JSON fields with
//! the kind of thing in each: no ids, addresses, keys or other contents. The
//! capture itself has all of those, so keep it to yourself.

use std::process::ExitCode;

#[path = "pppp_capture/describe.rs"]
mod describe;
#[path = "pppp_capture/pcap.rs"]
mod pcap;

fn main() -> ExitCode {
    let Some(path) = std::env::args_os().nth(1) else {
        eprintln!("usage: pppp_capture <capture.pcap or .pcapng>");
        return ExitCode::FAILURE;
    };
    let file = match std::fs::read(&path) {
        Ok(file) => file,
        Err(e) => {
            eprintln!("{}: {e}", path.to_string_lossy());
            return ExitCode::FAILURE;
        }
    };
    let Some(datagrams) = pcap::datagrams(&file) else {
        eprintln!("That is not a pcap or pcapng file.");
        return ExitCode::FAILURE;
    };
    print!("{}", describe::describe(&datagrams));
    ExitCode::SUCCESS
}
