unit uAtomicUci;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

procedure AtomicUciMain;
// Search a fixed list of positions with the default UCI options and return
// the node total. The list and depth are part of the OpenBench signature.
function AtomicUciBench: Int64;

implementation

uses Classes, SysUtils, SyncObjs, uAtomicClock, uAtomicBitbase, uAtomicEndgame, uBoard, uAtomicBoard, uAtomicOutcome, uAtomicSearch,
  uAtomicSearchAdvanced, uAtomicNNUE, uAtomicContinuation, uAtomicCaptureHistory, uAtomicOpenBench, uAtomicBlast, uAtomicCorrection, uAtomicRootBalance, uAtomicSMP;

const
  StartFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
  AtomicMaxSearchThreads = 64;
  AtomicDefaultHashMB = 16;
  AtomicMaxHashMB = 1024;
  BenchDepth = 8;
  // Openings, middlegames, both castling sides, en passant, adjacent kings,
  // promotion, a sparse ending and forced explosion wins and losses.
  BenchFens: array[0..19] of string = (
    'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
    'rnbqkbnr/1pp1pppp/8/p2p4/2P1P3/8/PP1P1PPP/RNBQKBNR w KQkq - 0 1',
    'r3k2r/1pp1bppp/p1np4/8/3P4/2P1PN2/PP3PPP/R3KB1R w KQkq - 1 9',
    'rn1qkb1r/1pp2pp1/p6p/3p4/4P3/1QPP1P1N/PP4PP/R3KB1R w KQkq - 0 9',
    'rnb1k1nr/3q2pp/1B3p2/pp1pp3/1bP3P1/3P4/PPQ1PPBP/R3K1NR w KQkq - 4 9',
    'rn1qkbr1/1bp5/4pppp/pp1p4/3PPP1P/2N4N/PPP5/R1BQKB1R w KQq - 1 9',
    'rn1q1rk1/1p2npbp/p7/3pp1p1/3PP3/2P2P1N/6PP/RN1QKB1R w KQ - 1 9',
    'r1b1k1nr/2p1qpp1/pp5p/3p4/P3PB2/5PPN/1PP4P/R2QK2R w KQkq - 1 9',
    'r1bqkb2/pp2pp2/2pp4/8/4N3/P3P3/1PPP1PPP/R1B1K2R w KQq - 0 9',
    'r3kb1r/pp1p3p/2p1pp2/1B4N1/6n1/P3P3/1PPP1PPP/R1B1K2R w KQkq - 2 9',
    'r3k2r/ppp1qppp/8/3pP3/8/8/PPP1QPPP/R3K2R w KQkq d6 0 12',
    'r3k2r/ppp2ppp/8/8/3Pp3/8/PPP2PPP/R3K2R b KQkq d3 0 12',
    '8/2p3p1/8/3kK3/8/1P4P1/3r4/1R2R3 w - - 0 40',
    '8/P5k1/8/2n5/8/5N2/1p4K1/8 w - - 0 50',
    '8/5k2/8/8/3Q4/8/2K5/8 w - - 0 60',
    'rnbqkb1r/pp1pp1pp/2p4n/8/4P3/2N5/PPPP1PPP/R1BQKB1R w KQkq - 0 5',
    'r2k2nr/p1p2ppp/8/1pbp4/1Q6/2P2NP1/PP5P/4RK1R w - - 1 17',
    '8/pp1k2pp/2pPb3/2K5/3nN3/4b1P1/PPP4P/R5R1 b - - 12 23',
    '8/pp1k2pp/2pPb3/1nK5/4N3/4b1P1/PPP4P/R5R1 w - - 13 24',
    '5k2/5Pr1/2p2R2/3p2p1/pP2p2p/P3P2P/2P5/4qB1K b - - 3 27');

type
  TKeys = array of Int64;
  TMoves = array of integer;
  // Owned by AtomicUciMain. Only the active worker borrows these tables,
  // and each parallel task gets a distinct slot until it has joined.
  TSessionTables = record
    Count: integer;
    SlotBudget: QWord;
    Slots: array[0..AtomicMaxSearchThreads - 1] of PAtomicMoveTable;
  end;
  PSessionTables = ^TSessionTables;
  TSearchWorker = class(TThread)
  private
    FBoard: TBoard;
    FKeys: TKeys;
    FDepth: integer;
    FNodeLimit: Int64;
    FDeadline: QWord;
    FTimePlan: TBoootTimePlan;
    FClockMove, FClockScore: integer;
    FRootResearch: TAtomicRootResearch;
    FStarted: TEvent;
    FRestrictRoot: boolean;
    FAllowedMoves: TMoves;
    FNet: PAtomicNetwork;
    FAdvanced, FUseLMR, FUseQuietHistory, FUseKillerMoves, FUseBoootOrdering, FUseContinuation, FUseBoootContinuationBonus, FUseContinuationCapturePenalty, FUseBoootContinuationUpdates: boolean;
    FUseCounterMoves: boolean;
    FUseCaptureHistory: boolean;
    FUseRootCaptureHistory: boolean;
    FUseAspiration: boolean;
    FUseAspirationFailHighReduction: boolean;
    FUseBoootLMR, FUseBoootImproving, FUseGroupedTT, FUseReversibleTT: boolean;
    FDeeperTT: TAtomicDeeperTT;
    FBoootTTMove: boolean;
    FPartialIteration: boolean;
    FEndgames: TAtomicEndgameMode;
    FBlast: TAtomicBlastConfig;
    FMatePruning: TAtomicMatePruning;
    FRFP: TAtomicRFP;
    FNMP: TAtomicNMP;
    FLMP, FFP, FDelta: TAtomicMovePruning;
    FIIR: TAtomicIIR;
    FSingular: TAtomicSingular;
    FProbCut: TAtomicProbCut;
    FMoveTable: PAtomicMoveTable;
    FSession: PSessionTables;
    FPreparedSlots: integer;
    FCorrectionMode: TAtomicMovePruningMode;
    FCorrections: array of TAtomicCorrection;
    FQuietHistory: TAtomicQuietHistory;
    FKillerMoves: TAtomicKillerMoves;
    FCounterMoves: TAtomicCounterMoves;
    FCaptureHistory: TAtomicCaptureHistory;
    FContinuation: TAtomicContinuationHistory;
    FCaptureVictimWeight: integer;
    FThreads: integer;
    FHashMB: integer;
    FParallelNodes: Int64;
    FBoootSMP, FUseSharedTT: boolean;
    FSharedTT: TAtomicSharedTT;
    FSharedBudget, FPrivateBytes: QWord;
    FSMPMain: TSearchWorker;
    FHelpers: array of TSearchWorker;
    FSMP: TSMPContext;
    FStable: TAtomicSearchResult;
    FStableSel: integer;
    FTotalNodes, FPublished: Int64;
    FSMPError: string;
    FPV: TAtomicPVTable;
    FDiagnostics, FWorkerPool, FRootBalance: boolean;
    FStartTicks, FAttemptTicks: QWord;
    FStartedDepth, FCompletedDepth, FSelDepth: integer;
    FCompletedNodes: Int64;
    FStopReason: string;
    function ClaimNode: boolean;
    function NewHelper(index: integer): TSearchWorker;
    procedure Iterate;
    procedure ExecuteSMP(fallback, count: integer);
    procedure UseReserve(const reason: string);
    procedure RootResearch;
    function ClockFinished(const res: TAtomicSearchResult): boolean;
    procedure BeginIteration(depth: integer);
    procedure TraceAttempt(depth, alpha, beta: integer; nodes: Int64;
      const res: TAtomicSearchResult; complete: boolean);
    procedure ReportIteration(depth: integer; nodes: Int64; const res: TAtomicSearchResult);
    function CorrectionFor(index: integer): PAtomicCorrection;
    procedure ReportStop(nodes: Int64);
    procedure MergeStats(const lmp, fp, delta: TAtomicMovePruning;
    const singular: TAtomicSingular; const iir: TAtomicIIR; const probCut: TAtomicProbCut;
    const nmp: TAtomicNMP; const rfp: TAtomicRFP; const mdp: TAtomicMatePruning; const blast: TAtomicBlastConfig);
    procedure ExecuteParallel;
    function AcquireTable(slot, count: integer): PAtomicMoveTable;
  protected
    procedure Execute; override;
  public
    constructor Create(const board: TBoard; const keys: TKeys; depth: integer;
      nodeLimit: Int64; startTicks, budgetMS: QWord; restrictRoot: boolean; const allowedMoves: TMoves;
      net: PAtomicNetwork; advanced, useLMR, useQuietHistory, useKillerMoves, useBoootOrdering, useContinuation, useBoootContinuationBonus, useContinuationCapturePenalty, useBoootContinuationUpdates: boolean;
      captureVictimWeight, threads, hashMB: integer; useCounterMoves, useCaptureHistory, useRootCaptureHistory, useAspiration, useAspirationFailHighReduction, useBoootLMR, useBoootImproving, useGroupedTT, useReversibleTT: boolean;
    deeperTT: TAtomicDeeperTT);
    destructor Destroy; override;
    function ShouldStop: boolean;
    function ReserveNode: boolean;
  end;

  TParallelSearchTask = class(TThread)
  private
    FOwner: TSearchWorker;
    FBoard: TBoard;
    FKeys: TKeys;
    FMoves: TMoves;
    FDepth: integer;
    FRootAlpha: integer;
    FCosts: TAtomicRootCosts;
    FTable: PAtomicMoveTable;
    FCorrection: PAtomicCorrection;
    FQuietHistory: PAtomicQuietHistory;
    FKillerMoves: PAtomicKillerMoves;
    FCounterMoves: PAtomicCounterMoves;
    FCaptureHistory: PAtomicCaptureHistory;
    FContinuation: PAtomicContinuationHistory;
    FResult: TAtomicSearchResult;
    FBlast: TAtomicBlastConfig;
    FMatePruning: TAtomicMatePruning;
    FRFP: TAtomicRFP;
    FNMP: TAtomicNMP;
    FLMP, FFP, FDelta: TAtomicMovePruning;
    FIIR: TAtomicIIR;
    FSingular: TAtomicSingular;
    FProbCut: TAtomicProbCut;
    FPV: TAtomicPVTable;
    FError: string;
    FRun, FDone: TEvent;
    FWorkStart, FWorkEnd: QWord;
    procedure Prepare(depth, rootAlpha: integer; const moves: TMoves);
    procedure RunGroup;
    procedure JoinGroup;
  protected
    procedure Execute; override;
  public
    constructor Create(owner: TSearchWorker; depth, rootAlpha: integer; const moves: TMoves;
      table: PAtomicMoveTable; quietHistory: PAtomicQuietHistory; killerMoves: PAtomicKillerMoves;
      continuation: PAtomicContinuationHistory; counterMoves: PAtomicCounterMoves;
      captureHistory: PAtomicCaptureHistory);
    destructor Destroy; override;
  end;

var OutputLock: TRTLCriticalSection;
    OutputMuted: boolean = false;

procedure SendLine(const s: string);
begin
  if OutputMuted then Exit;
  EnterCriticalSection(OutputLock);
  try
    Writeln(s);
    Flush(Output);
  finally
    LeaveCriticalSection(OutputLock);
  end;
end;

function FirstAllowedRootMove(const moves: TMoveList; count: integer;
  restrictRoot: boolean; const allowedMoves: TMoves): integer;
var i, j: integer;
begin
  for i := 0 to count - 1 do
  begin
    if not restrictRoot then Exit(moves[i].move);
    for j := 0 to High(allowedMoves) do
      if moves[i].move = allowedMoves[j] then Exit(moves[i].move);
  end;
  Result := 0;
end;

function ShouldStopSearch(context: Pointer): boolean;
begin
  Result := TSearchWorker(context).ShouldStop;
end;

function ShouldStopParallelSearch(context: Pointer): boolean;
begin
  Result := not TSearchWorker(context).ReserveNode;
end;

function ShouldStopSMP(context: Pointer): boolean;
var worker: TSearchWorker;
begin
  worker := TSearchWorker(context);
  Result := worker.ShouldStop or worker.FSMPMain.Terminated or
    not worker.FSMPMain.ClaimNode;
end;

constructor TSearchWorker.Create(const board: TBoard; const keys: TKeys; depth: integer;
  nodeLimit: Int64; startTicks, budgetMS: QWord; restrictRoot: boolean; const allowedMoves: TMoves;
  net: PAtomicNetwork; advanced, useLMR, useQuietHistory, useKillerMoves, useBoootOrdering, useContinuation, useBoootContinuationBonus, useContinuationCapturePenalty, useBoootContinuationUpdates: boolean;
  captureVictimWeight, threads, hashMB: integer; useCounterMoves, useCaptureHistory, useRootCaptureHistory, useAspiration, useAspirationFailHighReduction, useBoootLMR, useBoootImproving, useGroupedTT, useReversibleTT: boolean;
    deeperTT: TAtomicDeeperTT);
begin
  inherited Create(true);
  FreeOnTerminate := false;
  FStarted := TEvent.Create(nil, true, false, '');
  FBoard := board;
  FKeys := Copy(keys, 0, Length(keys));
  FDepth := depth;
  FNodeLimit := nodeLimit;
  FStartTicks := startTicks;
  if budgetMS <> 0 then FDeadline := startTicks + SearchDurationTicks(budgetMS);
  FRestrictRoot := restrictRoot;
  FAllowedMoves := Copy(allowedMoves, 0, Length(allowedMoves));
  FNet := net;
  FAdvanced := advanced;
  FUseLMR := useLMR;
  FUseQuietHistory := useQuietHistory;
  FUseKillerMoves := useKillerMoves;
  FUseBoootOrdering := useBoootOrdering;
  FUseContinuation := useContinuation and advanced;
  FUseBoootContinuationBonus := useBoootContinuationBonus;
  FUseContinuationCapturePenalty := useContinuationCapturePenalty;
  FUseBoootContinuationUpdates := useBoootContinuationUpdates;
  FUseCounterMoves := useCounterMoves and advanced;
  FUseCaptureHistory := useCaptureHistory and advanced;
  FUseRootCaptureHistory := useRootCaptureHistory and FUseCaptureHistory;
  FUseAspiration := useAspiration and advanced;
  FUseAspirationFailHighReduction := useAspirationFailHighReduction and FUseAspiration;
  FUseBoootLMR := useBoootLMR and useLMR and advanced;
  FUseBoootImproving := useBoootImproving and FUseBoootLMR;
  FUseGroupedTT := useGroupedTT and advanced;
  FUseReversibleTT := useReversibleTT and advanced;
  FDeeperTT := deeperTT;
  FCaptureVictimWeight := captureVictimWeight;
  FThreads := threads;
  FHashMB := hashMB;
  FParallelNodes := 0;
  FMoveTable := nil;
