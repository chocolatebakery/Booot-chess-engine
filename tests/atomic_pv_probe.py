"""Reproduce the Cute Chess depth investigation with a fresh engine per limit."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import queue
import statistics
import subprocess
import threading
import time

ROOT = Path(__file__).resolve().parents[2]
NET = Path(os.environ.get('BOOOT_TEST_NET', ROOT / 'build/atomic_grouped_tt/gen00_v17.nnue'))
START = 'position startpos'
# First depth 8 from build/search_pv/baseline/game.log, black at ply 65.
GAME = START + ' moves ' + (
    'g1h3 h7h6 e2e3 e7e6 b1c3 d7d5 c3b5 d8h4 g2g3 h4b4 c2c3 b4c4 d2d3 c4a4 '
    'b2b3 a4g4 f2f3 b8c6 b5d6 c7d6 f3g4 g8f6 d3d4 a7a6 f1b5 a6b5 e1g1 c8d7 '
    'h2h3 e8c8 c1a3 f8a3 a1c1 h8e8 c3c4 h6h5 c4d5 d7c6 d4d5 c8b8 a2a4 g7g5 '
    'd1e1 b8a8 d5c6 d8d1 c1c7 b7b5 e1d1 e8d8 c7a7 a8b8 a7a8 b8b7 a8b8 b7a7 '
    'b8b7 a7a8 b7a7 a8b8 a7b7 b8a8 b7b8 a8a7 a4b5')
CLOCK = 'go wtime 2572 btime 2614 winc 100 binc 100'


def run(engine, position, go, threads=1, mode='atomic', diagnostic=False,
        stop_after=None, options=None, net=NET):
    log, lines = [], queue.Queue()
    engine = Path(engine).resolve()
    proc = subprocess.Popen([str(engine)], cwd=engine.parent, text=True,
                            stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT)

    def read():
        for line in proc.stdout:
            lines.put(line.strip())
        lines.put(None)

    def send(command):
        log.append('> ' + command)
        print(command, file=proc.stdin, flush=True)

    def wait(prefix, timeout=10):
        end = time.monotonic() + timeout
        while True:
            line = lines.get(timeout=max(0, end - time.monotonic()))
            if line is None:
                raise RuntimeError(log[-8:])
            log.append(line)
            if line.startswith(prefix):
                return line

    reader = threading.Thread(target=read, daemon=True)
    reader.start()
    try:
        send('uci')
        wait('uciok')
        settings = dict(UCI_Variant='atomic', Threads=threads, Hash=16,
                        SearchMode=mode, EvalFile=str(net.resolve()))
        if diagnostic:
            settings['SearchDiagnostics'] = 'true'
        settings.update(options or {})
        for key, value in settings.items():
            send(f'setoption name {key} value {value}')
        send('isready')
        wait('readyok')
        if 'info string NNUE loaded ' + settings['EvalFile'] not in log:
            raise RuntimeError(log[-10:])
        send('ucinewgame')
        send(position)
        start = time.perf_counter()
        send(go)
        if stop_after is not None:
            time.sleep(stop_after)
            send('stop')
        try:
            best = wait('bestmove ', 120 if stop_after is None else 5)
        except queue.Empty:
            if stop_after is not None:
                raise
            log.append('# interrupted after 120 seconds')
            send('stop')
            best = wait('bestmove ', 5)
        elapsed = round(1000 * (time.perf_counter() - start), 3)
        send('isready')
        wait('readyok')
        send('quit')
        proc.wait(timeout=5)
        reader.join(timeout=2)
        log.extend(x for x in lines.queue if x is not None)
        if proc.returncode or sum(x.startswith('bestmove ') for x in log) != 1 or any(
                'invalid position' in x or 'illegal position' in x or 'failed:' in x for x in log):
            raise RuntimeError(log[-12:])
        return dict(log=log, elapsed_ms=elapsed, bestmove=best.split()[1])
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait()
        reader.join(timeout=2)
        proc.stdin.close()
        proc.stdout.close()


def iterations(row):
    """Fields shared by the old one-move output and the new PV."""
    for line in row['log']:
        if line.startswith('info depth '):
            fields = line.split()
            score = fields.index('score')
            yield (int(fields[2]), fields[score+1], int(fields[score+2]),
                   int(fields[fields.index('nodes')+1]),
                   fields[fields.index('pv')+1] if 'pv' in fields else None)


def paired(before, after, out):
    for label, pos, depth in [('start', START, 8), ('ply65', GAME, 9)]:
        pairs = []
        for i in range(-1, 7):
            order = [('before', before), ('after', after)]
            pair = {key: run(engine, pos, f'go depth {depth}')
                    for key, engine in (order if i % 2 == 0 else reversed(order))}
            if list(iterations(pair['before'])) != list(iterations(pair['after'])):
                raise RuntimeError(f'Iteration mismatch at {label} pair {i}')
            if i >= 0:
                pairs.append(pair)
        (out / f'{label}.json').write_text(json.dumps(pairs, indent=2), encoding='utf8')
        print(label, 'ms', *(statistics.median(p[k]['elapsed_ms'] for p in pairs)
                             for k in ('before', 'after')), 'paired median change (%)',
              statistics.median(100 * (p['after']['elapsed_ms'] / p['before']['elapsed_ms'] - 1)
                                for p in pairs))


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('engine', type=Path)
    p.add_argument('out', type=Path)
    p.add_argument('--diagnostic', action='store_true')
    p.add_argument('--threads', type=int, default=1)
    p.add_argument('--paired-baseline', type=Path, help='Run alternating timings with one thread and diagnostics off')
    args = p.parse_args()
    args.out.mkdir(parents=True, exist_ok=False)
    print(args.engine, hashlib.sha256(args.engine.read_bytes()).hexdigest())
    print(NET, hashlib.sha256(NET.read_bytes()).hexdigest())
    if args.paired_baseline:
        return paired(args.paired_baseline, args.engine, args.out)
    for name, pos in [('start', START), ('ply65', GAME)]:
        for limit in ['depth 9', 'nodes 100000', 'nodes 1000000', 'movetime 1000',
                      'movetime 5000', 'movetime 30000', 'infinite', 'clock']:
            go = 'go ' + limit
            if limit == 'clock':
                go = CLOCK if pos == GAME else 'go wtime 5100 btime 5100 winc 100 binc 100'
            row = run(args.engine, pos, go, args.threads, diagnostic=args.diagnostic,
                      stop_after=0.25 if limit == 'infinite' else None)
            path = args.out / (name + '_' + limit.replace(' ', '_') + '.json')
            path.write_text(json.dumps(row, indent=2), encoding='utf8')
            info = [x for x in row['log'] if x.startswith('info depth ')]
            print(path.stem, row['elapsed_ms'], info[-1:] or row['bestmove'], flush=True)


if __name__ == '__main__':
    main()
