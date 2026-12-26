"""Set BOOOT_TEST_ENGINE, BOOOT_TEST_NET (v17) and optionally BOOOT_PV_BASELINE."""
import os
import unittest

import chess.variant

from atomic_pv_probe import GAME, START, iterations, run

ENGINE = os.environ.get('BOOOT_TEST_ENGINE')
BASELINE = os.environ.get('BOOOT_PV_BASELINE')
# Set explicitly when the two TT formats have different bytes per entry.
# Tree equivalence needs matching slot counts, including the collision mask.
BASELINE_HASH = int(os.environ.get('BOOOT_PV_BASELINE_HASH', '16'))


def replay(position, row):
    root, _, moves = position.partition(' moves ')
    board = (chess.variant.AtomicBoard() if root == START else
             chess.variant.AtomicBoard(root.split(' fen ')[1]))
    for move in moves.split():
        board.push_uci(move)
    lines = []
    for line in row['log']:
        if not line.startswith('info depth '):
            continue
        fields = line.split()
        sel = int(fields[fields.index('seldepth') + 1])
        ms = int(fields[fields.index('time') + 1])
        nodes = int(fields[fields.index('nodes') + 1])
        nps = int(fields[fields.index('nps') + 1])
        if nps != (nodes * 1000 // ms if ms else 0):
            raise AssertionError(line)
        pv = line.partition(' pv ')[2].split()
        if not len(pv) <= sel <= 64 or (not pv and not board.is_game_over(claim_draw=True)):
            raise AssertionError(line)
        test = board.copy()
        for move in pv:
            if test.is_variant_end() or chess.Move.from_uci(move) not in test.legal_moves:
                raise AssertionError((test.fen(), move, line))
            test.push_uci(move)
        lines.append(pv)
    if lines and lines[-1] and lines[-1][0] != row['bestmove']:
        # A proven root improvement can supersede the last complete PV.
        # Require the explicit notice for this depth and both exact moves.
        notice = (f"info string partial iteration {int(fields[2]) + 1} "
                  f"prefers {row['bestmove']} to {lines[-1][0]}")
        if notice not in row['log'] or chess.Move.from_uci(row['bestmove']) not in board.legal_moves:
            raise AssertionError((lines[-1], row['bestmove']))
    return lines


@unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
class AtomicPV(unittest.TestCase):
    @unittest.skipUnless(BASELINE, 'BOOOT_PV_BASELINE not set')
    def test_move_generation_equivalence(self):
        # Exercise restricted roots, pins, promotions, check evasions and
        # the two history penalty loops, with and without selective search.
        cases = [
            (GAME, 'go depth 6'),
            ('position fen 7k/8/2n1b3/2PpP3/8/8/8/K7 w - d6 0 1',
             'go depth 5 searchmoves a1a2'),
            ('position fen 7k/8/4K3/3pP3/8/8/8/8 w - d6 0 1', 'go depth 5'),
            ('position fen 1r5k/P7/8/8/8/8/8/K7 w - - 0 1', 'go depth 5'),
            ('position fen 4r2k/8/8/8/8/4B3/6P1/4K3 w - - 0 1', 'go depth 5'),
            ('position fen r3k2r/ppp2ppp/8/8/8/8/PPP2PPP/R3K2R w KQkq - 0 1', 'go depth 4'),
        ]
        for options in ({'LMR': 'false', 'Aspiration': 'false'},
                        {'LMR': 'true', 'BoootOrdering': 'true', 'ContinuationHistory': 'true'}):
            options.update(BlastWin='true', ReversibleTT='true', BoootTTMove='true', GroupedTT='true',
                           NullMovePruning='on')
            for pos, go in cases:
                with self.subTest(position=pos, options=options):
                    old = run(BASELINE, pos, go, options=dict(options, Hash=BASELINE_HASH))
                    new = run(ENGINE, pos, go, options=options)
                    self.assertEqual(list(iterations(old)), list(iterations(new)))
                    self.assertEqual(old['bestmove'], new['bestmove'])
                    lines = replay(pos, new)
                    if any(' seldepth ' in x for x in old['log']):
                        self.assertEqual(replay(pos, old), lines)

    @unittest.skipUnless(BASELINE, 'BOOOT_PV_BASELINE not set')
    def test_same_tree(self):
        for pos, depth in [(START, 7), (GAME, 8)]:
            go = f'go depth {depth}'
            old = run(BASELINE, pos, go, options=dict(Hash=BASELINE_HASH, BlastWin='true',
                                                       ReversibleTT='true', BoootTTMove='true', GroupedTT='true',
                                                       NullMovePruning='on'))
            new = run(ENGINE, pos, go, diagnostic=True)
            self.assertEqual(list(iterations(old)), list(iterations(new)))
            self.assertEqual(old['bestmove'], new['bestmove'])
            self.assertEqual(len(replay(pos, new)), depth)
            self.assertTrue(any('fail-' in x for x in new['log']))
            self.assertEqual(list(iterations(new))[-1][3], sum(
                int(x.split(' nodes ')[1].split()[0]) for x in new['log']
                if x.startswith('info string search attempt ')))

    def test_parallel_and_reference(self):
        for mode in ('atomic', 'reference'):
            for threads in (1, 2, 4):
                with self.subTest(mode=mode, threads=threads):
                    row = run(ENGINE, START, 'go depth 4', threads, mode)
                    lines = replay(START, row)
                    self.assertEqual(len(lines), 4)
                    self.assertGreater(len(lines[-1]), 1)
                    self.assertFalse(any(x.startswith('info string search ') for x in row['log']))

    def test_restricted_and_special_moves(self):
        for fen, move in [('1r5k/P7/8/8/8/8/8/K7 w - - 0 1', 'a7b8q'),
                          ('7k/P7/8/8/8/8/8/K7 w - - 0 1', 'a7a8r'),
                          ('7k/8/2n1b3/2PpP3/8/8/8/K7 w - d6 0 1', 'c5d6'),
                          ('r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1', 'e1g1')]:
            pos = 'position fen ' + fen
            for threads in (1, 4):
                row = run(ENGINE, pos, 'go depth 3 searchmoves ' + move, threads)
                self.assertEqual(row['bestmove'], move)
                lines = replay(pos, row)
                self.assertTrue(lines and all(line[0] == move for line in lines))

    def test_explosion_and_repetition(self):
        win = 'position fen 8/8/8/4k3/3p4/3R4/8/K7 w - - 0 1'
        draw = START + ' moves' + ' g1f3 g8f6 f3g1 f6g8' * 4
        for threads in (1, 4):
            row = run(ENGINE, win, 'go depth 3', threads)
            self.assertEqual(replay(win, row)[-1], ['d3d4'])
            self.assertEqual(list(iterations(row))[-1][1:3], ('mate', 1))
            row = run(ENGINE, draw, 'go depth 3', threads)
            self.assertEqual(replay(draw, row), [[]])
            self.assertEqual(list(iterations(row))[-1][1:3], ('cp', 0))

    def test_interruptions(self):
        for threads in (1, 2, 4):
            for go, delay in [('go nodes 1', None), ('go nodes 100000', None),
                              ('go infinite', 0), ('go infinite', 0.15)]:
                with self.subTest(threads=threads, go=go, delay=delay):
                    row = run(ENGINE, START, go, threads, diagnostic=True, stop_after=delay)
                    lines = replay(START, row)
                    self.assertIn(chess.Move.from_uci(row['bestmove']), chess.variant.AtomicBoard().legal_moves)
                    end = next(x for x in row['log'] if x.startswith('info string search end '))
                    self.assertIn('reason ' + ('nodes' if delay is None else 'stop'), end)
                    self.assertIn(f'completed {len(lines)} ', end)
                    if go == 'go nodes 1':
                        self.assertFalse(lines)
                    if go == 'go nodes 100000':
                        self.assertTrue(lines)
                        self.assertIn(f'nodes 100000 incomplete {100000 - list(iterations(row))[-1][3]} ', end)


if __name__ == '__main__':
    unittest.main()
