# External audit prototypes and OpenBench trials

Follow-up to the [search review](SEARCH_REVIEW_20261225.md), 25 December 2026.
The experimental branches share the unchanged external patch in `9c10135`.
Their next commits enable specific defines in the OpenBench play build only.
The DATAGEN recipe and master remain unchanged.

## What to measure

Run the original first, then the guarded variant, each against the same
control. The first is a measurement of the full package, including two
known regressions. Neither branch is a release candidate.

| Build | Commit | D9 nodes on 16 positions | D6 signed mate scores matching control | TT history probe |
|---|---|---:|---:|---|
| Current Booot | `f7892e149a970e1d20fbd5d7de8294a44cde38a0` | 5,292,193 | 24/24 | pass |
| Original | `1c1794d8db316f2b9ebdad0caa2cb2f8105b0d7a` | 230,736 | 23/24 | fail |
| Guarded | `384ac42663510d79e133d43d7bfd784a3b7f9d2c` | 816,721 | 24/24 | pass |

Each match targets 6,000 games, 3,000 opening pairs, swapped colors,
`ATOMICDB_1102_test.epd`, Gen01 v00 `D79EE229`, 1 thread and 16 MiB per side.
Both sides use the same worker scaling on nominal 25+0.5. At a factor of
0.2 this gives 5+0.10. The 197326 bench counts perft nodes. Verify the
actual clocks in the verbose PGNs. No adjudication thresholds or tablebases.
Report pentanomial counts, paired Elo intervals, time losses and illegal
terminations. Check actual pairs and openings before comparing the two
matches. They need a direct comparison if the difference matters.

The original enables P-01 light RFP and quiet pruning, all four P-02
switches, P-03, P-05, both P-09 switches and P-23. The guarded version
removes only `ATOMIC_P01_RFP` and `ATOMIC_P05_NOPATH` and sets
`ReverseFutility=false`. Both candidates use `LateMovePruning=on`,
`FutilityPruning=on`, `BoootImproving=true` and `DeeperTT=all`.
The original also needs `ReverseFutility=true`. These settings matter
when replaying a binary outside OpenBench. The control uses play defaults.

## Reproduction on native Windows x64

All 13 patches applied individually to clean sources at `f7892e1`.
Without prototype defines, every build using FPC 3.2.2, Delphi mode,
Intel assembly, -O2 and embedded Gen01 matched the release executable
byte for byte. The combined patch SHA-256 is
`9f63a3894832958c74508766a2b60e4fe22b650e047340de92ffb1bfeacebf1f`.
Use one thread, 16 MiB, a new game per FEN, [general D9](tests/atomic_search_cost.fen)
and [tactical D6](tests/atomic_mate.fen). Immediate wins can end early.
Every numeric row of the supplied guide reproduced locally.

| Experiment | D9 nodes | Observation |
|---|---:|---|
| P-01 light RFP | 911,792 | Misses g7_5 and delays g3_5 |
| P-01 RFP with blast veto | 946,593 | Restores g3_5 only |
| P-01 quiet only | 2,022,064 | Preserves all 24 mate scores |
| P-01 full | 475,271 | Same two tactical issues as light RFP |
| P-02 root / PV / second / cut, individually | 4,209,952 / 4,488,695 / 4,861,411 / 5,333,808 | Cut alone increases nodes |
| P-02 full with improving | 2,094,947 | Preserves all 24 mate scores |
| P-01 + P-02 | 282,078 | Corrected total |
| P-01 + P-02 + P-23 | 266,200 | Previously attributed to P-01 + P-02 |
| P-23 | 5,168,918 | Capture pruning is part of the measured bundle |
| P-05 with deeper scores | 4,366,959 | Fails the history probe below |
| P-09 age / QS individually | 5,292,193 / 5,034,448 | Age needs persistent games |
| P-06 SEE / keep first | 5,030,732 / 5,239,480 | Test sacrifices before adoption |
| P-10 / P-13 individually | 5,157,243 / 5,339,376 | Repetition within search / shared null state |
| P-03, P-08 partial + fail-high, P-15, counters, separately | 5,292,193 each | Fixed depth cannot test interruption or clock behavior |
| Full measured bundle minus light RFP only | 801,611 | Still fails the history probe |
| P-01 quiet + full P-02 + P-03 | 1,052,059 | Additional control without P-05, P-09 or P-23 |

