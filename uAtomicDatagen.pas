unit uAtomicDatagen;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

procedure AtomicDatagenMain;

implementation

uses Classes, SysUtils, uBoard, uBitBoards, uAtomicBoard, uAtomicOutcome,
  uAtomicNNUE, uAtomicSearch, uAtomicSearchAdvanced, uAtomicBullet, uAtomicBitbase, uAtomicEndgame;

{$IFDEF MSWINDOWS}
function BCryptGenRandom(algorithm, buffer: Pointer; length, flags: Cardinal): LongInt; stdcall;
  external 'bcrypt.dll' name 'BCryptGenRandom';
{$ENDIF}

const
  StartFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

type
  TSettings = record
    OutputDir, NetFile: string;
    Games, StartGame, Threads, Depth, RandomPlies, MaxPlies: integer;
    OpeningLimit, OpeningAttempts: integer;
    Nodes, SoftNodes, OpeningNodes: Int64;
    Seed: Cardinal;
    UseBoootSearch, ReversibleTT, UseGlobalSeeds, RandomPliesJitter, FilterNoisy: boolean;
    WriteJson, WriteBullet, SplitByGame: boolean;
  end;
  TKeys = array of Int64;
  TWorker = class(TThread)
  private
    FId: integer;
    FSettings: TSettings;
    FNet: PAtomicNetwork;
    FError: string;
    FResults: array[0..3] of Int64;
    FPositionCount, FRejectedOpenings: Int64;
    procedure WriteGame(var output: TextFile; binary: TFileStream; gameId: integer; table: PAtomicMoveTable);
  protected
    procedure Execute; override;
  public
    constructor Create(id: integer; const settings: TSettings; net: PAtomicNetwork);
    property ErrorMessage: string read FError;
  end;

function SecureRandomSeed: Cardinal;
{$IFNDEF MSWINDOWS}
var source: TFileStream;
{$ENDIF}
begin
  repeat
    {$IFDEF MSWINDOWS}
    if BCryptGenRandom(nil, @Result, SizeOf(Result), 2) <> 0 then
      raise Exception.Create('operating system random seed failed');
    {$ELSE}
    source := TFileStream.Create('/dev/urandom', fmOpenRead or fmShareDenyNone);
    try
      source.ReadBuffer(Result, SizeOf(Result));
    finally
      source.Free;
    end;
    {$ENDIF}
  until Result <> 0;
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

procedure TWorker.WriteGame(var output: TextFile; binary: TFileStream; gameId: integer; table: PAtomicMoveTable);
var board: TBoard; undo: TAtomicUndo; keys: TKeys; historyLength, ply, count, move,
    depth, bestMove, score, i, completedDepth, openingPlies, bulletCount, attempt, openingScore, openingDepth: integer;
    moves: TMoveList; outcome: TAtomicOutcome; whiteResult: Byte;
    resultAtDepth: TAtomicSearchResult; rng, gameSeed: Cardinal; nodesUsed, remaining: Int64;
    completed, openingAccepted: boolean; moveList, samples: TStringList; resultText, termination, line: string;
    quietHistory: TAtomicQuietHistory; bulletSamples: array of TAtomicBulletRecord;
{$IFDEF ATOMIC_GUARDED_PLAY}
    blast: TAtomicBlastConfig; rfp: TAtomicRFP; nmp: TAtomicNMP; lmp, fp: TAtomicMovePruning; iir: TAtomicIIR;
{$ENDIF}

  // Opening validation and self-play must use the same search profile.
  function SearchIteration: TAtomicSearchResult;
  begin
    if not FSettings.UseBoootSearch then
      Exit(AtomicAdvancedSearch(board, depth, remaining,
        Slice(keys, historyLength), nil, nil, FNet, nil, nil, false, [], true, true, table));
    Result := AtomicAdvancedSearch(board, depth, remaining,
      Slice(keys, historyLength), nil, nil, FNet, nil, nil, false, [], true, true, table,
      AtomicCaptureVictimWeightDefault, -AtomicMateScore - 1, true, nil,
      true, @quietHistory, false, nil, false, nil, false, false, false,
      nil, nil, false, AtomicMateScore + 1, true
{$IFDEF ATOMIC_GUARDED_PLAY}
      , true, nil, @blast, nil, @rfp, @nmp, @lmp, @fp, nil, nil, @iir,
      nil, nil, nil, nil, nil, nil, egFull
{$ENDIF}
    );
  end;

  function KeepSample: boolean;
  begin
    if not FSettings.FilterNoisy then Exit(true);
    if (move and CapPromoFlag) <> 0 then Exit(false);
{$IFDEF ATOMIC_GUARDED_PLAY}
    if FSettings.UseBoootSearch then
      Exit((Abs(score) < AtomicMateScore - AtomicSearchMaxPly) and
        not AtomicInCheck(board.SideToMove, board));
{$ENDIF}
    Result := true;
  end;

  procedure BeginDecision;
  begin
    if not FSettings.UseBoootSearch then Exit;
    FillChar(quietHistory, SizeOf(quietHistory), 0);
{$IFDEF ATOMIC_GUARDED_PLAY}
    AtomicTTNewSearch(table);
{$ENDIF}
  end;

