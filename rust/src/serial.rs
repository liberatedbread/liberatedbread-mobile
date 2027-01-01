// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Serial ports on the desktop: the one transport in the Rust core.
//!
//! AGENTS.md names the exception and why it exists: on Linux, macOS and
//! Windows the way to a serial port without a copyleft runtime library is
//! the `serialport` crate. What stays true of the house split is that nothing
//! here knows what goes over the port. The radio conversation is the Dart
//! programmer's, built from frames `radio_api` computes.
//!
//! Ports are held here and named to Dart by number. A handle Dart could hold
//! directly would be a bridge-opaque type, and a number is simpler to pass,
//! to close, and to reason about: closing drops this registry's reference,
//! and a read still in flight finishes with its own before the port closes.
//!
//! Every function exists on every target so the bindings are the same
//! everywhere; where there is no serial backend they say so.

use std::collections::HashMap;
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::{Arc, Mutex, OnceLock};

/// A port present on this machine.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PortInfo {
    pub path: String,
    pub vendor_id: Option<u16>,
    pub product_id: Option<u16>,
    pub manufacturer: Option<String>,
    pub product: Option<String>,
}

/// What a read produced: everything that arrived, and whether the deadline
/// passed before all of it did.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Read {
    pub data: Vec<u8>,
    pub timed_out: bool,
}

type Shared = Arc<Mutex<imp::Port>>;

fn registry() -> &'static Mutex<HashMap<u32, Shared>> {
    static PORTS: OnceLock<Mutex<HashMap<u32, Shared>>> = OnceLock::new();
    PORTS.get_or_init(Default::default)
}

static NEXT_HANDLE: AtomicU32 = AtomicU32::new(1);

fn unusable() -> anyhow::Error {
    anyhow::anyhow!("the serial port is in an unusable state")
}

fn port(handle: u32) -> anyhow::Result<Shared> {
    registry()
        .lock()
        .map_err(|_| unusable())?
        .get(&handle)
        .cloned()
        .ok_or_else(|| anyhow::anyhow!("the serial port has been closed"))
}

fn with_port<T>(
    handle: u32,
    body: impl FnOnce(&mut imp::Port) -> anyhow::Result<T>,
) -> anyhow::Result<T> {
    let shared = port(handle)?;
    let mut guard = shared.lock().map_err(|_| unusable())?;
    body(&mut guard)
}

/// The USB serial ports present: the ones a programming cable can be.
///
/// Not every serial port the OS enumerates. A desktop Linux box lists 32
/// legacy `/dev/ttyS*` UART nodes whether or not a single one is wired to
/// anything, and the USB tab showed every one of them as a plugged-in cable.
/// A radio programming cable is a USB adapter, so only USB ports are kept
/// (see [is_cable]).
pub fn list() -> anyhow::Result<Vec<PortInfo>> {
    imp::list()
}

/// How the OS says a port is attached: the crate's `SerialPortType`,
/// without the USB details, so [is_cable] can be tested on every target.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[cfg_attr(not(any(target_os = "linux", target_os = "macos")), allow(dead_code))]
enum Link {
    Usb,
    Pci,
    Bluetooth,
    Unknown,
}

