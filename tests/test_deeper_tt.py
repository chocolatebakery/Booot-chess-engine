"""UCI regressions for the four TT-3 modes, using the local v17 network."""
import os
import unittest

from atomic_pv_probe import START, iterations, run
from test_atomic_pv import replay

ENGINE = os.environ.get('BOOOT_TEST_ENGINE')
MODES = ('off', 'exact', 'bounds', 'all')


@unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
class DeeperTT(unittest.TestCase):
    def search(self, mode, pos, go, threads=1, **options):
        row = run(ENGINE, pos, go, threads, options=dict(DeeperTT=mode, **options))
        self.assertIn('option name DeeperTT type combo default off var off var exact var bounds var all',
                      row['log'])
        return list(iterations(row)), replay(pos, row)

    def test_isolate_deeper_entries(self):
        # With one path length per iteration, disabling reductions leaves
        # no deeper hits in this fixture. With LMR, bounds affect the tree.
        pos = 'position fen 7k/3p4/8/2B5/6r1/8/5P2/K7 w - - 0 1'
        reference = self.search('off', pos, 'go depth 5', LMR='false')
        for mode in MODES[1:]:
            self.assertEqual(reference, self.search(mode, pos, 'go depth 5', LMR='false'))
        traces = [self.search(mode, pos, 'go depth 7')[0] for mode in MODES]
        self.assertNotEqual(traces[0], traces[2])

    def test_mate_and_terminal(self):
        win = START + ' moves g1f3 a7a6 f3g5 a6a5'
        draw = START + ' moves' + ' g1f3 g8f6 f3g1 f6g8' * 2
        for mode in MODES:
            with self.subTest(mode=mode):
                trace, pv = self.search(mode, win, 'go depth 4 searchmoves g5f7')
                self.assertEqual(trace[-1][1:3], ('mate', 1))
                self.assertEqual(pv[-1], ['g5f7'])
                trace, pv = self.search(mode, draw, 'go depth 3')
                self.assertEqual(trace[-1][1:3], ('cp', 0))
                self.assertEqual(pv, [[]])

    def test_parallel_restricted_root(self):
        for mode in MODES:
            trace, _ = self.search(mode, START, 'go depth 5 searchmoves g1f3 d2d4', 2,
                                   GroupedTT='true', ReversibleTT='true')
            self.assertEqual(trace[-1][0], 5)
            self.assertIn(trace[-1][4], ('g1f3', 'd2d4'))


if __name__ == '__main__':
    unittest.main()
