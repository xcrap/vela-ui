# Building a Vela application

[Run the examples](../README.md#run-the-examples) from the root of the Vela workspace. The [counter](../desktop/counter.vel) is the smallest example. [Vela Admin](../desktop/admin.vel) shows how the pieces fit together in a larger app.

Admin keeps the selected author separate from the search text. The [story model](../desktop/stories.vel) matches an author ID before checking search terms against title, author and topic. The table and Overview use the same IDs. A saved view also stores the author selection. Earlier preferences open with all authors selected.

The [editor](../desktop/workspace.vel) keeps its summary outside both scrolling panels. It counts words separated by ASCII whitespace and rounds reading time up to a whole minute at 200 words per minute. A blank body has no estimate. The Unsaved badge compares the draft with the stored fields, so switching modes alone leaves the story unchanged.

For a continuous article preview, place a disabled editor last in a scroll container and set `desktop.style(mut v, "reading", "1")`. AppKit, Qt and the browser measure the wrapped body at the current width and extend the outer scroll area to include it.

The browser host watches for `desktop.style(mut v, "unsaved", "1")` on a visible node. Admin sets it on the root while a draft has edits, including in Preview and the discard dialog. After a user interaction, the browser can ask for confirmation before unloading the page. Saving, reverting or discarding removes the handler. This warning does not persist data.

On AppKit, Admin calls `services.interceptClose(true)` while a draft has unsaved changes. Closing the window and quitting the application both send `desktop.Action.RequestClose`. The app can ask whether to discard the changes or keep editing. Disable interception when the edits are saved or reverted. In a snapshot replay, use `{"requestClose":"window"}` or `{"requestClose":"application"}` to exercise the delegate while interception is active.

The editor uses an empty title in `controls.drawer` to supply a custom heading and a single-story action. The confirmation keeps the draft intact until the user agrees to save and move it. Cancelling restores Write or Preview and preserves the table selection. See [Mac distribution](../README.md#distribute-a-mac-app) for signing and notarization.

See [the UI guides](https://xcrap.github.io/vela/docs/ui/) for a walkthrough. On Apple Silicon use `./vela build packages/vela-ui/desktop/admin.vel --package ui -o Admin`. The standalone compiler checks native argument and return types against the package adapter. AppKit owns the main thread. During live resizing the Vela thread handles Resize and presents a new frame before the callback returns.

## From input to a new frame

1. Keep durable data in an application model. [Stories](../desktop/stories.vel) assigns each new row a stable ID and stores the archive flag separately from publication status.
2. Describe the current screen in a fresh `stringVector`. [The workspace](../desktop/workspace.vel) chooses a sidebar or compact menu based on window width. Each control has a stable key. Use `desktop.attach` to prefix keys in a reusable subtree and `desktop.local` to remove its scope from incoming events.
3. Call `window.next(v)?` for one window. For repeated layouts use `window.nextCached(v, mut previous, mut frames)?`. Allocate one previous description and one vector of frames per window outside the loop. Text and appearance updates still reach the host when geometry can be reused.
4. Handle the returned event. [Typed bindings](../desktop/typed.vel) map an action and key to an application enum and retain the original event for its value. Use [flow.issue and flow.accept](../desktop/flow.vel) to discard stale or duplicate replies. Queue effects with `flow.queue` and apply them with `services.perform` after updating state.
5. The next frame reflects the change. Break the loop on `Close`. For [several windows](../desktop/multi.vel), create a document, panel or HUD using `window.create`, select each by name and call `window.show`. Then call `window.wait` once. `window.current` identifies the source.

## Typed messages

Edit `messages.vel` in a project created with `ui new`. The app defines two enums, `App` and `Child`. A `typed.View` binds a control to an app message. A `typed.Command` carries a timer key, a delay in milliseconds and the message to deliver. Reusing the timer key replaces its pending command. Use a separate binding dictionary per window.

```vela
bindings = dict()
typed.bind(mut bindings, typed.View("add", desktop.Action.Click, messages.App.Add))
typed.after(mut bindings, typed.Command("idle", 30000, messages.App.Reset), window.after)
event = window.next(v)?
message = typed.resolve(bindings, event, messages.App.Ignore)
```

For child controls use `typed.ChildView` and `typed.ChildCommand`. Supply a prefix including the separator and a checked mapping function to `typed.mapView` or `typed.mapCommand`. The compiler rejects a child message passed directly to an app binding. See the [palette mapping](../desktop/messages.vel) and [Admin event loop](../desktop/admin.vel). This convention specializes the bindings to one app enum and one child enum per module.

For a subtree with local keys, call [session.attach](../desktop/session.vel) with a scope and a fragment. It assigns positional keys to unnamed siblings, rejects duplicate names within a parent and closes open groups at the fragment boundary. Use explicit keys for reorderable items. Cache stable fragments with `remember` and `reuse`. Include all inputs that can affect the fragment in the revision.

Use one dictionary per window for `session.commit` on each frame. `request` captures the current mount and a single-use ticket. `complete` rejects a response after a remount or a newer request. For custom routing, bind a path, action, route, application enum tag and payload kind. `dispatch` walks from target to root until a binding consumes or emits. Vela checks the application enum when you convert the numeric tag. `session.scoped` prefixes a child queue before dispatch.

## Controls and layout

| Task | Where to start |
| --- | --- |
| Style a view | Pass a [palette and density](../desktop/theme.vel) to [kit](../desktop/kit.vel). Use `action`, `iconButton`, `nav`, `type`, `avatar`, `badge`, `keycap`, `rule` and `card`. A symbol-only button still needs a label. |
| Collect input | Use `mixed`, `radios`, `tabs`, `dropdown`, `search`, `password`, `input` or `slider`. A range has two separately focusable thumbs on one track. The [catalog](../desktop/catalog.vel) demonstrates dropdowns with application-owned state, disabled choices, prefix matching, underlined tabs and accordion state. Read fractional values from `event.value`. |
| Present feedback | Use `notice`, `meter`, `skeleton`, `counter` and `toast`. [Notice](../desktop/notice.vel) manages bounded stacks, pause, expiry and sticky items. Call `tick` with elapsed milliseconds and the paused flag. Use `tickTip` for delayed tooltips. |
| Open a panel | Put `kit.overlay` last in a stack. Use [controls.drawer](../desktop/controls.vel) to choose any edge and specify dismissal by Escape, outside click, either or neither. Finish with `kit.finishOverlay`. Escape and outside clicks send `Dismiss`. The native and browser hosts restrict focus to the open panel. |
| Place children | Use `desktop.size`, `bounds`, `weight`, `align`, `padding`, `edges` and `rtl`. Horizontal weights share available width in rows and grids. Use `desktop.track` on the first grid row for fixed, content and fractional columns. `baseline` and `distribute` align row children. The Mac host measures hugging labels. Supply explicit `intrinsic` widths to match portable geometry. |
| Build a table | [Table](../desktop/table.vel) sorts row IDs stably, clamps empty and final pages, moves columns and renders headings and a pager. Selection stores inclusions or exclusions. Reset it on query changes and retain it across pages. Keep the header outside the scrolling body. |
| Virtualize rows | `desktop.list` takes fixed heights. Use `desktop.heights` and `variableList` for static offsets, or [rowindex](../desktop/rowindex.vel) for frequent updates. Its Fenwick tree supports logarithmic lookup and resizing. `resize` returns the corrected scroll offset. `section` takes sorted section starts and returns the pinned heading index. See [sections](../desktop/sections.vel). |
| Share an editor document | [Document](../desktop/document.vel) computes a splice between two revisions, rejects stale edits and invalid UTF-8 boundaries and remaps a selection. Use `kit.rich` and `kit.span` for styled read-only text. AppKit selection services use UTF-16 offsets. |
| Draw and animate | [Path](../desktop/path.vel) adds curves, arcs, clipping, alpha, gradients, shadows and background materials. [Motion](../desktop/motion.vel) provides springs, easing, named tracks, handoff and a clock with pause and single stepping. Call `desktop.animate` on keyed nodes for native position, resize and appearance transitions. Respect reduced motion. |
| Handle input | `desktop.clickable` activates a row or card. Add a meaningful `semantics` label. `desktop.pointer` opts into pointer input. AppKit routes drag, hover, scroll wheel, key and focus events. See [the component example](../desktop/widgets.vel). |

The [text layout API](../desktop/textstyle.vel) sets pitch, tracking, ligatures and writing direction. Use `kit.atom` in rich text for inline symbols. AppKit exposes positioned runs, font metrics, grapheme trimming, wrapping, editor selection and cursor bounds. Native ranges use UTF-16. [Text edit](../desktop/textedit.vel) stores UTF-8 byte positions. Pass separate stacks to `commit` and `restore`. Swap the stacks to redo. Preedit text stays separate until commit.

Use [keyboard](../desktop/keyboard.vel) for focus-specific chords, repeat and propagation flags, button masks, scroll elasticity, fade, accessibility metadata and opt-in preedit events. [Animation](../desktop/animation.vel) samples named properties with full, reduced or instant motion. Call `begin` once per tick, then `sample` or `resize`. Check `pending` to decide if the next frame needs paint, layout or a rebuild. Use `services.nextFrame` to skip idle drawing, reuse unchanged geometry on paint or force layout. `services.pace` starts the display clock when a scene becomes active and stops it when it settles. Use `animation.squircle` for continuous Mac corners or `capsule` for rounded ends. A shared tag can carry geometry between different node keys. During AppKit resize tracking the adapter applies slopes sampled from a second layout. A normal resize event recomputes constraints and breakpoints.

## Retained layout and input

Keep the previous view and frame vector together, one pair per window. Use `window.nextCached` in the event loop. On a structural edit, `layout.update` validates the new tree, measures changed nodes and their ancestors, and reuses child geometry relative to unchanged groups. A resize can change the arrangement without changing measurement. AppKit intrinsic sizing still uses a full measurement pass. Use `layout.compute` as a reference when testing.

After a successful compute, use `layout.reflow(v, width, height, mut frames)?` for another viewport with exactly the same description. It reuses validated tree structure and intrinsic sizes. Rebuild with `layout.compute` or `layout.cached` after edits. Use the named frame offsets and `layout.stride` when reading geometry. The internal frame now has 18 words.

For a paint-only change, call `scene.bind(v, mut keys)?` once with a fresh dictionary. Then call `scene.background(mut v, keys, key, color)?` and recompile the scene. The key must still match its original slot. Discard the map on structural changes.

For headless pointing, supply a dictionary of logical vertical offsets keyed by scroll ID to `scene.compile(v, frames, offsets, mut commands)?`. Keep the view and commands together. `scene.pick(v, commands, x, y, true)` returns the topmost active key or an empty string. Pass `false` to include passive content. Clips are half-open rectangles. Transforms, path-specific hit regions and text selection remain host operations.

For repeated queries on the same display list, call `scene.index(commands, mut bands)?` once, then `scene.indexed(v, commands, bands, x, y, true)`. Rebuild after scrolling or any other change to the commands. The index falls back to scanning for dense overlapping bounds.

Use [transfer](../desktop/transfer.vel) with a window-local dictionary and the history from `session.commit`. A mounted clickable target opts in with `transfer.accept`. Begin a gesture with `start` or `fromFiles`, pass the current commands and point to `hover`, and call `finish` on release. It verifies the current hit, gesture and mount generations. After an accepted file drop, `transfer.paths` reads the original UTF-8 paths, even when they contain line breaks. The caller supplies paths. This dispatcher never opens the files.

To receive a drop from Finder, call `transfer.receiveFiles(mut v)` on an AppKit row, column, grid, stack or spacer. On `desktop.Action.Drop`, check the key and call `transfer.dropped(event, mut paths)?`. The control only accepts local file URLs and ignores drops on disabled or unmounted views. See [dropzone.vel](../desktop/dropzone.vel). Native replay accepts `{"key":"inbox","files":["/tmp/海.png"]}` and passes the paths to the same mounted receiver. File panel replies still use `desktop.Action.File`.

[Sprites](../desktop/sprites.vel) embeds base64 PNG and SVG data with descriptions. `desktop.sprite` validates the envelope. AppKit, Qt and the browser decode the image and center it with proportional scaling. The browser only accepts embedded data from these two formats. Use trusted artwork. `desktop.image` file paths remain specific to the native host.

[Million](../desktop/million.vel) uses 24-point rows over a logical height of 24,000,000 points. The browser and Qt compress unused scroll space above 8,000,000 points while keeping visible row heights unchanged. Keep both logical axes below 100,000,000 points. For a sheet, call `desktop.viewport(rows, columns, cellW, cellH, width, height, x, y)?` before building controls. It returns clamped offsets and overscanned half-open ranges. The application owns the horizontal scroll input.

## Observable values and tasks

For deterministic foreground work, start a [timer queue](../desktop/timers.vel) with an empty vector. `timers.after(mut queue, id, delay)?` replaces a pending ID and `timers.cancel` removes it. `timers.advance(mut queue, elapsed, mut ready)?` advances by milliseconds and appends ready IDs in deadline order. Equal deadlines preserve insertion order. The caller handles the IDs and requests redraws. Live host timers still use `window.after`.

Use one model and listener vector per window. [Reactive](../desktop/reactive.vel) stores unsigned values under handles with a generation number. Subscribe with `observe`, change a value with `update` and call `drain` to collect invalidations in registration order. Repeated changes coalesce until drained. An unsubscribe or release discards undelivered changes. The application decides which views to redraw.

[State](../desktop/state.vel) stores UTF-8 values alongside a dedicated reactive model. Create one model vector, one values string vector and one observer vector per store. Use `state.setGlobal` with an additional dictionary for named values. Reusing the name updates its live entity. `state.setFields` and `state.fields` round-trip records containing colons and line breaks. A failed `state.change` callback leaves the old value intact. Release through `state.release` so old text is cleared.

Use [events](../desktop/events.vel) for payloads that must arrive individually. Subscribe to an entity and an application enum ordinal. Call `emit`, then resolve each pair in the outbox with `get` before dispatching. Unsubscribe or release invalidates undelivered events. A detached subscription survives until its source expires. Call `prune` after mass release. Subscription also prunes.

Use a separate model, values vector and timer queue for the [foreground executor](../desktop/executor.vel). Pass a checked callback to `runUntilParked` for current work or to `advance` to move the clock first. Use `status` to inspect a task. Joining a ready task consumes its result or failure. Joining a pending task leaves it scheduled. [State tests](../desktop/state_test.vel) show failure and cancellation paths.

The [worker example](../desktop/tasks_test.vel) runs the same Vela application in a separate process on AppKit and Qt, or in a Web Worker for standalone WebAssembly. Call `tasks.worker` before opening a window. The handler takes an unsigned number and returns a checked number. Pass a non-sensitive ID from zero to 2^63 − 1 because the input travels in the process arguments. Keep results in that range and reserve stdout for the result. Up to eight jobs can run per window. Match Wake events with `tasks.receive` and redraw after a successful completion. Cancel work with `tasks.cancel` before releasing an owner to stop the process. Replacing a ticket or releasing its owner invalidates the reply. A superseded worker can still run until completion. Platform timers use `window.after`.

For text and packed records use [tasks.textWorker](../desktop/text_worker.vel), `spawnText` and `receiveText` with the state store. Register one kind of worker before opening a window. Either side accepts up to 4096 bytes of UTF-8, excluding NUL. The host carries tagged hexadecimal text to preserve line breaks. Input is visible in process arguments. Keep credentials and other private data out of both worker protocols.

## Offscreen Metal frames

On Apple Silicon, open one [target](../desktop/offscreen.vel) at a time. Width and height must be 1–8192 pixels and batch capacity must be 1–1048576 rectangles. Queue opaque RGB rectangles with nonnegative origins and extents up to 8192. The origin may lie outside the target. Each render clears to black, clips to the target, draws in submission order and waits for shared pixels. The next quad invalidates the previous readback. `offscreen.write` emits top-down RGBA8 rows without alignment padding. Always close the target after use.

```vela
import offscreen

fn main() {
    t = offscreen.open(320, 200, 8)?
    offscreen.quad(t, 12, 12, 40, 30, 65280)?
    offscreen.render(t)?
    print(offscreen.pixel(t, 12, 12)?)
    offscreen.close(t)?
}
```

See the [C header and Rust frontend instructions](../compat/) for a native application host with the v2 interchange API.

## Shaping and navigation

Register a local font for the lifetime of the process with `textstyle.register(path)?` on AppKit or Qt. For a single label use `textstyle.shapeFont(value, width, size, "family:IBM Plex Sans")?`. Prepare a recurring style with `textstyle.prepare(width, size, face)?` and pass it to `textstyle.resolve(mut cache, style, value)?`. Start with a new string vector after changing registered fonts. Core Text retains one short paragraph per thread to reuse across line breaks.

On macOS, use [lines](../desktop/lines.vel) for a batch of unwrapped labels. `batch = lines.begin(size, face)?` opens one application-thread batch. `id = lines.add(batch, value)?` shapes and retains a single line. Use `lines.addAll(batch, labels, mut ids)?` to replace the output handles with one per label in input order. An invalid label clears the output and fails the call. Repeating the previous label can reuse its ID. Call `lines.runs(batch, id)?` to export the glyphs as JSON. Call `lines.end(batch)?` on every exit path to release the lines. Keep batches short, since memory grows with the number of retained lines. A second open fails while the first batch is active. The closed batch cannot be used again.

The first short label checks the current font once. For static fonts with supported layout tables, the native host tracks which letters and digits can participate in substitutions, ligatures or positioning rules. It checks the remaining glyphs and advances against Core Text. A short label consisting entirely of independent characters can then use a compact array of glyphs and positions. For changing decimal fields the host can also retain positioned Core Text runs and replace interchangeable glyph IDs. It checks the font tables, advances, direction and actual UTF-16 mapping. Kerning-sensitive digits stay in the key. Each batch caches up to 64 patterns for lines up to 256 bytes with a trailing field of at most 64 digits. Other labels and unsupported fonts use Core Text directly. Run [the differential test](../tests/glyphs.m) through `tests/engine.py` to compare output across installed fonts.

On AppKit and Qt, `textstyle.shape(value, width, size)?` returns JSON with font families, writing directions, glyph IDs, positions and UTF-16 line ranges. The native fonts and glyph IDs can differ. `textstyle.cached` retains one shaped paragraph in a caller-owned string vector. Clear it on a font or language change. `textstyle.carets` builds an index for `textstyle.vertical` with horizontal goals in 1/64 points. Convert UTF-16 offsets before calling the byte-oriented document splice API. The browser uses its own text layout.

## Native services

[Services](../desktop/services.vel) wraps AppKit file panels, menus, alerts, popovers, clipboard, screen geometry, focus, selection, editing history, external wakeups and window policy. File selection and alerts return events. Use `window.after` for a single timer, `window.frame` for repeated updates and `window.cancel` to stop them. Prefer `window.announce` for transient feedback that should reach a screen reader.

[Platform](../desktop/platform.vel) adds display selection, window tabs, toolbar and quit policies, nested menu entries, configurable shortcuts, file and PNG clipboard operations, accessibility focus and popover placement. Treat the sharing preference as a host request. It cannot guarantee that content will be excluded from a recording. [Display](../desktop/display.vel) chooses a screen by visible overlap, including negative origins. Use [vault](../desktop/vault.vel) for isolated in-memory tests.

A bundled application can request notifications or use its own Keychain records. Keep user defaults for ordinary preferences. The [terminal module](../desktop/terminal.vel) starts a trusted absolute executable only on an explicit request. It supplies a local pseudo-terminal, line input and resize commands. [Transcript](../desktop/console.vel) exercises a separate path that accepts recorded chunks. It retains up to 65,536 UTF-16 units with ANSI color, weight, underline, horizontal cursor movement, line clearing and inert HTTP and HTTPS link ranges. The [VT example](../desktop/vt.vel) uses a separate screen with libvterm 0.3.3, alternate buffers, bounded scrollback and inline Kitty PNG, RGB or RGBA media. `terminal.screen` feeds a recording. `terminal.images` reports the number of registered images. Only direct transfers are accepted. File, temporary-file and shared-memory transfers are disabled. Direct images have a 2048-pixel limit per axis and a combined eight-megapixel budget per screen.

Use `terminal.start` with an absolute executable or `terminal.connect` with a secure WebSocket URL. Plain WS is restricted to loopback. `terminal.resize` adjusts the VT grid and forwards the size to a local PTY or the HTTP parent of a remote `/connect` endpoint. `terminal.keyPress` sends named navigation keys. `terminal.paste` follows bracketed paste mode and rejects escape characters. Call `terminal.close` to release a session. The loopback integration test uses Python with aiohttp and no external server.

```sh
packages/vela-ui/ui run packages/vela-ui/desktop/vt.vel --local /bin/cat
python3 -B packages/vela-ui/tests/remote.py
```

The [Metal example](../desktop/gpu.vel) compiles an app-supplied fragment function named `paint` on a full-screen triangle. A changed source or surface size triggers a new draw. The host reads the texture back for display and capture. [Surface](../desktop/surface.vel) accepts triangles with 12 bytes per vertex. Pack x, y, u and v as four unsigned little-endian 16-bit values normalized to 0–65535 and append RGBA8. Upload RGBA8 images with `pixels`, replace by handle and explicitly `release`. Use `surface.prepare` to create a persistent GPU texture from an image. A custom Objective-C embedder can call `VUIBindTexture` with a completed shader-readable 2D Metal texture from the same device. Rebind after external updates. A failed shader reload leaves the last working shader intact. Inspect `status` for diagnostics. `path.plan` accepts space-separated dependencies per pass and computes the last use of each previously produced texture.

## Portable hosts

The [portable launcher](../portable/host.py) stages sibling Vela modules in a temporary directory, substitutes [stream](../desktop/stream.vel) for the AppKit window module and builds an executable using the workspace compiler. The model and layout run in a local Vela process. Reserve stdout for the view stream.

Use Python 3 on macOS or a supported Linux checkout. The browser host prints a loopback URL and serves one session until you press Control-C. It needs that process running. The Qt renderer additionally requires PySide6 Essentials in the active Python environment.

```sh
packages/vela-ui/ui web packages/vela-ui/desktop/admin.vel
python3 -m pip install PySide6-Essentials
packages/vela-ui/ui qt packages/vela-ui/desktop/admin.vel
```

Build a native x64 Windows model using a full Apple Silicon workspace with Rust, Zig and Python 3. Transfer the resulting directory to Windows. The host talks directly to the compiled process through a length-prefixed pipe. No Linux installation or network listener is required.

```sh
packages/vela-ui/ui windows packages/vela-ui/desktop/admin.vel -o admin-win
```

```powershell
cd admin-win
python -m pip install PySide6-Essentials==6.12.1 pyinstaller
.\package.cmd
.\dist\VelaApp\VelaApp.exe
```

Copy the entire `dist/VelaApp` directory when distributing the packaged app. To run from the source directory instead, use `python run_windows.py`.

For an optional Qt GPU compositor, set `VELA_QT_GPU` to `Metal`, `Vulkan` or `Direct3D12` on a compatible system with recent PySide6 Essentials. The [shared renderer](../portable/gpu.py) batches the window, scroll view and overlay backgrounds, borders and canvas paths into triangle lists. QRhi submits them through one shader pair. Native controls supply input and text. To regenerate either shader with Qt Shader Tools, run `pyside6-qsb --glsl "100es,120,150" --hlsl 50 --msl 12 -o canvas.vert.qsb canvas.vert` or substitute `frag` for `vert` inside `portable/shaders`. The default widget path works offscreen. On Linux, select an active display with `QT_QPA_PLATFORM=xcb` for X11 or `QT_QPA_PLATFORM=wayland` for Wayland. Run `python3 -B packages/vela-ui/tests/qt_host.py` to drive Admin on that display. The test edits sample data in its own session.

[Mobile launchers](../mobile/README.md) connect UIKit or Android views to a dedicated local session. Both controllers serialize events and use the frame version to recover from out-of-date replies.

Portable hosts support a single surface. The shared set covers the admin example, including inputs, buttons, list views and layout. Each renderer supplies its own controls. AppKit-specific services, the Metal renderer and multiple native windows require the Mac launcher. Check `services.capabilities()` before using optional services.

## Standalone WebAssembly

For a dynamic app, omit `--model`. The application target builds the same Vela event loop used by the desktop preview. It requires Rust and Zig at build time. After loading, all events, layout and editing run in the browser. Refreshing needs the static files and starts a fresh session.

```sh
packages/vela-ui/ui wasm packages/vela-ui/desktop/admin.vel -o admin-web
python3 -m http.server 8082 --bind 127.0.0.1 --directory admin-web
```

Set `VELA_OFFLINE_URL=http://127.0.0.1:8082/` when running `node packages/vela-ui/tests/browser.cjs` with Playwright installed. The test disables network access after loading the app.

### Scalar model

Run the following commands at the workspace root and open [the local counter](http://127.0.0.1:8082/). The directory is self-contained after export. Once the browser loads it, buttons, keyboard controls and the slider work offline.

```sh
mkdir -p .build
packages/vela-ui/ui wasm packages/vela-ui/desktop/webcounter.vel --model packages/vela-ui/desktop/countmodel.vel -o .build/vela-counter
python3 -m http.server 8082 --bind 127.0.0.1 --directory .build/vela-counter
```

The exporter captures one Vela layout. Add `wasm.event` and `wasm.bind` to route IDs and bind text, values, availability or geometry. Export `start()`, `update(state, action, target, value)` and `read(state, slot)` with u64 parameters and results. The browser keeps strings, passes numeric values or text lengths, and packs width and height in the high and low 32 bits for resize. The [current Vela target](https://github.com/xcrap/vela/blob/main/docs/wasm.md) supports scalar functions. Use the dynamic export above for application-controlled strings and collections.

Qt supports clipboard text, file selection, alerts, context menus and close confirmation through the local session. Text metrics and shaping also work in replay with PySide6 installed. Query `services.capabilities()` before requesting optional operations. AppKit and local Qt launch a separate copy of the running program. The native Windows Qt host passes the job over the framed input channel. Standalone WebAssembly sends its compiled module to a dedicated Web Worker with separate memory, so a job can finish offline. The browser preview with a local Python server does not provide this service.

Build the worker example with `./vela ui wasm packages/vela-ui/desktop/tasks_test.vel -o .build/worker-web`. Run `node packages/vela-ui/tests/workers.cjs .build/worker-web` with Chromium and WebKit installed through Playwright. To test a cross-built model on Windows use `python -B tests/framed_tasks.py PATH_TO_MODEL_EXE` from the package directory.

## Replay and inspection

Native snapshot replay activates real controls. Add `--trace frames.json --semantics nodes.json` after the snapshot arguments for per-frame records and the final accessibility projection. Try `{"focus":"command"}`, `{"chord":"up"}`, `{"advance":7001}` or the two composition steps `{"key":"title","preedit":"あ"}` and `{"key":"title","commit":"日本"}`. The commit supplies the full replacement field value. Treat captures as application data. Each trace entry counts view creations, current blocks and bytes in the process default malloc zone, and the number and encoded JSON size of changed accessibility nodes. Live memory includes other work in the process. Use these readings to track footprint over time. Put `--snapshot` first. The inspection tree includes layout, visibility, labels, accessibility roles, focus, text widths, colors and dropped drawing commands.

```sh
mkdir -p .build
printf '%s\n' '[{"key":"filter","value":"2"}]' > .build/admin-actions.json
packages/vela-ui/ui run packages/vela-ui/desktop/admin.vel --snapshot .build/admin.png --replay .build/admin-actions.json --inspect .build/admin.json
packages/vela-ui/ui audit .build/admin.json --pixels --strict
```

The audit checks bounds, overlap, small targets, text width, wrapped text height, missing labels and declared contrast. For wrapped labels, the Mac inspector measures the paragraph at its displayed width. The audit reports a text overflow if the paragraph needs more height than the frame provides. `--pixels` also flags sampled contrast below 3:1 on fully visible labels and actions. It compares the lightest and darkest sampled pixels in each text region. Icons, images or gradients can affect that estimate. Review the image alongside the report. `--strict` exits with an error on findings. For a live Mac window, use `window.capture`, `window.inspect` and `services.diagnostics` for a screenshot, tree and frame counters.

For tests without a display use portable replay. It sends events directly to the Vela loop and prints the final frame as JSON.

```sh
printf '%s\n' '[{"action":1,"key":"filter","value":"2"},{"action":4,"width":390,"height":844}]' > .build/admin-events.json
packages/vela-ui/ui replay packages/vela-ui/desktop/admin.vel --steps .build/admin-events.json
```

`ui pipe FILE.vel` writes one JSON frame per line. Read the initial frame before writing the first event. Send one JSON object per line and wait for its response. Use a numeric `action`, string `key` and `value`, optional viewport `width` and `height` and boolean `reduced`. The first actions are click (0), change (1), submit (2), timer (3), resize (4), close (5), scroll (6), dismiss (7) and menu (8). See [the action enum](../desktop/desktop.vel) for the full order.


## Frame analysis

Pass `--trace .build/frames.json` with a native snapshot, then run `./vela ui profile .build/frames.json --hz 60`. The report shows nearest-rank percentiles, CPU-side budget overruns, live allocation peaks, layout reuse, coalesced frame callbacks and queue-to-mount times for timestamped events. Frame time covers layout and mounting. Event latency additionally includes queueing and application work. Neither metric records GPU presentation or the screen's actual missed refreshes.

Use `./vela ui bench --samples 11 --json .build/ui-frames.json` for the headless Apple Silicon workloads. Repeat `--case NAME` to select cases. Use a new destination on each run. Frames report construction, layout, clipped command generation, command count and content height. Microbenchmarks report nanoseconds per operation and preserve batch checksums. Only the text microbenchmarks request font shaping. Dashboard refresh builds and validates the whole view. Hover, selection and scrolling retain geometry, apply a paint or scroll change, then regenerate clipped commands. The [comparison method](https://github.com/xcrap/vela/tree/main/bench/ui) explains why similar names alone cannot establish relative performance.
