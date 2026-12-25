unit uAtomicSearchAdvanced;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

// Atomic search using legal Atomic moves, PVS and a conservative quiescence.
// The simpler uAtomicSearch remains available as a differential reference.
interface

uses uBoard, uAtomicOutcome, uAtomicNNUE, uAtomicSearch, uAtomicContinuation, uAtomicCaptureHistory, uAtomicCorrection, uAtomicRootBalance, uAtomicSMP, uAtomicEndgame;

const
  AtomicMoveTableSize = 16384;
  AtomicCaptureVictimWeightDefault = 0;
  AtomicCaptureVictimWeightMin = -200;
  AtomicCaptureVictimWeightMax = 200;
  AtomicQuietHistoryLimit = 8192;
  AtomicRFPMaxDepth = 2;
{$IFDEF ATOMIC_P01_RFP}
  AtomicLightRFPMaxDepth = 5;
  AtomicLightRFPMargin = 75;
  AtomicLightRFPImproving = 25;
{$ENDIF}
  AtomicDeltaMargin = 80;
  AtomicSingularDepth = 6;
  AtomicProbCutDepth = 5;
  AtomicProbCutReduction = 4;
  AtomicProbCutMargin = 85;

type
  TAtomicRootResearch = procedure of object;
  TAtomicBlastOption = (abWin, abLMR, abQ);
  TAtomicBlastOptions = set of TAtomicBlastOption;
  TAtomicBlastConfig = record
    Options: TAtomicBlastOptions;
    Measure: boolean;
    Wins, LMRCandidates, LMRThreats, QNodes, QDefences: Int64;
  end;
  PAtomicBlastConfig = ^TAtomicBlastConfig;
  TAtomicMatePruning = record
    Enabled, Measure: boolean;
    LowerCuts, UpperCuts: Int64; // prospective when disabled
  end;
  PAtomicMatePruning = ^TAtomicMatePruning;
  TAtomicRFPStats = record
    Candidates, Verified, Misses, LostMates: Int64;
    WorstEval, WorstBeta, WorstScore, WorstMove: integer;
    WorstPath: TAtomicPVLine;
  end;
  TAtomicRFP = record
    Enabled, Measure: boolean;
    ByDepth: array[1..AtomicRFPMaxDepth] of TAtomicRFPStats;
  end;
  PAtomicRFP = ^TAtomicRFP;
  TAtomicNMPMode = (nmOff, nmAudit, nmOn);
  TAtomicNMP = record
    Mode: TAtomicNMPMode;
    Attempts, ProbeNodes, Rechecks, Cutoffs, Verified, Misses, LostMates: Int64;
    Sample: record
      Depth, Beta, NullScore, Score, Best: integer;
      Path: TAtomicPVLine;
    end;
  end;
  PAtomicNMP = ^TAtomicNMP;
  TAtomicMovePruningMode = (lmOff, lmAudit, lmOn);
  TAtomicProbCut = record
    Mode: TAtomicMovePruningMode;
    Attempts, ProbeNodes, Rechecks, Cutoffs, Verified, Misses, LostMates, TTVetoes: Int64;
    Sample: record
      Depth, Beta, ProbeScore, Score, Capture: integer;
      Path: TAtomicPVLine;
    end;
  end;
  PAtomicProbCut = ^TAtomicProbCut;
  TAtomicMovePruning = record
    Mode: TAtomicMovePruningMode;
    Candidates, Verified, Misses, Mates: Int64;
    Sample: record
      Depth, Ordinal, Limit, Eval, Beta, Score: integer;
      Path: TAtomicPVLine;
    end;
  end;
  PAtomicMovePruning = ^TAtomicMovePruning;
  TAtomicIIR = record
    Mode: TAtomicMovePruningMode;
    PVNodes, CutNodes, ProtectedNodes, Reduced: Int64;
  end;
  PAtomicIIR = ^TAtomicIIR;
  TAtomicSingular = record
    Mode: TAtomicMovePruningMode;
    Attempts, ProbeNodes, Confirmed, Forced, Extended: Int64;
  end;
  PAtomicSingular = ^TAtomicSingular;
  TAtomicQuietPruningMode = TAtomicMovePruningMode;
  TAtomicQuietPruning = TAtomicMovePruning;
  PAtomicQuietPruning = PAtomicMovePruning;
  TAtomicLMPMode = TAtomicMovePruningMode;
  TAtomicLMP = TAtomicMovePruning;
  PAtomicLMP = PAtomicMovePruning;
  // Keep the 64-bit keys and 32-bit values naturally aligned. Only the
  // low 7 bits of Rule50 are needed. FPC uses 32 bytes per entry.
  TAtomicMoveEntry = {$IFDEF FPC}bitpacked{$ENDIF} record
    Key: Int64;
    HistoryHash: QWord;
    Move, Score: integer;
    // Looking up a move must not make an older score current.
    Age, ScoreAge: byte;
    // Search depth is at most 64. Rule50 >= 100 is terminal before probing.
    Depth: byte;
    Rule50: 0..127;
    DetachedMove: boolean;
    Bound: 0..3; // 0 empty, 1 exact, 2 lower, 3 upper
    NullMove, LateMove, Futility, Delta, IIR, SingularLeft: boolean;
    Quiescence, LMR, QuietHistory, KillerMoves, BoootOrdering, ContinuationHistory, BoootContinuationBonus, ContinuationCapturePenalty, BoootContinuationUpdates, CounterMoves, CaptureHistory, RootCaptureHistory, BoootLMR, BoootImproving, MatePruning, ReverseFutility: boolean;
    BlastOptions: TAtomicBlastOptions;
  end;
  PAtomicMoveEntry = ^TAtomicMoveEntry;
  // Created for one SMP go. No move is imported from this table.
  TAtomicSharedTT = class
  private
    FNet: PAtomicNetwork;
    FSlots: array of TAtomicMoveEntry;
    FLocks: array[0..255] of LongInt;
    function Fetch(key: Int64; reader: integer; out entry: TAtomicMoveEntry): boolean;
  public
    constructor Create(bytes: QWord; net: PAtomicNetwork);
    function CapacityBytes: QWord;
    function Publish(const entry: TAtomicMoveEntry; writer: integer): boolean;
  end;
  TAtomicDeeperTT = (dtOff, dtExact, dtBounds, dtAll);
  TAtomicMoveTable = record
    Entries: array of TAtomicMoveEntry;
    Network: PAtomicNetwork; // One immutable evaluator per private table.
    Mask: SizeUInt;
    Grouped, Reversible, BoootTTMove, Corrected, ProbCut: boolean;
    Deeper: TAtomicDeeperTT;
    Age: byte; // zero for transient tables
    ReusedEntries, ReusedScores: Int64;
  end;
  PAtomicMoveTable = ^TAtomicMoveTable;
  TAtomicLMRStats = record
    Reduced, Researched, ChecksExcluded, TotalReduction, MaxReduction, NonImprovingReduced: Int64;
  end;
  PAtomicLMRStats = ^TAtomicLMRStats;
  TAtomicQuietHistory = array[-King..King, 0..63] of SmallInt;
  PAtomicQuietHistory = ^TAtomicQuietHistory;
  TAtomicKillerMoves = array[0..AtomicSearchMaxPly, 0..1] of integer;
  PAtomicKillerMoves = ^TAtomicKillerMoves;
  TAtomicCounterMoves = array[-King..King, 0..63] of integer;
  PAtomicCounterMoves = ^TAtomicCounterMoves;

{$IFDEF ATOMIC_AUDIT_COUNTERS}
// Audit only and for one thread. The UCI loop prints them after each go.
procedure AtomicAuditDump;
{$ENDIF}
function AtomicBoootLMPLimit(depth: integer; improving: boolean): integer;
function AtomicBoootFutilityMargin(depth, ordinal: integer; improving: boolean): integer;
function AtomicTTEntriesForBudget(bytes: QWord): SizeUInt;
function AtomicTTCreateBytes(bytes: QWord; grouped: boolean = false; reversible: boolean = false;
  deeper: TAtomicDeeperTT = dtOff; boootTTMove: boolean = false): PAtomicMoveTable;
procedure AtomicTTClear(table: PAtomicMoveTable);
procedure AtomicTTNewSearch(table: PAtomicMoveTable);
procedure AtomicTTFree(var table: PAtomicMoveTable);
function AtomicTTFindIndex(table: PAtomicMoveTable; key: Int64): SizeInt;
function AtomicTTSelectIndex(table: PAtomicMoveTable; key: Int64): SizeUInt;
function AtomicCounterMove(const counters: TAtomicCounterMoves;
  const context: TAtomicMoveContext): integer;
procedure AtomicRememberCounterMove(var counters: TAtomicCounterMoves;
  const context: TAtomicMoveContext; move: integer);
function AtomicBoootLMRReduction(depth, moveNumber: integer; improving: boolean = true): integer;

// Reorder an existing list of legal Atomic moves; never generate or discard moves.
procedure AtomicPhasedOrderMoves(var board: TBoard; var moves: TMoveList; count: integer;
  hashMove, captureVictimWeight, ply: integer; history: PAtomicQuietHistory;
  killers: PAtomicKillerMoves; inCheck: boolean;
  continuation: PAtomicContinuationHistory = nil; contexts: PAtomicMoveContexts = nil;
  counterMove: integer = 0; captureHistory: PAtomicCaptureHistory = nil);

function AtomicAdvancedSearch(var board: TBoard; depth: integer; nodeLimit: Int64;
  const previousKeys: array of Int64; evaluator: TAtomicEvaluator; context: Pointer;
  const net: PAtomicNetwork; stop: TAtomicSearchStop; stopContext: Pointer;
  restrictRoot: boolean; const allowedMoves: array of integer;
  useQuiescence, usePVS: boolean; moveTable: PAtomicMoveTable;
  captureVictimWeight: integer = AtomicCaptureVictimWeightDefault;
  rootAlpha: integer = -AtomicMateScore - 1; useLMR: boolean = false;
  lmrStats: PAtomicLMRStats = nil; useQuietHistory: boolean = false;
  quietHistory: PAtomicQuietHistory = nil; useKillerMoves: boolean = false;
  killerMoves: PAtomicKillerMoves = nil; useBoootOrdering: boolean = false;
  continuation: PAtomicContinuationHistory = nil;
  useBoootContinuationBonus: boolean = false;
  useContinuationCapturePenalty: boolean = false;
  useBoootContinuationUpdates: boolean = false;
  counterMoves: PAtomicCounterMoves = nil;
  captureHistory: PAtomicCaptureHistory = nil;
  useRootCaptureHistory: boolean = false;
  rootBeta: integer = AtomicMateScore + 1;
  useBoootLMR: boolean = false; useBoootImproving: boolean = false;
  pv: PAtomicPVTable = nil; blast: PAtomicBlastConfig = nil;
  matePruning: PAtomicMatePruning = nil; rfp: PAtomicRFP = nil;
  nmp: PAtomicNMP = nil; lmp: PAtomicLMP = nil; fp: PAtomicMovePruning = nil;
  delta: PAtomicMovePruning = nil; onRootResearch: TAtomicRootResearch = nil;
  iir: PAtomicIIR = nil; singular: PAtomicSingular = nil;
  correction: PAtomicCorrection = nil; probCut: PAtomicProbCut = nil;
  rootCosts: PAtomicRootCosts = nil; smp: PSMPContext = nil;
  shared: TAtomicSharedTT = nil; endgames: TAtomicEndgameMode = egOff): TAtomicSearchResult;

implementation

uses SysUtils, uAtomicBoard, uAtomicSee, uBitBoards, uAtomicBlast;

{$IFDEF ATOMIC_AUDIT_COUNTERS}
var AuditCounter: array[0..63] of Int64;

procedure AtomicAuditDump;
var i: integer;
begin
  for i := 0 to High(AuditCounter) do
    if AuditCounter[i] <> 0 then
      Writeln('info string audit ', i, ' ', AuditCounter[i]);
  Flush(Output);
  FillChar(AuditCounter, SizeOf(AuditCounter), 0);
end;

{$ENDIF}
var BoootLMRTable: array[boolean, 1..64, 1..64] of byte;

function AtomicBoootLMRReduction(depth, moveNumber: integer; improving: boolean): integer;
begin
  if depth < 1 then depth := 1;
  if depth > 64 then depth := 64;
  if moveNumber < 1 then moveNumber := 1;
  if moveNumber > 64 then moveNumber := 64;
  Result := BoootLMRTable[improving, depth, moveNumber];
end;

function AtomicTTEntriesForBudget(bytes: QWord): SizeUInt;
var limit: QWord;
begin
  limit := bytes div SizeOf(TAtomicMoveEntry);
  Result := 0;
  if limit = 0 then Exit;
  Result := 1;
  while (QWord(Result) <= limit div 2) and (Result <= High(SizeUInt) div 2) do
    Result := Result * 2;
end;

constructor TAtomicSharedTT.Create(bytes: QWord; net: PAtomicNetwork);
begin
  inherited Create;
  FNet := net;
  SetLength(FSlots, AtomicTTEntriesForBudget(bytes));
end;

function TAtomicSharedTT.CapacityBytes: QWord;
begin
  Result := QWord(Length(FSlots)) * SizeOf(TAtomicMoveEntry);
end;

// Try once. An overlapping access is a cache miss. The lock protects the
// complete snapshot, including the 64-bit history and the packed flags.
function TAtomicSharedTT.Publish(const entry: TAtomicMoveEntry; writer: integer): boolean;
var slot, stripe: SizeUInt;
begin
  Result := false;
  if (Length(FSlots) = 0) or (entry.Bound = 0) or not (entry.Depth in [1, 2]) or
     (entry.Rule50 >= 90) or (Abs(entry.Score) >= AtomicMateScore - AtomicSearchMaxPly) then Exit;
  slot := SizeUInt(entry.Key) and SizeUInt(High(FSlots));
  stripe := slot and High(FLocks);
  if InterlockedCompareExchange(FLocks[stripe], 1, 0) <> 0 then Exit;
  try
    FSlots[slot] := entry;
    // Reuse the unused move field for the author, keeping 32 bytes per slot.
    FSlots[slot].Move := writer;
  finally
    InterlockedExchange(FLocks[stripe], 0);
  end;
  Result := true;
end;

