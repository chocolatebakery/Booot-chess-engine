"""Small end-to-end checks; set BOOOT_TEST_ENGINE and BOOOT_TEST_NET."""
import json
import math
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


ENGINE = os.environ.get('BOOOT_TEST_ENGINE')
NET = os.environ.get('BOOOT_TEST_NET')
MODULUS = 0xffffffff
STEP = 2654435761
PARTITION = 1000000


@unittest.skipUnless(ENGINE and NET, 'set BOOOT_TEST_ENGINE and BOOOT_TEST_NET')
class OpenBenchDatagenTest(unittest.TestCase):
    def run_engine(self, command):
        return subprocess.run([ENGINE], input=command + '\nquit\n', text=True,
                              capture_output=True, timeout=120)

    def test_bench_and_uci(self):
        result = subprocess.run([ENGINE, 'bench'], capture_output=True, text=True, timeout=120)
        self.assertEqual(result.returncode, 0, result.stderr)
        nodes = int(result.stdout.split('Nodes searched: ')[1].split()[0])
        result = self.run_engine('uci\nisready')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('uciok', result.stdout)
        self.assertIn('readyok', result.stdout)
        # The internal network differs, so each OpenBench role has a signature.
        role = 'play' if 'info string NNUE internal SHA256' in result.stdout else 'datagen'
        expected = json.loads(Path(__file__).with_name('bench.json').read_text())
        self.assertEqual(nodes, expected[role], f'{role} bench changed; update tests/bench.json')

    def test_exact_count_and_no_overwrite(self):
        with tempfile.TemporaryDirectory(prefix='booot openbench ') as tmp:
            output = Path(tmp) / 'chunk with spaces.bin'
            command = (f'booot_datagen seed 167284 base_seed 167284 count 128 '
                       f'out "{output}" threads 2 network "{NET}" book NONE '
                       'nodes 100 soft_nodes 50 depth 2 opening_limit -1')
            result = self.run_engine(command)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(output.stat().st_size, 128 * 32)
            data = output.read_bytes()
            for offset in range(0, len(data), 32):
                self.assertLessEqual(data[offset + 26], 2)
                self.assertEqual(data[offset + 29:offset + 32], b'\0\0\0')
            result = self.run_engine(command)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(output.read_bytes(), data)

    def test_rejects_nonmatching_base(self):
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / 'out.bin'
            result = self.run_engine(
                f'booot_datagen seed 1 base_seed 2 count 1 out "{output}" '
                f'threads 1 network "{NET}" book NONE')
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse(output.exists())

    def test_retry_preserves_previous_batch_directory(self):
        with tempfile.TemporaryDirectory(prefix='booot retry ') as tmp:
            output = Path(tmp) / 'chunk.bin'
            previous = Path(str(output) + '.batch-0')
            previous.mkdir()
            saved = previous / 'worker-0000.bin.partial'
            saved.write_bytes(b'old unfinished attempt')
            command = (f'booot_datagen seed 167284 base_seed 167284 count 128 '
                       f'out "{output}" threads 2 network "{NET}" book NONE '
                       'nodes 100 soft_nodes 50 depth 2 opening_limit -1')
            result = self.run_engine(command)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(output.stat().st_size, 128 * 32)
            self.assertEqual(saved.read_bytes(), b'old unfinished attempt')
            self.assertEqual(list(Path(tmp).glob('chunk.bin.batch-*')), [previous])


class SeedPartitionTest(unittest.TestCase):
    def test_disjoint_partitions_and_batch_boundaries(self):
        self.assertEqual(math.gcd(STEP, MODULUS), 1)
        root = 167284
        def game_seed(chunk, batch_offset, game):
            invocation = (root + (chunk * PARTITION + batch_offset) * STEP) % MODULUS
            return (invocation + game * STEP) % MODULUS + 1
        first = {game_seed(0, 0, i) for i in range(1000)}
        second = {game_seed(1, 0, i) for i in range(1000)}
        self.assertEqual(len(first), 1000)
        self.assertTrue(first.isdisjoint(second))
        self.assertEqual(game_seed(0, 0, 8), game_seed(0, 8, 0))


if __name__ == '__main__':
    unittest.main()
