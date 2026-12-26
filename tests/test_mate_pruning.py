"""Mate distances, terminal priority, TT isolation and parallel UCI limits."""
import unittest

import chess.variant

from atomic_mate_probe import counters, mates
from atomic_pv_probe import START
from test_persistent_tt import ENGINE, Session


THREAT = START + ' moves g1f3 a7a6 f3g5'
WIN = THREAT + ' a6a5'


@unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
class MatePruning(unittest.TestCase):
    def setUp(self):
        self.s = Session(ENGINE)
        self.addCleanup(self.s.close)
        options = self.s.setup()
        self.assertIn('option name MateDistancePruning type check default false', options)

    def enable(self, enabled):
        self.s.send('setoption name MateDistancePruning value ' + str(enabled).lower())

    def test_distance_with_reference_search(self):
        # A played line alone does not establish that the mate was forced.
        # Verify the shortest distance independently, without TT, LMR or qsearch.
        self.enable(True)
        self.s.send('setoption name SearchMode value reference')
        for name, pos in mates():
            with self.subTest(case=name):
                plies = int(name.split('_')[1])
                expected = (plies + 1) // 2 if plies % 2 else -(plies // 2)
                row = self.s.search(pos, f'go depth {plies}')
                self.assertFalse(any('info string mdp ' in x for x in row['log']))
                self.assertTrue(all(it[1] == 'cp' for it in row['trace'][:-1]))
                self.assertEqual(row['trace'][-1][1:3], ('mate', expected))
                self.assertEqual(len(row['pv'][-1]), plies)

    def test_recorded_finishes(self):
        self.s.send('setoption name LMR value false')
        self.s.send('setoption name Aspiration value false')
        for name, pos in mates():
            with self.subTest(case=name):
                plies = int(name.split('_')[1])
                expected = (plies + 1) // 2 if plies % 2 else -(plies // 2)
                for enabled in (False, True):
                    self.enable(enabled)
                    row = self.s.search(pos, 'go depth 5')
                    self.assertEqual(row['trace'][-1][1:3], ('mate', expected))
                    self.assertEqual(len(row['pv'][-1]), plies)
                    board = chess.variant.AtomicBoard(pos.split(' fen ')[1])
                    winner = board.turn if expected > 0 else not board.turn
                    for move in row['pv'][-1]:
                        board.push_uci(move)
                    self.assertTrue(board.is_variant_loss() or board.is_checkmate())
                    self.assertEqual(board.outcome().winner, winner)

    def test_observe_then_prune(self):
        # Otherwise the root blast shortcut wins before any main-search
        # node can exercise the mate-distance window.
        self.s.send('setoption name BlastWin value false')
        off = self.s.search(WIN, 'go depth 5')
        self.assertEqual(counters(off)['enabled'], 0)
        self.assertGreater(counters(off)['lower'], 0)
        self.enable(True)
        on = self.s.search(WIN, 'go depth 5')
        self.assertEqual(counters(on)['enabled'], 1)
        self.assertGreater(counters(on)['lower'], 0)
        self.assertLess(on['trace'][-1][3], off['trace'][-1][3])
        self.assertEqual(on['pv'][-1], ['g5f7'])
        self.assertEqual(on['trace'][-1][1:3], ('mate', 1))
        self.assertEqual(on['trace'][0], off['trace'][0])  # depth 1 only visits qsearch

    def test_terminal_priority_and_restrictions(self):
        self.enable(True)
        for pos in ('position fen 1rk5/P7/8/8/8/8/8/K7 w - - 150 1',
                    WIN + ' b1c3 b8c6 c3b1 c6b8' * 4):
            row = self.s.search(pos, 'go depth 4')
            self.assertEqual(row['trace'][-1][1:3], ('cp', 0))
            self.assertEqual(row['pv'], [[]])
            self.assertEqual(counters(row), dict(enabled=1, lower=0, upper=0))
        for threads in (1, 4):
            self.s.send(f'setoption name Threads value {threads}')
            for pos, move, score in [
                    ('position fen 1rk5/P7/8/8/8/8/8/K7 w - - 0 1', 'a7b8n', 1),
                    ('position fen 8/4k3/8/3pP3/8/8/8/K7 w - d6 0 1', 'e5d6', 1),
                    ('position fen 7k/6p1/8/8/8/8/r5R1/K7 w - - 0 1', 'g2g7', 1),
                    (THREAT, 'a6a5', -1)]:
                row = self.s.search(pos, 'go depth 4 searchmoves ' + move)
                self.assertEqual(row['bestmove'], move)
                self.assertEqual(row['trace'][-1][1:3], ('mate', score))
            row = self.s.search(WIN, 'go depth 2 searchmoves g5h3')
            self.assertEqual(row['bestmove'], 'g5h3')

    def test_persistent_and_parallel(self):
        # Both pawn pushes vacate f7 and delay mate by one turn. Check
        # the distance independently of the TT and thread tie-break.
        self.s.send('setoption name SearchMode value reference')
        for move in ('f7f5', 'f7f6'):
            row = self.s.search(THREAT, 'go depth 4 searchmoves ' + move)
            self.assertEqual(row['trace'][-1][1:3], ('mate', -2))
            self.assertTrue(all(it[1] == 'cp' for it in row['trace'][:-1]))
        self.s.send('setoption name SearchMode value atomic')
        for threads in (1, 4):
            self.s.send(f'setoption name Threads value {threads}')
            for option in ('PersistentTT', 'ReversibleTT', 'GroupedTT'):
                self.s.send('setoption name ' + option + ' value true')
            self.s.send('setoption name DeeperTT value all')
            for enabled in (False, True, False):
                self.enable(enabled)
                for age in (1, 2):
                    row = self.s.search(THREAT, 'go depth 5')
                    self.assertEqual(row['tt']['age'], age)
                    self.assertEqual(row['tt']['bytes'], 16 * 1024**2)
                    self.assertEqual(counters(row)['enabled'], int(enabled))
                    self.assertEqual(row['trace'][-1][1:3], ('mate', -2))
                    self.assertIn(row['bestmove'], ('f7f5', 'f7f6'))
            self.enable(True)
            row = self.s.search(START, 'go nodes 5000')
            self.assertTrue(any('reason nodes' in x and 'nodes 5000 ' in x for x in row['log']))
            row = self.s.search(START, 'go infinite', interrupt='stop')
            self.assertTrue(any('reason stop' in x for x in row['log']))


if __name__ == '__main__':
    unittest.main()