end;

destructor TSearchWorker.Destroy;
begin
  if FSession = nil then AtomicTTFree(FMoveTable);
  FStarted.Free;
  inherited Destroy;
end;

procedure ReleaseTables(var session: TSessionTables);
var i: integer;
begin
  for i := 0 to session.Count - 1 do AtomicTTFree(session.Slots[i]);
  session.Count := 0;
end;

function TSearchWorker.AcquireTable(slot, count: integer): PAtomicMoveTable;
var bytes: QWord;
begin
  Result := nil;
  bytes := (QWord(FHashMB) * 1024 * 1024 - FSharedBudget) div QWord(count);
  if FSession <> nil then
  begin
    // Root restrictions can change the number of groups even at fixed Threads.
    // Repartition before launching any tasks, keeping Hash a total budget.
    if (FSession^.Count <> count) or (FSession^.SlotBudget <> bytes) then
    begin
      ReleaseTables(FSession^);
      FSession^.Count := count;
      FSession^.SlotBudget := bytes;
    end;
    Result := FSession^.Slots[slot];
  end;
  if Result = nil then
  try
    Result := AtomicTTCreateBytes(bytes, FUseGroupedTT, FUseReversibleTT, FDeeperTT, FBoootTTMove);
  except
    on e: EOutOfMemory do
      SendLine('info string Hash allocation failed; continuing without this table');
  end;
  if Result <> nil then Inc(FPrivateBytes, QWord(Length(Result^.Entries)) * SizeOf(TAtomicMoveEntry));
  if FSession <> nil then
  begin
    // A time limit may interrupt allocation before all slots are visited.
    FPreparedSlots := slot + 1;
    FSession^.Slots[slot] := Result;
    AtomicTTNewSearch(Result);
  end;
end;

function TSearchWorker.ShouldStop: boolean;
begin
  Result := Terminated or ((FDeadline <> 0) and (SearchTicks >= FDeadline));
end;

// Only the coordinator writes FDeadline. Split-root tasks read it between
// changes. Independent SMP helpers use cancellation and never read it.
procedure TSearchWorker.UseReserve(const reason: string);
var maximum: QWord;
begin
  if FTimePlan.MaximumMS <= FTimePlan.NormalMS then Exit;
  maximum := FStartTicks + SearchDurationTicks(FTimePlan.MaximumMS);
  if (FDeadline >= maximum) or ShouldStop then Exit;
  FDeadline := maximum;
  if FDiagnostics then
    SendLine('info string clock extend ' + reason + ' depth ' + IntToStr(FStartedDepth) +
      ' limit ' + IntToStr(FTimePlan.MaximumMS));
end;

procedure TSearchWorker.RootResearch;
begin
  UseReserve('root');
end;

function TSearchWorker.ClockFinished(const res: TAtomicSearchResult): boolean;
var budget: Int64; elapsed: QWord;
begin
  Result := false;
  if (FTimePlan.NormalMS = 0) or (FCompletedDepth >= FDepth) or Terminated or
     ((FNodeLimit > 0) and (FCompletedNodes >= FNodeLimit)) then Exit;
  elapsed := SearchElapsedMS(FStartTicks, SearchTicks);
  budget := BoootNextBudget(FTimePlan, FClockMove, res.Move, elapsed);
  // Never revive an expired normal deadline after a slow iteration.
  if ShouldStop then budget := 0;
  if FDiagnostics then
    SendLine('info string clock iteration ' + IntToStr(FCompletedDepth) +
      ' changed ' + IntToStr(Ord(FClockMove <> res.Move)) +
      ' elapsed ' + IntToStr(elapsed) + ' next ' + IntToStr(budget));
  FClockMove := res.Move;
  FClockScore := res.Score;
  if budget = 0 then
  begin
    FStopReason := 'time';
    Exit(true);
  end;
  FDeadline := FStartTicks + SearchDurationTicks(budget);
end;

procedure TSearchWorker.BeginIteration(depth: integer);
begin
  FStartedDepth := depth;
  FSelDepth := 0;
  if FDiagnostics then
  begin
    FAttemptTicks := SearchTicks;
    SendLine('info string search start depth ' + IntToStr(depth) +
      ' time ' + IntToStr(SearchElapsedMS(FStartTicks, FAttemptTicks)));
  end;
end;

procedure TSearchWorker.TraceAttempt(depth, alpha, beta: integer; nodes: Int64;
  const res: TAtomicSearchResult; complete: boolean);
var status: string; nowTicks: QWord;
begin
  if not FDiagnostics then Exit;
  if not complete then status := 'interrupted'
  else if res.Outcome <> aoOngoing then status := 'terminal'
  else if res.Move = 0 then status := 'empty'
  else if res.Score <= alpha then status := 'fail-low'
  else if res.Score >= beta then status := 'fail-high'
  else if depth < FStartedDepth then status := 'verify'
  else status := 'complete';
  nowTicks := SearchTicks;
  SendLine('info string search attempt target ' + IntToStr(FStartedDepth) +
    ' depth ' + IntToStr(depth) + ' alpha ' + IntToStr(alpha) + ' beta ' + IntToStr(beta) +
    ' nodes ' + IntToStr(nodes) + ' ms ' + IntToStr(SearchElapsedMS(FAttemptTicks, nowTicks)) + ' ' + status);
  FAttemptTicks := nowTicks;
end;

procedure TSearchWorker.ReportIteration(depth: integer; nodes: Int64; const res: TAtomicSearchResult);
var i, matePly: integer; line, score: string; ms, nps: QWord;
begin
  FCompletedDepth := depth;
  FCompletedNodes := nodes;
  if res.Outcome <> aoOngoing then FStopReason := 'terminal'
  else if res.Move = 0 then FStopReason := 'no-root-moves';
  if Abs(res.Score) >= AtomicMateScore - AtomicSearchMaxPly then
  begin
    matePly := (AtomicMateScore - Abs(res.Score) + 1) div 2;
    if res.Score < 0 then matePly := -matePly;
    score := 'mate ' + IntToStr(matePly);
  end
  else score := 'cp ' + IntToStr(res.Score);
  ms := SearchElapsedMS(FStartTicks, SearchTicks);
  if ms = 0 then nps := 0 else nps := QWord(nodes) * 1000 div ms;
  line := 'info depth ' + IntToStr(depth) + ' seldepth ' + IntToStr(FSelDepth) +
    ' score ' + score + ' nodes ' + IntToStr(nodes) + ' time ' + IntToStr(ms) +
    ' nps ' + IntToStr(nps);
  if res.PV.Count > 0 then
  begin
    line := line + ' pv';
    for i := 0 to res.PV.Count - 1 do line := line + ' ' + StringMove(res.PV.Moves[i]);
  end;
  SendLine(line);
end;

procedure MergeMovePruning(var dest: TAtomicMovePruning; const source: TAtomicMovePruning);
begin
  if (source.Misses > 0) and ((dest.Misses = 0) or (source.Sample.Score > dest.Sample.Score)) then
    dest.Sample := source.Sample;
  Inc(dest.Candidates, source.Candidates);
  Inc(dest.Verified, source.Verified);
  Inc(dest.Misses, source.Misses);
  Inc(dest.Mates, source.Mates);
end;

procedure ReportMovePruning(const name: string; const stats: TAtomicMovePruning);
var i: integer; line: string;
begin
  SendLine('info string ' + name + ' mode ' + IntToStr(Ord(stats.Mode)) +
    ' candidates ' + IntToStr(stats.Candidates) + ' verified ' + IntToStr(stats.Verified) +
    ' misses ' + IntToStr(stats.Misses) + ' mates ' + IntToStr(stats.Mates));
  if stats.Misses = 0 then Exit;
  with stats.Sample do
  begin
    line := 'info string ' + name + '_sample depth ' + IntToStr(Depth) +
      ' ordinal ' + IntToStr(Ordinal);
    if (name = 'fp') or (name = 'delta') then
      line := line + ' eval ' + IntToStr(Eval) + ' margin ' + IntToStr(Limit)
    else line := line + ' limit ' + IntToStr(Limit);
    line := line + ' beta ' + IntToStr(Beta) + ' score ' + IntToStr(Score) + ' path';
    for i := 0 to Path.Count - 1 do line := line + ' ' + StringMove(Path.Moves[i]);
    SendLine(line);
  end;
end;

procedure MergeNMP(var dest: TAtomicNMP; const source: TAtomicNMP);
begin
  if (source.Misses > 0) and ((dest.Misses = 0) or (source.Sample.Score < dest.Sample.Score)) then
    dest.Sample := source.Sample;
  Inc(dest.Attempts, source.Attempts);
  Inc(dest.ProbeNodes, source.ProbeNodes);
  Inc(dest.Rechecks, source.Rechecks);
  Inc(dest.Cutoffs, source.Cutoffs);
  Inc(dest.Verified, source.Verified);
  Inc(dest.Misses, source.Misses);
  Inc(dest.LostMates, source.LostMates);
end;

procedure MergeProbCut(var dest: TAtomicProbCut; const source: TAtomicProbCut);
begin
  if (source.Misses > 0) and ((dest.Misses = 0) or (source.Sample.Score < dest.Sample.Score)) then
    dest.Sample := source.Sample;
  Inc(dest.Attempts, source.Attempts);
  Inc(dest.ProbeNodes, source.ProbeNodes);
  Inc(dest.Rechecks, source.Rechecks);
  Inc(dest.Cutoffs, source.Cutoffs);
  Inc(dest.Verified, source.Verified);
  Inc(dest.Misses, source.Misses);
  Inc(dest.LostMates, source.LostMates);
  Inc(dest.TTVetoes, source.TTVetoes);
end;

procedure ReportProbCut(const pc: TAtomicProbCut);
var i: integer; line: string;
begin
  SendLine('info string probcut mode ' + IntToStr(Ord(pc.Mode)) +
    ' attempts ' + IntToStr(pc.Attempts) + ' probe_nodes ' + IntToStr(pc.ProbeNodes) +
    ' rechecks ' + IntToStr(pc.Rechecks) + ' cutoffs ' + IntToStr(pc.Cutoffs) +
    ' verified ' + IntToStr(pc.Verified) + ' misses ' + IntToStr(pc.Misses) +
    ' lost_mates ' + IntToStr(pc.LostMates) + ' tt_vetoes ' + IntToStr(pc.TTVetoes));
  if pc.Misses = 0 then Exit;
  with pc.Sample do
  begin
    line := 'info string probcut_sample depth ' + IntToStr(Depth) +
      ' beta ' + IntToStr(Beta) + ' probe_score ' + IntToStr(ProbeScore) +
      ' score ' + IntToStr(Score) + ' capture ' + StringMove(Capture) + ' path';
    for i := 0 to Path.Count - 1 do line := line + ' ' + StringMove(Path.Moves[i]);
    SendLine(line);
  end;
end;

procedure ReportNMP(const nmp: TAtomicNMP);
var i: integer; line: string;
begin
  SendLine('info string nmp mode ' + IntToStr(Ord(nmp.Mode)) +
    ' attempts ' + IntToStr(nmp.Attempts) + ' probe_nodes ' + IntToStr(nmp.ProbeNodes) +
    ' rechecks ' + IntToStr(nmp.Rechecks) + ' cutoffs ' + IntToStr(nmp.Cutoffs) +
    ' verified ' + IntToStr(nmp.Verified) + ' misses ' + IntToStr(nmp.Misses) +
    ' lost_mates ' + IntToStr(nmp.LostMates));
  if nmp.Misses = 0 then Exit;
  with nmp.Sample do
  begin
    line := 'info string nmp_sample depth ' + IntToStr(Depth) +
      ' beta ' + IntToStr(Beta) + ' null_score ' + IntToStr(NullScore) +
      ' score ' + IntToStr(Score) + ' best ' + StringMove(Best) + ' path';
    for i := 0 to Path.Count - 1 do line := line + ' ' + StringMove(Path.Moves[i]);
    SendLine(line);
  end;
end;

procedure MergeRFP(var dest: TAtomicRFP; const source: TAtomicRFP);
var d: integer;
begin
  for d := 1 to AtomicRFPMaxDepth do
    with dest.ByDepth[d] do
    begin
      if (source.ByDepth[d].Misses > 0) and
         ((Misses = 0) or (source.ByDepth[d].WorstScore < WorstScore)) then
      begin
        WorstScore := source.ByDepth[d].WorstScore;
        WorstBeta := source.ByDepth[d].WorstBeta;
        WorstEval := source.ByDepth[d].WorstEval;
        WorstMove := source.ByDepth[d].WorstMove;
        WorstPath := source.ByDepth[d].WorstPath;
      end;
      Inc(Candidates, source.ByDepth[d].Candidates);
      Inc(Verified, source.ByDepth[d].Verified);
      Inc(Misses, source.ByDepth[d].Misses);
      Inc(LostMates, source.ByDepth[d].LostMates);
    end;
end;

procedure ReportRFP(const rfp: TAtomicRFP);
var d, i: integer; line: string;
begin
  for d := 1 to AtomicRFPMaxDepth do
    with rfp.ByDepth[d] do
    begin
      SendLine('info string rfp enabled ' + IntToStr(Ord(rfp.Enabled)) +
        ' depth ' + IntToStr(d) + ' candidates ' + IntToStr(Candidates) +
        ' verified ' + IntToStr(Verified) + ' misses ' + IntToStr(Misses) +
        ' lost_mates ' + IntToStr(LostMates));
      if Misses = 0 then Continue;
      line := 'info string rfp_sample depth ' + IntToStr(d) +
        ' eval ' + IntToStr(WorstEval) + ' beta ' + IntToStr(WorstBeta) +
        ' score ' + IntToStr(WorstScore) + ' best ' + StringMove(WorstMove) + ' path';
      for i := 0 to WorstPath.Count - 1 do line := line + ' ' + StringMove(WorstPath.Moves[i]);
      SendLine(line);
    end;
end;

function TSearchWorker.CorrectionFor(index: integer): PAtomicCorrection;
begin
  Result := nil;
  if Length(FCorrections) > 0 then Result := @FCorrections[index];
end;

