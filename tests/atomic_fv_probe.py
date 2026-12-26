"""Compare complete UCI iterations from two embedded Gen01 play builds."""
import argparse
from pathlib import Path
import random

import chess.variant

from atomic_mate_probe import mates
from atomic_search_cost import positions
from atomic_tt_history_probe import GEN01
from test_persistent_tt import Session


def cases():
    for name, pos in positions():
        yield name, pos, 'go depth 10' if name == 'game_44' else 'go depth 9'
    for name, pos in mates():
        yield name, pos, 'go depth 6'
    # Keep the actual history for repetition, EP and reversible TT scores.
    rng = random.Random(20261226)
    for i in range(64):
        board = chess.variant.AtomicBoard()
        for _ in range(rng.randint(6, 48)):
            move = rng.choice(list(board.legal_moves))
            board.push(move)
            if board.is_game_over(claim_draw=True):
                board.pop()
                break
        path = ' '.join(move.uci() for move in board.move_stack)
        yield f'game{i}', 'position startpos moves ' + path, 'go nodes 10000'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('baseline', type=Path)
    parser.add_argument('candidate', type=Path)
    args = parser.parse_args()
    engines = []
    try:
        for path in (args.baseline, args.candidate):
            engine = Session(path)
            engines.append(engine)
            engine.send('uci')
            if 'info string NNUE internal SHA256 ' + GEN01.upper() not in engine.until('uciok'):
                raise RuntimeError(f'{path} does not embed Gen01 v00')
        for count, (name, pos, go) in enumerate(cases(), 1):
            results = []
            for engine in engines:
                engine.send('ucinewgame')
                row = engine.search(pos, go)
                results.append((row['trace'], row['pv'], row['bestmove']))
            if results[0] != results[1]:
                raise RuntimeError((name, pos, go, results))
        print(f'{count} identical searches including PV, score, nodes and best move')
    finally:
        for engine in engines:
            engine.close()


if __name__ == '__main__':
    main()
