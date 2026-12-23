program test_atomic_clock;
{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

uses SysUtils, uAtomicClock;

procedure CheckPlayingTime;
var plan: TBoootTimePlan; maximum: Int64;

  procedure Expect(clock, increment, moves, normal, hard, overhead: Int64);
  begin
    plan := BoootTimePlan(clock, increment, moves, maximum);
    if (plan.NormalMS <> normal) or (plan.MaximumMS <> hard) or
       (plan.OverheadMS <> overhead) then
      raise Exception.Create('clock ' + IntToStr(clock) + ' normal ' +
        IntToStr(plan.NormalMS) + ' maximum ' + IntToStr(plan.MaximumMS));
  end;

begin
  maximum := 0;
  Expect(5100, 100, 0, 390, 1275, 20);
  if BoootNextBudget(plan, 1, 1, 273) <> 390 then Halt(10);
  if BoootNextBudget(plan, 1, 1, 274) <> 0 then Halt(11);
  if BoootNextBudget(plan, 1, 2, 274) <> 1275 then Halt(12);
  if BoootNextBudget(plan, 1, 2, 1275) <> 0 then Halt(13);
  Expect(1000, 40, 0, 86, 86, 20);
  if BoootNextBudget(plan, 1, 1, 80) <> 86 then Halt(14);
  Expect(1001, 40, 0, 86, 250, 20);
  Expect(2000, 0, 0, 66, 66, 20);
  Expect(2001, 0, 0, 66, 132, 20);
  Expect(12000, 50, 40, 450, 3000, 20);
  Expect(12000, 50, 20, 600, 3000, 20);
  Expect(12000, 50, 1, 6000, 6000, 20);
  if maximum <> 40 then Halt(15);
  Expect(100, 2000, 0, 90, 90, 10);
  Expect(0, 0, 0, 1, 1, 0);
  Expect(1, High(Int64), 0, 1, 1, 0);
  Expect(High(Int64), High(Int64), 0, 1216907399, 1216907399, 20);
  Expect(1000, 0, High(Int64), 1, 1, 20);
end;

const Budgets: array[0..9] of QWord =
  (0, 1, 5, 16, 50, 999, 1000, 1001, 3600000, 2147483647);
var ms, ticks, origin, previous, current: QWord; i: integer;
begin
  {$IFDEF MSWINDOWS}
  if SearchDurationTicks(1) <= 1 then Halt(4);
  {$ENDIF}
  CheckPlayingTime;
  // Large absolute timestamps should never be scaled to milliseconds.
  origin := High(QWord) div 2;
  for i := Low(Budgets) to High(Budgets) do
  begin
    ms := Budgets[i];
    ticks := SearchDurationTicks(ms);
    if SearchElapsedMS(origin, origin + ticks) <> ms then Halt(1);
    if (ms > 0) and (SearchElapsedMS(origin, origin + ticks - 1) >= ms) then Halt(2);
  end;
  previous := SearchTicks;
  for i := 1 to 10000 do
  begin
    current := SearchTicks;
    if current < previous then Halt(3);
    previous := current;
  end;
  Writeln('Clock conversions and monotonicity OK');
end.
