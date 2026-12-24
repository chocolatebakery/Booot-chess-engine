"""Regression checks for the parallel measurements and the paired match."""
import struct
import unittest

import blast_sprt
from atomic_parallel_profile import overlap, profile


class ParallelProbe(unittest.TestCase):
    def test_overlap_is_per_table_and_per_search_depth(self):
        def record(slot, history, depth=2, clock=5):
            return struct.pack('<QQiBBBB', 44, history, clock, depth, slot, 1, 0)
        data = (record(0, 7) * 2 + record(0, 7, depth=3) + record(1, 7)
                + record(1, 9) + record(2, 7, clock=6))
        counts = overlap(data)
        self.assertEqual((counts['probes'], counts['hits'], counts['cuts']), (6, 6, 0))
        self.assertEqual((counts['boards'], counts['boards_extra']), (4, 2))
        self.assertEqual((counts['contexts'], counts['contexts_extra']), (5, 1))

    def test_cut_requires_a_hit(self):
        with self.assertRaises(ValueError):
            overlap(struct.pack('<QQiBBBB', 44, 7, 5, 2, 0, 0, 1))

    def test_split_accounting_and_hash_budget(self):
        row = dict(log=['info string capacity 1048576'] * 2, trace=[(1, 'cp', 1, 10, 'a2a3')])
        row['log'].extend(['info string split 1 -1 2', 'info string split 1 0 5',
                           'info string split 1 1 3'])
        counts = profile(row, b'', 2, 2)['counts']
        self.assertEqual((counts['serial'], counts['largest']), (2, 5))
        with self.assertRaises(ValueError):
            profile(row, b'', 2, 1)
        row['log'].pop()
        with self.assertRaises(ValueError):
            profile(row, b'', 2, 2)

    def test_match_uses_one_thread_setting_per_side(self):
        opts = blast_sprt.common('Threads')
        self.assertNotIn('Threads', opts)
        self.assertEqual(opts['Hash'], 16)
        self.assertEqual(opts['BoootProbCut'], 'off')
        self.assertEqual(blast_sprt.setting('Threads', True), '6')
        self.assertEqual(blast_sprt.setting('Threads', False), '1')
        self.assertEqual(blast_sprt.common('BoootProbCut')['Threads'], 1)


if __name__ == '__main__':
    unittest.main()
