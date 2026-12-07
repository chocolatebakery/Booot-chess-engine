unit uAtomicSee;

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

interface

uses uBoard;

const
  AtomicSeeMate = 32000;

// Immediate material change caused by a pseudo-legal capture, from the
// moving side's perspective. This is not a full search or legality test.
// En passant uses the empty destination as the explosion centre. Promotions
// by capture do not leave a promoted piece on the board.
function AtomicCaptureGain(move: integer; const Board: TBoard): integer;

// Static exchange on the moved piece. An Atomic capture ends that exchange:
// both capturing and captured pieces explode. After a quiet move, check every
// legal enemy capture that removes the moved piece, including collateral
// explosions and en passant; the opponent may also decline to capture.
// The caller must pass a legal move. This is not a general tactical search.
function AtomicStaticExchange(move: integer; var Board: TBoard): integer;

implementation

uses uBitBoards, uAtomicBoard;

const
  PieceValues: array[Pawn..Queen] of integer = (100, 300, 300, 500, 900);

function AtomicCaptureGain(move: integer; const Board: TBoard): integer;
var
  fromSq, destSq, capSq, sq, p, typ, gain, mover: integer;
  ourKingExplodes, theirKingExplodes, affected: boolean;
begin
  fromSq := move and 63;
  destSq := (move shr 6) and 63;
  mover := Board.SideToMove;
  capSq := destSq;
  if Board.Pos[destSq] = Empty then
    capSq := destSq - PawnPush[mover];

  gain := 0;
  ourKingExplodes := false;
  theirKingExplodes := false;
  for sq := a1 to h8 do
  begin
    p := Board.Pos[sq];
    if p = Empty then
      continue;
    typ := TypOfPiese[p];
    affected := (sq = fromSq) or (sq = capSq) or
      (((KingAttacks[destSq] and Only[sq]) <> 0) and (typ <> Pawn));
    if not affected then
      continue;

    if typ = King then
    begin
      if ((p > 0) and (mover = White)) or ((p < 0) and (mover = Black)) then
        ourKingExplodes := true
      else
        theirKingExplodes := true;
    end
    else if ((p > 0) and (mover = White)) or ((p < 0) and (mover = Black)) then
      gain := gain - PieceValues[typ]
    else
      gain := gain + PieceValues[typ];
  end;

  if ourKingExplodes then
    Result := -AtomicSeeMate
  else if theirKingExplodes then
    Result := AtomicSeeMate
  else
    Result := gain;
end;

function AtomicStaticExchange(move: integer; var Board: TBoard): integer;
var undo, replyUndo: TAtomicUndo; moves: TMoveList;
    fromSq, destSq, piece, typ, promoted, rookSq, i, count, gain, best: integer;
    removesMovedPiece, removesRook: boolean;
begin
  if (move and CaptureFlag) <> 0 then Exit(AtomicCaptureGain(move, Board));
  fromSq := move and 63;
  destSq := (move shr 6) and 63;
  piece := Board.Pos[fromSq];
  typ := TypOfPiese[piece];
  Result := 0;
  if (typ = Pawn) and ((move and PromoteFlag) <> 0) then
  begin
    promoted := (move shr 12) and 7;
    Result := PieceValues[promoted] - PieceValues[Pawn];
  end;
  rookSq := NonSq;
  if (typ = King) and (Abs(destSq - fromSq) = 2) then
  begin
    if destSq > fromSq then rookSq := fromSq + 1 else rookSq := fromSq - 1;
  end;
  AtomicMakeMove(move, Board, undo);
  count := AtomicLegalMoves(Board, moves);
  best := 0;
  for i := 0 to count - 1 do
  begin
    if (moves[i].move and CaptureFlag) = 0 then Continue;
    gain := AtomicCaptureGain(moves[i].move, Board);
    if gain <= best then Continue;
    AtomicMakeMove(moves[i].move, Board, replyUndo);
    removesMovedPiece := Board.Pos[destSq] = Empty;
    removesRook := false;
    if rookSq <> NonSq then removesRook := Board.Pos[rookSq] = Empty;
    AtomicUnmakeMove(Board, replyUndo);
    if removesMovedPiece or removesRook then best := gain;
  end;
  AtomicUnmakeMove(Board, undo);
  if best = AtomicSeeMate then Result := -AtomicSeeMate
  else Dec(Result, best);
end;

end.