procedure TSearchWorker.MergeStats(const lmp, fp, delta: TAtomicMovePruning;
    const singular: TAtomicSingular; const iir: TAtomicIIR; const probCut: TAtomicProbCut;
    const nmp: TAtomicNMP; const rfp: TAtomicRFP; const mdp: TAtomicMatePruning; const blast: TAtomicBlastConfig);
begin
  if FLMP.Mode <> lmOff then MergeMovePruning(FLMP, lmp);
  if FFP.Mode <> lmOff then MergeMovePruning(FFP, fp);
  if FDelta.Mode <> lmOff then MergeMovePruning(FDelta, delta);
  if FSingular.Mode <> lmOff then
  begin
    Inc(FSingular.Attempts, singular.Attempts);
    Inc(FSingular.ProbeNodes, singular.ProbeNodes);
    Inc(FSingular.Confirmed, singular.Confirmed);
    Inc(FSingular.Forced, singular.Forced);
    Inc(FSingular.Extended, singular.Extended);
  end;
  if FIIR.Mode <> lmOff then
  begin
    Inc(FIIR.PVNodes, iir.PVNodes);
    Inc(FIIR.CutNodes, iir.CutNodes);
    Inc(FIIR.ProtectedNodes, iir.ProtectedNodes);
    Inc(FIIR.Reduced, iir.Reduced);
  end;
  if FProbCut.Mode <> lmOff then MergeProbCut(FProbCut, probCut);
  if FNMP.Mode <> nmOff then MergeNMP(FNMP, nmp);
  if FRFP.Measure then MergeRFP(FRFP, rfp);
  if FMatePruning.Measure then
  begin
    Inc(FMatePruning.LowerCuts, mdp.LowerCuts);
    Inc(FMatePruning.UpperCuts, mdp.UpperCuts);
  end;
  if FBlast.Measure then
  begin
    Inc(FBlast.Wins, blast.Wins);
    Inc(FBlast.LMRCandidates, blast.LMRCandidates);
    Inc(FBlast.LMRThreats, blast.LMRThreats);
    Inc(FBlast.QNodes, blast.QNodes);
    Inc(FBlast.QDefences, blast.QDefences);
  end;
end;

procedure TSearchWorker.ReportStop(nodes: Int64);
var i, allocated: integer; bytes, hits, cuts, updates, magnitude: Int64; table: PAtomicMoveTable;
begin
  if not FDiagnostics then Exit;
  if (FSession <> nil) and (FMoveTable <> nil) then
  begin
    allocated := 0;
    bytes := 0;
    hits := 0;
    cuts := 0;
    for i := 0 to FPreparedSlots - 1 do
    begin
      table := FSession^.Slots[i];
      if table = nil then Continue;
      Inc(allocated);
      Inc(bytes, Length(table^.Entries) * SizeOf(TAtomicMoveEntry));
      Inc(hits, table^.ReusedEntries);
      Inc(cuts, table^.ReusedScores);
    end;
    SendLine('info string tt age ' + IntToStr(FMoveTable^.Age) +
      ' tables ' + IntToStr(allocated) + ' bytes ' + IntToStr(bytes) +
      ' reused ' + IntToStr(hits) + ' cuts ' + IntToStr(cuts));
  end;
  if FRFP.Measure then ReportRFP(FRFP);
  if FNMP.Mode <> nmOff then ReportNMP(FNMP);
  if FProbCut.Mode <> lmOff then ReportProbCut(FProbCut);
  if FLMP.Mode <> lmOff then ReportMovePruning('lmp', FLMP);
  if FFP.Mode <> lmOff then ReportMovePruning('fp', FFP);
  if FDelta.Mode <> lmOff then ReportMovePruning('delta', FDelta);
  if Length(FCorrections) > 0 then
  begin
    updates := 0;
    hits := 0;
    magnitude := 0;
    for i := 0 to High(FCorrections) do
    begin
      Inc(updates, FCorrections[i].Updates);
      Inc(hits, FCorrections[i].Hits);
      Inc(magnitude, FCorrections[i].AbsoluteSum);
    end;
    SendLine('info string correction mode ' + IntToStr(Ord(FCorrectionMode)) +
      ' updates ' + IntToStr(updates) + ' hits ' + IntToStr(hits) +
      ' abs_sum ' + IntToStr(magnitude));
  end;
  if FSingular.Mode <> lmOff then
    SendLine('info string singular mode ' + IntToStr(Ord(FSingular.Mode)) +
      ' attempts ' + IntToStr(FSingular.Attempts) + ' probe_nodes ' + IntToStr(FSingular.ProbeNodes) +
      ' confirmed ' + IntToStr(FSingular.Confirmed) + ' forced ' + IntToStr(FSingular.Forced) +
      ' extended ' + IntToStr(FSingular.Extended));
  if FIIR.Mode <> lmOff then
    SendLine('info string iir mode ' + IntToStr(Ord(FIIR.Mode)) +
      ' pv ' + IntToStr(FIIR.PVNodes) + ' cut ' + IntToStr(FIIR.CutNodes) +
      ' protected ' + IntToStr(FIIR.ProtectedNodes) + ' reduced ' + IntToStr(FIIR.Reduced));
  if FMatePruning.Measure then
    SendLine('info string mdp enabled ' + IntToStr(Ord(FMatePruning.Enabled)) +
      ' lower ' + IntToStr(FMatePruning.LowerCuts) +
      ' upper ' + IntToStr(FMatePruning.UpperCuts));
  if FBlast.Measure then
    SendLine('info string blast wins ' + IntToStr(FBlast.Wins) +
      ' lmr_candidates ' + IntToStr(FBlast.LMRCandidates) +
      ' lmr_threats ' + IntToStr(FBlast.LMRThreats) +
      ' qnodes ' + IntToStr(FBlast.QNodes) + ' qdefences ' + IntToStr(FBlast.QDefences));
  if FStopReason = '' then
  begin
    if FCompletedDepth = FDepth then FStopReason := 'depth'
    else if Terminated then FStopReason := 'stop'
    else if (FNodeLimit > 0) and (nodes >= FNodeLimit) then FStopReason := 'nodes'
    else if (FDeadline <> 0) and (SearchTicks >= FDeadline) then FStopReason := 'time'
    else FStopReason := 'incomplete';
  end;
  SendLine('info string search end reason ' + FStopReason +
    ' started ' + IntToStr(FStartedDepth) + ' completed ' + IntToStr(FCompletedDepth) +
    ' nodes ' + IntToStr(nodes) + ' incomplete ' + IntToStr(nodes - FCompletedNodes) +
    ' time ' + IntToStr(SearchElapsedMS(FStartTicks, SearchTicks)));
end;

function TSearchWorker.ReserveNode: boolean;
begin
  Result := not ShouldStop and ClaimNode;
end;

function TSearchWorker.ClaimNode: boolean;
var current: Int64;
begin
  Result := false;
  // Timed/depth searches have no global node cap; avoid an atomic write on
  // every node and aggregate the private counters after the tasks finish.
  if FNodeLimit = 0 then Exit(true);
  repeat
    current := InterlockedCompareExchange64(FParallelNodes, 0, 0);
    if current >= FNodeLimit then Exit;
  until InterlockedCompareExchange64(FParallelNodes, current + 1, current) = current;
  Result := true;
end;

constructor TParallelSearchTask.Create(owner: TSearchWorker; depth, rootAlpha: integer;
  const moves: TMoves; table: PAtomicMoveTable; quietHistory: PAtomicQuietHistory;
  killerMoves: PAtomicKillerMoves; continuation: PAtomicContinuationHistory;
  counterMoves: PAtomicCounterMoves; captureHistory: PAtomicCaptureHistory);
begin
  inherited Create(true);
  FreeOnTerminate := false;
  FOwner := owner;
  if owner.FWorkerPool then
  begin
    FRun := TEvent.Create(nil, false, false, '');
    FDone := TEvent.Create(nil, false, false, '');
  end;
  FKeys := Copy(owner.FKeys, 0, Length(owner.FKeys));
  FTable := table;
  FQuietHistory := quietHistory;
  FKillerMoves := killerMoves;
  FContinuation := continuation;
  FCounterMoves := counterMoves;
  FCaptureHistory := captureHistory;
  Prepare(depth, rootAlpha, moves);
end;

destructor TParallelSearchTask.Destroy;
begin
  // The coordinator has joined every started task before releasing its events.
  FRun.Free;
  FDone.Free;
  inherited Destroy;
end;

procedure TParallelSearchTask.Prepare(depth, rootAlpha: integer; const moves: TMoves);
begin
  // Called only before Start or after JoinGroup. Keep the table and history
  // pointers assigned to this slot, but merge only this iteration's counters.
  FBlast := Default(TAtomicBlastConfig);
  FMatePruning := Default(TAtomicMatePruning);
  FRFP := Default(TAtomicRFP);
  FNMP := Default(TAtomicNMP);
  FLMP := Default(TAtomicMovePruning);
  FFP := Default(TAtomicMovePruning);
  FDelta := Default(TAtomicMovePruning);
  FIIR := Default(TAtomicIIR);
  FSingular := Default(TAtomicSingular);
  FProbCut := Default(TAtomicProbCut);
  FBlast.Options := FOwner.FBlast.Options;
  FBlast.Measure := FOwner.FBlast.Measure;
  FMatePruning.Enabled := FOwner.FMatePruning.Enabled;
  FMatePruning.Measure := FOwner.FMatePruning.Measure;
  FNMP.Mode := FOwner.FNMP.Mode;
  FLMP.Mode := FOwner.FLMP.Mode;
  FFP.Mode := FOwner.FFP.Mode;
  FDelta.Mode := FOwner.FDelta.Mode;
  FIIR.Mode := FOwner.FIIR.Mode;
  FSingular.Mode := FOwner.FSingular.Mode;
  FProbCut.Mode := FOwner.FProbCut.Mode;
  FRFP.Enabled := FOwner.FRFP.Enabled;
  FRFP.Measure := FOwner.FRFP.Measure;
  FBoard := FOwner.FBoard;
  FMoves := Copy(moves, 0, Length(moves));
  FDepth := depth;
  FRootAlpha := rootAlpha;
end;

procedure TParallelSearchTask.JoinGroup;
begin
  if FDone = nil then WaitFor
  else if FDone.WaitFor(INFINITE) <> wrSignaled then
    raise Exception.Create('worker completion wait failed');
end;

procedure TParallelSearchTask.Execute;
begin
  // Like uThread.Idle_loop, but the lifetime here is one UCI go. The first
  // group is ready at Start. Auto-reset events retain an early wake-up.
  repeat
    if FOwner.FDiagnostics then FWorkStart := SearchTicks;
    try
      RunGroup;
    finally
      if FOwner.FDiagnostics then FWorkEnd := SearchTicks;
      if FDone <> nil then FDone.SetEvent;
    end;
    if FRun = nil then Exit;
    if FRun.WaitFor(INFINITE) <> wrSignaled then Exit;
  until Terminated;
end;

procedure TParallelSearchTask.RunGroup;
var costs: PAtomicRootCosts;
begin
  costs := nil;
  if FOwner.FRootBalance then costs := @FCosts;
  try
    if FOwner.FAdvanced then
      FResult := AtomicAdvancedSearch(FBoard, FDepth, 0, FKeys, nil, nil,
        FOwner.FNet, ShouldStopParallelSearch, FOwner, true, FMoves, true, true,
        FTable, FOwner.FCaptureVictimWeight, FRootAlpha, FOwner.FUseLMR, nil,
        FOwner.FUseQuietHistory, FQuietHistory, FOwner.FUseKillerMoves, FKillerMoves,
        FOwner.FUseBoootOrdering, FContinuation, FOwner.FUseBoootContinuationBonus, FOwner.FUseContinuationCapturePenalty, FOwner.FUseBoootContinuationUpdates, FCounterMoves, FCaptureHistory, false, AtomicMateScore + 1, FOwner.FUseBoootLMR, FOwner.FUseBoootImproving, @FPV, @FBlast, @FMatePruning, @FRFP, @FNMP, @FLMP, @FFP, @FDelta, nil, @FIIR, @FSingular, FCorrection, @FProbCut, costs, nil, nil, FOwner.FEndgames)
    else
      FResult := AtomicNNSearchRestricted(FBoard, FDepth, 0, FKeys,
        FOwner.FNet, ShouldStopParallelSearch, FOwner, true, FMoves, @FPV);
  except
    on e: Exception do
    begin
      FError := e.ClassName + ': ' + e.Message;
      FOwner.Terminate;
    end;
  end;
end;

procedure TSearchWorker.ExecuteParallel;
var rootMoves: TMoveList; count, i, j, kept, workerCount, depth, bestMove,
    bestScore, firstMove: integer; permitted, complete: boolean;
    outcome: TAtomicOutcome; groups: array of TMoves;
    tables: array of PAtomicMoveTable; tasks: array of TParallelSearchTask;
    histories: array of TAtomicQuietHistory; historyPtr: PAtomicQuietHistory;
    killers: array of TAtomicKillerMoves; killerPtr: PAtomicKillerMoves;
    counters: array of TAtomicCounterMoves; counterPtr, rootCounter: PAtomicCounterMoves;
    captureHistories: array of TAtomicCaptureHistory; capturePtr, rootCapture: PAtomicCaptureHistory;
    continuations: array of TAtomicContinuationHistory; continuationPtr, rootContinuation: PAtomicContinuationHistory;
    resultAtDepth: TAtomicSearchResult; totalNodes: Int64;
    serialTicks, launchTicks, waitTicks, releaseTicks, spreadTicks,
    workTicks, idleTicks, t0, t1, firstEnd, lastEnd: QWord;
    created, batches, balanced, migrations, samples: integer;
    plan: TAtomicRootPlan; byCost, shifted: boolean;
    firstNodes, largest, groupNodes, sumLargest, sumGroups: Int64;

  procedure SaveCost(move, slot: integer; nodes: Int64);
  var idx: integer;
  begin
    // Compare the entire encoding, including underpromotions on one square.
    for idx := 0 to count - 1 do
      if rootMoves[idx].move = move then
      begin
        plan[idx].Nodes := nodes;
        plan[idx].Slot := slot;
        Exit;
      end;
  end;

  procedure RememberIteration;
  var slot, k: integer;
  begin
    // No worker is writing after JoinGroup. Only a completed iteration
    // can replace the estimates. Missing moves force a round-robin fallback.
    FillChar(plan, SizeOf(plan), 0);
    SaveCost(firstMove, -1, firstNodes);
    for slot := 0 to workerCount - 1 do
      for k := 0 to High(tasks[slot].FCosts) do
        with tasks[slot].FCosts[k] do SaveCost(Move, slot, Nodes);
    Inc(samples);
  end;

  procedure ReleaseTasks;
  var slot: integer; start: QWord;
  begin
    if FDiagnostics then start := SearchTicks;
    // Wake all sleepers before joining any of them, including on an error
    // halfway through dispatch. The table and history arrays still exist.
    for slot := 0 to High(tasks) do
      if tasks[slot] <> nil then
      begin
        tasks[slot].Terminate;
        if tasks[slot].FRun <> nil then tasks[slot].FRun.SetEvent;
        if tasks[slot].Suspended then tasks[slot].Start;
      end;
    for slot := 0 to High(tasks) do
      if tasks[slot] <> nil then
      begin
        tasks[slot].WaitFor;
        FreeAndNil(tasks[slot]);
      end;
    if FDiagnostics then Inc(releaseTicks, SearchTicks - start);
  end;

