unit uAtomicEndgame;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses uBoard;

type
  TAtomicEndgameMode = (egOff, egBitbase, egFull);
  TAtomicEnding = (aeNone, aeKPK, aeKQK, aeKXK, aeKQKP, aeKQPKP, aeKRPKP);

const
  AtomicEndingName: array[TAtomicEnding] of string =
    ('none', 'KPK', 'KQK', 'KXK', 'KQKP', 'KQPKP', 'KRPKP');

// Like uEndgame.SpecialCases and EvaluateSpecialEndgame, but only
// called on ongoing positions. Scores are from the side to move.
function AtomicSpecialCases(const board: TBoard; mode: TAtomicEndgameMode;
  out strong: integer): TAtomicEnding;
function AtomicBitbaseScore(const board: TBoard; ending: TAtomicEnding;
  strong: integer; out score: integer): boolean;
function AtomicEvaluateEnding(var board: TBoard; ending: TAtomicEnding;
  strong, neural: integer): integer;

implementation

uses Math, uBitBoards, uAtomicBitbase, uAtomicBoard, uAtomicBlast;

function AtomicSpecialCases(const board: TBoard; mode: TAtomicEndgameMode;
  out strong: integer): TAtomicEnding;
var n, minors, knights: integer; other, bishops: TBitBoard;
begin
  Result := aeNone;
  strong := White;
  if (mode = egOff) or (board.KingSq[White] = NonSq) or (board.KingSq[Black] = NonSq) then Exit;
  n := BitCount(board.AllPieses);
  if (n < 3) or ((mode = egBitbase) and (n <> 3)) then Exit;
  if board.Occupancy[White] = Only[board.KingSq[White]] then strong := Black;
  if board.Occupancy[strong xor 1] = Only[board.KingSq[strong xor 1]] then
  begin
    if n = 3 then
    begin
      if board.Pieses[Pawn] <> 0 then Exit(aeKPK);
      if board.Pieses[Queen] <> 0 then Exit(aeKQK);
      Exit; // KNK, KBK and KRK are already handled by uAtomicOutcome.
    end;
    // Includes Atomkraft's KRRK, KRBK and KRNK. Three minors
    // need two knights or bishops on both square colours.
    if (board.Pieses[Queen] or board.Pieses[Rook]) <> 0 then Exit(aeKXK);
    bishops := board.Pieses[Bishop];
    knights := BitCount(board.Pieses[Knight]);
    minors := knights + BitCount(bishops);
    if (minors >= 3) and ((knights >= 2) or
      (((bishops and DarkSquaresBB) <> 0) and ((bishops and LightSquaresBB) <> 0))) then
      Exit(aeKXK);
    Exit;
  end;

  if (mode <> egFull) or not (n in [4,5]) then Exit;
  other := board.Pieses[Queen] or board.Pieses[Rook];
  if (BitCount(other) <> 1) or (BitCount(board.Pieses[Pawn]) <> n - 3) then Exit;
  if (board.Occupancy[Black] and other) <> 0 then strong := Black;
  if BitCount(board.Occupancy[strong xor 1] and board.Pieses[Pawn]) <> 1 then Exit;
  if board.Pieses[Queen] <> 0 then
  begin
    if n = 4 then Exit(aeKQKP);
    Exit(aeKQPKP);
  end;
  if n = 5 then Exit(aeKRPKP);
end;

function AtomicBitbaseScore(const board: TBoard; ending: TAtomicEnding;
  strong: integer; out score: integer): boolean;
var flip, sq, plies: integer;
begin
  score := 0;
  flip := 56 * strong;
  sq := BitScanForward(board.Pieses[Pawn] or board.Pieses[Queen]) xor flip;
  plies := AtomicDistance(ending = aeKPK, board.KingSq[strong] xor flip, sq,
    board.KingSq[strong xor 1] xor flip, board.SideToMove xor strong);
  if plies = -2 then Exit(false);
  if plies = -1 then Exit(true);
  // Mate takes priority on ply 100. A pawn can reset the clock, so
  // fall back to normal evaluation when DTM alone cannot settle KPK.
  if board.Rule50 + plies > 100 then Exit(ending = aeKQK);
  score := 12000 - 10 * plies;
  if board.SideToMove <> strong then score := -score;
  Result := true;
end;

function AtomicEvaluateEnding(var board: TBoard; ending: TAtomicEnding;
  strong, neural: integer): integer;
var sk, wk, flip, sq, sign, edge, separation, target, weakPawn, win: integer;
begin
  Result := neural;
  if ending = aeNone then Exit;
  if ending in [aeKPK, aeKQK] then
  begin
    if not AtomicBitbaseScore(board, ending, strong, Result) then Result := neural;
    Exit;
  end;
  flip := 56 * strong;
  sk := board.KingSq[strong] xor flip;
  wk := board.KingSq[strong xor 1] xor flip;
  if board.SideToMove = strong then sign := 1 else sign := -1;

  // Everything below is a heuristic. Avoid overriding immediate tactics.
  if AtomicInCheck(board.SideToMove, board) or AtomicHasWinningCapture(board, win)
     or AtomicUnderBlastThreat(board) then Exit;
  if ending = aeKXK then
  begin
    edge := Min(Min(wk mod 8, 7 - wk mod 8), Min(wk div 8, 7 - wk div 8));
    separation := Max(Abs(sk mod 8 - wk mod 8), Abs(sk div 8 - wk div 8));
    target := board.NonPawnMat[strong] + PawnValueEnd * BitCount(board.Pieses[Pawn])
            + 30 * (3 - edge) + 15 * (separation - 1);
  end
  else
  begin
    weakPawn := BitScanForward(board.Pieses[Pawn] and board.Occupancy[strong xor 1]) xor flip;
    if weakPawn < a3 then Exit; // promotion race
    target := QueenValueEnd - PawnValueEnd * (6 - weakPawn div 8);
    if ending = aeKQKP then Dec(target, PawnValueEnd);
    if ending = aeKRPKP then
    begin
      sq := BitScanForward(board.Pieses[Pawn] and board.Occupancy[strong]) xor flip;
      // Atomkraft's six blocked pawn structures are drawish hints only.
      if (sq in [a3,d3,e3,h3,d4,e4]) and (weakPawn = sq + 8) then target := 0
      else Dec(target, QueenValueEnd - RookValueEnd);
    end;
  end;
  // Limit the influence of unproven material patterns. As in Atomic
  // Stockfish, decrease the estimate towards the 50-move boundary.
  target := sign * target * Max(0, 100 - board.Rule50) div 100;
  Result := neural + EnsureRange((target - neural) div 4, -150, 150);
end;

end.
