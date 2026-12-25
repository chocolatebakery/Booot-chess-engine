unit uAtomicPawnitisation;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses uBoard;

type
  TPawnitisation = (paOther, paTarget, paTactical, paUnstable, paCramped, paStable, paIsolated);
const
  PawnitisationName: array[TPawnitisation] of string =
    ('other', 'target', 'tactical', 'unstable', 'cramped', 'stable', 'isolated');

// Evaluation only, after AtomicOutcome. Never adjudicate a draw from this.
function PawnitisationMaterial(const board: TBoard): boolean; inline;
function AtomicPawnitisation(var board: TBoard; out strong: integer): TPawnitisation;
function ScalePawnitisation(var board: TBoard; raw: integer; out kind: TPawnitisation): integer;

implementation

uses uBitBoards, uAtomicBoard, uAtomicBlast;

function PawnitisationMaterial(const board: TBoard): boolean; inline;
begin
  Result := ((board.Pieses[Knight] or board.Pieses[Rook] or board.Pieses[Queen]) = 0)
    and (board.Pieses[Pawn] <> 0) and (BitCount(board.Pieses[Bishop]) <= 1);
end;

function Pop(var mask: TBitBoard): integer; inline;
begin
  Result := BitScanForward(mask);
  mask := mask xor Only[Result];
end;

// A defensive explosion can also remove the bishop. Keep the evaluation
// near zero when all survivors are isolated opposing pairs on the same
// files. No pawn can get past its counterpart and kings cannot capture.
function IsolatedPairs(const board: TBoard): boolean;
var us, them, blockers, fileMask: TBitBoard;
    sq, fileNo: integer;
begin
  us := board.Occupancy[White] and board.Pieses[Pawn];
  them := board.Occupancy[Black] and board.Pieses[Pawn];
  if (BitCount(us) <> BitCount(them)) or (BitCount(us) > 2) then Exit(false);
  while us <> 0 do
  begin
    sq := Pop(us);
    fileNo := 1 + sq mod 8;
    fileMask := FilesBB[fileNo];
    if (us and (fileMask or IsolatedBB[sq])) <> 0 then Exit(false);
    blockers := them and fileMask and ForwardBB[White,sq];
    if BitCount(blockers) <> 1 then Exit(false);
    them := them xor blockers;
  end;
  Result := them = 0;
end;

// Illion's stability test in a reduced pawn model. The defender waits
// and takes at first contact. The attacker chooses which file to push.
// An Atomic exchange removes both pawns, so retry all surviving files:
// removing a defender may unlock a previously blocked pawn.
// Ignore pieces as blockers. Search handles actual captures, pins and EP.
function Stable(attack, defence: TBitBoard; strong: integer; var budget: integer): boolean;
var todo, stoppers, replies: TBitBoard;
    sq, nearest, victim, dest: integer; held: boolean;
begin
  if attack = 0 then Exit(true);
  if budget <= 0 then Exit(false);
  Dec(budget);
  todo := defence;
  while todo <> 0 do
    if (PasserBB[strong xor 1, Pop(todo)] and attack) = 0 then Exit(false);
  todo := attack;
  while todo <> 0 do
  begin
    sq := Pop(todo);
    stoppers := PasserBB[strong, sq] and defence;
    if stoppers = 0 then Exit(false);
    // At an existing contact the bishop side may already have the
    // choice of capture. Test every exchange and also pushing past it.
    replies := PawnAttacks[strong,sq] and defence;
    if replies <> 0 then
    begin
      while replies <> 0 do
      begin
        victim := Pop(replies);
        if not Stable(attack xor Only[sq], defence xor Only[victim], strong, budget) then Exit(false);
      end;
      dest := sq + 8 - 16 * strong;
      if not Stable((attack xor Only[sq]) or Only[dest], defence, strong, budget) then Exit(false);
      Continue;
    end;
    if strong = White then nearest := BitScanForward(stoppers)
    else nearest := BitScanBackward(stoppers);
    // All defending pawns are on one colour. A direct block and a
    // diagonal contact cannot occur on the same rank.
    if (nearest mod 8) = (sq mod 8) then Continue;
    replies := stoppers and RanksBB[1 + nearest div 8];
    held := false;
    while replies <> 0 do
    begin
      victim := Pop(replies);
      if Stable(attack xor Only[sq], defence xor Only[victim], strong, budget) then
      begin
        held := true;
        Break;
      end;
    end;
    if not held then Exit(false);
  end;
  Result := true;
end;