begin
  serialTicks := 0;
  launchTicks := 0;
  waitTicks := 0;
  releaseTicks := 0;
  spreadTicks := 0;
  workTicks := 0;
  idleTicks := 0;
  created := 0;
  batches := 0;
  balanced := 0;
  migrations := 0;
  samples := 0;
  sumLargest := 0;
  sumGroups := 0;
  bestMove := 0;
  totalNodes := 0;
  outcome := AtomicOutcomeWithLegalMoves(FBoard, false, FKeys, rootMoves, count);
  if outcome <> aoOngoing then
  begin
    BeginIteration(1);
    FillChar(resultAtDepth, SizeOf(resultAtDepth), 0);
    resultAtDepth.Outcome := outcome;
    if outcome in [aoWin, aoLoss, aoCheckmate] then resultAtDepth.Score := AtomicMateScore;
    ReportIteration(1, 0, resultAtDepth);
    ReportStop(0);
    // A GUI may use different draw-adjudication rules. UCI still needs a
    // legal move when one exists, even though our search scores this as draw.
    bestMove := FirstAllowedRootMove(rootMoves, count, FRestrictRoot, FAllowedMoves);
    if bestMove = 0 then SendLine('bestmove 0000')
    else SendLine('bestmove ' + StringMove(bestMove));
    Exit;
  end;
  if FRestrictRoot then
  begin
    kept := 0;
    for i := 0 to count - 1 do
    begin
      permitted := false;
      for j := 0 to High(FAllowedMoves) do
        if rootMoves[i].move = FAllowedMoves[j] then begin permitted := true; Break; end;
      if permitted then begin rootMoves[kept] := rootMoves[i]; Inc(kept); end;
    end;
    count := kept;
  end;
  if count = 0 then
  begin
    FStopReason := 'no-root-moves';
    ReportStop(0);
    SendLine('bestmove 0000');
    Exit;
  end;
  if (abWin in FBlast.Options) and AtomicWinningCaptureInList(FBoard, rootMoves, count, bestMove) then
  begin
    BeginIteration(1);
    FSelDepth := 1;
    Inc(FBlast.Wins);
    FillChar(resultAtDepth, SizeOf(resultAtDepth), 0);
    resultAtDepth.Complete := true;
    resultAtDepth.Move := bestMove;
    resultAtDepth.Score := AtomicMateScore - 1;
    resultAtDepth.PV.Count := 1;
    resultAtDepth.PV.Moves[0] := bestMove;
    ReportIteration(1, 0, resultAtDepth);
    FStopReason := 'mate';
    ReportStop(0);
    SendLine('bestmove ' + StringMove(bestMove));
    Exit;
  end;
  bestMove := rootMoves[0].move;
  if FBoootSMP then
  begin
    ExecuteSMP(bestMove, count);
    Exit;
  end;
  workerCount := FThreads;
  if workerCount > count - 1 then workerCount := count - 1;
  FRootBalance := FRootBalance and FAdvanced and (workerCount >= 2);
  SetLength(groups, workerCount);
  SetLength(tables, workerCount);
  SetLength(tasks, workerCount);
  if FUseQuietHistory then SetLength(histories, workerCount);
  if FUseKillerMoves then SetLength(killers, workerCount);
  if FUseCounterMoves then SetLength(counters, workerCount);
  if FUseCaptureHistory then SetLength(captureHistories, workerCount);
  rootCounter := nil;
  if FUseCounterMoves then rootCounter := @FCounterMoves;
  rootCapture := nil;
  if FUseCaptureHistory then rootCapture := @FCaptureHistory;
  rootContinuation := nil;
  if FUseContinuation then
  begin
    rootContinuation := @FContinuation;
    SetLength(continuations, workerCount);
  end;
  try
   try
    if FUseContinuation then
      for i := 1 to workerCount - 1 do AtomicContinuationInit(continuations[i]);
    if FAdvanced then
    begin
      // The first root move runs before the groups, so it can reuse table 0.
      // A single legal root move still needs a table for that first search.
      kept := workerCount;
      if kept = 0 then kept := 1;
      if not ShouldStop then
        FMoveTable := AcquireTable(0, kept);
      if workerCount > 0 then tables[0] := FMoveTable;
      for i := 1 to workerCount - 1 do
        if not ShouldStop then
          tables[i] := AcquireTable(i, kept);
    end;
    for depth := 1 to FDepth do
    begin
      if ShouldStop or ((FNodeLimit > 0) and
        (InterlockedCompareExchange64(FParallelNodes, 0, 0) >= FNodeLimit)) then Break;
      // Establish a sound root bound with the previous iteration's best
      // move. The remaining groups use that bound, but never share TT state.
      BeginIteration(depth);
      firstMove := bestMove;
      if FDiagnostics then t0 := SearchTicks;
      if FAdvanced then
        resultAtDepth := AtomicAdvancedSearch(FBoard, depth, 0, FKeys, nil, nil,
          FNet, ShouldStopParallelSearch, Self, true, [firstMove], true, true,
          FMoveTable, FCaptureVictimWeight, -AtomicMateScore - 1, FUseLMR, nil,
          FUseQuietHistory, @FQuietHistory, FUseKillerMoves, @FKillerMoves, FUseBoootOrdering,
          rootContinuation, FUseBoootContinuationBonus, FUseContinuationCapturePenalty, FUseBoootContinuationUpdates, rootCounter, rootCapture, false, AtomicMateScore + 1, FUseBoootLMR, FUseBoootImproving, @FPV, @FBlast, @FMatePruning, @FRFP, @FNMP, @FLMP, @FFP, @FDelta, nil, @FIIR, @FSingular, CorrectionFor(0), @FProbCut, nil, nil, nil, FEndgames)
      else
        resultAtDepth := AtomicNNSearchRestricted(FBoard, depth, 0, FKeys,
          FNet, ShouldStopParallelSearch, Self, true, [firstMove], @FPV);
      if FDiagnostics then Inc(serialTicks, SearchTicks - t0);
      Inc(totalNodes, resultAtDepth.Nodes);
      FSelDepth := FPV.SelDepth;
      if not resultAtDepth.Complete or (resultAtDepth.Move = 0) then
      begin
        TraceAttempt(depth, -AtomicMateScore - 1, AtomicMateScore + 1,
          resultAtDepth.Nodes, resultAtDepth, false);
        Break;
      end;
      bestScore := resultAtDepth.Score;
      // The parallel root has no aspiration loop. Compare its previous
      // best move with the same +/-10 window before starting the groups.
      if (FTimePlan.NormalMS > 0) and (depth > 5) and
         (Abs(bestScore - FClockScore) >= 10) then UseReserve('parallel-score');
      firstNodes := resultAtDepth.Nodes;
      // As for aspiration, keep the short opening iterations unmodified.
      byCost := FRootBalance and (depth >= 6) and (samples > 0) and
        AtomicAssignGroups(rootMoves, count, firstMove, workerCount, plan, shifted);
      if byCost then
      begin
        Inc(balanced);
        if shifted then Inc(migrations);
      end;
      for i := 0 to workerCount - 1 do SetLength(groups[i], 0);
      j := 0;
      for i := 0 to count - 1 do
      begin
        if rootMoves[i].move = firstMove then Continue;
        if byCost then j := plan[i].Slot;
        kept := Length(groups[j]);
        SetLength(groups[j], kept + 1);
        groups[j][kept] := rootMoves[i].move;
        Inc(j);
        if j = workerCount then j := 0;
      end;
      try
        try
          if FDiagnostics then t0 := SearchTicks;
          for i := 0 to workerCount - 1 do
          begin
            if tasks[i] <> nil then
            begin
              tasks[i].Prepare(depth, bestScore, groups[i]);
              tasks[i].FRun.SetEvent;
              Continue;
            end;
            historyPtr := nil;
            if FUseQuietHistory then
              if i = 0 then historyPtr := @FQuietHistory else historyPtr := @histories[i];
            killerPtr := nil;
            if FUseKillerMoves then
              if i = 0 then killerPtr := @FKillerMoves else killerPtr := @killers[i];
            continuationPtr := nil;
            if FUseContinuation then
              if i = 0 then continuationPtr := @FContinuation else continuationPtr := @continuations[i];
            counterPtr := nil;
            if FUseCounterMoves then
              if i = 0 then counterPtr := @FCounterMoves else counterPtr := @counters[i];
            capturePtr := nil;
            if FUseCaptureHistory then
              if i = 0 then capturePtr := @FCaptureHistory else capturePtr := @captureHistories[i];
            tasks[i] := TParallelSearchTask.Create(Self, depth, bestScore, groups[i], tables[i], historyPtr, killerPtr, continuationPtr, counterPtr, capturePtr);
            Inc(created);
            tasks[i].FCorrection := CorrectionFor(i);
            tasks[i].Start;
          end;
        except
          Terminate;
          raise;
        end;
        if FDiagnostics then t1 := SearchTicks;
        for i := 0 to workerCount - 1 do tasks[i].JoinGroup;
        if FDiagnostics and (workerCount > 0) then
        begin
          Inc(batches);
          Inc(launchTicks, t1 - t0);
          Inc(waitTicks, SearchTicks - t1);
          firstEnd := tasks[0].FWorkEnd;
          lastEnd := firstEnd;
          for i := 0 to workerCount - 1 do
          begin
            if tasks[i].FWorkEnd < firstEnd then firstEnd := tasks[i].FWorkEnd;
            if tasks[i].FWorkEnd > lastEnd then lastEnd := tasks[i].FWorkEnd;
            Inc(workTicks, tasks[i].FWorkEnd - tasks[i].FWorkStart);
          end;
          Inc(spreadTicks, lastEnd - firstEnd);
          for i := 0 to workerCount - 1 do Inc(idleTicks, lastEnd - tasks[i].FWorkEnd);
        end;
        complete := true;
        largest := 0;
        groupNodes := 0;
        for i := 0 to workerCount - 1 do
        begin
          Inc(totalNodes, tasks[i].FResult.Nodes);
          if FDiagnostics then
          begin
            Inc(groupNodes, tasks[i].FResult.Nodes);
            if tasks[i].FResult.Nodes > largest then largest := tasks[i].FResult.Nodes;
          end;
          MergeStats(tasks[i].FLMP, tasks[i].FFP, tasks[i].FDelta, tasks[i].FSingular,
            tasks[i].FIIR, tasks[i].FProbCut, tasks[i].FNMP, tasks[i].FRFP,
            tasks[i].FMatePruning, tasks[i].FBlast);
          if tasks[i].FPV.SelDepth > FSelDepth then FSelDepth := tasks[i].FPV.SelDepth;
          if tasks[i].FError <> '' then
          begin
            SendLine('info string search worker failed: ' + tasks[i].FError);
            complete := false;
          end
          else if not tasks[i].FResult.Complete then complete := false
          else if tasks[i].FResult.Score > bestScore then
          begin
            bestScore := tasks[i].FResult.Score;
            resultAtDepth := tasks[i].FResult;
          end;
        end;
        if complete then
        begin
          if FRootBalance then RememberIteration;
          Inc(sumGroups, groupNodes);
          Inc(sumLargest, largest);
        end;
      finally
        if not FWorkerPool then ReleaseTasks;
      end;
      TraceAttempt(depth, -AtomicMateScore - 1, AtomicMateScore + 1,
        totalNodes - FCompletedNodes, resultAtDepth, complete);
      if not complete or (resultAtDepth.Move = 0) then Break;
      bestMove := resultAtDepth.Move;
      ReportIteration(depth, totalNodes, resultAtDepth);
      if Abs(resultAtDepth.Score) >= AtomicMateScore - AtomicSearchMaxPly then
      begin FStopReason := 'mate'; Break; end;
      if ClockFinished(resultAtDepth) then Break;
    end;
  finally
    if FWorkerPool then ReleaseTasks;
    if FSession = nil then
      for i := 1 to workerCount - 1 do AtomicTTFree(tables[i]);
  end;
  except
    on e: Exception do SendLine('info string parallel search failed: ' + e.ClassName + ': ' + e.Message);
  end;
  if FNodeLimit > 0 then totalNodes := InterlockedCompareExchange64(FParallelNodes, 0, 0);
  if FDiagnostics and FAdvanced then
    SendLine('info string rootbalance enabled ' + IntToStr(Ord(FRootBalance)) +
      ' samples ' + IntToStr(samples) + ' planned ' + IntToStr(balanced) + ' shifted ' + IntToStr(migrations) +
      ' groups ' + IntToStr(sumGroups) + ' largest ' + IntToStr(sumLargest));
  // Wall intervals overlap worker execution. idle is summed across workers.
  if FDiagnostics then
    SendLine('info string parallel pool ' + IntToStr(Ord(FWorkerPool)) +
      ' slots ' + IntToStr(workerCount) + ' created ' + IntToStr(created) +
      ' batches ' + IntToStr(batches) + ' hz ' + IntToStr(SearchDurationTicks(1000)) +
      ' serial ' + IntToStr(serialTicks) + ' dispatch ' + IntToStr(launchTicks) +
      ' wait ' + IntToStr(waitTicks) + ' release ' + IntToStr(releaseTicks) +
      ' spread ' + IntToStr(spreadTicks) + ' work ' + IntToStr(workTicks) +
      ' idle ' + IntToStr(idleTicks));
  ReportStop(totalNodes);
  SendLine('info nodes ' + IntToStr(totalNodes));
  SendLine('bestmove ' + StringMove(bestMove));
end;

