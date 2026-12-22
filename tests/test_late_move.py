"""Exercise Booot's quiet move count with Atomic tactics and real UCI history."""
import unittest

import chess.variant

from atomic_mate_probe import lmp_counters, mates
from atomic_pv_probe import START
from atomic_search_cost import positions
from test_persistent_tt import ENGINE, Session


@unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
class LateMoves(unittest.TestCase):
    def setUp(self):
        self.s = Session(ENGINE)
        self.addCleanup(self.s.close)
        options = self.s.setup()
        self.assertIn('option name LateMovePruning type combo default off var off var audit var on',
                      options)

    def mode(self, mode):
        self.s.send('setoption name LateMovePruning value ' + mode)

    def test_audit_and_late_cutoffs(self):
        samples = 0
        for name, pos in positions():
            with self.subTest(name=name):
                self.mode('off')
                ref = self.s.search(pos, 'go depth 6')
                self.assertFalse(any('info string lmp ' in line for line in ref['log']))
                self.mode('audit')
                row = self.s.search(pos, 'go depth 6')
                for key in ('trace', 'pv', 'bestmove'):
                    self.assertEqual(row[key], ref[key])
                stat = lmp_counters(row)
                self.assertEqual(stat['mode'], 1)
                self.assertEqual(stat['verified'], stat['candidates'])
                self.assertEqual(stat['mates'], 0)
                lines = [x for x in row['log'] if x.startswith('info string lmp_sample ')]
                self.assertEqual(len(lines), int(stat['misses'] > 0))
                for line in lines:
                    samples += 1
                    head, path = line.split(' path ')
                    parts = head.split()[3:]
                    fields = dict(zip(parts[::2], map(int, parts[1::2]), strict=True))
                    self.assertGreaterEqual(fields['score'], fields['beta'])
                    self.assertGreater(fields['ordinal'], fields['limit'])
                    self.assertIn(fields['depth'], range(2, 16))
                    count = 5 + fields['depth'] ** 2
                    self.assertIn(fields['limit'], (count, round(count / 2)))
                    root, _, moves = pos.partition(' moves ')
                    board = (chess.variant.AtomicBoard() if root == START else
                             chess.variant.AtomicBoard(root.split(' fen ')[1]))
                    for move in moves.split() + path.split()[:-1]:
                        board.push_uci(move)
                    self.assertFalse(board.is_check())
                    last = board.parse_uci(path.split()[-1])
                    self.assertFalse(board.is_capture(last) or last.promotion)
                    self.assertNotEqual(board.piece_type_at(last.from_square), chess.KING)
                    board.push(last)
                    self.assertFalse(board.is_check() or board.is_game_over())
                    for reply in list(board.generate_legal_captures()):
                        board.push(reply)
                        self.assertIsNotNone(board.piece_at(last.to_square))
                        board.pop()
        self.assertGreater(samples, 0)

    def test_mates(self):
        self.mode('on')
        cuts = 0
        for name, pos in mates():
            with self.subTest(name=name):
                row = self.s.search(pos, 'go depth 5')
                cuts += lmp_counters(row)['candidates']
                plies = int(name.split('_')[1])
                expected = (plies + 1) // 2 if plies % 2 else -(plies // 2)
                self.assertEqual(row['trace'][-1][1:3], ('mate', expected))
                self.assertEqual(len(row['pv'][-1]), plies)
                board = chess.variant.AtomicBoard(pos.split(' fen ')[1])
                winner = board.turn if expected > 0 else not board.turn
                for move in row['pv'][-1]:
                    board.push_uci(move)
                self.assertEqual(board.outcome().winner, winner)
        self.assertGreater(cuts, 0)

    def test_parallel_limits_and_tables(self):
        for option in ('PersistentTT', 'GroupedTT', 'ReversibleTT', 'MateDistancePruning',
                       'BoootImproving', 'ReverseFutility', 'BlastWin', 'BlastLMR', 'BlastQ',
                       'BoootOrdering', 'CounterMoves', 'KillerMoves', 'ContinuationHistory'):
            self.s.send(f'setoption name {option} value true')
        self.s.send('setoption name DeeperTT value all')
        self.s.send('setoption name NullMovePruning value on')
        for threads in (1, 4):
            self.s.send(f'setoption name Threads value {threads}')
            for mode in ('audit', 'on'):
                self.mode(mode)
                for age in (1, 2):
                    row = self.s.search(START, 'go depth 5')
                    self.assertEqual(row['tt']['age'], age)
                    stat = lmp_counters(row)
                    self.assertEqual(stat['mode'], 1 if mode == 'audit' else 2)
                    self.assertEqual(stat['verified'], stat['candidates'] if mode == 'audit' else 0)
                    if age == 1:
                        self.assertGreater(stat['candidates'], 0)
                row = self.s.search(START, 'go nodes 5000')
                self.assertTrue(any('reason nodes' in x and 'nodes 5000 ' in x for x in row['log']))
                row = self.s.search(START, 'go infinite', interrupt='stop')
                self.assertTrue(any('reason stop' in x for x in row['log']))
            self.mode('off')
            self.assertEqual(self.s.search()['tt']['age'], 1)


if __name__ == '__main__':
    unittest.main()
