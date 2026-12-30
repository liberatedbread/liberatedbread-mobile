# Rust crate licences

`rust_crates.json` holds the licence texts of every Rust crate linked into the
app's native library. `lib/core/rust_licenses.dart` registers it with Flutter's
`LicenseRegistry`, so those crates appear on the in-app licence page (About ›
Open-source licences) beside the Dart packages, which Flutter lists itself.

It is generated. Do not edit it. After any change to `rust/Cargo.lock`:

```sh
python3 scripts/regen-rust-licenses.py
```

`test/core/rust_licenses_test.dart` fails when the lockfile names a crate or a
version this file does not know.

**Why a checked-in file, not cargo-about or cargo-deny.** Neither is part of
this repo's toolchain (`scripts/setup.sh`, CI), and the licence page needs
only "which crates, under which text". The generator is stdlib Python that
asks `cargo tree` and `cargo metadata` and reads the crate sources cargo has
already downloaded. Builds need no extra tool and no network. Updates show
up as a reviewable diff.

**What is included:** crates on normal dependency edges, for the targets the
app ships on (Android, iOS, macOS, Linux, Windows). Dev and build dependencies are
left out, and so are proc-macros, which run inside the compiler and are not
linked in. The app's own crate is left out too: its licence is the app's.
Every `LICENSE*`/`LICENCE*`/`COPYING*`/`NOTICE*`/`UNLICENSE` file a crate
publishes is copied verbatim. For a dual-licensed crate that means both texts,
which does not change the licence the app uses it under. The exception is a
crate whose other licence is the GPL: `ELECTED` in the generator names the
file the app takes it under (`unescaper`, MIT OR GPL-3.0-only, under MIT), and
only that text is listed. Identical texts are
merged into one entry. Crates published without a licence file get theirs
from `scripts/rust-licenses/`, keyed to the exact version. Generation fails
for any crate that ends up with no text.

`lotus_lamp_python.txt` is not generated: it is the MIT notice for the mode
names in `lib/core/light_mode_names.dart`, copied from
<https://github.com/wporter82/lotus-lamp-python>.
