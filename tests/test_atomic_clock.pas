program test_atomic_clock;
{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

uses SysUtils, uAtomicClock;

const Budgets: array[0..9] of QWord =
  (0, 1, 5, 16, 50, 999, 1000, 1001, 3600000, 2147483647);
var ms, ticks, origin, previous, current: QWord; i: integer;
begin
  {$IFDEF MSWINDOWS}
  if SearchDurationTicks(1) <= 1 then Halt(4);
  {$ENDIF}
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
