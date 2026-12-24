// Included only in the disposable executable built by atomic_smp_tt_audit.py.
// One UCI go at a time. Never read a live worker's private TT.
type
  TShadowSlot = record
    Entry: TAtomicMoveEntry;
    Writer: integer;
  end;
  TShadowStats = record
    Probes, Foreign, HistoryReject, RuleReject, ConfigReject, DepthReject,
    MateReject, BoundReject, Candidates, Interrupted, Exact, Lower, Upper,
    Disagree, Different, Covered, EqualCovered, Deep, DeepDisagree, Mate,
    MateDisagree, MateDifferent, ShallowCovered, ShallowEqual, ShallowDifferent, Writes: Int64;
    Sample: shortstring;
  end;
  TShadowMark = record
    Active: boolean;
    Nodes, Covered, EqualCovered, ShallowCovered, ShallowEqual: Int64;
    Score, Beta, Depth, Writer, Bound: integer;
  end;
var
  ShadowSlots: array[0..65535] of TShadowSlot;
  ShadowLocks: array[0..63] of TRTLCriticalSection;
  ShadowStats: array[0..63] of TShadowStats;
  ShadowLockIndex: integer;

procedure ResetShadow;
begin
  FillChar(ShadowSlots, SizeOf(ShadowSlots), 0);
  FillChar(ShadowStats, SizeOf(ShadowStats), 0);
end;

procedure PublishShadow(const state: TAdvancedState; const entry: TAtomicMoveEntry);
var slot, stripe: integer;
begin
  if (state.SMP = nil) or state.MoveTable^.Corrected then Exit;
  slot := entry.Key and High(ShadowSlots);
  stripe := slot and High(ShadowLocks);
  EnterCriticalSection(ShadowLocks[stripe]);
  try
    ShadowSlots[slot].Entry := entry;
    ShadowSlots[slot].Writer := state.SMP^.Index;
  finally
    LeaveCriticalSection(ShadowLocks[stripe]);
  end;
  Inc(ShadowStats[state.SMP^.Index].Writes);
end;

// Called only after terminal checks, immediate wins and private TT cutoffs.
// Same network and options for all workers within one go. Ignore the PV,
// mutable corrections and near-draw clocks even at matching depth.
procedure ObserveShadow(const board: TBoard; const state: TAdvancedState;
  depth, ply, alpha, beta: integer; var mark: TShadowMark);
var slot, stripe, reader, value: integer; snapshot: TShadowSlot;
begin
  mark.Active := false;
  if (state.SMP = nil) or (depth <= 0) or (beta <> alpha + 1) or
     (board.Rule50 >= 90) or (state.Net = nil) or (state.MoveTable = nil) or
     state.MoveTable^.Corrected then Exit;
  reader := state.SMP^.Index;
  slot := board.Key and High(ShadowSlots);
  stripe := slot and High(ShadowLocks);
  EnterCriticalSection(ShadowLocks[stripe]);
  try
    snapshot := ShadowSlots[slot];
  finally
    LeaveCriticalSection(ShadowLocks[stripe]);
  end;
  with ShadowStats[reader] do
  begin
    Inc(Probes);
    if (snapshot.Entry.Bound = 0) or (snapshot.Writer = reader) or
       (snapshot.Entry.Key <> board.Key) then Exit;
    Inc(Foreign);
    if snapshot.Entry.Rule50 <> board.Rule50 then begin Inc(RuleReject); Exit; end;
    if snapshot.Entry.HistoryHash <> ScoreHistoryHash(state, board.Rule50) then
    begin Inc(HistoryReject); Exit; end;
    if not CompatibleScore(board, state, @snapshot.Entry) then
    begin Inc(ConfigReject); Exit; end;
    if snapshot.Entry.Depth <> depth then begin Inc(DepthReject); Exit; end;
    value := FromTableScore(snapshot.Entry.Score, ply);
    if (Abs(snapshot.Entry.Score) >= AtomicMateScore - AtomicSearchMaxPly) and
       (Abs(value) < AtomicMateScore - AtomicSearchMaxPly) then
    begin Inc(MateReject); Exit; end;
    if ((snapshot.Entry.Bound = 2) and (value < beta)) or
       ((snapshot.Entry.Bound = 3) and (value > alpha)) then
    begin Inc(BoundReject); Exit; end;
    Inc(Candidates);
    mark.Active := true;
    mark.Nodes := state.Nodes;
    mark.Covered := Covered;
    mark.EqualCovered := EqualCovered;
    mark.ShallowCovered := ShallowCovered;
    mark.ShallowEqual := ShallowEqual;
    mark.Score := value;
    mark.Beta := beta;
    mark.Depth := depth;
    mark.Writer := snapshot.Writer;
    mark.Bound := snapshot.Entry.Bound;
  end;
