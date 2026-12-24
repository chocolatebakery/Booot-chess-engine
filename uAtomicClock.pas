unit uAtomicClock;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

type
  TBoootTimePlan = record
    NormalMS, MaximumMS, OverheadMS: Int64;
  end;

// Only for a playing clock. A zero-initialized plan disables adaptation.
function BoootTimePlan(clock, increment, movesToGo: Int64;
  var maxMovesToGo: Int64): TBoootTimePlan;
function BoootNextBudget(const plan: TBoootTimePlan; previousMove, move: integer;
  elapsedMS: QWord): Int64;

// Compare absolute ticks in the node loop. Convert only budgets and reports.
function SearchTicks: QWord; inline;
function SearchDurationTicks(ms: QWord): QWord;
function SearchElapsedMS(startTicks, endTicks: QWord): QWord;

implementation

uses SysUtils{$IFDEF MSWINDOWS}, Windows{$ENDIF};

{$IFDEF MSWINDOWS}
var Frequency: Int64;
{$ENDIF}

// uUci.pas, Go. Cap both deadlines to leave time for the GUI and
// scheduling. Never spend a future increment before it is credited.
function BoootTimePlan(clock, increment, movesToGo: Int64;
  var maxMovesToGo: Int64): TBoootTimePlan;
var normal, maximum, available: Int64;
begin
  if clock < 0 then clock := 0;
  if clock > High(LongInt) then clock := High(LongInt);
  if increment > High(LongInt) then increment := High(LongInt);
  Result.OverheadMS := clock div 10;
  if Result.OverheadMS > 20 then Result.OverheadMS := 20;
  available := clock - Result.OverheadMS;
  if available < 1 then available := 1;
  if movesToGo > 0 then
  begin
    if movesToGo > maxMovesToGo then maxMovesToGo := movesToGo;
    if movesToGo > 1 then normal := clock div movesToGo else normal := clock div 2;
    if movesToGo > maxMovesToGo div 2 then Inc(normal, normal div 2);
    if (clock > 1000) and (movesToGo > 1) then maximum := clock div 4
    else maximum := normal;
  end
  else if increment > 0 then
  begin
    normal := clock div 15 + increment div 2;
    if clock > 1000 then maximum := clock div 4 else maximum := normal;
  end
  else
  begin
    normal := clock div 30;
    if clock > 2000 then maximum := normal * 2 else maximum := normal;
  end;
  if normal < 1 then normal := 1;
  if normal > available then normal := available;
  if maximum < normal then maximum := normal;
  if maximum > available then maximum := available;
  Result.NormalMS := normal;
  Result.MaximumMS := maximum;
end;

// uSearch.pas, Iterate. A changed move earns the reserve. A stable move
// returns to normal time, with an early stop before starting a new depth.
// Return zero only when this playing-clock search should end.
function BoootNextBudget(const plan: TBoootTimePlan; previousMove, move: integer;
  elapsedMS: QWord): Int64;
begin
  if elapsedMS >= QWord(plan.MaximumMS) then Exit(0);
  if previousMove <> move then Exit(plan.MaximumMS);
  if (plan.NormalMS < plan.MaximumMS) and
     (elapsedMS > QWord(plan.NormalMS * 7 div 10)) then Exit(0);
  Result := plan.NormalMS;
end;

function SearchTicks: QWord;
{$IFDEF MSWINDOWS}
var counter: Int64;
begin
  QueryPerformanceCounter(counter);
  Result := QWord(counter);
{$ELSE}
begin
  Result := GetTickCount64;
{$ENDIF}
end;

function SearchDurationTicks(ms: QWord): QWord;
begin
  {$IFDEF MSWINDOWS}
  // Round the deadline up to the first tick at or after the budget.
  Result := (ms div 1000) * QWord(Frequency) +
    ((ms mod 1000) * QWord(Frequency) + 999) div 1000;
  {$ELSE}
  Result := ms;
  {$ENDIF}
end;

function SearchElapsedMS(startTicks, endTicks: QWord): QWord;
begin
  Result := endTicks - startTicks;
  {$IFDEF MSWINDOWS}
  // Split whole seconds before scaling to support long analysis sessions.
  Result := (Result div QWord(Frequency)) * 1000 +
    ((Result mod QWord(Frequency)) * 1000) div QWord(Frequency);
  {$ENDIF}
end;

{$IFDEF MSWINDOWS}
initialization
  if not QueryPerformanceFrequency(Frequency) or (Frequency <= 0) then
    raise Exception.Create('Cannot initialize high resolution search clock');
{$ENDIF}
end.
