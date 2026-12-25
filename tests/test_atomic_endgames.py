"""Run with BOOOT_TEST_ENGINE and BOOOT_TEST_NET set to a Win64/Linux build and NNUE."""
import unittest

import chess.variant

from test_persistent_tt import ENGINE, Session


@unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
class Endgames(unittest.TestCase):
    def setUp(self):
        self.s = Session(ENGINE)
        self.addCleanup(self.s.close)
        self.assertIn('option name AtomicEndgames type combo default full var off var bitbase var full',
                      self.s.setup())

    def mode(self, name):
        self.s.send('setoption name AtomicEndgames value ' + name)

    def evaluate(self, board):
        self.s.send('position fen ' + board.fen())
        self.s.send('eval')
        self.s.send('isready')
        return self.s.until('readyok')[:-1]

    def scores(self, board, name):
        raw, eg = self.evaluate(board)
        self.assertTrue(eg.startswith('info string AtomicEndgames ' + name + ' score cp '), eg)
        return int(raw.split()[-1]), int(eg.split()[-1])

    def test_distance_turn_symmetry_and_clock(self):
        self.mode('bitbase')
        for fen, name, score in [
                ('7k/P7/8/8/8/8/8/K7 w - - 0 1', 'KPK', 11930),
                ('7k/8/8/8/8/8/P7/K7 w - - 0 1', 'KPK', 0),
                ('8/8/8/8/8/8/1k6/K2Q4 w - - 0 1', 'KQK', 0),
                ('7k/8/8/8/8/8/1Q6/K7 b - - 98 1', 'KQK', -11980),
                ('7k/8/8/8/8/8/1Q6/K7 b - - 99 1', 'KQK', 0)]:
            board = chess.variant.AtomicBoard(fen)
            for b in (board, board.mirror()):
                with self.subTest(fen=b.fen()):
                    self.assertEqual(self.scores(b, name)[1], score)
        board = chess.variant.AtomicBoard('7k/P7/8/8/8/8/8/K7 w - - 99 1')
        raw, adjusted = self.scores(board, 'KPK')
        self.assertEqual(raw, adjusted)
        self.assertEqual(self.s.search('position fen ' + board.fen())['bestmove'], 'a7a8q')

    def test_real_conversion(self):
        self.mode('bitbase')
        root = chess.variant.AtomicBoard('7k/P7/8/8/8/8/8/K7 w - - 0 1')
        for b in (root, root.mirror()):
            winner = b.turn
            for _ in range(7):
                if b.is_game_over():
                    break
                row = self.s.search('position fen ' + b.fen(), 'go depth 1')
                b.push_uci(row['bestmove'])
            self.assertTrue(b.is_checkmate(), b.fen())
            self.assertEqual(b.outcome().winner, winner)

    def test_terminal_precedence(self):
        self.mode('full')
        for piece in ('R', 'B', 'N', 'NN'):
            rank = 'K' + piece + str(7 - len(piece))
            b = chess.variant.AtomicBoard('7k/8/8/8/8/8/8/' + rank + ' w - - 0 1')
            self.assertEqual(self.evaluate(b), ['info string NNUE skipped terminal position'])
        b = chess.variant.AtomicBoard('7k/8/8/8/8/8/2Q5/K7 w - - 99 1')
        r = self.s.search('position fen ' + b.fen())
        self.assertEqual(r['trace'][-1][1:3], ('mate', 1))

    def test_patterns_and_tactical_guard(self):
        for fen, name in [
                ('7k/8/8/8/8/8/8/KR4N1', 'KXK'),
                ('7k/8/8/8/8/8/8/KR4B1', 'KXK'),
                ('7k/8/8/8/8/8/8/KR4R1', 'KXK'),
                ('7k/8/8/8/8/8/8/KNN3B1', 'KXK'),
                ('7k/8/8/8/8/8/8/KB4N1', 'none'),
                ('7k/8/8/8/3p4/8/8/KQ6', 'KQKP'),
                ('7k/8/8/8/3p4/3P4/8/KQ6', 'KQPKP'),
                ('7k/8/8/8/3p4/3P4/8/KR6', 'KRPKP')]:
            board = chess.variant.AtomicBoard(fen + ' w - - 0 1')
            for b in (board, board.mirror()):
                self.mode('bitbase')
                raw, score = self.scores(b, 'none')
                self.assertEqual(score, raw)
                self.mode('full')
                raw, score = self.scores(b, name)
                self.assertLessEqual(abs(raw - score), 150)
                if name == 'KRPKP':
                    self.assertEqual(score, raw - max(-150, min(150, int(raw / 4))))
        b = chess.variant.AtomicBoard('7k/6p1/8/8/8/8/8/K5Q1 w - - 0 1')
        raw, score = self.scores(b, 'KQKP')
        self.assertEqual(raw, score)
        self.assertEqual(self.s.search('position fen ' + b.fen())['bestmove'], 'g1g7')

    def test_hold_and_win_from_play(self):
        self.mode('bitbase')
        for fen, target in [
                ('8/8/k7/P7/8/8/6K1/8 b - - 2 85', 0),
                ('6K1/3k4/8/8/8/8/2p5/8 b - - 1 141', -11840),
                ('8/3K4/5k2/6q1/8/8/8/8 b - - 3 145', -11920)]:
            board = chess.variant.AtomicBoard(fen)
            for b in (board, board.mirror()):
                move = self.s.search('position fen ' + b.fen())['bestmove']
                b.push_uci(move)
                self.assertEqual(self.scores(b, 'KPK' if b.pawns else 'KQK')[1], target)

    def test_switch_and_parallel_search(self):
        pos = 'position fen 7k/P7/8/8/8/8/8/K7 w - - 0 1'
        self.assertGreater(self.s.search(pos, 'go depth 3')['trace'][-1][2], 11000)
        self.mode('off')
        old = self.s.search(pos, 'go depth 3')
        self.mode('bitbase')
        new = self.s.search(pos, 'go depth 3')
        self.assertGreater(new['trace'][-1][2], 11000)
        self.mode('off')
        self.assertEqual(self.s.search(pos, 'go depth 3')['trace'], old['trace'])
        self.s.send('setoption name Threads value 2')
        self.mode('full')
        self.assertEqual(self.s.search(pos, 'go depth 3')['bestmove'], 'a7a8q')


if __name__ == '__main__':
    unittest.main()
