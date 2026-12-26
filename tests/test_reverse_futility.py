"""Verify Statix diagnostics, mates, TT invalidation and search limits."""
import hashlib
import unittest

import chess.variant

from atomic_mate_probe import mates, rfp_counters
from atomic_pv_probe import NET, START
from atomic_search_cost import positions
from test_persistent_tt import ENGINE, Session


@unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
class ReverseFutility(unittest.TestCase):
    def setUp(self):
        self.s = Session(ENGINE)
        self.addCleanup(self.s.close)
        options = self.s.setup()
        self.assertIn('option name ReverseFutility type check default true', options)

    def enable(self, enabled):
        self.s.send('setoption name ReverseFutility value ' + str(enabled).lower())

    def test_shadow_and_cutoffs(self):
        # Exercise verified misses at both depths with each reference network.
        gen01 = hashlib.sha256(NET.read_bytes()).hexdigest().startswith('d79ee229')
        pos = dict(positions())['game_22' if gen01 else 'opening_70']
        for enabled in (False, True):
            self.enable(enabled)
            self.s.send('setoption name SearchDiagnostics value false')
            # Compare identical starting states even with PersistentTT enabled.
            self.s.send('ucinewgame')
            plain = self.s.search(pos, 'go depth 6')
            self.assertFalse(any('info string rfp' in line for line in plain['log']))
            self.s.send('setoption name SearchDiagnostics value true')
            self.s.send('ucinewgame')
            row = self.s.search(pos, 'go depth 6')
            for key in ('trace', 'pv', 'bestmove'):
                self.assertEqual(row[key], plain[key])
            samples = {}
            for line in row['log']:
                if not line.startswith('info string rfp_sample '):
                    continue
                head, path = line.split(' path ')
                parts = head.split()[3:]
                fields = dict(zip(parts[::2], parts[1::2], strict=True))
                if pos.startswith('position startpos moves '):
                    board = chess.variant.AtomicBoard()
                    for move in pos.split()[3:]:
                        board.push_uci(move)
                else:
                    board = chess.variant.AtomicBoard(pos.split(' fen ')[1])
                for move in path.split():
                    board.push_uci(move)
                self.assertFalse(board.is_check())
                self.assertFalse(any(board.is_capture(m) or m.promotion for m in board.legal_moves))
                board.push_uci(fields['best'])
                self.assertLess(int(fields['score']), int(fields['beta']))
                samples[int(fields['depth'])] = fields
            self.assertEqual(set(samples), set() if enabled else {1, 2})
            for data in rfp_counters(row).values():
                self.assertEqual(data['enabled'], int(enabled))
                self.assertGreater(data['candidates'], 0)
                self.assertEqual(data['verified'], 0 if enabled else data['candidates'])
                self.assertEqual(data['misses'] > 0, not enabled)
                self.assertEqual(data['lost_mates'], 0)

    def test_forced_mates(self):
        self.enable(True)
        cuts = 0
        for name, pos in mates():
            with self.subTest(name=name):
                row = self.s.search(pos, 'go depth 5')
                cuts += sum(s['candidates'] for s in rfp_counters(row).values())
                plies = int(name.split('_')[1])
                expected = (plies + 1) // 2 if plies % 2 else -(plies // 2)
                self.assertEqual(row['trace'][-1][1:3], ('mate', expected))
                self.assertEqual(len(row['pv'][-1]), plies)
                board = chess.variant.AtomicBoard(pos.split(' fen ')[1])
                winner = board.turn if expected > 0 else not board.turn
                for move in row['pv'][-1]:
                    board.push_uci(move)
                self.assertEqual(board.outcome().winner, winner)
        self.assertGreater(cuts, 0)

    def test_combined_modes_and_limits(self):
        for option in ('PersistentTT', 'GroupedTT', 'ReversibleTT', 'MateDistancePruning',
                       'BoootImproving'):
            self.s.send(f'setoption name {option} value true')
        self.s.send('setoption name DeeperTT value all')
        for threads in (1, 4):
            self.s.send(f'setoption name Threads value {threads}')
            for enabled in (False, True, False):
                self.enable(enabled)
                for age in (1, 2):
                    row = self.s.search(START, 'go depth 5')
                    self.assertEqual(row['tt']['age'], age)
                    for data in rfp_counters(row).values():
                        self.assertEqual(data['enabled'], int(enabled))
                        self.assertEqual(data['verified'], 0 if enabled else data['candidates'])
                    if age == 1:
                        self.assertGreater(rfp_counters(row)[1]['candidates'], 0)
            self.enable(True)
            row = self.s.search(START, 'go nodes 5000')
            self.assertTrue(any('reason nodes' in x and 'nodes 5000 ' in x for x in row['log']))
            row = self.s.search(START, 'go infinite', interrupt='stop')
            self.assertTrue(any('reason stop' in x for x in row['log']))


if __name__ == '__main__':
    unittest.main()
