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
{$IFDEF ATOMIC_NNUE_I16}
  // Requires AtomicNNFitsI16. The loader rejects any other network.
  TAtomicAccumulator = array[White..Black, 0..NNHidden - 1] of SmallInt;
{$ELSE}
  TAtomicAccumulator = array[White..Black, 0..NNHidden - 1] of LongInt;
{$ENDIF}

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
{$IFDEF ATOMIC_NNUE_I16}
// No reachable accumulator overflows 16 bits and every output weight allows
// the exact 16-bit product used by AtomicNNEvaluate.
function AtomicNNFitsI16(const net: TAtomicNetwork): boolean;
function AtomicNNEvaluateScalar(const net: TAtomicNetwork; const board: TBoard;
  const acc: TAtomicAccumulator): integer;
{$ENDIF}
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

{$IFDEF ATOMIC_NNUE_I16}
type
  // Everything the assembler needs, so that both ABIs pass one pointer.
  TNNDelta = record
    Dest, Source: PSmallInt;                 // offsets 0, 8
    AddCount, SubCount: Int64;               // offsets 16, 24
    Adds, Subs: array[0..9] of PSmallInt;    // offsets 32, 112
  end;
  PNNDelta = ^TNNDelta;

{$IFDEF FPC}{$IFDEF CPUX86_64}
// 128 lanes of 16 bits are eight ymm registers. Two halves of four keep to
// ymm0-ymm5, which are volatile in both the Windows and the System V ABI.
procedure NNFuseAVX2(delta: PNNDelta); assembler; nostackframe;
asm
  {$IFNDEF WIN64} mov rcx, rdi {$ENDIF}
  xor r8, r8
@@half:
  mov r11, [rcx + 8]
  vmovdqu ymm0, [r11 + r8]
  vmovdqu ymm1, [r11 + r8 + 32]
  vmovdqu ymm2, [r11 + r8 + 64]
  vmovdqu ymm3, [r11 + r8 + 96]
  mov r9, [rcx + 24]
  lea r10, [rcx + 112]
  test r9, r9
  jz @@adds
@@sub:
  mov rax, [r10]
  vpsubw ymm0, ymm0, [rax + r8]
  vpsubw ymm1, ymm1, [rax + r8 + 32]
  vpsubw ymm2, ymm2, [rax + r8 + 64]
  vpsubw ymm3, ymm3, [rax + r8 + 96]
  add r10, 8
  dec r9
  jnz @@sub
@@adds:
  mov r9, [rcx + 16]
  lea r10, [rcx + 32]
  test r9, r9
  jz @@store
@@add:
  mov rax, [r10]
  vpaddw ymm0, ymm0, [rax + r8]
  vpaddw ymm1, ymm1, [rax + r8 + 32]
  vpaddw ymm2, ymm2, [rax + r8 + 64]
  vpaddw ymm3, ymm3, [rax + r8 + 96]
  add r10, 8
  dec r9
  jnz @@add
@@store:
  mov r11, [rcx]
  vmovdqu [r11 + r8], ymm0
  vmovdqu [r11 + r8 + 32], ymm1
  vmovdqu [r11 + r8 + 64], ymm2
  vmovdqu [r11 + r8 + 96], ymm3
  add r8, 128
  cmp r8, 256
  jne @@half
  vzeroupper
end;

// Sum of clamp(x, 0, 255)^2 * w over both perspectives. x * w fits in 16
// bits for |w| <= 127. The worst total, 256 * 255^2 * 127, fits in 32 bits.
function NNSumAVX2(us, them, weights: PSmallInt): LongInt; assembler; nostackframe;
asm
  {$IFNDEF WIN64}
  mov r8, rdx
  mov rdx, rsi
  mov rcx, rdi
  {$ENDIF}
  vpxor ymm0, ymm0, ymm0
  vpxor ymm4, ymm4, ymm4
  vpcmpeqw ymm5, ymm5, ymm5
  vpsrlw ymm5, ymm5, 8
  mov r10, 2
@@side:
  xor r9, r9
@@loop:
  vpmaxsw ymm1, ymm4, [rcx + r9]
  vpminsw ymm1, ymm1, ymm5
  vpmullw ymm2, ymm1, [r8 + r9]
  vpmaddwd ymm2, ymm2, ymm1
  vpaddd ymm0, ymm0, ymm2
  add r9, 32
  cmp r9, 256
  jne @@loop
  mov rcx, rdx
  add r8, 256
  dec r10
  jnz @@side
  vextracti128 xmm1, ymm0, 1
  vpaddd xmm0, xmm0, xmm1
  vpshufd xmm1, xmm0, 78
  vpaddd xmm0, xmm0, xmm1
  vpshufd xmm1, xmm0, 177
  vpaddd xmm0, xmm0, xmm1
  vmovd eax, xmm0
  vzeroupper
end;
{$ENDIF}{$ENDIF}

