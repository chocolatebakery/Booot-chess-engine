program test_atomic_exchange;
{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

uses SysUtils, uBoard, uBitBoards, uAttacks, uAtomicBoard, uAtomicSee, uAtomicOutcome, uAtomicBlast;

const
  StartFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
  Values: array[Pawn..Queen] of integer = (100, 300, 300, 500, 900);
var
  checked, captures, opened: integer;

procedure Require(ok: boolean; const reason: string);
begin
  if not ok then raise Exception.Create(IntToStr(checked) + ' ' + reason);
end;

function Material(const board: TBoard; us: integer): integer;
var sq, p: integer;
begin
  Result := 0;
  for sq := a1 to h8 do
  begin
    p := board.Pos[sq];
    if (p = Empty) or (Abs(p) = King) then Continue;
    if (p > 0) = (us = White) then Inc(Result, Values[Abs(p)])
    else Dec(Result, Values[Abs(p)]);
  end;
end;

// Independent of the SEE mask. Inspect the actual positions before and
// after the capture, looking from each surviving target back to its attackers.
function NewAttack(var before, after: TBoard): boolean;
var sq, us: integer; attackers: TBitBoard;
begin
  us := before.SideToMove;
  for sq := a1 to h8 do
    if (after.Occupancy[us xor 1] and Only[sq]) <> 0 then
    begin
      attackers := SquareAttackedBB(sq, after.AllPieses, after) and after.Occupancy[us];
      if (attackers and not SquareAttackedBB(sq, before.AllPieses, before)) <> 0 then Exit(true);
    end;
  Result := false;
end;

// Slow oracle. Generate every legal reply and measure its real material
// delta only if the moved piece or castling rook actually disappears.
procedure Verify(var board: TBoard; move: integer);
var saved: TBoard; first, reply: TAtomicUndo; moves: TMoveList;
    us, dest, rookDest, start, after, expected, actual, i, n, gain, best: integer;
    line: boolean; tactic: TAtomicCaptureTactic;
begin
  Inc(checked);
  saved := board;
  actual := AtomicStaticExchange(move, board);
  Require(CompareMem(@saved, @board, SizeOf(board)), 'SEE changed board');
  us := board.SideToMove;
  dest := (move shr 6) and 63;
  rookDest := NonSq;
  if (Abs(board.Pos[move and 63]) = King) and (Abs(dest - (move and 63)) = 2) then
    rookDest := (dest + (move and 63)) div 2;
  start := Material(board, us);
  AtomicMakeMove(move, board, first);
  after := Material(board, us);
  expected := after - start;
  if (move and CaptureFlag) <> 0 then
  begin
    Inc(captures);
    if board.KingSq[us xor 1] = NonSq then expected := AtomicSeeMate;
    line := NewAttack(saved, board);
    if line then Inc(opened);
    case AtomicOutcome(board, true) of
      aoLoss: tactic := actKingBlast;
      aoCheckmate: tactic := actCheckmate;
      aoOngoing:
        if AtomicInCheck(board.SideToMove, board) then tactic := actCheck
        else if AtomicUnderBlastThreat(board) then tactic := actBlastThreat
        else if line then tactic := actOpenLine
        else tactic := actMaterial;
      else tactic := actDraw;
    end;
    Require(AtomicCaptureTactic(move, saved) = tactic, 'capture tactic ' + StringMove(move));
    Require(AtomicCaptureOpensLine(move, saved) = line, 'opened line ' + StringMove(move));
  end
  else
  begin
    best := 0;
    n := AtomicLegalMoves(board, moves);
    for i := 0 to n - 1 do
      if (moves[i].move and CaptureFlag) <> 0 then
      begin
        AtomicMakeMove(moves[i].move, board, reply);
        if (board.Pos[dest] = Empty) or ((rookDest <> NonSq) and (board.Pos[rookDest] = Empty)) then
        begin
          gain := after - Material(board, us);
          if board.KingSq[us] = NonSq then gain := AtomicSeeMate;
          if gain > best then best := gain;
        end;
        AtomicUnmakeMove(board, reply);
      end;
    if best = AtomicSeeMate then expected := -AtomicSeeMate else Dec(expected, best);
  end;
  AtomicUnmakeMove(board, first);
  Require(CompareMem(@saved, @board, SizeOf(board)), 'tactic changed board');
  Require(actual = expected, StringMove(move) + ' expected ' + IntToStr(expected) +
    ', got ' + IntToStr(actual));
end;

procedure Fixture(const fen, uci: string; expected: integer; tactic: TAtomicCaptureTactic = actMaterial);
var board: TBoard; moves: TMoveList; i, n, move: integer;
begin
  SetBoard(fen, board);
  AtomicRefresh(board);
  n := AtomicLegalMoves(board, moves);
  for i := 0 to n - 1 do
  begin
    move := moves[i].move;
    if StringMove(move) <> uci then Continue;
    Verify(board, move);
    Require(AtomicStaticExchange(move, board) = expected, 'fixture score ' + uci);
    if (move and CaptureFlag) <> 0 then
      Require(AtomicCaptureTactic(move, board) = tactic, 'fixture tactic ' + uci);
    Exit;
  end;
  Require(false, 'illegal fixture ' + uci);
end;

var board: TBoard; moves: TMoveList; undo: TAtomicUndo; game, ply, i, n: integer;
begin
  Fixture('k7/p2N3R/8/4p3/8/8/8/K7 w - - 0 1', 'd7e5', -200, actBlastThreat);
  Fixture('8/1p1k2pp/2pPb3/p1K5/3n4/4b1P1/PPP2N1P/R5R1 b - - 1 24',
    'd4c2', -200, actCheckmate);
  Fixture('8/1p1k2pp/2pP4/p1K5/2bn4/4bNP1/PPP4P/R5R1 b - - 1 25',
    'd4c2', -200, actCheck);
  Fixture('r3k3/p2p4/1pp1pp2/1B6/1b6/P1P1PP2/1P1P2P1/R1B1K3 w Qq - 0 12',
    'a3b4', -100, actOpenLine);
  Fixture('7k/8/8/8/3p4/3R4/8/K7 w - - 0 1', 'd3d4', -400, actDraw);
  Fixture('7k/8/8/8/2p5/4R3/3P4/K7 w - - 0 1', 'd2d4', -500);
  Fixture('7k/6b1/8/8/3P4/8/8/KN6 w - - 0 1', 'b1c3', -100);
  Fixture('6k1/6b1/8/8/3P4/8/8/KN4R1 w - - 0 1', 'b1c3', 0);
  Fixture('6k1/6b1/8/8/3PK3/8/8/1N4R1 w - - 0 1', 'b1c3', -AtomicSeeMate);
  Fixture('4k3/8/8/8/8/8/8/4K2R w K - 0 1', 'e1g1', 0);
  Fixture('1r5k/P7/8/8/8/8/8/K7 w - - 0 1', 'a7b8n', 400, actDraw);
  Fixture('7k/P7/8/8/8/8/8/K7 w - - 0 1', 'a7a8r', 400);
  Fixture('8/8/3p4/4k3/4K3/8/8/3R4 w - - 0 1', 'd1d6', AtomicSeeMate, actKingBlast);
  RandSeed := 20261222;
  for game := 1 to 50 do
  begin
    SetBoard(StartFen, board);
    AtomicRefresh(board);
    for ply := 1 to 80 do
    begin
      n := AtomicLegalMoves(board, moves);
      if n = 0 then Break;
      for i := 0 to n - 1 do Verify(board, moves[i].move);
      AtomicMakeMove(moves[Random(n)].move, board, undo);
    end;
  end;
  Require((captures > 1000) and (opened > 100), 'coverage');
  Writeln('SEE checked=', checked, ' captures=', captures, ' opened=', opened);
end.
