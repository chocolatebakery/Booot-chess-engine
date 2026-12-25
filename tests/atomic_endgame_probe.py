"""Compare single moves at fixed depth against the Atomic bitbase on archived PGNs."""
import argparse
import bz2
from collections import Counter
from contextlib import closing
import io
import json
from pathlib import Path
import tarfile

import chess.pgn
import chess.variant

from test_persistent_tt import ENGINE, Session


def positions(path):
    seen = set()
    with tarfile.open(path) as archive:
        for item in sorted(archive.getmembers(), key=lambda i: int(i.name.split('.')[2])):
            stream = io.StringIO(bz2.decompress(archive.extractfile(item).read()).decode())
            while (game := chess.pgn.read_game(stream)):
                b = game.board()
                if game.errors or not isinstance(b, chess.variant.AtomicBoard):
                    raise ValueError(item.name)
                for move in game.mainline_moves():
                    # Leave more than the maximum DTM before a 50-move claim.
                    if chess.popcount(b.occupied) == 3 and (b.pawns or b.queens) and b.halfmove_clock < 75:
                        key = tuple(b.fen().split()[:4])
                        if key not in seen:
                            seen.add(key)
                            yield b.copy(stack=False)
                    b.push(move)


def evaluate(session, b):
    if b.is_checkmate():
        return -12000
    if b.is_game_over():
        return 0
    session.send('position fen ' + b.fen())
    session.send('eval')
    session.send('isready')
    line = session.until('readyok')[-2]
    if not line.startswith('info string AtomicEndgames K'):
        raise ValueError(line)
    return int(line.split()[-1])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('archive', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--depth', type=int, default=4)
    args = parser.parse_args()
    if args.output.exists() or not ENGINE:
        parser.error('Set BOOOT_TEST_ENGINE and choose a new output file')
    rows = []
    counts = {'off': Counter(), 'bitbase': Counter()}
    with closing(Session(ENGINE)) as old, closing(Session(ENGINE)) as new:
        engines = dict(off=old, bitbase=new)
        for mode, s in engines.items():
            s.setup()
            s.send('setoption name PersistentTT value false')
            s.send('setoption name AtomicEndgames value ' + mode)
        for b in positions(args.archive):
            before = evaluate(new, b)
            row = dict(fen=b.fen(), value=before)
            for mode, s in engines.items():
                move = s.search('position fen ' + b.fen(), f'go depth {args.depth}')['bestmove']
                b.push_uci(move)
                after = -evaluate(new, b)
                b.pop()
                row[mode] = [move, after]
                if before > 0 and after <= 0:
                    category = 'missed win'
                elif before == 0 and after < 0:
                    category = 'lost draw'
                elif (before == after == 0 or
                      (before * after > 0 and abs(after) == abs(before) + 10)):
                    category = 'optimal'
                else:
                    category = 'other'
                counts[mode][category] += 1
            rows.append(row)
    with args.output.open('x') as out:
        json.dump(rows, out, indent=2)
    print(len(rows), counts)


if __name__ == '__main__':
    main()
