"""Extract a reproducible PGN of Atomic openings from a Lichess monthly export."""
import argparse
import hashlib
import io
from pathlib import Path
import random
import re

import chess.pgn
import chess.variant


def build(source, count, seed):
    games = source.read_text(encoding='utf-8-sig').split('[Event "')[1:]
    random.Random(seed).shuffle(games)
    seen = set()
    for text in games:
        headers, _, moves = text.partition('\n\n')
        if ('[Variant "Atomic"]' not in headers or '[FEN ' in headers
                or '[Termination "Normal"]' not in headers or 'Title "BOT"' in headers):
            continue
        ratings = re.findall(r'\[(?:White|Black)Elo "(\d+)"\]', headers)
        if len(ratings) != 2 or min(map(int, ratings)) < 1800:
            continue
        # Parse only the prefix to avoid depending on the rest of the game.
        score = re.sub(r'\{[^}]*\}', '', moves)
        first = re.split(r'\b5\.\s+', score, maxsplit=1)
        if len(first) != 2:
            continue
        game = chess.pgn.read_game(io.StringIO('[Variant "Atomic"]\n\n' + first[0] + ' *\n'))
        if game is None or game.errors:
            continue
        board = game.end().board()
        if len(board.move_stack) != 8 or board.is_game_over() or board.is_check():
            continue
        key = tuple(board.fen().split()[:4])
        if key in seen:
            continue
        for move in board.generate_legal_captures():
            board.push(move)
            won = board.is_variant_loss()
            board.pop()
            if won:
                break
        else:
            seen.add(key)
            game.headers['Event'] = 'Atomic 4 moves'
            game.headers['Round'] = str(len(seen))
            yield game
            if len(seen) == count:
                return
    raise ValueError(f'Only {len(seen)} eligible openings')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('out', type=Path)
    parser.add_argument('--seed', type=int, default=20261221)
    parser.add_argument('--count', type=int, default=604)
    args = parser.parse_args()
    openings = list(build(args.source, args.count, args.seed))
    with args.out.open('x', encoding='utf8', newline='\n') as f:
        for game in openings:
            print(game, file=f, end='\n\n')
    print(len(openings), hashlib.sha256(args.out.read_bytes()).hexdigest())