/// Whether the port at `path`, attached by `link`, could be a programming
/// cable.
///
/// A USB port always is. A Bluetooth port never is: a paired phone or
/// headset. A port the OS could not classify is kept only when its node is
/// one only a USB serial driver creates, which covers a Linux box whose
/// sysfs did not yield the USB attributes: `ttyUSB*` (FTDI, CH340, CP210x,
/// PL2303 - the chips in programming cables) and `ttyACM*` (CDC-ACM) on
/// Linux, and the macOS driver nodes [is_macos_usb_serial_node] names.
/// Everything else unclassified - `ttyS*`, `ttyHS*`, `ttyAMA*`,
/// `ttyprintk` - is a legacy or on-board UART.
///
/// A PCI port is the motherboard's own UART, with one exception checked
/// first: a macOS USB-serial driver node. On macOS serialport 4.10.1 never
/// reads PCI from anything. Its `port_type` (src/posix/enumerate.rs) looks for
/// an `IOUSBHostInterface` or legacy `IOUSBDevice` parent, then a Bluetooth
/// one, and answers `PciPort` for everything else (the `else` at :481). A
/// driver that hangs its port anywhere else gets reported as PCI. Review
/// found Prolific's and FTDI's own drivers among them, so real PL2303 and
/// FTDI programming cables were dropped. There the node name is the better
/// evidence. On Linux, PCI comes from udev/sysfs and a `ttyS*` really is
/// on-board, so PCI stays a rejection: no Linux node passes the macOS check.
#[cfg_attr(not(any(target_os = "linux", target_os = "macos")), allow(dead_code))]
fn is_cable(path: &str, link: Link) -> bool {
    let node = path.rsplit('/').next().unwrap_or(path);
    match link {
        Link::Usb => true,
        Link::Bluetooth => false,
        Link::Pci => is_macos_usb_serial_node(node),
        Link::Unknown => {
            const LINUX: [&str; 2] = ["ttyUSB", "ttyACM"];
            LINUX.iter().any(|prefix| node.starts_with(prefix)) || is_macos_usb_serial_node(node)
        }
    }
}

/// Whether `node` (a `/dev` entry name) is one a macOS USB-serial driver
/// makes: `usbserial` (Apple's and FTDI's VCP), `usbmodem` (CDC-ACM),
/// `SLAB_USBtoUART` (CP210x), `wchusbserial` (CH34x), `PL2303` (Prolific's
/// own driver, `cu.PL2303-0000101D`, `cu.PL2303G-USBtoUART110`) and `FTDI`
/// (FTDI's DriverKit driver). Only under the `cu.`/`tty.` callout and dial-in
/// prefixes macOS gives every serial node, so a Linux `ttyS*` can never
/// pass. `cu.Bluetooth-Incoming-Port` matches none of them.
#[cfg_attr(not(any(target_os = "linux", target_os = "macos")), allow(dead_code))]
fn is_macos_usb_serial_node(node: &str) -> bool {
    const MACOS: [&str; 6] = [
        "usbserial",
        "usbmodem",
        "SLAB_USBtoUART",
        "wchusbserial",
        "PL2303",
        "FTDI",
    ];
    (node.starts_with("cu.") || node.starts_with("tty."))
        && MACOS.iter().any(|name| node.contains(name))
}

/// Open `path` at `baud_rate`, 8N1, no flow control, DTR and RTS raised.
/// Answers the handle every other call takes.
pub fn open(path: &str, baud_rate: u32) -> anyhow::Result<u32> {
    register(imp::open(path, baud_rate)?)
}

/// Give an open port the handle every other call takes. Apart from [open],
/// only the macOS tests call this: they hold a pseudo-terminal the crate
/// cannot open by path there (see the test module's `pair`).
fn register(port: imp::Port) -> anyhow::Result<u32> {
    let handle = NEXT_HANDLE.fetch_add(1, Ordering::Relaxed);
    registry()
        .lock()
        .map_err(|_| unusable())?
        .insert(handle, Arc::new(Mutex::new(port)));
    Ok(handle)
}

pub fn write(handle: u32, data: &[u8]) -> anyhow::Result<()> {
    with_port(handle, |p| imp::write(p, data))
}

/// Read exactly `len` bytes, giving up after `timeout_ms`.
pub fn read_exact(handle: u32, len: usize, timeout_ms: u32) -> anyhow::Result<Read> {
    with_port(handle, |p| imp::read_exact(p, len, timeout_ms))
}

/// Read whatever has arrived, up to `max` bytes, waiting up to `timeout_ms`
/// for the first of them. Nothing by then is an empty read, not an error.
pub fn read_available(handle: u32, max: usize, timeout_ms: u32) -> anyhow::Result<Vec<u8>> {
    let first = read_exact(handle, 1, timeout_ms)?;
    if first.timed_out || max <= 1 {
        return Ok(first.data);
    }
    let waiting = with_port(handle, imp::waiting)?.min(max - 1);
    let mut data = first.data;
    data.extend(read_exact(handle, waiting, 50)?.data);
    Ok(data)
}

