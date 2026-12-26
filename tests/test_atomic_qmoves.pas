program test_atomic_qmoves;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

uses SysUtils, uBoard, uAtomicBoard, uAtomicOutcome;

var positions, checkedNodes, tacticalMoves, proven: integer;

procedure Require(ok: boolean; const reason: string);
begin
  if ok then Exit;
  Writeln('FAIL at position ', positions, ': ', reason);
  Halt(1);
end;

// Compare the occupancy-only filter with actually playing every candidate,
// including illegal captures. Castling has separate transit checks.
procedure VerifyFilter(var board: TBoard; const full: TMoveList; count: integer);
var pseudo: TMoveList; us, rights, n, i, j, move: integer;
    undo: TAtomicUndo; legal: boolean;
begin
  us := board.SideToMove;
  if (board.KingSq[us] = NonSq) or (board.KingSq[us xor 1] = NonSq) then Exit;
  rights := board.CastleRights;
  board.CastleRights := 0;
  n := GeneratePseudoCaptures(0, board.Occupancy[us xor 1], board, pseudo);
  n := n + GeneratePseudoMoves(n, not board.AllPieses, board, pseudo);
  board.CastleRights := rights;
  j := 0;
  for i := 0 to n - 1 do
  begin
    move := pseudo[i].move;
    if ((move shr 6) and 63) = board.KingSq[us xor 1] then Continue;
    AtomicMakeMove(move, board, undo);
    legal := (board.KingSq[us] <> NonSq) and
      ((board.KingSq[us xor 1] = NonSq) or not AtomicInCheck(us, board));
    AtomicUnmakeMove(board, undo);
    if not legal then Continue;
    Require((j < count) and (full[j].move = move), 'occupancy filter or move order');
    Inc(j);
  end;
  while j < count do
  begin
    move := full[j].move;
    Require(((move and 63) = board.KingSq[us]) and
      (Abs(((move shr 6) and 63) - (move and 63)) = 2), 'unexpected non-castle');
    Inc(j);
  end;
end;

function Verify(var board: TBoard; var full: TMoveList): integer;
var saved: TBoard; moves: TMoveList; count, i, j: integer; key, originalKey: Int64;
    expected, actual: TAtomicOutcome; inCheck, insufficient, legal: boolean;
    scope: TAtomicMoveScope; undo: TAtomicUndo;
begin
  Inc(positions);
  saved := board;
  Result := AtomicLegalMoves(board, full);
  VerifyFilter(board, full, Result);
  expected := AtomicOutcomeWithHistory(board, true, []);
  inCheck := AtomicInCheck(board.SideToMove, board);
  if inCheck then Inc(checkedNodes);
  if not inCheck and AtomicProvenOngoing(board, []) then
  begin
    Inc(proven);
    Require((expected = aoOngoing) and (Result > 0), 'false proof of legal play');
    Require(board.EnPassSq = NonSq, 'EP needs a legal repetition key');
    Require(not AtomicProvenOngoing(board, [board.Key, board.Key]), 'missed repetition');
    Require(AtomicProvenOngoing(board, [board.Key]), 'one prior occurrence');
  end;
  if inCheck then scope := amsLegal else scope := amsTactical;
  actual := AtomicSearchOutcome(board, true, [], moves, count, key, scope);
  Require(actual = expected, 'terminal classification');
  if (board.KingSq[White] <> NonSq) and (board.KingSq[Black] <> NonSq) then
  begin
    insufficient := AtomicInsufficientMaterial(White, board) and AtomicInsufficientMaterial(Black, board);
    if expected <> aoCheckmate then
      Require((expected = aoInsufficientMaterial) = insufficient, 'material oracle');
  end;
  j := 0;
  for i := 0 to Result - 1 do
    if inCheck or ((full[i].move and CapPromoFlag) <> 0) then
    begin
      Require((j < count) and (moves[j].move = full[i].move), 'legal move or order');
      Inc(j);
    end;
  Require(count = j, 'unexpected extra moves');
  if not inCheck then Inc(tacticalMoves, count);
  if expected = aoOngoing then
  begin
    originalKey := AtomicRepetitionKey(board);
    Require(key = originalKey, 'repetition key');
    Require(AtomicSearchOutcome(board, true, [originalKey, originalKey], moves,
      count, key, scope) = aoRepetition, 'threefold claim');
  end
  else Result := 0;
  if not inCheck then
  begin
    actual := AtomicSearchOutcome(board, true, [], moves, count, key, amsDeferredQuiets);
    Require(actual = expected, 'deferred terminal classification');
    if actual = aoOngoing then
    begin
      Require(key = originalKey, 'deferred repetition key');
      j := 0;
      for i := 0 to count - 1 do
      begin
        AtomicMakeMove(moves[i].move, board, undo);
        legal := ((moves[i].move and CapPromoFlag) <> 0) or not AtomicInCheck(undo.SideToMove, board);
        AtomicUnmakeMove(board, undo);
        if not legal then Continue;
        Require((j < Result) and (moves[i].move = full[j].move), 'deferred move or order');
        Inc(j);
      end;
      Require(j = Result, 'deferred count');
    end;
  end;
  Require(CompareMem(@saved, @board, SizeOf(TBoard)), 'board restoration');
