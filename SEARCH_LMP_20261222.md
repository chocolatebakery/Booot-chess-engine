# Late Move Pruning on Booot-Atomic

## Match of 25 December 2026

The [OpenBench #15](https://booot-bench.duckdns.org/test/15/) rejected the hypothesis of +20 nElo versus 0. We keep `LateMovePruning=off`. Both sides used `37f7cf21`, Gen01 v00, the six changes of #14, one thread, 16 MiB of hash, validation book and 25+0.50 nominal. With LMP there were 495 wins, 189 draws and 504 losses in 1 188 games. The server registered [24, 62, 429, 57, 22], LLR −3.0036 (limit −2,9444) and −2.63 Elo (95% CI −12.61 to +7.34). Zero crashes and time losses.

Uploads of PGN and results differ. The file brought 594 pairs and a loose match. The pairs gave [24, 61, 429, 58, 22] and LLR −2.775 insufficient to reproduce the official decision. The average depth in the first play out of the book went from 9.12 to 9.26.

In [Alert #32](https://booot-bench.duckdns.org/event/32/), Fairy and python-chess accept e6e5 out of eight cool moves. The point assigned to the LMP remains contested. If the pair of a point is in the official sample, removing that pair would give LLR −2,999, still below the limit.

## Initial local test

December 22, 2026. [previous reference](SEARCH_NMP_20261222.md) is preserved in `checkpoint/pre-lmp-20261222`, commit `73e0e42`. Win64 Executable on `build/search_lmp/release/booot_atomic.exe`, SHA-256 `f429b93277ed072aaae81e92d43c8f746fd2224be83f52df4625010f9fff8336`.

**Decision — Keep `LateMovePruning=off`.** The time to reach depth 6 decreased 14.48% in general positions. With a budget of 50 ms, the average depth was equal. In 24 additional openings, the average depth in the first move out of the book increased by about 0.08. The tactical review favored moves from both versions. There was no match of force at this stage.

## Booot Count

In [original search](uSearch.pas#L930), `searched` counts all legal moves, including captures. When the limit is reached, the call next to [Next](uSort.pas#L450) can skip the common quiet play phase. Delayed catches remain available. The limit of the [Booot](uSearch.pas#L1858) depends on the remaining depth and the comparison of the static evaluation of the side to play with that of two plies before.

| Depth remaining | No improvement | With improvement |
|---|---:|---:|
| 2 | 4 | 9 |
| 3 | 7 | 14 |
| 4 | 10 | 21 |
| 5 | 15 | 30 |

[Atomic implementation](uAtomicSearchAdvanced.pas) conserves `Round((5 + d*d) / 2)` and `5 + d*d`. The limit indicates how many moves have to be searched before the first possible omission. The comparison of the NNUE for LMP is independent of `BoootImproving` in the LMR. An illegal or omitted move doesn't enter the countdown or the History penalties.

## Variation protections

We only consider remaining depths of 2 to 15 below the root, with window of one point and outside the mate zone. We preserve the search if the best move ever examined still loses by mate, if there is check, adjacent kings, an immediate explosion from anywhere, less than two pieces besides the king and pawns from anywhere or at least 90 plies on the counter.

The engine maintains captures, promotions, King's moves, rockers, TT's move, killers, and counterpoints. It validates the legality of each candidate after playing it. It keeps checks, explosion threats, terminal results and repetitions. It also saves the move if a legal response promotes, capture en passant or eliminates the piece moved directly or by explosion. There are sacrifices and defenses of various moves that these local tests can't identify.

The active mode occupies a bit in TT, keeping entries of 32 bytes. The UCI mode change invalidates persistent tables. The reference search, pass scans and the datagen continue without LMP.

## Audit

With `LateMovePruning=audit` the engine normally searches for candidates. With `SearchDiagnostics=true`, `info string lmp` indicates how many moves it would have omitted, how many were researched to the end and how many reached beta. The `lmp_sample` line records the highest score between the latter, the limit, the order and the path including the move. With `LateMovePruning=on`, `candidates` counts effective omissions.

In the first trial, which included the remaining depth 1, **2 047 of 254 186** candidates reached beta in 24 general positions at depth 6. In 20 of the 21 positions with samples, the largest stored score appeared to a quiescence ply. By then, tactical verification already generates the answers that quiescence will use. That level of pruning has been lifted. The following comparison reuses the sample that guided the decision.

| Set | Verified candidates | They hit beta | Indicated mate favorable | Omissions with active LMP |
|---|---:|---:|---:|---:|
| General, depth 6 | 82 753 | 139 | 0 | 78 819 |
| General, depth 7 | 173 351 | 338 | 0 | 182 386 |
| Mates, depth 5 | 458 | 1 | 0 | 461 |

A move that hits beta would have closed the search for that node. Another move can achieve the same. Total audit and effective omissions differ because the pruning changes the tree and sorting.

## Measurements with v17

A thread, 16 MiB of cold hash and source options including Active History and BoootLMR. The test alternated the order of modes in six pairs after heating, without diagnosis in the measured pairs. The files have medians and the temporal variation uses the median of the paired percentage differences.

| Condition | Off | On |
|---|---:|---:|
| General, depth 6 | 1 436 750 nodes | 1 120 478 nodes |
| General, depth 6 | 2 009 ms | 1 706 ms |
| Mates, depth 5 | 577 843 nodes | 575 552 nodes |
| 30 000 nodes per position | average depth 5.375 | 5,417 |
| 50 ms per position | average depth 5,500 | 5,500 |
| First move after the book at 5+0.1 | average depth 6,792 | 6,875 |

At depth 6 there were minus 22.01% of nodes. At depth 7 there was less 11.66%, from 3 804 423 to 3 360 666. In the 24 mates coincided the moves, scores and final main variants. In general positions changed three best moves to depth 6 and two to depth 7.

For the clock measurement, I used the 1, 26, 51 inputs and so on up to 576 of `lichess-604.pgn`, without overlapping with general positions and mattes. After eight book plies, I reproduced the first command of Cute Chess with `go wtime 5100 btime 5100 winc 100 binc 100`. In each pair there were three different play choices. The essay measures an open decision.

### Review of differences

The previous executable searched each option separately at depth 8, with the same neural network and LMR off. The following values are estimates in centipawns from the side to play point of view.

| Position and test | Move without LMP | Launch with LMP |
|---|---|---|
| opening_166, depth 6 | a4c5 (−88) | g1f3 (−88) |
| game_3_ply_16, depth 6 | c2c3 (−830) | e1d1 (−590) |
| game_22, depth 6 | d3d4 (+708) | b3b4 (+661) |
| opening_73, depth 7 | g1f3 (+186) | g1h3 (+125) |
| game_3_ply_16, depth 7 | c4b5 (−620) | e1d1 (−590) |
| Book 401, watch | b1c3 (+67) | d1g4 (+82) |
| Book 476, watch | g2g4 (−277) | f2f3 (−232) |
| Book 551, watch | f1b5 (+86) | e4d5 (+57) |

## Verification and reproduction

They passed 26 Pascal programs and 55 Python tests in Win64. The reference was reproduced in 24 positions at depth 5 with the LMP off. The instrumented TT check passed with the LMP off and on. The initial perft kept 197 326 nodes.

The local folder `build/search_lmp` keeps the executables, the audit results `pilot-results.json` and `depth2-results.json`, the measurements in `paired` and `clock` and the two revisions in `verification.json` and `clock/verification.json`. The `depth2` compilation has the same SHA-256 as `release`.

To repeat the UCI tests and the depth battery, nodes and 50 ms from the workspace root, choose a new output folder.

```powershell
$p = 'Booot-chess-engine/tests'
$env:BOOOT_TEST_ENGINE = (Resolve-Path build/search_lmp/release/booot_atomic.exe).Path
$env:BOOOT_TEST_NET = (Resolve-Path build/atomic_grouped_tt/gen00_v17.nnue).Path
python "$p/test_late_move.py" -v
python "$p/atomic_mate_probe.py" $env:BOOOT_TEST_ENGINE build/search_lmp/repeat_01 --option LateMovePruning
```