/// Forget anything received and not yet read.
pub fn discard_input(handle: u32) -> anyhow::Result<()> {
    with_port(handle, imp::discard_input)
}

/// Close the port. Closing one already closed, or never opened, is harmless.
pub fn close(handle: u32) -> anyhow::Result<()> {
    registry().lock().map_err(|_| unusable())?.remove(&handle);
    Ok(())
}

// Windows rides the same module: the crate hides CreateFile/COMMTIMEOUTS
// behind the same trait, a port is named `COM3` where the others have a
// /dev path, and a read that times out there is a TimedOut error like the
// others', never the zero-length read [fill] takes for a hangup.
#[cfg(any(target_os = "linux", target_os = "macos", target_os = "windows"))]
mod imp {
    use super::{is_cable, Link, PortInfo, Read};
    use serialport::{
        ClearBuffer, DataBits, FlowControl, Parity, SerialPort, SerialPortType, StopBits,
    };
    use std::io::{ErrorKind, Write as _};
    use std::time::{Duration, Instant};

    pub struct Port(Box<dyn SerialPort>);

    /// How long one underlying read may block before the deadline is
    /// checked again.
    const POLL: Duration = Duration::from_millis(50);

    pub fn list() -> anyhow::Result<Vec<PortInfo>> {
        // Without libudev the crate enumerates sysfs, and panics if it is
        // not there — a container, a sandbox. No sysfs means no ports.
        #[cfg(target_os = "linux")]
        if !std::path::Path::new("/sys/class/tty").is_dir() {
            return Ok(Vec::new());
        }
        Ok(serialport::available_ports()?
            .into_iter()
            .filter(|port| {
                let link = match port.port_type {
                    SerialPortType::UsbPort(_) => Link::Usb,
                    SerialPortType::PciPort => Link::Pci,
                    SerialPortType::BluetoothPort => Link::Bluetooth,
                    SerialPortType::Unknown => Link::Unknown,
                };
                is_cable(&port.port_name, link)
            })
            .map(|port| match port.port_type {
                SerialPortType::UsbPort(usb) => PortInfo {
                    path: port.port_name,
                    vendor_id: Some(usb.vid),
                    product_id: Some(usb.pid),
                    manufacturer: usb.manufacturer,
                    product: usb.product,
                },
                _ => PortInfo {
                    path: port.port_name,
                    vendor_id: None,
                    product_id: None,
                    manufacturer: None,
                    product: None,
                },
            })
            .collect())
    }

    pub fn open(path: &str, baud_rate: u32) -> anyhow::Result<Port> {
        let mut port = serialport::new(path, baud_rate)
            .data_bits(DataBits::Eight)
            .parity(Parity::None)
            .stop_bits(StopBits::One)
            .flow_control(FlowControl::None)
            .timeout(POLL)
            .open()?;
        // Many programming cables power their level shifter from these
        // lines. Not every adapter has them, so a refusal is not an error.
        let _ = port.write_data_terminal_ready(true);
        let _ = port.write_request_to_send(true);
        Ok(Port(port))
    }

    /// A port the tests opened themselves, wrapped as [open] would have.
    /// Only the macOS tests need it (see the test module's `pair`); on
    /// Linux it would be dead code, which clippy refuses.
    #[cfg(all(test, target_os = "macos"))]
    pub fn from_tty(port: serialport::TTYPort) -> Port {
        Port(Box::new(port))
    }

    /// How long a write may wait for the port to accept bytes. A read leaves
    /// the shared timeout at the remainder of its own deadline, often a
    /// millisecond, and the next write then failed partway through.
    const WRITE_TIMEOUT: Duration = Duration::from_secs(5);

    pub fn write(port: &mut Port, data: &[u8]) -> anyhow::Result<()> {
        port.0.set_timeout(WRITE_TIMEOUT)?;
        port.0.write_all(data)?;
        port.0.flush()?;
        Ok(())
    }

