#!/usr/bin/env python3
"""muyu-round-report.py — 单轮时间线报告。

输入一轮的 msgbuf.txt（read-sheng-log.py --decode 的产物），输出：
  * 每条探针（MUYU XXX / SWAPD / SWAPT ...）的出现次数、首次/末次时间、40 s 分桶峰值
  * 计数器类字段（sub/done/offers/frames/calls/procs/n）的首值与末值 —— 一眼看出停在哪
  * SWAPD / SWAPT 单独拆开：wait 与 timeout 要和 offer 与 complete 分开看

用法:
  tools/muyu-round-report.py logs/<TAG>-logs/muyu-XXXX/msgbuf.txt
  tools/muyu-round-report.py <msgbuf.txt> --bucket 40 --json
  tools/muyu-round-report.py --selftest          # 不接设备、不用真日志也能验

依据: docs/AUTOLOOP.md §2（这份脚本是 HANDOFF-17-GPU-AND-AUTOLOOP.md §3.2 里
      muyu-round-report.py 的重建版；原文只给了用途，没有给实现）。
"""
import json
import re
import sys
from collections import OrderedDict, defaultdict

# 时间戳：XNU 常见三种写法
TS_PATTERNS = [
    re.compile(r'^\[\s*(\d+\.\d+)\s*\]'),          # [ 123.456789]
    re.compile(r'^\s*(\d+\.\d+)\s*:'),             # 123.456789:
    re.compile(r'\bts=(\d+\.\d+)'),                # ts=123.456789
]
# 探针前缀：MUYU <WORD>（COLD/FWEDGE/BEAT/...），DATA 特例化为 MUYU DATA HB
MUYU_TAG = re.compile(r'\bMUYU\s+([A-Z][A-Z0-9_]{1,15})')
BARE_TAGS = ('SWAPD', 'SWAPT', 'CPROW', 'FWEDGE')
KEY_VALUE = re.compile(r'\b([A-Za-z_][A-Za-z0-9_]*)=([0-9]+(?:\.[0-9]+)?|[0-9]+/[0-9]+|[0-9]+@[0-9]+)')

MONOTONIC_HINT = re.compile(r'^(sub|done|offers|offered|delivered|frames|calls|procs|n|rows|acc|rej|sw)$')


def parse_ts(line):
    for p in TS_PATTERNS:
        m = p.search(line)
        if m:
            try:
                return float(m.group(1))
            except ValueError:
                pass
    return None


def tag_of(line):
    m = MUYU_TAG.search(line)
    if m:
        word = m.group(1)
        if word == 'DATA':
            return 'MUYU DATA HB'
        return 'MUYU ' + word
    for kw in BARE_TAGS:
        if re.search(r'\b' + kw + r'\b', line):
            return kw
    return None


def num_of(v):
    """'1/2' -> [1,2]；'477@450' -> [477,450]；'5' -> [5]"""
    if '/' in v:
        try:
            return [float(x) for x in v.split('/') if x]
        except ValueError:
            return []
    if '@' in v:
        try:
            return [float(x) for x in v.split('@') if x]
        except ValueError:
            return []
    try:
        return [float(v)]
    except ValueError:
        return []


