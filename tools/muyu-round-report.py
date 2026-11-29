#!/usr/bin/env python3
"""One page per round: what the kernel actually did, read from the decoded message buffer.

Every unattended round is judged from the same handful of lines, and reading them by hand invites the two mistakes that have
already cost rounds: taking a counter's last value as a rate ("offers=9" says nothing about when), and reading a thread id
held across samples as a spin when an idle CPU shows the same shape. So this prints the *timeline* of each probe (first and
last time, count, and the peak per-40-second bucket) instead of a total, and separates the two counters that always get
confused: MUYU SWAPD's w/to (waitSwap calls and its timeouts) from o/c (frames offered and completed).

Usage: tools/muyu-round-report.py logs/vendor_boot_gpu_fix233-logs/muyu-XXXX/msgbuf.txt
"""
import re
import sys
from collections import Counter

LINE = re.compile(r'^\[\s*(\d+\.\d+)\]:\s*(.*)$')


def parse(path):
    entries = []
    with open(path, errors='replace') as handle:
        for raw in handle:
            match = LINE.match(raw)
            if match:
                entries.append((float(match.group(1)), match.group(2).strip()))
    return entries


def span(items):
    if not items:
        return 'never'
    return '%d/%d s' % (items[0], items[-1])


def buckets(times, width=40):
    counts = Counter(int(t // width) * width for t in times)
    return ' '.join('%d:%d' % (start, counts[start]) for start in sorted(counts))


def field(text, key, default='-'):
    match = re.search(r'\b%s=([^ ]+)' % re.escape(key), text)
    return match.group(1) if match else default


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else 'msgbuf.txt'
    entries = parse(path)
    if not entries:
        sys.exit('no timestamped lines in %s' % path)
    print('round %s' % path)
    print('kernel message buffer: %d lines, last line at %.0f s' % (len(entries), entries[-1][0]))

    for probe in ('MUYU STALL', 'MUYU STUCK'):
        hits = [(t, text) for t, text in entries if text.startswith(probe)]
        print('\n%s: %d' % (probe, len(hits)))
        if not hits:
            continue
        print('  span %s' % span([t for t, _ in hits]))
        if probe == 'MUYU STALL':
            last = hits[-1][1]
            print('  last: %s' % last[:160])
            print('  buckets %s' % buckets([t for t, _ in hits]))
        else:
            worst = Counter()
            for _, text in hits:
                worst[field(text, 'tid')] += 1
            print('  most repeated: %s' % ', '.join('%s x%d' % (k, v) for k, v in worst.most_common(4)))

    counters = ('MUYU SB ', 'MUYU SWAPD offer', 'MUYU SWAPD wait', 'MUYU SWAPD done', 'MUYU CLOSE',
                'MUYU POISON', 'MUYU FACK', 'MUYU UMJ', 'MUYU SWAPT', 'MUYU FBW', 'MUYU CLKP')
    print('\nGPU path')
    for probe in counters:
        hits = [(t, text) for t, text in entries if text.startswith(probe)]
        line = '  %-20s %-4d span %s' % (probe.strip(), len(hits), span([t for t, _ in hits]))
        if probe in ('MUYU SB ', 'MUYU SWAPD offer') and hits:
            line += '  buckets %s' % buckets([t for t, _ in hits])
        print(line)
        if probe in ('MUYU SWAPT', 'MUYU FBW', 'MUYU CLOSE') and hits:
            for _, text in hits[-3:]:
                print('      %s' % text[:150])

    print('\ninput')
    for probe in ('NATIVE-NVT', 'MUYU USHB'):
        hits = [(t, text) for t, text in entries if text.startswith(probe)]
        print('  %-20s %-4d span %s' % (probe, len(hits), span([t for t, _ in hits])))
        if hits:
            print('      %s' % hits[-1][1][:150])


if __name__ == '__main__':
    main()
