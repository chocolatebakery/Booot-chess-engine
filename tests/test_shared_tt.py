"""Exercise the experimental score table with real UCI workers."""
import unittest

from atomic_mate_probe import mates
from atomic_pool_probe import fields
from atomic_search_cost import positions
from atomic_smp_probe import audit
from test_persistent_tt import ENGINE, Session


@unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
class SharedTT(unittest.TestCase):
    def setUp(self):
        self.s = Session(ENGINE)
        self.addCleanup(self.s.close)
        self.assertIn('option name BoootSharedTT type check default false', self.s.setup())
        self.option('BoootSMP', 'true')
        self.option('BoootSharedTT', 'true')
        self.option('Threads', 6)

    def option(self, key, value):
        self.s.send(f'setoption name {key} value {value}')

    def stats(self, row, mb=16):
        audit(row)
        stat = fields(row, 'info string sharedtt ')
        self.assertLessEqual(stat['private'] + stat['shared'], mb * 1024**2)
        self.assertLessEqual(stat['cuts'], stat['probes'])
        if 'tt' in row:
            self.assertEqual(row['tt']['bytes'], stat['private'])
        return stat

    def test_smp_only(self):
        for key, off, on in [('BoootSMP', 'false', 'true'), ('Threads', 1, 6),
                             ('SearchMode', 'reference', 'atomic'),
                             ('BoootSharedTT', 'false', 'true')]:
            self.option(key, off)
            self.assertFalse(any('string sharedtt ' in s for s in self.s.search()['log']))
            self.option(key, on)
        self.option('BoootCorrection', 'on')
        stat = self.stats(self.s.search())
        for key in ('shared', 'cuts', 'stores', 'probes'):
            self.assertEqual(stat[key], 0)

    def test_partition_and_reset(self):
        self.option('PersistentTT', 'true')
        self.option('GroupedTT', 'true')
        for mb, threads in [(1, 4), (8, 8), (16, 6)]:
            self.option('Hash', mb)
            self.option('Threads', threads)
            cold = self.stats(self.s.search(go='go depth 6'), mb)
            self.assertGreater(cold['shared'], 0)
            self.assertGreater(cold['cuts'], 0)
            warm = self.s.search(go='go depth 6')
            self.stats(warm, mb)
            self.assertGreater(warm['tt']['reused'], 0)
            single = self.stats(self.s.search(go='go depth 5 searchmoves g1f3'), mb)
            self.assertEqual(single['shared'], 0)
            self.assertEqual(single['cuts'], 0)
            self.assertEqual(self.stats(self.s.search(), mb)['shared'], cold['shared'])

    def test_interruption(self):
        for n in (1, 50000):
            row = self.s.search(go=f'go nodes {n}')
            self.stats(row)
            self.assertEqual(fields(row, 'info string search end reason ', 1)['nodes'], n)
        for _ in range(3):
            self.stats(self.s.search(go='go infinite', interrupt='stop'))
        self.stats(self.s.search(go='go infinite', interrupt='setoption name BoootSharedTT value false'))
        self.assertFalse(any('string sharedtt ' in s for s in self.s.search()['log']))

    def test_many_writers_and_restricted_roots(self):
        self.option('Hash', 1)
        self.option('Threads', 64)
        wide = 'position fen 7k/8/8/1Q3Q2/8/2Q3Q1/8/K7 w - - 0 1'
        row = self.s.search(wide, 'go depth 3')
        self.assertEqual(audit(row)['workers'], 64)
        self.assertGreater(self.stats(row, 1)['stores'], 0)
        promotion = 'position fen 1r5k/P7/8/8/8/8/8/K7 w - - 0 1'
        for moves in ('a7b8n a7b8r a7b8b', 'a7a8r a7a8n a7a8b'):
            row = self.s.search(promotion, 'go depth 6 searchmoves ' + moves)
            self.assertIn(row['bestmove'], moves.split())
            self.stats(row, 1)

    def test_scores(self):
        cuts = 0
        for lmr, cases, depth in [('true', list(mates()), 5),
                                  ('false', list(positions())[:8], 6)]:
            self.option('LMR', lmr)
            for name, pos in cases:
                with self.subTest(case=name):
                    scores = []
                    for threads, smp in [(1, 'false'), (6, 'false'), (6, 'true')]:
                        self.option('Threads', threads)
                        self.option('BoootSMP', smp)
                        row = self.s.search(pos, f'go depth {depth}')
                        scores.append(row['trace'][-1][1:3])
                    self.assertEqual(len(set(scores)), 1, scores)
                    cuts += self.stats(row)['cuts']
        self.assertGreater(cuts, 0)


if __name__ == '__main__':
    unittest.main()
