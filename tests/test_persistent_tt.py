"""Exercise successive go commands in a single engine process."""
import queue
import subprocess
import threading
import time
import unittest
from pathlib import Path

from atomic_pv_probe import GAME, NET, START, iterations
from test_atomic_pv import BASELINE, BASELINE_HASH, ENGINE, replay


class Session:
    def __init__(self, engine):
        self.proc = subprocess.Popen([str(Path(engine).resolve())], stdin=subprocess.PIPE,
                                     stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        self.lines = queue.Queue()
        self.reader = threading.Thread(target=self.read, daemon=True)
        self.reader.start()

    def read(self):
        for line in self.proc.stdout:
            self.lines.put(line.strip())
        self.lines.put(None)

    def send(self, command):
        print(command, file=self.proc.stdin, flush=True)

    def until(self, prefix):
        log = []
        end = time.monotonic() + 30
        while True:
            line = self.lines.get(timeout=max(0, end - time.monotonic()))
            if line is None or (not line.startswith(prefix) and any(
                    x in line for x in ('invalid position', 'failed:', 'allocation failed'))):
                raise RuntimeError((log[-4:], line))
            log.append(line)
            if line.startswith(prefix):
                return log

    def setup(self):
        self.send('uci')
        options = self.until('uciok')
        self.send(f'setoption name EvalFile value {NET.resolve()}')
        self.send('setoption name SearchDiagnostics value true')
        self.send('isready')
        if 'info string NNUE loaded ' + str(NET.resolve()) not in self.until('readyok'):
            raise RuntimeError('missing test network')
        return options

    def close(self):
        try:
            if self.proc.poll() is None:
                self.send('quit')
                self.proc.wait(timeout=5)
        finally:
            if self.proc.poll() is None:
                self.proc.kill()
                self.proc.wait()
            self.reader.join(timeout=2)
            self.proc.stdin.close()
            self.proc.stdout.close()
        if self.proc.returncode:
            raise RuntimeError(self.proc.returncode)

    def search(self, position=START, go='go depth 4', interrupt=None):
        self.send(position)
        self.send('isready')
        self.until('readyok')
        start = time.perf_counter()
        self.send(go)
        log = []
        if interrupt:
            log = self.until('info depth 2 ')
            self.send(interrupt)
        log += self.until('bestmove ')
        elapsed = (time.perf_counter() - start) * 1000
        self.send('isready')
        log += self.until('readyok')
        best, = [line.split()[1] for line in log if line.startswith('bestmove ')]
        row = dict(log=log, elapsed_ms=elapsed, bestmove=best)
        row['pv'] = replay(position, row)
        row['trace'] = list(iterations(row))
        for line in log:
            if line.startswith('info string tt '):
                fields = line.split()[3:]
                row['tt'] = dict(zip(fields[::2], map(int, fields[1::2]), strict=True))
        return row


@unittest.skipUnless(ENGINE, 'BOOOT_TEST_ENGINE not set')
class PersistentTT(unittest.TestCase):
    def setUp(self):
        self.s = Session(ENGINE)
        self.addCleanup(self.s.close)
        options = self.s.setup()
        self.assertIn('option name PersistentTT type check default true', options)
        self.assertIn('option name Clear Hash type button', options)
        self.assertIn('option name BoootTTMove type check default true', options)

    def test_booot_tt_move_policy(self):
        for threads, grouped in [(1, 'false'), (4, 'true')]:
            self.s.send(f'setoption name Threads value {threads}')
            self.s.send(f'setoption name GroupedTT value {grouped}')
            self.s.send('setoption name BoootTTMove value false')
            baseline = self.s.search(START, 'go depth 5')
            self.s.send('setoption name BoootTTMove value true')
            cold = self.s.search(START, 'go depth 5')
            self.assertEqual((cold['tt']['age'], cold['tt']['reused']), (1, 0))
            self.assertEqual(cold['tt']['tables'], threads)
            self.assertNotEqual(cold['trace'], baseline['trace'])
            warm = self.s.search(START, 'go depth 5')
            self.assertEqual(warm['tt']['age'], 2)
            self.assertGreater(warm['tt']['reused'], 0)
            self.s.send('setoption name BoootTTMove value false')
            reset = self.s.search(START, 'go depth 5')
            for key in ('tt', 'trace', 'pv', 'bestmove'):
                self.assertEqual(reset[key], baseline[key])

    def test_reuse_and_clear(self):
        cold = self.s.search()
        self.assertEqual(cold['tt']['age'], 1)
        self.assertEqual(cold['tt']['reused'], 0)
        self.s.send('stop')
        warm = self.s.search()
        self.assertEqual(warm['tt']['age'], 2)
        self.assertGreater(warm['tt']['reused'], 0)
        for cmd in ('setoption name Clear Hash', 'ucinewgame',
                    f'setoption name EvalFile value {NET.resolve()}'):
            self.s.send(cmd)
            clean = self.s.search()
            for key in ('tt', 'trace', 'pv'):
                self.assertEqual(clean[key], cold[key])
        self.s.send('setoption name PersistentTT value false')
        for _ in range(2):
            row = self.s.search()
            self.assertNotIn('tt', row)
            self.assertEqual(row['trace'], cold['trace'])

    def test_parallel_repartition(self):
        self.s.send('setoption name Threads value 4')
        self.s.send('setoption name Hash value 8')
        self.s.send('setoption name GroupedTT value true')
        for n, moves in [(4, ''), (1, 'g1f3'), (2, 'g1f3 e2e4 d2d4'), (4, '')]:
            for age in (1, 2):
                row = self.s.search(go='go depth 4' + (' searchmoves ' + moves if moves else ''))
                tt = row['tt']
                self.assertEqual((tt['age'], tt['tables']), (age, n))
                self.assertEqual(tt['bytes'], 8 * 1024**2)
                self.assertEqual(tt['reused'] > 0, age == 2)
                if moves:
                    self.assertIn(row['bestmove'], moves.split())

    def test_hash_budget_by_worker(self):
        self.s.send('setoption name Hash value 16')
        # Rounding down to powers of two leaves 4 MiB unused with three groups.
        for threads, mib in [(1, 16), (2, 16), (3, 12), (4, 16), (8, 16)]:
            self.s.send(f'setoption name Threads value {threads}')
            for age in (1, 2):
                row = self.s.search(go='go depth 4')
                tt = row['tt']
                self.assertEqual((tt['age'], tt['tables'], tt['bytes']), (age, threads, mib * 1024**2))
                self.assertEqual(tt['reused'] > 0, age == 2)

    @unittest.skipUnless(BASELINE, 'BOOOT_PV_BASELINE not set')
    def test_persistent_equivalence(self):
        baseline = Session(BASELINE)
        self.addCleanup(baseline.close)
        baseline.setup()
        for s, mib in ((baseline, BASELINE_HASH), (self.s, 16)):
            s.send(f'setoption name Hash value {mib}')
            s.send('setoption name PersistentTT value true')
            s.send('setoption name Threads value 4')
            s.send('setoption name GroupedTT value true')
            s.send('setoption name ReversibleTT value true')
            s.send('setoption name BlastWin value true')
            s.send('setoption name BoootTTMove value true')
            s.send('setoption name NullMovePruning value on')
            s.send('setoption name DeeperTT value all')
        for ply in range(1, 16, 2):
            position = ' '.join(GAME.split()[:3 + ply])
            old, new = (s.search(position, 'go depth 5') for s in (baseline, self.s))
            for key in ('trace', 'pv', 'bestmove'):
                self.assertEqual(old[key], new[key], (ply, key))
            for key in ('reused', 'cuts', 'age', 'tables'):
                self.assertEqual(old['tt'][key], new['tt'][key], (ply, key))

    def test_failed_network_reload(self):
        cold = self.s.search()
        self.s.send('setoption name EvalFile value nonexistent-tt4-file.nnue')
        self.s.until('info string NNUE load failed:')
        after = self.s.search()
        self.assertEqual(after['tt'], cold['tt'])
        self.assertEqual(after['trace'], cold['trace'])

    def test_scores_without_reductions(self):
        # A warm hash move changes quiet ordering. Isolate score reuse from
        # the ordinal and evaluation-based pruning enabled by OpenBench #24.
        self.s.send('setoption name LateMovePruning value off')
        self.s.send('setoption name FutilityPruning value off')
        self.s.send('setoption name DeeperTT value off')
        self.s.send('setoption name LMR value false')
        self.s.send('setoption name Aspiration value false')
        def scores(persistent):
            self.s.send('setoption name PersistentTT value ' + persistent)
            for ply in range(1, len(GAME.split()) - 2, 2):
                position = ' '.join(GAME.split()[:3 + ply])
                row = self.s.search(position)
                yield [it[1:3] for it in row['trace']]
        self.assertEqual(list(scores('false')), list(scores('true')))

    def test_interrupt_and_invalidate(self):
        self.s.send('setoption name Threads value 2')
        for cmd in ('setoption name Clear Hash', 'setoption name Hash value 4',
                    'setoption name Threads value 3', 'setoption name EvalFile value internal',
                    f'setoption name EvalFile value {NET.resolve()}',
                    'setoption name LMR value false', 'setoption name DeeperTT value all',
                    'setoption name ReversibleTT value false', 'ucinewgame'):
            self.s.search(go='go infinite', interrupt=cmd)
            tt = self.s.search()['tt']
            self.assertEqual((tt['age'], tt['reused'], tt['cuts']), (1, 0, 0), cmd)

    def test_history_and_special_moves(self):
        self.s.search()
        repeated = START + ' moves' + ' g1f3 g8f6 f3g1 f6g8' * 4
        draw = self.s.search(repeated)
        self.assertEqual(draw['trace'][-1][1:3], ('cp', 0))
        self.assertEqual(draw['pv'], [[]])
        for pos, move in [
                (START + ' moves g1f3 a7a6 f3g5 a6a5', 'g5f7'),
                ('position fen 7k/8/2n1b3/2PpP3/8/8/8/K7 w - d6 0 1', 'e5d6'),
                ('position fen 1r5k/P7/8/8/8/8/8/K7 w - - 0 1', 'a7b8q'),
                ('position fen r3k2r/ppp2ppp/8/8/8/8/PPP2PPP/R3K2R w KQkq - 0 1', 'e1g1')]:
            self.s.search(pos)
            row = self.s.search(pos, 'go depth 4 searchmoves ' + move)
            self.assertEqual(row['bestmove'], move)
            if move == 'g5f7':
                self.assertEqual(row['trace'][-1][1:3], ('mate', 1))


if __name__ == '__main__':
    unittest.main()
