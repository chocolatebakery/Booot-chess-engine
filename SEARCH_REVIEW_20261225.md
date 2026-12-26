# Booot-Atomic search review, 25 December 2026

The [prototype follow-up](SEARCH_PROTOTYPES_20261225.md) covers the patches
received after this review, the corrected node counts, a reproducible TT
regression and both OpenBench builds. It supersedes the earlier open questions
about the missing patches and the identity of the missed mate.

Reviewed revision `f7892e1`, Gen01 v00, one thread, Windows x64.
The inputs were the independent audit dated 25 December, its text summary,
the Pascal sources, four local profiling runs and the additional experiments below.
The two external files describe the same work. Count them as one source.

## Decision

The large tree is reproducible. There are also substantial costs per node.
Prioritize exact NNUE acceleration and the original Booot root and PV
reductions. Develop a lighter tactical guard for pruning in parallel with
the regression suite. The current unguarded experiment misses a verified
mate. Keep the playing defaults, self-play protocol and training lineage
unchanged during this review.

The reported +301 Elo describes a particular prototype match. It cannot
be applied to the historical −293 Elo against MV-Stockfish. The opponents,
time controls, books, binaries and even the Booot baseline differ. In
particular, the historical KingWalk match preceded the IIR default change.

## Reproducibility

| Input | SHA-256 |
|---|---|
| Gen01 v00 | `d79ee2299cfe36e4414994c40df470a97da780eaab4e5aa31eb505e2e07af31c` |
| Booot-Atomic-Gen01-IIR.exe | `d1282db3a6d80c037e1833d249a34f728f8c3cdcd5a55c61f6132cea003b7613` |
| Local stockfish_20180203.exe | `7217e511f5346ff2485f2c53855710ae6f88ae37e6088988885937b1f455d12d` |

The local Stockfish executable reports Stockfish 9 64 Multi-Variant.
Its filename does not establish a source commit. The external author
reports a build of `10c795f` dated 28 February. Treat these as separate
references until their provenance is verified.

### The 24-position run at 16 MiB

The [local harness](tests/atomic_gen01_audit.py) starts a new process per
search and compares release, cost and TT builds. It checks each iteration,
including the score, node count and legal PV. The initial D6 run had one
release sample per case. D8 and both D10 runs had three. Both D10 runs
reproduced the same searches and TT records on all 24 cases.

| Depth | Nodes | Release NPS | Q nodes / nodes | Stand pat / Q nodes | First / move cuts | TT hits / probes | TT cuts / probes |
|---|---:|---:|---:|---:|---:|---:|---:|
| 6 | 681,029 | 697,057 | 78.57% | 70.63% | 79.35% | 45.40% | 18.89% |
| 8 | 4,292,342 | 767,411 | 74.90% | 69.29% | 87.29% | 53.62% | 19.04% |
| 10 A | 30,534,108 | 782,985 | 72.55% | 66.65% | 94.44% | 57.63% | 14.39% |
| 10 B | 30,534,108 | 791,655 | 72.55% | 66.65% | 94.44% | 57.63% | 14.39% |

NPS uses the sum of per-position median wall times from go to bestmove.
The first-move metric includes move cutoffs in quiescence. It excludes
stand pat, direct TT returns and nodes without a move cutoff. TT probes
count eligible positive-depth score lookups. A higher hit rate can coexist
with a lower fraction of accepted scores. Cold starts do not measure
persistent TT value across moves.

### One mate dominates the totals

