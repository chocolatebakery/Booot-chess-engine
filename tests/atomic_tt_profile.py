"""TT-1. Classify real positive-depth probes in a separate, one-thread build."""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
import shutil

from atomic_search_cost import EXE, NET, SRC, build, iterations, positions, replay, run, sha


REASONS = ('history', 'rule50', 'config', 'deeper', 'shallower', 'bound', 'move_only')
FIELDS = ('hits', 'exact', 'lower', 'upper', 'move', 'searched', 'first', 'cut', 'first_cut',
          'same_suffix', 'empty_suffix', 'deep_exact', 'deep_lower', 'deep_upper', 'deep_mate')


def instrument(dest):
    dest.mkdir(parents=True)
    for glob in ('*.pas', '*.dpr'):
        for path in SRC.glob(glob):
            shutil.copyfile(path, dest / path.name)

    def replace(text, old, new):
        if text.count(old) != 1:
            raise ValueError(f'Unexpected marker {old}')
        return text.replace(old, new)

    path = dest / 'uAtomicSearchAdvanced.pas'
    s = path.read_text(encoding='utf-8-sig')
    # Copy the actual option checks and bound predicate. The real probe below
    # still decides whether to cut. Assert agreement at every measured node.
    config = s[s.index('(entry^.Quiescence <>'):s.index(' then Exit;\n  if (entry^.Depth <> depth)')]
    bound = s[s.index('(entry^.Bound = 1) or'):s.index(';\n  if Result and (entry^.ScoreAge')]
    marker = 'function ProbeScore('
    s = replace(s, '\nimplementation\n', '''
procedure TTReset;
function TTReport: string;
implementation
''')
    s = replace(s, marker, f'''
type TTTCounts = array[0..14] of Int64;
var TTCounts: array[0..127] of TTTCounts;
    TTProbes, TTMisses: Int64;
    Suffix: array of QWord;

// Shadow data only. Do not change entry size, table capacity or search decisions.
function SuffixHash(const state: TAdvancedState; halfmoves: integer): QWord;
var first, i: integer;
begin
  first := state.HistoryLength - halfmoves;
  if first < 0 then first := 0;
  Result := QWord($CBF29CE484222325);
  for i := first to state.HistoryLength - 1 do
    Result := NextHistoryHash(Result, state.History[i]);
end;

procedure TTReset;
begin
  FillChar(TTCounts, SizeOf(TTCounts), 0);
  TTProbes := 0;
  TTMisses := 0;
  SetLength(Suffix, 0);
end;

function TTReport: string;
var i, j: integer;
begin
  Result := 'info string tt1 ' + IntToStr(TTProbes) + ' ' + IntToStr(TTMisses);
  for i := 0 to High(TTCounts) do
    if TTCounts[i, 0] > 0 then
    begin
      Result := Result + ' ' + IntToStr(i);
      for j := 0 to High(TTTCounts) do
        Result := Result + ' ' + IntToStr(TTCounts[i, j]);
    end;
end;

procedure MeasureProbe(const board: TBoard; depth, ply, alpha, beta: integer;
  const state: TAdvancedState; out mask, storedMove: integer);
var index: SizeInt; entry: ^TAtomicMoveEntry; score: integer;
begin
  mask := -1;
  storedMove := 0;
  if (depth <= 0) or (state.MoveTable = nil) or (state.Net = nil) then Exit;
  if state.ReversibleTT and
     (ScoreHistoryHash(state, board.Rule50) <> SuffixHash(state, board.Rule50)) then
    raise Exception.Create('incremental history hash differs from replay');
  Inc(TTProbes);
  index := AtomicTTFindIndex(state.MoveTable, board.Key);
  if index < 0 then begin Inc(TTMisses); Exit; end;
  entry := @state.MoveTable^.Entries[index];
  mask := 0;
  if entry^.Bound = 0 then mask := 64
  else
  begin
    if entry^.HistoryHash <> ScoreHistoryHash(state, board.Rule50) then Inc(mask, 1);
    if entry^.Rule50 <> board.Rule50 then Inc(mask, 2);
    if {config} then Inc(mask, 4);
    score := FromTableScore(entry^.Score, ply);
    if entry^.Depth > depth then
    begin
      if (beta - alpha <> 1) or (board.Rule50 >= 90) or
         ((entry^.Bound = 1) and not (state.MoveTable^.Deeper in [dtExact, dtAll])) or
         ((entry^.Bound <> 1) and not (state.MoveTable^.Deeper in [dtBounds, dtAll])) or
         ((Abs(entry^.Score) >= AtomicMateScore - AtomicSearchMaxPly) and
          (Abs(score) < AtomicMateScore - AtomicSearchMaxPly)) then Inc(mask, 8);
    end;
    if (entry^.Depth = depth) and (entry^.ScoreAge <> state.MoveTable^.Age) and
       ((beta - alpha <> 1) or (board.Rule50 >= 90) or
        ((Abs(entry^.Score) >= AtomicMateScore - AtomicSearchMaxPly) and
         (Abs(score) < AtomicMateScore - AtomicSearchMaxPly))) then Inc(mask, 8);
    if entry^.Depth < depth then Inc(mask, 16);
    if not ({bound}) then Inc(mask, 32);
  end;
  Inc(TTCounts[mask, 0]);
  if (mask = 1) and (Suffix[index] = SuffixHash(state, board.Rule50)) then
  begin
    Inc(TTCounts[mask, 9]);
    if board.Rule50 = 0 then Inc(TTCounts[mask, 10]);
  end;
  if mask = 0 then
  begin
    Inc(TTCounts[mask, entry^.Bound]);
    if entry^.Depth > depth then
    begin
      Inc(TTCounts[mask, 10 + entry^.Bound]);
      if Abs(score) >= AtomicMateScore - AtomicSearchMaxPly then Inc(TTCounts[mask, 14]);
    end;
  end
  else if entry^.Move <> 0 then
  begin
    storedMove := entry^.Move;
    Inc(TTCounts[mask, 4]);
  end;
end;

''' + marker)
    s = replace(s, '  entry^.HistoryHash := ScoreHistoryHash(state, board.Rule50);', '''
  if Length(Suffix) <> Length(state.MoveTable^.Entries) then
    SetLength(Suffix, Length(state.MoveTable^.Entries));
  Suffix[index] := SuffixHash(state, board.Rule50);
  entry^.HistoryHash := ScoreHistoryHash(state, board.Rule50);''')
    s = replace(s, '    defend, hasWin,', '    mask, storedMove: integer;\n    defend, hasWin,')
    s = replace(s, '  if ProbeScore(board, depth, ply, alpha, beta, state, value) then Exit(value);',
                '''  MeasureProbe(board, depth, ply, alpha, beta, state, mask, storedMove);
  if ProbeScore(board, depth, ply, alpha, beta, state, value) then
  begin
    if mask <> 0 then raise Exception.Create('unexpected TT cutoff');
    Exit(value);
  end;
  if mask = 0 then raise Exception.Create('missing TT cutoff');''')
    marker = '    if value > Result then begin Result := value; bestMove := move; end;'
    s = replace(s, marker, '''
    if (storedMove <> 0) and (move = storedMove) then
    begin
      Inc(TTCounts[mask, 5]);
      if searched = 1 then Inc(TTCounts[mask, 6]);
      if value >= beta then
      begin
        Inc(TTCounts[mask, 7]);
        if searched = 1 then Inc(TTCounts[mask, 8]);
      end;
    end;
''' + marker)
    path.write_text(s, encoding='utf8')
    path = dest / 'uAtomicUci.pas'
    s = path.read_text(encoding='utf-8-sig')
    s = replace(s, '  FStarted.SetEvent;', '  TTReset; FStarted.SetEvent;')
    s = replace(s, '  ReportStop(totalNodes);\n  // A stop',
                '  SendLine(TTReport); ReportStop(totalNodes);\n  // A stop')
    path.write_text(s, encoding='utf8')


