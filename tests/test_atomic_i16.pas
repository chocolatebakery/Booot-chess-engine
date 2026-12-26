program test_atomic_i16;

{$MODE Delphi}

// Build with ATOMIC_NNUE_I16. Usage: test_atomic_i16 network.nnue [games]
// Checks the board, the incremental accumulator and the evaluation at every
// legal move of random games, with the given network and with limit weights.
uses {$IFDEF UNIX}cthreads,{$ENDIF} SysUtils, uBoard, uHash, uAtomicBoard, uAtomicNNUE, uAtomicOutcome;

{$IFNDEF ATOMIC_NNUE_I16}{$FATAL Define ATOMIC_NNUE_I16}{$ENDIF}

const StartFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
      MaxPlies = 160;

var net, other: TAtomicNetwork; error: string; games, i, j: integer; failed: Int64;

function SameBoard(const a, b: TBoard): boolean;
var i: integer;
begin
  Result := (a.SideToMove = b.SideToMove) and (a.AllPieses = b.AllPieses) and
    (a.Occupancy[White] = b.Occupancy[White]) and (a.Occupancy[Black] = b.Occupancy[Black]) and
    (a.EnPassSq = b.EnPassSq) and (a.CastleRights = b.CastleRights) and (a.Rule50 = b.Rule50) and
    (a.Key = b.Key) and (a.PawnKey = b.PawnKey) and (a.NonPawnKey[White] = b.NonPawnKey[White]) and
    (a.NonPawnKey[Black] = b.NonPawnKey[Black]) and (a.NonPawnMat[White] = b.NonPawnMat[White]) and
    (a.NonPawnMat[Black] = b.NonPawnMat[Black]) and (a.KingSq[White] = b.KingSq[White]) and
    (a.KingSq[Black] = b.KingSq[Black]) and (a.CheckersBB = b.CheckersBB);
  for i := Pawn to Queen do if a.Pieses[i] <> b.Pieses[i] then Exit(false);
  for i := 0 to 63 do if a.Pos[i] <> b.Pos[i] then Exit(false);
end;

// Reference written with 64-bit sums straight from the piece list. It does
// not use the engine accumulator, refresh or evaluation.
function Reference(const net: TAtomicNetwork; const board: TBoard): integer;
var p, h, sq, color, side: integer; x, sum: Int64;
begin
  sum := Int64(net.OutputBias) * 255;
  for p := 0 to 1 do
  begin
    side := board.SideToMove xor p;
    for h := 0 to NNHidden - 1 do
    begin
      x := net.InputBias[h];
      for sq := 0 to 63 do
        if board.Pos[sq] <> Empty then
        begin
          if board.Pos[sq] > 0 then color := White else color := Black;
          x := x + net.InputWeights[384 * Ord(color <> side) + 64 * (Abs(board.Pos[sq]) - 1) +
            (sq xor (56 * side)), h];
        end;
      if x < 0 then x := 0 else if x > 255 then x := 255;
      sum := sum + x * x * net.OutputWeights[p * NNHidden + h];
    end;
  end;
  Result := (sum * 400) div (Int64(255) * 255 * 64);
end;

function Run(const name: string; const net: TAtomicNetwork; games, seed: integer): Int64;
var board, before, fresh: TBoard; undo: TAtomicUndo; moves: TMoveList;
    parent, child, scalar, full: TAtomicAccumulator;
    game, ply, count, i, h, side, score, peak: integer; checks, references, bad: Int64;
begin
  RandSeed := seed;
  checks := 0; references := 0; bad := 0; peak := 0;
  for game := 1 to games do
  begin
    FillChar(board, SizeOf(board), 0);
    SetBoard(StartFen, board);
    AtomicRefresh(board);
    AtomicNNRefresh(net, board, parent);
    for ply := 1 to MaxPlies do
    begin
      if AtomicOutcome(board, true) <> aoOngoing then Break;
      count := AtomicLegalMoves(board, moves);
      before := board;
      for i := 0 to count - 1 do
      begin
        AtomicMakeMove(moves[i].move, board, undo);
        Inc(checks);
        fresh := board;
        AtomicRefresh(fresh);
        if not SameBoard(board, fresh) then Inc(bad);
        AtomicNNUpdateDeltas(net, undo, parent, child);
        AtomicNNUpdateDeltasScalar(net, undo, parent, scalar);
        AtomicNNRefresh(net, board, full);
        if (CompareByte(child, full, SizeOf(full)) <> 0) or
           (CompareByte(scalar, full, SizeOf(full)) <> 0) then Inc(bad);
        score := AtomicNNEvaluate(net, board, child);
        if score <> AtomicNNEvaluateScalar(net, board, child) then Inc(bad);
        if checks mod 16 = 0 then
        begin
          Inc(references);
          if score <> Reference(net, board) then Inc(bad);
        end;
        for side := White to Black do
          for h := 0 to NNHidden - 1 do
            if Abs(integer(child[side, h])) > peak then peak := Abs(integer(child[side, h]));
        AtomicUnmakeMove(board, undo);
        if not SameBoard(board, before) then Inc(bad);
      end;
      AtomicMakeMove(moves[Random(count)].move, board, undo);
      AtomicNNUpdateDeltas(net, undo, parent, child);
      parent := child;
    end;
  end;
  Writeln(name, ': moves ', checks, ', independent evaluations ', references,
    ', largest accumulator ', peak, ', failures ', bad);
  Result := bad;
end;

begin
  if not AtomicNNLoad(ParamStr(1), net, error) then begin Writeln(error); Halt(1); end;
  games := StrToIntDef(ParamStr(2), 300);
  Writeln('AVX2 ', AtomicNNAVX2Available, ', limits accepted ', AtomicNNFitsI16(net));
  failed := Run('given network', net, games, 42);

  // Random weights up to +/-505 and saturated output weights of +/-127.
  RandSeed := 7;
  for i := 0 to NNFeatures - 1 do
    for j := 0 to NNHidden - 1 do other.InputWeights[i, j] := Random(1011) - 505;
  for i := 0 to NNHidden - 1 do other.InputBias[i] := Random(1011) - 505;
  for i := 0 to 2 * NNHidden - 1 do other.OutputWeights[i] := 127 * (2 * Random(2) - 1);
  other.OutputBias := -32768;
  if not AtomicNNFitsI16(other) then Inc(failed);
  failed := failed + Run('limit weights', other, games div 4, 43);

  // Every lane at 255 and every output weight at the limit: largest sum.
  for i := 0 to 2 * NNHidden - 1 do other.OutputWeights[i] := 127;
  for i := 0 to NNHidden - 1 do other.InputBias[i] := 16000;
  failed := failed + Run('largest sum', other, games div 10, 44);

  // The guard must reject what 16 bits cannot hold.
  other.OutputWeights[5] := 128;
  if AtomicNNFitsI16(other) then Inc(failed);
  other.OutputWeights[5] := -128;
  if AtomicNNFitsI16(other) then Inc(failed);
  other.OutputWeights[5] := 127;
  for i := 0 to NNFeatures - 1 do other.InputWeights[i, 0] := 1100;
  if AtomicNNFitsI16(other) then Inc(failed);
  if failed = 0 then Writeln('PASS') else begin Writeln('FAIL ', failed); Halt(1); end;
end.
