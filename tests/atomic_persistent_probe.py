"""Paired cold vs persistent searches along the black side of a recorded game."""
import argparse
import json
import statistics
from pathlib import Path

from atomic_pv_probe import GAME, NET
from atomic_search_cost import sha
from test_persistent_tt import Session


def sequence(session, persistent, go, diagnostics=False):
    session.send(f'setoption name PersistentTT value {str(persistent).lower()}')
    session.send(f'setoption name SearchDiagnostics value {str(diagnostics).lower()}')
    session.send('ucinewgame')
    rows = []
    for ply in range(1, len(GAME.split()) - 2, 2):
        position = ' '.join(GAME.split()[:3 + ply])
        row = session.search(position, go)
        if not row['trace'] or not row['pv'][-1]:
            raise RuntimeError((ply, row))
        rows.append(dict(ply=ply, **row))
    return rows


def summarize(rows):
    return dict(ms=sum(r['elapsed_ms'] for r in rows),
                depth=statistics.mean(r['trace'][-1][0] for r in rows),
                completed_nodes=sum(r['trace'][-1][3] for r in rows))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('engine', type=Path)
    parser.add_argument('out', type=Path)
    args = parser.parse_args()
    args.out.mkdir(parents=True)
    session = Session(args.engine)
    try:
        session.setup()
        session.send('setoption name Hash value 16')
        session.send('setoption name Threads value 1')
        info = dict(game=GAME, engine=sha(args.engine), net=sha(NET))
        for go in ('go depth 6', 'go nodes 30000', 'go movetime 50'):
            name = go.split()[1]
            pairs = []
            for i in range(-1, 6):
                pair = {}
                for mode in (['cold', 'warm'] if i % 2 == 0 else ['warm', 'cold']):
                    pair[mode] = sequence(session, mode == 'warm', go, diagnostics=i < 0)
                if name == 'depth':
                    if any(r['trace'][-1][0] != 6 for rows in pair.values() for r in rows):
                        raise RuntimeError('depth 6 incomplete')
                    if pair['warm'][0]['trace'] != pair['cold'][0]['trace']:
                        raise RuntimeError('cold start mismatch')
                if i < 0:
                    (args.out / f'{name}-diagnostics.json').write_text(json.dumps(pair))
                    continue
                pairs.append(pair)
            (args.out / f'{name}.json').write_text(json.dumps(dict(**info, go=go, pairs=pairs)))
            totals = [{mode: summarize(rows) for mode, rows in p.items()} for p in pairs]
            print(go, flush=True)
            for field in ('ms', 'depth', 'completed_nodes'):
                values = [statistics.median(p[m][field] for p in totals) for m in ('cold', 'warm')]
                delta = statistics.median(100 * (p['warm'][field] / p['cold'][field] - 1) for p in totals)
                print(field, *values, 'paired %', round(delta, 2), flush=True)
    finally:
        session.close()


if __name__ == '__main__':
    main()
