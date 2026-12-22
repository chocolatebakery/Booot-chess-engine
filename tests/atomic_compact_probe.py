"""Compare TT-5 at equal capacity and at equal memory against the clock build."""
import argparse
import json
import statistics
import subprocess
from pathlib import Path

from atomic_pv_probe import NET
from atomic_search_cost import positions, sha
from test_persistent_tt import Session


def sample(session, limit):
    results = {}
    for name, pos in positions():
        row = session.search(pos, 'go ' + limit)
        if not row['trace'] or (limit.startswith('depth ') and
                                row['trace'][-1][0] != int(limit.split()[1])):
            raise RuntimeError((name, row))
        results[name] = {k: row[k] for k in ('elapsed_ms', 'bestmove', 'trace', 'pv')}
    return results


def compare(pair, equal_slots=False):
    totals = {}
    for key, rows in pair.items():
        totals[key] = dict(ms=sum(row['elapsed_ms'] for row in rows.values()),
                           nodes=sum(row['trace'][-1][3] for row in rows.values()),
                           depth=statistics.mean(row['trace'][-1][0] for row in rows.values()))
    changed = []
    for name, old in pair['old'].items():
        new = pair['new'][name]
        if equal_slots and any(old[k] != new[k] for k in ('trace', 'pv', 'bestmove')):
            raise AssertionError((name, old, new))
        if old['bestmove'] != new['bestmove']:
            changed.append(name)
    return dict(**totals, changed=changed)


def datagen(paths, out):
    for name, engine in paths.items():
        dest = out / (name + '.bin')
        command = (f'booot_datagen seed 167284 base_seed 167284 count 1024 out "{dest}" '
                   f'threads 2 network "{NET.resolve()}" book NONE nodes 500 soft_nodes 200 '
                   'depth 4 opening_limit -1\nquit\n')
        subprocess.run([engine], input=command, text=True, check=True, timeout=120)
        if dest.stat().st_size != 1024 * 32:
            raise RuntimeError(dest)
    if sha(out/'old.bin') != sha(out/'new.bin'):
        raise RuntimeError('datagen changed')
    return sha(out/'new.bin')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('baseline', type=Path)
    parser.add_argument('candidate', type=Path)
    parser.add_argument('out', type=Path)
    args = parser.parse_args()
    paths = dict(old=args.baseline.resolve(), new=args.candidate.resolve())
    out = args.out.resolve()
    out.mkdir(parents=True)
    manifest = dict(binaries={k: sha(p) for k, p in paths.items()}, net=sha(NET),
                    positions=dict(positions()), bullet=datagen(paths, out))
    (out/'manifest.json').write_text(json.dumps(manifest, indent=2))
    sessions = {}
    try:
        for key, path in paths.items():
            s = sessions[key] = Session(path)
            s.setup()
            s.send('setoption name SearchDiagnostics value false')
        for grouped in ('false', 'true'):
            for key, s in sessions.items():
                s.send(f'setoption name GroupedTT value {grouped}')
                s.send('setoption name Hash value ' + ('16' if key == 'old' else '8'))
            pair = {k: sample(s, 'depth 6') for k, s in sessions.items()}
            (out/f'equal-slots-grouped-{grouped}.json').write_text(json.dumps(pair))
            print('equal slots', grouped, compare(pair, equal_slots=True), flush=True)
        for s in sessions.values():
            s.send('setoption name GroupedTT value false')
            s.send('setoption name Hash value 16')
        for limit in ('depth 7', 'nodes 30000', 'movetime 50'):
            summaries = []
            for i in range(-1, 6):
                order = ('old', 'new') if i % 2 == 0 else ('new', 'old')
                pair = {key: sample(sessions[key], limit) for key in order}
                if i < 0:
                    continue
                (out/f'{limit.replace(" ", "-")}-{i}.json').write_text(json.dumps(pair))
                summaries.append(compare(pair))
            (out/(limit.split()[0] + '.json')).write_text(json.dumps(summaries, indent=2))
            for field in ('ms', 'nodes', 'depth'):
                values = [statistics.median(p[k][field] for p in summaries) for k in ('old', 'new')]
                delta = statistics.median(100*(p['new'][field]/p['old'][field]-1) for p in summaries)
                print(limit, field, *values, 'paired %', round(delta, 2), flush=True)
            print('changed', [len(p['changed']) for p in summaries], flush=True)
    finally:
        for s in sessions.values():
            s.close()


if __name__ == '__main__':
    main()