function AtomicNNFitsI16(const net: TAtomicNetwork): boolean;
var hidden, sq, piece, i, high, low, value: integer; highs, lows: array[0..63] of integer;
    top, bottom: Int64;

  // Largest values first.
  procedure Insert(var list: array of integer; count, item: integer);
  begin
    while (count > 0) and (list[count - 1] < item) do
    begin list[count] := list[count - 1]; Dec(count); end;
    list[count] := item;
  end;

begin
  Result := false;
  for i := 0 to 2 * NNHidden - 1 do
    if Abs(integer(net.OutputWeights[i])) > 127 then Exit;
  for hidden := 0 to NNHidden - 1 do
  begin
    for sq := 0 to 63 do
    begin
      high := 0;
      low := 0;
      for piece := 0 to 11 do
      begin
        value := net.InputWeights[piece * 64 + sq, hidden];
        if value > high then high := value;
        if value < low then low := value;
      end;
      Insert(highs, sq, high);
      Insert(lows, sq, -low);
    end;
    // At most 32 pieces, each on its own square. Lanes wrap, so only the
    // final value of an update has to fit.
    top := Abs(integer(net.InputBias[hidden]));
    bottom := top;
    for i := 0 to 31 do
    begin
      Inc(top, highs[i]);
      Inc(bottom, lows[i]);
    end;
    if (top > 32767) or (bottom > 32767) then Exit;
  end;
  Result := true;
end;
{$ELSE}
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
{$ENDIF}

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
{$IFDEF ATOMIC_NNUE_I16}
    if not AtomicNNFitsI16(net) then
    begin
      error := 'weights exceed the 16-bit accumulator';
      Exit;
    end;
{$ENDIF}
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
{$IFDEF ATOMIC_NNUE_I16}
    delta: TNNDelta;
{$ENDIF}
begin
{$IFDEF ATOMIC_NNUE_I16}
  {$IFDEF FPC}{$IFDEF CPUX86_64}
  if useAVX2 then
  begin
    for side := White to Black do
    begin
      delta.Source := @oldAcc[side, 0];
      delta.Dest := @newAcc[side, 0];
      delta.AddCount := 0;
      delta.SubCount := 0;
      for i := 0 to undo.ChangeCount - 1 do
      begin
        square := undo.Changes[i].Square;
        piece := undo.Changes[i].BeforePiece;
        if piece <> Empty then
        begin
          delta.Subs[delta.SubCount] := @net.InputWeights[AtomicNNFeature(piece, square, side), 0];
          Inc(delta.SubCount);
        end;
        piece := undo.Changes[i].AfterPiece;
        if piece <> Empty then
        begin
          delta.Adds[delta.AddCount] := @net.InputWeights[AtomicNNFeature(piece, square, side), 0];
          Inc(delta.AddCount);
        end;
      end;
      NNFuseAVX2(@delta);
    end;
    Exit;
  end;
  {$ENDIF}{$ENDIF}
{$ENDIF}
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
        {$IFNDEF ATOMIC_NNUE_I16}
        {$IFDEF FPC}{$IFDEF CPUX86_64}
        if useAVX2 then NNSubRowAVX2(@newAcc[side, 0], @net.InputWeights[feature, 0])
        else
        {$ENDIF}{$ENDIF}
        {$ENDIF}
          for hidden := 0 to NNHidden - 1 do
            Dec(newAcc[side, hidden], net.InputWeights[feature, hidden]);
      end;
      piece := undo.Changes[i].AfterPiece;
      if piece <> Empty then
      begin
        feature := AtomicNNFeature(piece, square, side);
        {$IFNDEF ATOMIC_NNUE_I16}
        {$IFDEF FPC}{$IFDEF CPUX86_64}
        if useAVX2 then NNAddRowAVX2(@newAcc[side, 0], @net.InputWeights[feature, 0])
        else
        {$ENDIF}{$ENDIF}
        {$ENDIF}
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

{$IFDEF ATOMIC_NNUE_I16}
function AtomicNNEvaluateScalar(const net: TAtomicNetwork; const board: TBoard;
{$ELSE}
function AtomicNNEvaluate(const net: TAtomicNetwork; const board: TBoard;
{$ENDIF}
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
{$IFDEF ATOMIC_NNUE_I16}

function AtomicNNEvaluate(const net: TAtomicNetwork; const board: TBoard;
  const acc: TAtomicAccumulator): integer;
{$IFDEF FPC}{$IFDEF CPUX86_64}
var sum: Int64;
begin
  if not AtomicNNAVX2Available then Exit(AtomicNNEvaluateScalar(net, board, acc));
  sum := Int64(net.OutputBias) * NNInputScale + NNSumAVX2(@acc[board.SideToMove, 0],
    @acc[board.SideToMove xor 1, 0], @net.OutputWeights[0]);
  Result := (sum * NNEvalScale) div (NNInputScale * NNInputScale * NNOutputScale);
end;
{$ELSE}begin Result := AtomicNNEvaluateScalar(net, board, acc); end;{$ENDIF}
{$ELSE}begin Result := AtomicNNEvaluateScalar(net, board, acc); end;{$ENDIF}
{$ENDIF}

end.