The previous eight-node discrepancy is explained by hash size. At 64 MiB
the total is 5,292,185. At that size the external counter 3 records 2,819,496
stand-pat cutoffs. Counter 1 counts 3,470,776 Q nodes reaching the probe
after early returns, giving 81.24%. Using all 4,011,108 Q nodes gives 70.29%.
The external history buckets 17 and 18 total 77,548 out of 1,086,525
probes (7.14%). Classification tests history before Rule50 and includes
deeper entries. These buckets overlap other reasons to reject a score.

## Two independent regressions

**P-01.** In g7_5, the control finds `e1g3`, mate in three, at D5. The
original still plays `g7g6` at D9 (+1425 cp). Light RFP alone reproduces
the miss, including with the extra blast veto. The last move `g3g2` is
quiet. Quiet pruning alone, P-02 alone and P-23 alone find the mate at D5.
The guarded branch matches the first mate iteration and final signed score
on all 24 fixtures. They share game prefixes and provide limited coverage.

**P-05.** Run the [history probe](tests/atomic_tt_history_probe.py) with
the engine executable and Gen01 file as positional arguments. It checks
the repetition independently in python-chess. Both histories reach the
same board and halfmove clock after the indicated root move.

~~~text
FEN  1n2k1n1/4p3/8/8/8/8/PPPPPPPP/1N2K1N1 w - - 0 1
C    g1f3 g8f6 f3g1 f6g8 g1f3 g8f6  -> f3g1
D    b1c3 b8c6 g1f3 c6b8 f3g1 g8f6  -> c3b1
~~~

Only C permits an immediate repetition draw after `f6g8`. From a cold
table D selects `c3b1` (+898 cp) at D2 with `searchmoves c3d1 c3b1`.
Clear the hash, search C at D2 restricted to `f3g1` (0 cp), then search
D again without clearing. P-05 alone and the original switch to `c3d1`
(+860 cp). The control and guarded build retain `c3b1` (+898 cp).
This also reproduces with DeeperTT off. Testing repetition before a TT
probe protects the current position but cannot validate future draws
on a different path. The probe demonstrates a search error under a
restricted root. Its frequency in games is unknown.

## Exact acceleration and remaining risks

P-03 alone matched every iteration's nodes, score, first move and replayed
PV across all 40 positions. The Pascal stress test passed 837,432 move
checks and 52,337 independent evaluations including extreme weights.
All 15 PV and persistent TT tests passed. Four alternating pairs timed
from go to bestmove on the 16 general positions gave speed ratios of
1.427, 1.432, 1.435 and 1.367, median 1.430. This is local throughput.
Keep a 32-bit fallback for networks rejected by the prototype. Its bound
assumes at most 32 pieces and output weights in [-127, 127].

The guarded variant still prunes some quiet sacrifices and P-23 can
skip a losing capture before testing its tactical consequences. P-02
relaxes the upper mate bound even at non-PV nodes and uses the root
list index. Retain the original Booot re-search logic and review these
guards before promotion. P-08 needs an explicit validity flag for zero
scores. P-15 needs stop-latency tests on actual Linux workers.

The external repeat of −106 Elo against MV-SF remains a reported result.
Retain the five available replay PGNs, exact book, commands and full
MV-SF revision if supplied. For a separate external reference, first
verify an Atomic HCE build of the reported `10c795f` on both worker
platforms. The local February executable has different search traces
and known en passant differences on some starting FENs. Keep benchmark
games and opponent evaluations outside the Booot training lineage.
