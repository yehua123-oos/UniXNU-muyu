#!/usr/bin/env python3
"""muyu-verify.py — 离线自检：文档引用的文件在不在、脚本副本一致不一致、哈希对不对得上。

不联网、不碰设备。目的：让"这份仓库说的话有据可查"变成一条命令。

检查项：
  1. 所有 .md 里的相对链接 / 反引号路径，是否真实存在
  2. tools/ 与 tools/original/ 是否逐字节一致
  3. 文档里出现的 sha256（前 8 位以上）在同一文档里是否有对应文件名
  4. 每份 docs/history/ 文件是否在 docs/history/README.md 里被登记

用法: tools/muyu-verify.py [-v]
"""
import hashlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VERBOSE = '-v' in sys.argv

MD_LINK = re.compile(r'\[[^\]]*\]\(([^)\s]+)\)')
BACKTICK = re.compile(r'`([A-Za-z0-9_./-]+\.(?:md|sh|py|toml|img|dbr|bundle|sparse))`')
SHA = re.compile(r'\b([0-9a-f]{8,64})\b')


def md_files():
    return sorted(list(ROOT.glob('*.md')) + list(ROOT.glob('docs/**/*.md')))


def check_links():
    bad = []
    for f in md_files():
        text = f.read_text(encoding='utf-8', errors='replace')
        for m in MD_LINK.finditer(text):
            target = m.group(1)
            if target.startswith(('http://', 'https://', 'mailto:', '#')):
                continue
            target = target.split('#')[0]
            if not target:
                continue
            p = (f.parent / target).resolve()
            if not p.exists():
                bad.append((f.relative_to(ROOT), target))
        for m in BACKTICK.finditer(text):
            t = m.group(1)
            if t.startswith(('/', 'http')):
                continue
            cands = [(f.parent / t), (ROOT / t)]
            if not any(c.exists() for c in cands):
                # 允许是"将来要有的"文件名：只记录，不判定失败
                if VERBOSE:
                    print(f'  ~ 提及但不存在的文件: {t}  (in {f.relative_to(ROOT)})')
    return bad


def check_tool_copies():
    a, b = ROOT / 'tools', ROOT / 'tools' / 'original'
    if not b.is_dir():
        return []
    diffs = []
    for f in sorted(b.iterdir()):
        if not f.is_file() or f.name.startswith('.'):
            continue
        twin = a / f.name
        if not twin.exists():
            diffs.append((f.name, 'missing in tools/'))
            continue
        if hashlib.sha256(f.read_bytes()).hexdigest() != hashlib.sha256(twin.read_bytes()).hexdigest():
            diffs.append((f.name, 'content differs'))
    return diffs


def check_history_registered():
    idx = (ROOT / 'docs/history/README.md')
    if not idx.exists():
        return [('docs/history/README.md', 'missing')]
    text = idx.read_text(encoding='utf-8', errors='replace')
    missing = []
    for f in sorted((ROOT / 'docs/history').glob('*.md')):
        if f.name == 'README.md':
            continue
        if f.name not in text:
            missing.append(f.name)
    return missing


def check_hashes():
    """只核对「本仓库里、当前版本」的产物哈希。

    刻意不检查 docs/history/*：那是历史记录，引用的哈希属于**当时那个版本**
    （例如 build-gpu-fix.sh 在 11-16 是 c8223ae4，现在不是），其中还有设备 serial
    这种看起来像哈希的字符串。
    """
    problems = []
    fname_re = re.compile(r'([A-Za-z0-9_.-]+\.(?:img|dbr|bundle|sparse|sh|py|macho|zst))')
    hex_re = re.compile(r'\b([0-9a-f]{8,64})\b')
    for f in md_files():
        if 'history' in f.parts:
            continue
        for lineno, line in enumerate(f.read_text(encoding='utf-8', errors='replace').splitlines(), 1):
            if 'sha' not in line.lower():
                continue
            m = fname_re.search(line)
            if not m:
                continue
            name = m.group(1)
            cands = list(ROOT.glob(f'tools/{name}')) + list(ROOT.glob(f'fw/{name}')) + list(ROOT.glob(name))
            if not cands:
                continue            # 不在本仓库的产物（外部镜像/种子）跳过
            real = hashlib.sha256(cands[0].read_bytes()).hexdigest()
            frags = [h for h in hex_re.findall(line) if len(h) >= 8 and re.search('[a-f]', h)]
            if not frags:
                continue
            if not any(real.startswith(fr) for fr in frags):
                problems.append((f.relative_to(ROOT), lineno, name, frags[0], real[:16]))
    return problems


