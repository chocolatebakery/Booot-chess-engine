unit uAtomicSearch;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

// Small, unpruned alpha-beta reference for validating the Atomic search
// boundary. It does not replace the Booot production search or its UCI loop.
interface

uses uBoard, uAtomicOutcome, uAtomicNNUE;

const
  AtomicSearchMaxPly = 64;
  AtomicSearchMaxHistory = 1024;

type
  TAtomicSearchStop = function(context: Pointer): boolean;
  TAtomicPVLine = record
    Count: integer;
    Moves: array[0..AtomicSearchMaxPly - 1] of integer;
  end;
  TAtomicPVTable = record
    Lines: array[0..AtomicSearchMaxPly] of TAtomicPVLine;
    SelDepth: integer;
  end;
  PAtomicPVTable = ^TAtomicPVTable;
  TAtomicSearchResult = record
    Move: integer;
    Score: integer;
    Nodes: Int64;
    Complete: boolean;
    Outcome: TAtomicOutcome;
    PV: TAtomicPVLine;
    // Also valid when Complete is false. ProvenMove is the last fully searched
    // move that raised alpha, zero if none did. Every root move searched before
    // it, starting with FirstMove, scored no more than alpha at that point.
    FirstMove, ProvenMove: integer;
  end;

procedure AtomicExtendPV(var table: TAtomicPVTable; ply, move: integer);
function AtomicReferenceSearch(var board: TBoard; depth: integer; nodeLimit: Int64;
  const previousKeys: array of Int64; evaluator: TAtomicEvaluator; context: Pointer): TAtomicSearchResult;
function AtomicReferenceSearchControlled(var board: TBoard; depth: integer; nodeLimit: Int64;
  const previousKeys: array of Int64; evaluator: TAtomicEvaluator; context: Pointer;
  stop: TAtomicSearchStop; stopContext: Pointer): TAtomicSearchResult;
function AtomicReferenceSearchRestricted(var board: TBoard; depth: integer; nodeLimit: Int64;
  const previousKeys: array of Int64; evaluator: TAtomicEvaluator; context: Pointer;
  stop: TAtomicSearchStop; stopContext: Pointer; restrictRoot: boolean;
  const allowedMoves: array of integer): TAtomicSearchResult;
function AtomicNNSearchRestricted(var board: TBoard; depth: integer; nodeLimit: Int64;
  const previousKeys: array of Int64; const net: PAtomicNetwork;
  stop: TAtomicSearchStop; stopContext: Pointer; restrictRoot: boolean;
  const allowedMoves: array of integer; pv: PAtomicPVTable = nil): TAtomicSearchResult;

implementation

uses uAtomicBoard, uAtomicSee;

type
  TSearchState = record
    PV: PAtomicPVTable;
    Nodes, NodeLimit: Int64;
    Aborted: boolean;
    History: array[0..AtomicSearchMaxHistory - 1] of Int64;
    HistoryLength: integer;
    Evaluator: TAtomicEvaluator;
    Context: Pointer;
    Stop: TAtomicSearchStop;
    StopContext: Pointer;
    Net: PAtomicNetwork;
    Accumulators: array[0..AtomicSearchMaxPly] of TAtomicAccumulator;
  end;

// Only called after a confirmed alpha improvement below beta. Each descent
// has cleared its own count, including leaves and score-only TT returns.
procedure AtomicExtendPV(var table: TAtomicPVTable; ply, move: integer);
var n: integer;
begin
  n := table.Lines[ply + 1].Count;
  if n > AtomicSearchMaxPly - ply - 1 then n := AtomicSearchMaxPly - ply - 1;
  table.Lines[ply].Moves[0] := move;
  if n > 0 then
    System.Move(table.Lines[ply + 1].Moves[0], table.Lines[ply].Moves[1], n * SizeOf(integer));
  table.Lines[ply].Count := n + 1;
end;

procedure OrderCaptures(var board: TBoard; var moves: TMoveList; count: integer);
var i, j: integer; candidate: TMove;
begin
  for i := 0 to count - 1 do
    if (moves[i].move and CaptureFlag) <> 0 then
      moves[i].value := AtomicCaptureGain(moves[i].move, board)
    else moves[i].value := 0;
  // Ordering only: negative captures are still searched.
  for i := 1 to count - 1 do
  begin
    candidate := moves[i];
    j := i;
    while (j > 0) and (moves[j - 1].value < candidate.value) do
    begin
      moves[j] := moves[j - 1];
      Dec(j);
    end;
    moves[j] := candidate;
  end;
