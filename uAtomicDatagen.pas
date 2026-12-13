unit uAtomicDatagen;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

procedure AtomicDatagenMain;

implementation

uses Classes, SysUtils, uBoard, uBitBoards, uAtomicBoard, uAtomicOutcome,
  uAtomicNNUE, uAtomicSearch, uAtomicSearchAdvanced;

const
  StartFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

type
  TSettings = record
    OutputDir, NetFile: string;
    Games, StartGame, Threads, Depth, RandomPlies, MaxPlies: integer;
    Nodes: Int64;
    Seed: Cardinal;
    UseBoootSearch, UseGlobalSeeds: boolean;
  end;
  TKeys = array of Int64;
  TWorker = class(TThread)
  private
    FId: integer;
    FSettings: TSettings;
    FNet: PAtomicNetwork;
    FError: string;
    procedure WriteGame(var output: TextFile; gameId: integer; table: PAtomicMoveTable);
  protected
    procedure Execute; override;
  public
    constructor Create(id: integer; const settings: TSettings; net: PAtomicNetwork);
    property ErrorMessage: string read FError;
  end;

function JsonString(const s: string): string;
var i: integer;
begin
  Result := '"';
  for i := 1 to Length(s) do
    case s[i] of
      '"', '\': Result := Result + '\' + s[i];
      #10: Result := Result + '\n';
      #13: Result := Result + '\r';
      #9: Result := Result + '\t';
    else Result := Result + s[i];
    end;
  Result := Result + '"';
end;

function ToFen(const board: TBoard): string;
const symbols: array[-6..6] of char = ('k','q','r','b','n','p',' ', 'P','N','B','R','Q','K');
var rank, fileNo, sq, empties: integer; rights: string;
begin
  Result := '';
  for rank := 7 downto 0 do
  begin
    empties := 0;
    for fileNo := 0 to 7 do
    begin
      sq := rank * 8 + fileNo;
      if board.Pos[sq] = Empty then Inc(empties)
      else
      begin
        if empties > 0 then begin Result := Result + IntToStr(empties); empties := 0; end;
        Result := Result + symbols[board.Pos[sq]];
      end;
    end;
    if empties > 0 then Result := Result + IntToStr(empties);
    if rank > 0 then Result := Result + '/';
  end;
  if board.SideToMove = White then Result := Result + ' w ' else Result := Result + ' b ';
  rights := '';
  if (board.CastleRights and WhiteShortCastleMask) <> 0 then rights := rights + 'K';
  if (board.CastleRights and WhiteLongCastleMask) <> 0 then rights := rights + 'Q';
  if (board.CastleRights and BlackShortCastleMask) <> 0 then rights := rights + 'k';
  if (board.CastleRights and BlackLongCastleMask) <> 0 then rights := rights + 'q';
  if rights = '' then rights := '-';
  Result := Result + rights + ' ';
  if board.EnPassSq = NonSq then Result := Result + '-'
  else Result := Result + DecodeSq[board.EnPassSq];
  Result := Result + ' ' + IntToStr(board.Rule50) + ' ' + IntToStr(board.MoveNum);
end;

function NextRandom(var state: Cardinal): Cardinal;
begin
  state := state xor (state shl 13);
  state := state xor (state shr 17);
  state := state xor (state shl 5);
  Result := state;
end;

function OutcomeName(outcome: TAtomicOutcome): string;
begin
  case outcome of
    aoWin: Result := 'win';
    aoLoss: Result := 'king_explosion';
    aoCheckmate: Result := 'checkmate';
    aoStalemate: Result := 'stalemate';
    aoInsufficientMaterial: Result := 'insufficient_material';
    aoFiftyMove: Result := 'fifty_move';
    aoRepetition: Result := 'repetition';
    aoSeventyFiveMove: Result := 'seventy_five_move';
  else Result := 'invalid';
  end;
end;

constructor TWorker.Create(id: integer; const settings: TSettings; net: PAtomicNetwork);
begin
  inherited Create(true);
  FreeOnTerminate := false;
  FId := id;
  FSettings := settings;
  FNet := net;