// Booot CopyThread: each helper owns the board, history, PV, NNUE
// accumulators and one partition of the TT. Only the leader owns the clock.
function TSearchWorker.NewHelper(index: integer): TSearchWorker;
begin
  Result := TSearchWorker.Create(FBoard, FKeys, FDepth, 0, FStartTicks, 0,
    FRestrictRoot, FAllowedMoves, FNet, FAdvanced, FUseLMR, FUseQuietHistory,
    FUseKillerMoves, FUseBoootOrdering, FUseContinuation, FUseBoootContinuationBonus,
    FUseContinuationCapturePenalty, FUseBoootContinuationUpdates, FCaptureVictimWeight,
    1, FHashMB, FUseCounterMoves, FUseCaptureHistory, FUseRootCaptureHistory,
    FUseAspiration, FUseAspirationFailHighReduction, FUseBoootLMR, FUseBoootImproving,
    FUseGroupedTT, FUseReversibleTT, FDeeperTT);
  Result.FSMPMain := Self;
  Result.FSMP.Hints := FSMP.Hints;
  Result.FSMP.Index := index;
  Result.FSession := FSession;
  Result.FBoootTTMove := FBoootTTMove;
  Result.FEndgames := FEndgames;
  Result.FBlast := FBlast;
  Result.FMatePruning := FMatePruning;
  Result.FRFP := FRFP;
  Result.FNMP := FNMP;
  Result.FLMP := FLMP;
  Result.FFP := FFP;
  Result.FDelta := FDelta;
  Result.FIIR := FIIR;
  Result.FSingular := FSingular;
  Result.FProbCut := FProbCut;
  Result.FCorrectionMode := FCorrectionMode;
end;

procedure TSearchWorker.ExecuteSMP(fallback, count: integer);
var i, started, bestMove: integer; w, winner: TSearchWorker;
    total, completed, hits, writes, probes, stores, cuts: Int64;
    sharedBytes: QWord;
begin
  if count > FThreads then count := FThreads;
  started := 0;
  bestMove := fallback;
  total := 0;
  completed := 0;
  hits := 0;
  writes := 0;
  probes := 0;
  stores := 0;
  cuts := 0;
  sharedBytes := 0;
  winner := Self;
  FSMPMain := Self;
  try
    try
      SetLength(FHelpers, count);
      FHelpers[0] := Self;
      FSMP.Hints := TSMPHints.Create;
      if FUseSharedTT and (count > 1) and (FNet <> nil) and (FCorrectionMode <> lmOn) then
        FSharedBudget := QWord(FHashMB) * 1024 * 1024 div 8;
      if not ShouldStop then FMoveTable := AcquireTable(0, count);
      // Allocate before starting helpers. Partition changes can free tables.
      for i := 1 to count - 1 do
      begin
        if ShouldStop then Break;
        FHelpers[i] := NewHelper(i);
        FHelpers[i].FMoveTable := AcquireTable(i, count);
      end;
      // The old partition has been released before allocating the shared
      // part. It belongs to this go only, even when PersistentTT is enabled.
      if (FSharedBudget <> 0) and not ShouldStop then
      try
        FSharedTT := TAtomicSharedTT.Create(FSharedBudget, FNet);
        sharedBytes := FSharedTT.CapacityBytes;
        for i := 1 to count - 1 do FHelpers[i].FSharedTT := FSharedTT;
      except
        on EOutOfMemory do SendLine('info string shared TT unavailable, using private tables');
      end;
      try
        for i := 1 to count - 1 do
        begin
          if ShouldStop or (FHelpers[i] = nil) then Break;
          FHelpers[i].Start;
          started := i;
        end;
        if not ShouldStop then Iterate;
      finally
        for i := 1 to started do FHelpers[i].Terminate;
        for i := 1 to started do FHelpers[i].WaitFor;
      end;
      // Think compares FullDepth first, then BestValue. Keep the leader on
      // exact ties. Nothing below reads live PV or history data.
      for i := 0 to started do
      begin
        w := FHelpers[i];
        Inc(total, w.FTotalNodes);
        Inc(completed, w.FCompletedNodes);
        Inc(hits, w.FSMP.Hits);
        Inc(writes, w.FSMP.Writes);
        Inc(probes, w.FSMP.ScoreProbes);
        Inc(stores, w.FSMP.ScoreWrites);
        Inc(cuts, w.FSMP.ScoreCuts);
        if w.FStartedDepth > FStartedDepth then FStartedDepth := w.FStartedDepth;
        if w.FSMPError <> '' then
        begin
          SendLine('info string search worker failed: ' + w.FSMPError);
          Continue;
        end;
        if FDiagnostics then
          SendLine('info string smpworker id ' + IntToStr(i) +
            ' depth ' + IntToStr(w.FCompletedDepth) + ' score ' + IntToStr(w.FStable.Score) +
            ' nodes ' + IntToStr(w.FTotalNodes) + ' completed ' + IntToStr(w.FCompletedNodes));
        if i = 0 then Continue;
        if FDiagnostics then
        begin
          MergeStats(w.FLMP, w.FFP, w.FDelta, w.FSingular,
            w.FIIR, w.FProbCut, w.FNMP, w.FRFP,
            w.FMatePruning, w.FBlast);
          if Length(w.FCorrections) > 0 then FCorrections[i] := w.FCorrections[0];
        end;
        if (w.FCompletedDepth > winner.FCompletedDepth) or
           ((w.FCompletedDepth = winner.FCompletedDepth) and
            (w.FStable.Score > winner.FStable.Score)) then winner := w;
      end;
      if winner.FCompletedDepth > 0 then
      begin
        bestMove := winner.FStable.Move;
        FSelDepth := winner.FStableSel;
        ReportIteration(winner.FCompletedDepth, completed, winner.FStable);
      end;
      if FDiagnostics and FUseSharedTT then
        SendLine('info string sharedtt private ' + IntToStr(FPrivateBytes) +
          ' shared ' + IntToStr(sharedBytes) + ' probes ' + IntToStr(probes) +
          ' stores ' + IntToStr(stores) + ' cuts ' + IntToStr(cuts));
      if FDiagnostics then
        SendLine('info string smp workers ' + IntToStr(started + 1) +
          ' winner ' + IntToStr(winner.FSMP.Index) + ' depth ' + IntToStr(FCompletedDepth) +
          ' hits ' + IntToStr(hits) + ' writes ' + IntToStr(writes));
    except
      on e: Exception do
      begin
        SendLine('info string SMP failed: ' + e.ClassName + ': ' + e.Message);
        if FStable.Move <> 0 then bestMove := FStable.Move;
      end;
    end;
  finally
    for i := 1 to High(FHelpers) do FHelpers[i].Free;
    SetLength(FHelpers, 0);
    FreeAndNil(FSharedTT);
    FSMP.Hints.Free;
    FSMP.Hints := nil;
    FSMPMain := nil;
  end;
  ReportStop(total);
  SendLine('bestmove ' + StringMove(bestMove));
end;

procedure TSearchWorker.Execute;
var remaining: Int64; i, j, count: integer; permitted: boolean;
    fallbackMoves: TMoveList;
begin
  FStarted.SetEvent;
  if FDiagnostics then
  begin
    if FDeadline = 0 then remaining := 0 else remaining := SearchElapsedMS(FStartTicks, FDeadline);
    SendLine('info string search budget ms ' + IntToStr(remaining) +
      ' nodes ' + IntToStr(FNodeLimit) + ' depth ' + IntToStr(FDepth) +
      ' threads ' + IntToStr(FThreads));
    if FTimePlan.NormalMS > 0 then
      SendLine('info string clock normal ' + IntToStr(FTimePlan.NormalMS) +
        ' maximum ' + IntToStr(FTimePlan.MaximumMS) + ' overhead ' + IntToStr(FTimePlan.OverheadMS));
  end;
  try
    if FAdvanced and FUseContinuation then AtomicContinuationInit(FContinuation);
    if (FCorrectionMode <> lmOff) and (FNet <> nil) then
    begin
      SetLength(FCorrections, FThreads);
      for i := 0 to High(FCorrections) do FCorrections[i].Apply := FCorrectionMode = lmOn;
    end;
  except
    on e: Exception do
    begin
      if FSMPMain <> nil then
      begin FSMPError := e.ClassName + ': ' + e.Message; Exit; end;
      SendLine('info string search history allocation failed: ' + e.ClassName + ': ' + e.Message);
      count := AtomicLegalMoves(FBoard, fallbackMoves);
      for i := 0 to count - 1 do
      begin
        permitted := not FRestrictRoot;
        for j := 0 to High(FAllowedMoves) do
          if fallbackMoves[i].move = FAllowedMoves[j] then permitted := true;
        if permitted then begin SendLine('bestmove ' + StringMove(fallbackMoves[i].move)); Exit; end;
      end;
      SendLine('bestmove 0000');
      Exit;
    end;
  end;
  if FSMPMain <> nil then
  begin
    try
      Iterate;
    except
      on e: Exception do FSMPError := e.ClassName + ': ' + e.Message;
    end;
    Exit;
  end;
  if FThreads > 1 then
  begin
    ExecuteParallel;
    Exit;
  end;
  if FAdvanced and not ShouldStop then FMoveTable := AcquireTable(0, 1);
  Iterate;
end;

procedure TSearchWorker.Iterate;
var depth, bestMove, lastScore, rootAlpha, rootBeta, delta,
    retryReduction, attemptDepth: integer;
    totalNodes, remaining: Int64; iterationComplete, fullDepthOnly: boolean;
    resultAtDepth: TAtomicSearchResult; continuationPtr: PAtomicContinuationHistory;
    counterPtr: PAtomicCounterMoves;
    capturePtr: PAtomicCaptureHistory;
    fallbackMoves: TMoveList; count, i, provenMove: integer;
    outcome: TAtomicOutcome;
    stopTest: TAtomicSearchStop;
    smp: PSMPContext;
    published: Int64;
begin
  continuationPtr := nil;
  counterPtr := nil;
  if FUseCounterMoves then counterPtr := @FCounterMoves;
  capturePtr := nil;
  if FUseCaptureHistory then capturePtr := @FCaptureHistory;
  if FAdvanced and FUseContinuation then continuationPtr := @FContinuation;
  if FTimePlan.NormalMS > 0 then FRootResearch := RootResearch;
  stopTest := ShouldStopSearch;
  smp := nil;
  if FSMPMain <> nil then
  begin
    stopTest := ShouldStopSMP;
    smp := @FSMP;
  end;
  bestMove := 0;
  lastScore := 0;
  totalNodes := 0;
  for depth := 1 to FDepth do
  begin
    if ShouldStop then Break;
    rootAlpha := -AtomicMateScore - 1;
    rootBeta := AtomicMateScore + 1;
    delta := 10;
    if FUseAspiration and (depth > 5) and (bestMove <> 0) then
    begin
      rootAlpha := lastScore - delta;
      rootBeta := lastScore + delta;
      if rootAlpha < -AtomicMateScore - 1 then rootAlpha := -AtomicMateScore - 1;
      if rootBeta > AtomicMateScore + 1 then rootBeta := AtomicMateScore + 1;
    end;
    iterationComplete := false;
    provenMove := bestMove;
    retryReduction := 0;
    fullDepthOnly := false;
    while not ShouldStop do
    begin
      remaining := 0;
      if FNodeLimit > 0 then
      begin
        if totalNodes >= FNodeLimit then Break;
        remaining := FNodeLimit - totalNodes;
        // Preserve the existing per-attempt cap for very large UCI limits.
        if remaining > High(integer) then remaining := High(integer);
      end;
      if FStartedDepth <> depth then BeginIteration(depth);
      attemptDepth := depth;
      if FUseAspirationFailHighReduction and not fullDepthOnly then
      begin
        attemptDepth := depth - retryReduction;
        if attemptDepth < 1 then attemptDepth := 1;
      end;
      {$IFDEF ATOMIC_ASPIRATION_TRACE}
      if (FSMPMain = nil) or (FSMPMain = Self) then
        SendLine('info string aspiration attempt target ' + IntToStr(depth) +
        ' depth ' + IntToStr(attemptDepth));
      {$ENDIF}
      if FAdvanced then
        resultAtDepth := AtomicAdvancedSearch(FBoard, attemptDepth, remaining, FKeys, nil, nil,
          FNet, stopTest, Self, FRestrictRoot, FAllowedMoves, true, true, FMoveTable,
          FCaptureVictimWeight, rootAlpha, FUseLMR, nil, FUseQuietHistory, @FQuietHistory,
          FUseKillerMoves, @FKillerMoves, FUseBoootOrdering, continuationPtr, FUseBoootContinuationBonus, FUseContinuationCapturePenalty, FUseBoootContinuationUpdates, counterPtr, capturePtr, FUseRootCaptureHistory, rootBeta, FUseBoootLMR, FUseBoootImproving, @FPV, @FBlast, @FMatePruning, @FRFP, @FNMP, @FLMP, @FFP, @FDelta, FRootResearch, @FIIR, @FSingular, CorrectionFor(0), @FProbCut, nil, smp, FSharedTT, FEndgames)
      else
        resultAtDepth := AtomicNNSearchRestricted(FBoard, depth, remaining, FKeys,
          FNet, ShouldStopSearch, Self, FRestrictRoot, FAllowedMoves, @FPV);
      Inc(totalNodes, resultAtDepth.Nodes);
      if smp <> nil then FTotalNodes := totalNodes;
      if FPV.SelDepth > FSelDepth then FSelDepth := FPV.SelDepth;
      TraceAttempt(attemptDepth, rootAlpha, rootBeta, resultAtDepth.Nodes,
        resultAtDepth, resultAtDepth.Complete);
      // Keep a legal fallback even when the first iteration was interrupted.
      if (bestMove = 0) and (resultAtDepth.Move <> 0) then bestMove := resultAtDepth.Move;
      // Follow a chain of proofs that starts at the previous best move. A
      // fail-low or a different first move breaks it.
      if (attemptDepth = depth) and (provenMove <> 0) then
        if (resultAtDepth.FirstMove = provenMove) and (resultAtDepth.ProvenMove <> 0) then
          provenMove := resultAtDepth.ProvenMove
        else if resultAtDepth.Complete then provenMove := bestMove;
      if not resultAtDepth.Complete then Break;
      if (resultAtDepth.Outcome <> aoOngoing) or (resultAtDepth.Move = 0) then
      begin iterationComplete := true; Break; end;
      if resultAtDepth.Score <= rootAlpha then
      begin
        UseReserve('fail-low');
        retryReduction := 0;
        rootBeta := (rootAlpha + rootBeta) div 2;
        rootAlpha := resultAtDepth.Score - delta;
        if rootAlpha < -AtomicMateScore - 1 then rootAlpha := -AtomicMateScore - 1;
      end
      else if resultAtDepth.Score >= rootBeta then
      begin
        UseReserve('fail-high');
        rootBeta := resultAtDepth.Score + delta;
        if rootBeta > AtomicMateScore + 1 then rootBeta := AtomicMateScore + 1;
        // Booot's hbc grows only for scores below 1200 cp in magnitude.
        if FUseAspirationFailHighReduction and not fullDepthOnly and
           (Abs(resultAtDepth.Score) < 1200) and (retryReduction < depth - 1) then
          Inc(retryReduction);
      end
      else if attemptDepth < depth then
      begin
        // Reduced searches guide ordering and window expansion, but cannot
        // certify the score or the reported full-depth iteration.
        {$IFDEF ATOMIC_ASPIRATION_TRACE}
        if (FSMPMain = nil) or (FSMPMain = Self) then
          SendLine('info string aspiration verify target ' + IntToStr(depth));
        {$ENDIF}
        fullDepthOnly := true;
        Continue;
      end
      else begin iterationComplete := true; Break; end;
      delta := delta + delta div 4 + 2;
    end;
    if not iterationComplete then
    begin
      if FPartialIteration and (smp = nil) and (provenMove <> bestMove) then
      begin
        SendLine('info string partial iteration ' + IntToStr(depth) + ' prefers ' +
          StringMove(provenMove) + ' to ' + StringMove(bestMove));
        bestMove := provenMove;
      end;
      Break;
    end;
    bestMove := resultAtDepth.Move;
    lastScore := resultAtDepth.Score;
    if smp = nil then ReportIteration(depth, totalNodes, resultAtDepth)
    else
    begin
      // Publish only verified full depths. A retry or interrupted aspiration
      // search must never replace a worker's stable PV.
      FStable := resultAtDepth;
      FStableSel := FSelDepth;
      FCompletedDepth := depth;
      FCompletedNodes := totalNodes;
      if FSMPMain <> Self then
        InterlockedExchange64(FPublished, totalNodes)
      else if depth < FDepth then
      begin
        published := totalNodes;
        for i := 1 to High(FHelpers) do
          Inc(published, InterlockedCompareExchange64(FHelpers[i].FPublished, 0, 0));
        ReportIteration(depth, published, resultAtDepth);
        FCompletedNodes := totalNodes;
      end;
    end;
    if (resultAtDepth.Outcome <> aoOngoing) or (bestMove = 0) then Break;
    if (abWin in FBlast.Options) and (lastScore = AtomicMateScore - 1) then
    begin FStopReason := 'mate'; Break; end;
    if ClockFinished(resultAtDepth) then Break;
  end;
  FTotalNodes := totalNodes;
  if smp <> nil then Exit;
  ReportStop(totalNodes);
  // A stop can arrive before depth 1 starts: still produce a legal move when
  // one exists, without evaluating a terminal position.
  if (bestMove = 0) and (AtomicOutcomeWithHistory(FBoard, false, FKeys) = aoOngoing) then
  begin
    if FAdvanced then
      resultAtDepth := AtomicAdvancedSearch(FBoard, 1, 1, FKeys, nil, nil,
        FNet, ShouldStopSearch, Self, FRestrictRoot, FAllowedMoves, true, true, FMoveTable,
        FCaptureVictimWeight, -AtomicMateScore - 1, FUseLMR, nil, FUseQuietHistory, @FQuietHistory,
        FUseKillerMoves, @FKillerMoves, FUseBoootOrdering, continuationPtr, FUseBoootContinuationBonus, FUseContinuationCapturePenalty, FUseBoootContinuationUpdates, counterPtr, capturePtr, false, AtomicMateScore + 1, FUseBoootLMR, FUseBoootImproving)
    else
      resultAtDepth := AtomicNNSearchRestricted(FBoard, 1, 1, FKeys,
        FNet, ShouldStopSearch, Self, FRestrictRoot, FAllowedMoves);
    bestMove := resultAtDepth.Move;
  end;
  if bestMove = 0 then
  begin
    outcome := AtomicOutcomeWithLegalMoves(FBoard, false, FKeys, fallbackMoves, count);
    if outcome in [aoInsufficientMaterial, aoSeventyFiveMove, aoRepetition] then
      bestMove := FirstAllowedRootMove(fallbackMoves, count, FRestrictRoot, FAllowedMoves);
  end;
  if bestMove = 0 then SendLine('bestmove 0000')
  else SendLine('bestmove ' + StringMove(bestMove));
