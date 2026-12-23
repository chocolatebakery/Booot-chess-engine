program test_compact_tt;
{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

uses SysUtils, uAtomicSearchAdvanced, uAtomicSearch, uAtomicOutcome;

procedure Require(ok: boolean; const reason: string);
begin
  if not ok then raise Exception.Create(reason);
end;

const MiB = 1024 * 1024;
var table: PAtomicMoveTable; entry: TAtomicMoveEntry;
    i: integer; grouped: boolean; index: SizeUInt; key: Int64;
begin
  Require(SizeOf(TAtomicMoveEntry) = 32, 'expected a 32-byte entry');
  Require(AtomicTTEntriesForBudget(16 * MiB) = 524288, 'UCI capacity');
  Require(AtomicMoveTableSize * SizeOf(TAtomicMoveEntry) = 512 * 1024, 'datagen bytes');
  for grouped := false to true do
  begin
    table := AtomicTTCreateBytes(MiB, grouped);
    for i := 0 to 3 do
    begin
      // Same low bits, different high bits. A group must retain all four.
      key := Low(Int64) + (Int64(i) shl 60) + 13;
      index := AtomicTTSelectIndex(table, key);
      FillChar(entry, SizeOf(entry), 0);
      entry.Key := key;
      entry.HistoryHash := High(QWord) - QWord(i);
      entry.Move := $7FFFFFF0 + i;
      entry.Score := -AtomicMateScore + i;
      entry.Age := 255;
      entry.ScoreAge := 254;
      entry.Depth := AtomicSearchMaxPly;
      entry.Rule50 := 99;
      entry.Bound := 3;
      entry.NullMove := true;
      entry.LateMove := true;
      entry.Futility := true;
      entry.Delta := true;
      entry.IIR := true;
      entry.DetachedMove := true;
      entry.SingularLeft := true;
      entry.ReverseFutility := true;
      entry.Quiescence := true;
      entry.ContinuationCapturePenalty := true;
      entry.BoootImproving := true;
      entry.BlastOptions := [abWin, abQ];
      table^.Entries[index] := entry;
      table^.Entries[index].Rule50 := 0;
      table^.Entries[index].Rule50 := 99;
      table^.Entries[index].LMR := true;
      table^.Entries[index].LMR := false;
      table^.Entries[index].Bound := 0;
      table^.Entries[index].Bound := 3;
      Require(CompareMem(@entry, @table^.Entries[index], SizeOf(entry)), 'overlapping flags');
      Require((entry.Score = -AtomicMateScore + i) and (entry.Move = $7FFFFFF0 + i) and
        (entry.HistoryHash = High(QWord) - QWord(i)) and (entry.Key = key) and
        (entry.Age = 255) and (entry.ScoreAge = 254) and (entry.Bound = 3) and
        (entry.Depth = AtomicSearchMaxPly) and (entry.Rule50 = 99) and
        entry.DetachedMove and entry.SingularLeft and entry.NullMove and entry.LateMove and entry.Futility and entry.Delta and entry.IIR and entry.ReverseFutility and entry.Quiescence and
        entry.ContinuationCapturePenalty and entry.BoootImproving and
        (entry.BlastOptions = [abWin, abQ]), 'entry round trip');
    end;
    for i := 0 to 3 do
    begin
      key := Low(Int64) + (Int64(i) shl 60) + 13;
      Require((AtomicTTFindIndex(table, key) >= 0) = (grouped or (i = 3)), 'full key match');
    end;
    AtomicTTFree(table);
  end;
  Writeln('Compact TT layout and collisions OK');
end.
