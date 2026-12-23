"""Booot exclusion searches, using the project's v17 network."""
import unittest

from atomic_mate_probe import mates, mode_counters
from atomic_pv_probe import START
from atomic_search_cost import positions
from test_persistent_tt import ENGINE, Session


@unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
class BoootSingular(unittest.TestCase):
    def setUp(self):
        self.s = Session(ENGINE)
        self.addCleanup(self.s.close)
        options = self.s.setup()
        self.assertIn('option name BoootSingular type combo default off var off var audit var on',
                      options)
        self.s.send('setoption name Hash value 16')

    def mode(self, mode):
        self.s.send('setoption name BoootSingular value ' + mode)

    def test_audit_and_threshold(self):
        for pos in (START, dict(positions())['game_7_ply_16']):
            self.mode('off')
            ref = self.s.search(pos, 'go depth 7')
            self.assertFalse(any(x.startswith('info string singular ') for x in ref['log']))
            self.mode('audit')
            audit = self.s.search(pos, 'go depth 7')
            stats = mode_counters(audit, 'singular')
            self.assertEqual((stats['mode'], stats['extended']), (1, 0))
            self.assertGreater(stats['confirmed'], 0)
            self.assertGreater(stats['attempts'], stats['confirmed'])
            self.assertEqual(ref['pv'], audit['pv'])
            self.assertEqual(ref['trace'][:-1], audit['trace'][:-1])
            expected = list(ref['trace'][-1])
            expected[3] += stats['probe_nodes']
            self.assertEqual(tuple(expected), audit['trace'][-1])
            self.mode('on')
            row = self.s.search(pos, 'go depth 7')
            stats = mode_counters(row, 'singular')
            self.assertEqual(stats['mode'], 2)
            self.assertEqual(stats['extended'], stats['confirmed'])
            self.assertGreater(stats['extended'], 0)
            self.assertEqual(ref['trace'][:-1], row['trace'][:-1])

    def test_mate_distances(self):
        for name, pos in mates():
            with self.subTest(name=name):
                self.mode('off')
                ref = self.s.search(pos, 'go depth 7')
                self.mode('on')
                row = self.s.search(pos, 'go depth 7')
                self.assertEqual(ref['trace'][-1][1], 'mate')
                self.assertEqual(row['trace'][-1][1:3], ref['trace'][-1][1:3])
                self.assertEqual(row['bestmove'], ref['bestmove'])

    def test_parallel_and_limits(self):
        for option in ('PersistentTT', 'GroupedTT', 'ReversibleTT', 'BoootTTMove'):
            self.s.send(f'setoption name {option} value true')
        self.s.send('setoption name NullMovePruning value on')
        self.s.send('setoption name BoootIIR value on')
        self.s.send('setoption name Threads value 4')
        for mode in ('audit', 'on'):
            self.mode(mode)
            row = self.s.search(START, 'go depth 7')
            self.assertEqual((row['tt']['age'], row['tt']['tables']), (1, 4))
            stats = mode_counters(row, 'singular')
            self.assertGreater(stats['probe_nodes'], 0)
            self.assertEqual(stats['extended'], stats['confirmed'] if mode == 'on' else 0)
            row = self.s.search(START, 'go nodes 5000')
            self.assertEqual(row['tt']['age'], 2)
            self.assertTrue(any('reason nodes' in x and 'nodes 5000 ' in x for x in row['log']))
            row = self.s.search(START, 'go infinite', interrupt='stop')
            self.assertTrue(any('reason stop' in x for x in row['log']))
        self.mode('off')
        self.assertEqual(self.s.search()['tt']['age'], 1)

    def test_restricted_root_and_reference(self):
        self.mode('on')
        self.s.send('setoption name BlastWin value true')
        win = START + ' moves g1f3 a7a6 f3g5 a6a5'
        row = self.s.search(win, 'go depth 7 searchmoves g5f7')
        self.assertEqual(row['pv'][-1], ['g5f7'])
        self.assertEqual(mode_counters(row, 'singular')['attempts'], 0)
        self.s.send('setoption name SearchMode value reference')
        row = self.s.search()
        self.assertFalse(any(x.startswith('info string singular ') for x in row['log']))


if __name__ == '__main__':
    unittest.main()
