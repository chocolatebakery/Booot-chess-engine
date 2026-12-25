unit uAtomicOutcome;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses uBoard;

type
  TAtomicOutcome = (aoOngoing, aoWin, aoLoss, aoCheckmate, aoStalemate,
    aoInsufficientMaterial, aoFiftyMove, aoInvalid, aoRepetition, aoSeventyFiveMove);
  TAtomicEvaluator = function(var board: TBoard; context: Pointer): integer;
  TAtomicMoveScope = (amsLegal, amsTactical, amsDeferredQuiets);

const
  AtomicMateScore = 32700;

// Results are relative to the side to move. A caller supplies repetition
// history separately; the board alone cannot establish repetition.
function AtomicInsufficientMaterial(color: integer; const board: TBoard): boolean;
function AtomicOutcome(var board: TBoard; claimFiftyMove: boolean): TAtomicOutcome;
// Previous positions only, excluding the current position. History keys must be
// obtained with AtomicRepetitionKey, not the engine's raw position hash.
function AtomicRepetitionKey(var board: TBoard): Int64;
function AtomicOutcomeWithHistory(var board: TBoard; claimDraw: boolean;
  const previousKeys: array of Int64): TAtomicOutcome;
// Reuse the legal list when the caller must also search the position.
function AtomicOutcomeWithLegalMoves(var board: TBoard; claimDraw: boolean;
  const previousKeys: array of Int64; var moves: TMoveList; out count: integer): TAtomicOutcome;
// For ongoing positions, return the key computed before any root restriction.
// In check use amsLegal. amsDeferredQuiets requires a king safety check
// after making each quiet move. All three scopes include every legal EP.
function AtomicSearchOutcome(var board: TBoard; claimDraw: boolean;
  const previousKeys: array of Int64; var moves: TMoveList; out count: integer;
  out key: Int64; scope: TAtomicMoveScope = amsLegal
{$IFDEF ATOMIC_P10_TWOFOLD}
  // Index of the root key. One earlier occurrence at or after it is a draw.
  // The default keeps the rule of the game: two earlier occurrences.
  ; rootIndex: integer = MaxInt
{$ENDIF}
  ): TAtomicOutcome;
// Invoke the evaluator only when no terminal result has been found.
function AtomicScorePosition(var board: TBoard; ply: integer; claimFiftyMove: boolean;
  evaluator: TAtomicEvaluator; context: Pointer; out outcome: TAtomicOutcome): integer;
function AtomicScorePositionWithHistory(var board: TBoard; ply: integer; claimDraw: boolean;
  const previousKeys: array of Int64; evaluator: TAtomicEvaluator; context: Pointer;
  out outcome: TAtomicOutcome): integer;

implementation

uses uAtomicBoard, uHash;

function AtomicInsufficientMaterial(color: integer; const board: TBoard): boolean;
var sq, p, typ, pieceColor, ourCount, theirCount, nonKingCount, minorCount: integer;
    ownPawnsQueens, onlyBishops, onlyKnights: boolean;
    whiteDark, whiteLight, blackDark, blackLight, dark: boolean;
begin
  // An opponent without a king has already lost; this is not a draw.
  if board.KingSq[color xor 1] = NonSq then Exit(false);
  ourCount := 0;
  theirCount := 0;
  nonKingCount := 0;
  minorCount := 0;
  ownPawnsQueens := false;
  onlyBishops := true;
  onlyKnights := true;
  whiteDark := false; whiteLight := false;
  blackDark := false; blackLight := false;
  for sq := 0 to 63 do
  begin
    p := board.Pos[sq];
    if p = Empty then Continue;
    typ := TypOfPiese[p];
    if typ = King then Continue;
    if p > 0 then pieceColor := White else pieceColor := Black;
    if pieceColor = color then Inc(ourCount) else Inc(theirCount);
    Inc(nonKingCount);
    if (typ = Knight) or (typ = Bishop) or (typ = Rook) then Inc(minorCount);
    if (pieceColor = color) and ((typ = Pawn) or (typ = Queen)) then ownPawnsQueens := true;
    if typ <> Bishop then onlyBishops := false;
    if typ <> Knight then onlyKnights := false;
    if typ = Bishop then
    begin
      dark := ((sq mod 8 + sq div 8) and 1) = 0;
      if pieceColor = White then
      begin if dark then whiteDark := true else whiteLight := true; end
      else
      begin if dark then blackDark := true else blackLight := true; end;
    end;
  end;
  if ourCount = 0 then Exit(true);
  if theirCount > 0 then
  begin
    if onlyBishops then
    begin
      if not whiteDark then Exit(not blackLight);
      if not whiteLight then Exit(not blackDark);
    end;
    Exit(false);
  end;
  if ownPawnsQueens then Exit(false);
  if minorCount = 1 then Exit(true);
  if onlyKnights then Exit(nonKingCount <= 2);
  Result := false;
end;

function AtomicOutcomeAndMoves(var board: TBoard; claimFiftyMove: boolean;
  var moves: TMoveList; out count: integer; scope: TAtomicMoveScope = amsLegal): TAtomicOutcome;
