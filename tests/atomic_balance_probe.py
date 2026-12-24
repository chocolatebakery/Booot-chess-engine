"""Paired fixed-depth comparisons of root assignment and worker lifetime."""
import argparse
import json
from pathlib import Path
import random
import statistics

from atomic_parallel_probe import NET, Session, positions, sha, signature, summary
from atomic_pool_probe import fields, verify


MODES = {'base': (False, False), 'pool': (True, False),
         'balance': (False, True), 'both': (True, True)}


def run(s, mode, cases, depth, diagnostics):
    pool, balance = MODES[mode]
    for key, enabled in [('BoootWorkerPool', pool), ('BoootRootBalance', balance),
                         ('SearchDiagnostics', diagnostics)]:
        s.send(f'setoption name {key} value {str(enabled).lower()}')
    rows = {}
    for name, pos in cases.items():
        row = s.search(pos, f'go depth {depth}')
        last = row['trace'][-1]
        if last[0] != depth and last[1] != 'mate':
            raise ValueError((mode, name, last))
        if diagnostics:
            verify(row, 'on' if pool else 'off')
            stats = fields(row, 'info string rootbalance ')
            eligible = balance and row['parallel']['slots'] >= 2
            if stats['enabled'] != int(eligible) or stats['samples'] != (last[0] if eligible else 0):
                raise ValueError((name, stats))
            if not 0 <= stats['shifted'] <= stats['planned'] <= max(0, last[0] - 5):
                raise ValueError((name, stats))
            row['balance'] = stats
        rows[name] = row
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('engine', type=Path)
    parser.add_argument('out', type=Path)
    parser.add_argument('--depth', type=int, default=7)
    parser.add_argument('--rounds', type=int, default=2)
    parser.add_argument('--epd', type=Path, help='instead use 32 sampled openings')
    args = parser.parse_args()
    if not 6 <= args.depth <= 64 or args.rounds < 1:
        parser.error('depth must be 6..64 and rounds positive')
    cases = dict(positions())
    del cases['game_44']
    if args.epd:
        lines = args.epd.read_text(encoding='utf-8-sig').splitlines()
        indices = random.Random(20261225).sample(range(len(lines)), 32)
        cases = {str(i): 'position fen ' + ' '.join(lines[i].split()[:4]) + ' 0 1' for i in indices}
    args.out.mkdir(parents=True)
    settings = dict(Threads=6, Hash=16, PersistentTT='false', BoootProbCut='off')
    manifest = dict(engine=sha(args.engine), net=sha(NET), cases=cases, settings=settings,
                    depth=args.depth, rounds=args.rounds, modes=MODES)
    (args.out/'manifest.json').write_text(json.dumps(manifest, indent=2))
    session = Session(args.engine)
    refs, diagnostics = {}, {}
    times = {key: [] for key in MODES}
    try:
        options = session.setup()
        for key in ('BoootWorkerPool', 'BoootRootBalance'):
            if f'option name {key} type check default false' not in options:
                raise ValueError(key)
        for key, value in settings.items():
            session.send(f'setoption name {key} value {value}')
        for mode in MODES:
            run(session, mode, dict(list(cases.items())[:2]), 5, False)
        for i in range(args.rounds + 1):
            profile = i == args.rounds
            for mode in (reversed(MODES) if i % 2 else MODES):
                rows = run(session, mode, cases, args.depth, profile)
                (args.out/f'{i}-{mode}.json').write_text(json.dumps(rows))
                # The pool must preserve the exact search under either split.
                key = MODES[mode][1]
                if signature(refs.setdefault(key, rows)) != signature(rows):
                    raise ValueError(f'non-repeatable {mode} at round {i}')
                if profile:
                    diagnostics[mode] = rows
                else:
                    times[mode].append(summary(rows)[0])
                print(i, mode, *map(round, summary(rows)), flush=True)
    finally:
        session.close()
    results = {}
    for mode, rows in diagnostics.items():
        counts = {k: sum(row['balance'][k] for row in rows.values())
                  for k in ('planned', 'shifted', 'largest', 'groups')}
        spread_ms = sum(r['parallel']['spread'] * 1000 / r['parallel']['hz'] for r in rows.values())
        results[mode] = dict(ms=statistics.median(times[mode]), nodes=summary(rows)[1],
                             spread_ms=spread_ms, **counts)
    for name in cases:
        a, b = [refs[flag][name]['trace'][-1] for flag in (False, True)]
        if (a[1] == 'mate' or b[1] == 'mate') and a[1:3] != b[1:3]:
            raise ValueError(f'check mate scores at {name}: {a} {b}')
    print(results)
    (args.out/'summary.json').write_text(json.dumps(results, indent=2))


if __name__ == '__main__':
    main()