function TAtomicSharedTT.Fetch(key: Int64; reader: integer; out entry: TAtomicMoveEntry): boolean;
var slot, stripe: SizeUInt;
begin
  Result := false;
  if Length(FSlots) = 0 then Exit;
  slot := SizeUInt(key) and SizeUInt(High(FSlots));
  stripe := slot and High(FLocks);
  if InterlockedCompareExchange(FLocks[stripe], 1, 0) <> 0 then Exit;
  try
    entry := FSlots[slot];
  finally
    InterlockedExchange(FLocks[stripe], 0);
  end;
  Result := (entry.Key = key) and (entry.Move <> reader) and (entry.Bound <> 0);
end;

function AtomicTTCreateBytes(bytes: QWord; grouped, reversible: boolean;
  deeper: TAtomicDeeperTT; boootTTMove: boolean): PAtomicMoveTable;
var count: SizeUInt;
begin
  Result := nil;
  count := AtomicTTEntriesForBudget(bytes);
  if count = 0 then Exit;
  New(Result);
  try
    SetLength(Result^.Entries, count);
    Result^.Mask := count - 1;
    Result^.Network := nil;
    Result^.Corrected := false;
    Result^.ProbCut := false;
    Result^.Age := 0;
    Result^.ReusedEntries := 0;
    Result^.ReusedScores := 0;
    Result^.Reversible := reversible;
    Result^.Deeper := deeper;
    Result^.BoootTTMove := boootTTMove;
    Result^.Grouped := grouped and (count >= 4);
  except
    Dispose(Result);
    Result := nil;
    raise;
  end;
end;

function AtomicTTFindIndex(table: PAtomicMoveTable; key: Int64): SizeInt;
var base, index: SizeUInt; i, width: integer;
begin
  Result := -1;
  if table = nil then Exit;
  if table^.Grouped then
  begin
    base := SizeUInt(QWord(key) and (table^.Mask shr 2)) shl 2;
    width := 4;
  end
  else begin base := SizeUInt(QWord(key) and table^.Mask); width := 1; end;
  for i := 0 to width - 1 do
  begin
    index := base + SizeUInt(i);
    if (table^.Entries[index].Key = key) and
       ((table^.Entries[index].Bound <> 0) or (table^.Entries[index].Move <> 0)) then
    begin
      if table^.Entries[index].Age <> table^.Age then
      begin
        Inc(table^.ReusedEntries);
        table^.Entries[index].Age := table^.Age;
      end;
      Exit(SizeInt(index));
    end;
  end;
end;

function AtomicTTSelectIndex(table: PAtomicMoveTable; key: Int64): SizeUInt;
var base, index, victim: SizeUInt; found: SizeInt; i, width, rank, victimRank: integer;
begin
  if table = nil then raise Exception.Create('cannot select slot from a nil table');
  if not table^.Grouped then Exit(SizeUInt(QWord(key) and table^.Mask));
  found := AtomicTTFindIndex(table, key);
  if found >= 0 then Exit(SizeUInt(found));
  base := SizeUInt(QWord(key) and (table^.Mask shr 2)) shl 2;
  width := 4;
  victim := base;
  victimRank := High(integer);
  for i := 0 to width - 1 do
  begin
    index := base + SizeUInt(i);
    if (table^.Entries[index].Bound = 0) and (table^.Entries[index].Move = 0) then Exit(index);
    if table^.Entries[index].Bound = 0 then rank := Low(integer)
    else rank := table^.Entries[index].Depth;
{$IFDEF ATOMIC_P09_AGE}
    // Discount entries not touched by recent searches. Age is refreshed by
    // AtomicTTFindIndex, so useful old entries stay current.
    if table^.Entries[index].Bound <> 0 then
      Dec(rank, 8 * integer(byte(table^.Age - table^.Entries[index].Age)));
{$ENDIF}
    if rank < victimRank then begin victim := index; victimRank := rank; end;
  end;
  Result := victim;
end;

procedure AtomicTTClear(table: PAtomicMoveTable);
begin
  if table = nil then Exit;
  table^.Age := 0;
  table^.ReusedEntries := 0;
  table^.ReusedScores := 0;
  if Length(table^.Entries) > 0 then
    FillChar(table^.Entries[0], Length(table^.Entries) * SizeOf(TAtomicMoveEntry), 0);
end;

procedure AtomicTTNewSearch(table: PAtomicMoveTable);
begin
  if table = nil then Exit;
  // Never confuse a score from 255 searches ago with a current one.
  if table^.Age = High(byte) then AtomicTTClear(table);
  Inc(table^.Age);
  table^.ReusedEntries := 0;
  table^.ReusedScores := 0;
end;

procedure AtomicTTFree(var table: PAtomicMoveTable);
begin
  if table <> nil then Dispose(table);
  table := nil;
end;

function AtomicCounterMove(const counters: TAtomicCounterMoves;
  const context: TAtomicMoveContext): integer;
begin
  Result := 0;
  if not context.Valid or (context.CounterPiece = Empty) or
     (context.CounterPiece < -King) or (context.CounterPiece > King) or
     (context.Dest < 0) or (context.Dest > 63) then Exit;
  Result := counters[context.CounterPiece, context.Dest];
end;

procedure AtomicRememberCounterMove(var counters: TAtomicCounterMoves;
  const context: TAtomicMoveContext; move: integer);
begin
  if not context.Valid or (context.CounterPiece = Empty) or
     (context.CounterPiece < -King) or (context.CounterPiece > King) or
     (context.Dest < 0) or (context.Dest > 63) or (move = 0) or
     ((move and CapPromoFlag) <> 0) then Exit;
  counters[context.CounterPiece, context.Dest] := move;
end;

type
  PAdvancedState = ^TAdvancedState;
  TAdvancedState = record
    SMP: PSMPContext;
    Shared: TAtomicSharedTT;
    Probe, Exclusion, CaptureProbe: PAdvancedState;
    ProbCut: PAtomicProbCut;
    Singular: PAtomicSingular;
    Correction: PAtomicCorrection;
    SingularLeft, OnlyMove: boolean;
    ExcludedPly, ExcludedMove: integer;
    NMP: PAtomicNMP;
    IIR: PAtomicIIR;
    UseIIR: boolean;
    LMP, FP, Delta: PAtomicMovePruning;
    UseLMP, UseFP, UseDelta, QuietPruning: boolean;
    UseNMP, NullTerminal, TrackPath: boolean;
    NullPly: integer;
    PV: PAtomicPVTable;
    BlastOptions: TAtomicBlastOptions;
    Stats: PAtomicBlastConfig;
    UseMatePruning: boolean;
    MateStats: PAtomicMatePruning;
    UseRFP: boolean;
    RFPStats: PAtomicRFP;
    Path: TAtomicPVLine;
    DefenceUsed: boolean;
    Nodes, NodeLimit: Int64;
    Aborted: boolean;
    History: array[0..AtomicSearchMaxHistory - 1] of Int64;
    HistoryLength: integer;
{$IFDEF ATOMIC_P10_TWOFOLD}
    RootIndex: integer;
{$ENDIF}
    ReversibleTT: boolean;
    HistoryHash: QWord;
    Evaluator: TAtomicEvaluator;
    Endgames: TAtomicEndgameMode;
    Context: Pointer;
    Stop: TAtomicSearchStop;
    StopContext: Pointer;
    Net: PAtomicNetwork;
    Accumulators: array[0..AtomicSearchMaxPly] of TAtomicAccumulator;
    UseQuiescence, UsePVS, UseLMR, UseQuietHistory, UseKillerMoves, UseBoootOrdering, UseBoootLMR, UseBoootImproving: boolean;
    StaticEvaluations: array[0..AtomicSearchMaxPly] of integer;
    LMRStats: PAtomicLMRStats;
    MoveTable: PAtomicMoveTable;
    LocalQuietHistory: TAtomicQuietHistory;
    QuietHistory: PAtomicQuietHistory;
    LocalKillerMoves: TAtomicKillerMoves;
    KillerMoves: PAtomicKillerMoves;
    CaptureVictimWeight: integer;
    Continuation: PAtomicContinuationHistory;
    UseBoootContinuationBonus: boolean;
    UseContinuationCapturePenalty: boolean;
    UseBoootContinuationUpdates: boolean;
    CounterMoves: PAtomicCounterMoves;
    CaptureHistory: PAtomicCaptureHistory;
    UseRootCaptureHistory: boolean;
    Contexts: TAtomicMoveContexts;
  end;

function ScoreOutcome(outcome: TAtomicOutcome; ply: integer): integer;
begin
  case outcome of
    aoWin: Result := AtomicMateScore - ply;
    aoLoss, aoCheckmate: Result := -AtomicMateScore + ply;
  else Result := 0;
  end;
end;

function TableMove(const board: TBoard; table: PAtomicMoveTable): integer;
var index: SizeInt;
begin
  Result := 0;
  if table = nil then Exit;
  index := AtomicTTFindIndex(table, board.Key);
  if index >= 0 then Result := table^.Entries[index].Move;
end;

procedure StoreTableMove(const board: TBoard; move: integer; table: PAtomicMoveTable);
var index: SizeUInt;
begin
  if (table = nil) or (move = 0) then Exit;
  index := AtomicTTSelectIndex(table, board.Key);
  // A root or qsearch move may replace a suggestion without replacing
  // its score. Such a move cannot support a singular extension.
  if table^.Entries[index].Key <> board.Key then table^.Entries[index].Bound := 0
  else if table^.Entries[index].Move <> move then table^.Entries[index].DetachedMove := true;
  table^.Entries[index].Key := board.Key;
  table^.Entries[index].Age := table^.Age;
  table^.Entries[index].Move := move;
end;

const EmptyHistoryHash = QWord($CBF29CE484222325);

// The stack still contains every repetition key. A zero halfmove clock
// makes its entire prefix unreachable, including after an Atomic explosion.
// Select the effective hash without changing the state shared by siblings.
function ScoreHistoryHash(const state: TAdvancedState; rule50: integer): QWord; inline;
begin
{$IFDEF ATOMIC_P05_NOPATH}
  // Transpositions share scores whatever the move order. Repetitions are
  // resolved by AtomicSearchOutcome before the table is probed.
  Result := EmptyHistoryHash;
{$ELSE}
  if state.ReversibleTT and (rule50 = 0) then Result := EmptyHistoryHash
  else Result := state.HistoryHash;
{$ENDIF}
end;

function EvaluationHash(const state: TAdvancedState; rule50: integer): QWord; inline;
begin
  Result := ScoreHistoryHash(state, rule50);
  // Separate scores across evaluation modes in both private and shared TT.
  Result := Result xor (QWord(Ord(state.Endgames)) shl 62);
end;

function NextHistoryHash(hash: QWord; key: Int64): QWord; inline;
begin
  Result := ((hash shl 11) or (hash shr 53)) xor QWord(key) xor QWord($9E3779B97F4A7C15);
end;

function ToTableScore(score, ply: integer): integer;
begin
  if score >= AtomicMateScore - AtomicSearchMaxPly then Result := score + ply
  else if score <= -AtomicMateScore + AtomicSearchMaxPly then Result := score - ply
  else Result := score;
end;

function FromTableScore(score, ply: integer): integer;
begin
  if score >= AtomicMateScore - AtomicSearchMaxPly then Result := score - ply
  else if score <= -AtomicMateScore + AtomicSearchMaxPly then Result := score + ply
  else Result := score;
end;

function CompatibleScore(const board: TBoard; const state: TAdvancedState;
  entry: PAtomicMoveEntry): boolean; inline;
begin
  Result := false;
  // Corrections start afresh at go. Older moves can still order the search.
  if state.MoveTable^.Corrected and (entry^.ScoreAge <> state.MoveTable^.Age) then Exit;
  if (entry^.Bound = 0) or (entry^.Key <> board.Key) or
     (entry^.HistoryHash <> EvaluationHash(state, board.Rule50)) or
{$IFDEF ATOMIC_P05_NOPATH}
     ((entry^.Rule50 <> board.Rule50) and ((entry^.Rule50 >= 80) or (board.Rule50 >= 80))) or
{$ELSE}
     (entry^.Rule50 <> board.Rule50) or
{$ENDIF}
     (entry^.Quiescence <> state.UseQuiescence) or
     (entry^.LMR <> state.UseLMR) or
     (entry^.BoootLMR <> state.UseBoootLMR) or
     (entry^.BoootImproving <> state.UseBoootImproving) or
     (entry^.MatePruning <> state.UseMatePruning) or
     (entry^.ReverseFutility <> state.UseRFP) or
     (entry^.NullMove <> state.UseNMP) or
     (entry^.LateMove <> state.UseLMP) or
     (entry^.Futility <> state.UseFP) or
     (entry^.Delta <> state.UseDelta) or
     (entry^.IIR <> state.UseIIR) or
     (entry^.SingularLeft <> state.SingularLeft) or
     (entry^.BlastOptions <> state.BlastOptions) or
     (entry^.QuietHistory <> state.UseQuietHistory) or
     (entry^.KillerMoves <> state.UseKillerMoves) or
     (entry^.BoootOrdering <> state.UseBoootOrdering) or
     (entry^.ContinuationHistory <> (state.Continuation <> nil)) or
     (entry^.BoootContinuationBonus <> state.UseBoootContinuationBonus) or
     (entry^.ContinuationCapturePenalty <> state.UseContinuationCapturePenalty) or
     (entry^.BoootContinuationUpdates <> state.UseBoootContinuationUpdates) or
     (entry^.CounterMoves <> (state.CounterMoves <> nil)) or
     (entry^.CaptureHistory <> (state.CaptureHistory <> nil)) or
     (entry^.RootCaptureHistory <> state.UseRootCaptureHistory) then Exit;
  Result := true;
end;

function ProbeSharedScore(const board: TBoard; depth, alpha, beta: integer;
  const state: TAdvancedState; out score: integer): boolean;
var entry: TAtomicMoveEntry;
begin
  Result := false;
  if (depth < 1) or (depth > 2) or (beta <> alpha + 1) or (board.Rule50 >= 90) then Exit;
  Inc(state.SMP^.ScoreProbes);
  if not state.Shared.Fetch(board.Key, state.SMP^.Index, entry) then Exit;
  if (entry.Depth <> depth) or not CompatibleScore(board, state, @entry) then Exit;
  // Publish excludes mate scores of either sign. No ply conversion is needed.
  score := entry.Score;
  Result := (entry.Bound = 1) or ((entry.Bound = 2) and (score >= beta)) or
    ((entry.Bound = 3) and (score <= alpha));
  if Result then Inc(state.SMP^.ScoreCuts);