`game_44` starts with actual game history. The board alone is
`k2rr3/1p3p2/2b1pn2/3P2pp/P7/1P2P1PP/8/2R1QRK1 w - - 2 23`.
Use the move sequence from [positions()](tests/atomic_search_cost.py)
to reproduce the history. Booot reports `e1a5`, mate in four, from D5
through D10. The D10 search alone consumes 18,930,194 nodes, 62.00%
of the entire set. The one-thread loop in [uAtomicUci](uAtomicUci.pas#L1502)
has a special early exit for an immediate win.

| D10 subset | Nodes | First / move cuts | TT cuts / probes | History-only veto / probes |
|---|---:|---:|---:|---:|
| All 24 | 30,534,108 | 94.44% | 14.39% | 20.75% |
| Other 23 | 11,603,914 | 77.72% | 26.55% | 3.41% |
| Original 16 FENs | 10,026,654 | 76.45% | 27.86% | 1.82% |

The median of the 24 individual first-cut rates is 81.26%. The one mate
accounts for 1,494,054 of 1,576,707 history-only vetoes. A high aggregate
veto rate on this set is weak evidence for discarding TT history.

**P-17 follow-up.** With only `MateDistancePruning=true`, D10 on
`game_44` fell to 1,378,518 nodes (−92.72%) with the same move and mate.
Total nodes fell to 12,982,432 (−57.48%). The other 23 cases had identical
final depth, score, node count and move. All 24 separate mate fixtures
retained their signed mate scores at D6. This is a useful candidate for a
mate-specific regression test. The aggregate saving must not be used as
a prediction of match speed. Keep forced mates in a separate reporting
group and retain them in correctness tests.

### Matching the external 16-position protocol

Fresh processes, 64 MiB, one thread, Atomic, embedded Gen01, defaults,
Stockfish Contempt 0. Both engines were asked for D11. The table uses
the last completed UCI line per depth for each of the
[16 FENs](tests/atomic_search_cost.fen). The Booot totals match every
row of the external appendix exactly.

| Depth | Booot local and external | MV local | MV external |
|---|---:|---:|---:|
| 7 | 1,198,976 | 69,069 | 75,280 |
| 8 | 2,634,156 | 108,303 | 124,423 |
| 9 | 5,292,185 | 269,694 | 279,878 |
| 10 | 10,024,159 | 595,692 | 604,421 |
| 11 | 18,700,029 | 1,436,523 | 1,118,440 |

At D11 the local node ratio is 13.02×. The external ratio is 16.72×.
The sum of locally reported D11 times was 24,654 ms versus 1,155 ms,
about 0.76 versus 1.24 million nodes/s in one pass. These are rough
observations. Different engines count nodes, selective depth, checks and
extensions differently. Compare tactical accuracy at matched time as well.

At D9, 64 MiB, the two instrumented copies agreed with the playing
executable on final nodes and best move for each FEN. Of 5,292,185 nodes,
4,011,108 were Q nodes (75.79%). Stand pat returned immediately in
2,819,496 (70.29% of all Q nodes). The external 81% needs its denominator
and counter location clarified. First-move cuts were 511,187 of 674,996
(75.73%). TT score cuts were 315,487 of 1,086,525 probes (29.04%).

## Selectivity and tactical safety

### P-01 and P-22. Reverse futility and quiet pruning

[ReverseFutilityCandidate](uAtomicSearchAdvanced.pas#L843) has a veto for
any legal capture or promotion, a two-piece material gate and a blast
threat test. The improving D1 margin can be zero. The quiet path at
[QuietPruningLimits](uAtomicSearchAdvanced.pas#L1189) and
[CanPruneQuiet](uAtomicSearchAdvanced.pas#L1224) pays for a tactical reply
list on selected legal children. It starts at D2. The UCI defaults have
RFP, FP and LMP off. These guards therefore constrain the experimental
alternatives. They are not three active costs paid at every baseline node.

I compiled isolated copies and changed one group of conditions at a time.
General cases use the 16 FENs at D9. Tactical cases use
[atomic_mate.fen](tests/atomic_mate.fen) at D6. One thread, 64 MiB,
Gen01, fresh game per case. The controls reproduced the external
guarded counts within two nodes. The external summary also lists
5,292,193 baseline nodes in P-01, eight above its own appendix.

| Configuration | General nodes | Saving vs default | D6 mate scores |
|---|---:|---:|---:|
| Default | 5,292,185 | — | 24/24 |
| Current LMP and FP together | 4,119,422 | 22.16% | unmeasured |
| Current RFP | 4,458,943 | 15.74% | 24/24 |
| RFP without capture/promotion veto | 2,749,579 | 48.04% | 23/24 |
| Also remove material gate | 2,746,445 | 48.10% | 23/24 |
| Also use D≤5 and 75/25 per ply | 1,568,278 | 70.37% | 23/24 |
| Also remove blast-threat veto | 1,358,117 | 74.34% | 23/24 |

The last row retains the quiet hash-move, en passant, rule-50, window,
mate and check safeguards. The external 911,792-node prototype has no
supplied patch here. Its precise conditions are unknown. There is little
incremental reason to remove the material gate on this sample (3,134
nodes). This result does not isolate a universal optimal margin.

**Regression g7_5.** Black to move in
`5k2/5Pr1/2p2R2/3p2p1/pP2p2p/P3P2P/2P5/4qB1K b - - 3 27`.
Current RFP finds mate in three from D5. An example PV is
`e1g3 f6g6 g7g6 b4b5 g3g2`. Removing the capture/promotion veto selects
`g7g6` at D5 through D8, +1218 cp at D6. Keeping only the promotion
veto still misses it. Keeping the capture veto alone restores the mate
on this case. A separate python-chess legal-reply search confirmed
`e1g3` forces a win within five plies, but not three, and `g7g6` does
not force one within five. This does not classify the long-term outcome
after `g7g6`. The external report did not identify its missed position.

Require zero new missed forced wins on the reference set at the agreed
depth before promotion. Measure false cutoffs by depth, score gap and
tactical class in shadow mode. A cutoff that changes a principal move or
hides mate deserves separate review. A global tolerated error rate is
unjustified without an independent tactical set. The 24 fixtures share
six game prefixes. Add held-out games and defensive positions.

The local Atomic-Stockfish copy offers another useful control. In
`src/search.cpp` lines 329–336 and 1769 it separately restricts capture
futility when a blast would remove adjacent non-pawns. This is a candidate
feature for classifying danger, not a direct replacement for Booot Statix.

### P-02. Preserve Booot's reduction logic

[Atomic root](uAtomicSearchAdvanced.pas#L2052) uses PVS without LMR.
[Internal LMR](uAtomicSearchAdvanced.pas#L1613) requires a null window,
three moves already searched, depth at least three, and a quiet non-check.
Improving defaults to true when the separate switch is disabled.
[Original root](uSearch.pas#L528) and [internal search](uSearch.pas#L993)
provide different reductions. The original also uses hash captures,
PV status, cut nodes, history and re-search adjustments. The external
prototype uses different constants in places. Its +59 Elo concerns that
bundle. The contribution of each change is unknown.

Start with root and PV eligibility using the Booot logarithmic table.
Count legal searched moves only. Keep the first move, checks, promotions,
evasion nodes and immediate blast threats protected. Require a full-depth
verification on an alpha improvement before accepting a new root leader.
Record reduced searches, re-searches, changed winners and missed mates.
A low re-search rate alone does not establish that reductions are safe.
Then evaluate improving, cut status and history on their own scale.

## Evaluation and move generation

### P-03. Exact inference first

[uAtomicNNUE](uAtomicNNUE.pas#L216) copies a 1 KiB accumulator, then
updates rows using AVX2 where available. [SCReLU](uAtomicNNUE.pas#L264)
is scalar. The two D10 profiles estimate 32.48–32.49% for evaluation
and 10.31–10.33% for updates. Generation is about 12% and validation
about 25%. The profiler samples one call in 67. These are approximate
shares of instrumented elapsed time, not exclusive hardware cycle counts.
Accelerating just the measured 32.5% has an ideal ceiling around 1.48×.
The externally reported 1.74× combines changes and a different machine.

I decoded the actual signed 16-bit weights. For each hidden unit, sum
the largest absolute input weights plus the absolute bias. The maximum
is 13,430 for 32 active features and 23,739 even for 64. Output weights
span −127 to +127. The largest clipped product is 255 × 127 = 32,385.
The absolute output sum is bounded by 925,579,365 including scaled bias.
Multiplication by 400 still requires 64-bit arithmetic. Preserve Pascal
signed division and exact clipping. Revalidate each new network.

First vectorize the output against the current 32-bit accumulator. Then
test a guarded 16-bit representation and fused deltas. Preserve a safe
32-bit scalar path for incompatible weights, non-AVX2 CPUs and test
networks. Include intermediate update bounds, multiple victims, castling,
promotion, EP, both perspectives and Win64 register preservation.
Compare raw sums, final scores, legal PVs and exact iteration nodes.
Measure speed without counters on Windows and Linux before a timed match.

### P-04, P-06 and P-16. Remove duplicated work without losing terminals

[Search](uAtomicSearchAdvanced.pas#L1333) calls
[AtomicSearchOutcome](uAtomicOutcome.pas#L193) before score lookup and
stand pat. The generated moves establish whether legal play exists,
normalize EP for repetition and supply immediate blast wins. Terminal
king loss can already exit before move generation. Quiet move validation
is already deferred in ordinary internal nodes. The full generation cost
is therefore not recoverable on every cutoff.

Keep king loss, checkmate, stalemate, immediate winning captures even
in check, draw precedence and legal EP keys exact. A stand-pat cutoff
without proof of a legal move can miss stalemate. At a claim threshold
checkmate must still take precedence. Start with a cheap legal witness,
reuse it and defer the rest. Compare against exhaustive legal generation.
Introduce TT changes in quiescence separately. Preserve negative-SEE
sacrifices and promotions until the tactical exceptions are tested.

At D10 there were 104,875,202 makes and 104,320,106 unmakes.
[CastleAllowed](uAtomicBoard.pas#L236) tests transit on a disposable board.
An unmatched aggregate count alone cannot diagnose board corruption.
Verify state at each actual undo. Reusing CheckersBB is safe only when
it describes the requested side and has been refreshed after null moves.

## TT, ordering and other findings

### P-05, P-09 and P-10. History is a real constraint

[CompatibleScore](uAtomicSearchAdvanced.pas#L523) uses a history signature
that also encodes endgame mode. Lookup by board key can still order moves.
With reversible TT enabled a zero halfmove clock resets the effective
signature. Dropping every history check also risks dropping the evaluation
mode discriminator. Depth, bounds and Rule50 are separate safeguards.

At D9 with 64 MiB, 19,836 of 1,086,525 probes (1.83%) failed only the
history comparison. Another 50,920 (4.69%) failed both history and
Rule50. The deeper-only bucket is 22,994 (2.12%). The external 7.1%
history figure needs a matching bucket definition. Relaxing history alone
cannot rescue all overlapping rejections. Tree changes can create new hits.

I replayed the C/D example from [test_reversible_tt.pas](tests/test_reversible_tt.pas)
in python-chess. Both lines reach the same board with halfmove clock 7,
Black to move, without a current threefold repetition.

~~~text
C  g1f3 g8f6 f3g1 f6g8 g1f3 g8f6 f3g1
D  b1c3 b8c6 g1f3 c6b8 f3g1 g8f6 c3b1
~~~

After `f6g8`, C is a third occurrence and D is not. Testing only the
current node for repetition before a TT cutoff does not protect its
children. This is a concrete difference in legal draw claims. It does
not establish an observed wrong score in a tournament. Start with aging
and replacement on persistent game sequences. Then try deeper bounds
outside PV with exact history. Test path relaxation separately and retain
the C/D regression. Avoid declaring a second occurrence a game result.

| Finding | Review and recommended check |
|---|---|
| P-07 ordering | The 10,000 capture offset can put losing captures above quiet history. Test deferred losing captures and history persistence separately. The 16-FEN first-cut rate supports investigation. It does not determine optimal ordering. |
| P-08 partial iterations | Completed iterations are preferred in UCI. Keep a verified root fallback separately. A fail-high gives a lower bound. Never publish an exact score or completed PV for a partial iteration. Test stop, fail-low, fail-high and interrupted re-search. |
| P-09 replacement | Grouped victim selection uses depth and move-only status. Existing age fields track reuse. Evaluate an age penalty and protection from quiescence eviction over game histories. |
| P-11 clock | Keep BoootTime. A failed aspiration can grant reserve when available. Measure normal versus extended deadlines, remaining time and losses before changing the controller. |
| P-12 parallelism | Distinguish split root from optional SMP and shallow shared scores. Path sensitivity alone does not explain scaling. Measure idle time, duplicated nodes, locks and worker imbalance. Keep single-thread baselines. |
| P-13 auxiliary searches | Isolated state protects artificial null and excluded lines. Trial read-only ordering hints before sharing score writes or history. |
| P-14 IIR | Five of 24 D8 cases previously triggered reductions. D11 regression cases exercise both node types. Retain the chosen default. Reassess after LMR and TT changes. |
| P-15 clock overhead | The callback checks a deadline when present. Linux syscall counts and cost require measurement on the actual worker. Polling less often can overshoot short limits. Preserve stop and node-limit checks. |
| P-18 TT layout | Measure entry size and cache behavior on target builds. Keep per-node state discriminators, including remaining singular extensions. |
| P-19 score bounds | Test bound-guided static estimates after evaluation and TT compatibility work. Do not mix a bound with raw NNUE or a mate score. |
| P-20 draw bias | Keep adjudication exact. A small search preference changes TT perspective and may affect labels. Low priority. |
| P-21 endgame recognition | Preserve the package that passed test 17. Measure any fast rejection against every recognized material class. |

## Infrastructure, data and independent evidence

**F-01 and F-05.** [The current bench](uAtomicOpenBench.pas#L25) is
start-position perft 4, 197,326 leaves. The local OpenBench fork uses
measured bench NPS in both scale factors and averages the factors.
Consequently perft affects actual clocks. A shared factor preserves a
common clock within a pair. It does not equalize NNUE throughput across
CPUs. Keep the legacy contract for old tasks. Add a versioned deterministic
play bench with a network identity check, an option manifest, node sum
and move/score signature. UCI options supplied after bench need an
independent handshake check. Calibrate speed separately with a stable
reference on each OS. Keep generic datagen bench compatible. A generic
build initializes seeded weights. Require the expected network digest
before matches and allow deliberate random self-play only when explicit.

**F-02.** Tests 15, 19 and 20 judged specific guarded implementations.
Test 21 accepted H0 for a target of +20 nElo. The IIR default is a project
choice at near parity. A narrower superiority SPRT is still different
from a non-regression test. Predeclare the objective, sample ceiling and
stopping rule. Treat a manual cap without crossing as inconclusive.

**F-03 and F-04.** [Datagen](uAtomicDatagen.pas#L262) passes a different
option set. The OpenBench child requests Booot search, noisy filtering,
250 plies, and defaults of 1,500 soft nodes, 6,000 hard nodes and D7.
The filter checks the selected move. It does not filter all checks or
mate scores. The standalone defaults differ. Record actual campaign
settings before attributing weaknesses to Gen01. Compare retention,
class balance, tactical coverage and positions/hour before filtering.
Preserve game-result labels and independent Booot self-play.
[Chess768](uAtomicNNUE.pas#L93) encodes both king squares as ordinary
piece-square features. It has no separate king-conditioned buckets.
Test width with matched training data, then equal nodes and equal time.

**F-06.** Introduce a typed play/datagen option record with snapshots
of current values before refactoring positional arguments. Preserve
experimental modes and evidence. Test compiler flags with exact trees.
Keep orthodox assets separate from Atomic release packages. Confirm
redistribution permissions with the original author before packaging.
MultiPV and configurable overhead are useful independently of Elo.
Keep Booot's blast-aware SEE. I did not reproduce the external claim
about a specific Stormphrax revision.

### What the external matches establish

All eight pentanomials reproduce the game totals, points, logistic Elo
and reported 95% intervals to rounding using the sample variance of
paired scores. The TXT file summarizes the same evidence. The reported
scores for lighter guards, LMR and fast inference concern different
experiments. Both sides of the guard match already used faster inference.
The combined package includes TT replacement. The 2+0.02 results come
from a different opening pool filtered with MV evaluation and include
some unattributed time losses against MV. Do not add the estimates or
infer a new 5+0.1 rating. No prototype patches, game-level PGNs, complete
option logs or CPU timing traces accompanied these two files. Their
match outcomes, perft campaign, extreme-weight tests and KPK/KQK distance
accuracy were not independently replicated in this review.

## Recommended sequence

1. Freeze this reference. Add versioned search verification beside perft,
   confirm network loading and preserve all current worker contracts.
2. Test exact AVX2 inference, then fused updates. Require exact scalar
   parity and paired release timing on both ABIs. No training change.
3. Validate mate-distance pruning separately. Restore root and PV LMR
   using Booot's table and full re-search. Track results on ordinary
   positions separately from forced mates.
4. Rework RFP with `g7_5` as a regression and a held-out tactical suite.
   Evaluate quiet pruning at D1 separately. Reject a speed-only result
   that hides a known forced win.
5. Improve legal witnesses, TT replacement and ordering before relaxing
   history. Reassess the clock, parallelism and datagen with the new tree.

Request the external patches, exact build commands, opening file, paired
PGNs, per-position counters and the missed mate identifier. Compare their
position traces with these controls before attributing residual differences
to the implementation.
