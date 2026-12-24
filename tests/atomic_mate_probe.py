"""Paired Booot pruning trials on general and tactical positions."""
import argparse
import json
import statistics
from pathlib import Path

from atomic_search_cost import NET, positions, sha
from test_persistent_tt import Session


FIXTURES = Path(__file__).with_name('atomic_mate.fen')


def mates():
    # Distinct positions from the last five plies after book in TT-4's
    # four reserved pairs. The suffix is the distance to the recorded end.
    for line in FIXTURES.read_text().splitlines():
        name, fen = line.split(' ', 1)
        yield name, 'position fen ' + fen


def counters(row):
    line, = [x for x in row['log'] if x.startswith('info string mdp ')]
    parts = line.split()[3:]
    return dict(zip(parts[::2], map(int, parts[1::2]), strict=True))


def rfp_counters(row):
    results = {}
    for line in row['log']:
        if not line.startswith('info string rfp '):
            continue
        parts = line.split()[3:]
        stats = dict(zip(parts[::2], map(int, parts[1::2]), strict=True))
        results[stats.pop('depth')] = stats
    if set(results) != {1, 2}:
        raise RuntimeError('missing RFP diagnostics')
    return results


def mode_counters(row, name):
    line, = [x for x in row['log'] if x.startswith(f'info string {name} ')]
    parts = line.split()[3:]
    return dict(zip(parts[::2], map(int, parts[1::2]), strict=True))


def nmp_counters(row):
    return mode_counters(row, 'nmp')


def lmp_counters(row):
    return mode_counters(row, 'lmp')


MODES = {'NullMovePruning': 'nmp', 'LateMovePruning': 'lmp', 'FutilityPruning': 'fp',
         'DeltaPruning': 'delta', 'BoootIIR': 'iir', 'BoootSingular': 'singular',
         'BoootCorrection': 'correction', 'BoootProbCut': 'probcut'}


