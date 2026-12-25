"""Recheck BlastWin on the Gen01 network, with cold per-search hash."""
import argparse
import json
from pathlib import Path
import statistics

from atomic_mate_probe import mates
from atomic_parallel_probe import NET, Session, positions, sha, summary
from atomic_pool_probe import fields


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('engine', type=Path)
    parser.add_argument('out', type=Path)
    parser.add_argument('--depth', type=int, default=7)
    parser.add_argument('--rounds', type=int, default=5)
    args = parser.parse_args()
    if not 1 <= args.depth <= 64 or args.rounds < 1:
        parser.error('depth must be 1..64 and rounds positive')
    if sha(NET) != 'd79ee2299cfe36e4414994c40df470a97da780eaab4e5aa31eb505e2e07af31c':
        parser.error('set BOOOT_TEST_NET to Gen01 v00')
    cases = dict(positions())
    del cases['game_44']  # early mate with BlastWin
    tactics = dict(mates())
    tactics['game_44'] = dict(positions())['game_44']
    args.out.mkdir(parents=True)
    settings = dict(Threads=1, Hash=16, BlastLMR='false', BlastQ='false', PersistentTT='false',
                    ReversibleTT='false', BoootTTMove='false')
    manifest = dict(engine=sha(args.engine), net=sha(NET), cases=cases, tactics=tactics,
                    settings=settings, depth=args.depth, rounds=args.rounds)
    (args.out / 'manifest.json').write_text(json.dumps(manifest, indent=2))
    session = Session(args.engine)
    times = {'off': [], 'on': []}
    try:
        options = session.setup()
        if not any(line.startswith('option name BlastWin type check default ') for line in options):
            raise ValueError('missing BlastWin')
        for key, value in settings.items():
            session.send(f'setoption name {key} value {value}')
        for i in range(-1, args.rounds + 2):
            profile = i >= args.rounds
            tactical = i > args.rounds
            session.send('setoption name SearchDiagnostics value ' + str(profile).lower())
            session.send('setoption name LMR value ' + str(not tactical).lower())
            results = {}
            for mode in (reversed(times) if i % 2 else times):
                session.send('setoption name BlastWin value ' + str(mode == 'on').lower())
                rows = {}
                for name, pos in (tactics if tactical else cases).items():
                    depth = 5 if i < 0 or tactical else args.depth
                    row = session.search(pos, f'go depth {depth}')
                    last = row['trace'][-1]
                    if last[0] != depth and last[1] != 'mate':
                        raise ValueError((mode, name, last))
                    if profile:
                        row['blast'] = fields(row, 'info string blast ')
                    rows[name] = row
                    if i < 0 and len(rows) == 2:
                        break
                if i < 0:
                    continue
                results[mode] = rows
                if not profile:
                    times[mode].append(summary(rows)[0])
                else:
                    print(mode, 'tactics' if tactical else 'general', 'nodes', summary(rows)[1],
                          'wins', sum(r['blast']['wins'] for r in rows.values()), flush=True)
                (args.out / f'{i}-{mode}.json').write_text(json.dumps(rows))
            if profile:
                for name, row in results['off'].items():
                    a, b = [results[m][name]['trace'][-1] for m in times]
                    if a[1:3] != b[1:3] or a[4] != b[4]:
                        print('difference', name, a, b, flush=True)
        print('ms', times, 'medians', {k: statistics.median(v) for k, v in times.items()})
    finally:
        session.close()


if __name__ == '__main__':
    main()