def parse(row):
    report, = [line for line in row['log'] if line.startswith('info string tt1 ')]
    probes, misses, *values = map(int, report.split()[3:])
    buckets = {}
    while values:
        width = 1 + len(FIELDS)
        mask, *fields = values[:width]
        values = values[width:]
        name = '+'.join(k for i, k in enumerate(REASONS) if mask & (1 << i)) or 'accepted'
        buckets[name] = dict(zip(FIELDS, fields, strict=True))
    if sum(c['hits'] for c in buckets.values()) + misses != probes:
        raise ValueError(report)
    return dict(probes=probes, misses=misses, buckets=buckets)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('release', type=Path)
    parser.add_argument('out', type=Path)
    parser.add_argument('--depth', type=int, default=6)
    parser.add_argument('--reversible', action='store_true')
    parser.add_argument('--deeper', choices=('off', 'exact', 'bounds', 'all'), default='off')
    parser.add_argument('--no-lmr', action='store_true')
    parser.add_argument('--lmp', action='store_true')
    parser.add_argument('--fp', action='store_true')
    parser.add_argument('--delta', action='store_true')
    args = parser.parse_args()
    options = dict(ReversibleTT=str(args.reversible).lower(), DeeperTT=args.deeper,
                   BlastWin='false', BoootTTMove='false')
    if args.lmp:
        options['LateMovePruning'] = 'on'
    if args.delta:
        options['DeltaPruning'] = 'on'
    if args.fp:
        options['FutilityPruning'] = 'on'
    if args.no_lmr:
        options['LMR'] = 'false'
    out = args.out.resolve()
    out.mkdir(parents=True)
    instrument(out/'source')
    build(out/'source', out/'profile', False)
    profile = out/'profile'/EXE
    rows = {}
    buckets = defaultdict(Counter)
    totals = Counter()
    for name, pos in positions():
        results = []
        for engine in (args.release, profile):
            row = run(engine, pos, f'go depth {args.depth}', options=options)
            if args.delta and 'option name DeltaPruning type combo default off var off var audit var on' not in row['log']:
                raise ValueError('Expected DeltaPruning support')
            if args.fp and 'option name FutilityPruning type combo default off var off var audit var on' not in row['log']:
                raise ValueError('Expected FutilityPruning support')
            if args.lmp and 'option name LateMovePruning type combo default off var off var audit var on' not in row['log']:
                raise ValueError('Expected LateMovePruning support')
            if not any(line.startswith('option name ReversibleTT type check default ') for line in row['log']):
                raise ValueError('Expected ReversibleTT support')
            if 'option name DeeperTT type combo default off var off var exact var bounds var all' not in row['log']:
                raise ValueError('Expected DeeperTT support')
            it = list(iterations(row))
            if not it or it[-1][0] != args.depth:
                raise ValueError(f'{name} did not finish')
            results.append((row['bestmove'], it, replay(pos, row)))
        if results[0] != results[1]:
            raise ValueError(f'{name} changed: {results}')
        data = parse(row)
        rows[name] = dict(position=pos, search=results[0], **data)
        totals.update(probes=data['probes'], misses=data['misses'], nodes=it[-1][3])
        for key, counts in data['buckets'].items():
            buckets[key].update(counts)
    summary = dict(options=options, depth=args.depth, positions=len(rows), **totals, buckets=buckets,
                   sha256={str(p):sha(p) for p in (NET, args.release, profile, Path(__file__))})
    (out/'report.json').write_text(json.dumps(dict(summary=summary, rows=rows), indent=2))
    print(json.dumps(summary))


if __name__ == '__main__':
    main()
