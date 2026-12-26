unit uAtomicBoard;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

// Atomic move generation and incremental board updates, kept separate from
// orthodox search until its callers and state are adapted.
interface

uses uBoard, uBitBoards;

type
  TAtomicSquareChange = packed record
    Square: Byte;
    BeforePiece, AfterPiece: ShortInt;
  end;
  TAtomicUndo = record
    SideToMove, EnPassSq, CastleRights, Rule50, MoveNum, CapturedPiese, nullcnt: integer;
    Key, PawnKey: Int64;
    NonPawnKey: array[White..Black] of Int64;
    CheckersBB: TBitBoard;
    ChangeCount: integer;
    Changes: array[0..9] of TAtomicSquareChange;
  end;

procedure AtomicRefresh(var board: TBoard);
function AtomicInCheck(color: integer; var board: TBoard): boolean;
procedure AtomicMakeMove(move: integer; var board: TBoard; var undo: TAtomicUndo);
procedure AtomicUnmakeMove(var board: TBoard; const undo: TAtomicUndo);
function AtomicLegalMoves(var board: TBoard; var moves: TMoveList): integer;
// Search only. With deferred validation a nonempty list still guarantees
// a legal move, but quiet candidates must be checked after making them.
function AtomicCandidates(var board: TBoard; var moves: TMoveList; deferQuiets: boolean): integer;
// Outside check only. A sufficient condition for at least one legal move.
function AtomicFreePawnPush(const board: TBoard): boolean;
// Outside check only. Return whether *any* legal move exists, even when
// the list of legal captures and promotions is empty.
function AtomicQuiescenceMoves(var board: TBoard; var moves: TMoveList; out count: integer): boolean;
// Match a complete UCI move against the legal list before changing the board.
function AtomicTryUciMove(const text: string; var board: TBoard; var undo: TAtomicUndo): boolean;
function AtomicPerft(var board: TBoard; depth: integer): Int64;

implementation

uses uAttacks, uHash;

function AtomicCheckers(color, king: integer; occupied: TBitBoard; var board: TBoard): TBitBoard; inline;
var other: integer;
begin
  other := board.KingSq[color xor 1];
  if (king = NonSq) or (other = NonSq) then Exit(0);
  if (KingAttacks[king] and Only[other]) <> 0 then Exit(0);
  Result := SquareAttackedBB(king, occupied, board) and board.Occupancy[color xor 1];
end;

function AtomicInCheck(color: integer; var board: TBoard): boolean;
begin
  Result := AtomicCheckers(color, board.KingSq[color], board.AllPieses, board) <> 0;
end;

procedure AtomicRefresh(var board: TBoard);
var sq, p, typ, color: integer;
begin
  for typ := Pawn to Queen do board.Pieses[typ] := 0;
  board.Occupancy[White] := 0;
  board.Occupancy[Black] := 0;
  board.KingSq[White] := NonSq;
  board.KingSq[Black] := NonSq;
  board.NonPawnMat[White] := 0;
  board.NonPawnMat[Black] := 0;
  for sq := a1 to h8 do
  begin
    p := board.Pos[sq];
    if p = Empty then Continue;
    if p > 0 then color := White else color := Black;
    typ := TypOfPiese[p];
    board.Occupancy[color] := board.Occupancy[color] or Only[sq];
    if typ = King then board.KingSq[color] := sq
    else
    begin
      board.Pieses[typ] := board.Pieses[typ] or Only[sq];
      board.NonPawnMat[color] := board.NonPawnMat[color] + PieseTypValue[typ];
    end;
  end;
  board.AllPieses := board.Occupancy[White] or board.Occupancy[Black];
  board.Key := CalcPosKey(board);
  board.PawnKey := CalcPawnKey(board);
  board.NonPawnKey[White] := CalcNonPawnKey(White, board);
  board.NonPawnKey[Black] := CalcNonPawnKey(Black, board);
  board.CheckersBB := AtomicCheckers(board.SideToMove, board.KingSq[board.SideToMove],
    board.AllPieses, board);
end;

