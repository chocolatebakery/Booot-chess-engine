unit uAtomicBlast;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses uBoard;

// Tactical predicates only. Resolve game outcomes and draws separately.
// The list variant accepts already validated captures, including restricted
// root lists, and preserves their order and the exact promotion suffix.
function AtomicWinningCaptureInList(const board: TBoard; const moves: TMoveList;
  count: integer; out win: integer): boolean;
function AtomicHasWinningCapture(var board: TBoard; out win: integer): boolean;
function AtomicUnderBlastThreat(var board: TBoard): boolean;
// The caller supplies a legal move. Both functions leave the position intact.
function AtomicCreatesBlastThreat(move: integer; var board: TBoard): boolean;
function AtomicResolvesBlastThreat(move: integer; var board: TBoard): boolean;

implementation

uses uAtomicBoard, uBitBoards, uAttacks;

function BlastCentres(const board: TBoard; us: integer): TBitBoard; inline;
begin
  if (board.KingSq[White] = NonSq) or (board.KingSq[Black] = NonSq) then Exit(0);
  Result := KingAttacks[board.KingSq[us xor 1]] and
    not (KingAttacks[board.KingSq[us]] or Only[board.KingSq[us]]);
end;

function AtomicWinningCaptureInList(const board: TBoard; const moves: TMoveList;
  count: integer; out win: integer): boolean;
var i, move: integer; centres: TBitBoard;
begin
  win := 0;
  centres := BlastCentres(board, board.SideToMove);
  for i := 0 to count - 1 do
  begin
    move := moves[i].move;
    if ((move and CaptureFlag) <> 0) and ((centres and Only[(move shr 6) and 63]) <> 0) then
    begin
      win := move;
      Exit(true);
    end;
  end;
  Result := false;
end;

function WinningFor(var board: TBoard; us: integer; out win: integer): boolean;
var centres, targets, attackers: TBitBoard; dest, source: integer;
begin
  win := 0;
  centres := BlastCentres(board, us);
  targets := centres and board.Occupancy[us xor 1];
  // An immediate explosion wins even when moving a pinned piece or
  // leaving a direct attack on the surviving king. Kings cannot capture.
  while targets <> 0 do
  begin
    dest := BitScanForward(targets);
    targets := targets and (targets - 1);
    attackers := SquareAttackedBB(dest, board.AllPieses, board) and board.Occupancy[us]
      and not Only[board.KingSq[us]];
    if attackers = 0 then Continue;
    source := BitScanForward(attackers);
    win := CaptureFlag or source or (dest shl 6);
    if (TypOfPiese[board.Pos[source]] = Pawn) and ((dest < 8) or (dest >= 56)) then
      win := win or (Queen shl 12);
    Exit(true);
  end;
  // Only the actual side to move owns this right. The empty destination
  // is the explosion centre, not the square of the bypassed pawn.
  dest := board.EnPassSq;
  if (us = board.SideToMove) and (dest <> NonSq) and ((centres and Only[dest]) <> 0) then
  begin
    attackers := PawnAttacks[us xor 1, dest] and board.Pieses[Pawn] and board.Occupancy[us];
    if attackers <> 0 then
    begin
      win := CaptureFlag or BitScanForward(attackers) or (dest shl 6);
      Exit(true);
    end;
  end;
  Result := false;
end;

function AtomicHasWinningCapture(var board: TBoard; out win: integer): boolean;
begin
  Result := WinningFor(board, board.SideToMove, win);
end;

function AtomicUnderBlastThreat(var board: TBoard): boolean;
var win: integer;
begin
  // Give the opponent the move on this placement, without making a null
  // move, advancing clocks, transferring EP or modifying real history.
  Result := WinningFor(board, board.SideToMove xor 1, win);
end;

function AtomicCreatesBlastThreat(move: integer; var board: TBoard): boolean;
var undo: TAtomicUndo; win: integer;
begin
  if AtomicHasWinningCapture(board, win) then Exit(false);
  AtomicMakeMove(move, board, undo);
  Result := AtomicUnderBlastThreat(board);
  AtomicUnmakeMove(board, undo);
end;

function AtomicResolvesBlastThreat(move: integer; var board: TBoard): boolean;
var undo: TAtomicUndo; win: integer;
begin
  if not AtomicUnderBlastThreat(board) then Exit(false);
  AtomicMakeMove(move, board, undo);
  Result := (board.KingSq[board.SideToMove] = NonSq) or not AtomicHasWinningCapture(board, win);
  AtomicUnmakeMove(board, undo);
end;

end.