    pub fn read_exact(port: &mut Port, len: usize, timeout_ms: u32) -> anyhow::Result<Read> {
        let deadline = Instant::now() + Duration::from_millis(timeout_ms as u64);
        fill(&mut port.0, len, deadline)
    }

    /// What [fill] reads from: a reader whose every read gives up after a
    /// timeout it is told. A port, or in the tests a scripted one.
    pub trait TimedRead: std::io::Read {
        fn set_read_timeout(&mut self, timeout: Duration) -> anyhow::Result<()>;
    }

    impl TimedRead for Box<dyn SerialPort> {
        fn set_read_timeout(&mut self, timeout: Duration) -> anyhow::Result<()> {
            Ok(self.set_timeout(timeout)?)
        }
    }

    /// [read_exact]'s loop: `len` bytes from `reader`, or what arrived by
    /// `deadline`.
    pub fn fill<R: TimedRead + ?Sized>(
        reader: &mut R,
        len: usize,
        deadline: Instant,
    ) -> anyhow::Result<Read> {
        let mut data = vec![0u8; len];
        let mut filled = 0;
        while filled < len {
            let now = Instant::now();
            if now >= deadline {
                data.truncate(filled);
                return Ok(Read {
                    data,
                    timed_out: true,
                });
            }
            reader.set_read_timeout((deadline - now).min(POLL))?;
            match reader.read(&mut data[filled..]) {
                // A read that asked for bytes and got none is the end of the
                // file: the port has gone (a tty hung up when its cable is
                // pulled), and nothing more will ever arrive. Counted as
                // progress it ran this loop flat out, a core at 100%, until
                // the deadline, and then passed for a slow radio. An error
                // reaches Dart as a failed read, which a write in progress
                // reports as one that may have left the radio half written,
                // as it does a failed write. (serialport 4 already turns a
                // hangup poll() reports into BrokenPipe; this is the driver
                // that says readable and then reads nothing.)
                Ok(0) => {
                    return Err(std::io::Error::new(
                        ErrorKind::UnexpectedEof,
                        format!("the serial port closed after {filled} of {len} bytes"),
                    )
                    .into())
                }
                Ok(n) => filled += n,
                Err(e) if matches!(e.kind(), ErrorKind::TimedOut | ErrorKind::Interrupted) => {}
                Err(e) => return Err(e.into()),
            }
        }
        Ok(Read {
            data,
            timed_out: false,
        })
    }

    /// How many bytes have arrived and not been read.
    pub fn waiting(port: &mut Port) -> anyhow::Result<usize> {
        Ok(port.0.bytes_to_read()? as usize)
    }

    pub fn discard_input(port: &mut Port) -> anyhow::Result<()> {
        port.0.clear(ClearBuffer::Input)?;
        Ok(())
    }
}

#[cfg(not(any(target_os = "linux", target_os = "macos", target_os = "windows")))]
mod imp {
    use super::{PortInfo, Read};

    /// Never constructed: [open] refuses first.
    pub struct Port;

    fn unsupported<T>() -> anyhow::Result<T> {
        anyhow::bail!("this platform has no serial ports the app can open")
    }

    pub fn list() -> anyhow::Result<Vec<PortInfo>> {
        Ok(Vec::new())
    }

    pub fn open(_path: &str, _baud_rate: u32) -> anyhow::Result<Port> {
        unsupported()
    }

    pub fn write(_port: &mut Port, _data: &[u8]) -> anyhow::Result<()> {
        unsupported()
    }

    pub fn read_exact(_port: &mut Port, _len: usize, _timeout_ms: u32) -> anyhow::Result<Read> {
        unsupported()
    }

    pub fn waiting(_port: &mut Port) -> anyhow::Result<usize> {
        unsupported()
    }

    pub fn discard_input(_port: &mut Port) -> anyhow::Result<()> {
        unsupported()
    }
}

#[cfg(test)]
mod cable_tests {
    use super::{is_cable, Link};

