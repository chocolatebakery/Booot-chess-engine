"""Pair engine-reported time with go-to-bestmove latency on two builds."""
import argparse
import json
import statistics
import time
from pathlib import Path

from atomic_pv_probe import NET
from atomic_persistent_probe import sequence
from atomic_search_cost import sha
from test_atomic_clock import timing
from test_persistent_tt import Session


def check_sequence(session, out):
    session.send('setoption name Threads value 1')
    data = {}
    for mode in ('cold', 'warm'):
        data[mode] = sequence(session, mode == 'warm', 'go movetime 50', diagnostics=True)
    for size, persistent in [(16, 'false'), (1, 'false'), (16, 'true')]:
        session.send(f'setoption name Hash value {size}')
        session.send(f'setoption name PersistentTT value {persistent}')
        session.search(go='go movetime 1')
        data[f'tiny-{size}-{persistent}'] = [measure(session, 'go movetime 1') for _ in range(12)]
    for name, rows in data.items():
        wall = [r['elapsed_ms'] for r in rows]
        print(name, 'reported', sorted({timing(r)[2] for r in rows}),
              'wall median/max', round(statistics.median(wall), 3), round(max(wall), 3))
    (out / 'sequence.json').write_text(json.dumps(data))


def measure(session, go):
    row = session.search(go=go)
    budget, reason, reported, nodes = timing(row)
    if 'nodes' in go:
        if reason != 'nodes' or nodes != 120000:
            raise RuntimeError(row)
    elif reason != 'time':
        raise RuntimeError(row)
    return dict(budget=budget, reported=reported, nodes=nodes, **row)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('baseline', type=Path)
    parser.add_argument('candidate', type=Path)
    parser.add_argument('out', type=Path)
    args = parser.parse_args()
    paths = dict(old=args.baseline, new=args.candidate)
    args.out.mkdir(parents=True)
    manifest = dict(binaries={name: sha(path) for name, path in paths.items()},
                    network=sha(NET), timer=str(time.get_clock_info('perf_counter')),
                    position='startpos', hash_mib=16, persistent=False, pairs=12)
    (args.out / 'manifest.json').write_text(json.dumps(manifest, indent=2))
    sessions = {}
    try:
        for name, path in paths.items():
            sessions[name] = Session(path)
            sessions[name].setup()
            sessions[name].send('setoption name Hash value 16')
            sessions[name].send('setoption name PersistentTT value false')
        for threads in (1, 4):
            for s in sessions.values():
                s.send(f'setoption name Threads value {threads}')
            limits = [f'movetime {ms}' for ms in (1, 5, 20, 50, 100)]
            limits.append('wtime 900 winc 40')
            if threads == 1:
                limits.extend(['nodes 120000', 'nodes 120000 movetime 10000'])
            for limit in limits:
                pairs = []
                for i in range(-1, manifest['pairs']):
                    order = ('old', 'new') if i % 2 == 0 else ('new', 'old')
                    pair = {key: measure(sessions[key], 'go ' + limit) for key in order}
                    if 'nodes' in limit and any(pair['old'][k] != pair['new'][k]
                                                for k in ('trace', 'pv', 'bestmove')):
                        raise RuntimeError('fixed-node tree changed')
                    if i >= 0:
                        pairs.append(pair)
                filename = f'{threads}t-' + limit.replace(' ', '-') + '.json'
                (args.out / filename).write_text(json.dumps(pairs))
                print(threads, limit, flush=True)
                for name in paths:
                    wall = [p[name]['elapsed_ms'] for p in pairs]
                    internal = [p[name]['reported'] for p in pairs]
                    print(name, 'reported', min(internal), max(internal), 'wall min/median/max',
                          *(round(f(wall), 3) for f in (min, statistics.median, max)), flush=True)
        check_sequence(sessions['new'], args.out)
    finally:
        for s in sessions.values():
            s.close()


if __name__ == '__main__':
    main()
