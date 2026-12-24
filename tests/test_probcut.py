"""Audit Atomic ProbCut with the same network on both sides."""
import unittest

from atomic_mate_probe import mates, mode_counters
from atomic_pv_probe import START
from atomic_search_cost import positions
from test_persistent_tt import ENGINE, Session


@unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
class BoootProbCut(unittest.TestCase):
    def setUp(self):
        self.s = Session(ENGINE)
        self.addCleanup(self.s.close)
        self.assertIn('option name BoootProbCut type combo default off var off var audit var on',
                      self.s.setup())
        self.s.send('setoption name Hash value 16')

    def mode(self, name):
        self.s.send('setoption name BoootProbCut value ' + name)

    def test_audit_and_cutoffs(self):
        verified = cuts = 0
        cases = dict(positions())
        for name in ('game_3_ply_16', 'game_6_ply_16', 'game_8_ply_16'):
            with self.subTest(name=name):
                self.mode('off')
                ref = self.s.search(cases[name], 'go depth 7')
                self.assertFalse(any('info string probcut ' in x for x in ref['log']))
                self.mode('audit')
                audit = self.s.search(cases[name], 'go depth 7')
                stats = mode_counters(audit, 'probcut')
                self.assertEqual(stats['mode'], 1)
                self.assertEqual(stats['verified'], stats['cutoffs'])
                self.assertLessEqual(stats['cutoffs'], stats['rechecks'])
                self.assertLessEqual(stats['rechecks'], stats['attempts'])
                self.assertEqual(stats['lost_mates'], 0)
                verified += stats['verified']
                self.assertEqual(audit['pv'], ref['pv'])
                self.assertEqual([x[:3] for x in audit['trace']], [x[:3] for x in ref['trace']])
                self.assertEqual(audit['trace'][-1][3], ref['trace'][-1][3] + stats['probe_nodes'])
                self.mode('on')
                row = self.s.search(cases[name], 'go depth 7')
                stats = mode_counters(row, 'probcut')
                self.assertEqual((stats['mode'], stats['verified']), (2, 0))
                self.assertEqual(row['trace'][:5], ref['trace'][:5])
                cuts += stats['cutoffs']
        self.assertGreater(verified, 0)
        self.assertGreater(cuts, 0)

    def test_parallel_stop_and_modes(self):
        for option in ('PersistentTT', 'ReversibleTT', 'GroupedTT'):
            self.s.send(f'setoption name {option} value true')
        self.s.send('setoption name Threads value 4')
        self.s.send('setoption name BoootSingular value audit')
        self.s.send('setoption name NullMovePruning value audit')
        self.mode('audit')
        row = self.s.search(dict(positions())['game_6_ply_16'], 'go depth 7')
        stats = mode_counters(row, 'probcut')
        self.assertGreater(stats['attempts'], 0)
        self.assertEqual(stats['verified'], stats['cutoffs'])
        self.assertEqual(row['tt']['tables'], 4)
        self.mode('on')
        row = self.s.search(START, 'go nodes 5000')
        self.assertEqual(row['tt']['age'], 1)
        self.assertTrue(any('reason nodes' in x and 'nodes 5000 ' in x for x in row['log']))
        row = self.s.search(START, 'go infinite', interrupt='stop')
        self.assertTrue(any('reason stop' in x for x in row['log']))
        self.mode('off')
        self.assertEqual(self.s.search()['tt']['age'], 1)

    def test_mates(self):
        for name, pos in mates():
            with self.subTest(name=name):
                self.mode('off')
                ref = self.s.search(pos, 'go depth 6')
                self.mode('on')
                row = self.s.search(pos, 'go depth 6')
                self.assertEqual(ref['trace'][-1][1], 'mate')
                self.assertEqual(row['trace'][-1][1:3], ref['trace'][-1][1:3])

    def test_immediate_win_and_reference(self):
        self.mode('on')
        win = START + ' moves g1f3 a7a6 f3g5 a6a5'
        row = self.s.search(win, 'go depth 7 searchmoves g5f7')
        self.assertEqual(row['bestmove'], 'g5f7')
        self.assertEqual(mode_counters(row, 'probcut')['attempts'], 0)
        self.s.send('setoption name SearchMode value reference')
        self.assertFalse(any('info string probcut ' in x for x in self.s.search()['log']))


if __name__ == '__main__':
    unittest.main()
