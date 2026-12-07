unit uAtomicNNUE;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}
{$IFDEF FPC}{$ASMMODE INTEL}{$ENDIF}

interface

uses uBoard, uAtomicBoard;

const
  NNFeatures = 768;
  NNHidden = 128;
  NNInputScale = 255;
  NNOutputScale = 64;
  NNEvalScale = 400;
  NNDataBytes = (NNFeatures * NNHidden + NNHidden + 2 * NNHidden + 1) * 2;
  NNFileBytes = ((NNDataBytes + 63) div 64) * 64;
  NNDefaultSeed = 20261205;

type
  TAtomicNetwork = record
    InputWeights: array[0..NNFeatures - 1, 0..NNHidden - 1] of SmallInt;
    InputBias: array[0..NNHidden - 1] of SmallInt;
    OutputWeights: array[0..2 * NNHidden - 1] of SmallInt;
    OutputBias: SmallInt;
  end;
  PAtomicNetwork = ^TAtomicNetwork;
  TAtomicAccumulator = array[White..Black, 0..NNHidden - 1] of LongInt;

function AtomicNNFeature(piece, square, perspective: integer): integer;
procedure AtomicNNRandom(seed: Cardinal; var net: TAtomicNetwork);
function AtomicNNLoad(const filename: string; var net: TAtomicNetwork; out error: string): boolean;
procedure AtomicNNRefresh(const net: TAtomicNetwork; const board: TBoard; var acc: TAtomicAccumulator);
procedure AtomicNNUpdate(const net: TAtomicNetwork; const oldBoard, newBoard: TBoard;
  const oldAcc: TAtomicAccumulator; var newAcc: TAtomicAccumulator);
procedure AtomicNNUpdateDeltas(const net: TAtomicNetwork; const undo: TAtomicUndo;
  const oldAcc: TAtomicAccumulator; var newAcc: TAtomicAccumulator);
procedure AtomicNNUpdateDeltasScalar(const net: TAtomicNetwork; const undo: TAtomicUndo;
  const oldAcc: TAtomicAccumulator; var newAcc: TAtomicAccumulator);
function AtomicNNAVX2Available: boolean;
function AtomicNNEvaluate(const net: TAtomicNetwork; const board: TBoard;
  const acc: TAtomicAccumulator): integer;

implementation

uses Classes, SysUtils
{$IFDEF FPC}{$IFDEF CPUX86_64}, cpu{$ENDIF}{$ENDIF};

function AtomicNNAVX2Available: boolean;
begin
  {$IFDEF FPC}{$IFDEF CPUX86_64}
  Result := cpu.AVX2Support;
  {$ELSE}Result := false;{$ENDIF}
  {$ELSE}Result := false;{$ENDIF}
end;

{$IFDEF FPC}{$IFDEF CPUX86_64}
// Weights are signed 16-bit, but accumulator lanes must stay 32-bit even for
// networks containing extreme weights. Only volatile vector registers are used.
procedure NNAddRowAVX2(acc: PLongInt; weights: PSmallInt); assembler; nostackframe;
asm
  {$IFNDEF WIN64} mov rcx, rdi; mov rdx, rsi; {$ENDIF}
  mov rax, 16
@@loop:
  db $c4,$e2,$7d,$23,$02       // vpmovsxwd ymm0, [rdx]
  db $c5,$fe,$6f,$09           // vmovdqu ymm1, [rcx]
  db $c5,$f5,$fe,$c8           // vpaddd ymm1, ymm1, ymm0
  db $c5,$fe,$7f,$09           // vmovdqu [rcx], ymm1
  add rdx, 16
  add rcx, 32
  dec rax
  jnz @@loop
  db $c5,$f8,$77               // vzeroupper
end;

procedure NNSubRowAVX2(acc: PLongInt; weights: PSmallInt); assembler; nostackframe;
asm
  {$IFNDEF WIN64} mov rcx, rdi; mov rdx, rsi; {$ENDIF}
  mov rax, 16
