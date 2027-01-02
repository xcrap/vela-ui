"""Install editable components and their Vela imports from this checkout."""
import argparse
import json
from pathlib import Path
import re
import sys

SOURCE = Path(__file__).resolve().parents[1] / "desktop"
COMPONENTS = {
    "theme": "theme", "button": "kit.action", "badge": "kit.badge",
    "card": "kit.card", "input": "kit.input", "separator": "kit.rule",
    "avatar": "controls.avatar", "progress": "kit.meter", "tabs": "controls.tabs",
    "dialog": "kit.overlay", "table": "table", "drawer": "controls.drawer",
    "list": "desktop.list", "sections": "rowindex", "toast": "notice",
    "editor": "document", "keyboard": "keyboard", "motion": "motion",
    "window": "window", "services": "services", "typography": "textstyle",
    "transfer": "transfer", "timers": "timers", "lines": "lines", "sprite": "desktop.sprite",
    "events": "events", "state": "state", "executor": "executor", "offscreen": "offscreen",
    "session": "session", "tasks": "tasks", "reactive": "reactive", "canvas": "path", "scene": "scene",
}


def modules(names):
    found = {}
    pending = [COMPONENTS[name].partition('.')[0] for name in names]
    while pending:
        module = pending.pop()
        if module in found:
            continue
        source = SOURCE / (module + '.vel')
        data = source.read_bytes()
        found[module] = data
        for dep in re.findall(r'^import (\w+)$', data.decode(), re.M):
            if (SOURCE / (dep + '.vel')).is_file():
                pending.append(dep)
    return found


def install(names, dest):
    files = modules(names)
    if not dest.is_dir():
        raise ValueError(f'expected an existing project directory at {dest}')
    missing = {}
    conflicts = []
    for module, data in sorted(files.items()):
        path = dest / (module + '.vel')
        if path.is_symlink() or (path.exists() and (not path.is_file() or path.read_bytes() != data)):
            conflicts.append(path.name)
        elif not path.exists():
            missing[path] = data
    if conflicts:
        raise ValueError('local changes preserved in ' + ', '.join(conflicts))
    created = []
    try:
        for path, data in missing.items():
            with path.open('xb') as f:
                created.append(path)
                f.write(data)
    except OSError:
        for path in created:
            path.unlink(missing_ok=True)
        raise
    return [p.name for p in created]


def main():
    parser = argparse.ArgumentParser(prog='ui')
    parser.add_argument('command', choices=['add', 'list'])
    parser.add_argument('names', nargs='*')
    parser.add_argument('--dir', type=Path, default=Path.cwd())
    parser.add_argument('--json', action='store_true')
    args = parser.parse_args()
    if args.command == 'list':
        if args.names:
            parser.error('list takes no component names')
        items = {name: dict(api=api, modules=sorted(modules([name]))) for name, api in sorted(COMPONENTS.items())}
        print(json.dumps(items, indent=2) if args.json else '\n'.join(f"{n:14} {c['api']}" for n, c in items.items()))
        return
    if not args.names or any(n not in COMPONENTS for n in args.names):
        parser.error('expected component names from ui list')
    try:
        added = install(args.names, args.dir)
    except (ValueError, OSError) as exc:
        sys.exit(f'ui add failed — {exc}')
    print(json.dumps(added) if args.json else ', '.join(added) or 'Already installed')


if __name__ == '__main__':
    main()
