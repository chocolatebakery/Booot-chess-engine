"""LosingCapturesLast orders losing captures after quiet moves with a good history."""
import os
import unittest

from atomic_blast_profile import measure
from atomic_pv_probe import iterations

ENGINE = os.environ.get('BOOOT_TEST_ENGINE')
POSITION = 'position fen r1bqk2r/ppp2ppp/2n1p3/3p4/1b1P4/2N1P3/PPP2PPP/R1BQKB1R w KQkq - 0 1'


@unittest.skipUnless(ENGINE, 'set BOOOT_TEST_ENGINE')
class LosingCapturesLast(unittest.TestCase):
    def test_option_changes_the_tree_and_is_off_by_default(self):
        # measure() replays every PV with python-chess.
        nodes = {}
        for name, options in dict(off=('BlastWin',), on=('BlastWin', 'LosingCapturesLast')).items():
            row, _ = measure(ENGINE, POSITION, 'go depth 11', options)
            self.assertIn('option name LosingCapturesLast type check default false', row['log'])
            nodes[name] = list(iterations(row))[-1][3]
        self.assertNotEqual(nodes['off'], nodes['on'])


if __name__ == '__main__':
    unittest.main()
