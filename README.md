# Vela UI

Write the state, event handlers, layout and drawing for an app in Vela. Run it in a native macOS window, a browser on your machine or a Qt window. The built-in [HTML report module](#html-reports) also works on its own.

[![Vela Admin with story filters, author and publication columns, and page navigation](docs/admin.png)](desktop/admin.vel)

[UI guides](https://xcrap.github.io/vela/docs/ui/) · [Open Vela Admin](https://xcrap.github.io/vela/ui/admin/) · [Platform support](https://xcrap.github.io/vela/docs/ui/platforms.html)

## Run the examples

Start with a [full Vela workspace](https://github.com/xcrap/vela/blob/main/docs/workspace.md). The browser preview uses Python 3 and the workspace compiler. Run this from the workspace root and open the local address it prints.

```sh
git clone --recurse-submodules https://github.com/xcrap/vela.git
cd vela
packages/vela-ui/ui web packages/vela-ui/desktop/admin.vel
```

On Apple Silicon with Xcode Command Line Tools, use the standard Vela compiler. The launcher passes `--package ui` to opt into the AppKit adapter. You can also build a native executable directly.

```sh
./vela build packages/vela-ui/desktop/admin.vel --package ui -o Admin
packages/vela-ui/ui run packages/vela-ui/desktop/admin.vel
packages/vela-ui/ui run packages/vela-ui/desktop/catalog.vel
packages/vela-ui/ui run packages/vela-ui/desktop/widgets.vel
packages/vela-ui/ui run packages/vela-ui/desktop/multi.vel
packages/vela-ui/ui run packages/vela-ui/desktop/gpu.vel
packages/vela-ui/ui run packages/vela-ui/desktop/counter.vel
packages/vela-ui/ui run packages/vela-ui/desktop/checklist.vel
packages/vela-ui/ui run packages/vela-ui/desktop/gallery.vel
packages/vela-ui/ui run packages/vela-ui/desktop/list.vel
```

| Example | Try it |
| --- | --- |
| [Vela Admin](desktop/admin.vel) | Edit stories, sort columns, save a filter and undo a bulk archive. |
| [Control catalog](desktop/catalog.vel) | Drive the menu with arrow keys, move both range thumbs and check an inline symbol and shaped text. |
| [Terminal](desktop/vt.vel) | Replay a VT grid or explicitly connect a local PTY or remote WebSocket. |
| [Transcript](desktop/console.vel) | Render a recorded ANSI stream without launching a shell. |
| [WebAssembly](desktop/webcounter.vel) | Export the [counter model](desktop/countmodel.vel) and run it offline after the first page load. |
| [Components](desktop/widgets.vel) | Try a stepped slider, edit a shared document and drag over a canvas. |
| [File drops](desktop/dropzone.vel) | Drop local files into a macOS window. The example displays a count and the last path without reading the files. |
| [Windows](desktop/multi.vel) | Change shared state from a document and a floating inspector. |
| [Metal](desktop/gpu.vel) | Update a packed triangle, its texture and a fragment shader. Check that a rejected reload preserves the working program. |
| [Counter](desktop/counter.vel) | Press Return to increment and Command-R to reset. |
| [Trail Pack](desktop/checklist.vel) | Add an item, press Return, check it, filter the list and switch themes. See [the state updates and drawing](desktop/trip.vel). |
| [Spring lab](desktop/gallery.vel) | Change the response and damping, then reverse direction with Command-L and Command-R. Write notes in a multiline editor. |
| [Expandable sections](desktop/sections.vel) | Scroll through 10,000 recordings, expand a row and follow the pinned session heading. |
| [10,000 rows](desktop/list.vel) | Check an item, scroll away and return. Only the visible range and a small margin have controls. |

### Try Vela Admin

[Run the example in a browser](https://xcrap.github.io/vela/ui/admin/) or follow the [walkthrough](https://xcrap.github.io/vela/docs/ui/admin.html). The same event loop runs in the standalone WebAssembly export and the native Windows build. The [packaging guide](docs/desktop.md#portable-hosts) covers both commands.

Open **Overview** and pick a story from **Needs review**. In **Preview**, check the publication status beside the byline. Switch to **Write**, change the status to Published and save to remove the story from the queue.

Choose **New story** (⌘N) and start with a paragraph. Both modes show a live word count, estimated reading time and an **Unsaved** badge while you have edits. In Preview, choose **Add a title to save** to return to the title field without losing your text.

Open an existing story and choose **Archive** in Write or Preview. From the archive, choose **Restore**. The confirmation names the story, even when other rows are selected. **Save and archive** and **Save and restore** keep your edits. **Undo** reverses the move and leaves those edits in place. On Mac, closing the window or quitting with unsaved edits lets you return to your draft.

Change a paragraph and press Escape. **Keep editing** returns to the same draft, including its preview. **Discard changes** leaves the saved story intact. Cancel and clicks outside the editor offer the same choice. Revert your edits and the editor closes immediately. Save with ⌘S on Mac or Ctrl+S on other platforms. A browser can warn before leaving an edited draft. Reloading still resets the demo, including stories you saved in that session.

Choose an author in **Overview**, click a name in the desktop Author column or use **All authors** to see stories by that person. Click a status badge to narrow the results. Click the same author or status again to remove just that filter. The active sort column shows the direction. On phones the result count sits next to the sort menu. Focus search with ⌘F. Try `sao food rita` to match a title, topic and author together. Click a heading to sort or use the sort menu in the phone table header. **Reset** clears the search and both filters while preserving the sort. Escape clears a selection first, then resets the filters.

Choose a page size in the footer. **Save current view** remembers one named search, author, status and sort order. The saved view stays active across pages until you change the search, filters or sort. **Columns** controls visibility and the order of Topic and Author. Open **Commands** (⌘K) and type part of a command, move with ↑ or ↓ and press Return. **Settings** switches appearance and row density.

Check a row, choose **Select all matches**, then uncheck one on another page. Archive the selection and choose **Undo**. The app keeps selection by story ID across pages. Sidebar counts follow edits, archives and undo. At phone widths, tap a cover, title or byline to edit. The checkbox stays separate for selection.

The example starts with local sample data. The Mac app keeps edits and preferences in user defaults. Browser and Qt sessions keep them in memory. There is no remote CMS. See [the application guide](docs/desktop.md) for the architecture, portable hosts, mobile views and platform limits.

### Add components to an existing project

From the full workspace, choose components by name and install their Vela sources in an existing folder. Use `--json` on either command for tools.

```sh
./vela ui list
./vela ui add button table typography --dir MyWindow
```

The [registry](portable/registry.py) resolves imports locally. Existing identical modules are reused. Conflicting files stop the installation before any writes. Keep your app's changes when updating components by reviewing the differences first.

### Your first window

Create a project with an editable counter and the Vela modules next to it. The launcher refuses an existing destination. The copied modules are a snapshot of the installed package.

```sh
packages/vela-ui/ui new MyWindow
packages/vela-ui/ui web MyWindow/main.vel
```

The starter includes [typed bindings](docs/desktop.md#typed-messages). Define the application and child enums in `messages.vel`. See the [application guide](docs/desktop.md) for the standalone WebAssembly export, Qt graphics backends, mobile launchers and replay tests.

Keep the Vela modules next to your entry file. From the workspace root, copy a starter to a new directory.

```sh
mkdir -p .build/my-window
cp packages/vela-ui/desktop/{desktop,layout,window,motion,counter}.vel .build/my-window/
packages/vela-ui/ui run .build/my-window/counter.vel
```

The counter follows this pattern. Each pass builds a frame from the current count. AppKit reuses the control for each stable key and returns the next event to Vela.

```vela
import desktop
import window

fn draw(mut v: stringVector, count: u64) {
    desktop.column(mut v, "root", 14, 22)
    desktop.title(mut v, "count", "Count " + text(count), 28)
    desktop.row(mut v, "actions", 8)
    desktop.primary(mut v, "add", "Add one")
    desktop.shortcut(mut v, "return")
    desktop.button(mut v, "reset", "Reset")
    desktop.shortcut(mut v, "r")
    desktop.disabled(mut v, count == 0)
    desktop.end(mut v)
    desktop.end(mut v)
}

fn main() {
    window.open("Counter", 320, 132)?
    count = 0
    while true {
        v = stringVector()
        draw(mut v, count)
        message = window.next(v)?
        if message.action == desktop.Action.Close { break }
        if message.key == "add" { count = count + 1 }
        if message.key == "reset" { count = 0 }
    }
}
```

To keep a binary or a locally signed Finder app, use a fresh destination. The app command uses ad hoc signing for local use. The launcher uses a same-name SVG next to the entry file for the app icon when present.

```sh
packages/vela-ui/ui build packages/vela-ui/desktop/counter.vel -o .build/counter
packages/vela-ui/ui app packages/vela-ui/desktop/admin.vel -o ".build/Vela Admin.app" --id org.example.velaadmin
```

### Distribute a Mac app

Use an Apple Silicon Mac with Xcode, a valid Developer ID Application certificate and its private key in Keychain, and a matching `notarytool` profile. List identity names with `security find-identity -v -p codesigning`. You can create a profile interactively with `xcrun notarytool store-credentials PROFILE`. Set `SIGN_ID` to the full identity name and `NOTARY_PROFILE` to the saved profile name. Choose your own bundle identifier and a fresh ZIP destination.

```sh
packages/vela-ui/ui release packages/vela-ui/desktop/admin.vel \
  -o "Vela Admin.zip" --id org.example.velaadmin --version 1.0 \
  --sign "$SIGN_ID" --notary-profile "$NOTARY_PROFILE"
```

`release` sets the app name from the ZIP filename, signs with the hardened runtime and a secure timestamp, and sends the packaged app to Apple. After acceptance it staples the ticket and rebuilds the ZIP. It checks the signature, ticket and Gatekeeper assessment on a fresh extraction before creating the destination file. The command leaves distribution to you.

## Desktop API

The [component module](desktop/desktop.vel) takes a mutable `stringVector` and a window-wide key for each node. A frame has one root. Close every group with `desktop.end(mut v)` except a virtual list, which uses `desktop.endList`. Set modifiers immediately after the node they describe. Duplicate keys, missing ends, zero grid columns and out-of-range selections return a checked failure.

| Calls in `desktop` | Behavior |
| --- | --- |
| `column`, `row`, `stack`, `grid`, `scroll` | Vertical flow, centered horizontal flow, layered views, equal columns or a native vertical scroller |
| `size`, `spacer`, `divider` | Sizes in points. Zero width shares the remaining row space. Zero height on a group measures its children. `desktop.grow` divides remaining height among flexible siblings. |
| `label`, `title`, `caption`, `icon`, `image` | System fonts, SF Symbols and local images with accessibility descriptions |
| `button`, `primary`, `checkbox`, `toggle` | Native buttons, checkboxes and switches. A switch uses its label for accessibility. Add a visible label or symbol beside it. |
| `field`, `editor` | Controlled single-line and multiline input. Store the returned text in your state on every change. |
| `slider`, `progress`, `spinner` | Percentages between 0 and 100 or an indeterminate activity indicator |
| `segments`, `select` | Newline-separated choices with zero-based indices |
| `foreground`, `background` | Six RGB hex digits without a prefix, or `accent`, `secondary` and `surface`. Apply text or symbol tint, a primary button color or a container background. |
| `disabled`, `tooltip`, `shortcut` | Enable or disable a control, add help, or assign a button Return, Escape or Command plus a lowercase character. |
| `canvas`, `ellipse`, `polygon`, `stroke` | Paint ordered shapes in a 0–1000 coordinate system with the origin at top left. Point strings alternate x and y values separated by spaces. |

For a virtual list, call `desktop.list` with the row count, row height, viewport height and latest scroll offset. Iterate the returned half-open range, give every row the specified height, and end with `desktop.endList`. Keep selection in your model keyed by row identity. The range includes one extra row on either side when available. Keep each logical extent below 100,000,000 points. Try [one million rows](desktop/million.vel), or use `desktop.viewport` to select both rows and columns.

### Events and effects

[`window.next(v)?`](desktop/window.vel) lays out and presents the view, then blocks until an event arrives. Read `event.action`, `event.key`, `event.value` and `event.number`. A `Click` identifies a button. A `Change` carries edited text, a zero-based choice, a percentage, or 0 or 1 for a switch or checkbox. `Submit` carries a field’s text on Return. A virtual list sends `Scroll` with its vertical offset in points. Redraw after `Resize` and leave the loop on `Close`.

- `window.focus(key)` moves focus when the next frame is presented. `window.after(key, ms)` schedules a one-shot `Timer` and replaces any pending timer with that key.
- `window.theme(desktop.Theme.System)` follows the system. Choose `Light` or `Dark` to override it. Use `window.fullscreen()` to toggle full screen and `window.quit()` to close.
- [`motion.advance`](desktop/motion.vel) integrates position and velocity. Pass elapsed time from `window.milliseconds()` and `window.reducedMotion()` to respect the user's motion preference.

Use [`kit`](desktop/kit.vel) for application controls, [`theme`](desktop/theme.vel) for semantic colors and [`table`](desktop/table.vel) for sorting, paging and selection. The [application guide](docs/desktop.md) covers reusable views, variable row heights, multiple windows, animation, actions and host services.

## Compatibility and offscreen rendering

Use the [Rust and C adapter](compat/) on macOS to run a GPUI 0.2.2 counter with Vela UI as its host. The [behavior checklist](docs/conformance.md) describes the scope of the comparison. The [state example](desktop/state_test.vel) exercises globals, record updates, subscription lifetimes and foreground jobs. The [text worker](desktop/text_worker.vel) sends a multiline UTF-8 message to a background process or Web Worker.

Use [offscreen](desktop/offscreen.vel) to draw opaque rectangles on Metal and read a completed frame. The [frame workloads](desktop/frames_bench.vel) exercise this path with a seat picker and a pixel editor. The [comparison harness](https://github.com/xcrap/vela/tree/main/bench/ui/frames) checks the returned pixels and shaped text independently of timings.

## Testing

The [behavior checklist](docs/conformance.md) maps the nine BloodUI example flows to Vela tests and describes the host boundaries. See [sprites](desktop/sprites.vel) for self-contained PNG and SVG assets and [the transfer test](desktop/transfer_test.vel) for headless drag delivery and a deterministic timer queue.

The [engine guide](docs/desktop.md#retained-layout-and-input) covers subtree reuse, hit testing, typed background work and text layout. On Apple Silicon, use `./vela ui bench --samples 11 --json .build/ui-frames.json` for headless stage timings. Choose a fresh report path. Use `./vela ui profile frames.json --hz 120` on an AppKit trace for measured frame budgets.

```sh
./vela run packages/vela-ui/desktop/desktop_test.vel
./vela run packages/vela-ui/desktop/engine_test.vel
./vela run packages/vela-ui/desktop/transfer_test.vel
node packages/vela-ui/tests/sprites.cjs  # requires Playwright and its Chromium and WebKit browsers
python3 -B packages/vela-ui/tests/engine.py
./vela run packages/vela-ui/desktop/features.vel
python3 -B packages/vela-ui/tests/desktop.py
python3 -B packages/vela-ui/tests/ui.py
```

The Vela programs exercise geometry, lists, selection, editing, motion and event handling without a display. The Python desktop suite also builds, drives and inspects AppKit controls on macOS. Offscreen snapshots require a macOS graphical session. They use settled motion and never open a visible window.

```sh
printf '%s\n' '[{"key":"add"},{"shortcut":"return"},{"width":500,"height":240}]' > .build/actions.json
packages/vela-ui/ui run packages/vela-ui/desktop/counter.vel --snapshot .build/counter.png --replay .build/actions.json --inspect .build/tree.json
```

Omit `--replay` for the first frame. Each action activates a key, supplies a string `value`, triggers a shortcut, or resizes the window. To submit a field, include `"submit":true`. A virtual scroll view takes a vertical offset as its value. The optional JSON inspection records the final native controls, labels, values and geometry. See [the integration tests](tests/desktop.py) for exact examples.

Run `packages/vela-ui/ui audit .build/tree.json --pixels --strict` to check the captured hierarchy. For optional integration tests use `python3 -B packages/vela-ui/tests/qt_host.py` with PySide6 Essentials or `node packages/vela-ui/tests/browser.cjs` with Playwright, Chromium and WebKit installed.

## HTML reports

The built-in `import ui` module works independently of the desktop adapter. Run an HTML program with `./vela run FILE.vel`.

```vela
import ui

fn main() {
    title = ui.heading("Inventory", "Current stock by warehouse")
    north = ui.metric("North", "12", "green")
    south = ui.metric("South", "8", "blue")
    body = ui.join(title, ui.metrics(ui.join(north, south)))
    writeFile("inventory.html", ui.page("Inventory", body))?
}
```

All components in [the UI module](src/ui.vel) return `ui.Html` except `ui.page`, which returns a complete document string, and the style helpers. Pass data through `ui.label` or the components' text parameters. They escape HTML, including quoted attribute values. Treat the raw `ui.Html(markup)` constructor and its writable field as a trusted-code escape hatch. Never pass user data directly to them.

| Component | Purpose |
| --- | --- |
| `empty`, `join`, `label` | Compose fragments or escape plain text |
| `masthead`, `heading`, `paragraph`, `details` | Structure a page and add a native disclosure |
| `metric`, `metrics`, `badge`, `key`, `bar` | Present values, statuses, legends and progress bars |
| `column`, `cell`, `measure`, `row`, `table` | Make a responsive table. A nonempty filter label adds a checkbox to show only rows with `flagged` set to true |
| `page` | Wrap the fragments with CSS, a viewport declaration and an escaped page title |

Colors are `green`, `red`, `blue`, `orange` or the default `neutral`. The table filter uses the CSS `:has()` selector. Table content remains readable without it.

Run `python3 packages/vela-ui/tests/ui.py` from the workspace root. The [dashboard](https://github.com/xcrap/vela-dashboard/blob/main/README.md) exercises the components on actual benchmark reports.

## License

Vela UI is available under the [MIT License](LICENSE).