def check_operational_names():
    """操作性文档必须用 OPERATIONS.md 的规范名；出现历史别名只允许在对照表里。"""
    ops = ROOT / 'docs/OPERATIONS.md'
    if not ops.exists():
        return [('docs/OPERATIONS.md', 'missing')]
    canonical = ['fw/data-seed.img', 'fw/vendor_boot_base_96m.img']
    alias = ['fw/data-seed/muyu-data-200g.dbr', 'fw/vendor_boot_lite.img',
             '/tmp/muyu-static-system.bundle']
    ops_text = ops.read_text(encoding='utf-8')
    problems = []
    for name in canonical:
        if name not in ops_text:
            problems.append((('docs/OPERATIONS.md', f'canonical name missing: {name}')))
    # 别名只应出现在 OPERATIONS 的对照表与历史文档里
    for f in [ROOT / 'AGENTS.md', ROOT / 'REPRODUCE.md', ROOT / 'STATE.md', ROOT / 'FAILURES.md']:
        if not f.exists():
            continue
        t = f.read_text(encoding='utf-8')
        for a in alias:
            if a in t and 'OPERATIONS' not in t:
                problems.append((str(f.relative_to(ROOT)), f'alias {a} used without deferring to OPERATIONS'))
    return problems


def check_provenance():
    """PROVENANCE.sha256 必须与工作区一致；改了文档就重算，否则 CI 会红。"""
    f = ROOT / 'docs/PROVENANCE.sha256'
    if not f.exists():
        return [('docs/PROVENANCE.sha256', 'missing')]
    bad = []
    for line in f.read_text(encoding='utf-8').splitlines():
        if not line.strip():
            continue
        digest, _, path = line.partition('  ')
        fp = ROOT / path
        if not fp.exists():
            bad.append((path, 'listed but missing'))
            continue
        if hashlib.sha256(fp.read_bytes()).hexdigest() != digest:
            bad.append((path, 'hash stale (regenerate: mkprov)'))
    return bad


def check_staleness(max_age_days=7):
    """未标注"历史/决策/参考/时点"的文档，最新日期超过 max_age_days 就算过时。

    "今天"默认取仓库里出现的最晚日期，所以检查是确定的：不依赖运行时钟，
    CI 与本地结论一致。没有日期的未标注文档也算过时——日期本身就是标注。
    """
    import datetime
    docs = sorted(list(ROOT.glob('*.md')) + list(ROOT.glob('docs/*.md')) + list(ROOT.glob('docs/history/*.md')))
    dated, undated = [], []
    for f in docs:
        text = f.read_text(encoding='utf-8', errors='replace')
        head = text[:1500]
        if any(mark in head for mark in ('📌', '📅', '历史存档', '历史记录', '决策记录', '参考记录', '约定记录')):
            continue
        dates = [datetime.date(2026, int(m), int(d)) for m, d in re.findall(r'2026-(\d\d)-(\d\d)', text)]
        if not dates:
            undated.append(f.relative_to(ROOT))
        else:
            dated.append((max(dates), f.relative_to(ROOT)))
    if not dated and not undated:
        return []
    horizon = max([d for d, _ in dated], default=None)
    stale = []
    if horizon is not None:
        for d, f in dated:
            if (horizon - d).days > max_age_days:
                stale.append((str(f), f'{d} ({(horizon - d).days} 天前)'))
    for f in undated:
        stale.append((str(f), '无日期'))
    return stale


def main():
    fails = 0
    print('== muyu-verify ==')

    bad = check_links()
    print(f'[1] 文档链接: {"OK" if not bad else f"{len(bad)} 处失效"}')
    for f, t in bad:
        print(f'    ✗ {f}: {t}')
    fails += len(bad)

    diffs = check_tool_copies()
    print(f'[2] tools/ vs tools/original/: {"一致" if not diffs else f"{len(diffs)} 处不同"}')
    for n, why in diffs:
        print(f'    ✗ {n}: {why}')
    fails += len(diffs)

    missing = check_history_registered()
    print(f'[3] docs/history 登记: {"全登记" if not missing else f"{len(missing)} 份未登记"}')
    for n in missing:
        print(f'    ✗ {n}')
    fails += len(missing)

    hp = check_hashes()
    print(f'[4] 文档内哈希: {"对得上" if not hp else f"{len(hp)} 处不符"}')
    for f, ln, n, frag, real in hp:
        print(f'    ✗ {f}:{ln}: {n} 文档写 {frag}，实际 {real}')
    fails += len(hp)

    op = check_operational_names()
    print(f'[5] 操作性文档命名: {"一致" if not op else f"{len(op)} 处不一致"}')
    for item in op:
        if len(item) == 2:
            print(f'    ✗ {item[0]}: {item[1]}')
        else:
            print(f'    ✗ {item}')
    fails += len(op)

    pv = check_provenance()
    print(f'[6] PROVENANCE 与工作区: {"一致" if not pv else f"{len(pv)} 处过期"}')
    for item in pv:
        print(f'    ✗ {item[0]}: {item[1]}')
    fails += len(pv)

    st = check_staleness()
    print(f'[7] 未标注文档的时效: {"都在窗口内" if not st else f"{len(st)} 份过时"}')
    for name, why in st:
        print(f'    ✗ {name}: {why}')
    fails += len(st)

    print(f'== {"全部通过" if fails == 0 else f"{fails} 项待修"} ==')
    return 0 if fails == 0 else 1


if __name__ == '__main__':
    sys.exit(main())