end;

function ProbeScore(const board: TBoard; depth, ply, alpha, beta: integer;
  const state: TAdvancedState; out score: integer): boolean;
var index: SizeInt; entry: ^TAtomicMoveEntry;
begin
  Result := false;
  // User callbacks may be stateful. Only cache the immutable network evaluator.
  if (state.MoveTable = nil) or (state.Net = nil) or (depth <= 0) then Exit;
  index := AtomicTTFindIndex(state.MoveTable, board.Key);
  if index < 0 then Exit;
  entry := @state.MoveTable^.Entries[index];
  if not CompatibleScore(board, state, entry) then Exit;
  if (entry^.Depth <> depth) or (entry^.ScoreAge <> state.MoveTable^.Age) then
  begin
    // Follow Booot's non-PV and Rule50 guards for the extra cutoffs only.
    // A PVS re-search with a full window must build its own line.
    if (entry^.Depth < depth) or (beta <> alpha + 1) or (board.Rule50 >= 90) then Exit;
    if entry^.Depth <> depth then
      case state.MoveTable^.Deeper of
        dtOff: Exit;
        dtExact: if entry^.Bound <> 1 then Exit;
        dtBounds: if entry^.Bound = 1 then Exit;
      end;
    // At a different ply, a stored mate can fall outside our mate band.
    if (Abs(entry^.Score) >= AtomicMateScore - AtomicSearchMaxPly) and
       (Abs(entry^.Score) - ply < AtomicMateScore - AtomicSearchMaxPly) then Exit;
  end;
  score := FromTableScore(entry^.Score, ply);
  Result := (entry^.Bound = 1) or ((entry^.Bound = 2) and (score >= beta)) or
    ((entry^.Bound = 3) and (score <= alpha));
  if Result and (entry^.ScoreAge <> state.MoveTable^.Age) then
    Inc(state.MoveTable^.ReusedScores);
end;

{$IFDEF ATOMIC_AUDIT_COUNTERS}
// Classify every probe of a node with remaining depth, without changing it.
procedure AuditProbe(const board: TBoard; depth, ply, alpha, beta: integer;
  const state: TAdvancedState);
var index: SizeInt; entry: PAtomicMoveEntry; score, slot: integer;
begin
  if depth <= 0 then Inc(AuditCounter[1]) else Inc(AuditCounter[0]);
  if state.MoveTable = nil then begin Inc(AuditCounter[2]); Exit; end;
  if depth <= 0 then Exit;
  Inc(AuditCounter[10]);
  index := AtomicTTFindIndex(state.MoveTable, board.Key);
  if index < 0 then slot := 11
  else
  begin
    entry := @state.MoveTable^.Entries[index];
    score := FromTableScore(entry^.Score, ply);
    if entry^.Bound = 0 then slot := 12
    else if not ((entry^.Bound = 1) or ((entry^.Bound = 2) and (score >= beta)) or
      ((entry^.Bound = 3) and (score <= alpha))) then slot := 13
    else if entry^.Depth < depth then slot := 14
    else if (entry^.Depth = depth) and CompatibleScore(board, state, entry) then slot := 15
    else if beta <> alpha + 1 then slot := 16
    else if entry^.HistoryHash <> EvaluationHash(state, board.Rule50) then
      slot := 17 + Ord(entry^.Depth > depth)
    else if entry^.Rule50 <> board.Rule50 then slot := 19
    else if entry^.Depth > depth then slot := 20
    else slot := 21;
  end;
  Inc(AuditCounter[slot]);
end;

{$ENDIF}
procedure StoreScore(const board: TBoard; depth, ply, alpha, beta, score: integer;
  const state: TAdvancedState);
var index: SizeUInt; entry: ^TAtomicMoveEntry;
begin
  if (state.MoveTable = nil) or (state.Net = nil) or (depth <= 0) then Exit;
  index := AtomicTTSelectIndex(state.MoveTable, board.Key);
  entry := @state.MoveTable^.Entries[index];
  if entry^.Key <> board.Key then begin entry^.Key := board.Key; entry^.Move := 0; end;
  entry^.HistoryHash := EvaluationHash(state, board.Rule50);
  entry^.Age := state.MoveTable^.Age;
  entry^.ScoreAge := state.MoveTable^.Age;
  entry^.Score := ToTableScore(score, ply);
  entry^.Depth := depth;
  entry^.Rule50 := board.Rule50;
  entry^.Quiescence := state.UseQuiescence;
  entry^.LMR := state.UseLMR;
  entry^.BoootLMR := state.UseBoootLMR;
  entry^.BoootImproving := state.UseBoootImproving;
  entry^.MatePruning := state.UseMatePruning;
  entry^.ReverseFutility := state.UseRFP;
  entry^.NullMove := state.UseNMP;
  entry^.LateMove := state.UseLMP;
  entry^.Futility := state.UseFP;
  entry^.Delta := state.UseDelta;
  entry^.IIR := state.UseIIR;
  entry^.SingularLeft := state.SingularLeft;
  entry^.DetachedMove := false;
  entry^.BlastOptions := state.BlastOptions;
  entry^.QuietHistory := state.UseQuietHistory;
  entry^.KillerMoves := state.UseKillerMoves;
  entry^.BoootOrdering := state.UseBoootOrdering;
  entry^.ContinuationHistory := state.Continuation <> nil;
  entry^.BoootContinuationBonus := state.UseBoootContinuationBonus;
  entry^.ContinuationCapturePenalty := state.UseContinuationCapturePenalty;
  entry^.BoootContinuationUpdates := state.UseBoootContinuationUpdates;
  entry^.CounterMoves := state.CounterMoves <> nil;
  entry^.CaptureHistory := state.CaptureHistory <> nil;
  entry^.RootCaptureHistory := state.UseRootCaptureHistory;
  if score <= alpha then entry^.Bound := 3
  else if score >= beta then entry^.Bound := 2
  else entry^.Bound := 1;
  if (state.Shared <> nil) and (depth <= 2) then
    if state.Shared.Publish(entry^, state.SMP^.Index) then Inc(state.SMP^.ScoreWrites);
end;

procedure OrderMoves(var board: TBoard; var moves: TMoveList; count: integer;
  hashMove, captureVictimWeight, ply: integer; history: PAtomicQuietHistory;
  killers: PAtomicKillerMoves; continuation: PAtomicContinuationHistory;
  contexts: PAtomicMoveContexts; inCheck: boolean; counterMove: integer;
  captureHistory: PAtomicCaptureHistory);
const victimValues: array[Pawn..Queen] of integer = (100, 300, 300, 500, 900);
var i, j, victim, dest: integer; candidate: TMove;
begin
  for i := 0 to count - 1 do
    if moves[i].move = hashMove then
      moves[i].value := 1000000
    else if (moves[i].move and CaptureFlag) <> 0 then
    begin
      dest := (moves[i].move shr 6) and 63;
      victim := TypOfPiese[board.Pos[dest]];
      if victim = Empty then victim := Pawn; // en passant
      moves[i].value := 10000 + AtomicStaticExchange(moves[i].move, board);
      if (victim >= Pawn) and (victim <= Queen) then
        Inc(moves[i].value, victimValues[victim] * captureVictimWeight div 100);
      if (captureHistory <> nil) and not inCheck then
        Inc(moves[i].value, AtomicCaptureHistoryScore(captureHistory^, board, moves[i].move));
    end
    else if (moves[i].move and PromoteFlag) <> 0 then
      moves[i].value := 9000 + AtomicStaticExchange(moves[i].move, board)
    else if (killers <> nil) and (moves[i].move = killers^[ply, 0]) then
      moves[i].value := 8500
    else if (killers <> nil) and (moves[i].move = killers^[ply, 1]) then
      moves[i].value := 8400
    else if not inCheck and (counterMove <> 0) and (moves[i].move = counterMove) then
      moves[i].value := 8300
    else if history <> nil then
      moves[i].value := history^[board.Pos[moves[i].move and 63], (moves[i].move shr 6) and 63]
    else moves[i].value := 0;
  if (continuation <> nil) and (contexts <> nil) then
    for i := 0 to count - 1 do
      if (moves[i].move <> hashMove) and ((moves[i].move and CapPromoFlag) = 0) and
         ((killers = nil) or ((moves[i].move <> killers^[ply, 0]) and (moves[i].move <> killers^[ply, 1]))) and
         (inCheck or (moves[i].move <> counterMove)) then
      begin
        Inc(moves[i].value, AtomicContinuationScore(continuation^, contexts^, ply,
          board.Pos[moves[i].move and 63], (moves[i].move shr 6) and 63, inCheck));
        if moves[i].value > AtomicQuietHistoryLimit then moves[i].value := AtomicQuietHistoryLimit;
        if moves[i].value < -AtomicQuietHistoryLimit then moves[i].value := -AtomicQuietHistoryLimit;
      end;
  // SEE is an ordering heuristic only: it is not used for pruning.
  for i := 1 to count - 1 do
  begin
    candidate := moves[i];
    j := i;
    while (j > 0) and (moves[j - 1].value < candidate.value) do
    begin
      moves[j] := moves[j - 1];
      Dec(j);
    end;
    moves[j] := candidate;
  end;
end;

procedure AtomicPhasedOrderMoves(var board: TBoard; var moves: TMoveList; count: integer;
  hashMove, captureVictimWeight, ply: integer; history: PAtomicQuietHistory;
  killers: PAtomicKillerMoves; inCheck: boolean;
  continuation: PAtomicContinuationHistory; contexts: PAtomicMoveContexts; counterMove: integer;
  captureHistory: PAtomicCaptureHistory);
const
  VictimValues: array[Pawn..Queen] of integer = (100, 300, 300, 500, 900);
  HashPhase = 9000000;
  GoodPhase = 7000000;
  Killer1Phase = 6000000;
  Killer2Phase = 5000000;
  CounterPhase = 4000000;
  QuietPhase = 3000000;
  BadPhase = 1000000;
var i, j, move, victim, dest, captureScore, gain: integer; candidate: TMove;
    isCapture, isPromotion: boolean;
begin
  for i := 0 to count - 1 do
  begin
    move := moves[i].move;
    isCapture := (move and CaptureFlag) <> 0;
    isPromotion := (move and PromoteFlag) <> 0;
    captureScore := 0;
    if isCapture then
    begin
      dest := (move shr 6) and 63;
      victim := TypOfPiese[board.Pos[dest]];
      if victim = Empty then victim := Pawn; // en passant
      if (victim >= Pawn) and (victim <= Queen) then
        captureScore := VictimValues[victim] + VictimValues[victim] * captureVictimWeight div 100;
      if (captureHistory <> nil) and not inCheck then
        Inc(captureScore, AtomicCaptureHistoryScore(captureHistory^, board, move));
    end;
    if (hashMove <> 0) and (move = hashMove) then
      moves[i].value := HashPhase
    else if inCheck then
    begin
      // Like Booot's evasion phase, captures precede quiet evasions.
      if isCapture then moves[i].value := GoodPhase + captureScore
      else if history <> nil then
        moves[i].value := QuietPhase + history^[board.Pos[move and 63], (move shr 6) and 63]
      else moves[i].value := QuietPhase;
    end
    else if isCapture or isPromotion then
    begin
      // SEE classifies only; negative captures/promotions are retained.
      gain := AtomicStaticExchange(move, board);
      if gain >= 0 then moves[i].value := GoodPhase + captureScore
      else moves[i].value := BadPhase + captureScore;
    end
    else if (killers <> nil) and (move = killers^[ply, 0]) then
      moves[i].value := Killer1Phase
    else if (killers <> nil) and (move = killers^[ply, 1]) then
      moves[i].value := Killer2Phase
    else if (counterMove <> 0) and (move = counterMove) then
      moves[i].value := CounterPhase
    else if history <> nil then
      moves[i].value := QuietPhase + history^[board.Pos[move and 63], (move shr 6) and 63]
    else moves[i].value := QuietPhase;
  end;
  if (continuation <> nil) and (contexts <> nil) then
    for i := 0 to count - 1 do
      if (moves[i].move <> hashMove) and ((moves[i].move and CapPromoFlag) = 0) and
         (inCheck or (killers = nil) or ((moves[i].move <> killers^[ply, 0]) and
          (moves[i].move <> killers^[ply, 1]))) and
         (inCheck or (moves[i].move <> counterMove)) then
        Inc(moves[i].value, AtomicContinuationScore(continuation^, contexts^, ply,
          board.Pos[moves[i].move and 63], (moves[i].move shr 6) and 63, inCheck));
  // Stable insertion sort: ties retain the original legal move order.
  for i := 1 to count - 1 do
  begin
    candidate := moves[i];
    j := i;
    while (j > 0) and (moves[j - 1].value < candidate.value) do
    begin
      moves[j] := moves[j - 1];
      Dec(j);
    end;
    moves[j] := candidate;
  end;
end;

procedure UpdateQuietHistory(var history: TAtomicQuietHistory; const board: TBoard;
  move, bonus: integer);
var piece, dest, value: integer;
begin
  piece := board.Pos[move and 63];
  dest := (move shr 6) and 63;
  value := history[piece, dest];
  // Bounded gravity update: recent cutoffs matter without unbounded growth.
  value := value + bonus - value * Abs(bonus) div AtomicQuietHistoryLimit;
  history[piece, dest] := value;
end;

function StaticScore(var board: TBoard; ply: integer; var state: TAdvancedState): integer;
var ending: TAtomicEnding; strong: integer;
begin
  ending := aeNone;
  if state.Endgames <> egOff then
  begin
    ending := AtomicSpecialCases(board, state.Endgames, strong);
    if ending in [aeKPK, aeKQK] then
    begin
      if AtomicBitbaseScore(board, ending, strong, Result) then Exit;
      ending := aeNone;
    end;
  end;
  if state.Net <> nil then
    Result := AtomicNNEvaluate(state.Net^, board, state.Accumulators[ply])
  else Result := state.Evaluator(board, state.Context);
  if ending <> aeNone then Result := AtomicEvaluateEnding(board, ending, strong, Result)
  else if state.Correction <> nil then Result := AtomicCorrectEval(board, state.Correction^, Result);
  if Result > AtomicMateScore - AtomicSearchMaxPly - 1 then
    Result := AtomicMateScore - AtomicSearchMaxPly - 1;
  if Result < -AtomicMateScore + AtomicSearchMaxPly + 1 then
    Result := -AtomicMateScore + AtomicSearchMaxPly + 1;
