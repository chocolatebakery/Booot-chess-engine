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
        self.assertIn('option name BoootTime type check default true', self.s.setup())

    def test_booot_controls_by_default(self):
        def verify(position, clock, normal, maximum):
            row = self.s.search(position, 'go depth 2 ' + clock)
            self.assertEqual(timing(row)[:2], (normal, 'depth'))
            self.assertIn(f'info string clock normal {normal} maximum {maximum} overhead 20',
                          row['log'])

        clocks = 'wtime 12000 btime 6000 winc 100 binc 40'
        black = START + ' moves e2e4'
        verify(START, clocks, 850, 3000)
        verify(black, clocks, 420, 1500)
        verify(START, clocks + ' movestogo 40', 450, 3000)
        verify(START, clocks + ' movestogo 20', 600, 3000)
        verify(black, clocks + ' movestogo 20', 450, 1500)
        verify(START, clocks + ' movestogo 1', 6000, 6000)
        self.s.send('ucinewgame')
        verify(START, clocks + ' movestogo 20', 900, 3000)
        self.s.send('setoption name BoootTime value false')
        row = self.s.search(START, 'go depth 2 ' + clocks + ' movestogo 20')
        self.assertEqual(timing(row)[:2], (450, 'depth'))
        self.assertFalse(any('info string clock ' in x for x in row['log']))

    def test_booot_iterations(self):
        self.s.send('setoption name BoootTime value true')
        for threads in (1, 4):
            self.s.send(f'setoption name Threads value {threads}')
            row = self.s.search(START, 'go wtime 5100 winc 100')
            self.assertEqual(timing(row)[:2], (390, 'time'))
            moves = {depth: move for depth, _, _, _, move in row['trace']}
            decisions = [x.split() for x in row['log'] if x.startswith('info string clock iteration ')]
            self.assertTrue(decisions)
            for parts in decisions:
                depth, changed, elapsed, budget = map(int, parts[4::2])
                self.assertEqual(changed, moves[depth] != moves.get(depth - 1))
                if budget:
                    self.assertLess(elapsed, 1275)
                    self.assertEqual(budget, 1275 if changed else 390)
                    if not changed:
                        self.assertLessEqual(elapsed, 273)
                else:
                    self.assertEqual(depth, max(moves))
            self.assertEqual(row['bestmove'], moves[max(moves)])

    def test_booot_other_limits(self):
        self.s.send('setoption name BoootTime value true')
        for threads in (1, 4):
            self.s.send(f'setoption name Threads value {threads}')
            for go, interrupt, expected in (
                    ('go movetime 50 wtime 30000 movestogo 1', None, (50, 'time')),
                    ('go nodes 5000', None, (0, 'nodes')),
                    ('go depth 3', None, (0, 'depth')),
                    ('go infinite wtime 1 movetime 1', 'stop', (0, 'stop'))):
                row = self.s.search(START, go, interrupt=interrupt)
                self.assertEqual(timing(row)[:2], expected)
                self.assertFalse(any('info string clock ' in x for x in row['log']))
            row = self.s.search(START, 'go wtime 30000 winc 200 nodes 5000')
            self.assertEqual(timing(row)[1::2], ('nodes', 5000))
            row = self.s.search(START, 'go wtime 30000 winc 200', interrupt='stop')
            self.assertEqual(timing(row)[1], 'stop')
            row = self.s.search(START, 'go wtime 0 winc 1000')
            self.assertEqual(timing(row)[:2], (1, 'time'))
            self.assertIn(chess.Move.from_uci(row['bestmove']), chess.variant.AtomicBoard().legal_moves)

    def test_fixed_deadlines(self):
        self.s.send('setoption name BoootTime value false')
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
