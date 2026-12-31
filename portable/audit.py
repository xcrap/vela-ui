"""Audit AppKit inspection files without an active GUI session."""
import argparse
from collections import defaultdict
import json
from pathlib import Path


def luminance(rgb):
    def linear(channel):
        return channel/12.92 if channel <= 0.04045 else ((channel+0.055)/1.055)**2.4
    channels = [linear(v/255) for v in bytes.fromhex(rgb)]
    return sum(a*b for a,b in zip(channels, (0.2126,0.7152,0.0722)))


def contrast(a, b):
    low, high = sorted((luminance(a), luminance(b)))
    return (high + .05)/(low + .05)


def audit(tree, pixels=False):
    issues, siblings = [], defaultdict(list)
    for key, node in tree.items():
        if node.get('hidden') or node['kind'] == 'space':
            continue
        x,y,w,h = node['frame']
        parent = node.get('parent', '')
        role = node['kind']

        def report(reason, detail):
            issues.append(dict(key=key, issue=reason, detail=detail))

        if node.get('dropped'):
            report('canvas', node['dropped'])
        if node.get('textWidth',0) > w and role in ('label','type','caption','title','action'):
            report('text-overflow', node['textWidth']-w)
        if node.get('textHeight',0) > h:
            report('text-overflow', node['textHeight']-h)
        if 0 < node.get('font',14) < 11:
            report('tiny-text', node['font'])
        if role in ('button','primary','action','checkbox','field','choice','radio','menu','search'):
            if min(w,h) < 24:
                report('small-target',[w,h])
            if not node.get('label'):
                report('missing-label',role)
        if parent in tree and tree[parent]['kind'] == 'stack' and w > 0 and h > 0:
            for other in siblings[parent]:
                front, back = sorted([key, other], key=lambda k:tree[k].get('z',0), reverse=True)
                if tree[front].get('z') == tree[back].get('z') or not tree[front].get('fill'):
                    continue
                a,b,c,d = tree[front]['frame']
                l,t,r,s = tree[back]['frame']
                if a <= l and b <= t and a+c >= l+r and b+d >= t+s:
                    issues.append(dict(key=back,issue='overdraw',detail=front))
            siblings[parent].append(key)
        if parent in tree and tree[parent]['kind'] not in ('stack','scroll'):
            a,b,c,d = tree[parent]['frame']
            if x < a-1 or y < b-1 or x+w > a+c+1 or y+h > b+d+1:
                report('clipped',parent)
            for other in siblings[parent]:
                a,b,c,d = tree[other]['frame']
                if min(x+w,a+c)-max(x,a)>1 and min(y+h,b+d)-max(y,b)>1:
                    report('overlap',other)
            siblings[parent].append(key)
        if pixels and node.get('enabled', True) and node.get('sampledContrast', 21) < 3:
            report('sampled-contrast', round(node['sampledContrast'], 2))
        fill, ink = node.get('fill'), node.get('ink')
        seen = set()
        while not fill and parent in tree and parent not in seen:
            seen.add(parent)
            fill = tree[parent].get('fill')
            parent = tree[parent].get('parent')
        if fill and ink and node.get('enabled',True) and node.get('textWidth',0):
            ratio = contrast(fill,ink)
            if ratio < (3 if node.get('font',14) >= 24 else 4.5):
                report('contrast',round(ratio,2))
    return issues


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('tree', type=Path)
    parser.add_argument('--strict',action='store_true')
    parser.add_argument('--pixels', action='store_true',
                        help='flag labels with less than 3:1 contrast in a captured native frame')
    args = parser.parse_args()
    tree = json.loads(args.tree.read_text(encoding='utf-8'))
    if args.pixels and not any('sampledContrast' in node for node in tree.values()):
        parser.error('no sampled text in tree, capture with --snapshot and --inspect')
    issues = audit(tree, args.pixels)
    print(json.dumps(issues, ensure_ascii=False))
    raise SystemExit(int(args.strict and bool(issues)))