end;

function EnoughPruningMaterial(const board: TBoard): boolean;
var i: integer; pieces: TBitBoard;
begin
  Result := false;
  // Keep sparse endings out of this experiment. Require at least two
  // non-pawn pieces besides the king on each side.
  for i := White to Black do
  begin
    pieces := board.Occupancy[i] and not (board.Pieses[Pawn] or Only[board.KingSq[i]]);
    if (pieces = 0) or ((pieces and (pieces - 1)) = 0) then Exit;
  end;
  Result := true;
end;

// Booot Statix (uSearch.pas): favour improving positions, and do not
// bypass a quiet hash move. The Atomic pilot is limited to shallow nodes.
function ReverseFutilityCandidate(var board: TBoard; const moves: TMoveList;
  count, hashMove, depth, ply, alpha, beta: integer; const state: TAdvancedState): boolean;
const StatixMargin = 80;
var margin, i: integer;
begin
  Result := false;
{$IFDEF ATOMIC_P01_RFP}
  // Margins instead of vetoes. Deliberately drops the capture, promotion,
  // material, blast threat, quiet TT move, en passant and Rule50 guards.
  if (depth > AtomicLightRFPMaxDepth) or (beta <> alpha + 1) or
     (alpha <= -AtomicMateScore + AtomicSearchMaxPly) or
     (beta >= AtomicMateScore - AtomicSearchMaxPly) then Exit;
  margin := AtomicLightRFPMargin;
  if (ply >= 2) and (state.StaticEvaluations[ply] > state.StaticEvaluations[ply - 2]) then
    margin := AtomicLightRFPImproving;
  if state.StaticEvaluations[ply] - margin * depth < beta then Exit;
{$IFDEF ATOMIC_P01_RFP_THREAT}
  // A static score means little when our king can be blown up next move.
  if AtomicUnderBlastThreat(board) then Exit;
{$ENDIF}
  Exit(true);
{$ENDIF}
  if (depth > AtomicRFPMaxDepth) or (beta <> alpha + 1) or
     (alpha <= -AtomicMateScore + AtomicSearchMaxPly) or
     (beta >= AtomicMateScore - AtomicSearchMaxPly) or
     ((hashMove <> 0) and ((hashMove and CaptureFlag) = 0)) or
     (board.Rule50 >= 90) or (board.EnPassSq <> NonSq) then Exit;
  margin := StatixMargin * depth;
  if (ply >= 2) and (state.StaticEvaluations[ply] > state.StaticEvaluations[ply - 2]) then
    Dec(margin, StatixMargin);
  if state.StaticEvaluations[ply] - margin < beta then Exit;
  if not EnoughPruningMaterial(board) then Exit;
  // amsDeferredQuiets already validated every capture and promotion.
  // This includes winning explosions and apparently losing sacrifices.
  for i := 0 to count - 1 do
    if (moves[i].move and CapPromoFlag) <> 0 then Exit;
  if AtomicUnderBlastThreat(board) then Exit;
  Result := true;
end;

procedure VerifyReverseFutility(var stats: TAtomicRFPStats; const state: TAdvancedState;
  ply, beta, score, move: integer);
begin
  Inc(stats.Verified);
  if score >= beta then Exit;
  Inc(stats.Misses);
  if score <= -AtomicMateScore + AtomicSearchMaxPly then Inc(stats.LostMates);
  if (stats.Misses > 1) and (score >= stats.WorstScore) then Exit;
  stats.WorstEval := state.StaticEvaluations[ply];
  stats.WorstBeta := beta;
  stats.WorstScore := score;
  stats.WorstMove := move;
  stats.WorstPath.Count := ply;
  System.Move(state.Path.Moves[0], stats.WorstPath.Moves[0], ply * SizeOf(integer));
end;

function Search(var board: TBoard; depth, ply, alpha, beta: integer;
  var state: TAdvancedState; cut: boolean): integer; forward;

// Booot Search: exclude the TT move at this ply only. The scratch
// search gets the real history and accumulator but no TT, PV, heuristic
// updates, null moves, recursive extensions or selective reductions.
function SingularMove(var board: TBoard; const moves: TMoveList;
  count, hashMove, depth, ply: integer; var state: TAdvancedState): boolean;
var index: SizeInt; entry: PAtomicMoveEntry; probe: PAdvancedState;
    threshold, alternative, win: integer; undo: TAtomicUndo; legal: boolean;
begin
  Result := false;
  if (hashMove = 0) or (count = 0) or (moves[0].move <> hashMove) or
     (board.Rule50 >= 90) or (ply + depth >= AtomicSearchMaxPly) then Exit;
  index := AtomicTTFindIndex(state.MoveTable, board.Key);
  if index < 0 then Exit;
  entry := @state.MoveTable^.Entries[index];
  if not (entry^.Bound in [1, 2]) or entry^.DetachedMove or
     (entry^.ScoreAge <> state.MoveTable^.Age) or (entry^.Depth < depth - 3) or
     not CompatibleScore(board, state, entry) then Exit;
  if Abs(entry^.Score) >= AtomicMateScore - AtomicSearchMaxPly - depth then Exit;
  if AtomicWinningCaptureInList(board, moves, count, win) then Exit;
  // Deferred quiets are still pseudo-legal at this point.
  if (hashMove and CapPromoFlag) = 0 then
  begin
    AtomicMakeMove(hashMove, board, undo);
    legal := not AtomicInCheck(undo.SideToMove, board);
    AtomicUnmakeMove(board, undo);
    if not legal then Exit;
  end;
  threshold := entry^.Score - depth;
  probe := state.Exclusion;
  probe^.ExcludedMove := hashMove;
  probe^.ExcludedPly := ply;
  probe^.OnlyMove := false;
  probe^.HistoryLength := state.HistoryLength;
  probe^.HistoryHash := state.HistoryHash;
  System.Move(state.History[0], probe^.History[0], state.HistoryLength * SizeOf(Int64));
  probe^.Accumulators[ply] := state.Accumulators[ply];
  probe^.Nodes := state.Nodes;
  Inc(state.Singular^.Attempts);
  alternative := Search(board, (depth - 1) div 2, ply, threshold - 1, threshold, probe^, false);
  Inc(state.Singular^.ProbeNodes, probe^.Nodes - state.Nodes);
  state.Nodes := probe^.Nodes;
  state.Aborted := probe^.Aborted;
  if state.Aborted or (alternative >= threshold) then Exit;
  Inc(state.Singular^.Confirmed);
  if probe^.OnlyMove then Inc(state.Singular^.Forced);
  Result := state.SingularLeft;
end;

// Deferred quiets can be illegal. Require two actual choices before
// assuming that the side to move can afford to lose a tempo.
function NullMoveSafe(var board: TBoard; const moves: TMoveList; count: integer): boolean;
var i, move, legal, win: integer; undo: TAtomicUndo;
begin
  Result := false;
  if (count < 2) or (board.Rule50 >= 90) or
     ((KingAttacks[board.KingSq[White]] and Only[board.KingSq[Black]]) <> 0) or
     not EnoughPruningMaterial(board) or AtomicUnderBlastThreat(board) or
     AtomicWinningCaptureInList(board, moves, count, win) then Exit;
  legal := 0;
  for i := 0 to count - 1 do
  begin
    move := moves[i].move;
    if (move and CapPromoFlag) <> 0 then
    begin
      if ((move and PromoteFlag) <> 0) or
         (((move shr 6) and 63) = board.EnPassSq) then Exit;
      Inc(legal);
    end
    else if legal < 2 then
    begin
      AtomicMakeMove(move, board, undo);
      if not AtomicInCheck(undo.SideToMove, board) then Inc(legal);
      AtomicUnmakeMove(board, undo);
    end;
  end;
  Result := legal >= 2;
end;

// uSearch.ProbCut and uSort.NextProbCut. Only captures are legal already
// in the deferred list, so never play an unvalidated TT suggestion.
function TryProbCut(var board: TBoard; const moves: TMoveList;
  count, hashMove, depth, ply, alpha, beta: integer; cut: boolean;
  var state: TAdvancedState; out score, capture: integer): boolean;
const MateBand = AtomicMateScore - AtomicSearchMaxPly;
var candidates: TMoveList; i, n, move, threshold, margin, win: integer;
    index: SizeInt; entry: PAtomicMoveEntry; undo: TAtomicUndo;
    probe: PAdvancedState; stats: PAtomicProbCut;
begin
  Result := false;
  threshold := beta + AtomicProbCutMargin;
  if (beta <> alpha + 1) or (alpha <= -MateBand) or (threshold >= MateBand) or
     (board.EnPassSq <> NonSq) or (depth + ply >= AtomicSearchMaxPly) then Exit;
  n := 0;
  for i := 0 to count - 1 do
    if (moves[i].move and CaptureFlag) <> 0 then
    begin
      candidates[n].move := moves[i].move;
      Inc(n);
    end;
  if n = 0 then Exit;
  stats := state.ProbCut;
  index := AtomicTTFindIndex(state.MoveTable, board.Key);
  if index >= 0 then
  begin
    entry := @state.MoveTable^.Entries[index];
    if (entry^.Depth >= depth - 3) and (entry^.ScoreAge = state.MoveTable^.Age) and
       CompatibleScore(board, state, entry) and
       (FromTableScore(entry^.Score, ply) < threshold) then
    begin
      Inc(stats^.TTVetoes);
      Exit;
    end;
  end;
  // Same guards as the Booot null pilot: two real choices, no promotion,
  // sparse ending, adjacent kings or immediate explosion on either side.
  if not NullMoveSafe(board, moves, count) then Exit;
  if (state.Correction <> nil) or state.UseBoootImproving or state.UseRFP or
     (state.RFPStats <> nil) or state.QuietPruning then
    margin := threshold - state.StaticEvaluations[ply]
  else margin := threshold - StaticScore(board, ply, state);
  OrderMoves(board, candidates, n, hashMove, state.CaptureVictimWeight, ply,
    nil, nil, nil, nil, false, 0, state.CaptureHistory);
  probe := state.CaptureProbe;
  for i := 0 to n - 1 do
  begin
    move := candidates[i].move;
    if AtomicStaticExchange(move, board) < margin then Continue;
    // Leave checks, terminal results, new slider rays and forcing blasts
    // to the normal search. SEE is only a threshold for trying a probe.
    if AtomicCaptureTactic(move, board) <> actMaterial then Continue;
    AtomicMakeMove(move, board, undo);
    try
      if AtomicHasWinningCapture(board, win) or not EnoughPruningMaterial(board) then Continue;
      // The blast removed material permanently. No pre-capture position
      // can recur. Both probes search legal moves with the real child NNUE.
      probe^.HistoryLength := 0;
      probe^.HistoryHash := EmptyHistoryHash;
      probe^.Nodes := state.Nodes;
      AtomicNNUpdateDeltas(state.Net^, undo, state.Accumulators[ply], probe^.Accumulators[ply+1]);
      Inc(stats^.Attempts);
      score := -Search(board, 0, ply+1, -threshold, 1-threshold, probe^, false);
      if not probe^.Aborted and (score >= threshold) and (score < MateBand) then
      begin
        Inc(stats^.Rechecks);
        score := -Search(board, depth - AtomicProbCutReduction, ply+1,
          -threshold, 1-threshold, probe^, not cut);
        Result := not probe^.Aborted and (score >= threshold) and (score < MateBand);
      end;
      Inc(stats^.ProbeNodes, probe^.Nodes - state.Nodes);
      state.Nodes := probe^.Nodes;
      state.Aborted := probe^.Aborted;
    finally
      AtomicUnmakeMove(board, undo);
    end;
    if state.Aborted then Exit;
    if Result then
    begin
      capture := move;
      Inc(stats^.Cutoffs);
      Exit;
    end;
  end;
end;

procedure VerifyProbCut(var stats: TAtomicProbCut; const state: TAdvancedState;
  depth, ply, beta, probeScore, score, capture: integer);
begin
  Inc(stats.Verified);
  if score >= beta then Exit;
  Inc(stats.Misses);
  if score <= -AtomicMateScore + AtomicSearchMaxPly then Inc(stats.LostMates);
  if (stats.Misses > 1) and (score >= stats.Sample.Score) then Exit;
  stats.Sample.Depth := depth;
  stats.Sample.Beta := beta;
  stats.Sample.ProbeScore := probeScore;
  stats.Sample.Score := score;
  stats.Sample.Capture := capture;
  stats.Sample.Path.Count := ply;
  System.Move(state.Path.Moves[0], stats.Sample.Path.Moves[0], ply * SizeOf(integer));
end;

// Booot uSearch: reduce the whole node by two plies when no TT move
// guides the search. In Atomic keep every capture (even a sacrifice),
// promotion, forced reply and immediate explosion threat at full depth.
procedure InternalReduction(var board: TBoard; const moves: TMoveList;
  count, alpha, beta: integer; inCheck, cut: boolean; var depth: integer;
  var stats: TAtomicIIR);
var pv: boolean; i: integer;
begin
  pv := beta > alpha + 1;
  if not pv and (not cut or (depth < 7)) then Exit;
  if pv then Inc(stats.PVNodes) else Inc(stats.CutNodes);
  Inc(stats.ProtectedNodes);
  // An open end of a full window is not a mate bound.
  if inCheck or (board.EnPassSq <> NonSq) or
     ((Abs(alpha) <= AtomicMateScore) and (Abs(alpha) >= AtomicMateScore - AtomicSearchMaxPly)) or
     ((Abs(beta) <= AtomicMateScore) and (Abs(beta) >= AtomicMateScore - AtomicSearchMaxPly)) then Exit;
  for i := 0 to count - 1 do
    if (moves[i].move and CapPromoFlag) <> 0 then Exit;
  if not NullMoveSafe(board, moves, count) then Exit;
  Dec(stats.ProtectedNodes);
  if stats.Mode = lmOn then
  begin
    Dec(depth, 2);
    Inc(stats.Reduced);
  end;
end;

// Only the fields consumed by Booot's UnMakeNullMove are needed here.
// SetUndo also touches the orthodox network. The pass is not a real ply
// for the 50-move rule, and both kings are out of check on entry.
procedure AtomicMakeNull(var board: TBoard; out undo: TUndo);
begin
  undo.EnPassSq := board.EnPassSq;
  undo.Key := board.Key;
  undo.Rule50 := board.Rule50;
  undo.nullcnt := board.nullcnt;
  MakeNullMove(board);
  board.Rule50 := undo.Rule50;
