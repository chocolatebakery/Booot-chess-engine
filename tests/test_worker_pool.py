"""Check reuse, cancellation and ownership of per-group search state."""
import unittest

from atomic_mate_probe import mates
from atomic_parallel_probe import signature
from atomic_pool_probe import fields, verify
from atomic_pv_probe import START
from atomic_search_cost import positions
from test_persistent_tt import ENGINE, Session


@unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
class BoootWorkerPool(unittest.TestCase):
    def setUp(self):
        self.s = Session(ENGINE)
        self.addCleanup(self.s.close)
        self.assertIn('option name BoootWorkerPool type check default false', self.s.setup())
        self.option('Threads', 6)

    def option(self, name, value):
        self.s.send(f'setoption name {name} value {value}')

    def compare(self, pos, go):
        rows = {}
        for mode, value in [('off', 'false'), ('on', 'true')]:
            self.option('BoootWorkerPool', value)
            row = self.s.search(pos, go)
            verify(row, mode)
            rows[mode] = row
        self.assertEqual(signature({0: rows['off']}), signature({0: rows['on']}))
        for prefix in ('blast ', 'mdp ', 'probcut ', 'nmp ', 'singular ', 'correction ', 'rfp '):
            logs = [[x for x in row['log'] if x.startswith('info string ' + prefix)]
                    for row in rows.values()]
            self.assertEqual(*logs)
        return rows

    def test_depth_and_per_iteration_counters(self):
        self.option('BoootProbCut', 'audit')
        self.option('BoootSingular', 'audit')
        self.option('BoootCorrection', 'audit')
        self.option('NullMovePruning', 'audit')
        rows = self.compare(START, 'go depth 7')
        self.assertEqual(rows['off']['parallel']['created'], 42)
        self.assertEqual(rows['on']['parallel']['created'], 6)
        self.assertEqual(rows['on']['parallel']['batches'], 7)
        self.assertGreater(rows['on']['parallel']['hz'], 0)

    def test_restricted_root_and_table_lifetime(self):
        self.option('PersistentTT', 'true')
        self.option('BoootWorkerPool', 'true')
        for moves, slots in [('g1f3', 0), ('g1f3 e2e4 d2d4', 2), ('', 6)]:
            for age in (1, 2):
                row = self.s.search(go='go depth 5' + (' searchmoves ' + moves if moves else ''))
                verify(row, 'on')
                self.assertEqual(row['parallel']['created'], slots)
                self.assertEqual(row['tt']['tables'], max(1, slots))
                self.assertEqual(row['tt']['age'], age)
                if moves:
                    self.assertIn(row['bestmove'], moves.split())

    def test_mates_and_special_moves(self):
        cases = dict(positions())
        for name in ('castle', 'ep', 'illegal_ep', 'game_44'):
            self.compare(cases[name], 'go depth 5')
        for name, pos in mates():
            with self.subTest(case=name):
                self.compare(pos, 'go depth 5')
        self.option('SearchMode', 'reference')
        self.compare(START, 'go depth 3')

    def test_stop_reconfigure_and_global_node_cap(self):
        self.option('BoootWorkerPool', 'true')
        for threads in (2, 4, 6, 8, 64):
            self.option('Threads', threads)
            for limit in (1, 4000):
                row = self.s.search(go=f'go nodes {limit}')
                self.assertEqual(fields(row, 'info string search end reason ', 1)['nodes'], limit)
            for interrupt in ('stop', 'setoption name Hash value 8',
                              'setoption name BoootWorkerPool value false'):
                row = self.s.search(go='go infinite', interrupt=interrupt)
                self.assertEqual(sum(l.startswith('bestmove ') for l in row['log']), 1)
                self.assertEqual(row['bestmove'], row['pv'][-1][0])
            self.assertEqual(fields(self.s.search(), 'info string parallel ')['pool'], 0)
            self.option('BoootWorkerPool', 'true')
        self.option('Threads', 1)
        self.assertFalse(any(l.startswith('info string parallel ') for l in self.s.search()['log']))

    def test_deadlines_and_restarting_search(self):
        self.option('BoootWorkerPool', 'true')
        self.option('PersistentTT', 'true')
        for i in range(12):
            self.s.send('position startpos')
            self.s.send('go infinite')
            self.s.until('info depth 3 ')
            self.s.send(('ucinewgame', 'position startpos', 'stop')[i % 3])
            self.s.until('bestmove ')
            self.s.send('isready')
            self.assertEqual(self.s.until('readyok'), ['readyok'])
            row = self.s.search(go='go movetime 25')
            self.assertEqual(sum(l.startswith('bestmove ') for l in row['log']), 1)
            self.assertNotEqual(row['bestmove'], '0000')
            if row['trace']:
                verify(row, 'on')


if __name__ == '__main__':
    unittest.main()
