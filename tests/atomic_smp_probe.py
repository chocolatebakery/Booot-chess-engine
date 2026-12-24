"""Compare independent iterations against the split root at equal total Hash."""
import argparse
import json
import statistics
from pathlib import Path

from atomic_parallel_probe import NET, Session, positions, sha, summary
from atomic_pool_probe import fields


def audit(row):
    smp = fields(row, 'info string smp ')
    workers = [fields({'log': [line]}, 'info string smpworker ')
               for line in row['log'] if line.startswith('info string smpworker ')]
    end = fields(row, 'info string search end reason ', 1)
    if not workers or [w['id'] for w in workers] != list(range(smp['workers'])):
        raise ValueError(workers)
    best = max(workers, key=lambda w: (w['depth'], w['score']))
    completed = sum(w['completed'] for w in workers)
    if (best['id'] != smp['winner'] or best['depth'] != smp['depth']
            or smp['depth'] != end['completed']
            or sum(w['nodes'] for w in workers) != end['nodes']
            or completed != end['nodes'] - end['incomplete']):
        raise ValueError((smp, workers, end))
    if row['trace']:
        depth, kind, score, nodes, _ = row['trace'][-1]
        if (depth != smp['depth'] or nodes != completed
                or (kind == 'cp' and score != best['score'])):
            raise ValueError((row['trace'], best, completed))
    elif smp['depth'] or completed:
        raise ValueError(smp)
    return smp


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('engine', type=Path)
    parser.add_argument('out', type=Path)
    parser.add_argument('--depth', type=int, default=7)
    parser.add_argument('--rounds', type=int, default=2)
    parser.add_argument('--movetime', type=int, help='fixed ms instead of fixed depth')
    parser.add_argument('--shared', action='store_true',
                        help='compare split, SMP and SMP with shallow score sharing at six threads')
    args = parser.parse_args()
    if not 1 <= args.depth <= 64 or args.rounds < 1:
        parser.error('depth must be 1..64 and rounds positive')
    if args.movetime is not None and args.movetime < 1:
        parser.error('movetime must be positive')
    go = f'go movetime {args.movetime}' if args.movetime else f'go depth {args.depth}'
    cases = dict(positions())
    del cases['game_44']  # early mate in split-root search
    settings = dict(Hash=16, PersistentTT='false', BoootProbCut='off')
    modes = {'serial': (1, 'false'), 'split': (6, 'false'), 'smp': (6, 'true')}
    if args.shared:
        del modes['serial']
        modes['shared'] = (6, 'true')
    args.out.mkdir(parents=True)
    manifest = dict(engine=sha(args.engine), net=sha(NET), cases=cases, settings=settings,
                    go=go, rounds=args.rounds, modes=modes)
    (args.out / 'manifest.json').write_text(json.dumps(manifest, indent=2))
    times = {key: [] for key in modes}
    session = Session(args.engine)
    try:
        options = session.setup()
        if 'option name BoootSMP type check default false' not in options:
            raise ValueError('missing BoootSMP')
        if args.shared and 'option name BoootSharedTT type check default false' not in options:
            raise ValueError('missing BoootSharedTT')
        for key, value in settings.items():
            session.send(f'setoption name {key} value {value}')
        for i in range(-1, args.rounds + 1):
            profile = i == args.rounds
            session.send('setoption name SearchDiagnostics value ' + str(profile).lower())
            for mode in (reversed(modes) if i % 2 else modes):
                threads, enabled = modes[mode]
                session.send(f'setoption name Threads value {threads}')
                session.send(f'setoption name BoootSMP value {enabled}')
                if args.shared:
                    session.send('setoption name BoootSharedTT value ' + str(mode == 'shared').lower())
                rows = {}
                for name, pos in cases.items():
                    row = session.search(pos, 'go depth 5' if i < 0 else go)
                    if not row['trace'] or (i >= 0 and not args.movetime
                                            and row['trace'][-1][0] != args.depth):
                        raise ValueError((mode, name, row))
                    if profile and enabled == 'true':
                        row['smp'] = audit(row)
                        if mode == 'shared':
                            stat = fields(row, 'info string sharedtt ')
                            if (not stat['shared'] or stat['cuts'] > stat['probes']
                                    or stat['private'] + stat['shared'] > settings['Hash'] * 1024**2):
                                raise ValueError((name, stat))
                            row['shared'] = stat
                    rows[name] = row
                    if i < 0 and len(rows) == 2:
                        break
                if i < 0:
                    continue
                (args.out / f'{i}-{mode}.json').write_text(json.dumps(rows))
                if not profile:
                    times[mode].append(summary(rows)[0])
                else:
                    total = sum(fields(r, 'info string search end reason ', 1)['nodes']
                                for r in rows.values())
                    print(mode, 'median ms', round(statistics.median(times[mode]), 1),
                          'profile nodes', total, 'profile depth',
                          round(statistics.mean(r['trace'][-1][0] for r in rows.values()), 2))
                    if mode == 'shared':
                        print('foreign cuts', sum(r['shared']['cuts'] for r in rows.values()))
                    if enabled == 'true':
                        print('helper wins', sum(r['smp']['winner'] != 0 for r in rows.values()),
                              'hits', sum(r['smp']['hits'] for r in rows.values()))
    finally:
        session.close()


if __name__ == '__main__':
    main()