end;

function OutcomeScore(outcome: TAtomicOutcome; ply: integer): integer;
begin
  case outcome of
    aoWin: Result := AtomicMateScore - ply;
    aoLoss, aoCheckmate: Result := -AtomicMateScore + ply;
  else Result := 0;
  end;
end;

function Search(var board: TBoard; depth, ply, alpha, beta: integer;
  var state: TSearchState): integer;
var outcome: TAtomicOutcome; moves: TMoveList; count, i, value: integer; undo: TAtomicUndo;
    repetitionKey: Int64;
begin
  if state.PV <> nil then state.PV^.Lines[ply].Count := 0;
  if ((state.NodeLimit > 0) and (state.Nodes >= state.NodeLimit)) or
     (Assigned(state.Stop) and state.Stop(state.StopContext)) then
  begin
    state.Aborted := true;
    Exit(0);
  end;
  Inc(state.Nodes);
  if (state.PV <> nil) and (ply > state.PV^.SelDepth) then state.PV^.SelDepth := ply;
  outcome := AtomicSearchOutcome(board, true, Slice(state.History, state.HistoryLength), moves, count, repetitionKey);
  if outcome <> aoOngoing then Exit(OutcomeScore(outcome, ply));
  if (depth <= 0) or (ply >= AtomicSearchMaxPly) then
  begin
    if state.Net <> nil then
      value := AtomicNNEvaluate(state.Net^, board, state.Accumulators[ply])
    else value := state.Evaluator(board, state.Context);
    // Keep every static score below all mate scores, even for an untrained net.
    if value > AtomicMateScore - AtomicSearchMaxPly - 1 then
      value := AtomicMateScore - AtomicSearchMaxPly - 1;
    if value < -AtomicMateScore + AtomicSearchMaxPly + 1 then
      value := -AtomicMateScore + AtomicSearchMaxPly + 1;
    Exit(value);
  end;
  OrderCaptures(board, moves, count);
  state.History[state.HistoryLength] := repetitionKey;
  Inc(state.HistoryLength);
  Result := -AtomicMateScore - 1;
  for i := 0 to count - 1 do
  begin
    AtomicMakeMove(moves[i].move, board, undo);
    if state.Net <> nil then
      AtomicNNUpdateDeltas(state.Net^, undo, state.Accumulators[ply], state.Accumulators[ply + 1]);
    value := -Search(board, depth - 1, ply + 1, -beta, -alpha, state);
    AtomicUnmakeMove(board, undo);
    if state.Aborted then Break;
    if value > Result then Result := value;
    if value > alpha then
    begin
      if (state.PV <> nil) and (value < beta) then AtomicExtendPV(state.PV^, ply, moves[i].move);
      alpha := value;
    end;
    if alpha >= beta then Break;
  end;
  Dec(state.HistoryLength);
end;

function AtomicSearchCore(var board: TBoard; depth: integer; nodeLimit: Int64;
  const previousKeys: array of Int64; evaluator: TAtomicEvaluator; context: Pointer;
  stop: TAtomicSearchStop; stopContext: Pointer; restrictRoot: boolean;
  const allowedMoves: array of integer; net: PAtomicNetwork; pv: PAtomicPVTable): TAtomicSearchResult;
var state: TSearchState; outcome: TAtomicOutcome; moves: TMoveList;
    count, i, j, kept, value, alpha: integer; undo: TAtomicUndo; allowed: boolean;
    repetitionKey: Int64;
