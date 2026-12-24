"""UCI regressions for the three opt-in Atomic search experiments."""
import hashlib
import os
import unittest

from atomic_blast_profile import measure
from atomic_pv_probe import NET, START, iterations
from test_atomic_pv import replay

ENGINE = os.environ.get('BOOOT_TEST_ENGINE')
BEFORE = START + ' moves g1f3 a7a6'
THREAT = BEFORE + ' f3g5'
WIN = THREAT + ' a6a5'
ALL = ('BlastWin', 'BlastLMR', 'BlastQ')


@unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
class BlastSearch(unittest.TestCase):
    def test_exact_pv_restrictions_and_distance(self):
        for threads in (1, 4):
            for position, move in [
                (WIN, 'g5f7'),
                ('position fen 1rk5/P7/8/8/8/8/8/K7 w - - 0 1', 'a7b8n'),
                ('position fen 8/4k3/8/3pP3/8/8/8/K7 w - d6 0 1', 'e5d6'),
                ('position fen k7/p6R/8/8/8/8/P6r/K7 w - - 0 1', 'h7a7'),
                ('position fen 7k/6p1/8/8/8/8/r5R1/K7 w - - 0 1', 'g2g7'),
            ]:
                row, stats = measure(ENGINE, position, 'go depth 4 searchmoves ' + move, ALL, threads)
                self.assertEqual(list(iterations(row)), [(1, 'mate', 1, 0, move)])
                self.assertEqual(replay(position, row), [[move]])
                self.assertEqual(stats['wins'], 1)
            row, _ = measure(ENGINE, WIN, 'go depth 2 searchmoves g5h3', ALL, threads)
            self.assertEqual(row['bestmove'], 'g5h3')
            row, _ = measure(ENGINE, THREAT, 'go depth 1 searchmoves a6a5', ALL, threads)
            self.assertEqual(list(iterations(row))[-1][1:3], ('mate', -1))
            self.assertEqual(replay(THREAT, row)[-1], ['a6a5', 'g5f7'])

    def test_draw_has_priority_over_winning_capture(self):
        # A legal immediate win is present, but the current position has
        # already reached a claimable draw under Booot's search convention.
        for pos in ('position fen 1rk5/P7/8/8/8/8/8/K7 w - - 100 1',
                    WIN + ' b1c3 b8c6 c3b1 c6b8' * 2):
            row, stats = measure(ENGINE, pos, 'go depth 2', ALL)
            self.assertEqual(list(iterations(row))[-1][1:3], ('cp', 0))
            self.assertEqual(stats['wins'], 0)
            self.assertEqual(replay(pos, row), [[]])

    def test_quiet_defence_outside_check(self):
        go = 'go depth 1 searchmoves f3g5'
        old, before = measure(ENGINE, BEFORE, go, ('BlastWin',))
        new, after = measure(ENGINE, BEFORE, go, ('BlastWin', 'BlastQ'))
        self.assertEqual(replay(BEFORE, old), [['f3g5']])
        # Gen01 advances two squares. Keep exact PV checks for both nets.
        gen01 = hashlib.sha256(NET.read_bytes()).hexdigest() == (
            'd79ee2299cfe36e4414994c40df470a97da780eaab4e5aa31eb505e2e07af31c')
        defence = 'f7f5' if gen01 else 'f7f6'
        self.assertEqual(replay(BEFORE, new), [['f3g5', defence]])
        self.assertEqual(after['qdefences'], 1)
        self.assertGreater(after['qnodes'], before['qnodes'])
        for move in ('f7f6', 'f7f5'):
            row, _ = measure(ENGINE, THREAT, 'go depth 1 searchmoves ' + move, ALL)
            self.assertEqual(list(iterations(row))[-1][1], 'cp')

    def test_observe_then_protect_lmr_threats(self):
        off, measured = measure(ENGINE, START, 'go depth 5', ())
        for name in ALL:
            default = 'true' if name == 'BlastWin' else 'false'
            self.assertIn(f'option name {name} type check default {default}', off['log'])
        self.assertGreater(measured['lmr_threats'], 0)
        self.assertGreater(measured['lmr_candidates'], measured['lmr_threats'])
        on, protected = measure(ENGINE, START, 'go depth 5', ('BlastLMR',))
        self.assertGreater(protected['lmr_threats'], 0)
        self.assertNotEqual(list(iterations(off))[-1][3], list(iterations(on))[-1][3])
        self.assertEqual(protected['qdefences'], 0)
        self.assertEqual(protected['wins'], 0)

    def test_abort_during_extension(self):
        for threads in (1, 4):
            row, _ = measure(ENGINE, BEFORE, 'go nodes 3 searchmoves f3g5', ALL, threads)
            self.assertEqual(row['bestmove'], 'f3g5')
            self.assertEqual(replay(BEFORE, row), [])


if __name__ == '__main__':
    unittest.main()
