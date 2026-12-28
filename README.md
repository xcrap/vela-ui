# UI kit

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

Run `python3 packages/vela-ui/tests/ui.py` from the workspace root. The [dashboard](../../apps/vela-dashboard/README.md) exercises the components on actual benchmark reports.