def sample(session, cases, go, enabled, diagnostics, option='MateDistancePruning'):
    mode = str(enabled).lower()
    if option in MODES:
        mode = 'on' if enabled else 'off'
    session.send(f'setoption name {option} value {mode}')
    session.send(f'setoption name SearchDiagnostics value {str(diagnostics).lower()}')
    rows = {}
    for name, pos in cases:
        row = session.search(pos, go)
        if not row['trace'] or (go.startswith('go depth ') and
                                row['trace'][-1][0] != int(go.split()[2])):
            raise RuntimeError((name, row))
        if diagnostics and option in MODES:
            name_key = MODES[option]
            if enabled:
                row[name_key] = mode_counters(row, name_key)
                if row[name_key]['mode'] != 2:
                    raise RuntimeError(f'wrong {option} mode')
            elif any(x.startswith(f'info string {name_key} ') for x in row['log']):
                raise RuntimeError(f'{option} still active')
        elif diagnostics and option == 'ReverseFutility':
            row['rfp'] = rfp_counters(row)
            if any(d['enabled'] != int(enabled) for d in row['rfp'].values()):
                raise RuntimeError('wrong pruning mode')
        elif diagnostics:
            row['mdp'] = counters(row)
            if row['mdp']['enabled'] != int(enabled):
                raise RuntimeError('wrong pruning mode')
        else:
            del row['log']
        rows[name] = row
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('engine', type=Path)
    parser.add_argument('out', type=Path)
    parser.add_argument('--option', choices=['MateDistancePruning', 'ReverseFutility', *MODES],
                        default='MateDistancePruning')
    parser.add_argument('--general-depth', type=int, default=6)
    args = parser.parse_args()
    args.out.mkdir(parents=True)
    session = Session(args.engine)
    try:
        session.setup()
        session.send('setoption name Hash value 16')
        session.send('setoption name Threads value 1')
        session.send('setoption name PersistentTT value false')
        manifest = dict(engine=sha(args.engine), network=sha(NET), mates=sha(FIXTURES),
                        general=dict(positions()), general_depth=args.general_depth,
                        pairs=6, option=args.option)
        (args.out/'manifest.json').write_text(json.dumps(manifest, indent=2))
        for label, cases, go in [('general', list(positions()), f'go depth {args.general_depth}'),
                                 ('mates', list(mates()), 'go depth 5'),
                                 ('nodes', list(positions()), 'go nodes 30000'),
                                 ('time', list(positions()), 'go movetime 50')]:
            pairs = []
            for i in range(-1, manifest['pairs']):
                order = ('off', 'on') if i < 0 or i % 2 == 0 else ('on', 'off')
                pair = {k: sample(session, cases, go, k == 'on', i < 0, args.option) for k in order}
                (args.out/f'{label}-{i}.json').write_text(json.dumps(pair))
                if label == 'mates' or (label == 'general' and args.option == 'MateDistancePruning'):
                    for name, _ in cases:
                        off, on = (pair[k][name] for k in ('off', 'on'))
                        if off['trace'][-1][1:3] != on['trace'][-1][1:3]:
                            raise AssertionError((name, off['trace'], on['trace']))
                if i < 0:
                    for k, rows in pair.items():
                        if args.option in ('LateMovePruning', 'FutilityPruning', 'DeltaPruning'):
                            if k == 'on':
                                print(label, k, 'skipped', sum(r[MODES[args.option]]['candidates'] for r in rows.values()),
                                      flush=True)
                            continue
                        if args.option == 'BoootProbCut':
                            if k == 'on':
                                print(label, k, {f: sum(r['probcut'][f] for r in rows.values())
                                      for f in ('attempts', 'probe_nodes', 'rechecks', 'cutoffs', 'tt_vetoes')},
                                      flush=True)
                            continue
                        if args.option == 'BoootCorrection':
                            if k == 'on':
                                print(label, k, {f: sum(r['correction'][f] for r in rows.values())
                                      for f in ('updates', 'hits', 'abs_sum')}, flush=True)
                            continue
                        if args.option == 'BoootSingular':
                            if k == 'on':
                                print(label, k, {f: sum(r['singular'][f] for r in rows.values())
                                      for f in ('attempts', 'probe_nodes', 'confirmed', 'forced', 'extended')},
                                      flush=True)
                            continue
                        if args.option == 'BoootIIR':
                            if k == 'on':
                                print(label, k, {f: sum(r['iir'][f] for r in rows.values())
                                      for f in ('pv', 'cut', 'protected', 'reduced')}, flush=True)
                            continue
                        if args.option == 'NullMovePruning':
                            if k == 'on':
                                print(label, k, {f: sum(r['nmp'][f] for r in rows.values())
                                      for f in ('attempts', 'probe_nodes', 'cutoffs')}, flush=True)
                            continue
                        if args.option == 'ReverseFutility':
                            for d in (1, 2):
                                print(label, k, d, {f: sum(r['rfp'][d][f] for r in rows.values())
                                      for f in ('candidates', 'verified', 'misses', 'lost_mates')}, flush=True)
                            continue
                        print(label, k, 'lower/upper', *(sum(r['mdp'][f] for r in rows.values())
                                                        for f in ('lower', 'upper')), flush=True)
                    continue
                totals = {}
                for k, rows in pair.items():
                    totals[k] = dict(ms=sum(r['elapsed_ms'] for r in rows.values()),
                                     depth=statistics.mean(r['trace'][-1][0] for r in rows.values()),
                                     completed_nodes=sum(r['trace'][-1][3] for r in rows.values()))
                pairs.append(totals)
            for field in ('ms', 'depth', 'completed_nodes'):
                values = [statistics.median(p[k][field] for p in pairs) for k in ('off', 'on')]
                delta = statistics.median(100 * (p['on'][field] / p['off'][field] - 1) for p in pairs)
                print(label, field, *values, 'paired %', round(delta, 2), flush=True)
    finally:
        session.close()


if __name__ == '__main__':
    main()