// Undo restores the four saved keys directly. Only make needs Zobrist updates.
procedure TogglePiece(var board: TBoard; square, piece: integer; adding, updateKeys: boolean); inline;
var color, typ: integer; bit, z: Int64;
begin
  if piece = Empty then Exit;
  if piece > 0 then color := White else color := Black;
  typ := TypOfPiese[piece];
  bit := Only[square];
  board.Occupancy[color] := board.Occupancy[color] xor bit;
  board.AllPieses := board.AllPieses xor bit;
  if typ = King then
  begin
    if adding then board.KingSq[color] := square else board.KingSq[color] := NonSq;
  end
  else
  begin
    board.Pieses[typ] := board.Pieses[typ] xor bit;
    if adding then Inc(board.NonPawnMat[color], PieseTypValue[typ])
    else Dec(board.NonPawnMat[color], PieseTypValue[typ]);
  end;
  if updateKeys then
  begin
    z := PieseZobr[color, typ, square];
    board.Key := board.Key xor z;
    if typ = Pawn then board.PawnKey := board.PawnKey xor z
    else board.NonPawnKey[color] := board.NonPawnKey[color] xor z;
  end;
end;

procedure ChangeSquare(var board: TBoard; square, newPiece: integer; var undo: TAtomicUndo);
var oldPiece: integer;
begin
  oldPiece := board.Pos[square];
  if oldPiece = newPiece then Exit;
  // A capture changes at most the source, centre and eight neighbouring
  // squares; castling changes four. No changed square is recorded twice.
  if undo.ChangeCount >= Length(undo.Changes) then RunError(201);
  undo.Changes[undo.ChangeCount].Square := square;
  undo.Changes[undo.ChangeCount].BeforePiece := oldPiece;
  undo.Changes[undo.ChangeCount].AfterPiece := newPiece;
  Inc(undo.ChangeCount);
  TogglePiece(board, square, oldPiece, false, true);
  board.Pos[square] := newPiece;
  TogglePiece(board, square, newPiece, true, true);
end;

// A quiet move preserves material. Toggle both squares at once and retain
// the same two ordered changes for the incremental NNUE accumulator.
procedure Relocate(var board: TBoard; color, typ, fromSq, destSq: integer); inline;
var mask: TBitBoard;
begin
  mask := Only[fromSq] or Only[destSq];
  board.Occupancy[color] := board.Occupancy[color] xor mask;
  board.AllPieses := board.AllPieses xor mask;
  if typ = King then board.KingSq[color] := destSq
  else board.Pieses[typ] := board.Pieses[typ] xor mask;
  board.Pos[destSq] := board.Pos[fromSq];
  board.Pos[fromSq] := Empty;
end;

procedure MakeQuiet(var board: TBoard; color, typ, fromSq, destSq: integer; var undo: TAtomicUndo); inline;
var z: Int64;
begin
  undo.ChangeCount := 2;
  undo.Changes[0].Square := fromSq;
  undo.Changes[0].BeforePiece := board.Pos[fromSq];
  undo.Changes[0].AfterPiece := Empty;
  undo.Changes[1].Square := destSq;
  undo.Changes[1].BeforePiece := Empty;
  undo.Changes[1].AfterPiece := board.Pos[fromSq];
  Relocate(board, color, typ, fromSq, destSq);
  z := PieseZobr[color, typ, fromSq] xor PieseZobr[color, typ, destSq];
  board.Key := board.Key xor z;
  if typ = Pawn then board.PawnKey := board.PawnKey xor z
  else board.NonPawnKey[color] := board.NonPawnKey[color] xor z;
end;

function CaptureSquare(const board: TBoard; destSq, color: integer): integer; inline;
begin
  if board.Pos[destSq] = Empty then Result := destSq - PawnPush[color]
  else Result := destSq;
end;

function BlastNeighbours(const board: TBoard; destSq: integer): TBitBoard; inline;
begin
  Result := KingAttacks[destSq] and board.AllPieses and not board.Pieses[Pawn];
end;

procedure AtomicMakeMove(move: integer; var board: TBoard; var undo: TAtomicUndo);
var fromSq, destSq, capSq, sq, p, typ, color, rookFrom, rookTo: integer;
    capture: boolean; victims: Int64;
