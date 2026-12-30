# Vela UI

Build a native macOS window in Vela or compose a self-contained [HTML report](#html-reports). Desktop apps own their data, describe the view in Vela and receive one event at a time. Vela computes the layout. The [AppKit adapter](native/) supplies native controls, text editing, accessibility labels and the event queue.

<img src="docs/trail-pack.png" width="420" alt="Trail Pack, a Vela packing checklist with Mount Pico drawn on a canvas">

## Run the examples

Use a [full Vela workspace](https://github.com/xcrap/vela/blob/main/docs/workspace.md) on Apple Silicon macOS with Xcode Command Line Tools and Rust installed. The package launcher explicitly selects the [legacy Vela driver](https://github.com/xcrap/vela/blob/main/docs/bootstrap.md#legacy-compiler) for custom native linking. The portable layout and motion tests use the standalone Vela compiler.

```sh
git clone --recurse-submodules https://github.com/xcrap/vela.git
cd vela
packages/vela-ui/ui run packages/vela-ui/desktop/counter.vel
packages/vela-ui/ui run packages/vela-ui/desktop/checklist.vel
packages/vela-ui/ui run packages/vela-ui/desktop/gallery.vel
packages/vela-ui/ui run packages/vela-ui/desktop/list.vel
```

| Example | Try it |
| --- | --- |
| [Counter](desktop/counter.vel) | Press Return to increment and Command-R to reset. |
| [Trail Pack](desktop/checklist.vel) | Add an item, press Return, check it, filter the list and switch themes. See [the state updates and drawing](desktop/trip.vel). |
| [Spring lab](desktop/gallery.vel) | Change the response and damping, then reverse direction with Command-L and Command-R. Write notes in a multiline editor. |
| [10,000 rows](desktop/list.vel) | Check an item, scroll away and return. Only the visible range and a small margin have controls. |

### Your first window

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

To keep a binary or a locally signed Finder app, use a fresh destination. The app command uses ad hoc signing for local use. Distribution signing and notarization are separate steps.

```sh
packages/vela-ui/ui build packages/vela-ui/desktop/counter.vel -o .build/counter
packages/vela-ui/ui app packages/vela-ui/desktop/checklist.vel -o ".build/Trail Pack.app" --id org.example.trailpack
```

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

For a virtual list, call `desktop.list` with the row count, row height, viewport height and latest scroll offset. Iterate the returned half-open range, give every row the specified height, and end with `desktop.endList`. Keep selection in your model keyed by row identity. The range includes one extra row on either side when available. The current limit is below 1,000,000 points of total content height.

### Events and effects

[`window.next(v)?`](desktop/window.vel) lays out and presents the view, then blocks until an event arrives. Read `event.action`, `event.key`, `event.value` and `event.number`. A `Click` identifies a button. A `Change` carries edited text, a zero-based choice, a percentage, or 0 or 1 for a switch or checkbox. `Submit` carries a field’s text on Return. A virtual list sends `Scroll` with its vertical offset in points. Redraw after `Resize` and leave the loop on `Close`.

- `window.focus(key)` moves focus when the next frame is presented. `window.after(key, ms)` schedules a one-shot `Timer` and replaces any pending timer with that key.
- `window.theme(desktop.Theme.System)` follows the system. Choose `Light` or `Dark` to override it. Use `window.fullscreen()` to toggle full screen and `window.quit()` to close.
- [`motion.advance`](desktop/motion.vel) integrates position and velocity. Pass elapsed time from `window.milliseconds()` and `window.reducedMotion()` to respect the user's motion preference.

This release supports one Apple Silicon macOS window per process. Its initial content size is the minimum size. The examples keep data in memory. Rendering uses AppKit and Core Animation. Other native window backends, multiple windows and custom GPU pipelines are outside this release.

## Testing

```sh
./vela run packages/vela-ui/desktop/desktop_test.vel
python3 -B packages/vela-ui/tests/desktop.py
python3 -B packages/vela-ui/tests/ui.py
```

The first command exercises geometry, validation, list boundaries, checklist state and motion without a display. The Python desktop suite also builds, drives and inspects AppKit controls on macOS. Offscreen snapshots require a macOS graphical session. They use settled motion and never open a visible window.

```sh
printf '%s\n' '[{"key":"add"},{"shortcut":"return"},{"width":500,"height":240}]' > .build/actions.json
packages/vela-ui/ui run packages/vela-ui/desktop/counter.vel --snapshot .build/counter.png --replay .build/actions.json --inspect .build/tree.json
```

Omit `--replay` for the first frame. Each action activates a key, supplies a string `value`, triggers a shortcut, or resizes the window. To submit a field, include `"submit":true`. A virtual scroll view takes a vertical offset as its value. The optional JSON inspection records the final native controls, labels, values and geometry. See [the integration tests](tests/desktop.py) for exact examples.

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