    #[test]
    fn legacy_uarts_are_not_cables() {
        // The QA box: 32 /dev/ttyS* nodes, no serial hardware, and the USB
        // tab said "32 cables plugged in".
        for path in [
            "/dev/ttyS0",
            "/dev/ttyS31",
            "/dev/ttyHS0",
            "/dev/ttyAMA0",
            "/dev/ttyprintk",
        ] {
            assert!(!is_cable(path, Link::Unknown), "{path}");
        }
        assert!(!is_cable("/dev/ttyS4", Link::Pci));
    }

    #[test]
    fn a_usb_port_is_a_cable_whatever_its_name() {
        assert!(is_cable("/dev/ttyUSB0", Link::Usb));
        assert!(is_cable("/dev/cu.usbserial-110", Link::Usb));
        assert!(is_cable("/dev/odd-name", Link::Usb));
    }

    #[test]
    fn usb_serial_nodes_count_even_unclassified() {
        // sysfs without the USB attributes still names the driver's node.
        for path in [
            "/dev/ttyUSB0",
            "/dev/ttyACM1",
            "/dev/cu.usbserial-A10KZ",
            "/dev/tty.usbmodem14101",
            "/dev/cu.SLAB_USBtoUART",
            "/dev/cu.wchusbserial1420",
            "/dev/cu.PL2303-0000101D",
            "/dev/cu.FTDI-A10KZ",
        ] {
            assert!(is_cable(path, Link::Unknown), "{path}");
        }
    }

    #[test]
    fn a_macos_prolific_or_ftdi_cable_counts_even_reported_as_pci() {
        // D4: serialport maps an unrecognised macOS IOKit ancestry to
        // PciPort, and that is where Prolific's and FTDI's own drivers land.
        // Rejecting PCI before reading the name dropped real cables.
        for path in [
            "/dev/cu.PL2303-0000101D",
            "/dev/tty.PL2303G-USBtoUART110",
            "/dev/cu.FTDI-A10KZ",
            "/dev/cu.usbserial-A10KZ",
        ] {
            assert!(is_cable(path, Link::Pci), "{path}");
            assert!(is_cable(path, Link::Unknown), "{path}");
        }
    }

    #[test]
    fn pci_without_a_usb_serial_name_is_still_not_a_cable() {
        // The name fallback must not re-admit the on-board UARTs, nor a
        // Bluetooth node that came back PCI.
        for path in [
            "/dev/ttyS0",
            "/dev/ttyS31",
            "/dev/ttyAMA0",
            "/dev/cu.Bluetooth-Incoming-Port",
            "/dev/cu.debug-console",
            // A Linux node is never a macOS driver node.
            "/dev/ttyUSB0",
        ] {
            assert!(!is_cable(path, Link::Pci), "{path}");
        }
        assert!(!is_cable("/dev/cu.PL2303-0000101D", Link::Bluetooth));
    }

    #[test]
    fn bluetooth_ports_are_not_cables() {
        assert!(!is_cable(
            "/dev/cu.Bluetooth-Incoming-Port",
            Link::Bluetooth
        ));
        assert!(!is_cable("/dev/cu.Bluetooth-Incoming-Port", Link::Unknown));
        assert!(!is_cable("/dev/rfcomm0", Link::Unknown));
    }
}

#[cfg(all(test, any(target_os = "linux", target_os = "macos")))]
mod tests {
    use super::*;
    use serialport::{SerialPort, TTYPort};
    use std::io::{Read as _, Write as _};
    use std::time::{Duration, Instant};

