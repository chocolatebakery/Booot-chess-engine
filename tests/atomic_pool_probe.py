"""Time the same root groups with and without worker reuse, then audit clocks."""
import argparse
import json
import statistics
from pathlib import Path

from atomic_parallel_probe import NET, Session, positions, sha, signature, summary


def fields(row, prefix, skip=0):
    line, = [s for s in row['log'] if s.startswith(prefix)]
    parts = line[len(prefix):].split()[skip:]
    return dict(zip(parts[::2], map(int, parts[1::2]), strict=True))


def verify(row, mode):
    result = fields(row, 'info string search end reason ', skip=1)
    if result['nodes'] - result['incomplete'] != row['trace'][-1][3]:
        raise ValueError('bad completed node count')
    if mode != 'serial':
        stats = fields(row, 'info string parallel ')
        expected = stats['slots'] * (min(stats['batches'], 1) if mode == 'on' else stats['batches'])
        if stats['pool'] != int(mode == 'on') or stats['created'] != expected:
            raise ValueError(stats)
        row['parallel'] = stats
    row['end'] = result


def sample(session, cases, mode, go, diagnostics):
    session.send('setoption name Threads value ' + ('1' if mode == 'serial' else '6'))
    session.send('setoption name SearchDiagnostics value ' + str(diagnostics).lower())
    if mode != 'original':
        session.send('setoption name BoootWorkerPool value ' + str(mode == 'on').lower())
    rows = {}
    for name, pos in cases.items():
        # Reset the time manager between independent positions.
        session.send('ucinewgame')
        row = session.search(pos, go)
        if not row['trace'] or (go.startswith('go depth ') and row['trace'][-1][0] != int(go.split()[2])):
            raise ValueError((mode, name, row))
        if diagnostics:
            verify(row, mode)
        rows[name] = row
    return rows


def summarize(out):
    results = {}
    for label in ('fixed', 'profile', 'clock'):
        for mode in ('original', 'serial', 'off', 'on'):
            series = [json.loads(p.read_text()) for p in sorted(out.glob(f'{label}-*-{mode}.json'))]
            if not series:
                continue
            rows = [r for s in series for r in s.values()]
            totals = dict(rounds=len(series), searches=len(rows),
                          median_series_ms=statistics.median(summary(s)[0] for s in series),
                          mean_depth=statistics.mean(r['trace'][-1][0] for r in rows))
            if label != 'fixed':
                totals['incomplete'] = sum(r['end']['incomplete'] for r in rows)
                totals['nodes'] = sum(r['end']['nodes'] for r in rows)
                totals['interrupted'] = sum(r['end']['incomplete'] > 0 for r in rows)
                if mode != 'serial':
                    stats = [r['parallel'] for r in rows]
                    totals['created'] = sum(s['created'] for s in stats)
                    totals['mean_ms'] = {
                        k: statistics.mean(s[k] * 1000 / s['hz'] for s in stats)
                        for k in ('serial', 'dispatch', 'wait', 'release', 'spread', 'work', 'idle')}
            results.setdefault(label, {})[mode] = totals
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('engine', type=Path)
    parser.add_argument('baseline', type=Path)
    parser.add_argument('out', type=Path)
    parser.add_argument('--depth', type=int, default=7)
    parser.add_argument('--rounds', type=int, default=4)
    parser.add_argument('--clock-rounds', type=int, default=2)
    args = parser.parse_args()
    if not (1 <= args.depth <= 64 and args.rounds >= 1 and args.clock_rounds >= 0):
        parser.error('invalid depth or repetitions')
    args.out.mkdir(parents=True)
    cases = dict(positions())
    del cases['game_44']  # early mate stop differs between serial and parallel
    manifest = dict(engine=sha(args.engine), baseline=sha(args.baseline), net=sha(NET),
                    cases=cases, depth=args.depth, rounds=args.rounds, clock_rounds=args.clock_rounds)
    (args.out/'manifest.json').write_text(json.dumps(manifest, indent=2))
    sessions = []
    try:
        for path in (args.baseline, args.engine):
            s = Session(path)
            sessions.append(s)
            options = s.setup()
            s.send('setoption name Hash value 16')
            s.send('setoption name PersistentTT value false')
            s.send('setoption name BoootProbCut value off')
        if 'option name BoootWorkerPool type check default false' not in options:
            raise ValueError('missing worker pool')
        reference = None
        for label, go, modes, rounds in [
                ('warm', 'go depth 5', ['original', 'off', 'on'], 1),
                ('fixed', f'go depth {args.depth}', ['original', 'off', 'on'], args.rounds),
                ('profile', f'go depth {args.depth}', ['off', 'on'], 2),
                ('clock', 'go wtime 5100 btime 5100 winc 100 binc 100',
                 ['serial', 'off', 'on'], args.clock_rounds)]:
            times = {key: [] for key in modes}
            for i in range(rounds):
                skip = (i // 2) % len(modes)
                order = modes[skip:] + modes[:skip]
                for mode in (order if i % 2 == 0 else reversed(order)):
                    rows = sample(sessions[int(mode != 'original')], cases, mode, go,
                                  label in ('profile', 'clock'))
                    (args.out/f'{label}-{i}-{mode}.json').write_text(json.dumps(rows))
                    if label in ('fixed', 'profile'):
                        if reference is None:
                            reference = signature(rows)
                        if signature(rows) != reference:
                            raise ValueError(f'changed search in {label}, round {i}, {mode}')
                    times[mode].append(summary(rows)[0])
                    print(label, i, mode, round(times[mode][-1]), flush=True)
            if rounds:
                print(label, {k: round(statistics.median(v), 1) for k, v in times.items()}, flush=True)
    finally:
        for s in sessions:
            s.close()
    (args.out/'summary.json').write_text(json.dumps(summarize(args.out), indent=2))


if __name__ == '__main__':
    main()
