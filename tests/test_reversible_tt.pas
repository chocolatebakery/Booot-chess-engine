program test_reversible_tt;
{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

uses SysUtils, uBoard, uAtomicBoard, uAtomicOutcome, uAtomicNNUE,
  uAtomicSearch, uAtomicSearchAdvanced;

const Initial = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
type TPosition = record
  Board: TBoard;
  Keys: array of Int64;
end;

var net: PAtomicNetwork; error: string;

procedure Require(ok: boolean; const reason: string);
begin
  if not ok then raise Exception.Create(reason);
end;

procedure Setup(var p: TPosition; line: string);
var undo: TAtomicUndo; i: integer;
begin
  SetBoard(Initial, p.Board);
  AtomicRefresh(p.Board);
  SetLength(p.Keys, 0);
  while line <> '' do
  begin
    i := Length(p.Keys);
    SetLength(p.Keys, i + 1);
    p.Keys[i] := AtomicRepetitionKey(p.Board);
    Require(AtomicTryUciMove(Copy(line, 1, 4), p.Board, undo), line);
    Delete(line, 1, 5);
  end;
end;

function Solve(var p: TPosition; const forced: string; depth: integer;
  table: PAtomicMoveTable): TAtomicSearchResult;
var saved: TBoard; moves: TMoveList; i, n, move: integer;
begin
  saved := p.Board;
  move := 0;
  n := AtomicLegalMoves(p.Board, moves);
  for i := 0 to n - 1 do
    if StringMove(moves[i].move) = forced then move := moves[i].move;
  Require((forced = '') or (move <> 0), 'illegal root restriction ' + forced);
  // Full width, no LMR, PVS, quiescence or history ordering.
  Result := AtomicAdvancedSearch(p.Board, depth, 0, p.Keys, nil, nil, net, nil, nil,
    move <> 0, [move], false, false, table);
  Require(Result.Complete and CompareMem(@saved, @p.Board, SizeOf(saved)), 'undo');
end;

procedure Pair(const line1, line2, move1, move2: string; canShare: boolean);
var a, b: TPosition; reversible, grouped: boolean; table: PAtomicMoveTable;
    cold, warm, reference: TAtomicSearchResult;
begin
  Setup(a, line1);
  Setup(b, line2);
  reference := Solve(b, move2, 2, nil);
  for grouped := false to true do
    for reversible := false to true do
    begin
      table := AtomicTTCreateBytes(1024 * 1024, grouped, reversible);
      cold := Solve(a, move1, 2, table);
      warm := Solve(b, move2, 2, table);
      Require(cold.Nodes > 1, 'missing cold search');
      Require(warm.Score = reference.Score, 'wrong cached score');
      Require((warm.Nodes = 1) = (canShare and reversible), 'unexpected reuse ' + line2);
      AtomicTTFree(table);
    end;
end;

procedure CheckRepetition(const line: string; draw: boolean);
var p: TPosition; result, warm: TAtomicSearchResult; table: PAtomicMoveTable; last: string;
begin
  Setup(p, line);
  Require((AtomicOutcomeWithHistory(p.Board, true, p.Keys) = aoRepetition) = draw,
    'claimable repetition ' + line);
  // Nobody has claimed yet, so the root itself always needs a real search.
  result := Solve(p, '', 2, nil);
  Require((result.Outcome = aoOngoing) and (result.Move <> 0) and (result.Nodes > 1),
    'root must search ' + line);
  // The move that completes the repetition is a draw for its parent.
  last := Copy(line, Length(line) - 3, 4);
  Setup(p, Copy(line, 1, Length(line) - 5));
  result := Solve(p, last, 2, nil);
  Require(((result.Nodes = 1) and (result.Score = 0)) = draw, 'repetition ' + line);
  table := AtomicTTCreateBytes(1024 * 1024, false, true);
  Setup(p, '');
  Solve(p, '', 2, table);
  Setup(p, Copy(line, 1, Length(line) - 5));
  warm := Solve(p, last, 2, table);
  Require(warm.Score = result.Score, 'warm repetition');
  AtomicTTFree(table);
end;

procedure FiftyMove;
var p: TPosition; result: TAtomicSearchResult; table: PAtomicMoveTable;
begin
  // Same board and missing pre-FEN history. Only the halfmove clock
  // distinguishes the two child positions before the claim threshold.
  table := AtomicTTCreateBytes(1024 * 1024, false, true);
  Setup(p, '');
  p.Board.Rule50 := 10;
  Solve(p, 'g1f3', 2, table);
  p.Board.Rule50 := 98;
  result := Solve(p, 'g1f3', 2, table);
  Require(result.Nodes > 1, 'reused score across halfmove clocks');
  Require(result.Score = Solve(p, 'g1f3', 2, nil).Score, 'rule 50 score');
  p.Board.Rule50 := 99;
  result := Solve(p, 'g1f3', 2, table);
  Require((result.Nodes = 1) and (result.Score = 0), 'rule 50 draw');
  AtomicTTFree(table);
end;

procedure Differential;
var p: TPosition; table: PAtomicMoveTable; cached, reference: TAtomicSearchResult;
    i, n, tested: integer; moves: TMoveList; line: string;
begin
  RandSeed := 20261221;
  table := AtomicTTCreateBytes(16 * 1024 * 1024, false, true);
  line := '';
  tested := 0;
  for i := 1 to 96 do
  begin
    Setup(p, line);
    n := AtomicLegalMoves(p.Board, moves);
    if (n = 0) or (AtomicOutcomeWithHistory(p.Board, true, p.Keys) <> aoOngoing) then
    begin
      line := '';
      Continue;
    end;
    reference := Solve(p, '', 3, nil);
    cached := Solve(p, '', 3, table);
    Require(reference.Score = cached.Score, 'full-width difference ' + line);
    cached := Solve(p, '', 3, table);
    Require(reference.Score = cached.Score, 'warm difference ' + line);
    Inc(tested);
    if i mod 24 = 0 then line := ''
    else line := line + StringMove(moves[Random(n)].move) + ' ';
  end;
  AtomicTTFree(table);
  Require(tested >= 80, 'sample too small');
  Writeln('Full-width cold/warm comparisons: ', tested);
end;

const A = 'g1f3 b8c6 b1c3 g8f6';
      B = 'b1c3 g8f6 g1f3 b8c6';
      C = 'g1f3 g8f6 f3g1 f6g8 g1f3 g8f6';
      D = 'b1c3 b8c6 g1f3 c6b8 f3g1 g8f6';
begin
  New(net);
  if not AtomicNNLoad(ParamStr(1), net^, error) then raise Exception.Create(error);
  Pair(A, B, 'e2e4', 'e2e4', true);
  Pair('e2e4 d7d5 ' + A, 'e2e4 d7d5 ' + B, 'e4d5', 'e4d5', true);
  Pair(A + ' e2e4', B + ' e2e4', 'f6g8', 'f6g8', true);
  Pair(A + ' e2e4 f6g8', B + ' e2e4 f6g8', 'f3g1', 'f3g1', true);
  Pair(C, D, 'f3g1', 'c3b1', false);
  Pair(D, C, 'c3b1', 'f3g1', false);
  CheckRepetition(C + ' f3g1 f6g8', true);
  CheckRepetition(D + ' c3b1 f6g8', false);
  FiftyMove;
  Differential;
  Dispose(net);
  Writeln('Reversible TT OK');
end.
