unit uAtomicSee;

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

interface

uses uBoard;

type
  TAtomicCaptureTactic = (actMaterial, actOpenLine, actBlastThreat, actCheck,
    actDraw, actCheckmate, actKingBlast);

const
  AtomicSeeMate = 32000;

// Immediate material change caused by a pseudo-legal capture, from the
// moving side's perspective. This is not a full search or legality test.
// En passant uses the empty destination as the explosion centre. Promotions
// by capture do not leave a promoted piece on the board.
function AtomicCaptureGain(move: integer; const Board: TBoard): integer;

// Tactical warning for a legal capture. A surviving friendly slider gains
// a new ray to an enemy piece after the blast. This is a geometric test,
// not a claim that the follow-up is legal, forced or worth material.
function AtomicCaptureOpensLine(move: integer; const board: TBoard): boolean;

// Optional second stage for a legal capture. Keep forcing moves separate
// from material even when a sacrifice gives mate. actMaterial alone is
// never proof that a capture can be pruned.
function AtomicCaptureTactic(move: integer; var board: TBoard): TAtomicCaptureTactic;

// Static exchange on the moved piece. An Atomic capture ends that exchange:
// both capturing and captured pieces explode. After a quiet move, check every
// legal enemy capture that removes the moved piece, including collateral
// explosions and en passant; the opponent may also decline to capture.
// The caller must pass a legal move. This is not a general tactical search.
function AtomicStaticExchange(move: integer; var Board: TBoard): integer;

implementation

uses uBitBoards, uAtomicBoard, uAttacks, uAtomicBlast, uAtomicOutcome;

const
  PieceValues: array[Pawn..Queen] of integer = (100, 300, 300, 500, 900);

// On the original occupancy the capturer may already be in the blast.
// Use a union so that even a neighbouring slider is charged exactly once.
function Victims(fromSq, centre, captured: integer; const board: TBoard): TBitBoard; inline;
begin
  Result := Only[fromSq] or Only[captured] or
    (KingAttacks[centre] and board.AllPieses and not board.Pieses[Pawn]);
end;

function BlastGain(mask: TBitBoard; const board: TBoard): integer; inline;
var sq, piece: integer;
begin
  if (mask and Only[board.KingSq[board.SideToMove]]) <> 0 then Exit(-AtomicSeeMate);
  if (mask and Only[board.KingSq[board.SideToMove xor 1]]) <> 0 then Exit(AtomicSeeMate);
  Result := 0;
  while mask <> 0 do
  begin
    sq := BitScanForward(mask);
    mask := mask xor Only[sq];
    piece := board.Pos[sq];
    if piece > 0 then Inc(Result, PieceValues[piece])
    else Dec(Result, PieceValues[-piece]);
  end;
  if board.SideToMove = White then Result := -Result;
end;

function CaptureMask(move: integer; const board: TBoard): TBitBoard; inline;
var centre, captured: integer;
begin
  centre := (move shr 6) and 63;
  captured := centre;
  if board.Pos[centre] = Empty then Dec(captured, PawnPush[board.SideToMove]);
  Result := Victims(move and 63, centre, captured, board);
end;

function AtomicCaptureGain(move: integer; const board: TBoard): integer;
begin
  Result := BlastGain(CaptureMask(move, board), board);
end;

function AtomicCaptureOpensLine(move: integer; const board: TBoard): boolean;
var occupied, sliders, targets, attacks: TBitBoard; sq, kind, us: integer;
begin
  us := board.SideToMove;
  occupied := board.AllPieses and not CaptureMask(move, board);
  targets := occupied and board.Occupancy[us xor 1];
  sliders := occupied and board.Occupancy[us] and
    (board.Pieses[Bishop] or board.Pieses[Rook] or board.Pieses[Queen]);
  while sliders <> 0 do
  begin
    sq := BitScanForward(sliders);
    sliders := sliders xor Only[sq];
    kind := TypOfPiese[board.Pos[sq]];
    attacks := PieseAttacksBB(us, kind, sq, occupied) and targets;
    if (attacks <> 0) and
       ((attacks and not PieseAttacksBB(us, kind, sq, board.AllPieses)) <> 0) then Exit(true);
  end;
  Result := false;
end;