begin
  undo.SideToMove := board.SideToMove;
  undo.EnPassSq := board.EnPassSq;
  undo.CastleRights := board.CastleRights;
  undo.Rule50 := board.Rule50;
  undo.MoveNum := board.MoveNum;
  undo.CapturedPiese := board.CapturedPiese;
  undo.nullcnt := board.nullcnt;
  undo.Key := board.Key;
  undo.PawnKey := board.PawnKey;
  undo.NonPawnKey[White] := board.NonPawnKey[White];
  undo.NonPawnKey[Black] := board.NonPawnKey[Black];
  undo.CheckersBB := board.CheckersBB;
  undo.ChangeCount := 0;
  fromSq := move and 63;
  destSq := (move shr 6) and 63;
  p := board.Pos[fromSq];
  typ := TypOfPiese[p];
  color := board.SideToMove;
  capture := (move and CaptureFlag) <> 0;
  board.CapturedPiese := board.Pos[destSq];
  board.Key := board.Key xor ZColor xor CastleZobr[board.CastleRights];
  if board.EnPassSq <> NonSq then board.Key := board.Key xor EnnPassZobr[board.EnPassSq];
  board.CastleRights := board.CastleRights and CastleRightsSq[fromSq] and CastleRightsSq[destSq];
  board.EnPassSq := NonSq;
  Inc(board.Rule50);
  if (typ = Pawn) or capture then board.Rule50 := 0;
  if color = Black then Inc(board.MoveNum);
  Inc(board.nullcnt);
  if capture then
  begin
    ChangeSquare(board, fromSq, Empty, undo);
    capSq := CaptureSquare(board, destSq, color);
    board.CapturedPiese := board.Pos[capSq];
    ChangeSquare(board, capSq, Empty, undo);
    // The capturing piece also disappears; the centre remains empty.
    victims := BlastNeighbours(board, destSq);
    while victims <> 0 do
    begin
      sq := BitScanForward(victims);
      victims := victims and (victims - 1);
      board.CastleRights := board.CastleRights and CastleRightsSq[sq];
      ChangeSquare(board, sq, Empty, undo);
    end;
  end
  else
  begin
    if (typ = Pawn) and ((move and PromoteFlag) <> 0) then
    begin
      ChangeSquare(board, fromSq, Empty, undo);
      p := (move shr 12) and 7;
      if color = Black then p := -p;
      ChangeSquare(board, destSq, p, undo);
    end
    else MakeQuiet(board, color, typ, fromSq, destSq, undo);
    if (typ = Pawn) and (Abs(destSq - fromSq) = 16) then
      board.EnPassSq := fromSq + PawnPush[color];
    if (typ = King) and (Abs(destSq - fromSq) = 2) then
    begin
      if destSq > fromSq then
      begin rookFrom := fromSq + 3; rookTo := fromSq + 1; end
      else
      begin rookFrom := fromSq - 4; rookTo := fromSq - 1; end;
      p := board.Pos[rookFrom];
      ChangeSquare(board, rookFrom, Empty, undo);
      ChangeSquare(board, rookTo, p, undo);
    end;
  end;
  board.SideToMove := color xor 1;
  board.Key := board.Key xor CastleZobr[board.CastleRights];
  if board.EnPassSq <> NonSq then board.Key := board.Key xor EnnPassZobr[board.EnPassSq];
  board.CheckersBB := AtomicCheckers(board.SideToMove, board.KingSq[board.SideToMove],
    board.AllPieses, board);
end;

procedure AtomicUnmakeMove(var board: TBoard; const undo: TAtomicUndo);
var i, square: integer;
begin
  // Captures leave no piece at the destination, promotions change its
  // type and castling has four changes. Only an ordinary quiet matches.
  if (undo.ChangeCount = 2) and (undo.Changes[1].AfterPiece = undo.Changes[0].BeforePiece) then
    Relocate(board, undo.SideToMove, TypOfPiese[undo.Changes[0].BeforePiece],
      undo.Changes[1].Square, undo.Changes[0].Square)
  else for i := undo.ChangeCount - 1 downto 0 do
  begin
    square := undo.Changes[i].Square;
    TogglePiece(board, square, undo.Changes[i].AfterPiece, false, false);
    board.Pos[square] := undo.Changes[i].BeforePiece;
    TogglePiece(board, square, undo.Changes[i].BeforePiece, true, false);
  end;
  board.SideToMove := undo.SideToMove;
  board.EnPassSq := undo.EnPassSq;
  board.CastleRights := undo.CastleRights;
  board.Rule50 := undo.Rule50;
  board.MoveNum := undo.MoveNum;
  board.CapturedPiese := undo.CapturedPiese;
  board.nullcnt := undo.nullcnt;
  board.CheckersBB := undo.CheckersBB;
  board.Key := undo.Key;
  board.PawnKey := undo.PawnKey;
  board.NonPawnKey[White] := undo.NonPawnKey[White];
  board.NonPawnKey[Black] := undo.NonPawnKey[Black];