begin
{$IFDEF ATOMIC_GUARDED_PLAY}
  FillChar(blast, SizeOf(blast), 0);
  blast.Options := AtomicDefaultBlastOptions;
  rfp := Default(TAtomicRFP);
  rfp.Enabled := AtomicDefaultReverseFutility;
  FillChar(nmp, SizeOf(nmp), 0);
  nmp.Mode := nmOn;
  FillChar(lmp, SizeOf(lmp), 0);
  lmp.Mode := lmOn;
  fp := lmp;
  FillChar(iir, SizeOf(iir), 0);
  iir.Mode := lmOn;
{$ENDIF}
  if FSettings.UseGlobalSeeds then
    gameSeed := Cardinal(((QWord(FSettings.Seed) + QWord(gameId) * 2654435761) mod QWord($FFFFFFFF)) + 1)
  else
  begin
    gameSeed := FSettings.Seed xor Cardinal((QWord(gameId) * 2654435761) and $FFFFFFFF);
    if gameSeed = 0 then gameSeed := 1;
  end;
  rng := gameSeed;
  openingPlies := FSettings.RandomPlies;
  openingScore := 0;
  openingDepth := 0;
  if FSettings.RandomPliesJitter and (FSettings.OpeningLimit < 0) then
    Inc(openingPlies, NextRandom(rng) and 1);
  FillChar(board, SizeOf(board), 0);
  SetBoard(StartFen, board);
  AtomicRefresh(board);
  AtomicTTClear(table);
  SetLength(keys, FSettings.MaxPlies + 1);
  historyLength := 0;
  moveList := TStringList.Create;
  samples := TStringList.Create;
  bulletCount := 0;
  if FSettings.WriteBullet then SetLength(bulletSamples, FSettings.MaxPlies);
  try
    ply := 0;
    if FSettings.OpeningLimit >= 0 then
    begin
      openingAccepted := false;
      for attempt := 1 to FSettings.OpeningAttempts do
      begin
        FillChar(board, SizeOf(board), 0);
        SetBoard(StartFen, board);
        AtomicRefresh(board);
        AtomicTTClear(table);
        historyLength := 0;
        ply := 0;
        moveList.Clear;
        openingPlies := FSettings.RandomPlies;
        if FSettings.RandomPliesJitter then Inc(openingPlies, NextRandom(rng) and 1);
        while ply < openingPlies do
        begin
          outcome := AtomicOutcomeWithLegalMoves(board, true, Slice(keys, historyLength), moves, count);
          if outcome <> aoOngoing then Break;
          move := moves[NextRandom(rng) mod Cardinal(count)].move;
          if FSettings.WriteJson then moveList.Add(JsonString(StringMove(move)));
          keys[historyLength] := AtomicRepetitionKey(board);
          Inc(historyLength);
          AtomicMakeMove(move, board, undo);
          Inc(ply);
        end;
        if ply <> openingPlies then Continue;
        outcome := AtomicOutcomeWithLegalMoves(board, true, Slice(keys, historyLength), moves, count);
        if outcome <> aoOngoing then Continue;
        nodesUsed := 0;
        completed := false;
        completedDepth := 0;
        score := 0;
        BeginDecision;
        for depth := 1 to FSettings.Depth do
        begin
          remaining := FSettings.OpeningNodes - nodesUsed;
          if remaining <= 0 then Break;
          resultAtDepth := SearchIteration;
          Inc(nodesUsed, resultAtDepth.Nodes);
          if not resultAtDepth.Complete then Break;
          score := resultAtDepth.Score;
          completed := true;
          completedDepth := depth;
        end;
        if completed and (Abs(score) <= FSettings.OpeningLimit) then
        begin
          openingScore := score;
          openingDepth := completedDepth;
          openingAccepted := true;
          AtomicTTClear(table);
          Break;
        end;
      end;
      if not openingAccepted then raise Exception.Create('could not find an opening within the verification limit');
      Inc(FRejectedOpenings, attempt - 1);
    end;
    while true do
    begin
      outcome := AtomicOutcomeWithLegalMoves(board, true, Slice(keys, historyLength), moves, count);
      if outcome <> aoOngoing then Break;
      if ply >= FSettings.MaxPlies then Break;
      if ply < openingPlies then
        move := moves[NextRandom(rng) mod Cardinal(count)].move
      else
      begin
        bestMove := 0;
        score := 0;
        completed := false;
        completedDepth := 0;
        nodesUsed := 0;
        BeginDecision;
        for depth := 1 to FSettings.Depth do
        begin
          if completed and (nodesUsed >= FSettings.SoftNodes) then Break;
          remaining := FSettings.Nodes - nodesUsed;
          if remaining <= 0 then Break;
          resultAtDepth := SearchIteration;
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
        if completed and KeepSample then
        begin
          if FSettings.WriteBullet then
          begin
            AtomicPackBullet(board, score, bulletSamples[bulletCount]);
            Inc(bulletCount);
          end;
          if FSettings.WriteJson then
          begin
            // JSON stores scores from White's perspective, exactly once.
            if board.SideToMove = Black then score := -score;
            samples.Add('{"ply":' + IntToStr(ply) + ',"fen":' + JsonString(ToFen(board)) +
              ',"score_white":' + IntToStr(score) + ',"depth":' + IntToStr(completedDepth) +
              ',"nodes_used":' + IntToStr(nodesUsed) + '}');
          end;
        end;
      end;
      if FSettings.WriteJson then moveList.Add(JsonString(StringMove(move)));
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
    if resultText = '*' then begin samples.Clear; bulletCount := 0; end;
    if resultText = '1-0' then Inc(FResults[0])
    else if resultText = '0-1' then Inc(FResults[1])
    else if resultText = '1/2-1/2' then Inc(FResults[2])
    else Inc(FResults[3]);
    if FSettings.WriteBullet then Inc(FPositionCount, bulletCount)
    else Inc(FPositionCount, samples.Count);
    if FSettings.WriteBullet and (bulletCount > 0) then
    begin
      if resultText = '1-0' then whiteResult := 2
      else if resultText = '0-1' then whiteResult := 0
      else whiteResult := 1;
      for i := 0 to bulletCount - 1 do AtomicBulletSetResult(bulletSamples[i], whiteResult);
      binary.WriteBuffer(bulletSamples[0], bulletCount * SizeOf(TAtomicBulletRecord));
    end;
    if FSettings.WriteJson then
    begin
    line := '{"type":"game","id":' + IntToStr(gameId) + ',"seed":' + IntToStr(gameSeed) +
      ',"opening_plies":' + IntToStr(openingPlies) +
      ',"opening_score_stm":' + IntToStr(openingScore) + ',"opening_depth":' + IntToStr(openingDepth) +
      ',"result":' + JsonString(resultText) + ',"termination":' + JsonString(termination) + ',"moves":[';
    for i := 0 to moveList.Count - 1 do
    begin if i > 0 then line := line + ','; line := line + moveList[i]; end;
    line := line + '],"positions":[';
    for i := 0 to samples.Count - 1 do
    begin if i > 0 then line := line + ','; line := line + samples[i]; end;
    Writeln(output, line + ']}');
    Flush(output);
    end;
  finally
    samples.Free;
    moveList.Free;
  end;
