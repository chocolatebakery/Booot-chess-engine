"""Replay a fixed set of positions with ProbCut off, in audit, and on."""
import argparse
from collections import Counter
import json
from pathlib import Path
import random

from atomic_mate_probe import NET, Session, mates, mode_counters, positions, sha


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('engine', type=Path)
    parser.add_argument('out', type=Path)
    parser.add_argument('--depth', type=int, default=7)
    source = parser.add_mutually_exclusive_group()
    source.add_argument('--epd', type=Path, help='sample 64 openings without replacement')
    source.add_argument('--mates', action='store_true')
    args = parser.parse_args()
    if not 6 <= args.depth <= 64:
        parser.error('ProbCut first becomes eligible at root depth 6')
    if args.out.exists():
        parser.error('choose a new output file')
    report = dict(engine=sha(args.engine), net=sha(NET), depth=args.depth, records=[])
    cases = list(mates() if args.mates else positions())
    if args.epd:
        openings = args.epd.read_text(encoding='utf-8-sig').splitlines()
        report.update(book=sha(args.epd), seed=20261224)
        indices = random.Random(report['seed']).sample(range(len(openings)), 64)
        cases = [(i, 'position fen ' + ' '.join(openings[i].split()[:4]) + ' 0 1') for i in indices]
    session = Session(args.engine)
    totals = Counter()
    try:
        session.setup()
        for label, pos in cases:
            rows = {}
            for mode in ('off', 'audit', 'on'):
                session.send('setoption name BoootProbCut value ' + mode)
                rows[mode] = session.search(pos, f'go depth {args.depth}')
            ref, audit, active = rows.values()
            stats = mode_counters(audit, 'probcut')
            report['records'].append(dict(idx=label, pos=pos, rows=rows))
            if (stats['mode'] != 1 or mode_counters(active, 'probcut')['mode'] != 2 or
                    stats['verified'] != stats['cutoffs'] or ref['pv'] != audit['pv'] or
                    ref['bestmove'] != audit['bestmove'] or
                    ref['trace'][-1][3] + stats['probe_nodes'] != audit['trace'][-1][3] or
                    [t[:3] for t in ref['trace']] != [t[:3] for t in audit['trace']]):
                raise ValueError(f'ProbCut audit diverged at {label}')
            totals.update({k: v for k, v in stats.items() if k != 'mode'})
            totals['on_cutoffs'] += mode_counters(active, 'probcut')['cutoffs']
            totals['changed_moves'] += int(ref['bestmove'] != active['bestmove'])
            for mode in ('off', 'on'):
                totals[mode + '_nodes'] += rows[mode]['trace'][-1][3]
            old, new = ref['trace'][-1][1:3], active['trace'][-1][1:3]
            if old != new and 'mate' in (old[0], new[0]):
                totals['mate_changes'] += 1
                print(label, old, new)
            if stats['misses']:
                print(label, [x for x in audit['log'] if 'probcut_sample' in x])
    finally:
        session.close()
        with args.out.open('x', encoding='utf-8') as output:
            json.dump(dict(report, totals=totals), output)
    print(json.dumps(totals))
    if totals['lost_mates'] or totals['mate_changes']:
        raise ValueError('review mate differences before testing strength')


if __name__ == '__main__':
    main()
