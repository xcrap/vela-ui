# UI behavior checklist

This tracks the nine [BloodUI example flows](https://github.com/Mail-0/BloodUI/blob/abb49de135d6be92ccf26517632d251e147f651f/gpui_conformance_tests.blood). Vela uses its own tests, event protocol and public API. A replay exercises a controlled host. A physical keyboard, input method, screen reader or OS drag session requires a live host test.

| Behavior | Vela evidence | Scope |
|---|---|---|
| First window and text | [Counter](../desktop/counter.vel) and [desktop tests](../tests/desktop.py) | Launch, inspect and resize a native window. |
| Click, update state and repaint | Counter replay, [engine tests](../desktop/engine_test.vel) | Click, reset, reject disabled input and coalesce notifications. The [state tests](../desktop/state_test.vel) also exercise named globals, record updates, per-event payloads and detached subscriptions. |
| Fit raster images and SVG | [Sprites](../desktop/sprites.vel), [browser](../tests/sprites.cjs) and [Qt](../tests/qt_host.py) | Render a wide PNG and a tall SVG inside square boxes. Check the image descriptions in AppKit, proportions in Qt and decoded dimensions in browsers. |
| Fixed and variable virtual lists | [Sections](../desktop/sections.vel), [million-row round trip](../tests/million.cjs), engine tests | Resize rows above the anchor, scroll to the end and back, and bound the rendered range. |
| Graphemes and preedit | [Editing](../desktop/parity.vel), [glyphs and carets](../desktop/shape_test.vel), [font comparison](../tests/glyphs.m), desktop history replay | UTF-8 selection and undo, Japanese composition and commit, grapheme-aware UTF-16 caret stops. The byte-oriented document model requires callers to choose grapheme boundaries for user edits. |
| Internal and external drops | [Transfer tests](../desktop/transfer_test.vel) | Hit-test an opt-in target. Check disabled controls, stale mounts and repeated release. Decode synthetic paths after the caller clears its input buffer. The [AppKit drop zone](../desktop/dropzone.vel) accepts local file URLs. Native replay tests the mounted receiver and payload without sending a physical Finder gesture. |
| Worker completion and timers | [Worker](../desktop/tasks_test.vel), [engine tests](../tests/engine.py), transfer tests | Complete a child process request, cancel a ticket, replace a timer and drive a logical clock. Send a number or a checked [UTF-8 message](../desktop/text_worker.vel). Cancel, advance, join and propagate errors through the foreground executor. |
| Window input routing | [Two windows](../desktop/multi.vel), desktop window routing replay | Route button clicks and distinct shortcuts to document and inspector by window ID. The replay chooses the destination explicitly. Live window focus follows the platform. |
| Frame and event adapters | Desktop snapshot, [browser Admin](../tests/browser.cjs) and Qt workflows | Inspect native frames offscreen, replay the portable message stream and exercise hosted and offline browser controls. Headless checks do not measure display presentation. |

Run the commands in [Testing](../README.md#testing). Install PySide6 for Qt and Playwright with Chromium and WebKit for browser checks. Run the other host workflows from the workspace root.

```sh
python3 -B packages/vela-ui/tests/qt_host.py
node packages/vela-ui/tests/browser.cjs
node packages/vela-ui/tests/million.cjs
```

These flows cover specific observable behaviors. They do not establish equivalence for every style, glyph, platform, renderer or task type. The [benchmark protocol](https://github.com/xcrap/vela/tree/main/bench/ui) tracks CPU work separately.

## API boundaries

The [macOS compatibility adapter](../compat/) exports all 24 names in the pinned v2 C interface. Its test links the pinned Rust API against the Vela library. Export coverage and passing the three upstream headless Rust tests establish a limited interoperability result. They leave native input, alternate platforms and layouts outside the fixtures unverified.

Vela apps use explicit model, subscription and queue storage. A generational handle acts as a weak reference. The state module stores UTF-8 and packed records, and event types use application enum ordinals. Blood's generic entity, callback and future types do not have a one-for-one Vela source implementation. Background workers run a registered operation on public inputs up to 4096 UTF-8 bytes. The event outbox carries every payload, while reactive observers coalesce updates. The Metal target accepts opaque rectangles. It is separate from the window renderer and the surface shader API.
