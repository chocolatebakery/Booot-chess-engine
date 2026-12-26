"""PartialIteration keeps a proven better root move from an unfinished iteration."""
import hashlib
import os
import unittest

import chess
import chess.variant

from atomic_pv_probe import NET, iterations, run

ENGINE = os.environ.get('BOOOT_TEST_ENGINE')
FEN = 'rnb1r3/pp3k2/2p3pp/8/qPPb4/B2PP1PP/P4P2/R2Q1RK1 w - - 0 1'
GEN01 = 'd79ee2299cfe36e4414994c40df470a97da780eaab4e5aa31eb505e2e07af31c'


@unittest.skipUnless(ENGINE, 'set BOOOT_TEST_ENGINE')
@unittest.skipUnless(NET.exists() and hashlib.sha256(NET.read_bytes()).hexdigest() == GEN01, 'needs the Gen01 net')
class PartialIteration(unittest.TestCase):
    def go(self, value):
        return run(ENGINE, 'position fen ' + FEN, 'go nodes 20000', 1, options=dict(ReverseFutility='false') if value is None else dict(ReverseFutility='false', PartialIteration=value))

    def test_only_a_proven_move_replaces_the_last_iteration(self):
        off, on = self.go('false'), self.go('true')
        self.assertIn('option name PartialIteration type check default true', off['log'])
        self.assertEqual(list(iterations(off)), list(iterations(on)))
        self.assertEqual(self.go(None)['bestmove'], on['bestmove'])
        old = list(iterations(off))[-1][-1]
        self.assertEqual(off['bestmove'], old)
        self.assertNotEqual(on['bestmove'], old)
        self.assertIn(chess.Move.from_uci(on['bestmove']), chess.variant.AtomicBoard(FEN).legal_moves)
        depth = list(iterations(off))[-1][0] + 1
        self.assertIn(f"info string partial iteration {depth} prefers {on['bestmove']} to {old}", on['log'])


if __name__ == '__main__':
    unittest.main()