@@loop:
  db $c4,$e2,$7d,$23,$02       // vpmovsxwd ymm0, [rdx]
  db $c5,$fe,$6f,$09           // vmovdqu ymm1, [rcx]
  db $c5,$f5,$fa,$c8           // vpsubd ymm1, ymm1, ymm0
  db $c5,$fe,$7f,$09           // vmovdqu [rcx], ymm1
  add rdx, 16
  add rcx, 32
  dec rax
  jnz @@loop
  db $c5,$f8,$77               // vzeroupper
end;
{$ENDIF}{$ENDIF}

function AtomicNNFeature(piece, square, perspective: integer): integer;
var color, pieceType: integer;
begin
  if piece > 0 then color := White else color := Black;
  pieceType := TypOfPiese[piece] - 1;
  if perspective = Black then square := square xor 56;
  Result := pieceType * 64 + square;
  if color <> perspective then Inc(Result, 384);
end;

function NextRandom(var state: Cardinal): Cardinal;
begin
  state := state xor (state shl 13);
  state := state xor (state shr 17);
  state := state xor (state shl 5);
  Result := state;
end;

procedure AtomicNNRandom(seed: Cardinal; var net: TAtomicNetwork);
var feature, hidden: integer; state: Cardinal;
begin
  state := seed;
  if state = 0 then state := 1;
  for feature := 0 to NNFeatures - 1 do
    for hidden := 0 to NNHidden - 1 do
      net.InputWeights[feature, hidden] := LongInt(NextRandom(state) mod 17) - 8;
  for hidden := 0 to NNHidden - 1 do
    net.InputBias[hidden] := 64 + LongInt(NextRandom(state) mod 17) - 8;
  for hidden := 0 to 2 * NNHidden - 1 do
    net.OutputWeights[hidden] := LongInt(NextRandom(state) mod 65) - 32;
  net.OutputBias := LongInt(NextRandom(state) mod 129) - 64;
end;

function AtomicNNLoad(const filename: string; var net: TAtomicNetwork; out error: string): boolean;
const Padding: array[0..5] of byte = (98, 117, 108, 108, 101, 116);
var stream: TFileStream; bytes: array of byte; i, feature, hidden, value: integer;
  function ReadWeight: SmallInt;
  begin
    value := integer(bytes[i]) or (integer(bytes[i + 1]) shl 8);
    Inc(i, 2);
    if value >= 32768 then Dec(value, 65536);
    Result := value;
  end;
begin
  Result := false;
  error := '';
  try
    stream := TFileStream.Create(filename, fmOpenRead or fmShareDenyWrite);
    try
      if stream.Size <> NNFileBytes then
      begin
        error := 'invalid size: expected ' + IntToStr(NNFileBytes) + ' bytes';
        Exit;
      end;
      SetLength(bytes, NNFileBytes);
      stream.ReadBuffer(bytes[0], Length(bytes));
    finally
      stream.Free;
    end;
    for i := NNDataBytes to NNFileBytes - 1 do
      if bytes[i] <> Padding[(i - NNDataBytes) mod 6] then
      begin
        error := 'invalid Bullet padding';
        Exit;
      end;
    i := 0;
    for feature := 0 to NNFeatures - 1 do
      for hidden := 0 to NNHidden - 1 do net.InputWeights[feature, hidden] := ReadWeight;
    for hidden := 0 to NNHidden - 1 do net.InputBias[hidden] := ReadWeight;
    for hidden := 0 to 2 * NNHidden - 1 do net.OutputWeights[hidden] := ReadWeight;
    net.OutputBias := ReadWeight;
    Result := true;
  except
    on e: Exception do error := e.Message;
  end;
end;

procedure AtomicNNRefresh(const net: TAtomicNetwork; const board: TBoard; var acc: TAtomicAccumulator);
var side, hidden, sq, p, feature: integer;
begin
  for side := White to Black do
    for hidden := 0 to NNHidden - 1 do acc[side, hidden] := net.InputBias[hidden];
  for sq := 0 to 63 do
  begin
    p := board.Pos[sq];
    if p = Empty then Continue;
    for side := White to Black do
    begin
      feature := AtomicNNFeature(p, sq, side);
      for hidden := 0 to NNHidden - 1 do
        Inc(acc[side, hidden], net.InputWeights[feature, hidden]);
    end;
  end;
