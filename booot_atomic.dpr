program booot_atomic;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}
{$APPTYPE CONSOLE}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  uAtomicUci;

begin
  AtomicUciMain;
end.