function AtomicCaptureTactic(move: integer; var board: TBoard): TAtomicCaptureTactic;
var undo: TAtomicUndo; moves: TMoveList; count: integer; key: Int64; scope: TAtomicMoveScope;
begin
  AtomicMakeMove(move, board, undo);
  // A capture resets Rule50 and permanently reduces the number of pieces.
  // No position preceding it can contribute to a new repetition.
  if board.CheckersBB <> 0 then scope := amsLegal else scope := amsTactical;
  case AtomicSearchOutcome(board, true, [], moves, count, key, scope) of
    aoLoss: Result := actKingBlast;
    aoCheckmate: Result := actCheckmate;
    aoOngoing:
      if board.CheckersBB <> 0 then Result := actCheck
      else if AtomicUnderBlastThreat(board) then Result := actBlastThreat
      else Result := actMaterial;
    else Result := actDraw;
  end;
  AtomicUnmakeMove(board, undo);
  if (Result = actMaterial) and AtomicCaptureOpensLine(move, board) then Result := actOpenLine;
end;

// The quiet move has been made. Only captures centred on a moved piece
// or a friendly neighbour can remove it. Adjacent pawns survive. A double
// push also admits the empty en passant centre.
function BestBlastReply(dest, rookSq: integer; var board: TBoard): integer;
var us, them, kingSq, centre, captured, source, gain: integer;
    centres, attackers, mask, occupied: TBitBoard;
begin
  Result := 0;
  us := board.SideToMove;
  them := us xor 1;
  kingSq := board.KingSq[us];
  centres := Only[dest];
  if TypOfPiese[board.Pos[dest]] <> Pawn then
    centres := centres or KingAttacks[dest];
  if rookSq <> NonSq then
    centres := centres or Only[rookSq] or KingAttacks[rookSq];
  centres := centres and board.Occupancy[them] and not Only[board.KingSq[them]];
  if board.EnPassSq <> NonSq then centres := centres or Only[board.EnPassSq];
  centres := centres and not KingAttacks[kingSq];
  while centres <> 0 do
  begin
    centre := BitScanForward(centres);
    centres := centres xor Only[centre];
    captured := centre;
    if centre = board.EnPassSq then
    begin
      Dec(captured, PawnPush[us]);
      attackers := PawnAttacks[them, centre] and board.Pieses[Pawn] and board.Occupancy[us];
    end
    else
      attackers := SquareAttackedBB(centre, board.AllPieses, board) and
        board.Occupancy[us] and not Only[kingSq];
    while attackers <> 0 do
    begin
      source := BitScanForward(attackers);
      attackers := attackers xor Only[source];
      mask := Victims(source, centre, captured, board);
      gain := BlastGain(mask, board);
      if gain <= Result then Continue;
      // A winning explosion takes priority even for a pinned attacker.
      if gain = AtomicSeeMate then Exit(gain);
      // Captures leave no new occupant. Test the surviving king against
      // the exact post-blast occupancy, including newly opened lines.
      occupied := board.AllPieses and not mask;
      if ((KingAttacks[kingSq] and Only[board.KingSq[them]]) = 0) and
         ((SquareAttackedBB(kingSq, occupied, board) and board.Occupancy[them]) <> 0) then Continue;
      Result := gain;
    end;
  end;
end;

function AtomicStaticExchange(move: integer; var board: TBoard): integer;
var undo: TAtomicUndo; fromSq, destSq, typ, rookSq, best: integer;
begin
  if (move and CaptureFlag) <> 0 then Exit(AtomicCaptureGain(move, board));
  fromSq := move and 63;
  destSq := (move shr 6) and 63;
  typ := TypOfPiese[board.Pos[fromSq]];
  Result := 0;
  if (typ = Pawn) and ((move and PromoteFlag) <> 0) then
    Result := PieceValues[(move shr 12) and 7] - PieceValues[Pawn];
  rookSq := NonSq;
  if (typ = King) and (Abs(destSq - fromSq) = 2) then
  begin
    if destSq > fromSq then rookSq := fromSq + 1 else rookSq := fromSq - 1;
  end;
  AtomicMakeMove(move, board, undo);
  best := BestBlastReply(destSq, rookSq, board);
  AtomicUnmakeMove(board, undo);
  if best = AtomicSeeMate then Result := -AtomicSeeMate
  else Dec(Result, best);
end;

end.