end;

procedure TWorker.WriteGame(var output: TextFile; gameId: integer; table: PAtomicMoveTable);
var board: TBoard; undo: TAtomicUndo; keys: TKeys; historyLength, ply, count, move,
    depth, bestMove, score, i, completedDepth: integer; moves: TMoveList; outcome: TAtomicOutcome;
    resultAtDepth: TAtomicSearchResult; rng, gameSeed: Cardinal; nodesUsed, remaining: Int64;
    completed: boolean; moveList, samples: TStringList; resultText, termination, line: string;
    quietHistory: TAtomicQuietHistory;
begin
  if FSettings.UseGlobalSeeds then
    gameSeed := Cardinal(((QWord(FSettings.Seed) + QWord(gameId) * 2654435761) mod QWord($FFFFFFFF)) + 1)
  else
  begin
    gameSeed := FSettings.Seed xor Cardinal((QWord(gameId) * 2654435761) and $FFFFFFFF);
    if gameSeed = 0 then gameSeed := 1;
  end;
  rng := gameSeed;
  FillChar(board, SizeOf(board), 0);
  SetBoard(StartFen, board);
  AtomicRefresh(board);
  AtomicTTClear(table);
  SetLength(keys, FSettings.MaxPlies + 1);
  historyLength := 0;
  moveList := TStringList.Create;
  samples := TStringList.Create;
  try
    ply := 0;
    while true do
    begin
      outcome := AtomicOutcomeWithLegalMoves(board, true, Slice(keys, historyLength), moves, count);
      if outcome <> aoOngoing then Break;
      if ply >= FSettings.MaxPlies then Break;
      if ply < FSettings.RandomPlies then
        move := moves[NextRandom(rng) mod Cardinal(count)].move
      else
      begin
        bestMove := 0;
        score := 0;
        completed := false;
        completedDepth := 0;
        nodesUsed := 0;
        if FSettings.UseBoootSearch then FillChar(quietHistory, SizeOf(quietHistory), 0);
        for depth := 1 to FSettings.Depth do
        begin
          remaining := FSettings.Nodes - nodesUsed;
          if remaining <= 0 then Break;
          if FSettings.UseBoootSearch then
            resultAtDepth := AtomicAdvancedSearch(board, depth, remaining,
              Slice(keys, historyLength), nil, nil, FNet, nil, nil, false, [], true, true, table,
              AtomicCaptureVictimWeightDefault, -AtomicMateScore - 1, true, nil,
              true, @quietHistory, false, nil, false, nil, false, false, false,
              nil, nil, false, AtomicMateScore + 1, true)
          else
            resultAtDepth := AtomicAdvancedSearch(board, depth, remaining,
              Slice(keys, historyLength), nil, nil, FNet, nil, nil, false, [], true, true, table);
          Inc(nodesUsed, resultAtDepth.Nodes);
          if bestMove = 0 then bestMove := resultAtDepth.Move;
          if not resultAtDepth.Complete then Break;
          bestMove := resultAtDepth.Move;
          score := resultAtDepth.Score;
          completed := true;
          completedDepth := depth;
        end;
        if bestMove = 0 then raise Exception.Create('search returned no move in a nonterminal position');
        move := bestMove;
        if completed then
        begin
          // Store scores from White's perspective, once, before the move.
          if board.SideToMove = Black then score := -score;
          samples.Add('{"ply":' + IntToStr(ply) + ',"fen":' + JsonString(ToFen(board)) +
            ',"score_white":' + IntToStr(score) + ',"depth":' + IntToStr(completedDepth) +
            ',"nodes_used":' + IntToStr(nodesUsed) + '}');
        end;
      end;
      moveList.Add(JsonString(StringMove(move)));
      keys[historyLength] := AtomicRepetitionKey(board);
      Inc(historyLength);
      AtomicMakeMove(move, board, undo);
      Inc(ply);
    end;
    resultText := '*';
    termination := 'truncated';
    if outcome <> aoOngoing then
    begin
      termination := OutcomeName(outcome);
      case outcome of
        aoWin: if board.SideToMove = White then resultText := '1-0' else resultText := '0-1';
        aoLoss, aoCheckmate: if board.SideToMove = White then resultText := '0-1' else resultText := '1-0';
        aoStalemate, aoInsufficientMaterial, aoFiftyMove, aoRepetition, aoSeventyFiveMove:
          resultText := '1/2-1/2';
      end;
    end;
    if resultText = '*' then samples.Clear;
    line := '{"type":"game","id":' + IntToStr(gameId) + ',"seed":' + IntToStr(gameSeed) +
      ',"result":' + JsonString(resultText) + ',"termination":' + JsonString(termination) + ',"moves":[';
    for i := 0 to moveList.Count - 1 do
    begin if i > 0 then line := line + ','; line := line + moveList[i]; end;
    line := line + '],"positions":[';
    for i := 0 to samples.Count - 1 do
    begin if i > 0 then line := line + ','; line := line + samples[i]; end;
    Writeln(output, line + ']}');
    Flush(output);
  finally
    samples.Free;
    moveList.Free;
  end;
