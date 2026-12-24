program test_shared_tt;

{$IFDEF FPC}{$mode delphi}{$ENDIF}

uses {$IFDEF UNIX}cthreads,{$ENDIF} SysUtils, uBoard, uAtomicBoard,
  uAtomicNNUE, uAtomicOutcome, uAtomicSearch, uAtomicSearchAdvanced, uAtomicSMP;

const Initial = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
var board, child: TBoard; root, i, count: integer; moves: TMoveList;
    undo: TAtomicUndo; net, other: PAtomicNetwork; error: string;
    shared: TAtomicSharedTT; table: PAtomicMoveTable; ctx: TSMPContext;
    fixture, entry: TAtomicMoveEntry; index: SizeInt; r: TAtomicSearchResult;

procedure Require(ok: boolean; const reason: string);
begin
  if not ok then raise Exception.Create(reason);
end;

function Solve(depth, alpha, beta: integer; network: PAtomicNetwork): TAtomicSearchResult;
begin
  AtomicTTClear(table);
  ctx.ScoreCuts := 0;
  Result := AtomicAdvancedSearch(board, depth, 0, [], nil, nil, network, nil, nil,
    true, [root], false, true, table, 0, alpha, false, nil, false, nil,
    false, nil, false, nil, false, false, false, nil, nil, false, beta, false, false,
    nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, @ctx, shared);
  Require(Result.Complete and (Result.Move = root), 'forced root');
end;

// The forced root window [0,1] gives a child window [-1,0].
procedure Check(const name: string; hit: boolean; writer: integer = 1);
begin
  Require(shared.Publish(entry, writer), name + ' publish');
  r := Solve(2, 0, 1, net);
  Require((r.Nodes = 1) = hit, name + ' node count');
  Require(ctx.ScoreCuts = Ord(hit), name + ' cuts');
  if hit then Require(r.Score = -entry.Score, name + ' score');
end;

begin
  New(net);
  New(other);
  Require(AtomicNNLoad(ParamStr(1), net^, error), error);
  other^ := net^;
  SetBoard(Initial, board);
  AtomicRefresh(board);
  count := AtomicLegalMoves(board, moves);
  for i := 0 to count - 1 do
    if StringMove(moves[i].move) = 'g1f3' then root := moves[i].move;
  Require(root <> 0, 'g1f3');
  child := board;
  AtomicMakeMove(root, child, undo);
  ctx.Hints := TSMPHints.Create;
  table := AtomicTTCreateBytes(1024 * 1024);
  // One shared slot forces every key to collide.
  shared := TAtomicSharedTT.Create(SizeOf(TAtomicMoveEntry), net);
  try
    r := Solve(2, -30000, 30000, net);
    index := AtomicTTFindIndex(table, child.Key);
    Require(index >= 0, 'child score');
    fixture := table^.Entries[index];
    Require((fixture.Depth = 1) and (fixture.Bound = 1), 'exact fixture');
    entry := fixture;
    Check('exact', true);
    Check('own score', false, ctx.Index);
    entry.Bound := 2;
    entry.Score := 0;
    Check('lower at beta', true);
    entry.Score := -1;
    Check('lower too low', false);
    entry.Bound := 3;
    Check('upper at alpha', true);
    entry.Score := 0;
    Check('upper too high', false);
    entry := fixture;
    entry.Depth := 2;
    Check('different depth', false);
    Require(shared.Publish(entry, 1), 'depth two');
    r := Solve(3, 0, 1, net);
    Require((ctx.ScoreCuts = 1) and (r.Nodes = 1), 'depth two hit');
    entry.Depth := 3;
    Require(not shared.Publish(entry, 1), 'depth three');
    entry.Depth := 0;
    Require(not shared.Publish(entry, 1), 'qsearch');
    entry := fixture;
    entry.HistoryHash := entry.HistoryHash xor 1;
    Check('repetition', false);
    entry := fixture;
    entry.Rule50 := 2;
    Check('rule50', false);
    entry.Rule50 := 90;
    Require(not shared.Publish(entry, 1), 'near draw');
    entry := fixture;
    entry.LMR := not entry.LMR;
    Check('settings', false);
    entry := fixture;
    entry.Key := entry.Key xor 1;
    Check('collision', false);
    entry := fixture;
    entry.Score := AtomicMateScore - AtomicSearchMaxPly;
    Require(not shared.Publish(entry, 1), 'positive mate');
    entry.Score := -entry.Score;
    Require(not shared.Publish(entry, 1), 'negative mate');
    Require(shared.Publish(fixture, 1), 'PV fixture');
    r := Solve(2, -30000, 30000, net);
    Require((ctx.ScoreCuts = 0) and (r.Nodes > 1), 'full window');
    Require(shared.Publish(fixture, 1), 'network fixture');
    r := Solve(2, 0, 1, other);
    Require((ctx.ScoreCuts = 0) and (r.Nodes > 1), 'different evaluator');
  finally
    shared.Free;
    AtomicTTFree(table);
    ctx.Hints.Free;
    Dispose(other);
    Dispose(net);
  end;
  Writeln('Shared TT policy OK');
end.
