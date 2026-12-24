unit uAtomicCorrection;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses uBoard, uSort;

type
  // Private to one search worker across iterative deepening and retries.
  TAtomicCorrection = record
    Apply: boolean;
    Updates, Hits, AbsoluteSum: Int64;
    PawnHist, WhiteHist, BlackHist: TCorrHist;
  end;
  PAtomicCorrection = ^TAtomicCorrection;

function AtomicCorrectionValue(const board: TBoard; const hist: TAtomicCorrection): integer;
function AtomicCorrectEval(var board: TBoard; var hist: TAtomicCorrection; raw: integer): integer;
procedure AtomicLearnCorrection(var board: TBoard; var hist: TAtomicCorrection;
  depth, move, score, eval, alpha, beta: integer);

implementation

uses uAtomicBlast, uAtomicOutcome, uAtomicSearch;

function AtomicCorrectionValue(const board: TBoard; const hist: TAtomicCorrection): integer;
var side: integer;
begin
  // uSearch.ScaleEval: preserve the three independent signed divisions.
  side := board.SideToMove;
  Result := (32 * hist.PawnHist[side, board.PawnKey and (CorrSize-1)]) div CorrDiv
          + (40 * hist.WhiteHist[side, board.NonPawnKey[White] and (CorrSize-1)]) div CorrDiv
          + (40 * hist.BlackHist[side, board.NonPawnKey[Black] and (CorrSize-1)]) div CorrDiv;
end;

function Tactical(var board: TBoard): boolean;
var win: integer;
begin
  Result := AtomicUnderBlastThreat(board) or AtomicHasWinningCapture(board, win);
end;

function AtomicCorrectEval(var board: TBoard; var hist: TAtomicCorrection; raw: integer): integer;
var delta: integer;
begin
  Result := raw;
  if board.Rule50 >= 90 then Exit;
  delta := AtomicCorrectionValue(board, hist);
  if (delta = 0) or Tactical(board) then Exit;
  Inc(hist.Hits);
  Inc(hist.AbsoluteSum, Abs(delta));
  if hist.Apply then Inc(Result, delta);
end;

procedure AtomicLearnCorrection(var board: TBoard; var hist: TAtomicCorrection;
  depth, move, score, eval, alpha, beta: integer);
var bonus, side: integer;
begin
  // Called on completed non-check main nodes only. An upper bound cannot
  // justify raising the estimate, nor a lower bound justify lowering it.
  if (depth <= 0) or (move = 0) or ((move and CapPromoFlag) <> 0) or
     (board.Rule50 >= 90) or (Abs(score) >= AtomicMateScore - AtomicSearchMaxPly) or
     ((score <= alpha) and (score >= eval)) or
     ((score >= beta) and (score <= eval)) then Exit;
  bonus := ((score - eval) * depth) div 10;
  if (bonus = 0) or Tactical(board) then Exit;
  if bonus > CorrLimit then bonus := CorrLimit;
  if bonus < -CorrLimit then bonus := -CorrLimit;
  side := board.SideToMove;
  CellGravity(@hist.PawnHist[side, board.PawnKey and (CorrSize-1)], bonus, CorrDiv);
  CellGravity(@hist.WhiteHist[side, board.NonPawnKey[White] and (CorrSize-1)], bonus, CorrDiv);
  CellGravity(@hist.BlackHist[side, board.NonPawnKey[Black] and (CorrSize-1)], bonus, CorrDiv);
  Inc(hist.Updates);
end;

end.
