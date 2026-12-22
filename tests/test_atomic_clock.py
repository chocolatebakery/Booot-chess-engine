"""Verify UCI time budgets and stop reasons independently of machine speed."""
import unittest

import chess.variant

from atomic_pv_probe import START
from test_atomic_pv import ENGINE
from test_persistent_tt import Session


def timing(row):
    budget, = [line for line in row['log'] if line.startswith('info string search budget ')]
    end, = [line for line in row['log'] if line.startswith('info string search end ')]
    fields = end.split()[4:]
    result = dict(zip(fields[::2], fields[1::2], strict=True))
    return int(budget.split()[5]), result['reason'], int(result['time']), int(result['nodes'])


@unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
class AtomicClock(unittest.TestCase):
    def setUp(self):
        self.s = Session(ENGINE)
        self.addCleanup(self.s.close)
        self.s.setup()

    def test_deadlines(self):
        for threads in (1, 4):
            self.s.send(f'setoption name Threads value {threads}')
            for position, go, expected in (
                    (START, 'go movetime 0', 1),
                    (START, 'go movetime 50 wtime 30000', 50),
                    (START, 'go wtime 900 btime 1200 winc 40 binc 60', 50),
                    (START + ' moves e2e4', 'go wtime 900 btime 1200 winc 40 binc 60', 70)):
                with self.subTest(threads=threads, go=go, position=position):
                    row = self.s.search(position, go)
                    budget, reason, elapsed, _ = timing(row)
                    self.assertEqual((budget, reason), (expected, 'time'))
                    self.assertGreaterEqual(elapsed, budget)
                    board = chess.variant.AtomicBoard()
                    if position != START:
                        board.push_uci('e2e4')
                    self.assertIn(chess.Move.from_uci(row['bestmove']), board.legal_moves)
                    times = [int(x.split(' time ')[1].split()[0]) for x in row['log']
                             if x.startswith('info depth ')]
                    self.assertEqual(times, sorted(times))
                    self.assertTrue(all(t <= elapsed for t in times))

    def test_other_limits(self):
        for threads in (1, 4):
            self.s.send(f'setoption name Threads value {threads}')
            row = self.s.search(go='go nodes 5000 movetime 10000')
            budget, reason, _, nodes = timing(row)
            self.assertEqual((budget, reason, nodes), (10000, 'nodes', 5000))
            row = self.s.search(go='go depth 3 movetime 9223372036854775807')
            self.assertEqual(timing(row)[:2], (2147483647, 'depth'))
            row = self.s.search(go='go infinite movetime 1 wtime 1', interrupt='stop')
            self.assertEqual(timing(row)[:2], (0, 'stop'))


if __name__ == '__main__':
    unittest.main()