end;

procedure StopWorker(var worker: TSearchWorker);
begin
  if worker = nil then Exit;
  worker.Terminate;
  worker.WaitFor;
  FreeAndNil(worker);
end;

procedure SplitWords(const line: string; words: TStrings);
var i, start: integer;
begin
  words.Clear;
  i := 1;
  while i <= Length(line) do
  begin
    while (i <= Length(line)) and (line[i] <= ' ') do Inc(i);
    start := i;
    while (i <= Length(line)) and (line[i] > ' ') do Inc(i);
    if i > start then words.Add(Copy(line, start, i - start));
  end;
end;

// The move counters are optional, as in EPD.
function ValidFen(words: TStrings; offset, fields: integer): boolean;
var s, castling: string; i, rank, files, wk, bk, pieces, value, color, typ, extras: integer;
    c: char; counts: array[White..Black, Pawn..King] of integer;
begin
  Result := false;
  if (fields < 4) or (fields > 6) then Exit;
  FillChar(counts, SizeOf(counts), 0);
  s := words[offset];
  rank := 0; files := 0; wk := 0; bk := 0; pieces := 0;
  for i := 1 to Length(s) do
  begin
    c := s[i];
    if c = '/' then
    begin
      if (files <> 8) or (rank >= 7) then Exit;
      Inc(rank); files := 0;
    end
    else if c in ['1'..'8'] then Inc(files, Ord(c) - Ord('0'))
    else if c in ['P','N','B','R','Q','K','p','n','b','r','q','k'] then
    begin
      Inc(files); Inc(pieces);
      if c = 'K' then Inc(wk);
      if c = 'k' then Inc(bk);
      if (c in ['P', 'p']) and ((rank = 0) or (rank = 7)) then Exit;
      if c in ['A'..'Z'] then color := White else color := Black;
      case UpCase(c) of
        'P': typ := Pawn; 'N': typ := Knight; 'B': typ := Bishop;
        'R': typ := Rook; 'Q': typ := Queen; 'K': typ := King;
      else Exit;
      end;
      Inc(counts[color, typ]);
    end else Exit;
    if files > 8 then Exit;
  end;
  if (rank <> 7) or (files <> 8) or (wk > 1) or (bk > 1) or
     (wk + bk = 0) or (pieces > 32) then Exit;
  for color := White to Black do
  begin
    pieces := 0;
    for typ := Pawn to King do Inc(pieces, counts[color, typ]);
    if (pieces > 16) or (counts[color, Pawn] > 8) then Exit;
    extras := 0;
    if counts[color, Queen] > 1 then Inc(extras, counts[color, Queen] - 1);
    for typ := Knight to Rook do
      if counts[color, typ] > 2 then Inc(extras, counts[color, typ] - 2);
    if extras > 8 - counts[color, Pawn] then Exit;
  end;
  if (words[offset + 1] <> 'w') and (words[offset + 1] <> 'b') then Exit;
  castling := words[offset + 2];
  if castling <> '-' then
  begin
    if Length(castling) > 4 then Exit;
    for i := 1 to Length(castling) do
      if not (castling[i] in ['K','Q','k','q']) or
         (Pos(castling[i], Copy(castling, i + 1, Length(castling))) > 0) then Exit;
  end;
  s := words[offset + 3];
  if (s <> '-') and ((Length(s) <> 2) or not (s[1] in ['a'..'h']) or
     not (s[2] in ['3','6'])) then Exit;
  for i := offset + 4 to offset + fields - 1 do
    if not TryStrToInt(words[i], value) or (value < 0) then Exit;
  Result := true;
end;

function SetPosition(words: TStrings; var board: TBoard; var keys: TKeys): boolean;
const MaxPositionKeys = AtomicSearchMaxHistory - AtomicSearchMaxPly - 1;
var fen: string; i, n, startMoves, pawnSquare, originSquare, enemyPawn: integer;
    candidate: TBoard; candidateKeys: TKeys; undo: TAtomicUndo;
begin
  Result := false;
  if words.Count < 2 then Exit;
  if words[1] = 'startpos' then begin fen := StartFen; startMoves := 2; end
  else if words[1] = 'fen' then
  begin
    startMoves := words.IndexOf('moves');
    if startMoves < 0 then startMoves := words.Count;
    if not ValidFen(words, 2, startMoves - 2) then Exit;
    fen := words[2];
    for i := 3 to startMoves - 1 do fen := fen + ' ' + words[i];
    if startMoves = 6 then fen := fen + ' 0';
    if startMoves < 8 then fen := fen + ' 1';
  end else Exit;
  FillChar(candidate, SizeOf(candidate), 0);
  SetBoard(fen, candidate);
  AtomicRefresh(candidate);
  if candidate.EnPassSq <> NonSq then
  begin
    if candidate.SideToMove = White then enemyPawn := -Pawn else enemyPawn := Pawn;
    pawnSquare := candidate.EnPassSq - PawnPush[candidate.SideToMove];
    originSquare := candidate.EnPassSq + PawnPush[candidate.SideToMove];
    if (candidate.Pos[candidate.EnPassSq] <> Empty) or (pawnSquare < 0) or (pawnSquare > 63) or
       (originSquare < 0) or (originSquare > 63) then Exit;
    if (candidate.Pos[pawnSquare] <> enemyPawn) or (candidate.Pos[originSquare] <> Empty) then Exit;
    if ((candidate.SideToMove = White) and (candidate.EnPassSq div 8 <> 5)) or
       ((candidate.SideToMove = Black) and (candidate.EnPassSq div 8 <> 2)) then Exit;
  end;
  if ((candidate.CastleRights and WhiteShortCastleMask) <> 0) and
     ((candidate.Pos[4] <> King) or (candidate.Pos[7] <> Rook)) then Exit;
  if ((candidate.CastleRights and WhiteLongCastleMask) <> 0) and
     ((candidate.Pos[4] <> King) or (candidate.Pos[0] <> Rook)) then Exit;
  if ((candidate.CastleRights and BlackShortCastleMask) <> 0) and
     ((candidate.Pos[60] <> -King) or (candidate.Pos[63] <> -Rook)) then Exit;
  if ((candidate.CastleRights and BlackLongCastleMask) <> 0) and
     ((candidate.Pos[60] <> -King) or (candidate.Pos[56] <> -Rook)) then Exit;
  SetLength(candidateKeys, 0);
  if startMoves < words.Count then
  begin
    if words[startMoves] <> 'moves' then Exit;
    for i := startMoves + 1 to words.Count - 1 do
    begin
      n := Length(candidateKeys);
      // UCI can send the complete game, even after hundreds of moves. Keep a
      // bounded suffix while leaving enough room for the search stack.
      if n >= MaxPositionKeys then
      begin
        System.Move(candidateKeys[1], candidateKeys[0], (n - 1) * SizeOf(Int64));
        Dec(n);
        SetLength(candidateKeys, n);
      end;
      SetLength(candidateKeys, n + 1);
      candidateKeys[n] := AtomicRepetitionKey(candidate);
      if not AtomicTryUciMove(words[i], candidate, undo) then Exit;
      // A capture or pawn move is irreversible, so earlier positions cannot
      // recur. Retain the current reversible segment for repetition detection.
      if candidate.Rule50 = 0 then SetLength(candidateKeys, 0);
    end;
  end;
  board := candidate;
  keys := candidateKeys;
  Result := true;
end;

function NumberAfter(words: TStrings; const name: string; fallback: Int64): Int64;
var i: integer; value: Int64;
begin
  Result := fallback;
  for i := 1 to words.Count - 2 do
    if (words[i] = name) and TryStrToInt64(words[i + 1], value) then Exit(value);
end;

procedure FindRootMoves(words: TStrings; var board: TBoard; out restrictRoot: boolean; var allowed: TMoves);
var i, j, count, n: integer; candidates: TMoveList; token: string;
begin
  SetLength(allowed, 0);
  i := words.IndexOf('searchmoves');
  restrictRoot := i >= 0;
  if not restrictRoot then Exit;
  count := AtomicLegalMoves(board, candidates);
  Inc(i);
  while i < words.Count do
  begin
    token := words[i];
    if (token = 'depth') or (token = 'nodes') or (token = 'movetime') or
       (token = 'wtime') or (token = 'btime') or (token = 'winc') or
       (token = 'binc') or (token = 'movestogo') or (token = 'infinite') or
       (token = 'mate') or (token = 'ponder') then Break;
    for j := 0 to count - 1 do
      if StringMove(candidates[j].move) = token then
      begin
        n := Length(allowed);
        SetLength(allowed, n + 1);
        allowed[n] := candidates[j].move;
        Break;
      end;
    Inc(i);
  end;
end;

{$IFDEF BOOOT_EMBEDDED_NNUE}
{$I booot_embedded.inc}
{$ENDIF}

const InternalNetIsRandom = {$IFDEF BOOOT_EMBEDDED_NNUE} false {$ELSE} true {$ENDIF};

procedure LoadInternalNetwork(var net: TAtomicNetwork);
begin
  {$IFDEF BOOOT_EMBEDDED_NNUE}
  net := EmbeddedNet;
{$IFDEF ATOMIC_NNUE_I16}
  if not AtomicNNFitsI16(net) then raise Exception.Create('embedded network exceeds 16-bit bounds');
{$ENDIF}
  {$ELSE}
  AtomicNNRandom(NNDefaultSeed, net);
  {$ENDIF}
end;

// A nil script reads standard input. Otherwise run the listed commands with
// the same loop and defaults, let every search finish and add up its nodes.
procedure RunUci(script: TStrings; out scriptNodes: Int64);
const
{$IFDEF ATOMIC_GUARDED_PLAY}
  DefaultQuietPruning = lmOn;
  DefaultImproving = true;
  DefaultDeeperTT = dtAll;
{$ELSE}
  DefaultQuietPruning = lmOff;
  DefaultImproving = false;
  DefaultDeeperTT = dtOff;
{$ENDIF}
  QuietNames: array[TAtomicMovePruningMode] of string = ('off', 'audit', 'on');
  DeeperNames: array[TAtomicDeeperTT] of string = ('off', 'exact', 'bounds', 'all');