def report(path, bucket=40.0):
    rows = []                      # (ts, tag, rawline, kvdict)
    untimestamped = 0
    with open(path, encoding='utf-8', errors='replace') as fh:
        for line in fh:
            line = line.rstrip('\n')
            if not line:
                continue
            tag = tag_of(line)
            if not tag:
                continue
            ts = parse_ts(line)
            if ts is None:
                untimestamped += 1
                ts = rows[-1][0] if rows else 0.0
            kv = {}
            for k, v in KEY_VALUE.findall(line):
                kv[k] = v
            rows.append((ts, tag, line, kv))

    if not rows:
        return {'file': path, 'probes': {}, 'note': '没有识别到任何探针行'}

    t0 = min(r[0] for r in rows)
    t1 = max(r[0] for r in rows)

    probes = OrderedDict()
    for ts, tag, line, kv in rows:
        p = probes.setdefault(tag, {'count': 0, 'first': None, 'last': None,
                                    'kv_first': {}, 'kv_last': {}, 'buckets': defaultdict(int),
                                    'sample': line})
        p['count'] += 1
        rel = ts - t0
        if p['first'] is None or rel < p['first']:
            p['first'] = rel
        if p['last'] is None or rel > p['last']:
            p['last'] = rel
        p['buckets'][int(rel // bucket)] += 1
        for k, v in kv.items():
            if k not in p['kv_first']:
                p['kv_first'][k] = v
            p['kv_last'][k] = v

    # 单调计数器：首末不同就是“在推进”，相同就是“停住了”
    for tag, p in probes.items():
        mono = {}
        for k, v_first in p['kv_first'].items():
            if k in p['kv_last'] and MONOTONIC_HINT.match(k):
                a, b = num_of(v_first), num_of(p['kv_last'][k])
                if a and b:
                    mono[k] = {'first': v_first, 'last': p['kv_last'][k],
                               'moved': a[0] != b[0]}
        p['monotonic'] = mono
        peak_b = max(p['buckets'].items(), key=lambda kv: kv[1]) if p['buckets'] else (0, 0)
        p['peak_bucket'] = {'start_s': peak_b[0] * bucket, 'count': peak_b[1]}

    return {
        'file': path,
        'window_s': round(t1 - t0, 3),
        'lines': len(rows),
        'untimestamped': untimestamped,
        'bucket_s': bucket,
        'probes': {k: {kk: vv for kk, vv in v.items() if kk != 'buckets'} for k, v in probes.items()},
        'buckets': {k: dict(sorted(v['buckets'].items())) for k, v in probes.items()},
    }


def render(rep):
    out = []
    out.append(f"# {rep['file']}")
    if 'note' in rep:
        out.append(rep['note'])
        return '\n'.join(out)
    out.append(f"窗口 {rep['window_s']}s · 探针行 {rep['lines']} · 无时间戳 {rep['untimestamped']} · 分桶 {rep['bucket_s']}s")
    out.append('')
    out.append('| 探针 | 次数 | 首次(s) | 末次(s) | 峰值桶 | 计数器 首→末 | 判读 |')
    out.append('| --- | --- | --- | --- | --- | --- | --- |')
    for tag, p in sorted(rep['probes'].items(), key=lambda kv: -kv[1]['count']):
        mono = p.get('monotonic') or {}
        mono_txt = ', '.join(f"{k} {v['first']}→{v['last']}" for k, v in list(mono.items())[:3]) or '—'
        moved = [v['moved'] for v in mono.values()]
        if p['count'] < 2:
            verdict = '单样本（不能判趋势）'
        elif moved and not any(moved):
            verdict = '**停住**（计数器不动）'
        elif moved and any(moved):
            verdict = '在推进'
        else:
            verdict = '—'
        pk = p.get('peak_bucket') or {}
        out.append(f"| `{tag}` | {p['count']} | {round(p['first'],3)} | {round(p['last'],3)} | "
                   f"{pk.get('start_s', 0)}s×{pk.get('count', 0)} | {mono_txt} | {verdict} |")
    out.append('')
    swap = {k: v for k, v in rep['probes'].items() if k.startswith('SWAPT') or k.startswith('SWAPD')}
    if swap:
        out.append('## SWAP 拆分（offer/complete 与 wait/timeout 必须分开看）')
        for tag, p in swap.items():
            kv = p.get('kv_last') or {}
            out.append(f"- `{tag}` 末值: " + ', '.join(f'{k}={v}' for k, v in kv.items()))
        out.append('')
    return '\n'.join(out)


SELFTEST = """\
[   10.000000]: MUYU COLD X7 S0 ph7 h1 f100 H1 r11 a0 c1 v0 d40050001 q157
[   10.002000]: MUYU COLD D0 P ok ok ok skip io0 pw11
[   94.000000]: MUYU BEAT t=94s sub=5 off=0 acc=0 rej=0 sb=0 procs=2
[  137.000000]: SWAPD done n=1
[  137.800000]: SWAPT offered=1 delivered=1 o=1 c=1 w=2 to=1
[  175.000000]: MUYU BEAT t=175s sub=14 off=3 acc=3 rej=0 sb=1 procs=206
[  233.000000]: MUYU FWEDGE sub=14 done=13 wait=46 to=9
[  233.500000]: MUYU DATA HB t=233 n=204 ld=R bb=R sb=R sw=7143@649 aks=90/616
"""


def main(argv):
    if '--selftest' in argv:
        import tempfile, os
        fd, tmp = tempfile.mkstemp(suffix='.txt')
        with os.fdopen(fd, 'w') as fh:
            fh.write(SELFTEST)
        rep = report(tmp)
        os.unlink(tmp)
        print(render(rep))
        # 断言：停住检测必须能抓到 FWEDGE 的 sub=14 done=13
        fw = rep['probes'].get('MUYU FWEDGE')
        assert fw, 'selftest: 没解析到 MUYU FWEDGE'
        assert fw['count'] == 1
        beat = rep['probes'].get('MUYU BEAT')
        assert beat and beat['monotonic']['sub']['moved'] is True, 'selftest: BEAT sub 应该判为推进'
        print('\nSELFTEST PASS')
        return 0

    args = [a for a in argv[1:] if not a.startswith('--')]
    if not args:
        print(__doc__)
        return 2
    bucket = 40.0
    if '--bucket' in argv:
        bucket = float(argv[argv.index('--bucket') + 1])
    rep = report(args[0], bucket)
    if '--json' in argv:
        print(json.dumps(rep, ensure_ascii=False, indent=1))
    else:
        print(render(rep))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
