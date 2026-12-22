"""Audit null probes with the v17 network and replay real moves only."""
import unittest

import chess.variant

from atomic_mate_probe import mates, nmp_counters
from atomic_pv_probe import START
from atomic_search_cost import positions
from test_persistent_tt import ENGINE, Session


@unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
class NullMove(unittest.TestCase):
    def setUp(self):
        self.s = Session(ENGINE)
        self.addCleanup(self.s.close)
        options = self.s.setup()
        self.assertIn('option name NullMovePruning type combo default off var off var audit var on',
                      options)

    def mode(self, mode):
        self.s.send('setoption name NullMovePruning value ' + mode)

    def test_audit_leaves_real_tree_unchanged(self):
        proposals = samples = 0
        for name, pos in positions():
            with self.subTest(name=name):
                self.mode('off')
                ref = self.s.search(pos, 'go depth 6')
                self.assertFalse(any('info string nmp ' in line for line in ref['log']))
                self.mode('audit')
                audit = self.s.search(pos, 'go depth 6')
                stat = nmp_counters(audit)
                self.assertEqual(stat['mode'], 1)
                self.assertEqual(stat['verified'], stat['cutoffs'])
                self.assertEqual(stat['lost_mates'], 0)
                proposals += stat['verified']
                self.assertEqual(audit['pv'], ref['pv'])
                self.assertEqual(audit['bestmove'], ref['bestmove'])
                self.assertEqual([x[:3] for x in audit['trace']], [x[:3] for x in ref['trace']])
                self.assertEqual(audit['trace'][-1][3], ref['trace'][-1][3] + stat['probe_nodes'])
                lines = [x for x in audit['log'] if x.startswith('info string nmp_sample ')]
                self.assertEqual(len(lines), int(stat['misses'] > 0))
                for line in lines:
                    samples += 1
                    head, path = line.split(' path ')
                    parts = head.split()[3:]
                    fields = dict(zip(parts[::2], parts[1::2], strict=True))
                    self.assertLess(int(fields['score']), int(fields['beta']))
                    self.assertGreaterEqual(int(fields['null_score']), int(fields['beta']))
                    root, _, moves = pos.partition(' moves ')
                    board = (chess.variant.AtomicBoard() if root == START else
                             chess.variant.AtomicBoard(root.split(' fen ')[1]))
                    for move in (moves + ' ' + path).split():
                        self.assertNotEqual(move, '0000')
                        board.push_uci(move)
                    self.assertFalse(board.is_check())
                    self.assertFalse(board.has_legal_en_passant())
                    self.assertGreaterEqual(board.legal_moves.count(), 2)
                    self.assertIn(chess.Move.from_uci(fields['best']), board.legal_moves)
        self.assertGreater(proposals, 0)
        self.assertGreater(samples, 0)

    def test_mates(self):
        cuts = 0
        for name, pos in mates():
            with self.subTest(name=name):
                self.mode('audit')
                audit = self.s.search(pos, 'go depth 5')
                self.assertEqual(nmp_counters(audit)['misses'], 0)
                self.mode('on')
                row = self.s.search(pos, 'go depth 5')
                cuts += nmp_counters(row)['cutoffs']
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

    def test_parallel_limits_and_tables(self):
        for option in ('PersistentTT', 'GroupedTT', 'ReversibleTT', 'MateDistancePruning',
                       'BoootImproving', 'ReverseFutility', 'BlastWin', 'BlastLMR', 'BlastQ'):
            self.s.send(f'setoption name {option} value true')
        self.s.send('setoption name DeeperTT value all')
        for threads in (1, 4):
            self.s.send(f'setoption name Threads value {threads}')
            for mode in ('audit', 'on'):
                self.mode(mode)
                for age in (1, 2):
                    row = self.s.search(START, 'go depth 5')
                    self.assertEqual(row['tt']['age'], age)
                    stat = nmp_counters(row)
                    self.assertEqual(stat['mode'], 1 if mode == 'audit' else 2)
                    self.assertEqual(stat['verified'], stat['cutoffs'] if mode == 'audit' else 0)
                    if age == 1:
                        self.assertGreater(stat['attempts'], 0)
                row = self.s.search(START, 'go nodes 5000')
                self.assertTrue(any('reason nodes' in x and 'nodes 5000 ' in x for x in row['log']))
                row = self.s.search(START, 'go infinite', interrupt='stop')
                self.assertTrue(any('reason stop' in x for x in row['log']))
            self.mode('off')
            self.assertEqual(self.s.search()['tt']['age'], 1)


if __name__ == '__main__':
    unittest.main()
