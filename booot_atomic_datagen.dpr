program booot_atomic_datagen;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}
{$APPTYPE CONSOLE}

uses {$IFDEF UNIX}cthreads,{$ENDIF} uAtomicDatagen;

begin
  AtomicDatagenMain;
end.