end;

function TryNullMove(var board: TBoard; const moves: TMoveList;
  count, depth, ply, alpha, beta: integer; var state: TAdvancedState;
  out score: integer
{$IFDEF ATOMIC_P13_NULL}
  ; cut: boolean
{$ENDIF}
  ): boolean;
var eval, extra, reduced, checkScore: integer; undo: TUndo;
    probe: PAdvancedState; stats: PAtomicNMP;
{$IFDEF ATOMIC_P13_NULL}
    oldPly: integer; oldHash: QWord; oldTerminal, terminal: boolean; before: Int64;
{$ENDIF}
begin
  Result := false;
{$IFDEF ATOMIC_P13_NULL}
  if ply = state.NullPly then Exit; // no two passes in a row
{$ENDIF}
  if (beta <> alpha + 1) or (alpha <= -AtomicMateScore + AtomicSearchMaxPly) or
     (beta >= AtomicMateScore - AtomicSearchMaxPly) then Exit;
  if state.UseBoootImproving or state.UseRFP or (state.RFPStats <> nil) or state.QuietPruning then
    eval := state.StaticEvaluations[ply]
  else eval := StaticScore(board, ply, state);
  if (eval < beta) or (eval < beta - 14 * depth + 90) then Exit;
  if not NullMoveSafe(board, moves, count) then Exit;
  // uSearch.pas, NullMove. A nonpositive depth enters quiescence.
  extra := (eval - beta) div PawnValueEnd;
  if extra > 4 then extra := 4;
  reduced := depth - (4 + depth div 3 + extra);
  if reduced < 0 then reduced := 0;

  stats := state.NMP;
  Inc(stats^.Attempts);
  probe := state.Probe;
  probe^.Nodes := state.Nodes;
  probe^.NullPly := ply + 1;
  probe^.NullTerminal := false;
  probe^.HistoryLength := 0;
  probe^.HistoryHash := EmptyHistoryHash;
  probe^.Accumulators[ply + 1] := state.Accumulators[ply];
{$IFDEF ATOMIC_P13_NULL}
  // Search the pass in the main state: table, ordering and reductions apply.
  // This prototype omits the depth 12 verification of the isolated version.
  oldPly := state.NullPly;
  oldHash := state.HistoryHash;
  oldTerminal := state.NullTerminal;
  before := state.Nodes;
  state.NullPly := ply + 1;
  state.NullTerminal := false;
  state.HistoryHash := EmptyHistoryHash;
  state.Accumulators[ply + 1] := state.Accumulators[ply];
  AtomicMakeNull(board, undo);
  score := -Search(board, reduced, ply + 1, -beta, -alpha, state, not cut);
  UnMakeNullMove(board, undo);
  terminal := state.NullTerminal;
  state.NullPly := oldPly;
  state.HistoryHash := oldHash;
  state.NullTerminal := oldTerminal;
  Inc(stats^.ProbeNodes, state.Nodes - before);
  if state.Aborted or terminal or (score < beta) then Exit;
  if score >= AtomicMateScore - AtomicSearchMaxPly then score := beta;
  Inc(stats^.Cutoffs);
  Exit(true);
{$ENDIF}
  AtomicMakeNull(board, undo);
  try
    score := -Search(board, reduced, ply + 1, -beta, -alpha, probe^, false);
  finally
    UnMakeNullMove(board, undo);
  end;
  Inc(stats^.ProbeNodes, probe^.Nodes - state.Nodes);
  state.Nodes := probe^.Nodes;
  state.Aborted := probe^.Aborted;
  if state.Aborted or probe^.NullTerminal or (score < beta) then Exit;
  // A mate after a fictitious move cannot establish a mate distance.
  if score >= AtomicMateScore - AtomicSearchMaxPly then score := beta;
  if depth >= 12 then
  begin
    // Verify from the real position with its actual repetition history.
    // The isolated search cannot pass again, even after a real move.
    Inc(stats^.Rechecks);
    probe^.NullPly := 0;
    probe^.HistoryLength := state.HistoryLength;
    probe^.HistoryHash := state.HistoryHash;
    System.Move(state.History[0], probe^.History[0], state.HistoryLength * SizeOf(Int64));
    probe^.Accumulators[ply] := state.Accumulators[ply];
    if reduced < 1 then reduced := 1;
    checkScore := Search(board, reduced, ply, alpha, beta, probe^, false);
    Inc(stats^.ProbeNodes, probe^.Nodes - state.Nodes);
    state.Nodes := probe^.Nodes;
    state.Aborted := probe^.Aborted;
    if state.Aborted or (checkScore < beta) then Exit;
  end;
  Inc(stats^.Cutoffs);
  Result := true;
end;

// Booot counts all legal moves already searched, including captures.
// Next(..., skip) only suppresses the subsequent ordinary quiet phase.
function AtomicBoootLMPLimit(depth: integer; improving: boolean): integer;
begin
  if (depth < 1) or (depth >= 16) then Exit(0);
  Result := 5 + depth * depth;
  if not improving then Result := Round(Result / 2);
end;

// uSearch.pas, FutilityPrunning and StatixLValue. Predict with Booot's
// table independently of the reduction actually used by the search.
function AtomicBoootFutilityMargin(depth, ordinal: integer; improving: boolean): integer;
var predicted: integer;
begin
  predicted := depth - 1 - AtomicBoootLMRReduction(depth, ordinal, improving);
  if predicted >= 7 then Exit(0);
  if predicted < 1 then predicted := 1;
  Result := 120 + 80 * predicted;
end;

procedure QuietPruningLimits(var board: TBoard; const moves: TMoveList;
  count, depth, ply, alpha, beta: integer; const state: TAdvancedState;
  out lmpLimit, fpGap: integer; out improving: boolean);
var win: integer;
begin
  lmpLimit := 0;
  fpGap := 0;
  improving := false;
  if (beta <> alpha + 1) or (alpha <= -AtomicMateScore + AtomicSearchMaxPly) or
     (beta >= AtomicMateScore - AtomicSearchMaxPly) or (board.Rule50 >= 90) then Exit;
  improving := (ply >= 2) and (state.StaticEvaluations[ply] > state.StaticEvaluations[ply - 2]);
  if state.LMP <> nil then
  begin
    lmpLimit := AtomicBoootLMPLimit(depth, improving);
    if count <= lmpLimit then lmpLimit := 0;
  end;
  if state.FP <> nil then
  begin
    fpGap := alpha - state.StaticEvaluations[ply];
    // Even the last move cannot qualify if its margin is too large.
    if (fpGap < 200) or (AtomicBoootFutilityMargin(depth, count, improving) = 0) then fpGap := 0;
  end;
  if (lmpLimit = 0) and (fpGap = 0) then Exit;
{$IFDEF ATOMIC_P01_QUIET}
  Exit; // The per-move test below replaces the node-wide vetoes.
{$ENDIF}
  if not EnoughPruningMaterial(board) or
     ((KingAttacks[board.KingSq[White]] and Only[board.KingSq[Black]]) <> 0) or
     AtomicWinningCaptureInList(board, moves, count, win) or AtomicUnderBlastThreat(board) then
  begin
    lmpLimit := 0;
    fpGap := 0;
  end;
end;

// Called on a legal quiet child, before updating the NNUE or history.
// Keep terminal moves, checks, threats and sacrifices even after the
// ordinary quiet phase would have ended in orthodox Booot.
function CanPruneQuiet(var board: TBoard; move, hashMove, counterMove, ply: integer;
  const state: TAdvancedState): boolean;
var replies: TMoveList; i, dest, target, count, kind: integer; key: Int64;
begin
  Result := false;
  if (move = hashMove) or (move = counterMove) or
     ((state.KillerMoves <> nil) and
      ((move = state.KillerMoves^[ply, 0]) or (move = state.KillerMoves^[ply, 1]))) then Exit;
{$IFDEF ATOMIC_P01_QUIET}
  // The move is already made. Keep checks and moves that threaten to blast
  // the enemy king. Do not generate the replies to decide on pruning.
  Exit((board.CheckersBB = 0) and not AtomicUnderBlastThreat(board));
{$ENDIF}
  dest := (move shr 6) and 63;
  kind := TypOfPiese[board.Pos[dest]];
  if (kind = King) or (board.CheckersBB <> 0) or AtomicUnderBlastThreat(board) then Exit;
  if AtomicSearchOutcome(board, true, Slice(state.History, state.HistoryLength),
      replies, count, key, amsTactical
{$IFDEF ATOMIC_P10_TWOFOLD}
      , state.RootIndex
{$ENDIF}
      ) <> aoOngoing then Exit;
  for i := 0 to count - 1 do
  begin
    target := (replies[i].move shr 6) and 63;
    // En passant removes the bypassed pawn. Neighbouring non-pawns
    // disappear even when they are not the direct target.
    if ((replies[i].move and PromoteFlag) <> 0) or (target = board.EnPassSq) or
       (target = dest) or ((kind <> Pawn) and ((KingAttacks[target] and Only[dest]) <> 0)) then Exit;
  end;
  Result := true;
end;

// Booot FV's stand pat + DeltaMargin test for a losing exchange.
// Keep equal trades and all positive gains, including collateral gains.
function DeltaNode(var board: TBoard; const moves: TMoveList;
  count, standPat, alpha, beta: integer): boolean;
var win: integer;
begin
  Result := (count > 1) and (beta = alpha + 1) and
    (alpha > -AtomicMateScore + AtomicSearchMaxPly) and
    (beta < AtomicMateScore - AtomicSearchMaxPly) and
    (standPat + AtomicDeltaMargin <= alpha) and (board.Rule50 < 90) and
    (board.EnPassSq = NonSq) and EnoughPruningMaterial(board) and
    ((KingAttacks[board.KingSq[White]] and Only[board.KingSq[Black]]) = 0) and
    not AtomicWinningCaptureInList(board, moves, count, win) and
    not AtomicUnderBlastThreat(board);
end;

function DeltaCandidate(var board: TBoard; move, hashMove, previous: integer): boolean;
begin
  Result := false;
  if (move = hashMove) or ((move and CapPromoFlag) <> CaptureFlag) or
     (((move shr 6) and 63) = ((previous shr 6) and 63)) then Exit;
  if AtomicCaptureGain(move, board) >= 0 then Exit;
  // Even a negative exchange can give discovered mate or open a new ray.
  Result := AtomicCaptureTactic(move, board) = actMaterial;
end;

procedure AuditPrunedMove(var stats: TAtomicMovePruning; const state: TAdvancedState;
  ply, depth, ordinal, limit, beta, score: integer);
begin
  Inc(stats.Verified);
  if score < beta then Exit;
  Inc(stats.Misses);
  if score >= AtomicMateScore - AtomicSearchMaxPly then Inc(stats.Mates);
  if (stats.Misses > 1) and (score <= stats.Sample.Score) then Exit;
  stats.Sample.Depth := depth;
  stats.Sample.Ordinal := ordinal;
  stats.Sample.Limit := limit;
  stats.Sample.Eval := state.StaticEvaluations[ply];
  stats.Sample.Beta := beta;
  stats.Sample.Score := score;
  stats.Sample.Path.Count := ply + 1;
  System.Move(state.Path.Moves[0], stats.Sample.Path.Moves[0], (ply + 1) * SizeOf(integer));
end;

procedure VerifyNullMove(var stats: TAtomicNMP; const state: TAdvancedState;
  depth, ply, beta, nullScore, score, move: integer);
begin
  Inc(stats.Verified);
  if score >= beta then Exit;
  Inc(stats.Misses);
  if score <= -AtomicMateScore + AtomicSearchMaxPly then Inc(stats.LostMates);
  if (stats.Misses > 1) and (score >= stats.Sample.Score) then Exit;
  stats.Sample.Depth := depth;
  stats.Sample.Beta := beta;
  stats.Sample.NullScore := nullScore;
  stats.Sample.Score := score;
  stats.Sample.Best := move;
  stats.Sample.Path.Count := ply;
  System.Move(state.Path.Moves[0], stats.Sample.Path.Moves[0], ply * SizeOf(integer));
end;

function Search(var board: TBoard; depth, ply, alpha, beta: integer;
  var state: TAdvancedState; cut: boolean): integer;
var outcome: TAtomicOutcome; moves, oldQuiet, oldCaptures: TMoveList;
    count, i, j, move, value, searched, bestMove, originalAlpha, bonus,
    alphaMove, quietCount, captureCount, counterMove, reduction: integer;
    inCheck, quiescence, reduceMove, improving: boolean; undo: TAtomicUndo; previousHistoryHash: QWord;
    repetitionKey: Int64; scope: TAtomicMoveScope;
    defend, hasWin, measureLMR, checkWin, rfpCandidate, nullCut: boolean;
    win, hashMove, orderingMove, nullScore, lmpLimit, extendMove: integer;
    fpGap, fpMargin, ordinal, probScore, probMove, strong: integer;
    probCandidate: boolean;
    lateCandidate, fpCandidate, quietImproving, deltaEligible, deltaAudit: boolean;
