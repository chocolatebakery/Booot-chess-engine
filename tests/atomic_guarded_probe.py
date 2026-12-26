"""Verify the embedded Gen01 release against the OpenBench #24 play profile."""
import argparse
from pathlib import Path

from atomic_mate_probe import mates
from atomic_search_cost import positions
from atomic_tt_history_probe import GEN01
from test_persistent_tt import Session


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('engine', type=Path)
    args = parser.parse_args()
    session = Session(args.engine)
    try:
        # Do not set EvalFile or search options. Catch regressions in the
        # embedded weights and defaults that a configured match can hide.
        session.send('uci')
        lines = session.until('uciok')
        if 'info string NNUE internal SHA256 ' + GEN01.upper() not in lines:
            raise RuntimeError('expected embedded Gen01 v00')
        for key, value in [('Threads', '1'), ('Hash', '16'), ('BoootImproving', 'true'),
                           ('LateMovePruning', 'on'), ('FutilityPruning', 'on'),
                           ('DeeperTT', 'all'), ('ReverseFutility', 'false')]:
            line, = [s for s in lines if s.startswith('option name ' + key + ' ')]
            if line.split(' default ')[1].split()[0] != value:
                raise RuntimeError(line)
        total = 0
        for name, pos in list(positions())[:16]:
            session.send('ucinewgame')
            last = session.search(pos, 'go depth 9')['trace'][-1]
            if last[0] != 9:
                raise RuntimeError((name, last))
            total += last[3]
        if total != 816721:
            raise RuntimeError(f'expected 816721 nodes at D9, found {total}')
        fixtures = list(mates())
        for name, pos in fixtures:
            session.send('ucinewgame')
            trace = session.search(pos, 'go depth 6')['trace']
            plies = int(name.split('_')[-1])
            expected = (plies + 1) // 2 if plies % 2 else -(plies // 2)
            if trace[-1][1:3] != ('mate', expected):
                raise RuntimeError((name, trace))
            if name in ('g3_5', 'g7_5'):
                limit = 4 if name == 'g3_5' else 5
                if not any(d <= limit and unit == 'mate' and score == 3
                           for d, unit, score, _, _ in trace):
                    raise RuntimeError((name, 'late mate', trace))
                if name == 'g7_5' and trace[-1][-1] != 'e1g3':
                    raise RuntimeError((name, trace))
        print(f'Gen01 play defaults OK, {total} nodes, {len(fixtures)} signed mates')
    finally:
        session.close()


if __name__ == '__main__':
    main()