// Require a nearby pair of waiting squares outside the bishop's colour.
// Exclude pawn attacks and the blast zones of impending pawn exchanges.
// A king inside such a zone could prevent its own pawn from capturing.
function WaitingRoom(const board: TBoard; attack, defence, safeColour: TBitBoard;
  strong: integer): boolean;
var safe, starts, forbidden: TBitBoard;
    sq, step, dest, weakKing, advance, horizon: integer;
begin
  weakKing := board.KingSq[strong xor 1];
  step := 8 - 16 * strong;
  forbidden := board.AllPieses xor Only[weakKing];
  while attack <> 0 do
  begin
    sq := Pop(attack);
    forbidden := forbidden or PawnAttacks[strong,sq];
    dest := sq;
    // Include a double step. If our king blocks the defending pawn's
    // two-square escape, its only advance changes colour. In that case
    // also look one push ahead for a blast zone trapping the other king.
    horizon := 1 + Ord((Only[sq] and RanksBB[2 + 5 * strong]) <> 0);
    if (board.SideToMove = strong) and (sq div 8 = 3 + strong) and
       ((PawnAttacks[strong,sq] and Only[board.KingSq[strong]]) <> 0) and
       ((Only[board.KingSq[strong] + 2 * step] and defence) <> 0) then
      horizon := 2;
    for advance := 1 to horizon do
    begin
      Inc(dest, step);
      if (dest < a2) or (dest > h7) or ((defence and Only[dest]) <> 0) then Break;
      if (PawnAttacks[strong,dest] and defence) <> 0 then
      begin
        if (KingAttacks[dest] and Only[weakKing]) <> 0 then Exit(false);
        forbidden := forbidden or KingAttacks[dest] or Only[dest];
        Break;
      end;
    end;
  end;
  safe := safeColour and not forbidden;
  starts := safe and (Only[weakKing] or KingAttacks[weakKing]);
  while starts <> 0 do
    if (KingAttacks[Pop(starts)] and safe) <> 0 then Exit(true);
  Result := false;
end;

function AtomicPawnitisation(var board: TBoard; out strong: integer): TPawnitisation;
var attack, defence, safeColour, todo, files: TBitBoard;
    win, side, sq, budget: integer;
begin
  strong := White;
  if not PawnitisationMaterial(board) or (board.KingSq[White] = NonSq)
    or (board.KingSq[Black] = NonSq) then Exit(paOther);
  if board.Pieses[Bishop] = 0 then
  begin
    if IsolatedPairs(board) and not AtomicInCheck(board.SideToMove, board) then Exit(paIsolated);
    Exit(paOther);
  end;
  if (board.Pieses[Bishop] and board.Occupancy[Black]) <> 0 then strong := Black;
  attack := board.Pieses[Pawn] and board.Occupancy[strong];
  defence := board.Pieses[Pawn] and board.Occupancy[strong xor 1];
  if BitCount(attack) <> BitCount(defence) then Exit(paOther);
  if (board.Pieses[Bishop] and DarkSquaresBB) <> 0 then safeColour := LightSquaresBB
  else safeColour := DarkSquaresBB;
  if (defence and not safeColour) <> 0 then Exit(paTarget);
  // MakeMove records every double push. Only a potential EP capture
  // changes the pawn exchanges considered below.
  if (board.EnPassSq <> NonSq) and
    ((PawnAttacks[board.SideToMove xor 1, board.EnPassSq] and
      board.Pieses[Pawn] and board.Occupancy[board.SideToMove]) <> 0) then Exit(paTactical);
  if AtomicInCheck(board.SideToMove, board)
    or AtomicHasWinningCapture(board, win) or AtomicUnderBlastThreat(board) then Exit(paTactical);
  for side := White to Black do
  begin
    files := 0;
    todo := board.Pieses[Pawn] and board.Occupancy[side];
    while todo <> 0 do
    begin
      sq := Pop(todo);
      if (files and Only[sq]) <> 0 then Exit(paUnstable); // doubled pawns
      files := files or FilesBB[1 + sq mod 8];
    end;
  end;
  budget := 128;
  if not Stable(attack, defence, strong, budget) then Exit(paUnstable);
  if not WaitingRoom(board, attack, defence, safeColour, strong) then Exit(paCramped);
  Result := paStable;
end;

function ScalePawnitisation(var board: TBoard; raw: integer; out kind: TPawnitisation): integer;
var strong: integer;
begin
  Result := raw;
  kind := AtomicPawnitisation(board, strong);
  if kind = paIsolated then Exit(0);
  // Only discount an apparent advantage for the bishop. Preserve
  // counterplay for the defender and leave a gradient for move choice.
  if (kind = paStable) and ((raw > 0) = (strong = board.SideToMove)) then
    Result := raw div 64;
end;

end.
