"""A claimable draw at the root must not replace the search."""
import os
import subprocess
import unittest

import chess.variant

ENGINE = os.environ.get('BOOOT_TEST_ENGINE')
MATE = '4k3/3p4/8/8/8/1p6/1r6/N2Q3K w - - {} 80'
CYCLE = 'h1g1 b2c2 g1h1 c2b2 '


@unittest.skipUnless(ENGINE, 'set BOOOT_TEST_ENGINE')
class RootClaim(unittest.TestCase):
    def go(self, position, *options, go='go depth 4'):
        # quit stops a running search, so read the reply first.
        with subprocess.Popen([ENGINE], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as p:
            for line in (*options, position, go):
                print(line, file=p.stdin, flush=True)
            log = []
            while not log or not log[-1].startswith('bestmove'):
                line = p.stdout.readline()
                self.assertTrue(line, log)
                log.append(line.strip())
            print('quit', file=p.stdin, flush=True)
        return [x for x in log if x.startswith('info depth')][-1], log[-1].split()[1]

    def board(self, rule50, cycles):
        board = chess.variant.AtomicBoard(MATE.format(rule50))
        for move in (CYCLE * cycles).split():
            board.push_uci(move)
        return board

    def test_mate_in_one_with_a_claim_available(self):
        for options in ([], ['setoption name Threads value 2'],
                        ['setoption name Threads value 2', 'setoption name BoootSMP value true'],
                        ['setoption name SearchMode value reference']):
            for rule50, cycles in ((0, 2), (0, 3), (100, 0), (140, 0)):
                with self.subTest(options=options, rule50=rule50, cycles=cycles):
                    board = self.board(rule50, cycles)
                    self.assertTrue(board.can_claim_draw())
                    self.assertFalse(board.is_game_over())
                    moves = ' moves ' + CYCLE * cycles if cycles else ''
                    info, best = self.go('position fen ' + MATE.format(rule50) + moves, *options)
                    self.assertEqual(best, 'd1d7')
                    self.assertIn('score mate 1', info)

    def test_forced_endings_still_stop(self):
        # Fivefold repetition and 75 moves end the game without any claim.
        for rule50, cycles in ((0, 4), (150, 0)):
            with self.subTest(rule50=rule50, cycles=cycles):
                board = self.board(rule50, cycles)
                self.assertTrue(board.is_game_over())
                moves = ' moves ' + CYCLE * cycles if cycles else ''
                info, best = self.go('position fen ' + MATE.format(rule50) + moves)
                self.assertIn('score cp 0 nodes 0', info)
                self.assertIn(chess.Move.from_uci(best), board.legal_moves)

    def test_quiet_children_remain_draws(self):
        # A queen up, but every quiet move leaves the 50-move draw available.
        fen = '7k/8/8/8/8/8/3Q4/K7 w - - 100 90'
        self.assertIn('score cp 0', self.go('position fen ' + fen)[0])


if __name__ == '__main__':
    unittest.main()
