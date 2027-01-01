"""Summarize measured frame stages. A budget overrun is not a measured dropped frame."""
import argparse
import json
import math
from pathlib import Path


def stats(values, hz):
    if not values or not all(isinstance(v, (int, float)) and math.isfinite(v) and v >= 0 for v in values):
        raise ValueError('expected nonempty finite, nonnegative timings')
    ordered = sorted(values)
    result = {'p'+str(q): ordered[math.ceil(q*len(ordered)/100)-1] for q in (50, 90, 95, 99)}
    return dict(result, max=ordered[-1], samples=len(values),
                overruns=sum(v*hz > 1_000_000 for v in values))


def profile(rows, hz):
    if not isinstance(rows, list) or not rows or not all(isinstance(row, dict) for row in rows):
        raise ValueError('expected an array of frame records')
    if not 1 <= hz <= 1000:
        raise ValueError('expected 1 to 1000 Hz')
    result = dict(hz=hz, budgetMicros=1_000_000/hz, frames=len(rows))
    for stage in ('layoutMicros', 'mountMicros', 'frameMicros'):
        if all(stage in row for row in rows):
            result[stage] = stats([row[stage] for row in rows], hz)
    delays = [row['eventToMountMicros'] for row in rows if 'eventToMountMicros' in row]
    if delays:
        result['eventToMountMicros'] = stats(delays, hz)
    if all('coalescedTicks' in r for r in rows):
        result['coalescedTicks'] = sum(r['coalescedTicks'] for r in rows)
    if 'mountMicros' not in result:
        raise ValueError('missing mount timings')
    for field in ('liveBytes', 'liveBlocks', 'views'):
        if all(field in row for row in rows):
            result[field] = dict(peak=max(row[field] for row in rows), last=rows[-1][field])
    result['reusedLayouts'] = sum(bool(r.get('reusedLayout')) for r in rows)
    result['slowestFrames'] = [dict(frame=row.get('frame'), phase=row.get('phase'), micros=elapsed)
                               for elapsed, _, row in sorted(((row.get('frameMicros', row['mountMicros']), i, row)
                               for i, row in enumerate(rows)), reverse=True)[:5]]
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(prog='ui profile')
    parser.add_argument('trace', type=Path)
    parser.add_argument('--hz', type=int, default=60)
    args = parser.parse_args()
    try:
        print(json.dumps(profile(json.loads(args.trace.read_text()), args.hz), indent=2))
    except (ValueError, OSError) as exc:
        parser.error(str(exc))
