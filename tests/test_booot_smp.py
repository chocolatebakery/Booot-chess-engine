"""Check Booot-style parallel iterations, including cancellation before D1."""
import unittest

from atomic_mate_probe import mates
from atomic_pool_probe import fields
from atomic_search_cost import positions
from atomic_smp_probe import audit
from test_persistent_tt import ENGINE, Session


@unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
class BoootSMP(unittest.TestCase):
    def setUp(self):
        self.s = Session(ENGINE)
        self.addCleanup(self.s.close)
        self.assertIn('option name BoootSMP type check default false', self.s.setup())
        self.option('BoootSMP', 'true')
        self.option('Threads', 6)

    def option(self, key, value):
        self.s.send(f'setoption name {key} value {value}')

    def test_completed_scores(self):
        for lmr, cases, depth in [('true', list(mates()), 5),
                                  ('false', list(positions())[:8], 6)]:
            self.option('LMR', lmr)
            for name, pos in cases:
                with self.subTest(case=name):
                    self.option('Threads', 1)
                    serial = self.s.search(pos, f'go depth {depth}')
                    self.option('Threads', 6)
                    row = self.s.search(pos, f'go depth {depth}')
                    self.assertEqual(serial['trace'][-1][1:3], row['trace'][-1][1:3])
                    if any(l.startswith('info string smp ') for l in row['log']):
                        audit(row)

    def test_budget_and_interruptions(self):
        for t in (2, 6, 8, 64):
            self.option('Threads', t)
            for n in (1, 50000):
                row = self.s.search(go=f'go nodes {n}')
                self.assertEqual(fields(row, 'info string search end reason ', 1)['nodes'], n)
                self.assertEqual(audit(row)['workers'], min(t, 20))
                self.assertNotEqual(row['bestmove'], '0000')
            audit(self.s.search(go='go infinite', interrupt='stop'))
        # 88 legal root moves, enough to actually start all 64 workers.
        wide = 'position fen 7k/8/8/1Q3Q2/8/2Q3Q1/8/K7 w - - 0 1'
        self.assertEqual(audit(self.s.search(wide, 'go depth 2'))['workers'], 64)
        self.option('Threads', 6)
        audit(self.s.search(go='go movetime 100'))
        audit(self.s.search(go='go wtime 3000 btime 3000 winc 100 binc 100'))
        audit(self.s.search(go='go infinite', interrupt='setoption name BoootSMP value false'))
        self.assertFalse(any('string smp' in x for x in self.s.search()['log']))

    def test_partition_and_hints(self):
        self.option('BoootRootBalance', 'true')
        self.option('BoootWorkerPool', 'true')
        self.option('PersistentTT', 'true')
        self.option('GroupedTT', 'true')
        self.option('Hash', 8)
        cold = self.s.search(go='go depth 7')
        stats = audit(cold)
        self.assertEqual(stats['workers'], 6)
        self.assertGreater(stats['writes'], 0)
        self.assertLessEqual(cold['tt']['bytes'], 8 * 1024**2)
        self.assertEqual(cold['tt']['tables'], 6)
        self.assertGreater(self.s.search()['tt']['reused'], 0)
        for moves in ('e2e4 d2d4', 'g1f3'):
            row = self.s.search(go='go depth 6 searchmoves ' + moves)
            self.assertIn(row['bestmove'], moves.split())
            self.assertEqual(row['tt']['tables'], len(moves.split()))
            self.assertEqual(row['tt']['reused'], 0)
            self.assertEqual(audit(row)['workers'], len(moves.split()))
        self.option('SearchMode', 'reference')
        self.assertFalse(any('string smp' in x for x in self.s.search()['log']))

    def test_special_roots(self):
        pos = 'position fen 1r5k/P7/8/8/8/8/8/K7 w - - 0 1'
        for moves in ('a7b8n a7b8r a7b8b', 'a7a8r a7a8n a7a8b'):
            row = self.s.search(pos, 'go depth 6 searchmoves ' + moves)
            self.assertIn(row['bestmove'], moves.split())
            self.assertEqual(audit(row)['workers'], 3)
        draw = 'position startpos moves' + ' g1f3 g8f6 f3g1 f6g8' * 4
        self.assertEqual(self.s.search(draw)['pv'], [[]])
        win = 'position fen 8/8/8/4k3/3p4/3R4/8/K7 w - - 0 1'
        self.assertEqual(self.s.search(win)['bestmove'], 'd3d4')
        row = self.s.search(win, 'go nodes 1 searchmoves d3a3 d3c3')
        self.assertIn(row['bestmove'], ['d3a3', 'd3c3'])


if __name__ == '__main__':
    unittest.main()
