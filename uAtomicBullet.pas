unit uAtomicBullet;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses uBoard;

type
  // bulletformat 1.8 ChessBoard, side-to-move perspective, little endian.
  TAtomicBulletRecord = packed record
    Occupancy: QWord;
    Pieces: array[0..15] of Byte;
    Score: SmallInt;
    ResultValue, KingSquare, OppKingSquare: Byte;
    Extra: array[0..2] of Byte;
  end;

procedure AtomicPackBullet(const board: TBoard; scoreStm: integer; var item: TAtomicBulletRecord);
procedure AtomicBulletSetResult(var item: TAtomicBulletRecord; whiteResult: Byte);

implementation

uses SysUtils;

procedure AtomicPackBullet(const board: TBoard; scoreStm: integer; var item: TAtomicBulletRecord);
var sq, originalSq, piece, code, count: integer; ourPiece: boolean;
begin
  if SizeOf(item) <> 32 then raise Exception.Create('invalid Bullet record size');
  {$IFDEF ENDIAN_BIG}
  raise Exception.Create('Bullet output requires little endian');
  {$ENDIF}
  if (scoreStm < -32767) or (scoreStm > 32767) then
    raise Exception.Create('Bullet score outside supported range');
  FillChar(item, SizeOf(item), 0);
  item.KingSquare := 255;
  item.OppKingSquare := 255;
  count := 0;
  for sq := 0 to 63 do
  begin
    if board.SideToMove = Black then originalSq := sq xor 56 else originalSq := sq;
    piece := board.Pos[originalSq];
    if piece = Empty then Continue;
    if count >= 32 then raise Exception.Create('Bullet position has more than 32 pieces');
    ourPiece := ((piece > 0) and (board.SideToMove = White)) or
                ((piece < 0) and (board.SideToMove = Black));
    code := Abs(piece) - 1;
    if not ourPiece then Inc(code, 8);
    item.Occupancy := item.Occupancy or (QWord(1) shl sq);
    item.Pieces[count div 2] := item.Pieces[count div 2] or Byte(code shl (4 * (count mod 2)));
    if Abs(piece) = King then
      if ourPiece then item.KingSquare := sq else item.OppKingSquare := sq xor 56;
    Inc(count);
  end;
  if (item.KingSquare = 255) or (item.OppKingSquare = 255) then
    raise Exception.Create('Bullet position missing king');
  item.Score := scoreStm;
  // Temporary only; removed before output. Result is assigned after the game.
  item.Extra[0] := board.SideToMove;
end;

procedure AtomicBulletSetResult(var item: TAtomicBulletRecord; whiteResult: Byte);
begin
  if whiteResult > 2 then raise Exception.Create('invalid Bullet WDL');
  if item.Extra[0] = Black then item.ResultValue := 2 - whiteResult
  else item.ResultValue := whiteResult;
  item.Extra[0] := 0;
end;

end.
