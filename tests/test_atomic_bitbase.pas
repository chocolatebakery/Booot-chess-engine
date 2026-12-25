program test_atomic_bitbase;
{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

uses SysUtils, uBoard, uBitBoards, uAtomicBoard, uAtomicOutcome, uAtomicBitbase;

var board: TBoard; moves: TMoveList; undo: TAtomicUndo;
    x, sk, wk, stm, typ, count, i, child, expected, actual, worst, wins, draws: integer;
    outcome: TAtomicOutcome;

procedure Verify;
var pieces: TBitBoard;
begin
  actual := AtomicDistance(typ = Pawn, sk, x, wk, stm);
  if (sk = wk) or (sk = x) or (wk = x) or
    ((typ = Pawn) and ((x < a2) or (x > h7))) then
  begin
    if actual <> -2 then raise Exception.Create('invalid placement');
    Exit;
  end;
  board.Pos[sk] := King;
  board.Pos[wk] := -King;
  board.Pos[x] := typ;
  board.SideToMove := stm;
  AtomicRefresh(board);
  if AtomicInCheck(stm xor 1, board) then expected := -2
  else
  begin
    outcome := AtomicOutcomeWithLegalMoves(board, true, [], moves, count);
    expected := -1;
    if outcome = aoCheckmate then expected := 0
    else if outcome = aoOngoing then
      for i := 0 to count - 1 do
      begin
        AtomicMakeMove(moves[i].move, board, undo);
        pieces := board.Pieses[Pawn] or board.Pieses[Queen];
        if pieces = 0 then
        begin
          if AtomicOutcome(board, true) <> aoInsufficientMaterial then
            raise Exception.Create('unexpected underpromotion');
          child := -1;
        end
        else child := AtomicDistance(board.Pieses[Pawn] <> 0, board.KingSq[White],
          BitScanForward(pieces), board.KingSq[Black], stm xor 1);
        AtomicUnmakeMove(board, undo);
        if child = -2 then raise Exception.Create('unreachable child');
        if stm = White then
        begin
          if (child >= 0) and ((expected < 0) or (expected > child + 1)) then
            expected := child + 1;
        end
        else if (i = 0) or (expected >= 0) then
        begin
          if child < 0 then expected := -1
          else if expected < child + 1 then expected := child + 1;
        end;
      end;
  end;
  if expected <> actual then
    raise Exception.CreateFmt('type %d sk %d x %d wk %d stm %d expected %d got %d',
      [typ, sk, x, wk, stm, expected, actual]);
  if actual > worst then worst := actual;
  if actual >= 0 then Inc(wins) else if actual = -1 then Inc(draws);
  board.Pos[sk] := Empty;
  board.Pos[wk] := Empty;
  board.Pos[x] := Empty;
end;

begin
  InitAtomicBitbase;
  board.EnPassSq := NonSq;
  for typ := Pawn to Queen do
    if typ in [Pawn, Queen] then
    begin
      wins := 0; draws := 0; worst := 0;
      for x := a1 to h8 do
        for sk := a1 to h8 do
          for wk := a1 to h8 do
            for stm := White to Black do Verify;
      WriteLn('piece ', typ, ' wins ', wins, ' draws ', draws, ' longest ', worst);
    end;
end.
