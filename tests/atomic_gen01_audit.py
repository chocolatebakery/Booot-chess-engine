"""Compare release, cost and TT builds on identical single-thread Atomic searches."""
import argparse
from collections import Counter
import json
from pathlib import Path
from statistics import median
import tempfile

import atomic_search_cost as cost
import atomic_tt_profile as tt


ROOT = cost.SRC.parent
NET = ROOT / 'nets/gen01_v00.nnue'
ENGINE = ROOT / 'build/gen01_iir_master/Booot-Atomic-Gen01-IIR.exe'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--depth', type=int, default=8, choices=range(5, 11))
    parser.add_argument('--repeats', type=int, default=3, choices=range(1, 10))
    args = parser.parse_args()
    if cost.sha(NET).lower() != 'd79ee2299cfe36e4414994c40df470a97da780eaab4e5aa31eb505e2e07af31c':
        parser.error('Expected Gen01 v00')
    if not ENGINE.is_file():
        parser.error(f'Missing {ENGINE}')
    out = Path(tempfile.mkdtemp(prefix='audit_gen01_', dir=ROOT / 'build')).resolve()
    print(out, flush=True)
    cost.build(cost.SRC, out / 'cost', True)
    tt.instrument(out / 'tt_source')
    cost.build(out / 'tt_source', out / 'tt', False)
    engines = dict(release=ENGINE, cost=out/'cost'/cost.EXE, tt=out/'tt'/cost.EXE)
    hashes = {k: cost.sha(p) for k, p in dict(engines, network=NET).items()}
    totals = Counter()
    buckets = {}
    cases = list(cost.positions())
    elapsed = 0
    for i, (name, pos) in enumerate(cases, 1):
        samples, log = [], []
        expected = None
        for key in ['release'] * args.repeats + ['cost', 'tt']:
            row = cost.run(engines[key], pos, f'go depth {args.depth}', net=NET)
            log.append((key, row))
            trace = list(cost.iterations(row))
            result = (row['bestmove'], trace, cost.replay(pos, row))
            if expected is None:
                expected = result
            if not trace or trace[-1][0] != args.depth or result != expected:
                (out/'divergence.json').write_text(json.dumps(log, indent=2))
                raise ValueError(f'{name} {key}: incomplete or changed search')
            if key == 'release':
                samples.append(row['elapsed_ms'])
            elif key == 'cost':
                counts = cost.counters(row)
            else:
                table = tt.parse(row)
        cuts = table['buckets'].get('accepted', {}).get('hits', 0)
        if counts['nodes'] != trace[-1][3] or counts['tt_cut'] != cuts:
            raise ValueError(f'{name}: inconsistent node or cutoff counts')
        for reason, values in table['buckets'].items():
            buckets.setdefault(reason, Counter()).update(values)
        totals.update({k: counts[k] for k in cost.FIELDS})
        totals.update(probes=table['probes'], misses=table['misses'])
        elapsed += median(samples)
        data = dict(position=pos, release_ms=samples, search=expected, cost=counts, tt=table)
        (out/f'{name}.json').write_text(json.dumps(data, indent=2))
        print(f'{i}/{len(cases)} {name} OK', flush=True)
    def pct(a, b):
        return round(100 * a / b, 2) if b else None
    t = totals
    metrics = dict(release_nps=round(t['nodes'] * 1000 / elapsed),
                   qnodes_pct=pct(t['qnodes'], t['nodes']),
                   first_move_pct_of_move_cutoffs=pct(t['first_cut'], t['move_cut']),
                   tt_hit_pct=pct(t['probes']-t['misses'], t['probes']),
                   tt_score_cut_pct_of_probes=pct(t['tt_cut'], t['probes']))
    summary = dict(positions=len(cases), depth=args.depth, repeats=args.repeats,
                   threads=1, hash_mib=16, sha256=hashes, metrics=metrics,
                   counts=totals, tt_buckets=buckets)
    (out/'summary.json').write_text(json.dumps(summary, indent=2))
    print(json.dumps(metrics, indent=2), out/'summary.json', sep='\n')


if __name__ == '__main__':
    main()
