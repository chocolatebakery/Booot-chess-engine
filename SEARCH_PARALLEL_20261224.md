# Booot-Atomic Parallelism

December 24, 2026. **Six threads hit D7 and D8 Faster on this machine.** A D8, the search ended before the version of one thread in 20 of the 23 positions. At 5+0.1, the SPRT between 0 and +30 Elo was inconclusive after 120 pairs. This audit keeps the `e2ae369` engine, with `checkpoint/pre-parallel-audit-20261224` checkpoint on `5a6e003`.

## Architecture

In the original Booot, [CopyThread and Idle_loop](uThread.pas#L81) keeps workers alive with copies of the root, board and tree. Each assistant performs [Iterate](uSearch.pas#L292), with aspiration and global TT. [Think](uSearch.pas#L427) considers depth and score when choosing the answer.

In Atomic, [Run Parallel](uAtomicUci.pas#L660) looks for the best previous game in series and uses the score as the lower limit. Distributes the remaining moves by fixed groups in rotation. It creates tasks at every depth and expects them all to end. The first move uses the zero group table before starting the groups. Each group has TT and private history. The groups receive the initial limit, without spreading improvements between them during iteration. Each [group search](uAtomicSearchAdvanced.pas#L1900) opens the window for the first move and uses PVS in the remaining ones.

Root aspiration only acts with one thread. So we also measure one thread with open window. This control maintains the sequential root and helps interpret differences in the number of nodes and TT cuts.

## Time to depth

Ryzen 5 3600XT, Windows x64, Gen01 v00, `Hash=16` MiB total, `PersistentTT=false`, `BoootProbCut=off`. We used [executable and neural network identified by SHA-256](SEARCH_PROBCUT_20261224.md). The times measure from `go` to `bestmove` with process already started, including allocation and coordination. They are medians of four series to D7 and two to D8, with heating and inversion of order between consecutive series. Each series covers the same 23 positions, without clock or nodo limit. SPLs are the median quotient between nodes and total time of each series.

| Threads | D7(s) | D7 nodes | D7 kN/s | D8(s) | D8 nodes | D8 kN/s | Acceleration D8 |
|---|---:|---:|---:|---:|---:|---:|---:|
| 1 | 3,556 | 2 603 028 | 732 | 11,285 | 8 246 738 | 732 | 1.00× |
| 2 | 3,187 | 2 899 417 | 910 | 8,660 | 8 164 924 | 945 | 1.30× |
| 4 | 3,125 | 3 401 048 | 1 088 | 8,043 | 9 837 894 | 1 224 | 1.40× |
| 6 | 2,739 | 3 399 704 | 1 241 | 7,325 | 10 201 386 | 1 393 | 1.54× |
| 8 | 3,212 | 4 127 019 | 1 285 | 9,098 | 12 044 439 | 1 324 | 1.24× |
| 1 without aspiration | 3,200 | 2 334 556 | 729 | 9,098 | 6 751 345 | 742 | 1.24× |

D8, six threads processed 1.90 times more nodes per second and visited 23.70% more nodes. Time's down 35.1%. Against one thread without aspiration, the acceleration was 1.24×. The difference of nodes includes changes in the order of moves, reassessments and reductions. The D8 with six threads, changed two best moves and five scores in relation to the normal configuration of one thread. You can't infer link to these measurements.

## Distribution and transposition table

A separate compilation accounted for the numbers of the first move and the groups and recorded positive-deep TT score queries. Before accepting the counters, the test required the same nodes, depths, scores, PV and best playable play on each iteration. The times of this compilation are out of measurement.

| D8 | Serial knots | Largest group | Key found | Cut by TT | Overlay by position | With history |
|---|---:|---:|---:|---:|---:|---:|
| 1 | — | — | 58,35% | 16,23% | — | — |
| 2 | 32,52% | 59,72% | 40,47% | 8,91% | 5,05% | 1,08% |
| 4 | 25,82% | 42,24% | 37,60% | 8,87% | 6,26% | 0,85% |
| 6 | 28,31% | 28,35% | 36,72% | 8,49% | 6,44% | 0,92% |
| 8 | 27,79% | 32,37% | 36,22% | 8,23% | 6,47% | 1,09% |
| 1 without aspiration | — | — | 46,75% | 9,35% | — | — |

- **Serial knots** is the fraction of nodes of the first move of the root, added over all iterations. **Largest group** sums up the maximums of each iteration and divides by the nodes of the parallel phase. These values measure work in knots. The individual waiting time was not measured.
- **Key found** includes single-play entries. **Cut by TT** requires that [ProbeScore](uAtomicSearchAdvanced.pas#L484) have returned a score. The denominator of both is the number of score queries. The D8 with six threads there were 2 163 052 consultations and 183 730 cuts.
- In each `go`, we count each combination of key and depth remaining once per table. Overlay is the fraction of these local combinations that exceeds global union. The last file repeats the calculation including the history key and the 50-play counter. With six threads there were 17 279 repetitions in 1 887 016 combinations. D7 was 2.63% with a history and 8.10% without it. Measurement excludes quiescence and repeated visits within the same table. Real reuse still depends on window, limit and temporal order.
- The budget is fixed. [AcquireTable](uAtomicUci.pas#L234) divides it into the actual groups and roundes each table down to a power of two entries. With six threads, the effective total was 12 MiB in 20 positions, 10 MiB in two and 16 MiB in one. With eight threads were 16 MiB in 21 positions and 10 MiB in two. The searches with one, two and four threads used 16 MiB in 23 positions.

## Result in departure

In `build/search_parallel/sprt_01`, Gen01 v00 played six against one thread, one match at a time, at 5+0.1. The total budget was 16 MiB of hash per engine. The only different UCI option was `Threads`. The choice of root search also changes the use of aspiration, time reserve and mate stop.

| Six threads | Wins | Draws | Losses | Points | Score |
|---|---:|---:|---:|---:|---:|
| White | 77 | 13 | 30 | 83,5/120 | 69,58% |
| Black | 34 | 12 | 74 | 40/120 | 33,33% |
| Total | 111 | 25 | 104 | 123,5/240 | 51,46% |

The White scored 68.13 percent of the points. The pentanomial `[12, 10, 71, 13, 14]` gives 27 pairs earned by six threads, 71 tied and 22 lost. There were 70 pairs with a win on each side and one with two draws. The score is equal to +10.14 Elo observed. The accumulated LLR was −1.392, −1.267, −0.935 and **−0,541**. No lot crossed ±2,944. We maintain the current configuration and complete this test without accepting H0 or H1.

### First decision out of the book

We compared the White in the two games of each opening, after eight plies, always with 5 100 ms on each clock. The depth published before `bestmove` averaged 7.50 with six threads and 7.76 with one. In ten pairs, at least one engine announced mate in the last iteration completed. The parallel search to find mate, which reduces the average. We kept all the games on SPRT.

In the remaining 110 pairs, six threads reached deeper in 19 openings, at the same depth in 69 and less deep in 22. The averages were **7,86 with six threads and 7,88 with a**. The first move out of the book changed in 21 cases. The mean time between `go` and `bestmove` was 553.2 and 562.5 ms, respectively. In the 70 pairs in which both concluded D8, the median time to publication of this depth were 285.0 and 407.5 ms. This subset selects positions in which the two engines were able to finish D8.

In the same 110 pairs, in 62 searches with six threads there were additional nodes after the last complete iteration. The difference between the final total of `info nodes` and the cumulative count of the last line `info depth` was **17 234 526 Nodes in 76 951 540 (22,40%)**. The search only publishes the new PV when all groups are finished. The median interval between the last depth publication and `bestmove` was 133 ms with six threads and 1 ms with one. The search for one thread does not emit the same final count with the diagnoses off. These intervals include coordination and communication and do not isolate the cost of waiting for groups.

### Validation

The eight hashes on the manifest match. The records and PGNs confirmed the UCI options, the neural network, the 120 color-changed openings, the legal moves and the results. There were no losses by time or process failures. The decimal recalculation of the LLR coincided in the four batches with error less than 10⁻¹³.

Fairy and python-chess confirmed the two `0000` endgames in games 25 and 26 of lot 4. The first ended in matt and the second by explosion of the black king. They both gave the White their victory. The pair was worth a point to each engine. Excluding it would give LLR −0.523, still inconclusive.

## Security and next steps

In `game_44`, the parallel mode ends at D5 with mate in four by `e1a5`. The thread mode continues up to D7 with the same result. We measured this position separately to avoid comparing different depths. In the 24 cases of matt to D5 and in `game_44` to D7, the five settings maintained signal and mate distance. In two cases there were different mate choices in one, confirmed with python-chess. They passed the five multithreading tests and the four tool tests.

1. Measure the nodes of interrupted iterations in both modes with diagnostics enabled. Separate the time of the first move, creation of tasks, execution of each group and waiting for the coordinator.
2. Test first persistent workers and a split of moves that takes into account the previous cost. Measure job creation and imbalance separately. Preserve node limits, cancelation and the last full PV.
3. The original model of independent iterations with shared TT is feasible as an experience in Pascal. The overlap with history is small in this root division and can change with Lazy SMP. Before sharing scores, test play suggestions with synchronized publication and legal validation. An entry of 32 bytes written field to field allows inconsistent readings between threads. Keep track of history, clock, neural network and options. The audit does not alter the production TT.

## Reproducing the test in CMD

Use new folders. The profile requires Free Pascal 3.2.2 in `C:\lazarus\fpc\3.2.2\bin\x86_64-win64`. [measurement](tests/atomic_parallel_probe.py) uses the game executable. [profile](tests/atomic_parallel_profile.py) only changes copies in an isolated build directory.

~~~cmd
set "BOOOT_TEST_NET=%CD%\nets\gen01_v00.nnue"
set "ENGINE=build\search_probcut\candidate\booot_atomic.exe"
python Booot-chess-engine\tests\atomic_parallel_probe.py "%ENGINE%" build\search_parallel\repeat7 --wide
python Booot-chess-engine\tests\atomic_parallel_probe.py "%ENGINE%" build\search_parallel\repeat8 --wide --depth 8 --rounds 2
python Booot-chess-engine\tests\atomic_parallel_profile.py build\search_parallel\repeat8 build\search_parallel\repeat_profile8
~~~

Local measurements are in `build/search_parallel/d7_23` and `d8_23`, profiles validated in `profile7_c` and `profile8`. The first prototype of the key counter had a conflict of names in Pascal. Preliminary profile `profile7_b` has been discarded. The corrected version verifies that each cut also registered a key found.

The [SPRT](tests/blast_sprt.py) uses one match at a time, 5+0.1, 16 MiB per engine, changed colors, lots of 30 pairs and up to 120 pairs. We chose 0 against +30 Elo to look for a substantial gain with six threads. Nominal errors are 5%. The eight-game technical trial with the four reserved openings confirmed the options, neural network and PGNs. The test was performed during other checks and is outside the force test.

~~~cmd
python Booot-chess-engine\tests\blast_sprt.py --option Threads --concurrency 1 --output build\search_parallel\sprt_02
~~~
