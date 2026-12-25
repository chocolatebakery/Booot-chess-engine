# Null Move Pruning on Booot-Atomic

## Update of December 25, 2026

**Activate NullMovePruning by default in Atomic UCI search.** The reference
previous is 8016581, preserved in `checkpoint/pre-nullmove-gen01-20261225`. Off and audit modes are maintained. Datagen preserves its configuration.

In [OpenBench #13](https://booot-bench.duckdns.org/test/13/), it only varied NullMovePruning. Both sides used revision 37f7cf21, Gen01 v00, one thread, hash 16 MiB, BlastWin, ReversibleTT, BoootTTMove, PersistentTT and GroupedTT linked. The server accepted H1 after 281 pairs. There were 261 wins, 224 losses and 77 draws (53.29%). The pentanomial [7, 24, 198, 29, 23] reproduces the LLR +2,9860 to 0 against +20 nElo, above limit +2,9444. Descriptive estimate of +22.91 Elo with 95% range from +7.16 to +38.74. No crashes or time losses reported.

The file has 574 games, with 287 distinct openings and colors reversed. They were all reproduced in Python-chess Atomic. Customers have 214 and 360 games on file and 204 and 358 on official count. PGNs do not exactly identify accepted pairs. The LLR of all archived pairs is +2.9855. In the first move after the book, the average depth of the 287 pairs went from 7.93 to 9.16. This measurement describes only that first decision.

## Historical trial with v17

December 22, 2026. [previous version](SEARCH_RFP_20261222.md) is preserved in `checkpoint/pre-nmp-20261222`, commit `077e39e`. The new Win64 executable is `build/search_nmp/release/booot_atomic.exe`, SHA-256 `b197543efb1eefd0f4e238266e4ff1a3fa49458b7292cf64fab0cb4ca1f233da`.

**Decision after SPRT — maintain `NullMovePruning=off`.** Booot looked deeper into the first move out of the book, but the v17 essay ended inconclusive by reaching 600 pairs. We conserve the `audit` and `on` modes for re-evaluation with a new neural network. Datagen maintains the previous configuration.

## Booot Inheritance

The [Original Booot](uSearch.pas#L803) tests if the side to play can yield the turn and still hit beta. [adaptation in Pascal](uAtomicSearchAdvanced.pas) retains the static condition and variable reduction. We use the NNUE evaluation on the side to play, without replacing this value with a TT limit.

```text
eval >= beta
eval >= beta - 14 * depth + 90
R = 4 + depth div 3 + min(4, (eval - beta) div PawnValueEnd)
reduced depth = max(0, depth - R)
```

`PawnValueEnd` is worth 100. The opponent window is `[-beta, -alpha]`. Zero depth uses the same quiescence policy as the search. A favorable mate score after the pass is limited to beta. From the remaining depth 12, cutting also requires a search in real position with true history, reduced depth and at least one real ply.

## Atomic Protections

- Nodes below the root are only eligible with at least three unsearched plies, one-point window, out of check and outside the mate zone. The terminal results and usable TT scores have priority.
- Adjacent kings, immediate explosions from anywhere, promotions, legal passant and plies counter from 90 are excluded. Two pieces are required in addition to the king and pawns on each side and at least two legal moves. These filters limit the risk of zugzwang without eliminating it.
- The pass uses Booot `MakeNullMove` and `UnMakeNullMove`. Exhale the target en passant, switch the side and update the key. The draw counter keeps the real value. The accumulator is copied because no piece has moved home. The replacement also occurs if there is an interruption.
- The search for the pass starts with an empty history and excludes the fictitious position of the repetition count. A terminal result created by the pass itself invalidates the attempt. The following real moves can repeat each other.
- Each root search uses a private auxiliary state. Pass and confirmation do not update TT, the principal variation or the match sorting tables. There are no MRLs or other passes within these searches. This restriction is more conservative than temporary suspension by color of the original. All nodes count for the budget and respect the clock and `stop`.
- TT continues with 32 bytes per input. The limit type occupies two bits and a bit identifies scores produced with pruning. Changing UCI mode invalidates persistent tables.

## Audit of cuts

The UCI `NullMovePruning` option admits `off`, `audit` and `on`. In `audit` the engine executes the attempt and then searches for the real moves, even if the pass has reached beta. In `on` you can finish the knot at this point. With `SearchDiagnostics=true` the `info string nmp` lines show the counts. `nmp_sample` shows the real path to the smallest score observed below beta. To compare the tree with the off mode, use fixed depth and discount `probe_nodes` from the audit total.

| Set of 24 positions | Attempted | Proposed and verified cuts | Below beta | Observed lost mattes |
|---|---:|---:|---:|---:|
| General, depth 6 | 6 574 | 4 121 | 36 | 0 |
| General, depth 7 | 15 258 | 9 936 | 80 | 0 |
| Mates, depth 5 | 35 | 28 | 0 | 0 |

Each divergence indicates a limit that the normal search did not confirm. A point window can return only one limit. The observed rate depends on the neural network and positions. When you turn on the pruning, the tree changes. At depth 6 there were 3 771 effective cuts and 13 190 polling nodes included in the total.

## Cost and decisions

Network v17 `04B2F8D9`, one thread, TT cold 16 MiB. Each trial had diagnostic warming and six pairs timed without diagnosis, alternating the order. The times are median of the totals of 24 positions. Percentage variations use the median relative differences of each pair.

| Condition | Off | On | Difference |
|---|---:|---:|---:|
| General, depth 6, nodes | 1 436 750 | 946 329 | −34,13% |
| General, depth 6, time | 2 114 ms | 1 448 ms | −31,31% |
| Mates, depth 5, nodes | 577 843 | 575 129 | −0,47% |
| Mates, depth 5, time | 840 ms | 842 ms | +0,40% |
| 30 000 knots, average depth | 5,375 | 5,750 | +6,98% |
| 50 ms, medium depth | 5,417 | 5,875 | +8,43% |

In the 24 mates coincided the moves, scores and final main variants. In the general positions to depth 6 changed seven scores and a better move. At depth 7 the nodes went from 3 804 423 to 2 628 317, with three scores and a better move different. To review the moves, I used the previous executable with the same neural network, LMR off and each move searched separately at depth 8.

| Position | Usual pitch | Pruning with pruning | Review at depth 8 |
|---|---|---|---|
| `game_1_ply_16`, depth 6 | `a1d1` (+335) | `h1g1` (+335) | +287 against +208, in favour of the first |
| `opening_166`, depth 7 | `a4c5` (−21) | `g1f3` (−21) | -88 for both, with transposition |

The first case deserves follow-up, the additional search is also an estimate, none of which measures Elo.

## Validation and match

They passed 26 Pascal programs and 52 Python tests in Win64. The offline version reproduced the 24 searches prior to depth 5. The initial perft maintained 197 326 nodes. T.T.'s instrumented check has passed. Tests include replacement after interruption within pass and confirmation, false repetition, only legal move, fictional drowning, positive reduced depth and combination with other options in one and four threads.

The test for integration in Cute Chess used the four reserved openings. The candidate won two wins, one draw and five losses. The eight games passed validation. They stay out of the competitive sample.

The SPRT uses the first 600 distinct openings of `lichess-604.pgn`, eight book plies, colors reversed, `5+0.1` watch, one thread and 16 MiB per engine. Both use the same executable and v17. Only `NullMovePruning` varies. The pentanomial model tests 0 against +10 Elo with 5% errors in lots of 30 pairs. Without crossing a border to 600 pairs, the result is inconclusive.

## SPRT result with v17

The local `build/search_nmp/sprt_01` campaign ended in 20 batches, with 600 full pairs. The table shows the performance of the version with pruning on.

| Colour | Wins | Draws | Losses | Points | Percentage |
|---|---:|---:|---:|---:|---:|
| White | 310 | 80 | 210 | 350/600 | 58,33% |
| Black | 217 | 58 | 325 | 246/600 | 41,00% |
| Total | 527 | 138 | 535 | 596/1 200 | 49,67% |

The pentanomial for 0, ½, 1, 1½ and 2 points per pair were `[78, 61, 329, 55, 77]`. Of the 329 balanced pairs, 318 had a win for each version and 11 had two draws. The White totaled 58.67% of the points in the set. Each version played the same opening with both colors.

The LLR ranged from −1.953 to +0.134 in the batch closures and ended in **−1,182**, within ±2.944 limits. The decision was `inconclusive_max_pairs`. The point estimate was −2.3 Elo. The descriptive range of approximately 95% ranges from −17.7 to +13.1 Elo, using the sampling variance of the scores per pair and the logistic transformation. The results remain compatible with loss, equality or gain of strength.

### Depth in games

I compared the last UCI `info depth` line before `bestmove` in the White' first play after the eight book piles. The 600 pairs began this search with the same position and the same clock. The average depth was 7.10 with pruning and 6.32 without pruning. The pruning version reached deeper in 370 openings, equalled the depth in 226 and was below in four. The two chose the same move in 509 openings. The measurement only covers this first decision before the games can diverge.

### Checks

I confirmed the hashes of the eight input files, the UCI configuration, the 600 distinct openings and the colors reversed. I played PGN moves and confronted the results with the logs. The 20 cumulative results and the final result coincided with the recalculation. There were no losses by time or process failures.

Fairy confirmed that the two `0000` cases of lots 16 and 20 were terminal. In games 33 and 34 of lot 5, `d3h7` was legal and all 31 defenses allowed an immediate winning explosion. The four results were maintained.

## Reproduction

To repeat the match in a new folder from the root of workspace, in CMD or PowerShell, use the next command. The original campaign is preserved.

```text
python Booot-chess-engine/tests/blast_sprt.py --option NullMovePruning --output build/search_nmp/sprt_02 --concurrency 6
```

To repeat only the speed measurements, use another new folder.

```text
python Booot-chess-engine/tests/atomic_mate_probe.py build/search_nmp/release/booot_atomic.exe build/search_nmp/repeat_01 --option NullMovePruning
```

Local `build/search_nmp` results include `release-results.json` for audit, `paired` for timed pairs, `verification.json` for review of moves and `smoke` for eight integration games.