end;

procedure TWorker.Execute;
var output: TextFile; partialName, finalName, searchModeName, seedScheme: string; gameId: Int64; table: PAtomicMoveTable;
begin
  try
    if FSettings.UseBoootSearch then searchModeName := 'booot' else searchModeName := 'legacy';
    if FSettings.UseGlobalSeeds then seedScheme := 'global-v2' else seedScheme := 'legacy-v1';
    partialName := IncludeTrailingPathDelimiter(FSettings.OutputDir) + Format('worker-%.4d.partial', [FId]);
    finalName := IncludeTrailingPathDelimiter(FSettings.OutputDir) + Format('worker-%.4d.jsonl', [FId]);
    table := AtomicTTCreateBytes(QWord(AtomicMoveTableSize) * SizeOf(TAtomicMoveEntry));
    try
      AssignFile(output, partialName);
      Rewrite(output);
      try
        Writeln(output, '{"type":"header","version":1,"worker":', FId,
          ',"threads":', FSettings.Threads, ',"games":', FSettings.Games,
          ',"start_game":', FSettings.StartGame, ',"seed_scheme":', JsonString(seedScheme),
          ',"seed":', FSettings.Seed, ',"nodes":', FSettings.Nodes,
          ',"depth":', FSettings.Depth, ',"random_plies":', FSettings.RandomPlies,
          ',"max_plies":', FSettings.MaxPlies, ',"search_mode":',
          JsonString(searchModeName),
          ',"net":', JsonString(FSettings.NetFile), '}');
        gameId := Int64(FSettings.StartGame) + FId;
        while gameId < Int64(FSettings.StartGame) + FSettings.Games do
        begin
          WriteGame(output, integer(gameId), table);
          Inc(gameId, FSettings.Threads);
        end;
      finally
        CloseFile(output);
      end;
    finally
      AtomicTTFree(table);
    end;
    if not RenameFile(partialName, finalName) then raise Exception.Create('cannot finalize shard ' + finalName);
  except
    on e: Exception do FError := e.ClassName + ': ' + e.Message;
  end;
end;

procedure AtomicDatagenMain;
var settings: TSettings; net: PAtomicNetwork; workers: array of TWorker;
    i: integer; arg, value, error, partialName, finalName: string; failed: boolean;