end;

procedure AtomicNNUpdate(const net: TAtomicNetwork; const oldBoard, newBoard: TBoard;
  const oldAcc: TAtomicAccumulator; var newAcc: TAtomicAccumulator);
var sq, side, hidden, oldPiece, newPiece, feature: integer;
begin
  newAcc := oldAcc;
  for sq := 0 to 63 do
  begin
    oldPiece := oldBoard.Pos[sq];
    newPiece := newBoard.Pos[sq];
    if oldPiece = newPiece then Continue;
    for side := White to Black do
    begin
      if oldPiece <> Empty then
      begin
        feature := AtomicNNFeature(oldPiece, sq, side);
        for hidden := 0 to NNHidden - 1 do
          Dec(newAcc[side, hidden], net.InputWeights[feature, hidden]);
      end;
      if newPiece <> Empty then
      begin
        feature := AtomicNNFeature(newPiece, sq, side);
        for hidden := 0 to NNHidden - 1 do
          Inc(newAcc[side, hidden], net.InputWeights[feature, hidden]);
      end;
    end;
  end;
end;

procedure UpdateDeltas(const net: TAtomicNetwork; const undo: TAtomicUndo;
  const oldAcc: TAtomicAccumulator; var newAcc: TAtomicAccumulator; useAVX2: boolean);
var i, side, hidden, piece, square, feature: integer;
begin
  newAcc := oldAcc;
  for i := 0 to undo.ChangeCount - 1 do
  begin
    square := undo.Changes[i].Square;
    for side := White to Black do
    begin
      piece := undo.Changes[i].BeforePiece;
      if piece <> Empty then
      begin
        feature := AtomicNNFeature(piece, square, side);
        {$IFDEF FPC}{$IFDEF CPUX86_64}
        if useAVX2 then NNSubRowAVX2(@newAcc[side, 0], @net.InputWeights[feature, 0])
        else
        {$ENDIF}{$ENDIF}
          for hidden := 0 to NNHidden - 1 do
            Dec(newAcc[side, hidden], net.InputWeights[feature, hidden]);
      end;
      piece := undo.Changes[i].AfterPiece;
      if piece <> Empty then
      begin
        feature := AtomicNNFeature(piece, square, side);
        {$IFDEF FPC}{$IFDEF CPUX86_64}
        if useAVX2 then NNAddRowAVX2(@newAcc[side, 0], @net.InputWeights[feature, 0])
        else
        {$ENDIF}{$ENDIF}
          for hidden := 0 to NNHidden - 1 do
            Inc(newAcc[side, hidden], net.InputWeights[feature, hidden]);
      end;
    end;
  end;
end;

procedure AtomicNNUpdateDeltasScalar(const net: TAtomicNetwork; const undo: TAtomicUndo;
  const oldAcc: TAtomicAccumulator; var newAcc: TAtomicAccumulator);
begin
  UpdateDeltas(net, undo, oldAcc, newAcc, false);
end;

procedure AtomicNNUpdateDeltas(const net: TAtomicNetwork; const undo: TAtomicUndo;
  const oldAcc: TAtomicAccumulator; var newAcc: TAtomicAccumulator);
begin
  UpdateDeltas(net, undo, oldAcc, newAcc, AtomicNNAVX2Available);
end;

function AtomicNNEvaluate(const net: TAtomicNetwork; const board: TBoard;
  const acc: TAtomicAccumulator): integer;
var perspective, hidden, x, side: integer; sum: Int64;
begin
  sum := Int64(net.OutputBias) * NNInputScale;
  for perspective := 0 to 1 do
  begin
    side := board.SideToMove xor perspective;
    for hidden := 0 to NNHidden - 1 do
    begin
      x := acc[side, hidden];
      if x < 0 then x := 0 else if x > NNInputScale then x := NNInputScale;
      sum := sum + Int64(x) * x * net.OutputWeights[perspective * NNHidden + hidden];
    end;
  end;
  Result := (sum * NNEvalScale) div (NNInputScale * NNInputScale * NNOutputScale);
end;

end.
