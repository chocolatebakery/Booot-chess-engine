"""Compare fixed-depth Atomic searches at a fixed total hash budget."""
import argparse
import json
import statistics
from pathlib import Path

from atomic_search_cost import NET, positions, sha
from test_persistent_tt import Session


def run_series(session, cases, depth, hash_mb, mode):
    threads = 1 if mode == 'serial-wide' else int(mode)
    for key, value in dict(Threads=threads, Hash=hash_mb, PersistentTT='false',
                           Aspiration='false' if mode == 'serial-wide' else 'true',
                           BoootProbCut='off', SearchDiagnostics='false').items():
        session.send(f'setoption name {key} value {value}')
    rows = {}
    for name, pos in cases.items():
        row = session.search(pos, f'go depth {depth}')
        if not row['trace'] or row['trace'][-1][0] != depth:
            raise RuntimeError((mode, name, row))
        rows[name] = row
    return rows


def signature(rows):
    return {k: (list(map(tuple, r['trace'])), r['pv'], r['bestmove']) for k, r in rows.items()}


def summary(rows):
    ms = sum(r['elapsed_ms'] for r in rows.values())
    nodes = sum(r['trace'][-1][3] for r in rows.values())
    return ms, nodes, 1000 * nodes / ms


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('engine', type=Path)
    parser.add_argument('out', type=Path)
    parser.add_argument('--depth', type=int, default=7)
    parser.add_argument('--hash-mb', type=int, default=16)
    parser.add_argument('--rounds', type=int, default=4)
    parser.add_argument('--threads', type=int, nargs='+', default=[1, 2, 4, 6, 8])
    parser.add_argument('--wide', action='store_true', help='also run one thread without aspiration')
    args = parser.parse_args()
    if not (1 <= args.hash_mb <= 1024 and 1 <= args.depth <= 64 and args.rounds >= 1
            and len(set(args.threads)) == len(args.threads)
            and all(1 <= t <= 64 for t in args.threads)):
        parser.error('invalid budget, depth, rounds or thread counts')
    args.out.mkdir(parents=True)
    modes = list(map(str, args.threads)) + (['serial-wide'] if args.wide else [])
    cases = dict(positions())
    # The parallel root stops at a mate score, the serial root keeps deepening.
    # game_44 already has mate in four at D5. Compare this separately.
    del cases['game_44']
    results = {mode: [] for mode in modes}
    signatures = {}
    session = Session(args.engine)
    try:
        options = session.setup()
        manifest = dict(engine=sha(args.engine), network=sha(NET), hash_mb=args.hash_mb,
                        cases=cases, depth=args.depth, modes=modes, rounds=args.rounds, uci=options)
        (args.out/'manifest.json').write_text(json.dumps(manifest, indent=2))
        for mode in modes:
            run_series(session, dict(list(cases.items())[:2]), min(args.depth, 6), args.hash_mb, mode)
        for i in range(args.rounds):
            # Reverse adjacent rounds to balance startup and thermal drift.
            shift = i // 2 % len(modes)
            order = modes[shift:] + modes[:shift]
            for mode in (order if i % 2 == 0 else reversed(order)):
                rows = run_series(session, cases, args.depth, args.hash_mb, mode)
                (args.out/f'{i}-{mode}.json').write_text(json.dumps(rows))
                sig = signature(rows)
                if signatures.setdefault(mode, sig) != sig:
                    raise RuntimeError(f'non-repeatable iterations at {mode} threads')
                results[mode].append(summary(rows))
                print(i, mode, *map(round, results[mode][-1]), flush=True)
        stats = {k: list(map(statistics.median, zip(*v))) for k, v in results.items()}
        (args.out/'medians.json').write_text(json.dumps(stats, indent=2))
        print('Median total ms, nodes, NPS', stats)
    finally:
        session.close()


if __name__ == '__main__':
    main()
