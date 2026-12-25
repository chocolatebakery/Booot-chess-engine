# Internal Booot Reductions in Atomic

## Gen01 v00 decision

[OpenBench test 21](https://booot-bench.duckdns.org/test/21/) compared
`BoootIIR=on` and `off` on revision `79df514`. The candidate scored
1,011 wins, 1,003 losses and 440 draws across 1,227 official pairs.
Counts [24, 108, 958, 110, 27] give an LLR of −2.9824 below the
−2.9444 boundary for [0, 20] nElo. The estimated difference was
+1.13 Elo (95% interval −4.57 to +6.83).

The project adopted `BoootIIR=on` as the default for Atomic play after
test 21 to retain the original Booot search policy at near parity.
The SPRT accepted H0. The evidence allows both small gains and small
losses. The singular extension experiment keeps IIR on for both sides.
Reference search and datagen remain unchanged.

All 2,492 archived games replayed with matching outcomes. The archive
contained 19 additional pairs. Its 1,246 pairs gave a diagnostic estimate
of +0.28 Elo. On the first move as White, IIR reached the same depth in
1,193 pairs, a deeper iteration in 30 and a shallower iteration in 23.
Only the server counts determine the SPRT decision.

## Gen01 v00 screening

At depth 8 on revision `79df514` with 16 MiB hash and a fresh game per
search, IIR reduced nodes in 5 of 24 general positions. All 24 best moves
matched. Total nodes fell from 4,311,485 to 4,292,342 (0.44%). No cut-node
candidates appeared at that depth. The regression suite uses depth 11
to exercise both PV and cut-node paths with current search defaults.

## Historical v17 screening

December 23, 2026. [reference with BoootTime](SEARCH_TIME_20261223.md) is in `checkpoint/pre-booot-iir-20261223`, commit `8b0211d`. Experimental Win64 Executable in `build/search_iir/release/booot_atomic.exe`, SHA-256 `82c1c6b0a984be3cd8a84091f41e486c18e852bbd7ab416136500a329d891389`.

**Decision — Keep `BoootIIR=off` and `BoootTime=true`.** With the usual TT, the IIR only acted in seven of the 24 general positions to depth 8 and total work increased slightly. There is not enough signal to justify a SPRT now.

## Original rule and adaptation

[Booot game program](booot7.dpr#L77) turns on the IIR. [original datagen](uSearch.pas#L1410) shuts it down. In [Search](uSearch.pas#L887), no TT move and no move excluded, the internal reduction takes two plies to the depth of the entire node. The threshold is 3 in a principal variation window (PV) and 7 in a node where a cut is expected. The LMR continues to decide separately how to reduce in late moves.

Atomic retains the thresholds and the spread of `cut` in PVS. At the root, the first search begins with `cut=false` and the subsequent moves polls with `true`. In the tree, a reduced LMR attempt awaits cut, the normal depth probe alternates expectation and full window confirmation back to `false`. The root and the quiescence never receive IIR. The later added [search for exclusion](SEARCH_SINGULAR_20261223.md) also disables the IIR during the entire test.

The [Atomic code](uAtomicSearchAdvanced.pas) requires advanced search with PVS, quiescence, NNUE and TT. First resolve terminal positions and consult the TT at the requested depth. The isolated probes of null move do not use IIR. After the reduction, the search uses effective depth for the remaining pruning of moves, MRLs, history updates and score recording in TT. A bit identifies the IIR configuration to prevent the reuse of incompatible scores. The entrance continues to occupy 32 bytes.

I kept the depth in the nodes with check, capture, promotion, en passant available, immediate threat of explosion, adjacent kings, matt limit in the window or counter of the rule of 50 moves from 90. I also demanded two legal choices and at least two pieces besides king and pawns on either side. These protections check the current position. A threat that only appears after a silent move can remain outside the horizon.

## UCI Modes

| BoootIIR | Behavior |
|---|---|
| `off` | Disable internal iterative reductions. |
| `audit` | Counts opportunities and exclusions without reducing the tree. |
| `on` | Default for Atomic play since test 21. It applies the reduction of two plies to the eligible nodes. |

With `SearchDiagnostics=true`, the `info string iir` line shows TT's unplayed nodes that reach the threshold at `pv` and `cut`. The `protected` field counts tactical exclusions and `reduced` counts applied reductions. The counters cover all attempts and iterations of the search, including the work of parallel groups. The `audit` mode does not estimate the evaluation that would have been returned by the reduced tree.

## Results with the usual TT

Network v17, one thread, TT cold 16 MiB. The general series at depth 8, matts and fixed-budget tests use six alternate pairs after heating. The times are median of undiagnosed executions. Depths 6 and 7 were separately verified with diagnosis.

| Series | IIR off | IIR on |
|---|---:|---:|
| 24 general positions, depth 6 | 1 436 750 nodes | 1 436 750 nodes |
| 24 general positions, depth 7 | 3 804 423 nodes | 3 804 423 nodes |
| 24 general positions, depth 8 | 13 241 671 nodes | 13 287 399 nodes |
| Total time at depth 8 | 17 545 ms | 17 720 ms |
| 24 mates, depth 5 | 577 843 nodes | 577 843 nodes |
| 30 000 nodes per position | average depth 5.375 | 5,375 |
| 50 ms per position | average depth 5.458 | 5,500 |

With IIR at depth 8, there were 11 PV nodes and 67 TT no-play cut in the predicted thresholds. Protections excluded 64, with 14 reductions. The total number of nodes increased by 0.35%. The median of relative time variations within each pair was: +1,11%, with values between −1,87% and +3,26%. The best move coincided in 24 positions. Only in `opening_125` changed the final evaluation (124 to 114) and the variant. The two searches chose `e2e3`.

In depths 6 and 7, in mattes and with 30,000 nodes there were no opportunities. The 24 mate solutions coincided in play and distance, but these cases did not exercise a reduction. Heating at 50 ms also did not register opportunities. The small depth difference with fixed time may result from the variation in runtime.

## Experiment with the TT move

[Original Booot](uSearch.pas#L1028) only proposes a new move when it improves alpha. If no move succeeds, [HashSave](uHash.pas#L135) retains the previous move of the same key if it exists. Atomic saves the best move researched even when the final value is below or equal to alpha. This gives a suggestion to the next iteration and can prevent the IIR.

To measure this difference, the isolated copy `build/search_iir/alpha_move` passes `alphaMove` instead of `bestMove` to `StoreTableMove` in the internal nodes. Maintains explicit root ordering. The experience changes the move available for sorting, so the comparison between the two binaries also measures this effect. To estimate the effect of IIR within each policy, `off` is compared to `on` in the same executable.

| Depth | Normal TT, IIR off | Move improving alpha, IIR off | Difference without IIR | Move improving alpha, IIR on |
|---|---:|---:|---:|---:|
| 6 | 1 436 750 | 1 330 385 | −7,40% | 1 308 728 |
| 7 | 3 804 423 | 3 739 664 | −1,70% | 3 717 489 |
| 8 | 13 241 671 | 12 317 940 | −6,98% | 12 172 088 |

They are total nodes in the same 24 general positions. In the isolated copy, the IIR acted 8, 9 and 26 times, respectively. At depth 8, the additional reduction of nodes by IIR was 1.18% without changing the best move. The change in TT policy itself changed four best moves (`opening_78`, `opening_166`, `game_1_ply_16` and `endgame`). He kept the moves and distances from the 24 mates to depth 5. The count of nodes justifies testing the TT policy separately, with IIR off. The game force remains unmeasured.

## Validation

The experience's reference compilation passed 27 Pascal programs and 66 Python tests in Win64. The benth kept 197 326 nodes. With IIR off, the 24 general positions reproduced all nodes, scores, moves and variants published by the previous version to depth 6.

The [Pascal tests](tests/test_deeper_tt.pas) force a cold TT and check the PV and cut thresholds, stored depth, isolation of scores, incomplete unwritten interruption and tactical protections. The [UCI tests](tests/test_iir.py) compare the audit with the normal search, reproduce legal variants and cover persistent TT, four threads, node limit, `stop` and the reference mode.

## Reproduction

Run at workspace root and choose a new output directory.

```powershell
python Booot-chess-engine/tests/atomic_mate_probe.py build/search_iir/release/booot_atomic.exe build/search_iir/d8_repeat --option BoootIIR --general-depth 8
```
