"""Build isolated Win64 snapshots and check search equivalence before timing."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import shutil
import statistics
import subprocess
from atomic_pv_probe import GAME, NET, START, iterations, run
from test_atomic_pv import replay

SRC = Path(__file__).resolve().parents[1]
FPC = Path('C:/lazarus/fpc/3.2.2/bin/x86_64-win64/fpc.exe')
EXE = 'booot_atomic.exe'
FIELDS = ('nodes qnodes legal pseudo make unmake nn_eval nn_update stand_pat '
          'tt_cut first_cut move_cut ep_regen material_scan').split()
TIMED = ('generation', 'validation', 'material', 'eval', 'update')


def instrument(dest):
    """Single worker only. Sample one in 67 calls per section, never time this build for NPS."""
    variables = ', '.join('cnt_' + k for k in FIELDS)
    counters = ' + \' \' + '.join('IntToStr(cnt_' + k + ')' for k in FIELDS)
    (dest / 'uCost.pas').write_text(f"""unit uCost;
interface
var {variables}: Int64;
procedure SampleStart(slot: integer);
procedure SampleStop(slot: integer);
procedure CostReset;
function CostLine: string;
implementation
uses Windows, SysUtils;
var calls, ticks, started: array[0..4] of Int64;
    freq, t0: Int64;
procedure SampleStart(slot: integer);
begin
  Inc(calls[slot]);
  if calls[slot] mod 67 = 1 then QueryPerformanceCounter(started[slot]);
end;
procedure SampleStop(slot: integer);
var t: Int64;
begin
  if calls[slot] mod 67 <> 1 then Exit;
  QueryPerformanceCounter(t);
  Inc(ticks[slot], t - started[slot]);
end;
procedure CostReset;
begin
  {''.join('cnt_'+k+':=0; ' for k in FIELDS)}
  FillChar(calls,SizeOf(calls),0);
  FillChar(ticks,SizeOf(ticks),0);
  QueryPerformanceFrequency(freq);
  QueryPerformanceCounter(t0);
end;
function CostLine: string;
var i: integer; t: Int64;
begin
  QueryPerformanceCounter(t);
  Result := 'info string cost ' + {counters} + ' ' + IntToStr(freq) + ' ' + IntToStr(t-t0);
  for i:=0 to 4 do Result:=Result+' '+IntToStr(calls[i])+' '+IntToStr(ticks[i]);
