"""Audit negative SEE captures on a copy of the search, without pruning."""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
import shutil

import chess.variant

from atomic_mate_probe import mates
from atomic_search_cost import EXE, NET, SRC, build, positions, sha
from test_persistent_tt import Session


def instrument(dest):
    dest.mkdir()
    for glob in ('*.pas', '*.dpr'):
        for path in SRC.glob(glob):
            shutil.copyfile(path, dest / path.name)
    shutil.copy(Path(__file__).with_name('uAtomicSeeProfile.pas'), dest)

    def edit(name, replacements):
        path = dest / name
        text = path.read_text(encoding='utf-8-sig')
        for old, new in replacements:
            if text.count(old) != 1:
                raise ValueError(f'Unexpected marker in {name}: {old}')
            text = text.replace(old, new)
        path.write_text(text, encoding='utf8')

    marker = '    if value > Result then begin Result := value; bestMove := move; end;'
    edit('uAtomicSearchAdvanced.pas', [
        ('uses SysUtils, uAtomicBoard,', 'uses SysUtils, uAtomicSeeProfile, uAtomicBoard,'),
        ('  state.TrackPath := ', '  state.TrackPath := true or '),
        (marker, '''    if quiescence and ((move and CaptureFlag) <> 0) then
      ObserveCapture(board, move, hashMove, ply, alpha, beta, value, inCheck, defend, state.Path);
''' + marker),
    ])
    edit('uAtomicUci.pas', [
        ('uses Classes, SysUtils,', 'uses Classes, uAtomicSeeProfile, SysUtils,'),
        ('  FStarted.SetEvent;', '  ResetSeeProfile; FStarted.SetEvent;'),
        ('  ReportStop(totalNodes);\n  // A stop',
         '  SendLine(SeeProfileReport); ReportStop(totalNodes);\n  // A stop'),
    ])


def parse(row, pos, totals):
    line, = [s for s in row['log'] if s.startswith('info string see_profile ')]
    samples = {}
    for part in line.split('|')[1:]:
        name, *fields = part.split()
        counts = dict(zip(('total', 'raised', 'cuts', 'mates'), map(int, fields[:4]), strict=True))
        totals[name].update(counts)
        samples[name] = counts
        if len(fields) > 4:
            root, _, moves = pos.partition(' moves ')
            board = (chess.variant.AtomicBoard() if root == 'position startpos' else
                     chess.variant.AtomicBoard(root.split(' fen ')[1]))
            path = fields[8:]
            for uci in moves.split() + path[:-1]:
                board.push_uci(uci)
            if not board.is_capture(board.parse_uci(path[-1])):
                raise ValueError(part)
            gain, alpha, beta, score = map(int, fields[4:8])
            if gain >= 0 or score <= alpha:
                raise ValueError(part)
            counts['example'] = dict(fen=board.fen(en_passant='fen'), path=path, gain=gain,
                                     alpha=alpha, beta=beta, score=score)
    return samples


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('release', type=Path)
    parser.add_argument('out', type=Path)
    args = parser.parse_args()
    out = args.out
    out.mkdir(parents=True)
    instrument(out/'source')
    build(out/'source', out/'profile', False)
    profile = out/'profile'/EXE
    hashes = {str(p): sha(p) for p in (NET, args.release, profile)}
    for label, cases, depth in [('general', list(positions()), 6), ('mates', list(mates()), 5)]:
        rows, totals = {}, defaultdict(Counter)
        for engine in (args.release, profile):
            session = Session(engine)
            try:
                session.setup()
                for key, value in [('Threads', 1), ('Hash', 16), ('SearchDiagnostics', 'false')]:
                    session.send(f'setoption name {key} value {value}')
                for name, pos in cases:
                    row = session.search(pos, f'go depth {depth}')
                    result = {k: row[k] for k in ('trace', 'pv', 'bestmove')}
                    if row['trace'][-1][0] != depth:
                        raise ValueError(name)
                    if engine == args.release:
                        rows[name] = dict(pos=pos, result=result)
                    else:
                        if rows[name]['result'] != result:
                            raise ValueError(f'Instrumentation changed {name}')
                        rows[name]['groups'] = parse(row, pos, totals)
            finally:
                session.close()
        print(label, json.dumps(totals))
        (out/f'{label}.json').write_text(json.dumps(dict(hashes=hashes, totals=totals, rows=rows), indent=2))


if __name__ == '__main__':
    main()
