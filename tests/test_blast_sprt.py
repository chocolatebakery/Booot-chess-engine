"""UCI isolation, score reconciliation and Fairy adjudication for paired v17 tests."""
import unittest

import chess.variant

from blast_sprt import FAIRY, audit_forced_losses, check_results, common, validate_log


class ReversibleTTMatch(unittest.TestCase):
    def setUp(self):
        fixed = dict(Threads=1, Hash=16, BlastWin='false', GroupedTT='false',
                     BlastLMR='false', BlastQ='false', LMR='true', BoootLMR='true',
                     QuietHistory='true', KillerMoves='false', UCI_Variant='atomic',
                     SearchMode='atomic', EvalFile='v17.nnue')
        lines = []
        for name, value in [('TTOn(0)', 'true'), ('TTOff(1)', 'false')]:
            for key, setting in dict(fixed, ReversibleTT=value).items():
                lines.append(f'>{name}: setoption name {key} value {setting}')
            lines.extend([f'<{name}: info string NNUE loaded v17.nnue', f'>{name}: go wtime 5000'])
        self.log = '\n'.join(lines + ['Finished game 2 (TTOff vs TTOn): 0-1 {Black mates}',
                                      'Finished game 1 (TTOn vs TTOff): 1-0 {White mates}',
                                      'Finished match'])

    def test_isolation(self):
        validate_log(self.log, 'v17.nnue', 1, 'ReversibleTT')
        for bad in ['BlastWin value false', 'GroupedTT value false', 'ReversibleTT value false',
                    'ReversibleTT value true', 'NNUE loaded v17.nnue']:
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                validate_log(self.log.replace(bad, bad + 'X', 1), 'v17.nnue', 1, 'ReversibleTT')
        with self.assertRaises(ValueError):
            validate_log(self.log, 'v17.nnue', 1, 'BlastWin')

    def test_compare_results_by_round_and_colour(self):
        pairs = {1: [dict(white='TTOn', black='TTOff', result='1-0'),
                     dict(white='TTOff', black='TTOn', result='0-1')]}
        check_results(self.log, pairs)
        pairs[1][1]['result'] = '1/2-1/2'
        with self.assertRaises(ValueError):
            check_results(self.log, pairs)

    def test_booot_tt_move_isolation(self):
        fixed = dict(common('BoootTTMove'), EvalFile='v17.nnue', UCI_Variant='atomic')
        self.assertEqual(fixed['BoootTime'], 'true')
        self.assertEqual(fixed['BoootIIR'], 'off')
        lines = []
        for name, mode in [('MoveOn(0)', 'true'), ('MoveOff(1)', 'false')]:
            for key, setting in dict(fixed, BoootTTMove=mode).items():
                lines.append(f'>{name}: setoption name {key} value {setting}')
            lines.extend([f'<{name}: info string NNUE loaded v17.nnue', f'>{name}: go wtime 5100'])
        log = '\n'.join(lines + ['Finished game 1 ', 'Finished game 2 ', 'Finished match'])
        validate_log(log, 'v17.nnue', 1, 'BoootTTMove')
        for bad in ['BoootTTMove value true', 'BoootTTMove value false', 'BoootTime value true',
                    'BoootIIR value off', 'PersistentTT value false', 'GroupedTT value false']:
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                validate_log(log.replace(bad, bad + 'X', 1), 'v17.nnue', 1, 'BoootTTMove')

    def test_singular_isolation(self):
        fixed = dict(common('BoootSingular'), EvalFile='v17.nnue', UCI_Variant='atomic')
        self.assertEqual((fixed['BoootTime'], fixed['BoootIIR'], fixed['BoootTTMove']),
                         ('true', 'off', 'false'))
        lines = []
        for name, mode in [('SingularOn(0)', 'on'), ('SingularOff(1)', 'off')]:
            for key, setting in dict(fixed, BoootSingular=mode).items():
                lines.append(f'>{name}: setoption name {key} value {setting}')
            lines.extend([f'<{name}: info string NNUE loaded v17.nnue', f'>{name}: go wtime 5100'])
        log = '\n'.join(lines + ['Finished game 1 ', 'Finished game 2 ', 'Finished match'])
        validate_log(log, 'v17.nnue', 1, 'BoootSingular')
        for bad in ['BoootSingular value on', 'BoootSingular value off', 'BoootTTMove value false',
                    'BoootIIR value off', 'BoootTime value true']:
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                validate_log(log.replace(bad, bad.rsplit(' ', 1)[0] + ' audit', 1),
                             'v17.nnue', 1, 'BoootSingular')

    def test_clock_isolation(self):
        fixed = dict(common('BoootTime'), EvalFile='v17.nnue', UCI_Variant='atomic')
        lines = []
        for name, mode in [('TimeOn(0)', 'true'), ('TimeOff(1)', 'false')]:
            for key, setting in dict(fixed, BoootTime=mode).items():
                lines.append(f'>{name}: setoption name {key} value {setting}')
            lines.extend([f'<{name}: info string NNUE loaded v17.nnue', f'>{name}: go wtime 5100'])
        log = '\n'.join(lines + ['Finished game 1 ', 'Finished game 2 ', 'Finished match'])
        validate_log(log, 'v17.nnue', 1, 'BoootTime')
        for bad in ['BoootTime value true', 'BoootTime value false', 'Aspiration value true',
                    'NullMovePruning value off', 'DeltaPruning value off']:
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                validate_log(log.replace(bad, bad + 'X', 1), 'v17.nnue', 1, 'BoootTime')
        with self.assertRaises(ValueError):
            validate_log(log + '\nWhite loses on time', 'v17.nnue', 1, 'BoootTime')

    def test_null_move_excludes_audit_and_other_pruning(self):
        fixed = dict(common('NullMovePruning'), EvalFile='v17.nnue', UCI_Variant='atomic')
        lines = []
        for name, mode in [('NmpOn(0)', 'on'), ('NmpOff(1)', 'off')]:
            for key, setting in dict(fixed, NullMovePruning=mode).items():
                lines.append(f'>{name}: setoption name {key} value {setting}')
            lines.extend([f'<{name}: info string NNUE loaded v17.nnue', f'>{name}: go wtime 5000'])
        log = '\n'.join(lines + ['Finished game 1 ', 'Finished game 2 ', 'Finished match'])
        validate_log(log, 'v17.nnue', 1, 'NullMovePruning')
        for bad, value in [('NullMovePruning value off', 'audit'), ('NullMovePruning value on', 'off'),
                           ('ReverseFutility value false', 'true'), ('SearchDiagnostics value false', 'true')]:
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                validate_log(log.replace(bad, bad.rsplit(' ', 1)[0] + ' ' + value),
                             'v17.nnue', 1, 'NullMovePruning')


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

    def test_replay_tt2_defences(self):
        self.log = 'Finished game 16 (TTOff vs TTOn): 1-0 {Black makes an illegal move: f6f5}'
        self.game.update(white='TTOff', black='TTOn', result='1-0',
                         fen='r5kr/p2Rn1pp/5p2/1pp5/8/3BBP2/P5PP/2K4R b - - 3 17')
        (loss,), zeros = audit_forced_losses(self.log, {8: [self.game]}, FAIRY)
        self.assertEqual(zeros, [])
        self.assertEqual(loss['winning_replies']['f6f5'], 'e3f4')
        board = chess.variant.AtomicBoard(self.game['fen'])

        def verify(branch):
            if not branch:
                self.assertTrue(board.is_variant_loss())
                self.assertEqual(board.turn, chess.BLACK)
                return board.ply()
            self.assertFalse(board.is_game_over(claim_draw=True))
            if board.turn == chess.BLACK:
                self.assertEqual(set(branch), {m.uci() for m in board.legal_moves})
            else:
                self.assertEqual(len(branch), 1)
            longest = 0
            for uci, child in branch.items():
                board.push_uci(uci)
                longest = max(longest, verify(child))
                board.pop()
            return longest

        self.assertEqual(verify(loss['proof']) - board.ply(), 8)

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
