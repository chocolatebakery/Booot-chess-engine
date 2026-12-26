unit uAtomicOpenBench;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}
interface

procedure AtomicOpenBenchBench;
procedure AtomicOpenBenchCommand(const line: string);

implementation

uses Classes, SysUtils, Process, uBoard, uAtomicBoard, uAtomicUci;

const
  StartFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
  SeedModulus: QWord = $FFFFFFFF;
  SeedStep: QWord = 2654435761;
  GamesPerChunk = 1000000;
  RecordSize = 32;

procedure Fail(const message: string);
begin
  raise Exception.Create(message);
end;

// The signature is a fixed-depth search with the default UCI options. It
// depends on the search, the compiler defines and the internal network, so
// play and DATAGEN builds have different values. NPS stays the speed of the
// legal move generator. OpenBench scales the clock with it, and changing the
// meaning would change the time control against older revisions.
procedure AtomicOpenBenchBench;
const StartPerft4 = 197326;
      MinSampleMs = 500;
var board: TBoard; nodes, total: Int64; started, elapsed: QWord;
begin
  FillChar(board, SizeOf(board), 0);
  SetBoard(StartFen, board);
  AtomicRefresh(board);
  // One perft now fits inside a Windows timer tick on fast machines.
  // Repeat the same workload so clock scaling never uses a fictitious 1 ms.
  total := 0;
  started := GetTickCount64;
  repeat
    nodes := AtomicPerft(board, 4);
    if nodes <> StartPerft4 then Fail('wrong perft from the initial position');
    Inc(total, nodes);
    elapsed := GetTickCount64 - started;
  until elapsed >= MinSampleMs;
  Writeln('Nodes searched: ', AtomicUciBench);
  Writeln('NPS: ', (total * 1000) div Int64(elapsed));
end;

function ValueOf(parts: TStringList; const key: string; required: boolean): string;
var i, hits: integer;
begin
  Result := '';
  hits := 0;
  for i := 1 to (parts.Count - 1) div 2 do
    if SameText(parts[2 * i - 1], key) then
    begin
      Result := parts[2 * i];
      Inc(hits);
    end;
  if hits > 1 then Fail('duplicate option: ' + key);
  if required and (hits = 0) then Fail('missing option: ' + key);
end;

procedure AddArg(proc: TProcess; const name, value: string);
begin
  proc.Parameters.Add(name);
  proc.Parameters.Add(value);
end;

procedure RemoveBatch(const dir: string; threads: integer);
var i: integer; name: string;
begin
  for i := 0 to threads - 1 do
  begin
    name := IncludeTrailingPathDelimiter(dir) + Format('worker-%.4d', [i]);
    if FileExists(name + '.bin') and not DeleteFile(name + '.bin') then Fail('cannot remove shard');
    if FileExists(name + '-stats.json') and not DeleteFile(name + '-stats.json') then Fail('cannot remove stats');
  end;
  if not RemoveDir(dir) then Fail('cannot remove batch directory');
end;

procedure Generate(parts: TStringList);
var outputName, partialName, net, book, batchDir, name, key: string;
    seed, baseSeed, idx, offset, invocationSeed: QWord;
    count, written, available, take, batchGames: Int64;
    threads, i: integer;
    proc: TProcess; src, dest: TFileStream;
    batchGuid: TGUID;
    batchIdentity: string;
    buffer: array[0..65535] of Byte;
    amount: integer;
