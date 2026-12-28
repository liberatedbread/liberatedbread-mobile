# Licence texts some crates do not publish

`scripts/regen-rust-licenses.py` takes each crate's licence text from its
published source. These crates were published without one, so their texts come
from the upstream repository at the exact commit recorded in the crate's
`.cargo_vcs_info.json`:

| crate | licence | source |
|---|---|---|
| `dart-sys 4.1.5` | MIT | https://raw.githubusercontent.com/dart-sys/dart-sys/c9329430a5a8e3828cf59600babe7896326c7c44/LICENSE-MIT.md |
| `flutter_rust_bridge 2.9.0` | MIT | https://raw.githubusercontent.com/fzyzcjy/flutter_rust_bridge/f54a686dd48d8bbb145e86e15b9a1853458b8e93/LICENSE |

They are keyed to exact versions. When a bump leaves a crate with no text, the
generator fails rather than guessing. Fetch that version's text the same way,
add it here and to `SUPPLEMENTS`, then regenerate.