    /// A pseudo-terminal pair: the far end plays the radio, and the near end
    /// is the port under test.
    fn pair() -> (TTYPort, u32) {
        let (mut radio, near) = TTYPort::pair().expect("a pseudo-terminal pair");
        radio.set_timeout(Duration::from_millis(500)).unwrap();
        // Linux: the near end is reopened by path through [open], exactly as
        // a cable would be. The pair's own near end stays open until the
        // path is reopened, so the terminal exists throughout; after that
        // ours is the one in use.
        #[cfg(target_os = "linux")]
        let handle = {
            let path = near.name().expect("the near end has a path");
            let handle = open(&path, 9600).expect("open by path");
            drop(near);
            handle
        };
        // macOS: the crate sets a baud rate with the IOSSIOSPEED ioctl, which
        // a pseudo-terminal answers with ENOTTY ("Not a typewriter"), so
        // [open] cannot reach one by path here — a real cable's tty takes the
        // ioctl. The pair's near end goes into the registry as it is;
        // everything after opening runs the same code on both platforms.
        #[cfg(target_os = "macos")]
        let handle = register(imp::from_tty(near)).expect("register the near end");
        (radio, handle)
    }

    #[test]
    fn a_read_of_what_there_is_takes_it_all_and_no_more() {
        let (mut far, handle) = pair();
        assert!(read_available(handle, 64, 20).unwrap().is_empty());
        far.write_all(b"hello").unwrap();
        far.flush().unwrap();
        let mut got = Vec::new();
        while got.len() < 5 {
            got.extend(read_available(handle, 3, 500).unwrap());
        }
        assert_eq!(got, b"hello");
        close(handle).unwrap();
    }

    #[test]
    fn this_platform_lists_its_ports() {
        assert!(list().is_ok());
    }

    #[test]
    fn what_the_radio_sends_is_read_exactly() {
        let (mut radio, port) = pair();
        radio.write_all(&[1, 2, 3, 4, 5]).unwrap();
        let first = read_exact(port, 3, 1000).unwrap();
        assert_eq!(
            first,
            Read {
                data: vec![1, 2, 3],
                timed_out: false
            }
        );
        assert_eq!(read_exact(port, 2, 1000).unwrap().data, [4, 5]);
        close(port).unwrap();
    }

    #[test]
    fn what_is_written_reaches_the_radio() {
        let (mut radio, port) = pair();
        // The radio reads while we write, not after: [write] drains the
        // port, and on macOS tcdrain on a pseudo-terminal waits until the
        // far end has taken the bytes (a cable's driver drains on its own).
        // The thread hands the far end back rather than dropping it: closed
        // while [write]'s drain was still waiting, it made the drain fail
        // with EIO ("flush failed") -- one run in a few dozen under load.
        let radio = std::thread::spawn(move || {
            let mut got = [0u8; 4];
            radio.read_exact(&mut got).unwrap();
            (got, radio)
        });
        write(port, &[0x53, 0x00, 0x40, 0x40]).unwrap();
        let (got, _radio) = radio.join().unwrap();
        assert_eq!(got, [0x53, 0x00, 0x40, 0x40]);
        close(port).unwrap();
    }

    /// The port has one timeout for both directions, and a read leaves it at
    /// whatever was left before its deadline. A write that had to wait longer
    /// than that for room failed partway through.
    #[cfg(target_os = "linux")]
    #[test]
    fn a_write_waits_for_room_whatever_the_last_read_left() {
        let (mut radio, port) = pair();
        assert!(read_exact(port, 1, 1).unwrap().timed_out);
        let sent: Vec<u8> = (0..64 * 1024).map(|i| (i % 251) as u8).collect();
        let len = sent.len();
        let reader = std::thread::spawn(move || {
            std::thread::sleep(Duration::from_millis(200));
            radio.set_timeout(Duration::from_secs(5)).unwrap();
            let mut got = vec![0u8; len];
            let read = radio.read_exact(&mut got);
            (read.map(|()| got), radio)
        });
        let wrote = write(port, &sent);
        let (got, _radio) = reader.join().unwrap();
        close(port).unwrap();
        wrote.unwrap();
        assert_eq!(got.unwrap(), sent);
    }

    #[test]
    fn a_silent_radio_times_out_with_what_did_arrive() {
        let (mut radio, port) = pair();
        radio.write_all(&[9]).unwrap();
        let started = Instant::now();
        let read = read_exact(port, 4, 200).unwrap();
        assert!(read.timed_out);
        assert_eq!(read.data, [9]);
        let waited = started.elapsed();
        assert!(waited >= Duration::from_millis(150), "{waited:?}");
        assert!(waited < Duration::from_secs(2), "{waited:?}");
        close(port).unwrap();
    }

