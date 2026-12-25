# Reverse Futility Pruning on Booot-Atomic

## Gen01 v00 decision

[OpenBench test 19](https://booot-bench.duckdns.org/test/19/) compared
`ReverseFutility=true` against `false` on revision `79df514` with full
endgames. The server counted 602 pairs with 499 wins, 508 losses and
197 draws. Counts [18, 75, 426, 64, 19] reproduce the LLR of −3.0681,
below −2.9444 for [0, 20] nElo. The estimated difference was −2.60 Elo
(95% interval −12.18 to +6.98). Keep RFP disabled.

All 1,215 archived games replayed with legal moves. The archive contained
607 pairs and one unpaired game, 11 games above the official count.
Game 16 in `19.32.55.pgn.bz2` ended in a reported draw after 50.Rxa2.
Python-chess found no terminal result and Fairy listed 15 legal moves.
The reason for the draw remains unverified. The server score stands.
Across the 607 archived pairs, both engines reached the same mean depth
on the first move as White (5,557 total depth units per side).

## Earlier v17 measurements

December 22, 2026. The reference is [previous version](SEARCH_MDP_20261222.md), commit `294d091`, preserved in `checkpoint/pre-rfp-20261222`. The Win64 executable is in `build/search_rfp/release/booot_atomic.exe`, SHA-256 `be1669e46da20499f28df28a80b1bd0a35f51a43e310a4cc56f0ea121d3798d4`.

**Decision — Keep `ReverseFutility=false`.** At depth 6, the engine visited minus 6.08% of nodes in general positions. The paired median time increased by 1.16%. At depth 7 came a change of move that deserves further verification with the next NNUE. These results do not yet justify a long match or allow us to infer Elo.

## Original rule and limits in Atomic

The [Booot Statix](uSearch.pas#L797) allows you to finish a node outside the principal variation if the static evaluation, discounted a margin, still reaches beta. [adaptation](uAtomicSearchAdvanced.pas#L619) preserves the 80-per-level margin, the 80-point reduction when the evaluation has improved since two plies and the veto of a quiet TT move. The cut returns the evaluation itself.

| Depth remaining | Normal margin | With improvement |
|---|---:|---:|
| 1 | 80 | 0 |
| 2 | 160 | 80 |

The original admits depths below 7. Here only enter levels 1 and 2 of the main search, below the root and with window of a point. The NNUE provides the static value. The comparison with the same side two plies before is local to the pruning and not active `BoootImproving` in the LMR. A sheik ancestor uses Booot's sentry value. Without neural net, the pruning becomes inactive.

TT’s terminal results and scores polling take priority. Sheiks, explosion threats against our king, any legal capture (including winning explosions), promotions, en passant squares, mate area windows and positions with at least 90 plies on the counter are protected. Each side needs two pieces besides the king and pawns. These restrictions reduce the risk of sacrificing tactics or misjudgement with few alternatives.

The cut does not create a node entry for unsearched. The scores stored by ancestors include pruning mode. TT keeps 32 bytes per entry. Changing the option via UCI invalidates persistent tables. The reference search and the datagen continue with the previous behavior.

## Diagnosis before cuts

With `SearchDiagnostics=true` and pruning off, each `info string rfp` counts proposals for depth, completed searches and results below beta. An interrupted search may leave proposals unchecked. The narrow window score can be a limit. A result below beta contradicts the proposed cut, but does not quantify an exact loss in centipawns. The `rfp_sample` line saves the path to the smallest score observed between the cases below beta and the best move found in this node.

The first rehearsal allowed captures without immediate victory and required only one piece beyond the king and pawns on the side to play. In the 24 general positions at depth 6, there were 170 results below beta in 108 481 proposals. Of the 37 samples stored between general and mate positions, 32 allowed catches. An end with bishop against tower also showed a divergence. These cases motivated the two additional filters. As the filters were chosen with this sample, the following rates need confirmation in other positions.

| Set | Depth remaining | Verified proposals | Below beta | Kill against your own side |
|---|---:|---:|---:|---:|
| General, depth 6 | 1 | 16 025 | 11 | 0 |
| General, depth 6 | 2 | 399 | 3 | 0 |
| Mates, depth 5 | 1 | 372 | 0 | 0 |
| Mates, depth 5 | 2 | 0 | 0 | 0 |
| General, depth 7 | 1 | 34 712 | 34 | 0 |
| General, depth 7 | 2 | 882 | 11 | 0 |

In `opening_70`, after `b1c3 e7e6 c3b5`, the assessment of −175 satisfied the 80 margin for beta of −301. The search returned −375 with `d8e7`. The absence of immediate catches still leaves room for errors.

With the option on, `candidates` counts effective cuts. The search no longer visits the cut descendants and changes in TT and ordering affect the following iterations. Totals may differ from those observed with the option turned off. There were 30 242 cuts in the general positions at depth 6 and 516 in the mattes at depth 5.

## Paired tests

NNUE own v17 (`04B2F8D9`), one thread, 16 MiB cold hash and source search options. Each condition includes 24 positions, a pair of diagnostic heating and six pairs timed without diagnosis, alternating the order. Temporal variation is the median of percentage differences per pair.

| Condition | Off | On | Time change |
|---|---:|---:|---:|
| General, depth 6 | 1 436 750 nodes | 1 349 427 nodes | +1,16% |
| Mates, depth 5 | 577 843 nodes | 571 188 nodes | +1,91% |
| 30 000 nodes per position | average depth 5.375 | 5,458 | +8,73% |
| 50 ms per position | average depth 5,500 | 5,458 | −0,01% |

In the general positions at depth 6, the 24 moves and final scores coincided. Only the continuation of `game_35` has changed. In the [24 mattes](tests/atomic_mate.fen) all final main variants also coincided. With 30,000 knots they changed two best moves. With 50 ms they changed three to four per pair. Additional static evaluation and tactical verifications are cost-effective. Global measurement does not allow time to be allocated to each component.

### Case to re-evaluate

In the additional depth check 7, the nodes went from 3 804 423 to 3 590 822. They changed four scores and a better move. In `opening_73`, the usual mode chose `g1f3` (+197) and the pruning chose `g1h3` (+194).

```text
position fen rnbqkbnr/1pp1pppp/3p4/p7/8/PP6/2PPPPPP/RNBQKBNR w KQkq - 0 1
```

I repeated the position with the previous version, v17, LMR off and each move searched separately with `go depth 8 searchmoves`. I obtained +186 for `g1f3` and +125 for `g1h3`. This second opinion favors the original move. The position remains unresolved.

## Verification and reproduction

They passed 26 Pascal programs and 48 Python tests in Win64. The instrumented TT passed the verification and the initial perft depth 4 maintained 197 326 nodes. With the option turned off, the 24 searches at depth 5 reproduced the previous version. The tests cover the border of the margin, tactical protections, isolation of scores, validity of paths, combined modes, one and four threads and UCI interruption.

The local folder `build/search_rfp` keeps the executables, the diagnostic files `pilot-shadow.json`, `release*-shadow.json` and `release*-active.json`, the pairs in `paired` and the analysis of the two moves in `verify73.json`. To repeat the paired battery from the workspace root, choose a new folder.

```powershell
$p = 'Booot-chess-engine/tests'
$env:BOOOT_TEST_ENGINE = (Resolve-Path build/search_rfp/release/booot_atomic.exe).Path
$env:BOOOT_TEST_NET = (Resolve-Path build/atomic_grouped_tt/gen00_v17.nnue).Path
python "$p/test_reverse_futility.py" -v
python "$p/atomic_mate_probe.py" $env:BOOOT_TEST_ENGINE build/search_rfp/repeat_01 --option ReverseFutility
```
