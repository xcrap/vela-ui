# Rust and C applications on macOS

Vela UI has a Darwin adapter for the 24 exported functions in the [BloodUI v2 C ABI](https://github.com/Mail-0/BloodUI/blob/abb49de135d6be92ccf26517632d251e147f651f/c_abi/c_abi.blood). The [header](vela_ui.h) is sufficient for a C client. The adapter implements its own flex layout, scene inspection, hit testing, AppKit drawing and input. It shares the Vela UI Core Text line constructor. The compatibility symbols use the names expected by existing binaries. Build and link the library separately from the Blood runtime.

From the Vela workspace on Apple Silicon, use a local checkout of Mail-0/BloodUI that contains the pinned commit. The following commands build a C library, test the export list and C behavior, run the three original Rust integration tests, build the examples and run the original counter headlessly.

```sh
packages/vela-ui/compat/build.sh "$PWD/.build/vela-ui-abi"
python3 -B packages/vela-ui/tests/compat.py .build/ui-peers/BloodUI
```

For a local GPUI application, prepare a new directory with the Rust frontend and the Vela host.

```sh
python3 -B packages/vela-ui/compat/rust.py .build/ui-peers/BloodUI .build/vela-gpui
cargo run --manifest-path .build/vela-gpui/crates/gpui-compat/Cargo.toml --example counter -- --headless
```

The script takes a Git archive of the pinned Rust crate and replaces only its build script in the new directory. Its source, tests and macros stay upstream. A consuming Cargo workspace can point its `[patch.crates-io]` entry for `gpui` at that generated crate. At runtime, supply the directory containing `libvela_ui.dylib` on the executable's runpath. Distribute third-party source only under its own terms.

## Lifetime and scope

- Use the engine on its creating thread. Use the main thread for native windows. Kind 0 is headless, 1 opens a window and 2 requests full screen. Release windows before the engine or let engine release close all its windows.
- Push parents before children, with one root and a maximum depth of 256. The next frame reuses node indices. Dimension kinds 0, 1 and 2 select natural, points and a fraction of the parent. See [the C test](../tests/compat.c) for the call sequence and invalid input checks.
- A hit query returns the total count and writes up to the supplied capacity in reverse paint order. Polling returns 0 for no event, 1 on delivery or 2 when the concatenated UTF-8 key and text need more space. Retry with the required capacity. Glyph offsets are byte indices.
- The Rust tests cover the headless counter, focus, shortcuts, event propagation, task completion, printable text and invalid windows. Scene batch counts reflect this adapter's paint operations. Core Text metrics, complex flex constraints, native presentation, scale handling and OS events can differ from BloodUI. Linux and Windows hosts do not implement this C adapter. The ordinary Vela desktop and portable backends remain independent.
