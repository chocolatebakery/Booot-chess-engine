"""Use BOOOT_TEST_NET for the network under test, including Gen01 v00."""
import unittest

from atomic_mate_probe import mates, mode_counters
from atomic_pv_probe import START
from test_persistent_tt import ENGINE, Session


@unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
class BoootCorrection(unittest.TestCase):
    def setUp(self):
        self.s = Session(ENGINE)
        self.addCleanup(self.s.close)
        self.assertIn('option name BoootCorrection type combo default off var off var audit var on',
                      self.s.setup())
        self.s.send('setoption name Hash value 16')

    def mode(self, name):
        self.s.send('setoption name BoootCorrection value ' + name)

    def test_audit_and_fresh_history(self):
        ref = self.s.search(START, 'go depth 5')
        self.assertFalse(any(x.startswith('info string correction ') for x in ref['log']))
        self.mode('audit')
        audit = self.s.search(START, 'go depth 5')
        self.assertEqual((audit['trace'], audit['pv']), (ref['trace'], ref['pv']))
        stats = mode_counters(audit, 'correction')
        self.assertEqual(stats['mode'], 1)
        self.assertGreater(stats['updates'], 0)
        self.assertGreater(stats['hits'], 0)
        self.assertLessEqual(stats['abs_sum'], 112 * stats['hits'])
        self.mode('on')
        first = self.s.search(START, 'go depth 5')
        self.assertNotEqual(first['trace'], ref['trace'])
        self.assertEqual(mode_counters(first, 'correction')['mode'], 2)
        self.s.search(START + ' moves e2e4', 'go depth 4')
        fresh = self.s.search(START, 'go depth 5')
        self.assertEqual(first['trace'], fresh['trace'])
        self.assertEqual(mode_counters(first, 'correction'), mode_counters(fresh, 'correction'))
        self.mode('off')
        self.assertEqual(self.s.search(START, 'go depth 5')['trace'], ref['trace'])

    def test_parallel_persistent_and_stop(self):
        self.mode('on')
        for key in ('PersistentTT', 'ReversibleTT', 'GroupedTT'):
            self.s.send(f'setoption name {key} value true')
        self.s.send('setoption name Threads value 4')
        for age in (1, 2):
            row = self.s.search(START, 'go depth 5')
            self.assertEqual((row['tt']['age'], row['tt']['tables'], row['tt']['cuts']), (age, 4, 0))
            self.assertGreater(mode_counters(row, 'correction')['updates'], 0)
        row = self.s.search(START, 'go nodes 5000')
        self.assertTrue(any('reason nodes' in x and 'nodes 5000 ' in x for x in row['log']))
        row = self.s.search(START, 'go infinite', interrupt='stop')
        self.assertTrue(any('reason stop' in x for x in row['log']))
        self.mode('off')
        self.assertEqual(self.s.search()['tt']['age'], 1)

    def test_mate_distances(self):
        for name, pos in mates():
            with self.subTest(name=name):
                self.mode('off')
                ref = self.s.search(pos, 'go depth 5')
                self.mode('on')
                row = self.s.search(pos, 'go depth 5')
                self.assertEqual(ref['trace'][-1][1], 'mate')
                self.assertEqual(row['trace'][-1][1:3], ref['trace'][-1][1:3])

    def test_immediate_win_and_reference(self):
        self.mode('on')
        self.s.send('setoption name BlastWin value true')
        pos = START + ' moves g1f3 a7a6 f3g5 a6a5'
        row = self.s.search(pos, 'go depth 5 searchmoves g5f7')
        self.assertEqual(row['bestmove'], 'g5f7')
        self.assertEqual(mode_counters(row, 'correction')['updates'], 0)
        self.s.send('setoption name SearchMode value reference')
        self.assertFalse(any(x.startswith('info string correction ') for x in self.s.search()['log']))


if __name__ == '__main__':
    unittest.main()
