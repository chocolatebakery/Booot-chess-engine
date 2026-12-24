unit uAtomicRootBalance;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses uBoard;

type
  TAtomicRootCost = record
    Move: integer;
    Nodes: Int64;
  end;
  TAtomicRootCosts = array of TAtomicRootCost;
  PAtomicRootCosts = ^TAtomicRootCosts;
  TAtomicRootPlan = array[0..MaxMoves] of record
    Nodes: Int64;
    Slot: integer;
  end;

// Indices refer to the filtered legal root list, never the sorted local lists.
// The previous serial move has slot -1. Return false for a missing sample.
function AtomicAssignGroups(const moves: TMoveList; count, firstMove, workers: integer;
  var plan: TAtomicRootPlan; out shifted: boolean): boolean;

implementation

function AtomicAssignGroups(const moves: TMoveList; count, firstMove, workers: integer;
  var plan: TAtomicRootPlan; out shifted: boolean): boolean;
var loads: array[0..MaxMoves] of Int64;
    i, slot, first, oldFirst, heavy, light, anchor, chosen: integer;
    gap, bestGap, newGap: Int64;
begin
  Result := false;
  shifted := false;
  if (workers < 2) or (workers >= count) or (count > Length(moves)) then Exit;
  first := -1;
  oldFirst := -1;
  for i := 0 to count - 1 do
  begin
    if (plan[i].Nodes <= 0) or (plan[i].Slot < -1) or
       (plan[i].Slot >= workers) then Exit;
    if plan[i].Slot = -1 then
    begin
      if oldFirst >= 0 then Exit;
      oldFirst := i;
    end;
    if moves[i].move = firstMove then first := i;
  end;
  // The serial move was searched with a different window. If the PV
  // changed, use the normal split until we have comparable group costs.
  if (first < 0) or (first <> oldFirst) then Exit;
  FillChar(loads, SizeOf(loads), 0);
  for i := 0 to count - 1 do
    if i <> first then
    begin
      slot := plan[i].Slot;
      Inc(loads[slot], plan[i].Nodes);
    end;
  heavy := 0;
  light := 0;
  for i := 1 to workers - 1 do
  begin
    if loads[i] > loads[heavy] then heavy := i;
    if loads[i] < loads[light] then light := i;
  end;
  if loads[light] = 0 then Exit;
  Result := true;
  gap := loads[heavy] - loads[light];
  // Keep the private tables warm when even a perfect equalization
  // would improve the heaviest group by less than a quarter.
  if gap < loads[light] then Exit;
  // Limit migration to one move per iteration. Keep the most expensive
  // subtree in the same slot, which also guarantees a nonempty group.
  anchor := -1;
  for i := 0 to count - 1 do
    if (plan[i].Slot = heavy) and
       ((anchor < 0) or (plan[i].Nodes > plan[anchor].Nodes)) then anchor := i;
  bestGap := gap;
  chosen := -1;
  for i := 0 to count - 1 do
    if (plan[i].Slot = heavy) and (i <> anchor) then
    begin
      newGap := Abs(gap - 2 * plan[i].Nodes);
      if newGap < bestGap then
      begin
        bestGap := newGap;
        chosen := i;
      end;
    end;
  // A transfer must save at least a tenth of the predicted peak.
  if (chosen >= 0) and ((gap - bestGap) * 5 >= loads[heavy]) then
  begin
    plan[chosen].Slot := light;
    shifted := true;
  end;
end;

end.
