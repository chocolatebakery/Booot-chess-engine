"""TreeRepetition scores the first repetition inside the search as a draw."""
import os
import unittest

from atomic_blast_profile import measure
from atomic_pv_probe import iterations

ENGINE = os.environ.get('BOOOT_TEST_ENGINE')
OFF, ON = ('BlastWin',), ('BlastWin', 'TreeRepetition')
CYCLE = ' g1f3 g8f6 f3g1 f6g8'


@unittest.skipUnless(ENGINE, 'set BOOOT_TEST_ENGINE')
class TreeRepetition(unittest.TestCase):
    def score(self, position, go, options):
        row, _ = measure(ENGINE, position, go, options)  # replays every PV
        self.assertIn('option name TreeRepetition type check default false', row['log'])
        return list(iterations(row))[-1]

    def test_game_history_still_needs_three(self):
        # f6g8 completes the second occurrence of a game position: no draw.
        # After two cycles it completes the third: draw in both modes.
        for cycles, draw in ((1, False), (2, True)):
            position = 'position startpos moves' + (CYCLE * cycles).rsplit(' ', 1)[0]
            for options in (OFF, ON):
                with self.subTest(cycles=cycles, options=options):
                    _, kind, value, *_ = self.score(position, 'go depth 1 searchmoves f6g8', options)
                    self.assertEqual((kind, value) == ('cp', 0), draw)

    def test_tree_changes(self):
        position = 'position fen 3r2k1/5ppp/p7/1p6/8/1P4B1/P4PPP/2R3K1 w - - 0 1'
        self.assertNotEqual(self.score(position, 'go depth 11', OFF)[3], self.score(position, 'go depth 11', ON)[3])


if __name__ == '__main__':
    unittest.main()