end;

function CastleAllowed(var board: TBoard; kingFrom, kingTo, rookFrom: integer;
  emptyMask: TBitBoard; right: integer): boolean;
var temp: TBoard; undo: TAtomicUndo; step, rookPiece: integer;
begin
  Result := false;
  if board.SideToMove = White then rookPiece := Rook else rookPiece := -Rook;
  if ((board.CastleRights and right) = 0) or (board.Pos[rookFrom] <> rookPiece) or
     ((board.AllPieses and emptyMask) <> 0) or AtomicInCheck(board.SideToMove, board) then Exit;
  if kingTo > kingFrom then step := 1 else step := -1;
  temp := board;
  AtomicMakeMove(kingFrom or ((kingFrom + step) shl 6), temp, undo);
  if AtomicInCheck(board.SideToMove, temp) then Exit;
  AtomicMakeMove(kingFrom or (kingTo shl 6), board, undo);
  Result := not AtomicInCheck(undo.SideToMove, board);
  AtomicUnmakeMove(board, undo);
end;

// The generator has already checked castling rights and transit squares.
function LegalCandidate(move, color: integer; var board: TBoard): boolean; inline;
var fromSq, destSq, king, other: integer; occupied, removed: TBitBoard;
begin
  fromSq := move and 63;
  destSq := (move shr 6) and 63;
  king := board.KingSq[color];
  other := board.KingSq[color xor 1];
  if (move and CaptureFlag) <> 0 then
  begin
    // Neither king may capture or be taken directly. Both source and
    // victim vanish, including the off-centre pawn on en passant.
    if (fromSq = king) or (destSq = other) then Exit(false);
    removed := Only[fromSq] or Only[CaptureSquare(board, destSq, color)] or
      BlastNeighbours(board, destSq);
    if (removed and Only[king]) <> 0 then Exit(false);
    if (removed and Only[other]) <> 0 then Exit(true);
    occupied := board.AllPieses and not removed;
  end
  else
  begin
    if fromSq = king then
    begin
      // Only CastleAllowed emits these, after testing the final rook position.
      if Abs(destSq - fromSq) = 2 then Exit(true);
      king := destSq;
    end;
    occupied := (board.AllPieses and not Only[fromSq]) or Only[destSq];
  end;
  // No enemy piece moves. SquareAttackedBB masks attackers by the supplied
  // occupancy, so removed pieces cannot attack and opened rays are visible.
  Result := AtomicCheckers(color, king, occupied, board) = 0;
end;

function AtomicLegalMoves(var board: TBoard; var moves: TMoveList): integer;
begin
  Result := AtomicCandidates(board, moves, false);
end;

function AtomicCandidates(var board: TBoard; var moves: TMoveList; deferQuiets: boolean): integer;
var candidates: TMoveList; count, i, move, color, rights: integer;
begin
  Result := 0;
  if (board.KingSq[White] = NonSq) or (board.KingSq[Black] = NonSq) then Exit;
  color := board.SideToMove;
  // The orthodox castling generator filters attacked squares differently.
  rights := board.CastleRights;
  board.CastleRights := 0;
  count := GeneratePseudoCaptures(0, board.Occupancy[color xor 1], board, candidates);
  count := count + GeneratePseudoMoves(count, not board.AllPieses, board, candidates);
  board.CastleRights := rights;
  if (color = White) and (board.Pos[e1] = King) then
  begin
    if CastleAllowed(board, e1, g1, h1, Only[f1] or Only[g1], WhiteShortCastleMask) then
    begin candidates[count].move := e1 or (g1 shl 6); Inc(count); end;
    if CastleAllowed(board, e1, c1, a1, Only[b1] or Only[c1] or Only[d1], WhiteLongCastleMask) then
    begin candidates[count].move := e1 or (c1 shl 6); Inc(count); end;
  end;
  if (color = Black) and (board.Pos[e8] = -King) then
  begin
    if CastleAllowed(board, e8, g8, h8, Only[f8] or Only[g8], BlackShortCastleMask) then
    begin candidates[count].move := e8 or (g8 shl 6); Inc(count); end;
    if CastleAllowed(board, e8, c8, a8, Only[b8] or Only[c8] or Only[d8], BlackLongCastleMask) then
    begin candidates[count].move := e8 or (c8 shl 6); Inc(count); end;
  end;
  for i := 0 to count - 1 do
  begin
    move := candidates[i].move;
    // Validate all captures (including en passant) and promotions before
    // ordering. Never defer the first legal move, to preserve stalemate.
    if (deferQuiets and (Result > 0) and ((move and CapPromoFlag) = 0)) or
       LegalCandidate(move, color, board) then
    begin
      moves[Result].move := move;
      Inc(Result);
    end;
  end;
