program test_smp_hints;

{$IFDEF FPC}{$mode delphi}{$ENDIF}

uses {$IFDEF UNIX}cthreads,{$ENDIF} uAtomicSMP;

var hints: TSMPHints;
begin
  hints := TSMPHints.Create;
  try
    if hints.Suggest(0, 1) <> 0 then Halt(1);
    if hints.Publish(0, 42, SMPHintDepth - 1, 0) then Halt(2);
    if hints.Publish(0, 0, SMPHintDepth, 0) then Halt(3);
    if not hints.Publish(0, 42, 4, 0) then Halt(4);
    if hints.Suggest(0, 0) <> 0 then Halt(5);
    if hints.Suggest(0, 1) <> 42 then Halt(6);
    if hints.Suggest(Low(Int64), 1) <> 0 then Halt(7);
    if hints.Publish(Low(Int64), 77, 3, 1) then Halt(8);
    if not hints.Publish(Low(Int64), 77, 5, 1) then Halt(9);
    if hints.Suggest(0, 1) <> 0 then Halt(10);
    if hints.Suggest(Low(Int64), 0) <> 77 then Halt(11);
  finally
    hints.Free;
  end;
  Writeln('SMP hints OK');
end.