var us: integer; hasMove: boolean;
begin
  count := 0;
  us := board.SideToMove;
  if (board.KingSq[White] = NonSq) and (board.KingSq[Black] = NonSq) then Exit(aoInvalid);
  if board.KingSq[us] = NonSq then Exit(aoLoss);
  if board.KingSq[us xor 1] = NonSq then Exit(aoWin);
  if scope = amsTactical then hasMove := AtomicQuiescenceMoves(board, moves, count)
  else
  begin
    count := AtomicCandidates(board, moves, scope = amsDeferredQuiets);
    hasMove := count > 0;
  end;
  if not hasMove and AtomicInCheck(us, board) then Exit(aoCheckmate);
  // The side with a pawn or queen always has sufficient material. Only
  // ambiguous endings need the original per-colour square scan.
  if (board.Pieses[Pawn] or board.Pieses[Queen]) = 0 then
    if AtomicInsufficientMaterial(White, board) and AtomicInsufficientMaterial(Black, board) then
      Exit(aoInsufficientMaterial);
  if not hasMove then Exit(aoStalemate);
  if board.Rule50 >= 150 then Exit(aoSeventyFiveMove);
  if claimFiftyMove and (board.Rule50 >= 100) then Exit(aoFiftyMove);
  Result := aoOngoing;
end;

function AtomicOutcome(var board: TBoard; claimFiftyMove: boolean): TAtomicOutcome;
var moves: TMoveList; count: integer;
begin
  Result := AtomicOutcomeAndMoves(board, claimFiftyMove, moves, count);
end;

function AtomicScorePosition(var board: TBoard; ply: integer; claimFiftyMove: boolean;
  evaluator: TAtomicEvaluator; context: Pointer; out outcome: TAtomicOutcome): integer;
begin
  outcome := AtomicOutcome(board, claimFiftyMove);
  case outcome of
    aoWin: Result := AtomicMateScore - ply;
    aoLoss, aoCheckmate: Result := -AtomicMateScore + ply;
    aoOngoing: Result := evaluator(board, context);
  else
    Result := 0;
  end;
end;

function AtomicScorePositionWithHistory(var board: TBoard; ply: integer; claimDraw: boolean;
  const previousKeys: array of Int64; evaluator: TAtomicEvaluator; context: Pointer;
  out outcome: TAtomicOutcome): integer;
begin
  outcome := AtomicOutcomeWithHistory(board, claimDraw, previousKeys);
  case outcome of
    aoWin: Result := AtomicMateScore - ply;
    aoLoss, aoCheckmate: Result := -AtomicMateScore + ply;
    aoOngoing: Result := evaluator(board, context);
  else
    Result := 0;
  end;
end;

function RepetitionKeyWithMoves(const board: TBoard; const moves: TMoveList; count: integer): Int64;
var i, move: integer; canEnPassant: boolean;
begin
  Result := board.Key;
  if board.EnPassSq = NonSq then Exit;
  canEnPassant := false;
  for i := 0 to count - 1 do
  begin
    move := moves[i].move;
    if ((move and CaptureFlag) <> 0) and (((move shr 6) and 63) = board.EnPassSq) and
       (board.Pos[board.EnPassSq] = Empty) then
    begin
      canEnPassant := true;
      Break;
    end;
  end;
  if not canEnPassant then Result := Result xor EnnPassZobr[board.EnPassSq];
end;

function AtomicRepetitionKey(var board: TBoard): Int64;
var moves: TMoveList; count: integer;
begin
  if board.EnPassSq = NonSq then Exit(board.Key);
  count := AtomicLegalMoves(board, moves);
  Result := RepetitionKeyWithMoves(board, moves, count);
end;

function AtomicOutcomeWithLegalMoves(var board: TBoard; claimDraw: boolean;
  const previousKeys: array of Int64; var moves: TMoveList; out count: integer): TAtomicOutcome;
var key: Int64;
begin
  Result := AtomicSearchOutcome(board, claimDraw, previousKeys, moves, count, key);
end;

function AtomicSearchOutcome(var board: TBoard; claimDraw: boolean;
  const previousKeys: array of Int64; var moves: TMoveList; out count: integer;
  out key: Int64; scope: TAtomicMoveScope
{$IFDEF ATOMIC_P10_TWOFOLD}
  ; rootIndex: integer
{$ENDIF}
  ): TAtomicOutcome;
var i, repeats: integer;
begin
  Result := AtomicOutcomeAndMoves(board, claimDraw, moves, count, scope);
  if Result <> aoOngoing then Exit;
  key := RepetitionKeyWithMoves(board, moves, count);
  repeats := 0;
  for i := 0 to High(previousKeys) do
    if previousKeys[i] = key then Inc(repeats);
{$IFDEF ATOMIC_P10_TWOFOLD}
  if (repeats >= 1) and (rootIndex <> MaxInt) then
    for i := High(previousKeys) downto rootIndex do
      if previousKeys[i] = key then Exit(aoRepetition);
{$ENDIF}
  if (repeats >= 4) or (claimDraw and (repeats >= 2)) then Result := aoRepetition;
end;

function AtomicOutcomeWithHistory(var board: TBoard; claimDraw: boolean;
  const previousKeys: array of Int64): TAtomicOutcome;
var moves: TMoveList; count: integer;
begin
  Result := AtomicOutcomeWithLegalMoves(board, claimDraw, previousKeys, moves, count);
end;

end.
