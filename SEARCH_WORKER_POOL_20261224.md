# Reuse of workers in Atomic search

December 24, 2026. **`BoootWorkerPool` It's turned off by default.** Reuse reduced time to fixed depth. With clock, the average depth of the two versions of six threads was equal. The measurement of time does not allow us to conclude that there has been a gain in strength.

## Implementation

[Original Booot](uThread.pas#L101) keeps workers waiting for tasks in their search cycle. In [uAtomicUci.pas](uAtomicUci.pas), the experimental option reuses workers between depths of the same `go` command. Each group receives a worker when the first iteration reaches the parallel phase. Two automatic replacement events per worker signal the next task and the completion of the current task. Workers are blocked between tasks without occupying the CPU to consult a variable.

The coordinator continues to search for the first serial move and divide the remaining into fixed groups. TT, ordination histories and correction maintain association with the group. Before each task, the coordinator replaces the board, the allowed moves, the lower limit and diagnostic counters. It only collects results after the conclusion of all groups. The last full PV remains available in case of interruption.

The end of `go` wakes up and finishes the workers before releasing the tables and the historical ones. Limiting the duration to a search allows you to change the neural network, root constraints, hash and number of threads between searches. The option does not affect the search for one thread or datagen. There's no competing writing on the same TT. Checkpoint `checkpoint/pre-worker-pool-20261224` points to `01c592d`.

## Results with Gen01 v00

Ryzen 5 3600XT, Windows x64, Free Pascal 3.2.2, six threads, 16 MiB of total hash, `PersistentTT=false`, `BoootProbCut=off`. We used the 23 positions of [parallel audit](SEARCH_PARALLEL_20261224.md), with heating and alternating order. Each time is the median of the sum of time between `go` and `bestmove` of the 23 positions per round, without diagnoses.

| Depth | Rounds | Previous Executable | New, off | New, on | Variation on vs. off |
|---|---:|---:|---:|---:|---:|
| 7 | 4 | 2 743 ms | 2 697 ms | 2 565 ms | −4,86% |
| 8 | 2 | 7 454 ms | 7 418 ms | 7 233 ms | −2,49% |

The three configurations reproduced all moves, scores, node counts and PV in each iteration. Each round the D7 had 3 399 704 nodes and each round the D8 had 10 201 386. The time differences are local, with few repetitions to D8.

### Cost of coordination

In two separate rounds with `SearchDiagnostics=true`, the D8, the engine created 2 144 workers without reuse and 268 with reuse, adding the 46 searches. The table shows averages per position, accumulated over all depths.

| Interval in ms | Off | On |
|---|---:|---:|
| First move search | 182,81 | 182,50 |
| Preparation and launch of groups | 4,33 | 0,78 |
| Coordinator waits after last launch | 154,30 | 153,40 |
| Release of tasks | 0,12 | 0,29 |
| Distance between the first and last group to finish | 108,66 | 109,39 |

The UCI `info string parallel` line identifies the mode, number of groups, created workers, parallel phases and clock frequency in `hz`. The times are in ticks. `serial`, `dispatch`, `wait` and `release` measure the first four lines. `spread` adds the difference between the first and last completion in each phase. The coordinator's wait includes useful search. Some groups already search during launch. `work` sums up the duration of searches for all groups and `idle` sums up the interval between the end of each group and the last to finish. These last metrics overlap with wall time.

### Clock

We repeat each position twice with 5 100 ms per side, increment of 100 ms, `ucinewgame` before each position and diagnostics enabled. For each mode, we added the nodes of the iterations interrupted and divided by the total number of the 46 searches. The sample differs from the openings of the previous SPRT.

| Settings | Average depth | Research with nodes in incomplete iteration | Fraction of incomplete nodes |
|---|---:|---:|---:|
| A thread | 8,30 | 8/46 | 6,83% |
| Six, no reuse | 8,46 | 15/46 | 10,18% |
| Six, with reuse | 8,46 | 16/46 | 11,48% |

The launch got cheaper. The dispersion between the completion times remained high. The next experiment should measure the cost per move of the root in the previous iteration and compare a split by cost with the current division into rotation. Changing a group move can change private TT and sorting, so it will be necessary to re-validate force, mates and search limits.

## Validation

They passed the five root multithreading tests and 33 engine repository tests, including the five new re-use tests. Cover cancellation, exchange of options, search restart, global limit of nodes, persistent TT, counters, mates and special moves. The benth kept 197 326 nodes. The instrumental profile of the previous audit reproduced D4 the 23 positions in the modes of one thread with and without aspiration and six threads. We validated the Win64 executable. The Linux execution remains unchecked.

## Reproducing the test in CMD

The test executable is in `build/search_pool/candidate/booot_atomic.exe`, SHA-256 `100dde06693293c41e092ce2680b0425ea37c27993e16aaba91831e851a141da`. The previous executable, the neural network and its hashes are in [ProbCut log](SEARCH_PROBCUT_20261224.md). The local files for each round and the summaries are in `build/search_pool/d7` and `build/search_pool/d8`.

At the project root, use new output folders to repeat [measurement](tests/atomic_pool_probe.py) and [tests](tests/test_worker_pool.py).

~~~cmd
set "BOOOT_TEST_NET=%CD%\nets\gen01_v00.nnue"
set "BOOOT_TEST_ENGINE=%CD%\build\search_pool\candidate\booot_atomic.exe"
set "BASE=%CD%\build\search_probcut\candidate\booot_atomic.exe"
python Booot-chess-engine\tests\test_worker_pool.py -v
python Booot-chess-engine\tests\atomic_pool_probe.py "%BOOOT_TEST_ENGINE%" "%BASE%" build\search_pool\repeat7
python Booot-chess-engine\tests\atomic_pool_probe.py "%BOOOT_TEST_ENGINE%" "%BASE%" build\search_pool\repeat8 --depth 8 --rounds 2 --clock-rounds 0
~~~
