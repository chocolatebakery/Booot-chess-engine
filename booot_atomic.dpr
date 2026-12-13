program booot_atomic;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}
{$APPTYPE CONSOLE}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, uAtomicUci, uAtomicDatagen, uAtomicOpenBench;

begin
  if (ParamCount > 0) and (ParamStr(1) = '--openbench-child') then
    AtomicDatagenMain
  else if (ParamCount = 1) and (ParamStr(1) = 'bench') then
    AtomicOpenBenchBench
  else
    AtomicUciMain;
end.
