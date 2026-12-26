"""Reproduce the Gen01 path-sensitive TT score regression at depth two."""
import argparse
import hashlib
import os
from pathlib import Path

import chess.variant


GEN01 = 'd79ee2299cfe36e4414994c40df470a97da780eaab4e5aa31eb505e2e07af31c'
FEN = '1n2k1n1/4p3/8/8/8/8/PPPPPPPP/1N2K1N1 w - - 0 1'
C = 'g1f3 g8f6 f3g1 f6g8 g1f3 g8f6'
D = 'b1c3 b8c6 g1f3 c6b8 f3g1 g8f6'


def verify_history():
    positions = []
    for history, move, draw in [(C, 'f3g1', True), (D, 'c3b1', False)]:
        b = chess.variant.AtomicBoard(FEN)
        for token in history.split() + [move]:
            b.push_uci(token)
        positions.append(b.fen())
        if b.is_repetition(3):
            raise RuntimeError('premature repetition')
        b.push_uci('f6g8')
        if b.is_repetition(3) != draw:
            raise RuntimeError('unexpected repetition after f6g8')
    if positions[0] != positions[1]:
        raise RuntimeError('different boards or clocks')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('engine', type=Path)
    parser.add_argument('network', type=Path)
    args = parser.parse_args()
    if hashlib.sha256(args.network.read_bytes()).hexdigest() != GEN01:
        parser.error('use the original Gen01 v00 network')
    verify_history()
    os.environ['BOOOT_TEST_NET'] = str(args.network.resolve())
    from test_persistent_tt import Session

    def search(history, moves):
        row = s.search('position fen ' + FEN + ' moves ' + history,
                       'go depth 2 searchmoves ' + moves)
        depth, unit, score, nodes, move = row['trace'][-1]
        if depth != 2 or unit != 'cp':
            raise RuntimeError(row['trace'])
        print(f'{move} {score:+d} cp, {nodes} nodes')
        return move, score

    s = Session(args.engine)
    try:
        s.setup()
        for key, value in [('Threads', 1), ('Hash', 16), ('PersistentTT', 'true')]:
            s.send(f'setoption name {key} value {value}')
        s.send('ucinewgame')
        cold = search(D, 'c3d1 c3b1')
        s.send('ucinewgame')
        draw = search(C, 'f3g1')
        warm = search(D, 'c3d1 c3b1')
        if draw != ('f3g1', 0) or cold != ('c3b1', 898):
            raise SystemExit('Fixture changed. Check the Gen01 control before comparing.')
        if cold != warm:
            raise SystemExit('FAIL: history C changed the score or root move in history D')
        print('PASS: identical cold and warm decisions')
    finally:
        s.close()


if __name__ == '__main__':
    main()
