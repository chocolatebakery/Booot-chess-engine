unit uAtomicSMP;

{$IFDEF FPC}{$mode delphi}{$ENDIF}

interface

uses SyncObjs;

const
  SMPHintDepth = 3;

type
  TSMPHint = record
    Key: Int64;
    Move, Depth, Writer: integer;
  end;

  // Move hints are independent of the optional shallow score table.
  TSMPHints = class
  private
    FLock: TCriticalSection;
    FSlots: array[0..1023] of TSMPHint;
  public
    constructor Create;
    destructor Destroy; override;
    function Suggest(key: Int64; reader: integer): integer;
    function Publish(key: Int64; move, depth, writer: integer): boolean;
  end;

  TSMPContext = record
    Hints: TSMPHints;
    Index: integer;
    Hits, Writes: Int64;
    ScoreProbes, ScoreWrites, ScoreCuts: Int64;
  end;
  PSMPContext = ^TSMPContext;

implementation

constructor TSMPHints.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
end;

destructor TSMPHints.Destroy;
begin
  FLock.Free;
  inherited Destroy;
end;

function TSMPHints.Suggest(key: Int64; reader: integer): integer;
var hint: TSMPHint;
begin
  FLock.Acquire;
  try
    hint := FSlots[key and High(FSlots)];
  finally
    FLock.Release;
  end;
  if (hint.Key = key) and (hint.Writer <> reader) then Result := hint.Move
  else Result := 0;
end;

function TSMPHints.Publish(key: Int64; move, depth, writer: integer): boolean;
var slot: integer;
begin
  Result := false;
  if (move = 0) or (depth < SMPHintDepth) then Exit;
  slot := key and High(FSlots);
  FLock.Acquire;
  try
    if FSlots[slot].Depth > depth then Exit;
    FSlots[slot].Key := key;
    FSlots[slot].Move := move;
    FSlots[slot].Depth := depth;
    FSlots[slot].Writer := writer;
    Result := true;
  finally
    FLock.Release;
  end;
end;

end.