end;

procedure TWorker.Execute;
var output, stats: TextFile; partialName, finalName, binaryPartial, binaryFinal, validationPartial, validationFinal,
    statsPartial, statsFinal, searchModeName, seedScheme, ttInfo: string;
    gameId: Int64; table: PAtomicMoveTable; binary, validationBinary, targetBinary: TFileStream;
begin
  try
    if FSettings.UseBoootSearch then searchModeName := 'booot' else searchModeName := 'legacy';
    ttInfo := '';
    if FSettings.ReversibleTT then ttInfo := ',"reversible_tt":1';
{$IFDEF ATOMIC_GUARDED_PLAY}
    if FSettings.UseBoootSearch then
      ttInfo := ttInfo + ',"guarded_play":1,"tree_repetition":' +
        IntToStr(Ord(abTreeRep in AtomicDefaultBlastOptions)) +
        ',"reverse_futility":' + IntToStr(Ord(AtomicDefaultReverseFutility));
{$ENDIF}
    if FSettings.UseGlobalSeeds then seedScheme := 'global-v2' else seedScheme := 'legacy-v1';
    partialName := IncludeTrailingPathDelimiter(FSettings.OutputDir) + Format('worker-%.4d.partial', [FId]);
    finalName := IncludeTrailingPathDelimiter(FSettings.OutputDir) + Format('worker-%.4d.jsonl', [FId]);
    if FSettings.SplitByGame then
    begin
      binaryPartial := IncludeTrailingPathDelimiter(FSettings.OutputDir) + Format('worker-%.4d-train.bin.partial', [FId]);
      binaryFinal := IncludeTrailingPathDelimiter(FSettings.OutputDir) + Format('worker-%.4d-train.bin', [FId]);
    end
    else
    begin
      binaryPartial := IncludeTrailingPathDelimiter(FSettings.OutputDir) + Format('worker-%.4d.bin.partial', [FId]);
      binaryFinal := IncludeTrailingPathDelimiter(FSettings.OutputDir) + Format('worker-%.4d.bin', [FId]);
    end;
    validationPartial := IncludeTrailingPathDelimiter(FSettings.OutputDir) + Format('worker-%.4d-validation.bin.partial', [FId]);
    validationFinal := IncludeTrailingPathDelimiter(FSettings.OutputDir) + Format('worker-%.4d-validation.bin', [FId]);
    statsPartial := IncludeTrailingPathDelimiter(FSettings.OutputDir) + Format('worker-%.4d-stats.partial', [FId]);
    statsFinal := IncludeTrailingPathDelimiter(FSettings.OutputDir) + Format('worker-%.4d-stats.json', [FId]);
{$IFDEF ATOMIC_GUARDED_PLAY}
    if FSettings.UseBoootSearch then
      table := AtomicTTCreateBytes(16 * 1024 * 1024, true, FSettings.ReversibleTT, dtAll, true)
    else
{$ENDIF}
    table := AtomicTTCreateBytes(QWord(AtomicMoveTableSize) * SizeOf(TAtomicMoveEntry),
      false, FSettings.ReversibleTT);
    try
      binary := nil;
      validationBinary := nil;
      if FSettings.WriteBullet then binary := TFileStream.Create(binaryPartial, fmCreate);
      try
        if FSettings.WriteBullet and FSettings.SplitByGame then
          validationBinary := TFileStream.Create(validationPartial, fmCreate);
        if FSettings.WriteJson then
        begin
        AssignFile(output, partialName);
        Rewrite(output);
        Writeln(output, '{"type":"header","version":1,"worker":', FId,
          ',"threads":', FSettings.Threads, ',"games":', FSettings.Games,
          ',"start_game":', FSettings.StartGame, ',"seed_scheme":', JsonString(seedScheme),
          ',"seed":', FSettings.Seed, ',"nodes":', FSettings.Nodes,
          ',"soft_nodes":', FSettings.SoftNodes,
          ',"depth":', FSettings.Depth, ',"random_plies":', FSettings.RandomPlies,
          ',"random_plies_jitter":', Ord(FSettings.RandomPliesJitter),
          ',"filter_noisy":', Ord(FSettings.FilterNoisy),
          ',"split_by_game":', Ord(FSettings.SplitByGame),
          ',"opening_limit":', FSettings.OpeningLimit,
          ',"opening_nodes":', FSettings.OpeningNodes,
          ',"opening_attempts":', FSettings.OpeningAttempts,
          ',"max_plies":', FSettings.MaxPlies, ',"search_mode":',
          JsonString(searchModeName), ttInfo,
          ',"net":', JsonString(FSettings.NetFile), '}');
        end;
        try
        gameId := Int64(FSettings.StartGame) + FId;
        while gameId < Int64(FSettings.StartGame) + FSettings.Games do
        begin
          targetBinary := binary;
          if FSettings.SplitByGame and (gameId mod 10 = 0) then targetBinary := validationBinary;
          WriteGame(output, targetBinary, integer(gameId), table);
          Inc(gameId, FSettings.Threads);
        end;
        finally
          if FSettings.WriteJson then CloseFile(output);
        end;
      finally
        validationBinary.Free;
        binary.Free;
      end;
    finally
      AtomicTTFree(table);
    end;
    if FSettings.WriteJson and not RenameFile(partialName, finalName) then
      raise Exception.Create('cannot finalize shard ' + finalName);
    if FSettings.WriteBullet and not RenameFile(binaryPartial, binaryFinal) then
      raise Exception.Create('cannot finalize shard ' + binaryFinal);
    if FSettings.WriteBullet and FSettings.SplitByGame and not RenameFile(validationPartial, validationFinal) then
      raise Exception.Create('cannot finalize shard ' + validationFinal);
    AssignFile(stats, statsPartial);
    Rewrite(stats);
    try
      Writeln(stats, '{"worker":', FId, ',"seed":', FSettings.Seed, ',"white_wins":', FResults[0],
        ',"black_wins":', FResults[1], ',"draws":', FResults[2], ',"truncated":', FResults[3],
        ',"positions":', FPositionCount, ',"rejected_openings":', FRejectedOpenings, ttInfo, '}');
    finally
      CloseFile(stats);
    end;
    if not RenameFile(statsPartial, statsFinal) then raise Exception.Create('cannot finalize stats ' + statsFinal);
  except
    on e: Exception do FError := e.ClassName + ': ' + e.Message;
  end;