begin
  settings.OutputDir := '';
  settings.NetFile := '';
  settings.Games := 2;
  settings.StartGame := 0;
  settings.Threads := 1;
  settings.Depth := 3;
  settings.RandomPlies := 8;
  settings.MaxPlies := 300;
  settings.Nodes := 1000;
  settings.Seed := 20261205;
  settings.UseBoootSearch := false;
  settings.UseGlobalSeeds := false;
  try
    i := 1;
    while i <= ParamCount do
    begin
      arg := ParamStr(i);
      if (arg = '--help') or (arg = '-h') then
      begin
        Writeln('booot_atomic_datagen --net FILE --output DIR [--games N --start-game N --threads N --nodes N --depth N --random-plies N --max-plies N --seed N --seed-scheme legacy-v1|global-v2 --search-mode legacy|booot]');
        Exit;
      end;
      if i = ParamCount then raise Exception.Create('missing value for ' + arg);
      Inc(i);
      value := ParamStr(i);
      if arg = '--net' then settings.NetFile := ExpandFileName(value)
      else if arg = '--output' then settings.OutputDir := ExpandFileName(value)
      else if arg = '--games' then settings.Games := StrToInt(value)
      else if arg = '--start-game' then settings.StartGame := StrToInt(value)
      else if arg = '--threads' then settings.Threads := StrToInt(value)
      else if arg = '--nodes' then settings.Nodes := StrToInt64(value)
      else if arg = '--depth' then settings.Depth := StrToInt(value)
      else if arg = '--random-plies' then settings.RandomPlies := StrToInt(value)
      else if arg = '--max-plies' then settings.MaxPlies := StrToInt(value)
      else if arg = '--search-mode' then
      begin
        if (value <> 'legacy') and (value <> 'booot') then raise Exception.Create('search-mode must be legacy or booot');
        settings.UseBoootSearch := value = 'booot';
      end
      else if arg = '--seed-scheme' then
      begin
        if (value <> 'legacy-v1') and (value <> 'global-v2') then raise Exception.Create('seed-scheme must be legacy-v1 or global-v2');
        settings.UseGlobalSeeds := value = 'global-v2';
      end
      else if arg = '--seed' then
      begin
        if (StrToInt64(value) < 0) or (StrToInt64(value) > High(Cardinal)) then
          raise Exception.Create('seed must be an unsigned 32-bit integer');
        settings.Seed := Cardinal(StrToInt64(value));
      end
      else raise Exception.Create('unknown option ' + arg);
      Inc(i);
    end;
    if (settings.OutputDir = '') or (settings.NetFile = '') then raise Exception.Create('--net and --output are required');
    if (settings.Games < 1) or (settings.StartGame < 0) or
       (Int64(settings.StartGame) + settings.Games > High(integer)) or
       (settings.Threads < 1) or (settings.Threads > settings.Games) or
       (settings.Threads > 256) or (settings.Nodes < 1) or (settings.Depth < 1) or
       (settings.Depth > AtomicSearchMaxPly) or (settings.RandomPlies < 0) or
       (settings.MaxPlies < 1) or (settings.MaxPlies > AtomicSearchMaxHistory - AtomicSearchMaxPly - 2) or
       (settings.RandomPlies > settings.MaxPlies) then raise Exception.Create('invalid limits');
    if not ForceDirectories(settings.OutputDir) then raise Exception.Create('cannot create output directory');
    for i := 0 to settings.Threads - 1 do
    begin
      partialName := IncludeTrailingPathDelimiter(settings.OutputDir) + Format('worker-%.4d.partial', [i]);
      finalName := IncludeTrailingPathDelimiter(settings.OutputDir) + Format('worker-%.4d.jsonl', [i]);
      if FileExists(partialName) or FileExists(finalName) then
        raise Exception.Create('output shard already exists: ' + finalName);
    end;
    New(net);
    try
      if not AtomicNNLoad(settings.NetFile, net^, error) then raise Exception.Create('network: ' + error);
      SetLength(workers, settings.Threads);
      for i := 0 to High(workers) do workers[i] := TWorker.Create(i, settings, net);
      for i := 0 to High(workers) do workers[i].Start;
      failed := false;
      for i := 0 to High(workers) do
      begin
        workers[i].WaitFor;
        if workers[i].ErrorMessage <> '' then
        begin
          Writeln(ErrOutput, 'worker ', i, ': ', workers[i].ErrorMessage);
          failed := true;
        end;
        workers[i].Free;
      end;
      if failed then Halt(1);
    finally
      Dispose(net);
    end;
  except
    on e: Exception do begin Writeln(ErrOutput, e.Message); Halt(1); end;
  end;
end;

end.