begin
  if state.PV <> nil then state.PV^.Lines[ply].Count := 0;
  if ((state.NodeLimit > 0) and (state.Nodes >= state.NodeLimit)) or
     (Assigned(state.Stop) and state.Stop(state.StopContext)) then
  begin
    state.Aborted := true;
    Exit(0);
  end;
  Inc(state.Nodes);
  if (state.PV <> nil) and (ply > state.PV^.SelDepth) then state.PV^.SelDepth := ply;
  quiescence := depth <= 0;
  if quiescence and (state.Stats <> nil) then Inc(state.Stats^.QNodes);
  inCheck := AtomicInCheck(board.SideToMove, board);
  scope := amsLegal;
  if not inCheck and (ply <> state.ExcludedPly) then
  begin
    if not quiescence then scope := amsDeferredQuiets
    else if state.UseQuiescence then scope := amsTactical;
  end;
  outcome := AtomicSearchOutcome(board, true, Slice(state.History, state.HistoryLength),
    moves, count, repetitionKey, scope
{$IFDEF ATOMIC_P10_TWOFOLD}
    , state.RootIndex
{$ENDIF}
    );
  if outcome <> aoOngoing then
  begin
    if ply = state.NullPly then state.NullTerminal := true;
    Exit(ScoreOutcome(outcome, ply));
  end;
  if ply >= AtomicSearchMaxPly then
  begin
    // At the hard stack limit an unresolved check cannot use stand pat.
    if state.UseQuiescence and inCheck then Exit(0);
    Exit(StaticScore(board, ply, state));
  end;
  if ply = state.ExcludedPly then
  begin
    // Outcome was tested with ALL legal moves. No remaining defence
    // after exclusion is a fail-low, never stalemate or checkmate.
    for i := 0 to count - 1 do
      if moves[i].move = state.ExcludedMove then
      begin
        Dec(count);
        moves[i] := moves[count];
        Break;
      end;
    if count = 0 then
    begin
      state.OnlyMove := true;
      Exit(alpha);
    end;
  end;
  // Booot uSearch: bound the main search by the distance from the root.
  // Terminal outcomes (including draws) take priority. Never cache a
  // window closed here as an exact score, or invent a continuation.
  if not quiescence and (state.UseMatePruning or (state.MateStats <> nil)) then
  begin
    if state.MateStats <> nil then
    begin
      if beta <= -AtomicMateScore + ply then Inc(state.MateStats^.LowerCuts)
      else if alpha >= AtomicMateScore - ply then Inc(state.MateStats^.UpperCuts);
    end;
    if state.UseMatePruning then
    begin
      if alpha < -AtomicMateScore + ply then alpha := -AtomicMateScore + ply;
      if beta > AtomicMateScore - ply then beta := AtomicMateScore - ply;
      if alpha >= beta then Exit(alpha);
    end;
  end;
  // All scopes validate every capture, including EP. A capture of the
  // enemy king's neighbour wins in one ply, even while in direct check.
  measureLMR := (depth >= 3) and state.UseLMR and
    ((abLMR in state.BlastOptions) or (state.Stats <> nil));
  hasWin := false;
  checkWin := (abWin in state.BlastOptions) or (quiescence and state.UseQuiescence and
    (abQ in state.BlastOptions));
  if checkWin or measureLMR then
    hasWin := AtomicWinningCaptureInList(board, moves, count, win);
  if hasWin and checkWin then
  begin
    if state.Stats <> nil then Inc(state.Stats^.Wins);
    if state.PV <> nil then
    begin
      state.PV^.Lines[ply].Moves[0] := win;
      state.PV^.Lines[ply].Count := 1;
      if state.PV^.SelDepth <= ply then state.PV^.SelDepth := ply + 1;
    end;
    Exit(AtomicMateScore - ply - 1);
  end;
  if (depth <= 0) and not state.UseQuiescence then
    Exit(StaticScore(board, ply, state));

{$IFDEF ATOMIC_AUDIT_COUNTERS}
  AuditProbe(board, depth, ply, alpha, beta, state);
{$ENDIF}
  if ProbeScore(board, depth, ply, alpha, beta, state, value) then Exit(value);
  if (state.Shared <> nil) and ProbeSharedScore(board, depth, alpha, beta, state, value) then
    Exit(value);
  originalAlpha := alpha;

  improving := true;
  lmpLimit := 0;
  fpGap := 0;
  quietImproving := false;
  rfpCandidate := false;
  if not quiescence then hashMove := TableMove(board, state.MoveTable);
  if ((state.Correction <> nil) or state.UseBoootImproving or state.UseRFP or (state.RFPStats <> nil) or
{$IFDEF ATOMIC_P01_QUIET}
      state.QuietPruning) and not quiescence then
{$ELSE}
      (state.QuietPruning and (depth >= 2))) and not quiescence then
{$ENDIF}
  begin
    // Match Booot's -infinity sentinel for an ancestor in check. Evaluations
    // are always from the side to move; ply-2 is the same side.
    state.StaticEvaluations[ply] := -AtomicMateScore - 1;
    if not inCheck then
      state.StaticEvaluations[ply] := StaticScore(board, ply, state);
    if state.UseBoootImproving then
      improving := (ply >= 2) and (state.StaticEvaluations[ply] > state.StaticEvaluations[ply - 2]);
    if not inCheck and (state.UseRFP or (state.RFPStats <> nil)) then
      rfpCandidate := ReverseFutilityCandidate(board, moves, count, hashMove, depth, ply, alpha, beta, state);
    if rfpCandidate then
    begin
{$IFDEF ATOMIC_P01_RFP}
      if (state.RFPStats <> nil) and (depth <= AtomicRFPMaxDepth) then
        Inc(state.RFPStats^.ByDepth[depth].Candidates);
{$ELSE}
      if state.RFPStats <> nil then Inc(state.RFPStats^.ByDepth[depth].Candidates);
{$ENDIF}
      if state.UseRFP then Exit(state.StaticEvaluations[ply]);
    end;
  end;
  nullCut := false;
  if (state.Probe <> nil) and (depth >= 3) and not inCheck then
  begin
{$IFDEF ATOMIC_P13_NULL}
    nullCut := TryNullMove(board, moves, count, depth, ply, alpha, beta, state, nullScore, cut);
{$ELSE}
    nullCut := TryNullMove(board, moves, count, depth, ply, alpha, beta, state, nullScore);
{$ENDIF}
    if state.Aborted then Exit(0);
    if nullCut and state.UseNMP then Exit(nullScore);
  end;
  probCandidate := false;
  if (state.CaptureProbe <> nil) and (depth >= AtomicProbCutDepth) and not inCheck then
  begin
    probCandidate := TryProbCut(board, moves, count, hashMove, depth, ply,
      alpha, beta, cut, state, probScore, probMove);
    if state.Aborted then Exit(0);
    if probCandidate and (state.ProbCut^.Mode = lmOn) then
    begin
      // The confirmation searched D-4 after the capture. Store only a
      // lower bound at D-3, never a full-depth exact score.
      StoreTableMove(board, probMove, state.MoveTable);
      StoreScore(board, depth - AtomicProbCutReduction + 1, ply,
        alpha, beta, probScore, state);
      Exit(probScore);
    end;
  end;
  // Earlier TT and null probes use the requested depth. Move pruning,
  // LMR, history updates and StoreScore use the depth actually searched.
  if (state.IIR <> nil) and (depth >= 3) and (hashMove = 0) then
    InternalReduction(board, moves, count, alpha, beta, inCheck, cut, depth, state.IIR^);
  // At depth one the tactical guard already generates the replies
  // needed by qsearch. Keep those moves and their exact stand-pat test.
{$IFDEF ATOMIC_P01_QUIET}
  if state.QuietPruning and (depth >= 1) and not inCheck then
{$ELSE}
  if state.QuietPruning and (depth >= 2) and not inCheck then
{$ENDIF}
    QuietPruningLimits(board, moves, count, depth, ply, alpha, beta, state,
      lmpLimit, fpGap, quietImproving);
  counterMove := 0;
  if (state.CounterMoves <> nil) and (ply > 0) and not inCheck and not quiescence then
    counterMove := AtomicCounterMove(state.CounterMoves^, state.Contexts[ply - 1]);
  Result := -AtomicMateScore - 1;
  // One extra defensive turn per quiescence path. Search all legal replies
  // (including counter-wins and draws) without treating the threat as check.
  deltaEligible := false;
  defend := (scope = amsTactical) and (abQ in state.BlastOptions) and
    not state.DefenceUsed and AtomicUnderBlastThreat(board);
  if defend then
  begin
    count := AtomicLegalMoves(board, moves);
    if state.Stats <> nil then Inc(state.Stats^.QDefences);
    state.DefenceUsed := true;
  end
  else if quiescence and not inCheck then
  begin
    Result := StaticScore(board, ply, state);
{$IFDEF ATOMIC_AUDIT_COUNTERS}
    if Result >= beta then Inc(AuditCounter[3]);
{$ENDIF}
    if Result >= beta then Exit;
    if Result > alpha then alpha := Result;
    if (state.Delta <> nil) and DeltaNode(board, moves, count, Result, alpha, beta) then
    begin
      deltaEligible := true;
      state.StaticEvaluations[ply] := Result;
    end;
  end;

  if quiescence then hashMove := TableMove(board, state.MoveTable);
  // A foreign move can only reorder the generated list. All pruning and
  // singular tests still see the private hashMove. Scratch probes have no SMP.
  orderingMove := hashMove;
  if (state.SMP <> nil) and (hashMove = 0) and (depth >= SMPHintDepth) then
  begin
    orderingMove := state.SMP^.Hints.Suggest(board.Key, state.SMP^.Index);
    if orderingMove <> 0 then Inc(state.SMP^.Hits);
  end;
  if state.UseBoootOrdering then
    AtomicPhasedOrderMoves(board, moves, count, orderingMove,
      state.CaptureVictimWeight, ply, state.QuietHistory, state.KillerMoves, inCheck,
      state.Continuation, @state.Contexts, counterMove, state.CaptureHistory)
  else
    OrderMoves(board, moves, count, orderingMove, state.CaptureVictimWeight,
      ply, state.QuietHistory, state.KillerMoves, state.Continuation, @state.Contexts, inCheck, counterMove, state.CaptureHistory);
  extendMove := 0;
  if (state.Exclusion <> nil) and (depth >= AtomicSingularDepth) and
     (state.SingularLeft or (state.Singular^.Mode = lmAudit)) then
  begin
    if SingularMove(board, moves, count, hashMove, depth, ply, state) then
      extendMove := hashMove;
    if state.Aborted then Exit(0);
  end;
  // A synthetic pass establishes a repetition barrier. Do not record
  // its position even within the isolated subtree.
  previousHistoryHash := state.HistoryHash;
  if ply <> state.NullPly then
  begin
    state.History[state.HistoryLength] := repetitionKey;
    state.HistoryHash := NextHistoryHash(ScoreHistoryHash(state, board.Rule50), repetitionKey);
    Inc(state.HistoryLength);
  end;
  searched := 0;
  ordinal := 0;
  bestMove := 0;
  alphaMove := 0;
  quietCount := 0;
  captureCount := 0;
  for i := 0 to count - 1 do
  begin
    move := moves[i].move;
    if state.TrackPath then state.Path.Moves[ply] := move;
    // Always search the first tactical move, even in a null window.
    deltaAudit := deltaEligible and (searched > 0) and DeltaCandidate(board, move, hashMove,
      state.Path.Moves[ply - 1]);
    if deltaAudit then
    begin
      Inc(state.Delta^.Candidates);
      if state.UseDelta then
      begin
        // Match FV's fail-soft estimate. The estimate never exceeds alpha.
        value := state.StaticEvaluations[ply] + AtomicDeltaMargin;
        if value > Result then Result := value;
        Continue;
      end;
    end;
{$IFDEF ATOMIC_P06_SEE}
    // Experimental and unsafe: a losing capture can still mate or give check.
    if quiescence and not inCheck and not defend and
{$IFDEF ATOMIC_P06_KEEPFIRST}
       (searched > 0) and (move <> hashMove) and
{$ENDIF}
       ((move and CapPromoFlag) = CaptureFlag) and (AtomicCaptureGain(move, board) < 0) then Continue;
{$ENDIF}
{$IFDEF ATOMIC_P23_SEECAPTURES}
    if not quiescence and (depth <= 4) and not inCheck and (searched > 0) and (move <> hashMove) and
       (beta = alpha + 1) and (Result > -AtomicMateScore + AtomicSearchMaxPly) and
       ((move and CapPromoFlag) = CaptureFlag) and
       (AtomicCaptureGain(move, board) < -83 * depth) then Continue;
{$ENDIF}
    if (state.Continuation <> nil) or (state.CounterMoves <> nil) then
      AtomicRecordMoveContext(state.Contexts[ply], board, move, inCheck);
    AtomicMakeMove(move, board, undo);
    // A quiet move cannot explode either king. Check the moving king
    // before counting this move for LMR or updating any accumulator.
    if (scope = amsDeferredQuiets) and ((move and CapPromoFlag) = 0) and
       AtomicInCheck(undo.SideToMove, board) then
    begin
      AtomicUnmakeMove(board, undo);
      Continue;
    end;
    lateCandidate := false;
    fpCandidate := false;
    if (lmpLimit > 0) or (fpGap > 0) then
    begin
      // Original Booot increments the ordinal before selective pruning.
      // Keep searched separate for the first move, LMR and history.
      Inc(ordinal);
      if (searched > 0) and (Result > -AtomicMateScore + AtomicSearchMaxPly) and
         ((move and CapPromoFlag) = 0) then
      begin
        lateCandidate := (lmpLimit > 0) and (searched >= lmpLimit);
        if fpGap > 0 then
        begin
          fpMargin := AtomicBoootFutilityMargin(depth, ordinal, quietImproving);
          fpCandidate := (fpMargin > 0) and (fpMargin <= fpGap);
        end;
        if lateCandidate or fpCandidate then
        begin
          if not CanPruneQuiet(board, move, hashMove, counterMove, ply, state) then
          begin
            lateCandidate := false;
            fpCandidate := false;
          end
          else if (lateCandidate and state.UseLMP) or (fpCandidate and state.UseFP) then
          begin
            // Attribute overlapping cuts once. An audit needs a real search.
            if lateCandidate and state.UseLMP then Inc(state.LMP^.Candidates)
            else Inc(state.FP^.Candidates);
            AtomicUnmakeMove(board, undo);
            Continue;
          end
          else
          begin
            if lateCandidate then Inc(state.LMP^.Candidates);
            if fpCandidate then Inc(state.FP^.Candidates);
          end;
        end;
      end;
    end;
    // Keep only searched moves in the prefix used for history penalties.
    if searched <> i then moves[searched].move := move;
    if state.CounterMoves <> nil then
      AtomicFinalizeCounterContext(state.Contexts[ply], board);
    if state.Net <> nil then
      AtomicNNUpdateDeltas(state.Net^, undo, state.Accumulators[ply], state.Accumulators[ply + 1]);
    // Restrict LMR to later quiet moves at non-PV nodes, away from mate scores.
    // A checking move is tactical in Atomic even when it does not capture.
    reduceMove := state.UseLMR and state.UsePVS and not inCheck and
      (depth >= 3) and
{$IFDEF ATOMIC_P02_SECOND}
      (searched >= 1) and
{$ELSE}
      (searched >= 3) and
{$ENDIF}
      ((move and CapPromoFlag) = 0) and
{$IFDEF ATOMIC_P02_PV}
      (alpha > -AtomicMateScore + AtomicSearchMaxPly);
{$ELSE}
      (beta = alpha + 1) and (alpha > -AtomicMateScore + AtomicSearchMaxPly) and
      (beta < AtomicMateScore - AtomicSearchMaxPly);
{$ENDIF}
    if reduceMove and AtomicInCheck(board.SideToMove, board) then
    begin
      reduceMove := false;
      if state.LMRStats <> nil then Inc(state.LMRStats^.ChecksExcluded);
    end;
    reduction := 0;
    if reduceMove then
    begin
      if state.UseBoootLMR then reduction := AtomicBoootLMRReduction(depth, searched + 1, improving)
      else reduction := 1;
{$IFDEF ATOMIC_P02_PV}
      if beta > alpha + 1 then Dec(reduction);
{$ENDIF}
{$IFDEF ATOMIC_P02_CUT}
      if cut and (beta = alpha + 1) then Inc(reduction);
{$ENDIF}
      if reduction > depth - 2 then reduction := depth - 2;
      reduceMove := reduction > 0;
    end;
    if reduceMove and measureLMR then
    begin
      if state.Stats <> nil then Inc(state.Stats^.LMRCandidates);
      // The move is already made. A newly opened line can be as decisive
      // as an attack by the piece that moved.
      if not hasWin and AtomicUnderBlastThreat(board) then
      begin
        if state.Stats <> nil then Inc(state.Stats^.LMRThreats);
        if abLMR in state.BlastOptions then reduceMove := false;
      end;
    end;
    if move = extendMove then
    begin
      // Only the first (TT) move qualifies. Grant one extra ply at
      // most per path and restore the budget even on interruption.
      Inc(state.Singular^.Extended);
      state.SingularLeft := false;
      value := -Search(board, depth, ply + 1, -beta, -alpha, state,
        (beta = alpha + 1) and not cut);
      state.SingularLeft := true;
    end
    else if state.UsePVS and not quiescence and (searched > 0) then
    begin
      if reduceMove then
      begin
        if state.LMRStats <> nil then
        begin
          Inc(state.LMRStats^.Reduced);
          if state.UseBoootImproving and not improving then Inc(state.LMRStats^.NonImprovingReduced);
          Inc(state.LMRStats^.TotalReduction, reduction);
          if reduction > state.LMRStats^.MaxReduction then state.LMRStats^.MaxReduction := reduction;
        end;
        value := -Search(board, depth - 1 - reduction, ply + 1, -alpha - 1, -alpha, state, true);
        if not state.Aborted and (value > alpha) then
        begin
          if state.LMRStats <> nil then Inc(state.LMRStats^.Researched);
          value := -Search(board, depth - 1, ply + 1, -alpha - 1, -alpha, state, not cut);
        end;
      end
      else value := -Search(board, depth - 1, ply + 1, -alpha - 1, -alpha, state, not cut);
      if not state.Aborted and (value > alpha) and (value < beta) then
        value := -Search(board, depth - 1, ply + 1, -beta, -alpha, state, false);
    end
    else
      // As in Booot, a first PV child starts a new PV. At a scout
      // node the expected cut alternates on a full-depth descent.
      value := -Search(board, depth - 1, ply + 1, -beta, -alpha, state,
        (beta = alpha + 1) and not cut);
    AtomicUnmakeMove(board, undo);
    if state.Aborted then Break;
    Inc(searched);
    if deltaAudit then
      AuditPrunedMove(state.Delta^, state, ply, depth, i + 1, AtomicDeltaMargin, beta, value);
    if lateCandidate then
      AuditPrunedMove(state.LMP^, state, ply, depth, searched, lmpLimit, beta, value);
    if fpCandidate then
      AuditPrunedMove(state.FP^, state, ply, depth, ordinal, fpMargin, beta, value);
    if value > Result then begin Result := value; bestMove := move; end;
    if value > alpha then
    begin
      // A null-window result cannot lie strictly between alpha and beta.
      // PVS has already repeated an in-window improvement at full depth.
      if (state.PV <> nil) and (value < beta) then AtomicExtendPV(state.PV^, ply, move);
      alpha := value;
      alphaMove := move;
    end;
    if alpha >= beta then
    begin
{$IFDEF ATOMIC_AUDIT_COUNTERS}
      if not quiescence and (state.MoveTable <> nil) then
      begin
        Inc(AuditCounter[30]);
        if searched = 1 then Inc(AuditCounter[31])
        else if searched <= 3 then Inc(AuditCounter[32])
        else if searched <= 8 then Inc(AuditCounter[33])
        else Inc(AuditCounter[34]);
      end;
{$ENDIF}
      // Conservative first experiment: learn from searched quiet cutoffs.
      // Original Booot also records quiet best moves and TT cutoffs.
      if (state.CounterMoves <> nil) and (ply > 0) and not quiescence and
         ((move and CapPromoFlag) = 0) then
        AtomicRememberCounterMove(state.CounterMoves^, state.Contexts[ply - 1], move);
      if (state.KillerMoves <> nil) and not quiescence and ((move and CapPromoFlag) = 0) and
         (state.KillerMoves^[ply, 0] <> move) then
      begin
        state.KillerMoves^[ply, 1] := state.KillerMoves^[ply, 0];
        state.KillerMoves^[ply, 0] := move;
      end;
      if (state.QuietHistory <> nil) and not quiescence and ((move and CapPromoFlag) = 0) then
      begin
        bonus := depth * depth * 16;
        if bonus > 1024 then bonus := 1024;
        UpdateQuietHistory(state.QuietHistory^, board, move, bonus);
        for j := 0 to searched - 2 do
          if (moves[j].move and CapPromoFlag) = 0 then
            UpdateQuietHistory(state.QuietHistory^, board, moves[j].move, -bonus);
      end;
      if (state.Continuation <> nil) and not state.UseBoootContinuationUpdates and not quiescence and
         (((move and CapPromoFlag) = 0) or
          (state.UseContinuationCapturePenalty and ((move and CaptureFlag) <> 0))) then
      begin
        if state.UseBoootContinuationBonus then bonus := AtomicBoootContinuationBonus(depth)
        else
        begin
          bonus := depth * depth * 16;
          if bonus > 1024 then bonus := 1024;
        end;
        if (move and CapPromoFlag) = 0 then
          AtomicContinuationUpdate(state.Continuation^, state.Contexts, ply,
            board.Pos[move and 63], (move shr 6) and 63, bonus);
        for j := 0 to searched - 2 do
          if (moves[j].move and CapPromoFlag) = 0 then
            AtomicContinuationUpdate(state.Continuation^, state.Contexts, ply,
              board.Pos[moves[j].move and 63], (moves[j].move shr 6) and 63, -bonus);
      end;
      Break;
    end;
    // Like the original OldMoves list, retain a quiet move only if it was
    // not the alpha-improving move when it was searched. Promotions remain
    // tactical here under the existing Atomic classification.
    if (state.Continuation <> nil) and state.UseBoootContinuationUpdates and
       not quiescence and (move <> alphaMove) and ((move and CapPromoFlag) = 0) then
    begin
      oldQuiet[quietCount].move := move;
      Inc(quietCount);
    end;
    if (state.CaptureHistory <> nil) and not quiescence and
       (move <> alphaMove) and ((move and CaptureFlag) <> 0) then
    begin
      oldCaptures[captureCount].move := move;
      Inc(captureCount);
    end;
  end;
  if ply <> state.NullPly then Dec(state.HistoryLength);
  if defend then state.DefenceUsed := false;
  state.HistoryHash := previousHistoryHash;
  if not state.Aborted then
  begin
    if probCandidate then
      VerifyProbCut(state.ProbCut^, state, depth, ply, beta, probScore, Result, probMove);
    if nullCut then
      VerifyNullMove(state.NMP^, state, depth, ply, beta, nullScore, Result, bestMove);
    if rfpCandidate and (state.RFPStats <> nil)
{$IFDEF ATOMIC_P01_RFP}
      and (depth <= AtomicRFPMaxDepth)
{$ENDIF}
      then
      VerifyReverseFutility(state.RFPStats^.ByDepth[depth], state, ply, beta, Result, bestMove);
    if (state.CaptureHistory <> nil) and not quiescence and (alphaMove <> 0) then
      AtomicBoootUpdateCaptures(state.CaptureHistory^, board, alphaMove,
        depth, Result - beta, oldCaptures, captureCount);
    if (state.Continuation <> nil) and state.UseBoootContinuationUpdates and
       not quiescence and (alphaMove <> 0) then
      AtomicBoootUpdateContinuations(state.Continuation^, state.Contexts, ply,
        board, alphaMove, depth, Result - beta, oldQuiet, quietCount,
        state.UseBoootContinuationBonus);
    if (state.Correction <> nil) and not quiescence and not inCheck and
       ((state.Endgames = egOff) or (AtomicSpecialCases(board, state.Endgames, strong) = aeNone)) then
      AtomicLearnCorrection(board, state.Correction^, depth, bestMove, Result,
        state.StaticEvaluations[ply], originalAlpha, beta);
    // Booot Search/FV and HashSave: on fail-low preserve a previous
    // move for this key. StoreScore still writes the upper bound and
    // clears any unrelated move when it replaces a different key.
    if (state.MoveTable <> nil) and state.MoveTable^.BoootTTMove then
{$IFDEF ATOMIC_P09_QS}
    begin
      // A quiescence move may update its own entry, never evict another one.
      if not quiescence or (AtomicTTFindIndex(state.MoveTable, board.Key) >= 0) then
        StoreTableMove(board, alphaMove, state.MoveTable);
    end
{$ELSE}
      StoreTableMove(board, alphaMove, state.MoveTable)
{$ENDIF}
    else
      StoreTableMove(board, bestMove, state.MoveTable);
    StoreScore(board, depth, ply, originalAlpha, beta, Result, state);
    if (state.SMP <> nil) and (depth >= SMPHintDepth) and (alphaMove <> 0) then
      if state.SMP^.Hints.Publish(board.Key, alphaMove, depth, state.SMP^.Index) then
        Inc(state.SMP^.Writes);
  end;