var line: string; words: TStringList; board: TBoard; keys: TKeys; worker: TSearchWorker;
    depth: integer; nodes, remaining, incTime, moveTime, timeBudget, depthValue: Int64; startTicks: QWord;
    restrictRoot, advanced, useLMR, useQuietHistory, useKillerMoves, useBoootOrdering, useContinuation, useBoootContinuationBonus, useContinuationCapturePenalty, useBoootContinuationUpdates: boolean; allowedMoves: TMoves;
    nullMode: TAtomicNMPMode;
    lateMode, futilityMode, deltaMode, iirMode, singularMode, correctionMode, probCutMode, quietMode: TAtomicMovePruningMode;
    useCounterMoves, diagnostics, persistentTT, workerPool, rootBalance, boootSMP, boootSharedTT, matePruning, reverseFutility, boootTime: boolean;
    timePlan: TBoootTimePlan;
    maxMovesToGo: array[White..Black] of Int64;
    session: TSessionTables;
    blastOptions: TAtomicBlastOptions; blastOption: TAtomicBlastOption;
    useCaptureHistory, useRootCaptureHistory, useAspiration, useAspirationFailHighReduction, useBoootLMR, useBoootImproving, useGroupedTT, useReversibleTT: boolean;
    deeperTT: TAtomicDeeperTT;
    boootTTMove: boolean;
    partialIteration: boolean;
    endgames: TAtomicEndgameMode;
    ending: TAtomicEnding;
    strong, neural: integer;
    positionValid, randomNet: boolean;
    net, newNet: PAtomicNetwork; filename, error: string; i, valueIndex, captureVictimWeight, paramValue, searchThreads, hashMB: integer;
    accumulator: TAtomicAccumulator; outcome: TAtomicOutcome;

  function NextLine: boolean;
  begin
    if script = nil then
    begin
      Result := not Eof(Input);
      if Result then ReadLn(line);
      Exit;
    end;
    Result := script.Count > 0;
    if not Result then Exit;
    line := script[0];
    script.Delete(0);
  end;

  procedure InvalidateTables;
  begin
    StopWorker(worker);
    ReleaseTables(session);
  end;

  procedure WarnRandomNet;
  begin
    if randomNet then
      SendLine('info string WARNING: no embedded network, evaluating with random weights; set EvalFile');
  end;