end;

procedure AtomicDatagenMain;
var settings: TSettings; net: PAtomicNetwork; workers: array of TWorker;
    i: integer; arg, value, error, partialName, finalName, binaryPartial, binaryFinal,
    trainPartial, trainFinal, validationPartial, validationFinal, statsPartial, statsFinal: string; failed: boolean;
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
  settings.SoftNodes := 0;
  settings.OpeningLimit := -1;
  settings.OpeningNodes := 20000;
  settings.OpeningAttempts := 100;
  settings.Seed := 0;
  settings.UseBoootSearch := false;
  settings.ReversibleTT := false;
  settings.UseGlobalSeeds := false;
  settings.RandomPliesJitter := false;
  settings.FilterNoisy := false;
  settings.WriteJson := true;
  settings.WriteBullet := false;
  settings.SplitByGame := false;
  try
    settings.Seed := SecureRandomSeed;
    i := 1;
    // The OpenBench adapter invokes this same executable as a child process.
    if (ParamCount > 0) and (ParamStr(1) = '--openbench-child') then Inc(i);
    while i <= ParamCount do
    begin
      arg := ParamStr(i);
      if (arg = '--help') or (arg = '-h') then
      begin
        Writeln('booot_atomic_datagen --net FILE --output DIR [--games N --start-game N --threads N --nodes N --soft-nodes N --depth N --random-plies N --random-plies-jitter true|false --opening-limit N --opening-nodes N --opening-attempts N --filter-noisy true|false --format jsonl|bullet|both --split-by-game true|false --max-plies N --seed N --seed-scheme legacy-v1|global-v2 --search-mode legacy|booot --reversible-tt true|false]');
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
      else if arg = '--soft-nodes' then settings.SoftNodes := StrToInt64(value)
      else if arg = '--opening-limit' then settings.OpeningLimit := StrToInt(value)
      else if arg = '--opening-nodes' then settings.OpeningNodes := StrToInt64(value)
      else if arg = '--opening-attempts' then settings.OpeningAttempts := StrToInt(value)
      else if arg = '--depth' then settings.Depth := StrToInt(value)
      else if arg = '--random-plies' then settings.RandomPlies := StrToInt(value)
      else if arg = '--max-plies' then settings.MaxPlies := StrToInt(value)
      else if arg = '--random-plies-jitter' then
      begin
        if (value <> 'true') and (value <> 'false') then raise Exception.Create('random-plies-jitter must be true or false');
        settings.RandomPliesJitter := value = 'true';
      end
      else if arg = '--filter-noisy' then
      begin
        if (value <> 'true') and (value <> 'false') then raise Exception.Create('filter-noisy must be true or false');
        settings.FilterNoisy := value = 'true';
      end
      else if arg = '--split-by-game' then
      begin
        if (value <> 'true') and (value <> 'false') then raise Exception.Create('split-by-game must be true or false');
        settings.SplitByGame := value = 'true';
      end
      else if arg = '--format' then
      begin
        if (value <> 'jsonl') and (value <> 'bullet') and (value <> 'both') then
          raise Exception.Create('format must be jsonl, bullet or both');
        settings.WriteJson := value <> 'bullet';
        settings.WriteBullet := value <> 'jsonl';
      end
      else if arg = '--search-mode' then
      begin
        if (value <> 'legacy') and (value <> 'booot') then raise Exception.Create('search-mode must be legacy or booot');
        settings.UseBoootSearch := value = 'booot';
      end
      else if arg = '--reversible-tt' then
      begin
        if (value <> 'true') and (value <> 'false') then raise Exception.Create('reversible-tt must be true or false');
        settings.ReversibleTT := value = 'true';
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
    if settings.ReversibleTT and not settings.UseBoootSearch then
      raise Exception.Create('--reversible-tt requires --search-mode booot');
    if (settings.OutputDir = '') or (settings.NetFile = '') then raise Exception.Create('--net and --output are required');
    if settings.SoftNodes = 0 then settings.SoftNodes := settings.Nodes;
    if (settings.Games < 1) or (settings.StartGame < 0) or
       (Int64(settings.StartGame) + settings.Games > High(integer)) or
       (settings.Threads < 1) or (settings.Threads > settings.Games) or
       (settings.Threads > 256) or (settings.Nodes < 1) or (settings.SoftNodes < 1) or
       (settings.SoftNodes > settings.Nodes) or (settings.OpeningLimit < -1) or
       (settings.OpeningNodes < 1) or (settings.OpeningAttempts < 1) or (settings.Depth < 1) or
       (settings.Depth > AtomicSearchMaxPly) or (settings.RandomPlies < 0) or
       (settings.MaxPlies < 1) or (settings.MaxPlies > AtomicSearchMaxHistory - AtomicSearchMaxPly - 2) or
       (settings.RandomPlies + Ord(settings.RandomPliesJitter) > settings.MaxPlies) then raise Exception.Create('invalid limits');
    if not ForceDirectories(settings.OutputDir) then raise Exception.Create('cannot create output directory');
    for i := 0 to settings.Threads - 1 do
    begin
      partialName := IncludeTrailingPathDelimiter(settings.OutputDir) + Format('worker-%.4d.partial', [i]);
      finalName := IncludeTrailingPathDelimiter(settings.OutputDir) + Format('worker-%.4d.jsonl', [i]);
      binaryPartial := IncludeTrailingPathDelimiter(settings.OutputDir) + Format('worker-%.4d.bin.partial', [i]);
      binaryFinal := IncludeTrailingPathDelimiter(settings.OutputDir) + Format('worker-%.4d.bin', [i]);
      trainPartial := IncludeTrailingPathDelimiter(settings.OutputDir) + Format('worker-%.4d-train.bin.partial', [i]);
      trainFinal := IncludeTrailingPathDelimiter(settings.OutputDir) + Format('worker-%.4d-train.bin', [i]);
      validationPartial := IncludeTrailingPathDelimiter(settings.OutputDir) + Format('worker-%.4d-validation.bin.partial', [i]);
      validationFinal := IncludeTrailingPathDelimiter(settings.OutputDir) + Format('worker-%.4d-validation.bin', [i]);
      statsPartial := IncludeTrailingPathDelimiter(settings.OutputDir) + Format('worker-%.4d-stats.partial', [i]);
      statsFinal := IncludeTrailingPathDelimiter(settings.OutputDir) + Format('worker-%.4d-stats.json', [i]);
      if FileExists(partialName) or FileExists(finalName) or FileExists(binaryPartial) or FileExists(binaryFinal) or
         FileExists(trainPartial) or FileExists(trainFinal) or FileExists(validationPartial) or FileExists(validationFinal) or
         FileExists(statsPartial) or FileExists(statsFinal) then
        raise Exception.Create('output shard already exists: ' + finalName);
    end;
    New(net);
    try
      if not AtomicNNLoad(settings.NetFile, net^, error) then raise Exception.Create('network: ' + error);
      Writeln('Datagen seed: ', settings.Seed);
{$IFDEF ATOMIC_GUARDED_PLAY}
      if settings.UseBoootSearch then InitAtomicBitbase;
{$ENDIF}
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
