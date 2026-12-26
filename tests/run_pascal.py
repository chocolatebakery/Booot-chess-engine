"""Build and run the Pascal tests with the compiler defines of a release."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def run(source, fpc, flags, net, folder):
    # A private unit folder keeps parallel builds and defines apart.
    units = Path(folder) / source.stem
    units.mkdir()
    exe = units / (source.stem + ('.exe' if os.name == 'nt' else ''))
    build = subprocess.run([fpc, '-B', '-Mdelphi', '-Rintel', '-O2', '-gl', *flags, f'-Fu{ROOT}',
                            f'-FU{units}', f'-o{exe}', str(source)], cwd=ROOT,
                           capture_output=True, text=True, errors='replace')
    if build.returncode:
        return source.stem, False, build.stdout[-1500:] + build.stderr[-500:]
    try:
        # test_atomic_blast reads optional positions from standard input.
        test = subprocess.run([str(exe), str(net)], cwd=units, capture_output=True, text=True,
                              errors='replace', timeout=90, stdin=subprocess.DEVNULL)
    except subprocess.TimeoutExpired:
        return source.stem, False, 'timeout'
    return source.stem, test.returncode == 0, (test.stdout + test.stderr)[-1500:]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('net', type=Path, help='Bullet network within the 16-bit bounds')
    parser.add_argument('--fpc', default='fpc')
    parser.add_argument('--flags', default='-dATOMIC_GUARDED_PLAY -dATOMIC_NNUE_I16')
    parser.add_argument('--jobs', type=int, default=4)
    args = parser.parse_args()
    if not args.net.is_file():
        parser.error(f'network not found: {args.net}')
    flags = shlex.split(args.flags)
    sources = sorted((ROOT / 'tests').glob('test_*.pas'))
    if '-dATOMIC_NNUE_I16' not in flags:
        sources = [path for path in sources if path.stem != 'test_atomic_i16']
    failed = 0
    with tempfile.TemporaryDirectory(prefix='booot-tests-') as folder, \
            ThreadPoolExecutor(args.jobs) as pool:
        jobs = [pool.submit(run, path, args.fpc, flags, args.net.resolve(), folder) for path in sources]
        for job in jobs:
            name, ok, log = job.result()
            print(f"{'ok  ' if ok else 'FAIL'} {name}", flush=True)
            if not ok:
                failed += 1
                print(log)
    print(f'{len(sources) - failed}/{len(sources)} Pascal tests passed with {args.flags or "no defines"}')
    return failed > 0


if __name__ == '__main__':
    sys.exit(main())
