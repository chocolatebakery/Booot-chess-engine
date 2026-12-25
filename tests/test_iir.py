"""Exercise Booot's PV and cut-node reductions with v17 and Gen01."""
import hashlib
import unittest

from atomic_mate_probe import mates, mode_counters
from atomic_pv_probe import NET, START
from atomic_search_cost import positions
from test_persistent_tt import ENGINE, Session


@unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
class BoootIIR(unittest.TestCase):
    def setUp(self):
        self.s = Session(ENGINE)
        self.addCleanup(self.s.close)
        options = self.s.setup()
        self.assertIn('option name BoootIIR type combo default on var off var audit var on', options)
        self.assertIn('option name BoootTime type check default true', options)
        self.s.send('setoption name Hash value 16')

    def mode(self, mode):
        self.s.send('setoption name BoootIIR value ' + mode)

    def test_default_is_active(self):
        row = self.s.search(dict(positions())['opening_41'], 'go depth 8')
        self.assertEqual(mode_counters(row, 'iir')['mode'], 2)

    def test_audit_and_reductions(self):
        # With iterative deepening most nodes have an ordering move.
        # Gen01 has no cut-node candidates in the depth 8 suite.
        gen01 = hashlib.sha256(NET.read_bytes()).hexdigest().startswith('d79ee229')
        cases = dict(positions())
        go = 'go depth 11'
        for pos in (cases['opening_41'], cases['opening_125'] if gen01 else START):
            with self.subTest(position=pos):
                self.mode('off')
                self.s.send('ucinewgame')
                ref = self.s.search(pos, go)
                self.assertFalse(any(x.startswith('info string iir ') for x in ref['log']))
                self.mode('audit')
                self.s.send('ucinewgame')
                audit = self.s.search(pos, go)
                for key in ('trace', 'pv', 'bestmove'):
                    self.assertEqual(audit[key], ref[key])
                stats = mode_counters(audit, 'iir')
                self.assertEqual((stats['mode'], stats['reduced']), (1, 0))
                self.assertGreater(stats['pv'] + stats['cut'], stats['protected'])
                self.mode('on')
                self.s.send('ucinewgame')
                row = self.s.search(pos, go)
                stats = mode_counters(row, 'iir')
                self.assertEqual(stats['mode'], 2)
                self.assertGreater(min(stats['pv'], stats['cut'], stats['reduced']), 0)
                self.assertEqual(stats['pv'] + stats['cut'], stats['protected'] + stats['reduced'])
                self.assertEqual(row['bestmove'], ref['bestmove'])
                self.mode('off')

    def test_mates(self):
        for name, pos in mates():
            with self.subTest(name=name):
                self.mode('off')
                ref = self.s.search(pos, 'go depth 5')
                self.mode('on')
                row = self.s.search(pos, 'go depth 5')
                self.assertEqual(row['trace'][-1][1], 'mate')
                self.assertEqual(row['trace'][-1][1:3], ref['trace'][-1][1:3])
                self.assertEqual(row['bestmove'], ref['bestmove'])

    def test_parallel_limits_and_persistence(self):
        for option in ('PersistentTT', 'GroupedTT', 'ReversibleTT'):
            self.s.send(f'setoption name {option} value true')
        self.s.send('setoption name Threads value 4')
        for mode in ('audit', 'on'):
            self.mode(mode)
            row = self.s.search(START, 'go depth 6')
            self.assertEqual(row['tt']['age'], 1)
            stats = mode_counters(row, 'iir')
            self.assertEqual(stats['mode'], 1 if mode == 'audit' else 2)
            eligible = stats['pv'] + stats['cut'] - stats['protected']
            self.assertGreaterEqual(eligible, 0)
            self.assertEqual(stats['reduced'], 0 if mode == 'audit' else eligible)
            row = self.s.search(START, 'go nodes 5000')
            self.assertEqual(row['tt']['age'], 2)
            self.assertTrue(any('reason nodes' in x and 'nodes 5000 ' in x for x in row['log']))
            row = self.s.search(START, 'go infinite', interrupt='stop')
            self.assertTrue(any('reason stop' in x for x in row['log']))
        self.mode('off')
        self.assertEqual(self.s.search()['tt']['age'], 1)

    def test_reference_search_ignores_iir(self):
        self.s.send('setoption name SearchMode value reference')
        self.mode('on')
        row = self.s.search(START, 'go depth 3')
        self.assertFalse(any(x.startswith('info string iir ') for x in row['log']))


if __name__ == '__main__':
    unittest.main()