    /// A reader that gives the answers it was scripted with, then the end
    /// of the file forever -- a tty after its cable is pulled -- counting
    /// every read.
    struct Scripted {
        answers: std::collections::VecDeque<std::io::Result<Vec<u8>>>,
        reads: usize,
    }

    impl Scripted {
        fn new(answers: Vec<std::io::Result<Vec<u8>>>) -> Self {
            Self {
                answers: answers.into(),
                reads: 0,
            }
        }
    }

    impl std::io::Read for Scripted {
        fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
            self.reads += 1;
            match self.answers.pop_front() {
                Some(Ok(bytes)) => {
                    buf[..bytes.len()].copy_from_slice(&bytes);
                    Ok(bytes.len())
                }
                Some(Err(error)) => Err(error),
                None => Ok(0),
            }
        }
    }

    impl imp::TimedRead for Scripted {
        fn set_read_timeout(&mut self, _timeout: Duration) -> anyhow::Result<()> {
            Ok(())
        }
    }

    #[test]
    fn a_port_at_end_of_file_is_an_error_at_once_not_a_spin_to_the_deadline() {
        // Ok(0) from a read that asked for bytes is the end of the file:
        // nothing more will ever arrive. Counted as progress, it ran the
        // loop flat out, a core at 100%, until the step's deadline, and then
        // reported a timeout. Fails on that loop.
        let mut port = Scripted::new(vec![Ok(vec![1, 2])]);
        let started = Instant::now();
        let err = imp::fill(&mut port, 4, started + Duration::from_millis(500)).unwrap_err();
        assert!(
            started.elapsed() < Duration::from_millis(250),
            "{:?}",
            started.elapsed()
        );
        assert_eq!(port.reads, 2, "the two bytes, then the end of the file");
        let io = err
            .downcast_ref::<std::io::Error>()
            .expect("the read's own error");
        assert_eq!(io.kind(), std::io::ErrorKind::UnexpectedEof, "{err}");

        // A read that timed out or was interrupted is still waited through.
        let mut port = Scripted::new(vec![
            Err(std::io::ErrorKind::TimedOut.into()),
            Err(std::io::ErrorKind::Interrupted.into()),
            Ok(vec![7]),
        ]);
        let deadline = Instant::now() + Duration::from_secs(2);
        assert_eq!(
            imp::fill(&mut port, 1, deadline).unwrap(),
            Read {
                data: vec![7],
                timed_out: false
            }
        );
        // And nothing asked for is nothing read.
        let mut port = Scripted::new(vec![]);
        assert!(imp::fill(&mut port, 0, deadline).unwrap().data.is_empty());
        assert_eq!(port.reads, 0);
    }

    #[test]
    fn a_closed_port_says_so_and_closing_again_is_harmless() {
        let (_radio, port) = pair();
        close(port).unwrap();
        assert!(write(port, &[1]).is_err());
        assert!(read_exact(port, 1, 10).is_err());
        assert!(discard_input(port).is_err());
        assert!(close(port).is_ok());
    }

    #[test]
    fn handles_are_never_reused() {
        let (_a, first) = pair();
        let (_b, second) = pair();
        assert_ne!(first, second);
        close(first).unwrap();
        close(second).unwrap();
    }

    #[test]
    fn a_path_that_is_not_a_port_is_an_error() {
        assert!(open("/definitely/not/a/port", 9600).is_err());
    }

    #[test]
    fn discarding_forgets_what_was_waiting() {
        let (mut radio, port) = pair();
        radio.write_all(&[1, 2, 3]).unwrap();
        radio.flush().unwrap();
        // Give the bytes time to cross the pair before they are thrown away.
        std::thread::sleep(Duration::from_millis(50));
        discard_input(port).unwrap();
        let read = read_exact(port, 1, 100).unwrap();
        assert!(read.timed_out);
        assert!(read.data.is_empty());
        close(port).unwrap();
    }
}