begin
  scriptNodes := 0;
  InitCriticalSection(OutputLock);
  FillChar(session, SizeOf(session), 0);
  persistentTT := true;
  workerPool := false;
  rootBalance := false;
  boootSMP := false;
  boootSharedTT := false;
  matePruning := false;
  reverseFutility := AtomicDefaultReverseFutility;
  nullMode := nmOn;
  lateMode := DefaultQuietPruning;
  futilityMode := DefaultQuietPruning;
  deltaMode := lmOff;
  iirMode := lmOn;
  singularMode := lmOff;
  correctionMode := lmOff;
  probCutMode := lmOff;
  words := TStringList.Create;
  worker := nil;
  advanced := true;
  useLMR := true;
  useQuietHistory := true;
  useKillerMoves := false;
  useBoootOrdering := false;
  useContinuation := false;
  useBoootContinuationBonus := false;
  useContinuationCapturePenalty := false;
  useBoootContinuationUpdates := false;
  useCounterMoves := false;
  diagnostics := false;
  useCaptureHistory := false;
  useRootCaptureHistory := false;
  boootTime := true;
  FillChar(maxMovesToGo, SizeOf(maxMovesToGo), 0);
  useAspiration := true;
  useAspirationFailHighReduction := false;
  useBoootLMR := true;
  useBoootImproving := DefaultImproving;
  useGroupedTT := true;
  useReversibleTT := true;
  deeperTT := DefaultDeeperTT;
  boootTTMove := true;
  partialIteration := true;
  endgames := egFull;
  InitAtomicBitbase;
  blastOptions := AtomicDefaultBlastOptions;
  searchThreads := 1;
  hashMB := AtomicDefaultHashMB;
  captureVictimWeight := AtomicCaptureVictimWeightDefault;
  New(net);
  LoadInternalNetwork(net^);
  randomNet := InternalNetIsRandom;
  positionValid := true;
  try
    FillChar(board, SizeOf(board), 0);
    SetBoard(StartFen, board);
    AtomicRefresh(board);
    while NextLine do
    begin
      SplitWords(line, words);
      if words.Count = 0 then Continue;
      if words[0] = 'quit' then Break
      else if words[0] = 'booot_datagen' then
      begin
        InvalidateTables;
        AtomicOpenBenchCommand(line);
      end
      else if words[0] = 'uci' then
      begin
        SendLine('id name Booot-Atomic experimental');
        SendLine('id author Alex Morozov and Booot-Atomic contributors');
        SendLine('option name UCI_Variant type combo default atomic var atomic');
        SendLine('option name Threads type spin default 1 min 1 max ' + IntToStr(AtomicMaxSearchThreads));
        SendLine('option name Hash type spin default 16 min 1 max ' + IntToStr(AtomicMaxHashMB));
        SendLine('option name LMR type check default true');
        SendLine('option name BoootLMR type check default true');
        SendLine('option name BoootImproving type check default ' + LowerCase(BoolToStr(DefaultImproving, true)));
        SendLine('option name BoootProbCut type combo default off var off var audit var on');
        SendLine('option name BoootCorrection type combo default off var off var audit var on');
        SendLine('option name BoootSingular type combo default off var off var audit var on');
        SendLine('option name BoootIIR type combo default on var off var audit var on');
        SendLine('option name DeltaPruning type combo default off var off var audit var on');
        SendLine('option name FutilityPruning type combo default ' + QuietNames[DefaultQuietPruning] + ' var off var audit var on');
        SendLine('option name LateMovePruning type combo default ' + QuietNames[DefaultQuietPruning] + ' var off var audit var on');
        SendLine('option name NullMovePruning type combo default on var off var audit var on');
        SendLine('option name ReverseFutility type check default ' + LowerCase(BoolToStr(AtomicDefaultReverseFutility, true)));
        SendLine('option name MateDistancePruning type check default false');
        SendLine('option name AtomicEndgames type combo default full var off var bitbase var full');
        SendLine('option name BlastWin type check default true');
        SendLine('option name BlastLMR type check default false');
        SendLine('option name BlastQ type check default false');
        SendLine('option name TreeRepetition type check default ' + LowerCase(BoolToStr(abTreeRep in AtomicDefaultBlastOptions, true)));
        SendLine('option name BoootSMP type check default false');
        SendLine('option name BoootSharedTT type check default false');
        SendLine('option name BoootRootBalance type check default false');
        SendLine('option name BoootWorkerPool type check default false');
        SendLine('option name PersistentTT type check default true');
        SendLine('option name Clear Hash type button');
        SendLine('option name BoootTTMove type check default true');
        SendLine('option name GroupedTT type check default true');
        SendLine('option name ReversibleTT type check default true');
        SendLine('option name DeeperTT type combo default ' + DeeperNames[DefaultDeeperTT] + ' var off var exact var bounds var all');
        SendLine('option name SearchDiagnostics type check default false');
        SendLine('option name QuietHistory type check default true');
        SendLine('option name KillerMoves type check default false');
        SendLine('option name CounterMoves type check default false');
        SendLine('option name CaptureHistory type check default false');
        SendLine('option name RootCaptureHistory type check default false');
        SendLine('option name BoootTime type check default true');
        SendLine('option name PartialIteration type check default true');
        SendLine('option name Aspiration type check default true');
        SendLine('option name AspirationFailHighReduction type check default false');
        SendLine('option name BoootOrdering type check default false');
        SendLine('option name ContinuationHistory type check default false');
        SendLine('option name ContinuationCapturePenalty type check default false');
        SendLine('option name BoootContinuationUpdates type check default false');
        SendLine('option name ContinuationBonus type combo default atomic var atomic var booot');
        SendLine('option name EvalFile type string default <internal>');
        {$IFDEF BOOOT_EMBEDDED_NNUE}
        SendLine('info string NNUE internal SHA256 ' + EmbeddedDigest);
        {$ENDIF}
        WarnRandomNet;
        SendLine('option name SearchMode type combo default atomic var atomic var reference');
        SendLine('option name CaptureVictimWeight type spin default 0 min -200 max 200');
        SendLine('uciok');
      end
      else if words[0] = 'isready' then SendLine('readyok')
      else if words[0] = 'stop' then StopWorker(worker)
      else if (words[0] = 'setoption') and (words.Count >= 4) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'clear') and
              (LowerCase(words[3]) = 'hash') then InvalidateTables
      else if (words[0] = 'setoption') and (words.Count = 5) and
              (words[1] = 'name') and ((LowerCase(words[2]) = 'persistenttt') or
              (LowerCase(words[2]) = 'boootsmp') or
              (LowerCase(words[2]) = 'boootsharedtt') or
              (LowerCase(words[2]) = 'boootrootbalance') or
              (LowerCase(words[2]) = 'boootworkerpool') or
              (LowerCase(words[2]) = 'matedistancepruning') or
              (LowerCase(words[2]) = 'reversefutility')) and
              (LowerCase(words[3]) = 'value') and
              ((LowerCase(words[4]) = 'true') or (LowerCase(words[4]) = 'false')) then
      begin
        InvalidateTables;
        if LowerCase(words[2]) = 'persistenttt' then persistentTT := LowerCase(words[4]) = 'true'
        else if LowerCase(words[2]) = 'boootsharedtt' then boootSharedTT := LowerCase(words[4]) = 'true'
        else if LowerCase(words[2]) = 'boootsmp' then boootSMP := LowerCase(words[4]) = 'true'
        else if LowerCase(words[2]) = 'boootrootbalance' then rootBalance := LowerCase(words[4]) = 'true'
        else if LowerCase(words[2]) = 'boootworkerpool' then workerPool := LowerCase(words[4]) = 'true'
        else if LowerCase(words[2]) = 'matedistancepruning' then matePruning := LowerCase(words[4]) = 'true'
        else reverseFutility := LowerCase(words[4]) = 'true';
      end
      else if (words[0] = 'setoption') and (words.Count = 5) and
              (words[1] = 'name') and ((LowerCase(words[2]) = 'nullmovepruning') or
              (LowerCase(words[2]) = 'boootprobcut') or
              (LowerCase(words[2]) = 'boootcorrection') or
              (LowerCase(words[2]) = 'boootsingular') or
              (LowerCase(words[2]) = 'boootiir') or (LowerCase(words[2]) = 'latemovepruning') or
              (LowerCase(words[2]) = 'deltapruning') or (LowerCase(words[2]) = 'futilitypruning')) and
              (LowerCase(words[3]) = 'value') and
              ((LowerCase(words[4]) = 'off') or (LowerCase(words[4]) = 'audit') or
               (LowerCase(words[4]) = 'on')) then
      begin
        InvalidateTables;
        if LowerCase(words[4]) = 'on' then quietMode := lmOn
        else if LowerCase(words[4]) = 'audit' then quietMode := lmAudit
        else quietMode := lmOff;
        if LowerCase(words[2]) = 'latemovepruning' then lateMode := quietMode
        else if LowerCase(words[2]) = 'boootprobcut' then probCutMode := quietMode
        else if LowerCase(words[2]) = 'boootcorrection' then correctionMode := quietMode
        else if LowerCase(words[2]) = 'boootsingular' then singularMode := quietMode
        else if LowerCase(words[2]) = 'boootiir' then iirMode := quietMode
        else if LowerCase(words[2]) = 'deltapruning' then deltaMode := quietMode
        else if LowerCase(words[2]) = 'futilitypruning' then futilityMode := quietMode
        else if LowerCase(words[4]) = 'on' then nullMode := nmOn
        else if LowerCase(words[4]) = 'audit' then nullMode := nmAudit
        else nullMode := nmOff;
      end
      else if (words[0] = 'setoption') and (words.Count = 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'booottime') and
              (LowerCase(words[3]) = 'value') and
              ((LowerCase(words[4]) = 'true') or (LowerCase(words[4]) = 'false')) then
        boootTime := LowerCase(words[4]) = 'true'
      else if (words[0] = 'setoption') and (words.Count = 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'partialiteration') and
              (LowerCase(words[3]) = 'value') and
              ((LowerCase(words[4]) = 'true') or (LowerCase(words[4]) = 'false')) then
        partialIteration := LowerCase(words[4]) = 'true'
      else if (words[0] = 'setoption') and (words.Count = 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'searchdiagnostics') and
              (LowerCase(words[3]) = 'value') then
        diagnostics := LowerCase(words[4]) = 'true'
      else if (words[0] = 'setoption') and (words.Count = 5) and
              (words[1] = 'name') and (LowerCase(words[3]) = 'value') and
              ((LowerCase(words[2]) = 'blastwin') or (LowerCase(words[2]) = 'blastlmr') or
               (LowerCase(words[2]) = 'blastq') or (LowerCase(words[2]) = 'treerepetition')) and
              ((LowerCase(words[4]) = 'true') or (LowerCase(words[4]) = 'false')) then
      begin
        InvalidateTables;
        if LowerCase(words[2]) = 'blastwin' then blastOption := abWin
        else if LowerCase(words[2]) = 'blastlmr' then blastOption := abLMR
        else if LowerCase(words[2]) = 'blastq' then blastOption := abQ
        else blastOption := abTreeRep;
        if LowerCase(words[4]) = 'true' then Include(blastOptions, blastOption)
        else Exclude(blastOptions, blastOption);
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'atomicendgames') and
              (LowerCase(words[3]) = 'value') then
      begin
        InvalidateTables;
        if LowerCase(words[4]) = 'off' then endgames := egOff
        else if LowerCase(words[4]) = 'bitbase' then endgames := egBitbase
        else if LowerCase(words[4]) = 'full' then endgames := egFull
        else SendLine('info string invalid AtomicEndgames mode');
        if endgames <> egOff then InitAtomicBitbase;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'deepertt') and
              (LowerCase(words[3]) = 'value') then
      begin
        if (LowerCase(words[4]) = 'off') or (LowerCase(words[4]) = 'exact') or
           (LowerCase(words[4]) = 'bounds') or (LowerCase(words[4]) = 'all') then
        begin
          InvalidateTables;
          if LowerCase(words[4]) = 'exact' then deeperTT := dtExact
          else if LowerCase(words[4]) = 'bounds' then deeperTT := dtBounds
          else if LowerCase(words[4]) = 'all' then deeperTT := dtAll
          else deeperTT := dtOff;
        end;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and ((LowerCase(words[2]) = 'groupedtt') or
              (LowerCase(words[2]) = 'reversiblett') or (LowerCase(words[2]) = 'boootttmove')) and
              (LowerCase(words[3]) = 'value') then
      begin
        if (LowerCase(words[4]) = 'true') or (LowerCase(words[4]) = 'false') then
        begin
          InvalidateTables;
          if LowerCase(words[2]) = 'boootttmove' then
            boootTTMove := LowerCase(words[4]) = 'true'
          else if LowerCase(words[2]) = 'reversiblett' then
            useReversibleTT := LowerCase(words[4]) = 'true'
          else useGroupedTT := LowerCase(words[4]) = 'true';
        end;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'boootimproving') and
              (LowerCase(words[3]) = 'value') then
      begin
        if (LowerCase(words[4]) = 'true') or (LowerCase(words[4]) = 'false') then
        begin
          InvalidateTables;
          useBoootImproving := LowerCase(words[4]) = 'true';
        end;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'boootlmr') and
              (LowerCase(words[3]) = 'value') then
      begin
        if (LowerCase(words[4]) = 'true') or (LowerCase(words[4]) = 'false') then
        begin
          InvalidateTables;
          useBoootLMR := LowerCase(words[4]) = 'true';
        end;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'aspirationfailhighreduction') and
              (LowerCase(words[3]) = 'value') then
      begin
        if (LowerCase(words[4]) = 'true') or (LowerCase(words[4]) = 'false') then
        begin
          InvalidateTables;
          useAspirationFailHighReduction := LowerCase(words[4]) = 'true';
        end;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'aspiration') and
              (LowerCase(words[3]) = 'value') then
      begin
        if (LowerCase(words[4]) = 'true') or (LowerCase(words[4]) = 'false') then
        begin
          InvalidateTables;
          useAspiration := LowerCase(words[4]) = 'true';
        end;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'rootcapturehistory') and
              (LowerCase(words[3]) = 'value') then
      begin
        if (LowerCase(words[4]) = 'true') or (LowerCase(words[4]) = 'false') then
        begin
          InvalidateTables;
          useRootCaptureHistory := LowerCase(words[4]) = 'true';
        end;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'capturehistory') and
              (LowerCase(words[3]) = 'value') then
      begin
        if (LowerCase(words[4]) = 'true') or (LowerCase(words[4]) = 'false') then
        begin
          InvalidateTables;
          useCaptureHistory := LowerCase(words[4]) = 'true';
        end;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'countermoves') and
              (LowerCase(words[3]) = 'value') then
      begin
        if (LowerCase(words[4]) = 'true') or (LowerCase(words[4]) = 'false') then
        begin
          InvalidateTables;
          useCounterMoves := LowerCase(words[4]) = 'true';
        end;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'continuationbonus') and
              (LowerCase(words[3]) = 'value') then
      begin
        if (LowerCase(words[4]) = 'atomic') or (LowerCase(words[4]) = 'booot') then
        begin
          InvalidateTables;
          useBoootContinuationBonus := LowerCase(words[4]) = 'booot';
        end;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'boootcontinuationupdates') and
              (LowerCase(words[3]) = 'value') then
      begin
        if (LowerCase(words[4]) = 'true') or (LowerCase(words[4]) = 'false') then
        begin
          InvalidateTables;
          useBoootContinuationUpdates := LowerCase(words[4]) = 'true';
        end;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'continuationcapturepenalty') and
              (LowerCase(words[3]) = 'value') then
      begin
        if (LowerCase(words[4]) = 'true') or (LowerCase(words[4]) = 'false') then
        begin
          InvalidateTables;
          useContinuationCapturePenalty := LowerCase(words[4]) = 'true';
        end;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'continuationhistory') and
              (LowerCase(words[3]) = 'value') then
      begin
        if (LowerCase(words[4]) = 'true') or (LowerCase(words[4]) = 'false') then
        begin
          InvalidateTables;
          useContinuation := LowerCase(words[4]) = 'true';
        end;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'boootordering') and
              (LowerCase(words[3]) = 'value') then
      begin
        if (LowerCase(words[4]) = 'true') or (LowerCase(words[4]) = 'false') then
        begin
          InvalidateTables;
          useBoootOrdering := LowerCase(words[4]) = 'true';
        end;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'killermoves') and
              (LowerCase(words[3]) = 'value') then
      begin
        if (LowerCase(words[4]) = 'true') or (LowerCase(words[4]) = 'false') then
        begin
          InvalidateTables;
          useKillerMoves := LowerCase(words[4]) = 'true';
        end;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'quiethistory') and
              (LowerCase(words[3]) = 'value') then
      begin
        if (LowerCase(words[4]) = 'true') or (LowerCase(words[4]) = 'false') then
        begin
          InvalidateTables;
          useQuietHistory := LowerCase(words[4]) = 'true';
        end;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'lmr') and
              (LowerCase(words[3]) = 'value') then
      begin
        if (LowerCase(words[4]) = 'true') or (LowerCase(words[4]) = 'false') then
        begin
          InvalidateTables;
          useLMR := LowerCase(words[4]) = 'true';
        end;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'hash') and
              (LowerCase(words[3]) = 'value') then
      begin
        if TryStrToInt(words[4], paramValue) and (paramValue >= 1) and
           (paramValue <= AtomicMaxHashMB) then
        begin
          InvalidateTables;
          hashMB := paramValue;
        end;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'threads') and
              (LowerCase(words[3]) = 'value') then
      begin
        if TryStrToInt(words[4], paramValue) and (paramValue >= 1) and
           (paramValue <= AtomicMaxSearchThreads) then
        begin
          InvalidateTables;
          searchThreads := paramValue;
        end;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'capturevictimweight') and
              (LowerCase(words[3]) = 'value') then
      begin
        if TryStrToInt(words[4], paramValue) and (paramValue >= AtomicCaptureVictimWeightMin) and
           (paramValue <= AtomicCaptureVictimWeightMax) then
        begin
          InvalidateTables;
          captureVictimWeight := paramValue;
        end;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'searchmode') and
              (LowerCase(words[3]) = 'value') then
      begin
        if (LowerCase(words[4]) = 'atomic') or (LowerCase(words[4]) = 'reference') then
        begin
          InvalidateTables;
          advanced := LowerCase(words[4]) = 'atomic';
        end;
      end
      else if (words[0] = 'setoption') and (words.Count >= 5) and
              (words[1] = 'name') and (LowerCase(words[2]) = 'evalfile') then
      begin
        valueIndex := words.IndexOf('value');
        if (valueIndex >= 0) and (valueIndex + 1 < words.Count) then
        begin
          filename := words[valueIndex + 1];
          for i := valueIndex + 2 to words.Count - 1 do filename := filename + ' ' + words[i];
          InvalidateTables;
          New(newNet);
          if (filename = '<internal>') or (filename = 'internal') then
          begin
            LoadInternalNetwork(newNet^);
            Dispose(net);
            net := newNet;
            randomNet := InternalNetIsRandom;
            {$IFDEF BOOOT_EMBEDDED_NNUE}
            SendLine('info string NNUE internal SHA256 ' + EmbeddedDigest);
            {$ELSE}
            SendLine('info string NNUE internal seed ' + IntToStr(NNDefaultSeed));
            {$ENDIF}
          end
          else if AtomicNNLoad(filename, newNet^, error) then
          begin
            Dispose(net);
            net := newNet;
            randomNet := false;
            SendLine('info string NNUE loaded ' + filename);
          end
          else
          begin
            Dispose(newNet);
            SendLine('info string NNUE load failed: ' + error);
          end;
        end;
      end
      else if words[0] = 'ucinewgame' then
      begin
        InvalidateTables;
        FillChar(maxMovesToGo, SizeOf(maxMovesToGo), 0);
        SetBoard(StartFen, board);
        AtomicRefresh(board);
        SetLength(keys, 0);
        positionValid := true;
      end
      else if words[0] = 'position' then
      begin
        StopWorker(worker);
        positionValid := SetPosition(words, board, keys);
        if not positionValid then
        begin
          // Never let a rejected position silently repeat the previous one.
          if script <> nil then raise Exception.Create('invalid bench position: ' + line);
          SendLine('info string invalid position or illegal move');
        end;
      end
      else if (words[0] = 'go') and not positionValid then
      begin
        // The board still holds the previous position, so do not play from it.
        SendLine('info string no valid position');
        SendLine('bestmove 0000');
      end
      else if words[0] = 'perft' then
      begin
        StopWorker(worker);
        depth := -1;
        if (words.Count > 1) and not TryStrToInt(words[1], depth) then depth := -1;
        if (depth >= 0) and (depth <= 8) then
          SendLine('Perft ' + IntToStr(depth) + ' - ' + IntToStr(AtomicPerft(board, depth)) + ' nodes');
      end
      else if words[0] = 'eval' then
      begin
        StopWorker(worker);
        outcome := AtomicOutcomeWithHistory(board, true, keys);
        if outcome <> aoOngoing then SendLine('info string NNUE skipped terminal position')
        else
        begin
          AtomicNNRefresh(net^, board, accumulator);
          neural := AtomicNNEvaluate(net^, board, accumulator);
          SendLine('info string NNUE score cp ' + IntToStr(neural));
          if advanced and (endgames <> egOff) then
          begin
            ending := AtomicSpecialCases(board, endgames, strong);
            SendLine('info string AtomicEndgames ' + AtomicEndingName[ending] +
              ' score cp ' + IntToStr(AtomicEvaluateEnding(board, ending, strong, neural)));
          end;
        end;
      end
      else if words[0] = 'go' then
      begin
        StopWorker(worker);
        WarnRandomNet;
        depthValue := NumberAfter(words, 'depth', AtomicSearchMaxPly);
        if depthValue < 1 then depthValue := 1;
        if depthValue > AtomicSearchMaxPly then depthValue := AtomicSearchMaxPly;
        depth := depthValue;
        nodes := NumberAfter(words, 'nodes', 0);
        if nodes < 0 then nodes := 0;
        moveTime := NumberAfter(words, 'movetime', -1);
        if board.SideToMove = White then
        begin remaining := NumberAfter(words, 'wtime', -1); incTime := NumberAfter(words, 'winc', 0); end
        else begin remaining := NumberAfter(words, 'btime', -1); incTime := NumberAfter(words, 'binc', 0); end;
        timeBudget := 0;
        FillChar(timePlan, SizeOf(timePlan), 0);
        // A practically unlimited clock should not overflow the monotonic timer.
        if moveTime > 2147483647 then moveTime := 2147483647;
        if remaining > 2147483647 then remaining := 2147483647;
        if incTime > 2147483647 then incTime := 2147483647;
        if words.IndexOf('infinite') >= 0 then begin moveTime := -1; remaining := -1; end;
        if moveTime >= 0 then
        begin
          if moveTime < 1 then moveTime := 1;
          timeBudget := moveTime;
        end
        else if (remaining >= 0) and boootTime then
        begin
          timePlan := BoootTimePlan(remaining, incTime, NumberAfter(words, 'movestogo', 0),
            maxMovesToGo[board.SideToMove]);
          timeBudget := timePlan.NormalMS;
        end
        else if remaining >= 0 then
        begin
          if incTime < 0 then incTime := 0;
          timeBudget := remaining div 30 + incTime div 2;
          if timeBudget < 1 then timeBudget := 1;
          if timeBudget > remaining then timeBudget := remaining;
          if timeBudget < 1 then timeBudget := 1;
        end;
        startTicks := SearchTicks;
        FindRootMoves(words, board, restrictRoot, allowedMoves);
        worker := TSearchWorker.Create(board, keys, depth, nodes, startTicks, QWord(timeBudget), restrictRoot, allowedMoves, net,
          advanced, useLMR, useQuietHistory, useKillerMoves, useBoootOrdering, useContinuation, useBoootContinuationBonus, useContinuationCapturePenalty, useBoootContinuationUpdates,
          captureVictimWeight, searchThreads, hashMB, useCounterMoves, useCaptureHistory, useRootCaptureHistory, useAspiration, useAspirationFailHighReduction, useBoootLMR, useBoootImproving, useGroupedTT, useReversibleTT, deeperTT);
        if advanced and persistentTT then worker.FSession := @session;
        worker.FTimePlan := timePlan;
        worker.FBoootTTMove := boootTTMove and advanced;
        worker.FPartialIteration := partialIteration and advanced;
        if advanced then worker.FEndgames := endgames;
        worker.FDiagnostics := diagnostics;
        worker.FWorkerPool := workerPool;
        worker.FRootBalance := rootBalance;
        worker.FBoootSMP := boootSMP and advanced and (searchThreads > 1);
        worker.FUseSharedTT := boootSharedTT and worker.FBoootSMP;
        if advanced then worker.FBlast.Options := blastOptions;
        worker.FBlast.Measure := diagnostics and advanced;
        worker.FMatePruning.Enabled := matePruning and advanced;
        worker.FMatePruning.Measure := diagnostics and advanced;
        if advanced then
        begin
          worker.FNMP.Mode := nullMode;
          worker.FLMP.Mode := lateMode;
          worker.FFP.Mode := futilityMode;
          worker.FDelta.Mode := deltaMode;
          worker.FIIR.Mode := iirMode;
          worker.FSingular.Mode := singularMode;
          worker.FCorrectionMode := correctionMode;
          worker.FProbCut.Mode := probCutMode;
        end;
        worker.FRFP.Enabled := reverseFutility and advanced;
        worker.FRFP.Measure := diagnostics and advanced;
        worker.Start;
        // FPC may skip Execute when a suspended thread is terminated before
        // it starts, which would otherwise lose the required bestmove reply.
        worker.FStarted.WaitFor(INFINITE);
        if script <> nil then
        begin
          worker.WaitFor;
          Inc(scriptNodes, worker.FTotalNodes);
        end;
      end;
    end;
  finally
    InvalidateTables;
    Dispose(net);
    words.Free;
    DoneCriticalSection(OutputLock);
  end;
end;

procedure AtomicUciMain;
var ignored: Int64;
begin
  RunUci(nil, ignored);
end;

function AtomicUciBench: Int64;
var script: TStringList; i: integer;
begin
  script := TStringList.Create;
  OutputMuted := true;
  try
    for i := Low(BenchFens) to High(BenchFens) do
    begin
      script.Add('ucinewgame');
      script.Add('position fen ' + BenchFens[i]);
      script.Add('go depth ' + IntToStr(BenchDepth));
    end;
    RunUci(script, Result);
  finally
    OutputMuted := false;
    script.Free;
  end;
end;

end.
