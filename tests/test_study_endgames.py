"""Annotated examples from lichess.org/study/ikJM4K3L and /study/iS3Dp19A."""
import hashlib
import unittest

import chess.variant

from atomic_pv_probe import NET
from test_persistent_tt import ENGINE, Session

CONNECTION = 'Q7/4k3/8/8/4K3/8/8/8 b - - 0 1'
LOCKED = '7Q/8/8/3p3k/3P3K/8/8/8 w - - 0 1'
ROOK_PAWN = '7Q/8/8/7p/6kK/8/8/8 w - - 0 1'
RACE = '8/8/7k/1p5P/1K6/8/8/8 w - - 0 1'
@unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
class StudyEndgames(unittest.TestCase):
    def setUp(self):
        self.s = Session(ENGINE)
        self.addCleanup(self.s.close)
        self.s.setup()

    def evaluate(self, b):
        self.s.send('position fen ' + b.fen())
        self.s.send('eval')
        self.s.send('isready')
        return self.s.until('readyok')[:-1]

    def test_connection_and_stalemate(self):
        b = chess.variant.AtomicBoard(CONNECTION)
        self.assertIn('info string AtomicEndgames KQK score cp 0', self.evaluate(b))
        for move in ('e7d6', 'e7e6', 'e7f6', 'e7d7'):
            b.push_uci(move)
            score = int(self.evaluate(b)[1].split()[-1])
            self.assertEqual(score > 0, move == 'e7d7')
            b.pop()
        b = chess.variant.AtomicBoard('1Q6/8/8/8/8/8/6Q1/6kK w - - 8 5')
        b.push_san('Qbh2')
        self.assertTrue(b.is_stalemate())
        self.assertEqual(self.evaluate(b), ['info string NNUE skipped terminal position'])

    def test_gen01_plans(self):
        if not hashlib.sha256(NET.read_bytes()).hexdigest().startswith('d79ee229'):
            self.skipTest('Gen01 v00 only')
        # Successful alternatives from the annotations are allowed.
        for fen, depth, choices in [
                (CONNECTION, 4, ('e7d6', 'e7e6', 'e7f6')),
                (LOCKED, 7, ('h4g5',)), (ROOK_PAWN, 8, ('h8e5', 'h8f5')),
                (RACE, 5, ('b4a3', 'b4c3'))]:
            with self.subTest(fen=fen):
                self.s.send('ucinewgame')
                r = self.s.search('position fen ' + fen, f'go depth {depth}')
                self.assertIn(r['bestmove'], choices)


if __name__ == '__main__':
    unittest.main()
