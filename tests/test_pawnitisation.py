"""Illion, Ars Atomica, October 2017. Diagram sources in PAWNITISATION.md."""
import hashlib
import unittest

import chess.variant

from atomic_pv_probe import NET
from test_persistent_tt import ENGINE, Session

BASIC = '4k3/8/B7/8/3p1p2/3P4/6P1/K7 w - - 0 1'
SPLIT = '4k3/p1p3p1/7p/8/8/8/PP3P1P/4KB2 w - - 0 1'
BREAK = '4k3/2p5/7p/p5p1/8/8/PP3P1P/4KB2 w - - 0 1'
TRAP = '2k5/1p1p4/3P4/1P6/8/8/8/2B1K3 w - - 0 1'
FIX = '8/3p3k/4pBp1/1p3p1p/pP1P4/4P3/P4PPP/6K1 b - - 0 24'
EP = '4k3/8/B7/8/3p1pP1/3P4/8/K7 b - g3 0 1'


@unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
class Pawnitisation(unittest.TestCase):
    def setUp(self):
        self.s = Session(ENGINE)
        self.addCleanup(self.s.close)
        self.assertIn('option name Pawnitisation type check default false', self.s.setup())
        self.toggle(True)

    def toggle(self, enabled):
        self.s.send('setoption name Pawnitisation value ' + str(enabled).lower())

    def check_position(self, fen, expected):
        original = chess.variant.AtomicBoard(fen)
        for b in (original, original.mirror()):
            with self.subTest(fen=b.fen()):
                self.s.send('position fen ' + b.fen(en_passant='fen'))
                self.s.send('eval')
                self.s.send('isready')
                lines = self.s.until('readyok')
                self.assertEqual(lines[-2].split()[3], expected)
                raw = int(lines[0].split()[-1])
                adjusted = int(lines[-2].split()[-1])
                strong = bool(b.bishops & b.occupied_co[chess.WHITE])
                if expected == 'stable' and (raw > 0) == (strong == b.turn):
                    raw = int(raw / 64)
                if expected == 'isolated':
                    raw = 0
                self.assertEqual(adjusted, raw)

    def test_defence(self):
        for fen in (BASIC, SPLIT, BASIC.replace(' w ', ' b '),
                    '4k3/p5p1/1p5p/8/8/PP3PP1/8/4KB2 w - - 0 1',
                    '8/p4B1k/1p1p4/4p3/3PP3/8/PP5K/8 w - - 0 32',
                    '8/7k/4pBp1/1p1p1p1p/pP1P4/4P3/P4PPP/6K1 w - d6 0 25'):
            self.check_position(fen, 'stable')

    def test_breakthroughs(self):
        for fen in (BREAK, '4k3/B7/p1p5/7p/6p1/P1P3P1/1P6/2K5 w - - 0 1',
                    '1k6/7p/2p3pB/3p1p2/3P4/5P1P/1P4P1/6K1 w - - 0 3',
                    '4k3/8/B7/8/3p1p2/3P4/P7/K7 w - - 0 1'):
            self.check_position(fen, 'unstable')

    def test_zugzwang(self):
        for fen in (TRAP, '1k6/p3K3/8/1P6/8/8/8/5B2 w - - 0 1',
                    '3k4/2p1p3/8/1P3P2/3K4/3B4/8/8 w - - 0 1',
                    '6kK/4p1p1/6P1/7B/3P4/8/8/8 w - - 0 1'):
            self.check_position(fen, 'cramped')

    def test_exclusions(self):
        self.check_position(EP, 'tactical')
        self.check_position('4k3/8/8/8/3p1p2/3P4/6P1/K1B5 w - - 0 1', 'target')
        self.check_position(BASIC.replace('6P1', '8'), 'other')
        self.check_position(BASIC.replace('K7', 'KN6'), 'other')
        self.check_position(BASIC.replace('K7', 'KB6'), 'other')

    def test_pawn_only_after_blast(self):
        self.check_position('8/8/k7/8/3p4/3P4/8/2K5 w - - 0 6', 'isolated')
        self.check_position('8/p7/3k3p/8/8/8/P6P/4K3 w - - 0 6', 'isolated')
        self.check_position('8/p7/3k3p/8/8/8/P5P1/4K3 w - - 0 6', 'other')
        self.check_position('8/pp6/3k4/8/8/8/PP6/4K3 w - - 0 6', 'other')
        self.check_position('8/8/k7/8/3P4/3p4/8/2K5 w - - 0 6', 'other')

    def test_independent_option_and_reuse(self):
        self.s.send('setoption name AtomicEndgames value bitbase')
        self.toggle(False)
        a = self.s.search('position fen ' + BASIC)
        self.toggle(True)
        b = self.s.search('position fen ' + BASIC)
        self.assertNotEqual(b['bestmove'], '0000')
        self.toggle(False)
        self.assertEqual(a['trace'], self.s.search('position fen ' + BASIC)['trace'])
        self.s.send('setoption name Threads value 2')
        self.toggle(True)
        self.assertNotEqual(self.s.search('position fen ' + BASIC)['bestmove'], '0000')

    def test_gen01_search(self):
        if not hashlib.sha256(NET.read_bytes()).hexdigest().startswith('d79ee229'):
            self.skipTest('Gen01 v00 only')
        for fen, choices in [(FIX, ('d7d5',)), (EP, ('f4g3',)),
                             (BREAK, ('b2b4', 'h2h4')), (TRAP, ('c1g5',))]:
            with self.subTest(fen=fen):
                self.s.send('ucinewgame')
                r = self.s.search('position fen ' + fen, 'go depth 6')
                self.assertIn(r['bestmove'], choices)


if __name__ == '__main__':
    unittest.main()
