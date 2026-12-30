# Building a Vela application

[Run the examples](../README.md#run-the-examples) from the root of the Vela workspace. The [counter](../desktop/counter.vel) is the smallest example. [Vela Admin](../desktop/admin.vel) shows how the pieces fit together in a larger app.

## From input to a new frame

1. Keep durable data in an application model. [Stories](../desktop/stories.vel) assigns each new row a stable ID and stores the archive flag separately from publication status.
2. Describe the current screen in a fresh `stringVector`. [The workspace](../desktop/workspace.vel) chooses a sidebar or compact menu based on window width. Each control has a stable key. Use `desktop.attach` to prefix keys in a reusable subtree and `desktop.local` to remove its scope from incoming events.
3. Call `window.next(v)?` for one window. For repeated layouts use `window.nextCached(v, mut previous, mut frames)?`. Allocate one previous description and one vector of frames per window outside the loop. Text and appearance updates still reach the host when geometry can be reused.
4. Handle the returned event. [Flow](../desktop/flow.vel) maps an action and key to an application enum and retains the original event for its value. Use `issue` and `accept` to discard stale or duplicate replies. Queue effects with `flow.queue` and apply them with `services.perform` after updating state.
5. The next frame reflects the change. Break the loop on `Close`. For [several windows](../desktop/multi.vel), create a document, panel or HUD using `window.create`, select each by name and call `window.show`. Then call `window.wait` once. `window.current` identifies the source.

## Controls and layout

| Task | Where to start |
| --- | --- |
| Style a view | Pass a [palette and density](../desktop/theme.vel) to [kit](../desktop/kit.vel). Use `action`, `iconButton`, `nav`, `type`, `avatar`, `badge`, `keycap`, `rule` and `card`. A symbol-only button still needs a label. |
| Collect input | Use `mixed`, `radios`, `tabs`, `dropdown`, `search`, `password`, `input` or `slider`. A range has two separately focusable sliders. Read fractional values from `event.value`. |
| Present feedback | Use `notice`, `meter`, `skeleton`, `counter` and `toast`. The app decides when to dismiss a toast, whether to queue another and how to undo an operation. |
| Open a panel | Put `kit.overlay` last in a stack. Choose a centered dialog or a trailing drawer. Finish with `kit.finishOverlay`. Escape and outside clicks send `Dismiss`. The native and browser hosts restrict focus to the open panel. |
| Place children | Use `desktop.size`, `bounds`, `weight`, `align`, `padding`, `edges` and `rtl`. Horizontal weights share available width in rows and grids. `services.measureLabel` can size a label using AppKit text metrics. |
| Build a table | [Table](../desktop/table.vel) sorts row IDs stably, clamps empty and final pages, moves columns and renders headings and a pager. Selection stores inclusions or exclusions. Reset it on query changes and retain it across pages. Keep the header outside the scrolling body. |
| Virtualize rows | `desktop.list` takes fixed heights. Use `desktop.heights` and `variableList` for static offsets, or [rowindex](../desktop/rowindex.vel) for frequent updates. Its Fenwick tree supports logarithmic lookup and resizing. `resize` returns the corrected scroll offset. `section` takes sorted section starts and returns the pinned heading index. See [sections](../desktop/sections.vel). |
| Share an editor document | [Document](../desktop/document.vel) computes a splice between two revisions, rejects stale edits and invalid UTF-8 boundaries and remaps a selection. Use `kit.rich` and `kit.span` for styled read-only text. AppKit selection services use UTF-16 offsets. |
| Draw and animate | [Path](../desktop/path.vel) adds curves, arcs, clipping, alpha, gradients, shadows and background materials. [Motion](../desktop/motion.vel) provides springs, easing, named tracks, handoff and a clock with pause and single stepping. Call `desktop.animate` on keyed nodes for native position, resize and appearance transitions. Respect reduced motion. |
| Handle input | `desktop.clickable` activates a row or card. Add a meaningful `semantics` label. `desktop.pointer` opts into pointer input. AppKit routes drag, hover, scroll wheel, key and focus events. See [the component example](../desktop/widgets.vel). |

## Native services

[Services](../desktop/services.vel) wraps AppKit file panels, menus, alerts, popovers, clipboard, screen geometry, focus, selection, editing history, external wakeups and window policy. File selection and alerts return events. Use `window.after` for a single timer, `window.frame` for repeated updates and `window.cancel` to stop them. Prefer `window.announce` for transient feedback that should reach a screen reader.

A bundled application can request notifications or use its own Keychain records. Keep user defaults for ordinary preferences. The [terminal module](../desktop/terminal.vel) starts a trusted absolute executable only on an explicit request. It exposes a local pseudo-terminal, line input, resizing and bounded output. It does not interpret terminal graphics or implement a full VT emulator.

The [Metal example](../desktop/gpu.vel) compiles an app-supplied fragment function named `paint` on a full-screen triangle. A changed source or surface size triggers a new draw. The host reads the texture back for display and capture. `path.plan` validates ordered passes with one input per pass and computes last use. The application remains responsible for scheduling its renderer.

## Portable hosts

The [portable launcher](../portable/host.py) stages sibling Vela modules in a temporary directory, substitutes [stream](../desktop/stream.vel) for the AppKit window module and builds an executable using the workspace compiler. The model and layout run in a local Vela process. Reserve stdout for the view stream.

Use Python 3 on macOS or a supported Linux checkout. The browser host prints a loopback URL and serves one session until you press Control-C. It needs that process running. The Qt renderer additionally requires PySide6 Essentials in the active Python environment.

```sh
packages/vela-ui/ui web packages/vela-ui/desktop/admin.vel
python3 -m pip install PySide6-Essentials
packages/vela-ui/ui qt packages/vela-ui/desktop/admin.vel
```

For Windows, the experimental split configuration runs the Qt view on Windows and the Vela process inside WSL. Install PySide6 Essentials in Windows Python. Adjust both Linux paths for the workspace in WSL.

```powershell
py packages/vela-ui/portable/qt.py wsl.exe /home/me/vela/packages/vela-ui/ui pipe /home/me/vela/packages/vela-ui/desktop/admin.vel
```

The [UIKit](../mobile/VelaSurface.swift) and [Android](../mobile/VelaSurface.java) embedding views accept frames through `present` on the UI thread. Supply a transport in the containing application. Forward `onEvent` or `Events.event` to the process and present the next complete frame. These sources require a containing mobile project and a running Vela host.

Portable hosts support a single surface. The shared set covers the admin example, including inputs, buttons, list views and layout. Each renderer supplies its own controls. AppKit-specific services, the Metal renderer and multiple native windows require the Mac launcher. Check `services.capabilities()` before using optional services.

## Replay and inspection

Native snapshot replay activates real controls. Put `--snapshot` first. The inspection tree includes layout, visibility, labels, accessibility roles, focus, text widths, colors and dropped drawing commands.

```sh
mkdir -p .build
printf '%s\n' '[{"key":"filter","value":"2"}]' > .build/admin-actions.json
packages/vela-ui/ui run packages/vela-ui/desktop/admin.vel --snapshot .build/admin.png --replay .build/admin-actions.json --inspect .build/admin.json
packages/vela-ui/ui audit .build/admin.json --pixels --strict
```

The audit checks bounds, overlap, small targets, text width, missing labels and declared contrast. `--pixels` also flags sampled contrast below 3:1 on fully visible labels and actions. It compares the lightest and darkest sampled pixels in each text region. Icons, images or gradients can affect that estimate. Review the image alongside the report. `--strict` exits with an error on findings. For a live Mac window, use `window.capture`, `window.inspect` and `services.diagnostics` for a screenshot, tree and frame counters.

For tests without a display use portable replay. It sends events directly to the Vela loop and prints the final frame as JSON.

```sh
printf '%s\n' '[{"action":1,"key":"filter","value":"2"},{"action":4,"width":390,"height":844}]' > .build/admin-events.json
packages/vela-ui/ui replay packages/vela-ui/desktop/admin.vel --steps .build/admin-events.json
```

`ui pipe FILE.vel` writes one JSON frame per line. Read the initial frame before writing the first event. Send one JSON object per line and wait for its response. Use a numeric `action`, string `key` and `value`, optional viewport `width` and `height` and boolean `reduced`. The first actions are click (0), change (1), submit (2), timer (3), resize (4), close (5), scroll (6), dismiss (7) and menu (8). See [the action enum](../desktop/desktop.vel) for the full order.