end;

function AtomicAdvancedSearch(var board: TBoard; depth: integer; nodeLimit: Int64;
  const previousKeys: array of Int64; evaluator: TAtomicEvaluator; context: Pointer;
  const net: PAtomicNetwork; stop: TAtomicSearchStop; stopContext: Pointer;
  restrictRoot: boolean; const allowedMoves: array of integer;
  useQuiescence, usePVS: boolean; moveTable: PAtomicMoveTable;
  captureVictimWeight, rootAlpha: integer; useLMR: boolean;
  lmrStats: PAtomicLMRStats; useQuietHistory: boolean;
  quietHistory: PAtomicQuietHistory; useKillerMoves: boolean;
  killerMoves: PAtomicKillerMoves; useBoootOrdering: boolean;
  continuation: PAtomicContinuationHistory; useBoootContinuationBonus,
  useContinuationCapturePenalty, useBoootContinuationUpdates: boolean;
  counterMoves: PAtomicCounterMoves; captureHistory: PAtomicCaptureHistory;
  useRootCaptureHistory: boolean; rootBeta: integer; useBoootLMR, useBoootImproving: boolean;
  pv: PAtomicPVTable; blast: PAtomicBlastConfig;
  matePruning: PAtomicMatePruning; rfp: PAtomicRFP; nmp: PAtomicNMP; lmp: PAtomicLMP;
  fp, delta: PAtomicMovePruning; onRootResearch: TAtomicRootResearch;
  iir: PAtomicIIR; singular: PAtomicSingular;
  correction: PAtomicCorrection; probCut: PAtomicProbCut;
  rootCosts: PAtomicRootCosts; smp: PSMPContext; shared: TAtomicSharedTT;
  endgames: TAtomicEndgameMode): TAtomicSearchResult;