begin
  FillChar(Result, SizeOf(Result), 0);
  FillChar(state, SizeOf(state), 0);
  state.PV := pv;
  if pv <> nil then begin pv^.Lines[0].Count := 0; pv^.SelDepth := 0; end;
  state.NodeLimit := nodeLimit;
  state.Evaluator := evaluator;
  state.Context := context;
  state.Stop := stop;
  state.StopContext := stopContext;
  state.Net := net;
  if (depth < 1) or (depth > AtomicSearchMaxPly) or
     (Length(previousKeys) + depth + 1 > AtomicSearchMaxHistory) or
     ((net = nil) and not Assigned(evaluator)) then Exit;
  state.HistoryLength := Length(previousKeys);
  for i := 0 to High(previousKeys) do state.History[i] := previousKeys[i];
  // As in the main search, a claimable draw does not end the game at the root.
  outcome := AtomicSearchOutcome(board, false, previousKeys, moves, count, repetitionKey);
  Result.Outcome := outcome;
  if outcome <> aoOngoing then
  begin
    Result.Score := OutcomeScore(outcome, 0);
    Result.Complete := true;
    Exit;
  end;
  if restrictRoot then
  begin
    kept := 0;
    for i := 0 to count - 1 do
    begin
      allowed := false;
      for j := 0 to High(allowedMoves) do
        if moves[i].move = allowedMoves[j] then begin allowed := true; Break; end;
      if allowed then begin moves[kept] := moves[i]; Inc(kept); end;
    end;
    count := kept;
    if count = 0 then begin Result.Complete := true; Exit; end;
  end;
  OrderCaptures(board, moves, count);
  if net <> nil then AtomicNNRefresh(net^, board, state.Accumulators[0]);
  Result.Move := moves[0].move; // Safe fallback if the node budget is exhausted.
  Result.Score := -AtomicMateScore - 1;
  state.History[state.HistoryLength] := repetitionKey;
  Inc(state.HistoryLength);
  alpha := -AtomicMateScore - 1;
  for i := 0 to count - 1 do
  begin
    AtomicMakeMove(moves[i].move, board, undo);
    if net <> nil then AtomicNNUpdateDeltas(net^, undo, state.Accumulators[0], state.Accumulators[1]);
    value := -Search(board, depth - 1, 1, -AtomicMateScore - 1, -alpha, state);
    AtomicUnmakeMove(board, undo);
    if state.Aborted then Break;
    if value > Result.Score then
    begin
      Result.Move := moves[i].move;
      Result.Score := value;
      if pv <> nil then AtomicExtendPV(pv^, 0, Result.Move);
    end;
    if value > alpha then alpha := value;
  end;
  Result.Nodes := state.Nodes;
  Result.Complete := not state.Aborted;
  if Result.Complete and (pv <> nil) then Result.PV := pv^.Lines[0];
  if Result.Score = -AtomicMateScore - 1 then Result.Score := 0;
end;

function AtomicReferenceSearchRestricted(var board: TBoard; depth: integer; nodeLimit: Int64;
  const previousKeys: array of Int64; evaluator: TAtomicEvaluator; context: Pointer;
  stop: TAtomicSearchStop; stopContext: Pointer; restrictRoot: boolean;
  const allowedMoves: array of integer): TAtomicSearchResult;
begin
  Result := AtomicSearchCore(board, depth, nodeLimit, previousKeys, evaluator, context,
    stop, stopContext, restrictRoot, allowedMoves, nil, nil);
end;

function AtomicNNSearchRestricted(var board: TBoard; depth: integer; nodeLimit: Int64;
  const previousKeys: array of Int64; const net: PAtomicNetwork;
  stop: TAtomicSearchStop; stopContext: Pointer; restrictRoot: boolean;
  const allowedMoves: array of integer; pv: PAtomicPVTable): TAtomicSearchResult;
begin
  if net = nil then begin FillChar(Result, SizeOf(Result), 0); Exit; end;
  Result := AtomicSearchCore(board, depth, nodeLimit, previousKeys, nil, nil,
    stop, stopContext, restrictRoot, allowedMoves, net, pv);
end;

function AtomicReferenceSearchControlled(var board: TBoard; depth: integer; nodeLimit: Int64;
  const previousKeys: array of Int64; evaluator: TAtomicEvaluator; context: Pointer;
  stop: TAtomicSearchStop; stopContext: Pointer): TAtomicSearchResult;
begin
  Result := AtomicReferenceSearchRestricted(board, depth, nodeLimit, previousKeys,
    evaluator, context, stop, stopContext, false, []);
end;

function AtomicReferenceSearch(var board: TBoard; depth: integer; nodeLimit: Int64;
  const previousKeys: array of Int64; evaluator: TAtomicEvaluator; context: Pointer): TAtomicSearchResult;
begin
  Result := AtomicReferenceSearchControlled(board, depth, nodeLimit, previousKeys,
    evaluator, context, nil, nil);
end;

end.
