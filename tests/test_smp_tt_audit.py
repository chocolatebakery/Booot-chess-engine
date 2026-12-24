"""Use BOOOT_AUDIT_ENGINE for a live (not fixed-control) diagnostic build."""
import os
import unittest

from atomic_parallel_probe import signature
from atomic_pool_probe import fields
from atomic_smp_tt_audit import check_row
from test_persistent_tt import ENGINE, Session


PROBE = os.environ.get('BOOOT_AUDIT_ENGINE')


@unittest.skipUnless(PROBE, 'BOOOT_AUDIT_ENGINE not set')
class ShadowTT(unittest.TestCase):
    def setUp(self):
        self.s = Session(PROBE)
        self.addCleanup(self.s.close)
        self.s.setup()
        self.option('BoootSMP', 'true')
        self.option('Threads', 6)

    def option(self, key, value):
        self.s.send(f'setoption name {key} value {value}')

    def test_isolation(self):
        self.option('PersistentTT', 'true')
        self.option('ReversibleTT', 'true')
        for _ in range(2):
            report = check_row(self.s.search(go='go depth 6'))
            self.assertGreater(report['writes'], 0)
        # A single legal root choice leaves no other writers this go.
        one = check_row(self.s.search(go='go depth 6 searchmoves e2e4'))
        self.assertGreater(one['probes'], 0)
        self.assertEqual(one['foreign'], 0)
        self.option('BoootCorrection', 'on')
        disabled = check_row(self.s.search(go='go depth 5'))
        self.assertEqual(disabled['probes'], 0)
        self.assertEqual(disabled['writes'], 0)

    def test_rule50_and_terminals(self):
        # No pawn or capture can reset the clock on the first ply.
        pos = 'position fen 7k/8/8/8/8/8/R7/KR6 w - - {} 50'
        go = 'go depth 2 searchmoves a2b2 a2c2 a2d2'
        near = check_row(self.s.search(pos.format(89), go))
        self.assertEqual(near['probes'], 0)
        self.assertGreater(check_row(self.s.search(pos.format(0), go))['probes'], 0)
        draw = 'position startpos moves' + ' g1f3 g8f6 f3g1 f6g8' * 2
        self.option('BlastWin', 'true')
        win = 'position fen 8/8/8/4k3/3p4/3R4/8/K7 w - - 0 1'
        for position in (draw, win):
            row = self.s.search(position)
            self.assertFalse(any('string shadow ' in s for s in row['log']))
        self.assertEqual(row['bestmove'], 'd3d4')

    def test_abort_and_restart(self):
        for n in (1, 20000, 80000):
            row = self.s.search(go=f'go nodes {n}')
            self.assertEqual(check_row(row)['nodes'], n)
        row = self.s.search(go='go infinite', interrupt='stop')
        self.assertEqual(check_row(row)['nodes'],
                         fields(row, 'info string search end reason ', 1)['nodes'])
        self.assertGreater(check_row(self.s.search(go='go depth 6'))['checked'], 0)

    @unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
    def test_unchanged_control(self):
        base = Session(ENGINE)
        self.addCleanup(base.close)
        base.setup()
        for threads in (1, 6):
            for session in (base, self.s):
                session.send('setoption name BoootSMP value false')
                session.send(f'setoption name Threads value {threads}')
            expected = base.search(go='go depth 7')
            actual = self.s.search(go='go depth 7')
            self.assertEqual(signature({0: expected}), signature({0: actual}))
            self.assertFalse(any('string shadow ' in s for s in actual['log']))


if __name__ == '__main__':
    unittest.main()