var scratch: array of TAdvancedState;
    state: TAdvancedState; outcome: TAtomicOutcome; moves, oldCaptures: TMoveList;
    count, i, j, kept, value, alpha, searched, alphaMove, captureCount, rootMove: integer;
    repetitionKey, beforeMove: Int64;
    undo: TAtomicUndo; allowed, needNull, needExclusion, needProbCut, applyProbCut: boolean;
{$IFDEF ATOMIC_P02_ROOT}
    rootReduction: integer;
{$ENDIF}
begin
  FillChar(Result, SizeOf(Result), 0);
  FillChar(state, SizeOf(state), 0);
  if rootCosts <> nil then rootCosts^ := nil;
  state.PV := pv;
  if blast <> nil then
  begin
    state.BlastOptions := blast^.Options;
    if blast^.Measure then state.Stats := blast;
  end;
  if pv <> nil then begin pv^.Lines[0].Count := 0; pv^.SelDepth := 0; end;
  if lmrStats <> nil then FillChar(lmrStats^, SizeOf(lmrStats^), 0);
  if (depth < 1) or (depth > AtomicSearchMaxPly) or
     (Length(previousKeys) + AtomicSearchMaxPly + 1 > AtomicSearchMaxHistory) or
     ((net = nil) and not Assigned(evaluator)) then Exit;
  state.NodeLimit := nodeLimit;
  state.Evaluator := evaluator;
  state.Context := context;
  state.Net := net;
  if net <> nil then state.Endgames := endgames;
  // No correction in callbacks, synthetic null or singular exclusion trees.
  if (net <> nil) and useQuiescence then state.Correction := correction;
  state.Stop := stop;
  state.StopContext := stopContext;
  if matePruning <> nil then
  begin
    state.UseMatePruning := matePruning^.Enabled;
    if matePruning^.Measure then state.MateStats := matePruning;
  end;
  // Only the immutable NNUE can be sampled at extra nodes. A caller's
  // evaluation callback may be stateful.
  if (rfp <> nil) and (net <> nil) then
  begin
    state.UseRFP := rfp^.Enabled;
    if rfp^.Measure then state.RFPStats := rfp;
  end;
  if (singular <> nil) and (singular^.Mode <> lmOff) and
     (moveTable <> nil) and (net <> nil) and usePVS and useQuiescence then
  begin
    state.Singular := singular;
    state.SingularLeft := singular^.Mode = lmOn;
  end;
  if (nmp <> nil) and (nmp^.Mode <> nmOff) and (net <> nil) then
  begin
    state.UseNMP := nmp^.Mode = nmOn;
    state.NMP := nmp;
  end;
  if (probCut <> nil) and (probCut^.Mode <> lmOff) and (net <> nil) and
     usePVS and useQuiescence then state.ProbCut := probCut;
  applyProbCut := (state.ProbCut <> nil) and (state.ProbCut^.Mode = lmOn);
  needProbCut := (state.ProbCut <> nil) and (depth > AtomicProbCutDepth);
  // Auxiliary searches are sequential and never nest. Use
  // separate zeroed states so null barriers cannot leak into exclusions.
  needNull := (state.NMP <> nil) and (depth >= 4);
  needExclusion := (state.Singular <> nil) and (depth > AtomicSingularDepth);
  if needNull or needExclusion or needProbCut then
  begin
    SetLength(scratch, Ord(needNull) + Ord(needExclusion) + Ord(needProbCut));
    for i := 0 to High(scratch) do
    begin
      scratch[i].Net := net;
      scratch[i].Endgames := state.Endgames;
      scratch[i].NodeLimit := nodeLimit;
      scratch[i].Stop := stop;
      scratch[i].StopContext := stopContext;
      scratch[i].UseQuiescence := useQuiescence;
      scratch[i].UseBoootOrdering := useBoootOrdering;
      scratch[i].BlastOptions := state.BlastOptions;
    end;
    if needNull then state.Probe := @scratch[0];
    if needProbCut then state.CaptureProbe := @scratch[Ord(needNull)];
    if needExclusion then state.Exclusion := @scratch[High(scratch)];
  end;
  if (lmp <> nil) and (lmp^.Mode <> lmOff) and (net <> nil) then
  begin
    state.LMP := lmp;
    state.UseLMP := lmp^.Mode = lmOn;
  end;
  if (fp <> nil) and (fp^.Mode <> lmOff) and (net <> nil) then
  begin
    state.FP := fp;
    state.UseFP := fp^.Mode = lmOn;
  end;
  if (delta <> nil) and (delta^.Mode <> lmOff) and (net <> nil) and useQuiescence then
  begin
    state.Delta := delta;
    state.UseDelta := delta^.Mode = lmOn;
  end;
  if (iir <> nil) and (iir^.Mode <> lmOff) and (moveTable <> nil) and
     (net <> nil) and usePVS and useQuiescence then
  begin
    state.IIR := iir;
    state.UseIIR := iir^.Mode = lmOn;
  end;
  state.QuietPruning := (state.LMP <> nil) or (state.FP <> nil);
  state.TrackPath := (needProbCut and not applyProbCut) or (state.Delta <> nil) or (state.RFPStats <> nil) or ((state.NMP <> nil) and (state.NMP^.Mode = nmAudit))
    or ((state.LMP <> nil) and (state.LMP^.Mode = lmAudit))
    or ((state.FP <> nil) and (state.FP^.Mode = lmAudit));
  state.UseQuiescence := useQuiescence;
  state.UsePVS := usePVS;
  state.UseLMR := useLMR and usePVS;
  state.UseBoootLMR := useBoootLMR and state.UseLMR;
  state.UseBoootImproving := useBoootImproving and state.UseBoootLMR;
  state.UseBoootOrdering := useBoootOrdering;
  state.Continuation := continuation;
  state.UseBoootContinuationBonus := (continuation <> nil) and useBoootContinuationBonus;
  state.UseContinuationCapturePenalty := (continuation <> nil) and useContinuationCapturePenalty;
  state.UseBoootContinuationUpdates := (continuation <> nil) and useBoootContinuationUpdates;
  state.CounterMoves := counterMoves;
  state.CaptureHistory := captureHistory;
  state.UseRootCaptureHistory := useRootCaptureHistory and (captureHistory <> nil);
  state.UseQuietHistory := useQuietHistory;
  if useQuietHistory then
  begin
    if quietHistory <> nil then state.QuietHistory := quietHistory
    else state.QuietHistory := @state.LocalQuietHistory;
  end;
  state.UseKillerMoves := useKillerMoves;
  if useKillerMoves then
  begin
    if killerMoves <> nil then state.KillerMoves := killerMoves
    else state.KillerMoves := @state.LocalKillerMoves;
  end;
  state.LMRStats := lmrStats;
  // UCI invalidates before freeing the network. Direct callers may also
  // reuse a table across networks, so bind it before the first root lookup.
  if (moveTable <> nil) and (net <> nil) and
     ((moveTable^.Network <> net) or (moveTable^.ProbCut <> applyProbCut) or
      (moveTable^.Corrected <> ((state.Correction <> nil) and state.Correction^.Apply))) then
  begin
    if moveTable^.Network <> nil then AtomicTTClear(moveTable);
    moveTable^.Network := net;
    moveTable^.ProbCut := applyProbCut;
    moveTable^.Corrected := (state.Correction <> nil) and state.Correction^.Apply;
  end;
  state.MoveTable := moveTable;
  state.SMP := smp;
  // Scratch searches and mutable correction histories cannot share scores.
  if (smp <> nil) and (shared <> nil) and (net <> nil) and (shared.FNet = net)
     and (moveTable <> nil) and not moveTable^.Corrected then state.Shared := shared;
  if captureVictimWeight < AtomicCaptureVictimWeightMin then captureVictimWeight := AtomicCaptureVictimWeightMin;
  if captureVictimWeight > AtomicCaptureVictimWeightMax then captureVictimWeight := AtomicCaptureVictimWeightMax;
  state.CaptureVictimWeight := captureVictimWeight;
  for i := 0 to High(scratch) do scratch[i].CaptureVictimWeight := captureVictimWeight;
  state.HistoryLength := Length(previousKeys);
{$IFDEF ATOMIC_P10_TWOFOLD}
  // Auxiliary searches keep the root index of the game. Null probes start
  // with an empty history, so this prototype sees fewer repetitions there.
  state.RootIndex := Length(previousKeys);
  for i := 0 to High(scratch) do scratch[i].RootIndex := Length(previousKeys);
{$ENDIF}
  state.ReversibleTT := (moveTable <> nil) and moveTable^.Reversible;
  state.HistoryHash := EmptyHistoryHash;
  for i := 0 to High(previousKeys) do
  begin
    state.History[i] := previousKeys[i];
    if not state.ReversibleTT or (state.HistoryLength - i <= board.Rule50) then
      state.HistoryHash := NextHistoryHash(state.HistoryHash, previousKeys[i]);
  end;
  outcome := AtomicSearchOutcome(board, true, previousKeys, moves, count, repetitionKey);
  Result.Outcome := outcome;
  if outcome <> aoOngoing then
  begin
    Result.Score := ScoreOutcome(outcome, 0);
    Result.Complete := true;
    Exit;
  end;
  if restrictRoot then
  begin
    kept := 0;
    for i := 0 to count - 1 do
    begin
      allowed := false;
      for j := 0 to High(allowedMoves) do
        if moves[i].move = allowedMoves[j] then begin allowed := true; Break; end;
      if allowed then begin moves[kept] := moves[i]; Inc(kept); end;
    end;
    count := kept;
    if count = 0 then begin Result.Complete := true; Exit; end;
  end;
  // Restrict first: a winning promotion excluded by searchmoves must not
  // displace the caller's chosen underpromotion or a parallel root group.
  if (abWin in state.BlastOptions) and AtomicWinningCaptureInList(board, moves, count, Result.Move) then
  begin
    if state.Stats <> nil then Inc(state.Stats^.Wins);
    Result.Score := AtomicMateScore - 1;
    Result.Complete := true;
    if pv <> nil then
    begin
      pv^.SelDepth := 1;
      Result.PV.Count := 1;
      Result.PV.Moves[0] := Result.Move;
    end;
    Exit;
  end;
  rootMove := TableMove(board, state.MoveTable);
  // Start helpers at different legal moves, without skipping any depth or
  // overriding a private TT suggestion. searchmoves has already been applied.
  if (smp <> nil) and (smp^.Index > 0) and (depth = 1) and (rootMove = 0) then
    rootMove := moves[smp^.Index mod count].move;
  if state.UseBoootOrdering then
    AtomicPhasedOrderMoves(board, moves, count, rootMove,
      state.CaptureVictimWeight, 0, state.QuietHistory, state.KillerMoves,
      AtomicInCheck(board.SideToMove, board), state.Continuation, @state.Contexts, 0, state.CaptureHistory)
  else
    OrderMoves(board, moves, count, rootMove, state.CaptureVictimWeight,
      0, state.QuietHistory, state.KillerMoves, state.Continuation, @state.Contexts,
      AtomicInCheck(board.SideToMove, board), 0, state.CaptureHistory);
  if net <> nil then AtomicNNRefresh(net^, board, state.Accumulators[0]);
  if state.UseBoootImproving or state.UseRFP or (state.RFPStats <> nil) or state.QuietPruning then
  begin
    state.StaticEvaluations[0] := -AtomicMateScore - 1;
    if not AtomicInCheck(board.SideToMove, board) then
      state.StaticEvaluations[0] := StaticScore(board, 0, state);
  end;
  Result.Move := moves[0].move;
  Result.Score := -AtomicMateScore - 1;
  state.History[state.HistoryLength] := repetitionKey;
  state.HistoryHash := NextHistoryHash(ScoreHistoryHash(state, board.Rule50), repetitionKey);
  Inc(state.HistoryLength);
  // Results at or outside the window are bounds, not exact scores.
  if rootAlpha < -AtomicMateScore - 1 then rootAlpha := -AtomicMateScore - 1;
  if rootAlpha > AtomicMateScore then rootAlpha := AtomicMateScore;
  if rootBeta > AtomicMateScore + 1 then rootBeta := AtomicMateScore + 1;
  if rootBeta <= rootAlpha then Exit;
  alpha := rootAlpha;
  searched := 0;
  alphaMove := 0;
  captureCount := 0;
  if rootCosts <> nil then SetLength(rootCosts^, count);
  for i := 0 to count - 1 do
  begin
    if rootCosts <> nil then beforeMove := state.Nodes;
    if (state.Continuation <> nil) or (state.CounterMoves <> nil) then
      AtomicRecordMoveContext(state.Contexts[0], board, moves[i].move,
        AtomicInCheck(board.SideToMove, board));
    if state.TrackPath then state.Path.Moves[0] := moves[i].move;
    AtomicMakeMove(moves[i].move, board, undo);
    if state.CounterMoves <> nil then
      AtomicFinalizeCounterContext(state.Contexts[0], board);
    if net <> nil then
      AtomicNNUpdateDeltas(net^, undo, state.Accumulators[0], state.Accumulators[1]);
    if usePVS and (searched > 0) then
    begin
{$IFDEF ATOMIC_P02_ROOT}
      // Booot RootSearch: reduce late quiet root moves, then verify any that
      // beats alpha at full depth. Checks and new blast threats are exempt.
      rootReduction := 0;
      if state.UseLMR and (depth >= 3) and (i > 2) and ((moves[i].move and CapPromoFlag) = 0) and
         (alpha > -AtomicMateScore + AtomicSearchMaxPly) and
         not AtomicInCheck(board.SideToMove, board) and not AtomicUnderBlastThreat(board) then
      begin
        rootReduction := AtomicBoootLMRReduction(depth, i + 1, true) - 1;
        if rootReduction > depth - 2 then rootReduction := depth - 2;
        if rootReduction < 0 then rootReduction := 0;
      end;
      value := alpha + 1;
      if rootReduction > 0 then
        value := -Search(board, depth - 1 - rootReduction, 1, -alpha - 1, -alpha, state, true);
      if not state.Aborted and (value > alpha) then
{$ENDIF}
      value := -Search(board, depth - 1, 1, -alpha - 1, -alpha, state, true);
      if not state.Aborted and (value > alpha) and (value < rootBeta) then
      begin
        // Booot RootSearch grants time to verify a new contender.
        if Assigned(onRootResearch) then onRootResearch();
        value := -Search(board, depth - 1, 1, -rootBeta, -alpha, state, false);
      end;
    end
    else value := -Search(board, depth - 1, 1, -rootBeta, -alpha, state, false);
    AtomicUnmakeMove(board, undo);
    if state.Aborted then Break;
    // Include a full PVS re-search in the price of this root move.
    if rootCosts <> nil then
    begin
      rootCosts^[searched].Move := moves[i].move;
      rootCosts^[searched].Nodes := state.Nodes - beforeMove;
    end;
    Inc(searched);
    if value > Result.Score then begin Result.Move := moves[i].move; Result.Score := value; end;
    if value > alpha then
    begin
      if (pv <> nil) and (value < rootBeta) then AtomicExtendPV(pv^, 0, moves[i].move);
      alpha := value;
      alphaMove := moves[i].move;
    end;
    if alpha >= rootBeta then Break;
    // As in Booot, keep captures that did not improve alpha when searched.
    if state.UseRootCaptureHistory and (moves[i].move <> alphaMove) and
       ((moves[i].move and CaptureFlag) <> 0) then
    begin
      oldCaptures[captureCount].move := moves[i].move;
      Inc(captureCount);
    end;
  end;
  if rootCosts <> nil then
    if state.Aborted then rootCosts^ := nil else SetLength(rootCosts^, searched);
  Result.Nodes := state.Nodes;
  Result.Complete := not state.Aborted;
  if Result.Complete and (pv <> nil) and (Result.Score > rootAlpha) and (Result.Score < rootBeta) then
    Result.PV := pv^.Lines[0];
  // Never update from an interrupted search or an upper-bound-only fail-low.
  if Result.Complete and state.UseRootCaptureHistory and (alphaMove <> 0) then
    AtomicBoootUpdateCaptures(state.CaptureHistory^, board, alphaMove, depth,
      Result.Score - rootBeta, oldCaptures, captureCount);
  if Result.Score = -AtomicMateScore - 1 then Result.Score := 0;
  if Result.Complete then StoreTableMove(board, Result.Move, state.MoveTable);
end;

procedure InitBoootLMR;
var depth, moveNumber: integer; factors: array[1..64] of real; r: real;
begin
  for depth := 1 to 64 do factors[depth] := 21 * Ln(depth);
  for depth := 1 to 64 do
    for moveNumber := 1 to 64 do
    begin
      r := factors[depth] * factors[moveNumber] + 250;
      BoootLMRTable[true, depth, moveNumber] := Trunc(r / 1000);
      r := r + r / 3;
      BoootLMRTable[false, depth, moveNumber] := Trunc(r / 1000);
    end;
end;

initialization
  InitBoootLMR;

end.
