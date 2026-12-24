program test_correction;
{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

uses SysUtils, uBoard, uBitBoards, uSort, uAtomicBoard, uAtomicOutcome, uAtomicCorrection;

const Initial = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
var board, other: TBoard; hist: TAtomicCorrection; i: integer;

procedure Require(ok: boolean; const reason: string);
begin
  if not ok then raise Exception.Create(reason);
end;

procedure Position(const fen: string);
begin
  SetBoard(fen, board);
  AtomicRefresh(board);
  FillChar(hist, SizeOf(hist), 0);
end;

procedure CheckThreat(const fen: string);
begin
  Position(fen);
  hist.Apply := true;
  hist.PawnHist[board.SideToMove, board.PawnKey and (CorrSize-1)] := 128;
  Require(AtomicCorrectEval(board, hist, 100) = 100, 'tactical static');
  AtomicLearnCorrection(board, hist, 5, 1, 200, 100, -500, 500);
  Require(hist.Updates = 0, 'tactical update');
end;

begin
  Position(Initial);
  AtomicLearnCorrection(board, hist, 5, 1, 200, 100, -500, 500);
  // 50 per cell, with three independent truncations of 3.125, 3.906, 3.906.
  Require(AtomicCorrectionValue(board, hist) = 9, 'exact correction');
  Require(AtomicCorrectEval(board, hist, 100) = 100, 'audit');
  hist.Apply := true;
  Require(AtomicCorrectEval(board, hist, 100) = 109, 'on');
  Require((hist.Hits = 2) and (hist.AbsoluteSum = 18), 'counters');
  other := board;
  other.SideToMove := Black;
  Require(AtomicCorrectionValue(other, hist) = 0, 'side separation');
  other := board;
  other.PawnKey := other.PawnKey xor 1;
  Require(AtomicCorrectionValue(other, hist) = 6, 'pawn index');
  other.NonPawnKey[Black] := other.NonPawnKey[Black] xor 1;
  Require(AtomicCorrectionValue(other, hist) = 3, 'black index');
  other.NonPawnKey[White] := other.NonPawnKey[White] xor 1;
  Require(AtomicCorrectionValue(other, hist) = 0, 'white index');
  AtomicLearnCorrection(board, hist, 5, 1, 200, 100, 210, 211);
  AtomicLearnCorrection(board, hist, 5, 1, 20, 100, 0, 1);
  AtomicLearnCorrection(board, hist, 5, 1, AtomicMateScore-3, 100, -500, 500);
  AtomicLearnCorrection(board, hist, 5, 1, -AtomicMateScore+3, 100, -500, 500);
  AtomicLearnCorrection(board, hist, 5, 1 or CaptureFlag, 200, 100, -500, 500);
  AtomicLearnCorrection(board, hist, 5, 1 or (Queen shl 12), 200, 100, -500, 500);
  AtomicLearnCorrection(board, hist, 0, 1, 200, 100, -500, 500);
  board.Rule50 := 90;
  AtomicLearnCorrection(board, hist, 5, 1, 200, 100, -500, 500);
  Require((hist.Updates = 1) and (AtomicCorrectEval(board, hist, 100) = 100), 'guard');
  Position(Initial);
  AtomicLearnCorrection(board, hist, 5, 1, -1000, 100, 0, 1);
  Require(AtomicCorrectionValue(board, hist) = -28, 'upper bound and clip');
  AtomicLearnCorrection(board, hist, 5, 1, 1000, 100, 0, 1);
  Require(AtomicCorrectionValue(board, hist) = 6, 'lower bound and gravity');
  for i := 1 to 1000 do
    AtomicLearnCorrection(board, hist, 5, 1, 1000, 100, 0, 1);
  Require(AtomicCorrectionValue(board, hist) = 112, 'saturation');
  CheckThreat('4k3/5p2/8/6N1/8/8/8/4K3 w - - 0 1');
  CheckThreat('4k3/5p2/8/6N1/8/8/8/4K3 b - - 0 1');
  Writeln('Booot correction history OK');
end.
