"""Regression for the game 33 adjudication in batch 5 of the v17 match."""
import unittest

from blast_sprt import FAIRY, audit_forced_losses


@unittest.skipUnless(FAIRY.is_file(), 'Requires the local Fairy executable')
class BlastAdjudication(unittest.TestCase):
    def setUp(self):
        self.log = 'Finished game 33 (WinOn vs WinOff): 0-1 {White makes an illegal move: d3h7}'
        self.game = dict(white='WinOn', black='WinOff', result='0-1', terminal=False,
                         fen='r1b1k1nr/pppp1ppp/2n1p3/2b1P3/5q2/3B1N2/PPPP1PPP/RNBQ1K1R w kq - 3 6')

    def audit(self):
        return audit_forced_losses(self.log, {17: [self.game]}, FAIRY)

    def test_confirmed_explosion(self):
        (loss,), zeros = self.audit()
        self.assertEqual(zeros, [])
        self.assertEqual(len(loss['winning_replies']), 31)
        self.assertEqual(loss['winning_replies']['d3h7'], 'c5f2')

    def test_reject_actual_illegal_move(self):
        self.log = self.log.replace('d3h7', 'd3h8')
        with self.assertRaises(ValueError):
            self.audit()

    def test_reject_disputed_result(self):
        self.game['result'] = '1-0'
        with self.assertRaises(ValueError):
            self.audit()

    def test_reject_unproven_loss(self):
        self.game['fen'] = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1'
        self.log = self.log.replace('d3h7', 'e2e4')
        with self.assertRaisesRegex(ValueError, 'No forced loss'):
            self.audit()


if __name__ == '__main__':
    unittest.main()
