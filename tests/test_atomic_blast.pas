program test_atomic_blast;
{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

uses SysUtils, uBoard, uBitBoards, uAtomicBoard, uAtomicBlast;

var checked, wins, threats, movesTested: integer;

procedure Require(ok: boolean; const reason: string);
begin
  if ok then Exit;
  Writeln('FAIL at position ', checked, ': ', reason);
  Halt(1);
end;

// Independent oracle: play real legal captures. A hypothetical change
// of turn is confined to a copy, with en passant explicitly cancelled.
function Reference(var board: TBoard; out win: integer; required: integer = 0): boolean;
var moves: TMoveList; i, n, us, move: integer; undo: TAtomicUndo;
begin
  win := 0;
  us := board.SideToMove;
  n := AtomicLegalMoves(board, moves);
  for i := 0 to n - 1 do
  begin
    move := moves[i].move;
    if ((move and CaptureFlag) = 0) or ((required <> 0) and (move <> required)) then Continue;
    AtomicMakeMove(move, board, undo);
    Result := (board.KingSq[us] <> NonSq) and (board.KingSq[us xor 1] = NonSq);
    AtomicUnmakeMove(board, undo);
    if Result then begin win := move; Exit; end;
  end;
  Result := false;
end;

function ReferenceThreat(const board: TBoard): boolean;
var temp: TBoard; win: integer;
begin
  temp := board;
  temp.SideToMove := temp.SideToMove xor 1;
  temp.EnPassSq := NonSq;
  AtomicRefresh(temp);
  Result := Reference(temp, win);
end;

procedure Verify(var board: TBoard; move: integer);
var saved: TBoard; undo: TAtomicUndo; win, fast, byList, count: integer;
    moves: TMoveList; beforeWin, beforeThreat, creates, resolves: boolean;
begin
  Inc(checked);
  saved := board;
  beforeWin := Reference(board, win);
  beforeThreat := ReferenceThreat(board);
  if beforeWin then Inc(wins);
  if beforeThreat then Inc(threats);
  Require(AtomicHasWinningCapture(board, fast) = beforeWin, 'winning capture');
  if beforeWin then Require(Reference(board, byList, fast), 'illegal winning witness')
  else Require(fast = 0, 'stale witness');
  count := AtomicLegalMoves(board, moves);
  Require(AtomicWinningCaptureInList(board, moves, count, byList) = beforeWin, 'list win');
  Require(byList = win, 'order of winning captures');
  Require(AtomicUnderBlastThreat(board) = beforeThreat, 'hypothetical threat');
  if move <> 0 then
  begin
    Inc(movesTested);
    AtomicMakeMove(move, board, undo);
    creates := not beforeWin and ReferenceThreat(board);
    resolves := beforeThreat and not Reference(board, win);
    AtomicUnmakeMove(board, undo);
    Require(AtomicCreatesBlastThreat(move, board) = creates, 'new threat');
    Require(AtomicResolvesBlastThreat(move, board) = resolves, 'resolved threat');
  end;
  Require(CompareMem(@board, @saved, SizeOf(board)), 'board changed');
end;

procedure Setup(const fen: string; var board: TBoard);
begin
  SetBoard(fen, board);
  AtomicRefresh(board);
end;

function FindMove(var board: TBoard; const name: string): integer;
var moves: TMoveList; i, n: integer;
begin
  n := AtomicLegalMoves(board, moves);
  for i := 0 to n - 1 do
    if StringMove(moves[i].move) = name then Exit(moves[i].move);
  Require(false, 'missing ' + name);
  Result := 0;
end;

const StartFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
var board, saved: TBoard; undo: TAtomicUndo; moves: TMoveList;
    i, game, ply, n, move, win, hits: integer; t: QWord; line: string;
    sample: array[0..1023] of TBoard;
begin
  Setup(StartFen, board);
  Require(AtomicTryUciMove('g1f3', board, undo), 'Nf3');
  Require(AtomicTryUciMove('a7a6', board, undo), 'a6');
  move := FindMove(board, 'f3g5');
  Require(AtomicCreatesBlastThreat(move, board), 'Ng5 creates');
  Verify(board, move);
  AtomicMakeMove(move, board, undo);
  Require(not AtomicInCheck(Black, board) and AtomicUnderBlastThreat(board), 'threat without check');
  saved := board;
  move := FindMove(board, 'f7f6');
  Require(AtomicResolvesBlastThreat(move, board), 'f6 defends');
  Verify(board, move);
  AtomicMakeMove(move, board, undo);
  Require(not AtomicHasWinningCapture(board, win), 'f7 vacated');
  board := saved;
  Require(AtomicTryUciMove('a6a5', board, undo), 'a5');
  Require(AtomicHasWinningCapture(board, win) and (StringMove(win) = 'g5f7'), 'Nxf7');
  Verify(board, win);
  AtomicMakeMove(win, board, undo);
  Require((board.KingSq[Black] = NonSq) and (board.Pos[e7] = -Pawn) and
    (board.Pos[g7] = -Pawn), 'blast preserves adjacent pawns');
  Verify(board, 0);

  Setup('8/8/8/4k3/3p4/3RK3/8/8 w - - 0 1', board);
  Verify(board, 0);
  Require(not AtomicHasWinningCapture(board, win), 'cannot explode both kings');
  Setup('8/8/8/3pk3/4K3/8/8/3R4 w - - 0 1', board);
  Verify(board, 0);
  Setup('8/8/3p4/4k3/4K3/8/8/3R4 w - - 0 1', board);
  Verify(board, 0);
  Require(AtomicHasWinningCapture(board, win), 'connected kings, one survives');
  Setup('8/4k3/8/3pP3/8/8/8/K7 w - d6 0 1', board);
  Verify(board, 0);
  Require(AtomicHasWinningCapture(board, win) and (StringMove(win) = 'e5d6'), 'winning EP');
  Setup('7k/4p3/2K5/3pP3/8/8/8/8 w - d6 0 1', board);
  Verify(board, 0);
  Require(not AtomicUnderBlastThreat(board), 'no EP transfer');
  Setup('1rk5/P7/8/8/8/8/8/K7 w - - 0 1', board);
  Verify(board, FindMove(board, 'a7b8n'));
  Setup('k7/p6R/8/8/8/8/P6r/K7 w - - 0 1', board);
  move := FindMove(board, 'h7a7');
  Verify(board, move);
  Require(AtomicResolvesBlastThreat(move, board), 'counter-win');
  Setup('k7/p2N3R/8/4p3/8/8/8/K7 w - - 0 1', board);
  move := FindMove(board, 'd7e5');
  Verify(board, move);
  Require(AtomicCreatesBlastThreat(move, board), 'blast opens rook line');
  Setup('7r/pp6/3p4/8/2P1R1b1/8/PP1k4/R3K3 w Q - 11 28', board);
  Verify(board, FindMove(board, 'e1c1'));
  // Optional replay stream: one FEN per line from real games.
  if ParamCount > 0 then
    while not EOF do
    begin
      Readln(line);
      Setup(line, board);
      Verify(board, 0);
    end;
  RandSeed := 20261221;
  for game := 1 to 200 do
  begin
    Setup(StartFen, board);
    for ply := 1 to 100 do
    begin
      n := AtomicLegalMoves(board, moves);
      if n = 0 then Break;
      sample[movesTested mod Length(sample)] := board;
      move := moves[Random(n)].move;
      Verify(board, move);
      AtomicMakeMove(move, board, undo);
    end;
  end;
  Writeln('positions=', checked, ' wins=', wins, ' threats=', threats, ' transitions=', movesTested);
  hits := 0;
  t := GetTickCount64;
  for i := 0 to 65535 do
    if Reference(sample[i mod Length(sample)], win) then Inc(hits);
  Writeln('reference 65536 calls ms=', GetTickCount64-t, ' hits=', hits);
  hits := 0;
  t := GetTickCount64;
  for i := 0 to 4194303 do
    if AtomicHasWinningCapture(sample[i mod Length(sample)], win) then Inc(hits);
  Writeln('fast 4194304 calls ms=', GetTickCount64-t, ' hits=', hits);
end.