end;

function AtomicFreePawnPush(const board: TBoard): boolean;
var us: integer; free: TBitBoard;
begin
  us := board.SideToMove;
  free := board.Pieses[Pawn] and board.Occupancy[us];
  if us = White then free := free and ((not board.AllPieses) shr 8)
  else free := free and ((not board.AllPieses) shl 8);
  // A non-capture cannot explode anything. Removing a pawn outside
  // the king's visible rays cannot expose a slider. A promotion is fine.
  Result := (free <> 0) and
    ((free and not QueenAttacksBB(board.KingSq[us], board.AllPieses)) <> 0);
end;

function AtomicQuiescenceMoves(var board: TBoard; var moves: TMoveList; out count: integer): boolean;
var candidates: TMoveList; n, i, color, rights, promotionRank: integer;
begin
  count := 0;
  if (board.KingSq[White] = NonSq) or (board.KingSq[Black] = NonSq) then Exit(false);
  color := board.SideToMove;
  // Booot splits quiet queen promotions and underpromotions between
  // two generators. Keep their exact order and legality in these rare nodes.
  if color = White then promotionRank := 7 else promotionRank := 2;
  if (board.Pieses[Pawn] and board.Occupancy[color] and RanksBB[promotionRank]) <> 0 then
  begin
    n := AtomicLegalMoves(board, candidates);
    for i := 0 to n - 1 do
      if (candidates[i].move and CapPromoFlag) <> 0 then
      begin
        moves[count].move := candidates[i].move;
        Inc(count);
      end;
    Exit(n > 0);
  end;
  n := GeneratePseudoCaptures(0, board.Occupancy[color xor 1], board, candidates);
  for i := 0 to n - 1 do
    if LegalCandidate(candidates[i].move, color, board) then
    begin
      moves[count].move := candidates[i].move;
      Inc(count);
    end;
  if (count <> 0) or AtomicFreePawnPush(board) then Exit(true);

  // A single quiet move suffices to rule out stalemate. Never accept
  // orthodox castling here without the Atomic transit checks.
  rights := board.CastleRights;
  board.CastleRights := 0;
  n := GeneratePseudoMoves(0, not board.AllPieses, board, candidates);
  board.CastleRights := rights;
  for i := 0 to n - 1 do
    if LegalCandidate(candidates[i].move, color, board) then Exit(true);
  Result := (rights <> 0) and (AtomicLegalMoves(board, candidates) > 0);
end;

function AtomicPerft(var board: TBoard; depth: integer): Int64;
var moves: TMoveList; count, i: integer; undo: TAtomicUndo;
begin
  if depth = 0 then Exit(1);
  Result := 0;
  count := AtomicLegalMoves(board, moves);
  for i := 0 to count - 1 do
  begin
    AtomicMakeMove(moves[i].move, board, undo);
    Result := Result + AtomicPerft(board, depth - 1);
    AtomicUnmakeMove(board, undo);
  end;
end;

function AtomicTryUciMove(const text: string; var board: TBoard; var undo: TAtomicUndo): boolean;
var moves: TMoveList; count, i: integer;
begin
  Result := false;
  count := AtomicLegalMoves(board, moves);
  for i := 0 to count - 1 do
    if StringMove(moves[i].move) = text then
    begin
      AtomicMakeMove(moves[i].move, board, undo);
      Exit(true);
    end;
end;

end.
