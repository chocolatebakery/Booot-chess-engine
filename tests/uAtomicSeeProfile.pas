unit uAtomicSeeProfile;
{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

// Single-thread diagnostic build only. Observe completed qsearch captures
// after unmake, without changing their order or pruning any of them.
interface
uses uBoard, uAtomicSearch;

procedure ObserveCapture(var board: TBoard; move, hashMove, ply, alpha, beta, value: integer;
  inCheck, defend: boolean; const path: TAtomicPVLine);
procedure ResetSeeProfile;
function SeeProfileReport: string;

implementation
uses SysUtils, uAtomicOutcome, uAtomicSee, uAtomicBlast, uBitBoards;

type TGroup = (nonnegative, evasion, special, danger, terminal, forcing, ray, remaining);
const Names: array[TGroup] of string =
  ('nonnegative', 'evasion', 'special', 'danger', 'terminal', 'forcing', 'ray', 'remaining');
var stats: array[TGroup] of record
  total, raised, cuts, mates: Int64;
  example: string;
end;

function Classify(var board: TBoard; move, hashMove, gain: integer;
  inCheck, defend: boolean): TGroup;
var win: integer;
begin
  if gain >= 0 then Exit(nonnegative);
  if inCheck or defend then Exit(evasion);
  if (move = hashMove) or ((move and PromoteFlag) <> 0) or
     (board.Pos[(move shr 6) and 63] = Empty) then Exit(special);
  if ((KingAttacks[board.KingSq[White]] and Only[board.KingSq[Black]]) <> 0) or
     AtomicUnderBlastThreat(board) or AtomicHasWinningCapture(board, win) then Exit(danger);
  case AtomicCaptureTactic(move, board) of
    actKingBlast, actCheckmate, actDraw: Result := terminal;
    actCheck, actBlastThreat: Result := forcing;
    actOpenLine: Result := ray;
    else Result := remaining;
  end;
end;

procedure ObserveCapture(var board: TBoard; move, hashMove, ply, alpha, beta, value: integer;
  inCheck, defend: boolean; const path: TAtomicPVLine);
var group: TGroup; gain, i: integer;
begin
  gain := AtomicCaptureGain(move, board);
  group := Classify(board, move, hashMove, gain, inCheck, defend);
  with stats[group] do
  begin
    Inc(total);
    if value <= alpha then Exit;
    Inc(raised);
    if value >= beta then Inc(cuts);
    if value >= AtomicMateScore - AtomicSearchMaxPly then Inc(mates);
    if (example <> '') or (group = nonnegative) then Exit;
    example := IntToStr(gain) + ' ' + IntToStr(alpha) + ' ' + IntToStr(beta) + ' ' + IntToStr(value);
    for i := 0 to ply do example := example + ' ' + StringMove(path.Moves[i]);
  end;
end;

procedure ResetSeeProfile;
var group: TGroup;
begin
  for group := Low(TGroup) to High(TGroup) do
    with stats[group] do
    begin
      total := 0;
      raised := 0;
      cuts := 0;
      mates := 0;
      example := '';
    end;
end;

function SeeProfileReport: string;
var group: TGroup;
begin
  Result := 'info string see_profile';
  for group := Low(TGroup) to High(TGroup) do
    with stats[group] do
      Result := Result + ' | ' + Names[group] + ' ' + IntToStr(total) + ' ' + IntToStr(raised)
        + ' ' + IntToStr(cuts) + ' ' + IntToStr(mates) + ' ' + example;
end;

end.
