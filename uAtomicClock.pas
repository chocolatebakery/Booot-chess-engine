unit uAtomicClock;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

// Compare absolute ticks in the node loop. Convert only budgets and reports.
function SearchTicks: QWord; inline;
function SearchDurationTicks(ms: QWord): QWord;
function SearchElapsedMS(startTicks, endTicks: QWord): QWord;

implementation

uses SysUtils{$IFDEF MSWINDOWS}, Windows{$ENDIF};

{$IFDEF MSWINDOWS}
var Frequency: Int64;
{$ENDIF}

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