end;

// The local search ran unchanged. The probed node itself was already visited.
// Replace the nested count with the parent's subtree, never sum both.
procedure CheckShadow(const state: TAdvancedState; const mark: TShadowMark;
  key: Int64; ply, actual: integer);
var isMate: boolean;
begin
  with ShadowStats[state.SMP^.Index] do
  begin
    if state.Aborted then begin Inc(Interrupted); Exit; end;
    case mark.Bound of
      1: Inc(Exact);
      2: Inc(Lower);
      3: Inc(Upper);
    end;
    isMate := (Abs(mark.Score) >= AtomicMateScore - AtomicSearchMaxPly) or
              (Abs(actual) >= AtomicMateScore - AtomicSearchMaxPly);
    if isMate then Inc(Mate);
    if mark.Depth >= 3 then Inc(Deep);
    if mark.Score <> actual then
    begin
      Inc(Different);
      if isMate then Inc(MateDifferent);
      if mark.Depth <= 2 then Inc(ShallowDifferent);
    end;
    if (mark.Score >= mark.Beta) <> (actual >= mark.Beta) then
    begin
      Inc(Disagree);
      if isMate then Inc(MateDisagree);
      if mark.Depth >= 3 then Inc(DeepDisagree);
      if Sample = '' then
        Sample := ' key ' + IntToHex(key, 16) + ' ply ' + IntToStr(ply) +
          ' depth ' + IntToStr(mark.Depth) + ' writer ' + IntToStr(mark.Writer) +
          ' bound ' + IntToStr(mark.Bound) + ' beta ' + IntToStr(mark.Beta) +
          ' foreign ' + IntToStr(mark.Score) + ' local ' + IntToStr(actual);
      Exit;
    end;
    Covered := mark.Covered + (state.Nodes - mark.Nodes);
    if mark.Score = actual then
      EqualCovered := mark.EqualCovered + (state.Nodes - mark.Nodes);
    if mark.Depth <= 2 then
    begin
      ShallowCovered := mark.ShallowCovered + (state.Nodes - mark.Nodes);
      if mark.Score = actual then
        ShallowEqual := mark.ShallowEqual + (state.Nodes - mark.Nodes);
    end;
  end;
end;

function ShadowReport(id: integer): string;
begin
  with ShadowStats[id] do
    Result := 'info string shadow id ' + IntToStr(id) +
      ' probes ' + IntToStr(Probes) + ' foreign ' + IntToStr(Foreign) +
      ' rule ' + IntToStr(RuleReject) + ' history ' + IntToStr(HistoryReject) +
      ' config ' + IntToStr(ConfigReject) + ' depth ' + IntToStr(DepthReject) +
      ' mateband ' + IntToStr(MateReject) + ' bound ' + IntToStr(BoundReject) +
      ' candidates ' + IntToStr(Candidates) + ' interrupted ' + IntToStr(Interrupted) +
      ' exact ' + IntToStr(Exact) + ' lower ' + IntToStr(Lower) + ' upper ' + IntToStr(Upper) +
      ' disagree ' + IntToStr(Disagree) + ' different ' + IntToStr(Different) +
      ' covered ' + IntToStr(Covered) + ' equalcovered ' + IntToStr(EqualCovered) +
      ' deep ' + IntToStr(Deep) + ' deepdisagree ' + IntToStr(DeepDisagree) +
      ' mate ' + IntToStr(Mate) + ' matedisagree ' + IntToStr(MateDisagree) +
      ' matedifferent ' + IntToStr(MateDifferent) +
      ' shallowcovered ' + IntToStr(ShallowCovered) + ' shallowequal ' + IntToStr(ShallowEqual) +
      ' shallowdifferent ' + IntToStr(ShallowDifferent) +
      ' writes ' + IntToStr(Writes);
end;

function ShadowSample(id: integer): string;
begin
  Result := ShadowStats[id].Sample;
end;
