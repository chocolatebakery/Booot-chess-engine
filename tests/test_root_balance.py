"""Root assignment must respect the legal root set and completed iterations."""
import unittest

from atomic_mate_probe import mates
from atomic_parallel_probe import signature
from atomic_pool_probe import fields
from atomic_search_cost import positions
from test_persistent_tt import ENGINE, Session


@unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
class RootBalance(unittest.TestCase):
    def setUp(self):
        self.s = Session(ENGINE)
        self.addCleanup(self.s.close)
        self.assertIn('option name BoootRootBalance type check default false', self.s.setup())
        self.option('Threads', 6)

    def option(self, name, value):
        self.s.send(f'setoption name {name} value {value}')

    def stats(self, row):
        return fields(row, 'info string rootbalance ')

    def test_move_costs_and_pool(self):
        self.option('BoootRootBalance', 'true')
        shifts = 0
        for name, pos in list(positions())[:8]:
            with self.subTest(case=name):
                rows = []
                for pool in ('false', 'true'):
                    self.option('BoootWorkerPool', pool)
                    row = self.s.search(pos, 'go depth 7')
                    stats = self.stats(row)
                    self.assertEqual(stats['samples'], 7)
                    self.assertLessEqual(stats['shifted'], stats['planned'])
                    self.assertLessEqual(stats['planned'], 2)
                    self.assertLessEqual(stats['largest'], stats['groups'])
                    self.assertLessEqual(stats['groups'], row['trace'][-1][3])
                    self.assertGreater(stats['largest'], 0)
                    shifts += stats['shifted']
                    rows.append(row)
                self.assertEqual(signature({0: rows[0]}), signature({0: rows[1]}))
                self.assertEqual(self.stats(rows[0]), self.stats(rows[1]))
        self.assertGreater(shifts, 0)

    def test_disabled_serial_and_restricted_roots(self):
        self.assertEqual(self.stats(self.s.search())['enabled'], 0)
        self.option('BoootRootBalance', 'true')
        self.option('BoootWorkerPool', 'true')
        self.option('PersistentTT', 'true')
        for moves in ('g1f3', 'e2e4 d2d4', 'e2e4 d2d4 g1f3', 'b1c3 g1f3 e2e4 d2d4'):
            row = self.s.search(go='go depth 6 searchmoves ' + moves)
            self.assertIn(row['bestmove'], moves.split())
            self.assertEqual(self.stats(row)['enabled'], int(len(moves.split()) >= 3))
        self.option('Threads', 1)
        self.assertFalse(any('rootbalance' in l for l in self.s.search()['log']))
        self.option('Threads', 4)
        self.option('SearchMode', 'reference')
        self.assertFalse(any('rootbalance' in l for l in self.s.search()['log']))

    def test_atomic_outcomes_and_promotions(self):
        self.option('BoootWorkerPool', 'true')
        for name, pos in list(mates()) + [('game_44', dict(positions())['game_44'])]:
            with self.subTest(case=name):
                self.option('BoootRootBalance', 'false')
                base = self.s.search(pos, 'go depth 7')
                self.option('BoootRootBalance', 'true')
                current = self.s.search(pos, 'go depth 7')
                self.assertEqual(signature({0: base}), signature({0: current}))
        pos = 'position fen 1r5k/P7/8/8/8/8/8/K7 w - - 0 1'
        for moves in ('a7b8n a7b8r a7b8b', 'a7a8r a7a8n a7a8b'):
            row = self.s.search(pos, 'go depth 7 searchmoves ' + moves)
            self.assertIn(row['bestmove'], moves.split())
            self.assertEqual(self.stats(row)['enabled'], 1)

    def test_stop_and_reconfiguration(self):
        self.option('BoootWorkerPool', 'true')
        self.option('BoootRootBalance', 'true')
        for t in (2, 6, 8, 64):
            self.option('Threads', t)
            row = self.s.search(go='go nodes 50000')
            end = fields(row, 'info string search end reason ', 1)
            self.assertEqual(end['nodes'], 50000)
            self.assertEqual(self.stats(row)['samples'], end['completed'])
        self.s.send('position startpos')
        self.s.send('go infinite')
        self.s.until('info depth 6 ')
        self.option('BoootRootBalance', 'false')
        log = self.s.until('bestmove ')
        self.assertEqual(fields({'log': log}, 'info string rootbalance ')['enabled'], 1)
        self.assertEqual(self.stats(self.s.search())['enabled'], 0)


if __name__ == '__main__':
    unittest.main()