begin
  if (parts.Count < 3) or ((parts.Count mod 2) = 0) then Fail('expected option/value pairs');
  for i := 1 to (parts.Count - 1) div 2 do
  begin
    key := LowerCase(parts[2 * i - 1]);
    if (key <> 'seed') and (key <> 'base_seed') and (key <> 'count') and
       (key <> 'out') and (key <> 'threads') and (key <> 'network') and
       (key <> 'network_sha256') and (key <> 'book') and (key <> 'book_sha256') and
       (key <> 'producer_sha256') and (key <> 'nodes') and (key <> 'soft_nodes') and
       (key <> 'depth') and (key <> 'opening_nodes') and (key <> 'opening_limit') then
      Fail('unknown option: ' + key);
  end;
  seed := StrToQWord(ValueOf(parts, 'seed', true));
  baseSeed := StrToQWord(ValueOf(parts, 'base_seed', true));
  count := StrToInt64(ValueOf(parts, 'count', true));
  threads := StrToInt(ValueOf(parts, 'threads', true));
  outputName := ExpandFileName(ValueOf(parts, 'out', true));
  net := ExpandFileName(ValueOf(parts, 'network', true));
  book := ValueOf(parts, 'book', true);
  if not SameText(book, 'NONE') then Fail('only book NONE is supported');
  if not FileExists(net) then Fail('network file does not exist');
  if (baseSeed < 1) or (baseSeed > SeedModulus) or (seed < baseSeed) then Fail('invalid seed or base_seed');
  idx := seed - baseSeed;
  if idx >= SeedModulus div QWord(GamesPerChunk) then Fail('too many chunks for the seed partition');
  if (count < 1) or (threads < 1) or (threads > 256) then Fail('invalid count or threads');
  partialName := outputName + '.partial';
  if FileExists(outputName) or FileExists(partialName) then Fail('output already exists');
  if CreateGUID(batchGuid) <> 0 then Fail('cannot create unique batch identity');
  batchIdentity := Copy(GUIDToString(batchGuid), 2, 36);
  written := 0;
  offset := 0;
  dest := TFileStream.Create(partialName, fmCreate);
  try
    while written < count do
    begin
      batchGames := threads * 4;
      if offset + QWord(batchGames) > GamesPerChunk then Fail('chunk game seed range exhausted');
      invocationSeed := (baseSeed + (idx * GamesPerChunk + offset) * SeedStep) mod SeedModulus;
      // Aborted attempts can leave old batch directories behind. Give each
      // invocation a fresh namespace so a retry never overwrites or reuses one.
      batchDir := outputName + '.batch-' + batchIdentity + '-' + IntToStr(offset);
      if DirectoryExists(batchDir) or not CreateDir(batchDir) then Fail('cannot create batch directory');
      proc := TProcess.Create(nil);
      try
        proc.Executable := ExpandFileName(ParamStr(0));
        proc.Parameters.Add('--openbench-child');
        AddArg(proc, '--net', net);
        AddArg(proc, '--output', batchDir);
        AddArg(proc, '--games', IntToStr(batchGames));
        AddArg(proc, '--threads', IntToStr(threads));
        AddArg(proc, '--seed', UIntToStr(invocationSeed));
        AddArg(proc, '--seed-scheme', 'global-v2');
        AddArg(proc, '--format', 'bullet');
        AddArg(proc, '--split-by-game', 'false');
        AddArg(proc, '--search-mode', 'booot');
{$IFDEF ATOMIC_GUARDED_PLAY}
        AddArg(proc, '--reversible-tt', 'true');
{$ENDIF}
        AddArg(proc, '--random-plies', '8');
        AddArg(proc, '--random-plies-jitter', 'true');
        AddArg(proc, '--filter-noisy', 'true');
        AddArg(proc, '--max-plies', '250');
        for i := 0 to 4 do
        begin
          case i of
            0: key := 'nodes'; 1: key := 'soft_nodes'; 2: key := 'depth';
            3: key := 'opening_nodes'; 4: key := 'opening_limit';
          end;
          name := ValueOf(parts, key, false);
          if name = '' then
            case i of
              0: name := '6000'; 1: name := '1500'; 2: name := '7';
              3: name := '6000'; 4: name := '1000';
            end;
          case i of
            0: AddArg(proc, '--nodes', name); 1: AddArg(proc, '--soft-nodes', name);
            2: AddArg(proc, '--depth', name); 3: AddArg(proc, '--opening-nodes', name);
            4: AddArg(proc, '--opening-limit', name);
          end;
        end;
        Writeln('Generating games: chunk=', idx, ' offset=', offset, ' seed=', invocationSeed);
        Flush(Output);
        proc.Options := [poWaitOnExit];
        proc.Execute;
        if proc.ExitStatus <> 0 then Fail('datagen child failed');
      finally
        proc.Free;
      end;
      for i := 0 to threads - 1 do
      begin
        name := IncludeTrailingPathDelimiter(batchDir) + Format('worker-%.4d.bin', [i]);
        src := TFileStream.Create(name, fmOpenRead or fmShareDenyWrite);
        try
          if (src.Size mod RecordSize) <> 0 then Fail('incomplete Bullet record');
          available := src.Size div RecordSize;
          take := count - written;
          if take > available then take := available;
          Inc(written, take);
          take := take * RecordSize;
          while take > 0 do
          begin
            amount := SizeOf(buffer);
            if take < amount then amount := take;
            src.ReadBuffer(buffer, amount);
            dest.WriteBuffer(buffer, amount);
            Dec(take, amount);
          end;
        finally
          src.Free;
        end;
      end;
      RemoveBatch(batchDir, threads);
      Inc(offset, QWord(batchGames));
      Writeln('Positions: ', written, '/', count);
      Flush(Output);
    end;
  finally
    dest.Free;
  end;
  if not RenameFile(partialName, outputName) then Fail('cannot finalize output');
end;

procedure AtomicOpenBenchCommand(const line: string);
var parts: TStringList;
begin
  parts := TStringList.Create;
  try
    parts.StrictDelimiter := true;
    parts.Delimiter := ' ';
    parts.QuoteChar := '"';
    parts.DelimitedText := Trim(line);
    if (parts.Count = 0) or not SameText(parts[0], 'booot_datagen') then
      Fail('unknown datagen command');
    Generate(parts);
  finally
    parts.Free;
  end;
end;

end.
