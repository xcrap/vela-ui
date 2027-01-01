"""Measure Vela's headless frame stages serially. Preserve raw nanoseconds."""
import argparse
import json
from pathlib import Path
import platform
import statistics
import subprocess
import tempfile

PACKAGE = Path(__file__).resolve().parents[1]
ROOT = PACKAGE.parents[1]
CASES = {f'dashboard_table_{n}_{event}': (event,n)
         for n in (30,300,3000) for event in ('refresh','hover','scroll')}
CASES['dashboard_table_3000_click'] = ('click',3000)
CASES.update({'realistic_ui_'+task: (task,0) for task in (
    'full_refresh','cursor_blink','typing','editor_scroll','project_panel_navigation',
    'agent_streaming','hover','window_resize','font_zoom')})
CASES.update(uniform_list_1m_scroll=('uniform',1000000), rebuild_50k_virt=('virtual',50000),
             rebuild_50k_eager=('eager',50000), resize_10k_virt=('virtual',10000),
             resize_10k_eager=('eager',10000), grid_13k_virt=('grid_virtual',13000),
             grid_13k_eager=('grid',13000))


CASES.update(dashboard_table_3000_compile_frame=('compile', 3000),
             static_repaint=('static',48), editor_typing=('edit',48),
             dynamic_list_churn_virt=('churn',10000), side_spring_split=('split',200))
CASES.update({f'interactive_rows_{n}': ('interactive',n) for n in (30,300,3000)})
MICRO = {'micro_point_hit':256, 'micro_point_hit_all':256, 'micro_caret_move':256,
         'micro_cold_wrap':16, 'micro_warm_shape':512, 'micro_rewrap':32}
CASES.update({name:(name,0) for name in MICRO})


def run(exe, name, count):
    task, size = CASES[name]
    result = subprocess.run([exe, task, str(size), str(count)], capture_output=True, text=True, timeout=300)
    if result.returncode:
        raise ValueError(f'{name} exited with {result.returncode} {result.stderr[-500:]}')
    rows = [list(map(int, row.split())) for row in result.stdout.splitlines()]
    if len(rows) != count or any(len(row) != 5 or min(row[:3]) < 0 or row[3] < 1 for row in rows):
        raise ValueError(f'{name} returned incomplete samples')
    if name in MICRO:
        ops = MICRO[name]
        if any(row[3] != ops or not row[4] for row in rows):
            raise ValueError(f'{name} invalid batch size or checksum')
        elapsed = [row[0]/ops for row in rows]
        return dict(name=name, median_ns=statistics.median(elapsed), p95_ns=sorted(elapsed)[(95*count-1)//100],
                    batch_size=ops, batches=[dict(elapsed_ns=row[0], checksum=row[4]) for row in rows])
    if task == 'interactive':
        expected = size*20
    elif task == 'uniform':
        expected = 24000000
    elif name.startswith('dashboard_table_'):
        expected = 40 + size*44
    elif size in (10000,50000):
        expected = size*34
    elif size == 13000:
        expected = 260*28
    else:
        expected = None
    if expected is not None and any(row[-1] != expected for row in rows):
        raise ValueError(f'{name} extent differs from {expected}: {rows[0][-1]}')
    elapsed = [sum(row[:3]) for row in rows]
    return dict(name=name, median_ns=statistics.median(elapsed), p95_ns=sorted(elapsed)[(95*count-1)//100],
                frames=rows)


def main():
    parser = argparse.ArgumentParser(prog='ui bench')
    parser.add_argument('--samples', type=int, default=11)
    parser.add_argument('--case', choices=list(CASES), action='append')
    parser.add_argument('--json', type=Path)
    args = parser.parse_args()
    if not 1 <= args.samples <= 10000:
        parser.error('expected 1 to 10000 frames')
    if args.json and args.json.exists():
        parser.error('choose a new report file')
    report = dict(machine=platform.machine(), platform=platform.system(), warmup=3, rows=[],
                  stages=['build_ns','layout_ns','display_list_ns','commands','extent'],
                  scope='Headless elapsed times. Text microbenchmarks call Core Text. Frame tests exclude font shaping, mounting and presentation.',
                  dashboard='Refresh rebuilds the entire tree. Hover, scroll and click retain the validated layout and compile clipped commands after changing paint or offset.',
                  picking='A y-axis index is constructed before timing repeated picks.',
                  comparable=False)
    errors = []
    with tempfile.TemporaryDirectory() as tmp:
        exe = Path(tmp)/'frames'
        subprocess.run([PACKAGE/'ui','build',PACKAGE/'desktop/performance.vel','-o',exe], cwd=ROOT, check=True)
        for name in args.case or CASES:
            try:
                row = run(exe, name, args.samples)
                report['rows'].append(row)
                print(f"{name:42} median {row['median_ns']/1e6:9.4f} ms    p95 {row['p95_ns']/1e6:9.4f} ms",flush=True)
            except (ValueError, subprocess.TimeoutExpired) as exc:
                errors.append(dict(name=name, error=str(exc)))
                print(str(exc), flush=True)
    report['errors'] = errors
    if args.json:
        with args.json.open('x') as out:
            json.dump(report, out, indent=2)
            out.write('\n')
    if errors:
        raise SystemExit(1)


if __name__ == '__main__':
    main()
