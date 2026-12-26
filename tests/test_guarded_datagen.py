"""Run against make OPENBENCH_DATAGEN=1 with BOOOT_TEST_ENGINE and BOOOT_TEST_NET."""
import json
import os
from pathlib import Path
import struct
import subprocess
import tempfile
import unittest

import chess.variant


@unittest.skipUnless(os.getenv('BOOOT_TEST_ENGINE') and os.getenv('BOOOT_TEST_NET'),
                     'set BOOOT_TEST_ENGINE and BOOOT_TEST_NET')
class GuardedDatagenTest(unittest.TestCase):
    def test_selfplay_and_openbench(self):
        engine = os.environ['BOOOT_TEST_ENGINE']
        net = os.environ['BOOOT_TEST_NET']
        seed = '2911646557'
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp) / 'games'
            subprocess.run([
                engine, '--openbench-child', '--net', net, '--output', str(directory),
                '--games', '8', '--threads', '1', '--seed', seed, '--seed-scheme', 'global-v2',
                '--format', 'both', '--split-by-game', 'false', '--search-mode', 'booot',
                '--reversible-tt', 'true', '--random-plies', '8', '--random-plies-jitter', 'true',
                '--filter-noisy', 'true', '--nodes', '6000', '--soft-nodes', '1500',
                '--depth', '7', '--opening-nodes', '6000', '--opening-limit', '1000',
                '--max-plies', '250'
            ], check=True, timeout=120)
            lines = (directory / 'worker-0000.jsonl').read_text(encoding='utf-8').splitlines()
            header, *games = map(json.loads, lines)
            self.assertEqual(header['guarded_play'], 1)
            self.assertEqual(header['reversible_tt'], 1)
            self.assertEqual(len(games), 8)
            data = (directory / 'worker-0000.bin').read_bytes()
            offset = 0
            for game in games:
                if game['result'] == '*':
                    self.assertEqual(game['positions'], [])
                    continue
                white = {'1-0': 2, '0-1': 0, '1/2-1/2': 1}[game['result']]
                for sample in game['positions']:
                    board = chess.variant.AtomicBoard(sample['fen'])
                    move = board.parse_uci(game['moves'][sample['ply']].lower())
                    self.assertFalse(board.is_check() or board.is_capture(move) or move.promotion)
                    score, wdl = struct.unpack_from('<hB', data, offset + 24)
                    self.assertLess(abs(score), 32700 - 64)
                    self.assertEqual(score, sample['score_white'] * (1 if board.turn else -1))
                    self.assertEqual(wdl, white if board.turn else 2 - white)
                    offset += 32
            self.assertEqual(offset, len(data))
            self.assertGreaterEqual(offset, 32 * 64)
            chunk = Path(tmp) / 'chunk.bin'
            command = (f'booot_datagen seed {seed} base_seed {seed} count 64 out "{chunk}" '
                       f'threads 1 network "{net}" book NONE nodes 6000 soft_nodes 1500 '
                       'depth 7 opening_nodes 6000 opening_limit 1000\nquit\n')
            subprocess.run([engine], input=command, text=True, check=True, timeout=120)
            self.assertEqual(chunk.read_bytes(), data[:32 * 64])


if __name__ == '__main__':
    unittest.main()
