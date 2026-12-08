unit uAtomicContinuation;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses uBoard, uAtomicSearch;

const AtomicContinuationDivisor = 32768;

type
  TAtomicMoveContext = record
    Piece, Dest: integer;
    InCheck, Capture, Valid: boolean;
  end;
  TAtomicMoveContexts = array[0..AtomicSearchMaxPly] of TAtomicMoveContext;
  PAtomicMoveContexts = ^TAtomicMoveContexts;
  TAtomicContinuationHistory = record
    Cells: array of SmallInt;
  end;
  PAtomicContinuationHistory = ^TAtomicContinuationHistory;

procedure AtomicContinuationInit(var history: TAtomicContinuationHistory);
function AtomicBoootContinuationBonus(depth: integer): integer;
procedure AtomicRecordMoveContext(var context: TAtomicMoveContext; const board: TBoard;
  move: integer; inCheck: boolean);
function AtomicContinuationScore(const history: TAtomicContinuationHistory;
  const contexts: TAtomicMoveContexts; ply, piece, dest: integer; inCheck: boolean): integer;
procedure AtomicContinuationUpdate(var history: TAtomicContinuationHistory;
  const contexts: TAtomicMoveContexts; ply, piece, dest, bonus: integer);

implementation

const PieceSlots = 2 * King + 1;
      CellCount = 4 * PieceSlots * 64 * PieceSlots * 64;

function AtomicBoootContinuationBonus(depth: integer): integer;
begin
  // uSort.SortInit/GetStatBonus: the margin-based depth adjustment is a
  // separate experiment and is deliberately not included here.
  if depth < 0 then depth := 0;
  if depth > 128 then depth := 128;
  Result := (9 * depth + 270) * depth - 310;
  if Result < 0 then Result := 0;
  if Result > 2150 then Result := 2150;
end;

procedure AtomicContinuationInit(var history: TAtomicContinuationHistory);
begin
  SetLength(history.Cells, CellCount);
  if CellCount > 0 then FillChar(history.Cells[0], CellCount * SizeOf(SmallInt), 0);
end;

procedure AtomicRecordMoveContext(var context: TAtomicMoveContext; const board: TBoard;
  move: integer; inCheck: boolean);
begin
  context.Piece := board.Pos[move and 63];
  context.Dest := (move shr 6) and 63;
  context.InCheck := inCheck;
  context.Capture := (move and CaptureFlag) <> 0;
  context.Valid := context.Piece <> Empty;
end;

function CellIndex(const context: TAtomicMoveContext; piece, dest: integer): integer; inline;
var kind: integer;
begin
  kind := Ord(context.InCheck) * 2 + Ord(context.Capture);
  Result := (((kind * PieceSlots + context.Piece + King) * 64 + context.Dest) *
    PieceSlots + piece + King) * 64 + dest;
end;

function AtomicContinuationScore(const history: TAtomicContinuationHistory;
  const contexts: TAtomicMoveContexts; ply, piece, dest: integer; inCheck: boolean): integer;
begin
  Result := 0;
  if Length(history.Cells) <> CellCount then Exit;
  if (ply >= 1) and contexts[ply - 1].Valid then
    Inc(Result, 2 * integer(history.Cells[CellIndex(contexts[ply - 1], piece, dest)]));
  // The original escape score uses only the preceding context.
  if inCheck then Exit;
  if (ply >= 2) and contexts[ply - 2].Valid then
    Inc(Result, history.Cells[CellIndex(contexts[ply - 2], piece, dest)]);
  if (ply >= 4) and contexts[ply - 4].Valid then
    Inc(Result, history.Cells[CellIndex(contexts[ply - 4], piece, dest)]);
end;

procedure AtomicContinuationUpdate(var history: TAtomicContinuationHistory;
  const contexts: TAtomicMoveContexts; ply, piece, dest, bonus: integer);
const Offsets: array[0..2] of integer = (1, 2, 4);
var i, index, value, prev: integer;
begin
  if Length(history.Cells) <> CellCount then Exit;
  for i := Low(Offsets) to High(Offsets) do
  begin
    prev := ply - Offsets[i];
    if (prev < 0) or not contexts[prev].Valid then Continue;
    index := CellIndex(contexts[prev], piece, dest);
    value := history.Cells[index];
    value := value + bonus - value * Abs(bonus) div AtomicContinuationDivisor;
    if value > High(SmallInt) then value := High(SmallInt);
    if value < Low(SmallInt) then value := Low(SmallInt);
    history.Cells[index] := value;
  end;
end;

end.
