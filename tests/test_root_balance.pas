program test_root_balance;
{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

uses SysUtils, uBoard, uAtomicBoard, uAtomicOutcome, uAtomicSearch,
  uAtomicSearchAdvanced, uAtomicRootBalance;

var moves: TMoveList; plan, saved: TAtomicRootPlan;
    shifted: boolean; i, calls: integer;

procedure Require(value: boolean; const reason: string);
begin
  if not value then raise Exception.Create(reason);
end;

procedure SetCost(index, slot: integer; nodes: Int64);
begin
  moves[index].move := 100 + index;
  plan[index].Nodes := nodes;
  plan[index].Slot := slot;
end;

// Force every successive move to beat alpha and trigger a PVS re-search.
function Increasing(var board: TBoard; context: Pointer): integer;
begin
  Inc(calls);
  Result := -calls;
end;

procedure TestCosts;
var board: TBoard; costs: TAtomicRootCosts; res: TAtomicSearchResult;
    idx, j: integer; total: Int64;

  function Run(limit: Int64): TAtomicSearchResult;
  begin
    calls := 0;
    Result := AtomicAdvancedSearch(board, 1, limit, [], Increasing, nil, nil, nil, nil,
      false, [], false, true, nil, 0, -AtomicMateScore-1, false, nil, false, nil,
      false, nil, false, nil, false, false, false, nil, nil, false, AtomicMateScore+1,
      false, false, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, @costs);
  end;
begin
  SetBoard('rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1', board);
  AtomicRefresh(board);
  res := Run(0);
  Require(res.Complete and (Length(costs) = 20), 'missing root move');
  total := 0;
  for idx := 0 to High(costs) do
  begin
    Require(costs[idx].Nodes = 1 + Ord(idx > 0), 're-search charged incorrectly');
    Inc(total, costs[idx].Nodes);
    for j := 0 to idx - 1 do Require(costs[j].Move <> costs[idx].Move, 'duplicate');
  end;
  Require(total = res.Nodes, 'node total');
  res := Run(4);
  Require(not res.Complete and (Length(costs) = 0), 'partial sample');
end;

begin
  TestCosts;
  // The serial move costs more than all the others combined. It must not
  // enter the parallel estimate. The two equal candidates retain root order.
  SetCost(0, -1, 200);
  SetCost(1, 0, 60);
  SetCost(2, 0, 20);
  SetCost(3, 0, 20);
  SetCost(4, 1, 20);
  SetCost(5, 2, 30);
  saved := plan;
  Require(AtomicAssignGroups(moves, 6, 100, 3, plan, shifted) and shifted, 'shift');
  Require((plan[2].Slot = 1) and (plan[3].Slot = 0), 'stable tie');
  Require((plan[0].Slot = -1) and (plan[1].Slot = 0), 'serial or anchor moved');
  plan := saved;
  Require(not AtomicAssignGroups(moves, 6, 101, 3, plan, shifted), 'changed PV');
  Require(not AtomicAssignGroups(moves, 6, 100, 1, plan, shifted), 'single group');
  Require(not AtomicAssignGroups(moves, 6, 100, 4, plan, shifted), 'empty group');
  plan[3].Nodes := 0;
  Require(not AtomicAssignGroups(moves, 6, 100, 3, plan, shifted), 'incomplete sample');
  plan := saved;
  plan[4].Nodes := 80;
  plan[5].Nodes := 70;
  Require(AtomicAssignGroups(moves, 6, 100, 3, plan, shifted) and not shifted, 'similar loads');
  plan := saved;
  plan[2].Nodes := 1;
  plan[3].Nodes := 2;
  Require(AtomicAssignGroups(moves, 6, 100, 3, plan, shifted) and not shifted, 'tiny gain');
  for i := 1 to 64 do SetCost(i, i-1, Int64(1000000000) * i);
  Require(AtomicAssignGroups(moves, 65, 100, 64, plan, shifted) and not shifted, 'singleton');
  for i := 1 to 64 do Require(plan[i].Slot = i-1, 'empty slot');
  Writeln('Root balancing OK');
end.
