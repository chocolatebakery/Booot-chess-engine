"""Verify delta pruning against unpruned qsearch and legal Atomic continuations."""
import unittest

import chess.variant

from atomic_mate_probe import mates, mode_counters
from atomic_search_cost import positions
from test_persistent_tt import ENGINE, Session


@unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
class DeltaPruning(unittest.TestCase):
    def setUp(self):
        self.s = Session(ENGINE)
        self.addCleanup(self.s.close)
        self.assertIn('option name DeltaPruning type combo default off var off var audit var on',
                      self.s.setup())

    def mode(self, mode):
        self.s.send('setoption name DeltaPruning value ' + mode)

    def check_sample(self, pos, line):
        head, path = line.split(' path ')
        parts = head.split()[3:]
        fields = dict(zip(parts[::2], map(int, parts[1::2]), strict=True))
        self.assertLessEqual(fields['depth'], 0)
        self.assertGreater(fields['ordinal'], 1)
        self.assertEqual(fields['margin'], 80)
        self.assertLess(fields['eval'] + fields['margin'], fields['beta'])
        self.assertGreaterEqual(fields['score'], fields['beta'])
        root, _, moves = pos.partition(' moves ')
        board = (chess.variant.AtomicBoard() if root == 'position startpos' else
                 chess.variant.AtomicBoard(root.split(' fen ')[1]))
        for uci in moves.split() + path.split()[:-1]:
            board.push_uci(uci)
        last = board.parse_uci(path.split()[-1])
        self.assertTrue(board.is_capture(last))
        self.assertNotEqual(last.to_square, board.peek().to_square)
        self.assertFalse(board.is_check() or board.is_en_passant(last) or last.promotion)
        us = board.turn

        def material():
            return sum(value * (len(board.pieces(piece, us)) - len(board.pieces(piece, not us)))
                       for piece, value in enumerate((100, 300, 300, 500, 900), 1))

        before = material()
        sliders = {sq: board.attacks_mask(sq) for sq, piece in board.piece_map().items()
                   if piece.color == us and piece.piece_type in (chess.BISHOP, chess.ROOK, chess.QUEEN)}
        board.push(last)
        self.assertLess(material(), before)
        self.assertFalse(board.is_game_over() or board.is_check())
        for sq, attacks in sliders.items():
            if board.piece_at(sq):
                self.assertFalse(board.attacks_mask(sq) & ~attacks & board.occupied_co[not us])

    def test_audit(self):
        samples = 0
        for name, pos in positions():
            with self.subTest(name=name):
                self.mode('off')
                ref = self.s.search(pos, 'go depth 6')
                self.assertFalse(any(x.startswith('info string delta ') for x in ref['log']))
                self.mode('audit')
                row = self.s.search(pos, 'go depth 6')
                for key in ('trace', 'pv', 'bestmove'):
                    self.assertEqual(row[key], ref[key])
                stat = mode_counters(row, 'delta')
                self.assertEqual(stat['mode'], 1)
                self.assertEqual(stat['verified'], stat['candidates'])
                self.assertEqual(stat['mates'], 0)
                lines = [x for x in row['log'] if x.startswith('info string delta_sample ')]
                self.assertEqual(len(lines), int(stat['misses'] > 0))
                for line in lines:
                    self.check_sample(pos, line)
                    samples += 1
        self.assertGreater(samples, 0)

    def test_mates(self):
        cuts = 0
        for name, pos in mates():
            with self.subTest(name=name):
                self.mode('off')
                ref = self.s.search(pos, 'go depth 5')
                self.mode('on')
                row = self.s.search(pos, 'go depth 5')
                self.assertEqual(row['trace'][-1][1], 'mate')
                self.assertEqual(row['trace'][-1][1:3], ref['trace'][-1][1:3])
                self.assertEqual(row['bestmove'], ref['bestmove'])
                self.assertEqual(row['pv'][-1], ref['pv'][-1])
                cuts += mode_counters(row, 'delta')['candidates']
        self.assertGreater(cuts, 0)

    def test_parallel_and_tables(self):
        for option in ('PersistentTT', 'GroupedTT', 'ReversibleTT', 'BlastQ', 'BlastWin',
                       'MateDistancePruning', 'ReverseFutility', 'BoootOrdering'):
            self.s.send(f'setoption name {option} value true')
        for option in ('NullMovePruning', 'LateMovePruning', 'FutilityPruning'):
            self.s.send(f'setoption name {option} value on')
        pos = dict(positions())['game_3_ply_16']
        for threads in (1, 4):
            self.s.send(f'setoption name Threads value {threads}')
            for mode in ('audit', 'on'):
                self.mode(mode)
                for age in (1, 2):
                    row = self.s.search(pos, 'go depth 5')
                    self.assertEqual(row['tt']['age'], age)
                    stat = mode_counters(row, 'delta')
                    self.assertEqual(stat['mode'], 1 if mode == 'audit' else 2)
                    self.assertEqual(stat['verified'], stat['candidates'] if mode == 'audit' else 0)
                    if age == 1:
                        self.assertGreater(stat['candidates'], 0)
                row = self.s.search(pos, 'go nodes 5000')
                self.assertTrue(any('reason nodes' in x and 'nodes 5000 ' in x for x in row['log']))
                row = self.s.search(pos, 'go infinite', interrupt='stop')
                self.assertTrue(any('reason stop' in x for x in row['log']))
            self.mode('off')
            self.assertEqual(self.s.search()['tt']['age'], 1)


if __name__ == '__main__':
    unittest.main()
