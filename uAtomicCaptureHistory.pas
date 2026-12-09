unit uAtomicCaptureHistory;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses uBoard;

const AtomicCaptureHistoryDivisor = 16384;

type
  TAtomicCaptureHistory = array[-King..King, 0..63, Empty..King] of SmallInt;
  PAtomicCaptureHistory = ^TAtomicCaptureHistory;

function AtomicCaptureVictim(const board: TBoard; move: integer): integer;
function AtomicCaptureHistoryScore(const history: TAtomicCaptureHistory;
  const board: TBoard; move: integer): integer;
procedure AtomicCaptureHistoryUpdate(var history: TAtomicCaptureHistory;
  const board: TBoard; move, bonus: integer);
procedure AtomicBoootUpdateCaptures(var history: TAtomicCaptureHistory;
  const board: TBoard; bestMove, depth, margin: integer;
  const oldCaptures: TMoveList; captureCount: integer);

implementation

uses uAtomicContinuation;

function AtomicCaptureVictim(const board: TBoard; move: integer): integer;
begin
  Result := Empty;
  if (move and CaptureFlag) = 0 then Exit;
  Result := TypOfPiese[board.Pos[(move shr 6) and 63]];
  // En passant has an empty destination but captures a pawn.
  if Result = Empty then Result := Pawn;
end;

function AtomicCaptureHistoryScore(const history: TAtomicCaptureHistory;
  const board: TBoard; move: integer): integer;
var piece, victim: integer;
begin
  Result := 0;
  if (move and CaptureFlag) = 0 then Exit;
  piece := board.Pos[move and 63];
  victim := AtomicCaptureVictim(board, move);
  if piece = Empty then Exit;
  Result := history[piece, (move shr 6) and 63, victim] div 16;
end;

procedure AtomicCaptureHistoryUpdate(var history: TAtomicCaptureHistory;
  const board: TBoard; move, bonus: integer);
var piece, victim, dest, value: integer;
begin
  if (move and CaptureFlag) = 0 then Exit;
  piece := board.Pos[move and 63];
  if piece = Empty then Exit;
  victim := AtomicCaptureVictim(board, move);
  dest := (move shr 6) and 63;
  if bonus > AtomicCaptureHistoryDivisor then bonus := AtomicCaptureHistoryDivisor;
  if bonus < -AtomicCaptureHistoryDivisor then bonus := -AtomicCaptureHistoryDivisor;
  value := history[piece, dest, victim];
  value := value + bonus - value * Abs(bonus) div AtomicCaptureHistoryDivisor;
  history[piece, dest, victim] := value;
end;

procedure AtomicBoootUpdateCaptures(var history: TAtomicCaptureHistory;
  const board: TBoard; bestMove, depth, margin: integer;
  const oldCaptures: TMoveList; captureCount: integer);
var bonus, bonusDepth, i: integer;
begin
  if bestMove = 0 then Exit;
  bonusDepth := depth;
  if margin >= 80 then Inc(bonusDepth); // uSort.DepthMargin
  bonus := AtomicBoootContinuationBonus(bonusDepth);
  if (bestMove and CaptureFlag) <> 0 then
    AtomicCaptureHistoryUpdate(history, board, bestMove, bonus);
  for i := 0 to captureCount - 1 do
    if oldCaptures[i].move <> bestMove then
      AtomicCaptureHistoryUpdate(history, board, oldCaptures[i].move, -bonus);
end;

end.
