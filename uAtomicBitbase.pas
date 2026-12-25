unit uAtomicBitbase;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

// Call once on the UCI thread, before starting any search workers.
// Like uKPK, normalize the stronger side to White. No castling or EP
// capture is possible in either class. Repetitions and clocks belong
// to the search, not to the distance-to-mate graph.
procedure InitAtomicBitbase;
function AtomicDistance(isPawn: boolean; strongKing, pieceSq, weakKing,
  turn: integer): integer;

implementation

uses uBitBoards, uAttacks;

const
  States = 1 shl 20;
  Invalid = 255;

type
  TBytes = array of byte;
var
  Distance: TBytes;

function Index(pawnFlag, sk, x, wk, stm: integer): integer; inline;
begin
  Result := (pawnFlag shl 19) or (stm shl 18) or (x shl 12) or (sk shl 6) or wk;
end;

function AtomicDistance(isPawn: boolean; strongKing, pieceSq, weakKing,
  turn: integer): integer;
begin
  // -2 invalid/unavailable, -1 draw, 0 already mated, otherwise plies.
  if Length(Distance) = 0 then Exit(-2);
  Result := Distance[Index(Ord(isPawn), strongKing, pieceSq, weakKing, turn)];
  if Result = Invalid then Exit(-2);
  Dec(Result);
end;

function PopSquare(var bb: TBitBoard): integer; inline;
begin
  Result := BitScanForward(bb);
  bb := bb xor Only[Result];
end;

procedure InitAtomicBitbase;
var
  queue: array of integer;
  remaining, dtm: TBytes;
  head, tail, id, idx, p, sk, wk, x, stm, source: integer;
  targets, kings, occupied, attacks: TBitBoard;

  procedure Win(n, value: integer); inline;
  begin
    dtm[n] := value;
    queue[tail] := n;
    Inc(tail);
  end;

  procedure StrongParent(oldKing, oldPiece, oldFlag: integer); inline;
  var n: integer;
  begin
    n := Index(oldFlag, oldKing, oldPiece, wk, White);
    if dtm[n] = 0 then Win(n, dtm[id] + 1);
  end;

begin
  if Length(Distance) <> 0 then Exit;
  SetLength(dtm, States);
  FillChar(dtm[0], States, Invalid);
  SetLength(remaining, States);
  SetLength(queue, States);
  head := 0;
  tail := 0;
  for p := 0 to 1 do
    for x := a1 to h8 do
    begin
      if (p = 1) and ((x < a2) or (x > h7)) then Continue;
      for sk := a1 to h8 do
      begin
        if sk = x then Continue;
        occupied := Only[sk] or Only[x];
        // Bare kings cannot capture. Connecting the kings suppresses
        // all direct checks, even on a square attacked by the queen.
        if p = 1 then attacks := PawnAttacks[White,x]
        else attacks := QueenAttacksBB(x, occupied);
        attacks := attacks and not KingAttacks[sk];
        for wk := a1 to h8 do
        begin
          if (occupied and Only[wk]) <> 0 then Continue;
          if (attacks and Only[wk]) = 0 then dtm[Index(p, sk, x, wk, White)] := 0;
          idx := Index(p, sk, x, wk, Black);
          dtm[idx] := 0;
          remaining[idx] := BitCount(KingAttacks[wk] and not (occupied or attacks));
          if (remaining[idx] = 0) and ((attacks and Only[wk]) <> 0) then Win(idx, 1);
        end;
      end;
    end;

  // FIFO gives the shortest forced win. The defender can delay until
  // its last escape is resolved. Unresolved cycles and stalemates draw.
  while head < tail do
  begin
    id := queue[head];
    Inc(head);
    p := id shr 19;
    stm := (id shr 18) and 1;
    x := (id shr 12) and 63;
    sk := (id shr 6) and 63;
    wk := id and 63;
    if stm = White then
    begin
      targets := KingAttacks[wk] and not (Only[sk] or Only[x]);
      while targets <> 0 do
      begin
        idx := Index(p, sk, x, PopSquare(targets), Black);
        Dec(remaining[idx]);
        if remaining[idx] = 0 then Win(idx, dtm[id] + 1);
      end;
      Continue;
    end;
    kings := Only[sk] or Only[wk];
    targets := KingAttacks[sk] and not (Only[x] or Only[wk]);
    while targets <> 0 do StrongParent(PopSquare(targets), x, p);
    if p = 0 then
    begin
      targets := QueenAttacksBB(x, kings or Only[x]) and not kings;
      while targets <> 0 do StrongParent(sk, PopSquare(targets), 0);
      // A promotion links the two graphs. KRK, KBK and KNK draw
      // under Booot's material rules, so only Q can add a win.
      if x < a8 then Continue;
    end;
    source := x - 8;
    if (source < a2) or ((kings and Only[source]) <> 0) then Continue;
    StrongParent(sk, source, 1);
    if (x >= a4) and (x <= h4) and ((kings and Only[x-16]) = 0) then
      StrongParent(sk, x-16, 1);
  end;
  Distance := dtm;
end;

end.
