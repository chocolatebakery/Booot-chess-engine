"""Verify that the public OpenBench binary actually plays with EVALFILE."""
import hashlib
import os
from pathlib import Path
import struct
import sys
import tempfile
import unittest

from atomic_parallel_probe import signature
from atomic_search_cost import positions
from test_persistent_tt import ENGINE, NET, Session

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from embed_nnue import render

PLAY = os.environ.get('BOOOT_PLAY_ENGINE')


class Embedding(unittest.TestCase):
    def test_reject_invalid_files(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / 'D79EE229'
            path.write_bytes(b'')
            with self.assertRaisesRegex(ValueError, 'size'):
                render(path)
            path.write_bytes(bytes(197440))
            with self.assertRaisesRegex(ValueError, 'padding'):
                render(path)
            path.write_bytes(bytes(197378) + (b'bullet' * 11)[:62])
            with self.assertRaisesRegex(ValueError, 'OpenBench ID'):
                render(path)

    def test_reject_wide_weights_for_i16(self):
        features, hidden = 768, 128
        count = features * hidden + 3 * hidden + 1
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / 'wide.nnue'

            def write(changes):
                values = [0] * count
                for index, value in changes:
                    values[index] = value
                path.write_bytes(struct.pack(f'<{count}h', *values) + (b'bullet' * 11)[:62])

            output = (features + 1) * hidden
            write([(output, 127), (output + 1, -127)])
            render(path, i16=True)
            write([(output, 128)])
            render(path)
            with self.assertRaisesRegex(ValueError, 'output'):
                render(path, i16=True)
            # 32 squares of 1023 fit with a bias of 31, not with 32.
            for sign in (1, -1):
                row = [(sq * hidden, sign * 1023) for sq in range(64)]
                write(row + [(features * hidden, 31)])
                render(path, i16=True)
                write(row + [(features * hidden, 32)])
                with self.assertRaisesRegex(ValueError, 'accumulator'):
                    render(path, i16=True)

    @unittest.skipUnless(PLAY and ENGINE, 'set BOOOT_PLAY_ENGINE, BOOOT_TEST_ENGINE and BOOOT_TEST_NET')
    def test_default_and_restore_match_external_network(self):
        digest = hashlib.sha256(NET.read_bytes()).hexdigest().upper()
        marker = 'info string NNUE internal SHA256 ' + digest
        external = Session(ENGINE)
        self.addCleanup(external.close)
        internal = Session(PLAY)
        self.addCleanup(internal.close)
        external.setup()
        internal.send('uci')
        options = internal.until('uciok')
        self.assertIn(marker, options)
        for key in ('BlastWin', 'ReversibleTT', 'BoootTTMove', 'PersistentTT', 'GroupedTT'):
            self.assertIn(f'option name {key} type check default true', options)
        external.send('setoption name BoootTTMove value true')
        external.send('setoption name PersistentTT value true')
        external.send('setoption name GroupedTT value true')
        self.assertIn('option name NullMovePruning type combo default on var off var audit var on', options)
        external.send('setoption name NullMovePruning value on')
        # First compare an untouched new build with the explicit winning setup.
        modes = [('true', 'true'), ('false', 'false'), ('true', 'false'),
                 ('false', 'true'), ('true', 'true')]
        for index, (blast, reversible) in enumerate(modes):
            for session in ((external,) if index == 0 else (external, internal)):
                session.send('setoption name BlastWin value ' + blast)
                session.send('setoption name ReversibleTT value ' + reversible)
            for name, pos in positions():
                with self.subTest(case=name, blast=blast, reversible=reversible):
                    a = external.search(pos, 'go depth 5')
                    b = internal.search(pos, 'go depth 5')
                    self.assertEqual(signature({name: a}), signature({name: b}))
            # Overwrite the active net before testing restoration.
            with tempfile.TemporaryDirectory() as folder:
                other = Path(folder) / 'zero.nnue'
                other.write_bytes(bytes(197378) + (b'bullet' * 11)[:62])
                internal.send('setoption name EvalFile value ' + str(other))
                internal.send('isready')
                self.assertIn('info string NNUE loaded ' + str(other), internal.until('readyok'))
            internal.send('setoption name EvalFile value <internal>')
            internal.send('isready')
            self.assertIn(marker, internal.until('readyok'))


if __name__ == '__main__':
    unittest.main()
