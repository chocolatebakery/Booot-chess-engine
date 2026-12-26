program test_deeper_tt;
{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

uses SysUtils, uBoard, uBitBoards, uAtomicBoard, uAtomicOutcome, uAtomicNNUE,
  uAtomicSearch, uAtomicSearchAdvanced;

const Initial = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
      Infinity = AtomicMateScore + 1;
var board: TBoard; net: PAtomicNetwork; table: PAtomicMoveTable;
    rootMove: integer; childKey: Int64; error: string;
    pv: TAtomicPVTable; mdp: TAtomicMatePruning; rfp: TAtomicRFP;

procedure Require(ok: boolean; const reason: string);
begin
  if not ok then raise Exception.Create(reason);
end;

procedure ForceMove(const name: string);
var child: TBoard; moves: TMoveList; i, n: integer; undo: TAtomicUndo;
begin
  n := AtomicLegalMoves(board, moves);
  for i := 0 to n - 1 do
    if StringMove(moves[i].move) = name then
    begin
      rootMove := moves[i].move;
      child := board;
      AtomicMakeMove(rootMove, child, undo);
      childKey := child.Key;
      Exit;
    end;
  raise Exception.Create('illegal root move ' + name);
end;

function Solve(depth, alpha, beta: integer): TAtomicSearchResult;
var saved: TBoard;
begin
  saved := board;
  Result := AtomicAdvancedSearch(board, depth, 0, [], nil, nil, net, nil, nil,
    true, [rootMove], false, true, table, 0, alpha, false, nil, false, nil,
    false, nil, false, nil, false, false, false, nil, nil, false, beta, false, false, @pv, nil, @mdp, @rfp);
  Require(Result.Complete and (Result.Move = rootMove), 'root restriction');
  Require(CompareMem(@saved, @board, SizeOf(board)), 'undo');
end;

procedure CheckPolicy(mode: TAtomicDeeperTT; grouped: boolean);
var index: SizeInt; original, entry: TAtomicMoveEntry; r: TAtomicSearchResult;
    exact, bounds: boolean;

  // The forced root window [0,1] probes the child at [-1,0].
  // A cut returns after one node. Otherwise at least one reply is searched.
  procedure Check(const name: string; hit: boolean; expected: integer = 0);
  begin
    table^.Entries[index] := entry;
    r := Solve(2, 0, 1);
    Require((r.Nodes = 1) = hit, name + ' cutoff');
    if hit then Require(r.Score = expected, name + ' score');
  end;

begin
  SetBoard(Initial, board);
  AtomicRefresh(board);
  ForceMove('g1f3');
  table := AtomicTTCreateBytes(1024 * 1024, grouped, false, mode);
  r := Solve(3, -Infinity, Infinity);
  index := AtomicTTFindIndex(table, childKey);
  Require(index >= 0, 'missing TT fixture');
  original := table^.Entries[index];
  Require((original.Depth = 2) and (original.Bound = 1), 'exact fixture');
  exact := mode in [dtExact, dtAll];
  bounds := mode in [dtBounds, dtAll];
  entry := original;
  Check('real deeper score', exact, -original.Score);
  entry.Score := 1234;
  entry.Depth := 1;
  Check('same depth', true, -1234);
  entry.Depth := 0;
  Check('shallower', false);
  entry.Depth := 2;
  entry.Bound := 2;
  entry.Score := 0;
  Check('lower at beta', bounds, 0);
  entry.Score := -1;
  Check('lower below beta', false);
  entry.Bound := 3;
  Check('upper at alpha', bounds, 1);
  entry.Score := 0;
  Check('upper above alpha', false);
  entry.Bound := 0;
  Check('move only', false);
  entry := original;
  entry.Score := AtomicMateScore - 3;
  Check('winning mate', exact, -AtomicMateScore + 4);
  entry.Score := -AtomicMateScore + 2;
  Check('losing mate', exact, AtomicMateScore - 3);
  entry.Score := AtomicMateScore - AtomicSearchMaxPly;
  Check('mate outside representable range', false);
  entry := original;
  entry.HistoryHash := entry.HistoryHash xor 1;
  Check('history mismatch', false);
  entry := original;
  entry.LMR := true;
  Check('search configuration', false);
  entry := original;
  entry.Rule50 := 89;
  Check('clock mismatch', false);
  board.Rule50 := 88;
  Check('before Rule50 guard', exact, -entry.Score);
  board.Rule50 := 89;
  entry.Rule50 := 90;
  Check('Rule50 guard', false);
  board.Rule50 := 99;
  entry.Rule50 := 100;
  entry.Score := 1234;
  Check('terminal draw first', true, 0);
  board.Rule50 := 0;
  table^.Entries[index] := original;
  r := Solve(2, -Infinity, Infinity);
  Require((r.Nodes > 1) and (r.PV.Count >= 2), 'full window must build PV');
  AtomicTTFree(table);
end;

procedure CheckNetworkSwitch(grouped: boolean);
var first, other: PAtomicNetwork; r: TAtomicSearchResult; index: SizeInt;
begin
  SetBoard(Initial, board);
  AtomicRefresh(board);
  ForceMove('g1f3');
  table := AtomicTTCreateBytes(1024 * 1024, grouped);
  first := net;
  New(other);
  other^ := first^;
  r := Solve(2, -Infinity, Infinity);
  index := AtomicTTFindIndex(table, childKey);
  Require((index >= 0) and (table^.Network = first), 'bind first network');
  table^.Entries[index].Score := 12345;
  net := other;
  r := Solve(2, 0, 1);
  Require((r.Nodes > 1) and (table^.Network = other), 'reject previous network');
  net := first;
  r := Solve(2, 0, 1);
  Require((r.Nodes > 1) and (table^.Network = first), 'rebind first network');
  AtomicTTFree(table);
  Dispose(other);
end;

procedure CheckPersistence;
var i: integer; index: SizeInt; r: TAtomicSearchResult; entry: TAtomicMoveEntry;
begin
  SetBoard(Initial, board);
  AtomicRefresh(board);
  ForceMove('g1f3');
  table := AtomicTTCreateBytes(1024 * 1024);
  AtomicTTNewSearch(table);
  r := Solve(2, -Infinity, Infinity);
  index := AtomicTTFindIndex(table, childKey);
  Require(index >= 0, 'persistent fixture');
  AtomicTTNewSearch(table);
  Require(AtomicTTFindIndex(table, childKey) = index, 'old move');
  entry := table^.Entries[index];
  Require((entry.Age = 2) and (entry.ScoreAge = 1), 'move refresh preserves score age');
  r := Solve(2, 0, 1);
  Require((r.Nodes = 1) and (r.Score = -entry.Score) and
    (table^.ReusedScores = 1), 'old exact score in null window');
  r := Solve(2, -Infinity, Infinity);
  Require((r.Nodes > 1) and (r.PV.Count >= 2), 'old exact score in PV');
  entry.HistoryHash := entry.HistoryHash xor 1;
  table^.Entries[index] := entry;
  r := Solve(2, 0, 1);
  Require(r.Nodes > 1, 'old score with different history');
  entry.HistoryHash := entry.HistoryHash xor 1;
  board.Rule50 := 89;
  entry.Rule50 := 90;
  table^.Entries[index] := entry;
  r := Solve(2, 0, 1);
  Require(r.Nodes > 1, 'old score near draw');
  for i := 3 to 256 do AtomicTTNewSearch(table);
  Require((table^.Age = 1) and (AtomicTTFindIndex(table, childKey) < 0) and
    (table^.ReusedEntries = 0) and (table^.ReusedScores = 0), 'generation wrap');
  AtomicTTFree(table);
  Writeln('Persistent TT OK, entry bytes ', SizeOf(TAtomicMoveEntry));
end;

procedure RealMate;
var undo: TAtomicUndo; index: SizeInt; r: TAtomicSearchResult; parent: TBoard;
begin
  SetBoard(Initial, board);
  AtomicRefresh(board);
  Require(AtomicTryUciMove('g1f3', board, undo) and AtomicTryUciMove('a7a6', board, undo), 'mate setup');
  parent := board;
  Require(AtomicTryUciMove('f3g5', board, undo), 'mate threat');
  ForceMove('a6a5');
  table := AtomicTTCreateBytes(1024 * 1024, false, true, dtAll);
  r := Solve(3, -Infinity, Infinity);
  Require((r.Score = -AtomicMateScore + 2) and (r.PV.Count = 2) and
    (StringMove(r.PV.Moves[1]) = 'g5f7'), 'winning explosion');
  index := AtomicTTFindIndex(table, childKey);
  Require((index >= 0) and (table^.Entries[index].Score = AtomicMateScore - 1),
    'stored mate relative to child');
  r := Solve(2, 0, 1);
  Require((r.Nodes = 1) and (r.Score = -AtomicMateScore + 2), 'cached mate distance');
  // A second search reaches the stored child at ply 2 instead of ply 1.
  // The earlier root move a6a5 leads the ordering and resets Rule50.
  board := parent;
  ForceMove('f3g5');
  r := Solve(3, AtomicMateScore - 3, AtomicMateScore - 2);
  Require((r.Nodes = 2) and (r.Score = AtomicMateScore - 3), 'mate re-based at ply 2');
  AtomicTTFree(table);
end;

procedure CheckMateWindows;
var r: TAtomicSearchResult; index: SizeInt;
begin
  SetBoard(Initial, board);
  AtomicRefresh(board);
  ForceMove('g1f3');
  table := AtomicTTCreateBytes(1024 * 1024);
  mdp.Measure := true;
  mdp.Enabled := false;
  r := Solve(2, AtomicMateScore - 1, AtomicMateScore);
  Require((mdp.LowerCuts = 1) and (r.Nodes > 1), 'observe without pruning');
  AtomicTTClear(table);
  mdp.Enabled := true;
  r := Solve(2, AtomicMateScore - 1, AtomicMateScore);
  Require((r.Nodes = 1) and (r.Score = AtomicMateScore - 1) and
    (mdp.LowerCuts = 2) and (r.PV.Count = 0), 'lower mate limit');
  r := Solve(2, -AtomicMateScore, -AtomicMateScore + 1);
  Require((r.Nodes = 1) and (r.Score = -AtomicMateScore + 1) and
    (mdp.UpperCuts = 1) and (r.PV.Count = 0), 'upper mate limit');
  Require(AtomicTTFindIndex(table, childKey) < 0, 'no fabricated score on cutoff');
  r := Solve(2, AtomicMateScore - 2, AtomicMateScore - 1);
  Require(r.Nodes > 1, 'open window just inside limit');
  board.Rule50 := 99;
  r := Solve(2, AtomicMateScore - 1, AtomicMateScore);
  Require((r.Score = 0) and (mdp.LowerCuts = 2), 'draw before pruning');
  AtomicTTFree(table);

  // White mates in three plies. The stored black child has a negative
  // score relative to that child, including when reused across searches.
  SetBoard('rnbqkb1r/pp1pp1pp/2p4n/8/3P4/2N5/PPP1PPPP/R1BQKB1R w KQkq - 0 5', board);
  AtomicRefresh(board);
  ForceMove('c1g5');
  table := AtomicTTCreateBytes(1024 * 1024);
  AtomicTTNewSearch(table);
  r := Solve(3, -Infinity, Infinity);
  Require((r.Score = AtomicMateScore - 3) and (r.PV.Count = 3), 'positive root mate');
  index := AtomicTTFindIndex(table, childKey);
  Require((index >= 0) and table^.Entries[index].MatePruning and
    (table^.Entries[index].Score = -AtomicMateScore + 2), 'negative mate in TT');
  AtomicTTNewSearch(table);
  r := Solve(3, 0, 1);
  Require((r.Nodes = 1) and (r.Score = AtomicMateScore - 3) and
    (table^.ReusedScores = 1), 'old negative mate distance');
  mdp.Enabled := false;
  r := Solve(3, 0, 1);
  Require(r.Nodes > 1, 'pruning mode must match even with direct API reuse');
  AtomicTTFree(table);
end;

procedure CheckReverseFutility;
var r: TAtomicSearchResult; i: SizeInt; child: TBoard; undo: TAtomicUndo;
    acc: TAtomicAccumulator; expected: integer;

  procedure ProtectedNode(const name: string; alpha: integer = 4000);
  begin
    FillChar(rfp.ByDepth, SizeOf(rfp.ByDepth), 0);
    r := Solve(2, alpha, alpha + 1);
    Require((r.Nodes > 1) and (rfp.ByDepth[1].Candidates = 0), name);
  end;

begin
  table := nil;
  mdp.Enabled := false;
  SetBoard(Initial, board);
  AtomicRefresh(board);
  ForceMove('g1f3');
  child := board;
  AtomicMakeMove(rootMove, child, undo);
  AtomicNNRefresh(net^, child, acc);
  expected := -AtomicNNEvaluate(net^, child, acc);
  // A deliberately low beta in the child isolates the eligibility checks.
  rfp.Measure := true;
  r := Solve(2, 4000, 4001);
  Require((r.Nodes > 1) and (rfp.ByDepth[1].Candidates = 1) and
    (rfp.ByDepth[1].Verified = 1) and (rfp.ByDepth[1].Misses = 0), 'RFP shadow');
  rfp.Enabled := true;
  table := AtomicTTCreateBytes(1024 * 1024);
  r := Solve(2, 4000, 4001);
  Require((r.Nodes = 1) and (r.Score = expected) and (rfp.ByDepth[1].Candidates = 2)
    and (rfp.ByDepth[1].Verified = 1), 'RFP static return');
  Require(AtomicTTFindIndex(table, childKey) < 0, 'RFP stored an unsearched child');
  r := Solve(2, -Infinity, Infinity);
  i := AtomicTTFindIndex(table, childKey);
  Require((r.Nodes > 1) and (i >= 0) and table^.Entries[i].ReverseFutility and
    (table^.Entries[i].Move <> 0), 'RFP full window');
  table^.Entries[i].Bound := 0;
  ProtectedNode('RFP quiet hash move');
  table^.Entries[i].Bound := 1;
  table^.Entries[i].Score := 12345;
  table^.Entries[i].Move := 0;
  rfp.Enabled := false;
  r := Solve(2, 0, 1);
  Require(r.Nodes > 1, 'RFP score reused in another mode');
  AtomicTTFree(table);
  table := nil;
  rfp.Enabled := true;
  ProtectedNode('RFP below margin', expected + 79);
  r := Solve(2, expected + 80, expected + 81);
  Require((r.Nodes = 1) and (r.Score = expected), 'RFP at margin');
  ProtectedNode('RFP mate window', AtomicMateScore - 2);
  board.Rule50 := 89;
  ProtectedNode('RFP fifty move guard');
  board.Rule50 := 0;
  Require(AtomicTryUciMove('g1f3', board, undo) and AtomicTryUciMove('a7a6', board, undo), 'RFP setup');
  ForceMove('f3g5');
  ProtectedNode('RFP enemy explosion');
  Require(AtomicTryUciMove('f3g5', board, undo), 'RFP setup threat');
  ForceMove('a6a5');
  ProtectedNode('RFP winning capture');
  SetBoard('r3k2r/8/8/8/3p4/8/4P3/R3K2R w - - 0 1', board);
  AtomicRefresh(board);
  ForceMove('e2e4');
  ProtectedNode('RFP en passant');
  ForceMove('e2e3');
  ProtectedNode('RFP ordinary capture');
  SetBoard('r3k2r/8/8/8/8/8/2p5/R3K2R w - - 0 1', board);
  AtomicRefresh(board);
  ForceMove('e1f1');
  ProtectedNode('RFP promotion');
  SetBoard('r3k2r/8/8/8/8/8/3K4/1R4R1 w - - 0 1', board);
  AtomicRefresh(board);
  ForceMove('b1e1');
  ProtectedNode('RFP check');
  SetBoard('2b3k1/3p4/8/8/8/8/5P2/K3B3 w - - 4 3', board);
  AtomicRefresh(board);
  ForceMove('a1a2');
  ProtectedNode('RFP sparse ending');
  Writeln('Reverse futility pruning OK');
end;

var nmp: TAtomicNMP; passed: TBoard; stopCalls: integer;

function StopDuringPass(context: Pointer): boolean;
begin
  Inc(stopCalls);
  Result := stopCalls = 2;
  if not Result then Exit;
  Require((board.SideToMove = passed.SideToMove) and (board.EnPassSq = NonSq)
    and (board.Key = passed.Key) and (board.Rule50 = passed.Rule50)
    and (board.nullcnt = 0) and (board.CheckersBB = 0), 'wrong state inside null search');
end;

function SolveNull(depth, alpha, beta: integer; mode: TAtomicNMPMode;
  limit: Int64 = 0; stop: TAtomicSearchStop = nil): TAtomicSearchResult;
var saved: TBoard;
begin
  saved := board;
  FillChar(nmp, SizeOf(nmp), 0);
  nmp.Mode := mode;
  // A synthetic pass may lead to a position that appeared twice before.
  // Importing the real game history into the probe would yield a false draw.
  Result := AtomicAdvancedSearch(board, depth, limit, [passed.Key, passed.Key],
    nil, nil, net, stop, nil, true, [rootMove], false, true, table, 0, alpha,
    false, nil, false, nil, false, nil, false, nil, false, false, false, nil,
    nil, false, beta, false, false, @pv, nil, nil, nil, @nmp);
  Require(CompareMem(@saved, @board, SizeOf(board)), 'NMP undo');
end;

procedure CheckNullMove;
var r, baseline: TAtomicSearchResult; undo: TAtomicUndo; i: SizeInt;
    acc: TAtomicAccumulator; expected: integer;

  procedure ProtectedNode(const name: string; alpha: integer = 4000);
  begin
    r := SolveNull(4, alpha, alpha + 1, nmOn);
    Require(r.Complete and (nmp.Attempts = 0), name);
  end;

begin
  SetBoard(Initial, board);
  AtomicRefresh(board);
  ForceMove('e2e4');
  passed := board;
  AtomicMakeMove(rootMove, passed, undo);
  Require(passed.EnPassSq <> NonSq, 'missing EP target');
  passed.SideToMove := White;
  passed.EnPassSq := NonSq;
  AtomicRefresh(passed);
  AtomicNNRefresh(net^, passed, acc);
  expected := AtomicNNEvaluate(net^, passed, acc);
  Require(expected <> 0, 'use a non-draw fixture');
  table := AtomicTTCreateBytes(1024 * 1024);
  r := SolveNull(4, 4000, 4001, nmOn);
  Require(r.Complete and (r.Nodes = 2) and (r.Score = expected) and
    (nmp.Attempts = 1) and (nmp.Cutoffs = 1) and (nmp.ProbeNodes = 1)
    and (r.PV.Count = 0), 'NMP score, accumulator or repetition barrier');
  Require((AtomicTTFindIndex(table, childKey) < 0) and
    (AtomicTTFindIndex(table, passed.Key) < 0), 'null search polluted TT');
  r := SolveNull(13, 4000, 4001, nmOn, 1000);
  Require(r.Complete and (nmp.Attempts = 1) and (nmp.Rechecks = 1) and
    (nmp.Cutoffs = 1) and (nmp.ProbeNodes > 1), 'NMP deep verification');
  r := SolveNull(16, 4000, 4001, nmOn, 5000);
  Require(r.Complete and (nmp.Attempts = 1) and (nmp.Rechecks = 1) and
    (nmp.Cutoffs = 1) and (nmp.ProbeNodes > 4), 'NMP positive reduced depth');
  r := SolveNull(13, 4000, 4001, nmOn, 2);
  Require(not r.Complete and (r.Nodes = 2) and (nmp.Rechecks = 1)
    and (nmp.Cutoffs = 0), 'NMP aborted verification');
  r := SolveNull(4, 4000, 4001, nmOn, 1);
  Require(not r.Complete and (r.Nodes = 1) and (nmp.Attempts = 1)
    and (nmp.Cutoffs = 0), 'NMP aborted probe');
  stopCalls := 0;
  r := SolveNull(4, 4000, 4001, nmOn, 0, StopDuringPass);
  Require(not r.Complete and (stopCalls = 2) and (nmp.Attempts = 1), 'NMP stop');
  r := SolveNull(4, -Infinity, Infinity, nmOn);
  i := AtomicTTFindIndex(table, childKey);
  Require(r.Complete and (nmp.Attempts = 0) and (i >= 0)
    and table^.Entries[i].NullMove, 'NMP PV window');
  table^.Entries[i].Score := 12345;
  r := SolveNull(4, 0, 1, nmOff);
  Require((r.Nodes > 1) and (r.Score <> -12345), 'NMP TT mode mismatch');
  AtomicTTFree(table);
  baseline := SolveNull(4, 4000, 4001, nmOff);
  r := SolveNull(4, 4000, 4001, nmAudit);
  Require(r.Complete and (r.Score = baseline.Score) and
    (r.Nodes = baseline.Nodes + nmp.ProbeNodes) and (nmp.Verified = 1)
    and (nmp.Misses = 0), 'NMP audit changes search');
  ProtectedNode('NMP near mate', AtomicMateScore - 2);
  ForceMove('g1f3');
  board.Rule50 := 89;
  ProtectedNode('NMP near fifty-move draw');
  board.Rule50 := 0;
  Require(AtomicTryUciMove('g1f3', board, undo) and AtomicTryUciMove('a7a6', board, undo), 'NMP setup');
  ForceMove('f3g5');
  ProtectedNode('NMP under blast threat');
  Require(AtomicTryUciMove('f3g5', board, undo), 'NMP threat');
  ForceMove('a6a5');
  ProtectedNode('NMP immediate explosion');
  SetBoard('r3k2r/8/8/8/3p4/8/4P3/R3K2R w - - 0 1', board);
  AtomicRefresh(board);
  ForceMove('e2e4');
  ProtectedNode('NMP legal EP');
  SetBoard('r3k2r/8/8/8/8/8/2p5/R3K2R w - - 0 1', board);
  AtomicRefresh(board);
  ForceMove('e1f1');
  ProtectedNode('NMP promotion');
  SetBoard('r3k2r/8/8/8/8/8/3K4/1R4R1 w - - 0 1', board);
  AtomicRefresh(board);
  ForceMove('b1e1');
  ProtectedNode('NMP in check');
  SetBoard('r6r/8/8/4k3/8/4K3/8/R6R w - - 0 1', board);
  AtomicRefresh(board);
  ForceMove('e3e4');
  ProtectedNode('NMP adjacent kings');
  SetBoard('2b3k1/3p4/8/8/8/8/5P2/K3B3 w - - 4 3', board);
  AtomicRefresh(board);
  ForceMove('a1a2');
  ProtectedNode('NMP sparse ending');
  SetBoard('krb5/1p1p4/1B6/3P4/8/8/8/4K2R w - - 0 1', board);
  AtomicRefresh(board);
  ForceMove('e1f1');
  ProtectedNode('NMP single legal reply d7d6');
  SetBoard('krb5/1p1p4/1B1P3p/8/7P/8/8/4K2R b - - 0 1', board);
  AtomicRefresh(board);
  ForceMove('h6h5');
  r := SolveNull(4, 4000, 4001, nmOn);
  Require(r.Complete and (nmp.Attempts = 1) and (nmp.Cutoffs = 0),
    'NMP synthetic stalemate must not cut');
  Writeln('Null move pruning OK');
end;

var targetKey: Int64; visited: boolean;

function WatchLateMove(context: Pointer): boolean;
begin
  if board.Key = targetKey then visited := true;
  Result := false;
end;

procedure CheckQuietPruning(futility: boolean);
const
  // The play profile of OpenBench #24 protects only checks and moves that
  // threaten a blast. It prunes at depth one and does not generate replies.
  // Null windows below a protected node can therefore still have candidates.
  Guarded = {$IFDEF ATOMIC_GUARDED_PLAY}true{$ELSE}false{$ENDIF};
var stats: TAtomicQuietPruning; late, fp: PAtomicQuietPruning;
    tag: string; savedNet: PAtomicNetwork;
    history: TAtomicQuietHistory; undo: TAtomicUndo; i: SizeInt;
    r, baseline: TAtomicSearchResult; repeatKey: Int64;

  // Quiets protected only by the conservative profile.
  procedure RequireConservative(const reason: string);
  begin
    Require((visited = not Guarded) and (stats.Candidates > 0), tag + reason);
  end;

  // Make a selected quiet the last move in the list and observe whether
  // its child is actually entered. The large beta prevents early cutoffs.
  procedure Target(const first, last: string);
  var child: TBoard; dest, piece: integer;
  begin
    ForceMove(first);
    child := board;
    AtomicMakeMove(rootMove, child, undo);
    piece := child.Pos[Ord(last[1])-Ord('a')+8*(Ord(last[2])-Ord('1'))];
    dest := Ord(last[3])-Ord('a')+8*(Ord(last[4])-Ord('1'));
    FillChar(history, SizeOf(history), 0);
    history[piece, dest] := -8000;
    Require(AtomicTryUciMove(last, child, undo), tag + ' fixture ' + last);
    targetKey := child.Key;
    repeatKey := AtomicRepetitionKey(child);
  end;

  function Run(mode: TAtomicQuietPruningMode; const keys: array of Int64;
    depth: integer = 3; alpha: integer = -4001; beta: integer = -4000): TAtomicSearchResult;
  var saved: TBoard;
  begin
    saved := board;
    visited := false;
    FillChar(stats, SizeOf(stats), 0);
    stats.Mode := mode;
    Result := AtomicAdvancedSearch(board, depth, 0, keys, nil, nil, net, WatchLateMove, nil,
      true, [rootMove], false, true, table, 0, alpha, false, nil, true, @history,
      false, nil, false, nil, false, false, false, nil, nil, false, beta, false, false,
      @pv, nil, nil, nil, nil, late, fp);
    Require(Result.Complete and (Result.Move = rootMove), tag + ' root');
    Require(CompareMem(@saved, @board, SizeOf(board)), tag + ' board restoration');
  end;

begin
  late := nil;
  fp := nil;
  if futility then
  begin
    tag := 'FP';
    fp := @stats;
  end
  else
  begin
    tag := 'LMP';
    late := @stats;
  end;
  Require((AtomicBoootLMPLimit(2, false) = 4) and (AtomicBoootLMPLimit(2, true) = 9)
    and (AtomicBoootLMPLimit(3, false) = 7) and (AtomicBoootLMPLimit(3, true) = 14)
    and (AtomicBoootLMPLimit(16, true) = 0), 'Booot count thresholds');
  SetBoard(Initial, board);
  AtomicRefresh(board);
  table := nil;
  if futility then
  begin
    Require((AtomicBoootFutilityMargin(2, 2, false) = 200) and
      (AtomicBoootFutilityMargin(8, 2, false) = 600) and
      (AtomicBoootFutilityMargin(8, 2, true) = 0) and
      (AtomicBoootFutilityMargin(8, 64, true) = 360), 'Booot predicted depth');
    // A constant zero NNUE isolates the inclusive comparison with alpha.
    savedNet := net;
    New(net);
    FillChar(net^, SizeOf(net^), 0);
    Target('g1f3', 'b8c6');
    r := Run(lmOn, [], 3, -200, -199);
    Require(visited and (stats.Candidates = 0), 'FP just below margin');
    Target('g1f3', 'b8c6');
    r := Run(lmOn, [], 3, -201, -200);
    Require(not visited and (stats.Candidates > 0) and (r.Score = 0), 'FP at margin');
    Target('g1f3', 'b8c6');
    history[-Knight, c6] := 8000;
    r := Run(lmOn, [], 3, -201, -200);
    Require(visited and (stats.Candidates > 0), 'FP must keep first legal move');
    Dispose(net);
    net := savedNet;
  end;
  Target('g1f3', 'b8c6');
  baseline := Run(lmOff, []);
  Require(visited, tag + ' baseline');
  Target('g1f3', 'b8c6');
  r := Run(lmAudit, []);
  Require(visited and (r.Score = baseline.Score) and (r.Nodes = baseline.Nodes)
    and (stats.Candidates > 0) and (stats.Candidates = stats.Verified), tag + ' audit');
  Target('g1f3', 'b8c6');
  r := Run(lmOn, []);
  Require(not visited and (stats.Candidates > 0) and (stats.Verified = 0)
    and (r.Nodes < baseline.Nodes), 'ordinary late quiet');
  Target('g1f3', 'b8c6');
  r := Run(lmOn, [repeatKey, repeatKey]);
  RequireConservative(' repetition');
  Target('g1f3', 'b8c6');
  r := Run(lmOn, [], 2);
  Require((visited = not Guarded) and ((stats.Candidates > 0) = Guarded), tag + ' last ply');
  Target('g1f3', 'b8c6');
  r := Run(lmOn, [], 3, -Infinity, Infinity);
  Require(visited and (Guarded or (stats.Candidates = 0)), tag + ' PV window');
  Target('g1f3', 'b8c6');
  r := Run(lmOn, [], 3, -AtomicMateScore + 1, -AtomicMateScore + 2);
  Require(visited and (Guarded or (stats.Candidates = 0)), tag + ' mate window');
  Target('g1f3', 'e7e5');
  r := Run(lmOn, []);
  RequireConservative(' offered pawn');
  Require(AtomicTryUciMove('g1f3', board, undo) and AtomicTryUciMove('g8f6', board, undo), tag + ' setup');
  Target('a2a3', 'f6g4');
  r := Run(lmOn, []);
  Require(visited and (stats.Candidates > 0), tag + ' quiet blast threat');
  SetBoard(Initial, board);
  AtomicRefresh(board);
  Require(AtomicTryUciMove('g1f3', board, undo) and AtomicTryUciMove('a7a6', board, undo), tag + ' defence');
  Target('f3g5', 'f7f6');
  r := Run(lmOn, []);
  // The play profile may skip a defence, but only after another one has
  // held. A pruned node must never report the explosion as forced.
  Require(Abs(r.Score) < AtomicMateScore - AtomicSearchMaxPly, tag + ' false forced blast');
  Require((Guarded and (stats.Candidates > 0)) or (visited and (stats.Candidates = 0)), tag + ' blast defence');
  SetBoard('rnbqkbnr/ppp1pppp/8/3p4/5N2/8/PPPPPPPP/RNBQKB1R w KQkq - 0 1', board);
  AtomicRefresh(board);
  Target('h2h3', 'b8c6');
  r := Run(lmOn, []);
  RequireConservative(' collateral sacrifice via f4d5');
  SetBoard('rnbqkbnr/pppppppp/8/1P6/8/8/P1PPPPPP/RNBQKBNR w KQkq - 0 1', board);
  AtomicRefresh(board);
  Target('h2h3', 'c7c5');
  r := Run(lmOn, []);
  RequireConservative(' en passant via b5c6');
  SetBoard('rnbqkbnr/pppp1ppp/4p3/8/8/3P4/PPP1PPPP/RNBQKBNR w KQkq - 0 1', board);
  AtomicRefresh(board);
  Target('h2h3', 'f8b4');
  r := Run(lmOn, []);
  Require(visited and (stats.Candidates > 0), tag + ' quiet check');
  SetBoard(Initial, board);
  AtomicRefresh(board);
  Target('g1f3', 'b8c6');
  table := AtomicTTCreateBytes(1024 * 1024);
  r := Run(lmOn, []);
  i := AtomicTTFindIndex(table, childKey);
  Require((i >= 0) and (table^.Entries[i].LateMove = not futility) and
    (table^.Entries[i].Futility = futility), tag + ' mode stored');
  table^.Entries[i].Bound := 1;
  table^.Entries[i].Score := 12345;
  r := Run(lmOff, []);
  Require((r.Nodes > 1) and (r.Score <> -12345), tag + ' score isolation');
  AtomicTTFree(table);
  Writeln(tag, ' pruning OK');
end;

procedure CheckDeltaPruning;
const
  PairFen = '7k/8/6n1/1n6/3P4/P7/7P/1N2N2K w - - 0 1';
var savedNet: PAtomicNetwork; stats: TAtomicMovePruning;
    r, baseline: TAtomicSearchResult; index: SizeInt; protectedCount: integer;

  procedure Setup(const fen, uci: string);
  begin
    SetBoard(fen, board);
    AtomicRefresh(board);
    ForceMove(uci);
  end;

  // The forced root window is the negation of the desired qsearch window.
  function Run(mode: TAtomicMovePruningMode; alpha: integer; width: integer = 1;
    depth: integer = 1): TAtomicSearchResult;
  var saved: TBoard;
  begin
    saved := board;
    FillChar(stats, SizeOf(stats), 0);
    stats.Mode := mode;
    Result := AtomicAdvancedSearch(board, depth, 0, [], nil, nil, net, nil, nil,
      true, [rootMove], true, true, table, 0, -alpha-width, false, nil, false, nil,
      false, nil, false, nil, false, false, false, nil, nil, false, -alpha, false, false,
      @pv, nil, nil, nil, nil, nil, nil, @stats);
    Require(Result.Complete and (Result.Move = rootMove), 'delta root');
    Require(CompareMem(@saved, @board, SizeOf(board)), 'delta board restoration');
  end;

begin
  savedNet := net;
  New(net);
  FillChar(net^, SizeOf(net^), 0);
  table := nil;
  Setup(PairFen, 'h2h3');
  baseline := Run(lmOff, 80);
  r := Run(lmAudit, 80);
  Require((r.Nodes = baseline.Nodes) and (r.Score = baseline.Score) and
    (stats.Candidates = 1) and (stats.Verified = 1), 'delta audit');
  r := Run(lmOn, 79);
  Require((r.Nodes = baseline.Nodes) and (stats.Candidates = 0), 'delta below margin');
  r := Run(lmOn, 80);
  Require((r.Nodes = baseline.Nodes - 1) and (stats.Candidates = 1) and
    (stats.Verified = 0) and (r.Score = -80), 'delta margin and first capture');
  r := Run(lmOn, 80, 2);
  Require(stats.Candidates = 0, 'delta PV');
  r := Run(lmOn, AtomicMateScore - 3);
  Require(stats.Candidates = 0, 'delta mate window');

  // Same targets, one of them just moved. Exactly one of the two
  // otherwise identical orders should protect the second capture.
  Setup('7k/8/6n1/1n6/3P4/8/P7/1N2N2K w - - 0 1', 'a2a3');
  r := Run(lmOn, 80);
  protectedCount := Ord(stats.Candidates = 0);
  Setup('7k/8/6n1/1n6/8/P2P4/8/1N2N2K w - - 0 1', 'd3d4');
  r := Run(lmOn, 80);
  Require(protectedCount + Ord(stats.Candidates = 0) = 1, 'delta previous destination');
  Setup('7k/8/6n1/1n6/3N4/N7/7P/1N2N2K w - - 0 1', 'h2h3');
  r := Run(lmOn, 800);
  Require(stats.Candidates = 0, 'delta equal exchanges');

  // The knight loses 200 but vacates the e3-c5 diagonal for mate.
  Setup('8/1p1k2pp/2pPb3/p1K5/3n4/4b3/PPP2NPP/R5R1 w - - 0 24', 'g2g3');
  r := Run(lmOn, 800);
  Require(r.Score = -AtomicMateScore + 2, 'delta discovered mate');
  Setup(Initial, 'g1f3');
  table := AtomicTTCreateBytes(1024 * 1024);
  r := Run(lmOn, 80, 1, 2);
  index := AtomicTTFindIndex(table, childKey);
  Require((index >= 0) and table^.Entries[index].Delta, 'delta TT mode');
  table^.Entries[index].Bound := 1;
  table^.Entries[index].Score := 12345;
  r := Run(lmOff, 80, 1, 2);
  Require((r.Nodes > 1) and (r.Score <> -12345), 'delta TT score isolation');
  AtomicTTFree(table);
  Dispose(net);
  net := savedNet;
  Writeln('Delta pruning OK');
end;

procedure CheckBoootTTMove(grouped, enabled: boolean);
var index, rootIndex: SizeInt; entry: TAtomicMoveEntry;
    r, baseline: TAtomicSearchResult; candidate, i, count: integer;
    child: TBoard; undo: TAtomicUndo; moves: TMoveList; acc: TAtomicAccumulator;
begin
  SetBoard(Initial, board);
  AtomicRefresh(board);
  ForceMove('g1f3');
  // Solve shares these controls with the pruning fixtures. A static
  // cutoff would bypass the move loop in the lower-bound case.
  FillChar(rfp, SizeOf(rfp), 0);
  FillChar(mdp, SizeOf(mdp), 0);
  table := AtomicTTCreateBytes(1024 * 1024, grouped, false, dtOff, enabled);
  // A fresh upper bound has no alpha-improving move.
  r := Solve(2, -4001, -4000);
  index := AtomicTTFindIndex(table, childKey);
  Require(index >= 0, 'missing TT upper bound');
  entry := table^.Entries[index];
  Require((entry.Bound = 3) and (entry.Depth = 1) and (entry.Score = -r.Score)
    and ((entry.Move = 0) = enabled), 'TT upper bound and ordering move');
  rootIndex := AtomicTTFindIndex(table, board.Key);
  Require((rootIndex >= 0) and (table^.Entries[rootIndex].Move = rootMove), 'TT root move');
  r := Solve(2, -4001, -4000);
  Require(r.Nodes = 1, 'upper bound must still cut without a move');

  // Choose an existing suggestion distinct from the actual best reply.
  AtomicTTClear(table);
  baseline := Solve(2, -Infinity, Infinity);
  index := AtomicTTFindIndex(table, childKey);
  entry := table^.Entries[index];
  Require((entry.Bound = 1) and (entry.Move <> 0), 'TT exact move');
  child := board;
  AtomicMakeMove(rootMove, child, undo);
  count := AtomicLegalMoves(child, moves);
  candidate := 0;
  for i := 0 to count - 1 do
    if moves[i].move <> entry.Move then
    begin
      AtomicMakeMove(moves[i].move, child, undo);
      AtomicNNRefresh(net^, child, acc);
      if AtomicNNEvaluate(net^, child, acc) > baseline.Score then candidate := moves[i].move;
      AtomicUnmakeMove(child, undo);
      if candidate <> 0 then Break;
    end;
  Require(candidate <> 0, 'need an inferior reply');
  table^.Entries[index].Bound := 0;
  table^.Entries[index].Move := candidate;
  r := Solve(2, -4001, -4000);
  Require((r.Nodes > 1) and (table^.Entries[index].Bound = 3) and
    ((table^.Entries[index].Move = candidate) = enabled), 'TT same-key fail-low');
  AtomicTTClear(table);
  r := Solve(2, 4000, 4001);
  index := AtomicTTFindIndex(table, childKey);
  Require((index >= 0) and (table^.Entries[index].Bound = 2)
    and (table^.Entries[index].Move <> 0), 'TT cutoff move');
  if not grouped then
  begin
    table^.Entries[index].Key := childKey xor (Int64(1) shl 60);
    r := Solve(2, -4001, -4000);
    Require((table^.Entries[index].Key = childKey) and
      ((table^.Entries[index].Move = 0) = enabled), 'TT collision inherited move');
  end;
  AtomicTTFree(table);
end;

procedure CheckIIR;
var stats: TAtomicIIR; r, baseline: TAtomicSearchResult; index: SizeInt;
    undo: TAtomicUndo;

  function Run(mode: TAtomicMovePruningMode; depth: integer = 4;
    alpha: integer = -Infinity; beta: integer = Infinity; limit: integer = 0): TAtomicSearchResult;
  var saved: TBoard;
  begin
    saved := board;
    FillChar(stats, SizeOf(stats), 0);
    stats.Mode := mode;
    Result := AtomicAdvancedSearch(board, depth, limit, [], nil, nil, net, nil, nil,
      true, [rootMove], true, true, table, 0, alpha, false, nil, false, nil,
      false, nil, false, nil, false, false, false, nil, nil, false, beta, false, false,
      @pv, nil, nil, nil, nil, nil, nil, nil, nil, @stats);
    Require(CompareMem(@saved, @board, SizeOf(board)), 'IIR board restoration');
    if limit = 0 then Require(Result.Complete and (Result.Move = rootMove), 'IIR root')
    else Require(not Result.Complete and (Result.Nodes = limit), 'IIR node limit');
  end;

  procedure Guard(const fen, uci: string);
  begin
    SetBoard(fen, board);
    AtomicRefresh(board);
    ForceMove(uci);
    AtomicTTClear(table);
    r := Run(lmOn, 4, -Infinity, Infinity, 1);
    Require((stats.PVNodes = 1) and (stats.ProtectedNodes = 1)
      and (stats.Reduced = 0), 'IIR guard ' + uci + ' ' + fen);
  end;

begin
  SetBoard(Initial, board);
  AtomicRefresh(board);
  ForceMove('g1f3');
  table := AtomicTTCreateBytes(1024 * 1024);
  baseline := Run(lmOff);
  AtomicTTClear(table);
  r := Run(lmAudit);
  Require((r.Nodes = baseline.Nodes) and (r.Score = baseline.Score) and
    (stats.PVNodes = 1) and (stats.ProtectedNodes = 0) and (stats.Reduced = 0),
    'IIR audit changed the tree');
  // The score is incompatible with IIR, but its move still guides the search.
  r := Run(lmOn);
  Require((r.Nodes > 1) and (stats.PVNodes = 0) and (stats.Reduced = 0), 'IIR TT move');
  AtomicTTClear(table);
  r := Run(lmOn);
  index := AtomicTTFindIndex(table, childKey);
  Require((stats.Reduced = 1) and (r.Nodes < baseline.Nodes) and (index >= 0)
    and (table^.Entries[index].Depth = 1) and table^.Entries[index].IIR, 'IIR actual depth');
  table^.Entries[index].Bound := 1;
  table^.Entries[index].Score := 12345;
  r := Run(lmOff, 2);
  Require((r.Nodes > 1) and (r.Score <> -12345), 'IIR TT score isolation');
  AtomicTTClear(table);
  r := Run(lmOn, 3);
  Require(stats.PVNodes = 0, 'IIR PV below depth three');
  AtomicTTClear(table);
  r := Run(lmOn, 4, AtomicMateScore - 4, Infinity, 1);
  Require(stats.ProtectedNodes = 1, 'IIR mate bound');
  // The first root child is not a cut node. Its first scout child is.
  r := Run(lmOn, 8, 0, 1, 2);
  Require((stats.CutNodes = 0) and (stats.PVNodes = 0), 'IIR cut below depth seven');
  r := Run(lmOn, 9, 0, 1, 2);
  Require((stats.CutNodes = 1) and (stats.Reduced = 1), 'IIR expected cut at depth seven');
  Require(AtomicTTFindIndex(table, childKey) < 0, 'IIR interrupted TT write');
  Guard('r3k2r/8/8/8/3p4/8/4P3/R3K2R w - - 0 1', 'e2e4');
  Guard('r3k2r/8/8/8/8/8/2p5/R3K2R w - - 0 1', 'e1f1');
  Guard('r3k2r/8/8/8/8/8/3K4/1R4R1 w - - 0 1', 'b1e1');
  Guard('r6r/8/8/4k3/8/4K3/8/R6R w - - 0 1', 'e3e4');
  Guard('krb5/1p1p4/1B6/3P4/8/8/8/4K2R w - - 0 1', 'e1f1');
  Guard('2b3k1/3p4/8/8/8/8/5P2/K3B3 w - - 4 3', 'a1a2');
  SetBoard(Initial, board);
  AtomicRefresh(board);
  Require(AtomicTryUciMove('g1f3', board, undo) and AtomicTryUciMove('a7a6', board, undo),
    'IIR setup');
  ForceMove('f3g5');
  r := Run(lmOn, 4, -Infinity, Infinity, 1);
  Require(stats.ProtectedNodes = 1, 'IIR blast threat');
  Require(AtomicTryUciMove('f3g5', board, undo), 'IIR attack');
  ForceMove('a6a5');
  r := Run(lmOn);
  Require((stats.ProtectedNodes = 1) and (r.Score = -AtomicMateScore + 2),
    'IIR winning explosion');
  AtomicTTFree(table);
  Writeln('Internal reductions OK');
end;

procedure CheckProbCut;
const Fixture = 'rnbqkbnr/pp1ppppp/8/2p5/1P6/8/P1PPPPPP/RNBQKBNR w KQkq - 0 2';
var stats: TAtomicProbCut; r, baseline: TAtomicSearchResult; index: SizeInt;
    entry: TAtomicMoveEntry; child: TBoard; undo: TAtomicUndo;

  function Run(mode: TAtomicMovePruningMode; limit: integer = 0;
    depth: integer = 6; alpha: integer = 4000; width: integer = 1): TAtomicSearchResult;
  var saved: TBoard;
  begin
    saved := board;
    FillChar(stats, SizeOf(stats), 0);
    stats.Mode := mode;
    Result := AtomicAdvancedSearch(board, depth, limit, [], nil, nil, net, nil, nil,
      true, [rootMove], true, true, table, 0, alpha, false, nil, false, nil,
      false, nil, false, nil, false, false, false, nil, nil, false, alpha + width, false, false,
      @pv, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, @stats);
    Require(CompareMem(@saved, @board, SizeOf(board)), 'ProbCut undo');
    if limit = 0 then Require(Result.Complete and (Result.Move = rootMove), 'ProbCut root')
    else Require(not Result.Complete and (Result.Nodes = limit), 'ProbCut abort');
  end;

  procedure Guard(const fen, uci, reason: string);
  begin
    AtomicTTClear(table);
    SetBoard(fen, board);
    AtomicRefresh(board);
    ForceMove(uci);
    r := Run(lmOn, 1);
    Require(stats.Attempts = 0, 'ProbCut guard ' + reason);
  end;

begin
  table := AtomicTTCreateBytes(1024 * 1024);
  SetBoard(Fixture, board);
  AtomicRefresh(board);
  ForceMove('g1f3');
  r := Run(lmOn);
  Require((stats.Attempts = 1) and (stats.Rechecks = 1) and (stats.Cutoffs = 1) and
    (r.Nodes = stats.ProbeNodes + 1) and (r.PV.Count = 0), 'ProbCut two stages');
  index := AtomicTTFindIndex(table, childKey);
  Require(index >= 0, 'ProbCut TT missing');
  entry := table^.Entries[index];
  Require((entry.Depth = 2) and (entry.Bound = 2) and (entry.Score = -r.Score)
    and (StringMove(entry.Move) = 'c5b4'), 'ProbCut reduced lower bound');
  child := board;
  AtomicMakeMove(rootMove, child, undo);
  AtomicMakeMove(entry.Move, child, undo);
  Require(AtomicTTFindIndex(table, child.Key) < 0, 'ProbCut scratch TT');
  table^.Entries[index].Score := -4000;
  r := Run(lmOn, 1);
  Require((stats.TTVetoes = 1) and (stats.Attempts = 0), 'ProbCut TT veto');
  table^.Entries[index].HistoryHash := entry.HistoryHash xor 1;
  r := Run(lmOn, 1);
  Require((stats.TTVetoes = 0) and (stats.Attempts = 1) and
    (stats.Cutoffs = 0), 'ProbCut incompatible TT and qsearch abort');
  AtomicTTClear(table);
  r := Run(lmOn, 2);
  Require((stats.Rechecks = 1) and (stats.Cutoffs = 0) and
    (AtomicTTFindIndex(table, childKey) < 0), 'ProbCut reduced abort');
  r := Run(lmOn, 1, 5);
  Require(stats.Attempts = 0, 'ProbCut depth');
  r := Run(lmOn, 1, 6, 4000, 2);
  Require(stats.Attempts = 0, 'ProbCut PV window');
  r := Run(lmOn, 1, 6, -4000);
  Require(stats.Attempts = 0, 'ProbCut SEE threshold');
  r := Run(lmOn, 1, 6, AtomicMateScore-10);
  Require(stats.Attempts = 0, 'ProbCut mate window');
  baseline := Run(lmOff);
  AtomicTTClear(table);
  r := Run(lmAudit);
  Require((stats.Verified = 1) and (stats.Misses = 0) and
    (r.Score = baseline.Score) and (r.Nodes = baseline.Nodes + stats.ProbeNodes),
    'ProbCut audit transparency');
  Guard('rnbqkbnr/pp1ppppp/8/2p5/1P6/8/P1PPPPPP/RNBQKBNR w KQkq - 89 2',
    'g1f3', 'rule50');
  Guard('r3k2r/8/8/8/3p4/8/4P3/R3K2R w - - 0 1', 'e2e4', 'EP');
  Guard('r3k2r/8/8/8/8/8/2p5/R3K2R w - - 0 1', 'e1f1', 'promotion');
  Guard('r6r/8/8/4k3/8/4K3/8/R6R w - - 0 1', 'e3e4', 'adjacent kings');
  Guard('rnbqkbnr/pppp1ppp/8/4p3/3P4/5N2/PPP1PPPP/RNBQKB1R w KQkq - 0 2',
    'f3g5', 'under blast threat');
  Guard('rnbqkbnr/pppp1ppp/8/4p3/3P2n1/8/PPP1PPPP/RNBQKBNR w KQkq - 0 2',
    'g1f3', 'winning blast');
  // e5xd4 clears the d-file, allowing Qxd7 to explode the black king.
  Guard('rnbqkbnr/pppp1ppp/8/4p3/3P4/8/PPP1PPPP/RNBQKBNR w KQkq - 0 2',
    'g1f3', 'enemy blast after capture');
  Guard('r3k2r/8/8/8/8/8/3K4/1R4R1 w - - 0 1', 'b1e1', 'in check');
  AtomicTTFree(table);
  Writeln('Booot ProbCut guards, TT, audit and abort OK');
end;

procedure CheckSingular;
var stats: TAtomicSingular; r, baseline: TAtomicSearchResult; index: SizeInt;
    entry, savedEntry: TAtomicMoveEntry;

  function Run(mode: TAtomicMovePruningMode; depth: integer; limit: integer = 0): TAtomicSearchResult;
  var saved: TBoard;
  begin
    saved := board;
    FillChar(stats, SizeOf(stats), 0);
    stats.Mode := mode;
    Result := AtomicAdvancedSearch(board, depth, limit, [], nil, nil, net, nil, nil,
      true, [rootMove], true, true, table, 0, -Infinity, false, nil, false, nil,
      false, nil, false, nil, false, false, false, nil, nil, false, Infinity, false, false,
      @pv, nil, nil, nil, nil, nil, nil, nil, nil, nil, @stats);
    Require(CompareMem(@saved, @board, SizeOf(board)), 'singular board restoration');
    if limit = 0 then Require(Result.Complete and (Result.Move = rootMove), 'singular root')
    else Require(not Result.Complete and (Result.Nodes = limit), 'singular abort');
  end;

  procedure Seed(const fen, uci: string);
  begin
    SetBoard(fen, board);
    AtomicRefresh(board);
    ForceMove(uci);
    AtomicTTClear(table);
    r := Run(lmOn, 4);
    index := AtomicTTFindIndex(table, childKey);
    Require(index >= 0, 'singular TT fixture');
    entry := table^.Entries[index];
    Require((entry.Depth = 3) and entry.SingularLeft and (entry.Move <> 0), 'singular seed');
    entry.Score := 0;
    entry.Bound := 1;
    savedEntry := entry;
  end;

  procedure Reject(const reason: string);
  begin
    table^.Entries[index] := entry;
    r := Run(lmOn, 7, 1);
    Require(stats.Attempts = 0, 'singular guard ' + reason);
    entry := savedEntry;
  end;

begin
  table := AtomicTTCreateBytes(1024 * 1024);
  Seed(Initial, 'g1f3');
  entry.Bound := 3;
  Reject('upper');
  entry.Depth := 2;
  Reject('depth');
  entry.HistoryHash := entry.HistoryHash xor 1;
  Reject('history');
  entry.Rule50 := 98;
  Reject('rule50');
  entry.ScoreAge := 255;
  Reject('age');
  entry.SingularLeft := false;
  Reject('incompatible mode');
  entry.DetachedMove := true;
  Reject('move changed without score');
  entry.Score := AtomicMateScore - 4;
  Reject('mate');
  entry.Move := 0;
  Reject('no move');
  // Interrupt after entering the exclusion node. Neither the result
  // nor any scratch TT entry may escape to the real search.
  entry.Bound := 2;
  table^.Entries[index] := entry;
  r := Run(lmOn, 7, 2);
  Require((stats.Attempts = 1) and (stats.ProbeNodes = 1) and
    (stats.Confirmed = 0) and (stats.Extended = 0), 'singular interrupted probe');
  Require(CompareMem(@entry, @table^.Entries[index], SizeOf(entry)), 'singular TT pollution');
  // The same NNUE position has many alternatives above this low threshold.
  entry.Score := -10000;
  table^.Entries[index] := entry;
  r := Run(lmOn, 7, 100);
  Require((stats.Attempts = 1) and (stats.ProbeNodes > 1) and
    (stats.Extended = 0), 'singular alternative reaches threshold');
  // d7d6 is the only legal move after e1f1. An empty set of alternatives
  // must fail low even below a draw score, without declaring a terminal.
  Seed('krb5/1p1p4/1B6/3P4/8/8/8/4K2R w - - 0 1', 'e1f1');
  Require(StringMove(entry.Move) = 'd7d6', 'singular forced move');
  table^.Entries[index] := entry;
  r := Run(lmOn, 7);
  Require((stats.Attempts = 1) and (stats.Confirmed = 1) and (stats.Forced = 1) and
    (stats.ProbeNodes = 1) and (stats.Extended = 1), 'singular forced extension');
  Require((r.PV.Count >= 2) and (r.PV.Moves[1] = entry.Move), 'real PV after exclusion');
  Require(table^.Entries[index].Depth = 6, 'singular parent depth');
  AtomicTTClear(table);
  baseline := Run(lmOff, 8);
  Require(r.Score = baseline.Score, 'single forced extension must equal one extra ply');
  // A real winning explosion takes priority over a non-mate TT suggestion.
  Seed('rnbqkbnr/1ppppppp/p7/6N1/8/8/PPPPPPPP/RNBQKB1R b KQkq - 1 2', 'a6a5');
  Reject('immediate explosion');
  AtomicTTFree(table);
  Writeln('Singular extensions and exclusion OK');
end;

var mode: TAtomicDeeperTT;
begin
  New(net);
  if not AtomicNNLoad(ParamStr(1), net^, error) then raise Exception.Create(error);
  for mode := dtOff to dtAll do
  begin
    CheckPolicy(mode, false);
    CheckPolicy(mode, true);
  end;
  RealMate;
  mdp.Enabled := true;
  RealMate;
  CheckMateWindows;
  CheckPersistence;
  CheckNetworkSwitch(false);
  CheckNetworkSwitch(true);
  CheckReverseFutility;
  CheckNullMove;
  CheckQuietPruning(false);
  CheckQuietPruning(true);
  CheckDeltaPruning;
  CheckIIR;
  CheckBoootTTMove(false, false);
  CheckBoootTTMove(false, true);
  CheckBoootTTMove(true, false);
  CheckBoootTTMove(true, true);
  CheckSingular;
  CheckProbCut;
  Dispose(net);
  Writeln('Deeper TT policies, windows, mate distances and draws OK');
end.