end;

procedure Fixture(const fen: string);
var board: TBoard; moves: TMoveList;
begin
  SetBoard(fen, board);
  AtomicRefresh(board);
  Verify(board, moves);
end;

var board: TBoard; moves: TMoveList; undo: TAtomicUndo; game, ply, count: integer;
begin
  Fixture('7k/8/8/8/8/8/3P4/K7 w - - 100 1');
  Fixture('7k/8/8/8/8/8/3P4/8 w - - 0 1');
  Fixture('7k/8/8/8/8/8/3P4/K7 w - - 99 1');
  Fixture('7k/8/8/8/8/8/KP5r/8 w - - 0 1');
  Fixture('8/8/8/8/k6q/1n6/6q1/1K6 w - - 0 1');
  Fixture('2K5/6q1/8/7Q/6Q1/3Q3k/8/8 b - - 100 1');
  Fixture('7k/8/8/8/8/8/8/KQ6 w - - 100 1');
  Fixture('8/8/8/8/4k3/4K3/8/8 w - - 0 1');
  Fixture('8/8/8/4k3/3p4/3R4/8/K7 w - - 0 1');
  Fixture('7k/8/8/8/8/8/8/8 w - - 0 1');
  Fixture('7k/8/8/8/8/8/8/KNN5 w - - 0 1');
  Fixture('7k/8/8/8/8/8/8/KR6 w - - 0 1');
  Fixture('7k/8/8/8/8/8/8/KR6 b - - 0 1');
  Fixture('1r5k/P7/8/8/8/8/8/K7 w - - 0 1');
  Fixture('7k/8/8/8/8/8/6p1/K4R2 b - - 0 1');
  Fixture('7k/8/2n1b3/2PpP3/8/8/8/K7 w - d6 0 1');
  Fixture('7k/8/4K3/3pP3/8/8/8/8 w - d6 0 1');
  Fixture('7k/8/8/3p4/8/8/8/K7 w - d6 0 1');
  Fixture('r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1');
  RandSeed := 20261221;
  for game := 1 to 200 do
  begin
    SetBoard('rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1', board);
    AtomicRefresh(board);
    for ply := 1 to 100 do
    begin
      count := Verify(board, moves);
      if count = 0 then Break;
      AtomicMakeMove(moves[Random(count)].move, board, undo);
    end;
  end;
  Require(proven > 0, 'no early outcomes tested');
  Writeln('Verified ', positions, ' positions, ', proven, ' proven ongoing, ', checkedNodes, ' in check, ',
    tacticalMoves, ' tactical moves outside check');
end.
