# Gen01 play decision, 26 December 2026

Adopt the search from [OpenBench #24](https://booot-bench.duckdns.org/test/24/)
for the Makefile play target. Both experiments used the same reference
`f7892e1`, Gen01 v00 `D79EE229`, one thread, 16 MiB per side and paired
`ATOMICDB_1102_test.epd` openings. The nominal 25+0.5 clock was scaled
equally on both sides within each pair. The workers used different scales
and their share of games varied substantially between matches.

| Candidate | Games | Wins / Draws / Losses | Points | Paired Elo, 95% interval |
|---|---:|---|---:|---|
| [#23 original](https://booot-bench.duckdns.org/test/23/) `1c1794d` | 6,018 | 3,318 / 1,107 / 1,593 | 64.33% | +102.46 [97.24, 107.73] |
| [#24 guarded](https://booot-bench.duckdns.org/test/24/) `384ac42` | 6,002 | 3,303 / 1,094 / 1,605 | 64.15% | +101.05 [95.73, 106.41] |

Both fixed tests passed their 6,000-game targets. Official pentanomials
were [6, 52, 1629, 855, 467] and [8, 66, 1625, 824, 478]. Recomputing
the totals and paired intervals reproduced the server figures. These
are separate comparisons to a common control. The 1.41 Elo gap does
not establish superiority in a head-to-head match. The estimates cover
the package including faster inference. Individual contributions remain
unknown.

## What changed

The external audit patch preserved in `9c10135` is the source of the
following changes. The play target sets `ATOMIC_GUARDED_PLAY`.

- P-01 quiet only. Apply Booot late-move and futility pruning from
  depth one. Preserve checking moves and immediate blast threats.
- P-02. Use the Booot reduction table at the root and in PV nodes,
  start internal reductions at the second move and adjust for cut
  nodes and improving positions. Re-search a reduced root challenger
  at full depth before accepting it.
- P-09. Discount stale TT entries during replacement. Keep quiescence
  move updates from evicting unrelated entries under BoootTTMove.
- P-23. Skip some later, losing captures at shallow null-window nodes
  using Atomic blast gain. Sacrifices remain a tactical risk to monitor.
- P-03. The default `ATOMIC_NNUE_I16` build validates the network,
  fuses accumulator updates and vectorizes SCReLU on AVX2 hardware.
  CPUs without AVX2 use the scalar implementation. The loader requires
  output weights in [-127, 127] and a safe 32-piece accumulator bound.
  Rebuild with `make NNUE_I16=0 EXE=booot_wide EVALFILE=...` for wider
  weights. This keeps the same play search with 32-bit accumulators.

The UCI play defaults now include `LateMovePruning=on`,
`FutilityPruning=on`, `BoootImproving=true` and `DeeperTT=all`.
Reset saved GUI options when switching executables. The separate
`OPENBENCH_DATAGEN=1` target retains the previous search and NNUE paths.
No training data, network parameters or scoring labels changed.

## Why two changes stayed out

The aggressive P-01 reverse futility cut misses the quiet mating line
starting with `e1g3` in g7_5 even at D9. The added explosion guard alone
still misses it. Keep ReverseFutility off and preserve the original
conservative implementation.

P-05 can reuse a draw across different repetition histories. The
[history probe](tests/atomic_tt_history_probe.py) shows a change from
`c3b1` (+898 cp) to `c3d1` (+860 cp) after priming the TT in #23.
The new build preserves the path and halfmove checks and returns
`c3b1` in both searches.

## Replay and regression checks

The archives contained 6,037 and 6,140 games. They include 19 and 138
extra games respectively, with one and two unpaired games. Their order
cannot identify the exact games accepted by the server. Use the official
counts for strength. Replay found 3,018 and 3,069 complete pairs. At the
first decision the mean depths were 14.68 vs 9.45 and 12.53 vs 8.95
respectively, computed on archived pairs.

All #23 endings and 6,138 #24 endings matched python-chess directly.
Two #24 PGNs stop before a terminal position with White awarded the win.
Fairy and python-chess agreed on all 16 and 13 legal defenses. A separate
python-chess search verified a forced White win in at most four plies
against every defense in both positions. The reason for the early PGN
endings is unknown.

~~~text
24.42.1351 / 15   4r1kr/4P1N1/7R/2p4p/1p5P/3P4/5n2/2B1K1R1 b - - 2 17
24.43.1675 / 9    r1b2R1r/pp2k3/8/1B5p/6p1/8/PP3PP1/R2Q3K b - - 0 9
~~~

On native Win64 with Free Pascal 3.2.2, both accumulator builds matched
the configured #24 executable on each iteration, best move and PV across
16 general D9 cases and 24 D6 mate cases. The general total fell from
5,292,193 to 816,721 nodes (−84.57%). All 24 signed mate scores matched
the control. The NNUE stress test passed 837,432 updates and 52,337
independent evaluations. Six PV tests, nine persistent TT tests, five
producer tests and 95 full-width cold/warm comparisons passed. The TT
score-isolation test explicitly disables quiet pruning and deeper scores
so that move ordering does not select different quiet moves for pruning.

Run the following checks with python-chess installed.

~~~sh
python tests/atomic_guarded_probe.py ./booot_play
python tests/atomic_tt_history_probe.py ./booot_play /path/to/gen01_v00.nnue
~~~
