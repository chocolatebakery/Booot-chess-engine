"""Replay a fixed v17 sample with independent blast experiments, one worker."""
import argparse
from collections import Counter
import json
from pathlib import Path

from atomic_pv_probe import NET, iterations, run
from atomic_search_cost import positions, sha
from test_atomic_pv import replay


def measure(engine, pos, go, options, threads=1, disable_lmr=False):
    settings = dict(BlastWin='false', TreeRepetition='false', ReversibleTT='false', BoootTTMove='false')
    settings.update({name: 'true' for name in options})
    if disable_lmr:
        settings['LMR'] = 'false'
    row = run(engine, pos, go, threads, diagnostic=True,
              options=settings)
    replay(pos, row)
    stats = next(line for line in row['log'] if line.startswith('info string blast ')).split()[3:]
    counters = dict(zip(stats[::2], map(int, stats[1::2]), strict=True))
    return row, counters


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('engine', type=Path)
    parser.add_argument('out', type=Path)
    parser.add_argument('--depth', type=int, default=5)
    parser.add_argument('--no-lmr', action='store_true', help='Compare the immediate win shortcut without reductions')
    args = parser.parse_args()
    args.out.mkdir(parents=True)
    variants = {'off': (), 'win': ('BlastWin',), 'lmr': ('BlastLMR',),
                'defence': ('BlastWin', 'BlastQ')}
    if args.no_lmr:
        variants = {'off': (), 'win': ('BlastWin',)}
    totals = {key: Counter() for key in variants}
    differences = {key: [] for key in variants}
    for name, pos in positions():
        rows = {}
        for key, options in variants.items():
            row, stats = measure(args.engine, pos, f'go depth {args.depth}', options, disable_lmr=args.no_lmr)
            trace = list(iterations(row))
            if trace[-1][0] != args.depth and trace[-1][1] != 'mate':
                raise ValueError((name, key, trace))
            if key == 'off':
                original = trace
            for a, b in zip(original, trace):
                if a[1:3] != b[1:3] or a[4] != b[4]:
                    differences[key].append((name, a, b))
                    break
            stats['nodes'] = trace[-1][3]
            totals[key].update(stats)
            rows[key] = row
        (args.out / (name + '.json')).write_text(json.dumps(rows, indent=2))
    summary = dict(depth=args.depth, lmr=not args.no_lmr, engine=sha(args.engine), net=sha(NET),
                   totals=totals, first_move_or_score_difference=differences)
    (args.out / 'summary.json').write_text(json.dumps(summary, indent=2))
    print(json.dumps(totals, indent=2))


if __name__ == '__main__':
    main()
