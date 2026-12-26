"""Short FENs and rejected positions."""
import os
import subprocess
import unittest

import chess.variant

ENGINE = os.environ.get('BOOOT_TEST_ENGINE')
BOARD = 'r3k2r/p1p1p1pp/8/1p1pPp2/8/2N2N2/PPPP1PPP/R1B1K2R'


def run(engine, *commands):
    r = subprocess.run([engine], input='\n'.join((*commands, 'quit')) + '\n',
                       stdout=subprocess.PIPE, text=True, timeout=30, check=True)
    return r.stdout.splitlines()


@unittest.skipUnless(ENGINE, 'set BOOOT_TEST_ENGINE')
class UciInput(unittest.TestCase):
    def test_optional_counters(self):
        for state, move in (('w KQkq d6', 'e5d6'), ('w KQkq d6', 'e1g1'), ('b KQkq -', 'e8c8'), ('w - -', '')):
            for counters in ('', ' 7', ' 0 1', ' 0 0'):
                with self.subTest(state=state, counters=counters, move=move):
                    board = chess.variant.AtomicBoard(BOARD + ' ' + state + ' 0 1')
                    if move:
                        board.push_uci(move)
                    log = run(ENGINE, 'position fen ' + BOARD + ' ' + state + counters +
                              (' moves ' + move if move else ''), 'perft 1')
                    self.assertEqual(log[-1], 'Perft 1 - %d nodes' % board.legal_moves.count(), log)

    def test_halfmove_counter_is_kept(self):
        for fields, claimable in (('', False), (' 99', False), (' 100', True), (' 100 0', True)):
            log = run(ENGINE, 'position fen 4k3/3p4/8/8/8/1p6/1r6/N2Q3K w - -' + fields, 'eval')
            self.assertEqual(any('terminal' in x for x in log), claimable, log)

    def test_rejected_positions_are_not_played(self):
        good = 'position startpos'
        for bad in ('position', 'position fen', 'position fen ' + BOARD, 'position fen ' + BOARD + ' w KQkq',
                    'position fen ' + BOARD + ' w KQkq - 0 1 2', 'position fen ' + BOARD + ' w KQkq - x 1',
                    'position fen ' + BOARD + ' w KQkq - -1 1', 'position startpos moves e2e5'):
            with self.subTest(bad=bad):
                log = run(ENGINE, good, bad, 'go depth 1')
                self.assertEqual([x for x in log if x.startswith('bestmove')], ['bestmove 0000'], log)
                self.assertFalse(any(x.startswith('info depth') for x in log), log)
        for recover in ('ucinewgame', good):
            log = run(ENGINE, 'position fen bad', recover, 'go depth 1')
            self.assertRegex(log[-1], '^bestmove [a-h]')


if __name__ == '__main__':
    unittest.main()