end;
end.
""", encoding='ascii')

    def edit(unit, substitutions):
        path = dest / ('uAtomic' + unit + '.pas')
        text = path.read_text(encoding='utf-8-sig')
        for old, new in substitutions:
            if text.count(old) != 1:
                raise ValueError(f'Unexpected marker in {unit}: {old}')
            text = text.replace(old, new)
        path.write_text(text, encoding='utf8')

    has_tactical = 'function AtomicQuiescenceMoves' in (dest / 'uAtomicBoard.pas').read_text(encoding='utf8')
    end_of_full_list = ('  end;\nend;\n\nfunction ' +
                        ('AtomicQuiescenceMoves' if has_tactical else 'AtomicPerft'))
    edit('Board', [
        ('uses uAttacks, uHash;', 'uses uAttacks, uHash, uCost;'),
        ('  undo.SideToMove := board.SideToMove;', '  Inc(cnt_make); undo.SideToMove := board.SideToMove;'),
        ('  for i := undo.ChangeCount - 1 downto 0 do', '  Inc(cnt_unmake); for i := undo.ChangeCount - 1 downto 0 do'),
        ('  // The orthodox castling generator', '  Inc(cnt_legal); SampleStart(0);\n  // The orthodox castling generator'),
        ('  for i := 0 to count - 1 do\n  begin\n    move := candidates[i].move;',
         '  SampleStop(0); Inc(cnt_pseudo,count); SampleStart(1);\n  for i := 0 to count - 1 do\n  begin\n    move := candidates[i].move;'),
        (end_of_full_list, end_of_full_list.replace('end;\n\nfunction', '  SampleStop(1);\nend;\n\nfunction')),
    ])
    if has_tactical:
        edit('Board', [
            ('  n := GeneratePseudoCaptures(0, board.Occupancy[color xor 1], board, candidates);',
             '  Inc(cnt_legal); SampleStart(0); n := GeneratePseudoCaptures(0, board.Occupancy[color xor 1], board, candidates); SampleStop(0); Inc(cnt_pseudo,n); SampleStart(1);'),
            ('  if count <> 0 then Exit(true);', '  SampleStop(1); if count <> 0 then Exit(true);'),
            ('  n := GeneratePseudoMoves(0, not board.AllPieses, board, candidates);',
             '  SampleStart(0); n := GeneratePseudoMoves(0, not board.AllPieses, board, candidates); SampleStop(0); Inc(cnt_pseudo,n); SampleStart(1);'),
            ('    if LegalCandidate(candidates[i].move, color, board) then Exit(true);',
             '    if LegalCandidate(candidates[i].move, color, board) then begin SampleStop(1); Exit(true); end;\n  SampleStop(1);'),
        ])
    material = 'if AtomicInsufficientMaterial(White, board) and AtomicInsufficientMaterial(Black, board) then'
    if 'board.Pieses[Pawn]' in (dest / 'uAtomicOutcome.pas').read_text(encoding='utf8'):
        material = 'if (board.Pieses[Pawn] or board.Pieses[Queen]) = 0 then\n    ' + material
    edit('Outcome', [
        ('uses uAtomicBoard, uHash;', 'uses uAtomicBoard, uHash, uCost;'),
        ('  if board.EnPassSq = NonSq then Exit(board.Key);',
         '  if board.EnPassSq = NonSq then Exit(board.Key); Inc(cnt_ep_regen);'),
        (material, 'SampleStart(2); ' + material),
        ('  ourCount := 0;', '  if color=White then Inc(cnt_material_scan); ourCount := 0;'),
        ('    Exit(aoInsufficientMaterial);', '    begin SampleStop(2); Exit(aoInsufficientMaterial); end; SampleStop(2);'),
    ])
    edit('SearchAdvanced', [
        ('uses SysUtils, uAtomicBoard, uAtomicSee, uBitBoards;', 'uses SysUtils, uAtomicBoard, uAtomicSee, uBitBoards, uCost;'),
        ('  Inc(state.Nodes);', '  Inc(state.Nodes); Inc(cnt_nodes); if depth <= 0 then Inc(cnt_qnodes);'),
        ('    Result := AtomicNNEvaluate(state.Net^, board, state.Accumulators[ply])',
         '    begin Inc(cnt_nn_eval); SampleStart(3); Result := AtomicNNEvaluate(state.Net^, board, state.Accumulators[ply]); SampleStop(3); end'),
        ('      AtomicNNUpdateDeltas(state.Net^, undo, state.Accumulators[ply], state.Accumulators[ply + 1]);',
         '      begin Inc(cnt_nn_update); SampleStart(4); AtomicNNUpdateDeltas(state.Net^, undo, state.Accumulators[ply], state.Accumulators[ply + 1]); SampleStop(4); end;'),
        ('    if net <> nil then\n      AtomicNNUpdateDeltas(net^, undo, state.Accumulators[0], state.Accumulators[1]);',
         '    if net <> nil then begin Inc(cnt_nn_update); SampleStart(4); AtomicNNUpdateDeltas(net^, undo, state.Accumulators[0], state.Accumulators[1]); SampleStop(4); end;'),
        ('    if Result >= beta then Exit;', '    if Result >= beta then begin Inc(cnt_stand_pat); Exit; end;'),
        ('  if ProbeScore(board, depth, ply, alpha, beta, state, value) then Exit(value);',
         '  if ProbeScore(board, depth, ply, alpha, beta, state, value) then begin Inc(cnt_tt_cut); Exit(value); end;'),
        ('    if alpha >= beta then\n    begin', '    if alpha >= beta then\n    begin\n      Inc(cnt_move_cut); if searched=1 then Inc(cnt_first_cut);'),
    ])
    edit('Uci', [
        ('uses Classes, SysUtils, SyncObjs,', 'uses Classes, SysUtils, SyncObjs, uCost,'),
        ('  FStarted.SetEvent;', '  CostReset; FStarted.SetEvent;'),
        ('  ReportStop(totalNodes);\n  // A stop', '  SendLine(CostLine); ReportStop(totalNodes);\n  // A stop'),
    ])


def build(src, dest, profile):
    dest.mkdir(parents=True)
    for glob in ('*.pas', '*.dpr'):
        for file in src.glob(glob):
            shutil.copyfile(file, dest / file.name)
    if profile:
        instrument(dest)
    cmd = [str(FPC), '-B', '-Mdelphi', '-Rintel', '-O2', '-FU.', '-o' + EXE, 'booot_atomic.dpr']
    with (dest / 'build.log').open('wb') as log:
        subprocess.run(cmd, cwd=dest, stdout=log, stderr=subprocess.STDOUT, check=True)
    print(dest, sha(dest / EXE))


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def positions():
    # Original 16 FENs, without scores or weights from the historical profile.
    cases = Path(__file__).with_name('atomic_search_cost.fen').read_text().splitlines()
    for line in cases:
        name, fen = line.split(' ', 1)
        yield name, 'position fen ' + fen
    for ply in (22, 35, 44, 65):
        yield f'game_{ply}', ' '.join(GAME.split()[:3+ply])
    for name, fen in [
            ('castle', 'r3k2r/ppp2ppp/8/8/8/8/PPP2PPP/R3K2R w KQkq - 0 1'),
            ('ep', '7k/8/2n1b3/2PpP3/8/8/8/K7 w - d6 0 1'),
            ('illegal_ep', '7k/8/4K3/3pP3/8/8/8/8 w - d6 0 1'),
            ('endgame', '7k/3p4/8/2B5/6r1/8/5P2/K7 w - - 0 1')]:
        yield name, 'position fen ' + fen


def counters(row):
    values = next(line for line in row['log'] if line.startswith('info string cost ')).split()[3:]
    keys = FIELDS + ['frequency', 'ticks'] + [name + suffix for name in TIMED for suffix in ('_calls', '_ticks')]
    return dict(zip(keys, map(int, values), strict=True))


def compare(paths, out, pairs):
    binaries = {p.name: p / EXE for p in paths}
    if len(binaries) != len(paths) or len(paths) < 2:
        raise ValueError('Specify at least two builds with distinct names')
    if pairs < 0:
        raise ValueError('Pairs must be non-negative')
    out.mkdir(parents=True)
    (out / 'sha.json').write_text(json.dumps({str(p): sha(p) for p in [NET, *binaries.values()]}, indent=2))
    totals = {key: Counter() for key in binaries}
    depths = [(name, pos, 5) for name, pos in positions()]
    if pairs:
        depths = [('start', START, 8), ('game_65', GAME, 9)]
    for name, pos, depth in depths:
        records, expected = [], None
        for i in (range(-1, pairs) if pairs else [0]):
            pair = {}
            for key in (list(binaries) if i % 2 == 0 else list(reversed(binaries))):
                row = run(binaries[key], pos, f'go depth {depth}')
                pair[key] = row
                trace = list(iterations(row))
                lines = replay(pos, row)
                if not trace or trace[-1][0] != depth:
                    raise ValueError((name, key, trace))
                if expected is None:
                    expected = (trace, lines)
                if (trace, lines) != expected:
                    (out / 'divergence.json').write_text(json.dumps(pair, indent=2))
                    raise ValueError((name, key, expected, trace, lines))
                if any(x.startswith('info string cost ') for x in row['log']):
                    if pairs:
                        raise ValueError('Do not benchmark instrumented builds')
                    counts = counters(row)
                    assert counts['nodes'] == trace[-1][3]
                    freq = counts.pop('frequency')
                    totals[key].update(counts)
                    totals[key]['frequency'] = freq
            if i >= 0:
                records.append(pair)
        (out / (name + '.json')).write_text(json.dumps(records, indent=2))
        if pairs:
            base = paths[0].name
            for key in binaries:
                ratios = [100 * (r[key]['elapsed_ms'] / r[base]['elapsed_ms'] - 1) for r in records]
                print(name, key, statistics.median(r[key]['elapsed_ms'] for r in records),
                      round(statistics.median(ratios), 2), [round(x, 2) for x in ratios], flush=True)
    print(len(depths), 'positions matched')
    (out / 'totals.json').write_text(json.dumps(totals, indent=2))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('out', type=Path)
    parser.add_argument('--src', type=Path, default=SRC)
    parser.add_argument('--profile', action='store_true')
    parser.add_argument('--compare', type=Path, nargs='+')
    parser.add_argument('--pairs', type=int, default=0)
    args = parser.parse_args()
    if args.compare:
        compare(args.compare, args.out, args.pairs)
    else:
        build(args.src, args.out, args.profile)
