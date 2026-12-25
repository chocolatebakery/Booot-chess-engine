# Distribution of root moves by cost

December 24, 2026. **Keep `BoootRootBalance=false` and `BoootWorkerPool=false`.** Checkpoint `checkpoint/pre-root-balance-20261224` points to `cf20b44`. The previous executable continues in `build/search_pool/candidate/booot_atomic.exe`.

## Hypothesis

In [Run Parallel](uAtomicUci.pas), the coordinator seeks the first serial move and distributes the rest by groups. Everyone has to finish to publish the new principal variation. The [previous measurement](SEARCH_WORKER_POOL_20261224.md) showed that the interval between the first and last group to complete remained high even if it reused workers. The hypothesis was that the number of nodes per play in the last iteration would reduce this interval.

This is an experience of root division in Atomic. The [Original Booot](uSearch.pas#L292) uses another organization, with independent iterations and global TT. The experience maintains the groups with TT and private history, the first serial move and the ordering of each group.

## Algorithm

1. Each task counts the nodes per move in [AtomicAdvancedSearch](uAtomicSearchAdvanced.pas), including the second PVS search when there is alpha improvement. The cost is identified by the complete encoding of the move, including the promotion piece.
2. The coordinator waits for all tasks. Only a complete iteration can provide the next estimate. An interruption does not replace the last published PV. Costs last only one `go` command.
3. [distributor](uAtomicRootBalance.pas) keeps the usual rotation up to D5. From D6, if the first move changed or missing data, it returns to rotation. The first move is searched with a different window, so its cost does not enter the parallel phase forecast.
4. With the first steady move, part of the previous groups. If the expected load of the heavier group is at least twice the lightest load, it evaluates the transfer of a single move between them. Protects the most expensive move, chooses the transfer that brings the two loads closer together and requires an expected reduction of at least 10% of the maximum of that pair. The thresholds are experimental. Keeping a move on the heavy group prevents the transfer from creating an empty group.

The reference mode, one thread and roots with less than two groups do not use the distributor. The `searchmoves` filter precedes distribution. The rules of Atomic, neural network or search parameters have not changed. Changing a group move can change the order and information available in TT.

## Exploratory tests

We kept the local copies in `build/search_balance`, with the sources and records of each version. The D8 with six threads and reuse, the rotation visited 10 201 386 nodes. The distribution of all moves in decreasing order of cost for the lower load group (`candidate`) visited 12 722 051. The second essay (`stable`) preserved the groups and transferred at most one play by depth, but allowed changes to the D2 and changed the first move when the PV changed. He visited 11 085 508 nodes. The version with the above protections (`release`) visited 10 435 223. Measurements use the same cases, so comparison between prototypes is exploratory.

## Comparison of the four configurations

| Sample | Rotation | Reuse only | Redeal only | Both | Both vs. rotation |
|---|---:|---:|---:|---:|---:|
| 23 general positions on D7 | 2 856 ms | 2 822 ms | 2 913 ms | 2 810 ms | −1,61% |
| 23 general positions on D8 | 7 764 ms | 7 787 ms | 8 248 ms | 8 072 ms | +3,97% |
| 32 Fairy to D7 openings | 5 401 ms | 5 125 ms | 5 540 ms | 5 370 ms | −0,58% |

The book `weather-factory/atomic-p4-f12.epd` provided a second sample without replacement, with the seed 20261225. The files of the three series were in `build/search_balance/d7`, `d8` and `book`. Reuse of workers kept the tree for each type of distribution. Off distribution reproduced iterations from `cf20b44` to D7 and D8 with and without reuse.

| Sample | Transfers | Nodes with rotation | Us with redistribution | Fraction of the largest group before → later |
|---|---:|---:|---:|---:|
| General to D7 | 9 | 3 399 704 | 3 399 181 | 31,06% → 31,19% |
| General to D8 | 19 | 10 201 386 | 10 435 223 | 28,35% → 29,40% |
| Fairy to D7 | 9 | 6 241 976 | 6 342 993 | 35,80% → 35,91% |

The times have few repetitions, but the imbalance measured in nodes increased in the three series. The cost of a move can change when changing groups, order or window. Measurement does not separate these effects. **We shut down the experience without SPRT.** The next structural experience should compare root division with independent iterations inspired by the original Booot. Before sharing scores, test play suggestions with legal validation and synchronized publication.

## Validation

In general positions, the two distributions coincided in the move and final score. In the book there was a difference in 32 openings. In the index position 3225, the D7, the rotation chose `g1f3` (+71 cp) and the redistribution `g2g3` (+51 cp). Both chose `g1f3` (+71 cp) to D8 and diverged again to D9. Without LMR, D7, all chose `g1f3` (+57 cp), but in this execution the option did not transfer moves. So we also checked `opening_26`, `opening_41` and `game_1_ply_16` without MRLs, with real transfers. The scores coincided in all iterations up to D7.

The [Pascal test](tests/test_root_balance.pas) verified costs with PVS repetitions, interruption, empty groups, cost draws and 64 groups. They passed 42 Python tests, including those of [root distribution](tests/test_root_balance.py), promotions, mates, persistent TT, cancellation and global limit of nodes. The benth kept 197 326 nodes. Validation was done on Windows.

## Reproduction

Ryzen 5 3600XT, Windows x64, Free Pascal 3.2.2, Gen01 v00, six threads, 16 MiB of total hash, `PersistentTT=false`, `BoootProbCut=off`. The executable is `build/search_balance/release/booot_atomic.exe`, SHA-256 `49361717cde5a705a89c7c63b8c1e40658b9422e9db062a0f48bc203594a8052`. The manifests include the neural network identifier and complete positions.

The [test](tests/atomic_balance_probe.py) uses two rounds in reverse order after heating. Each time is the median of the time sums from `go` to `bestmove` of each round. The third passage with diagnostics serves to verify the search and measure the load, staying out of time. The UCI `info string rootbalance` line records complete iterations with samples, used plans, transfers, parallel nodes and sum of maximums per iteration. The fraction of the largest group is `largest / groups`, without the nodes of the series play.

At the project root, in CMD, choose new output directories.

~~~cmd
set "BOOOT_TEST_NET=%CD%\nets\gen01_v00.nnue"
set "BOOOT_TEST_ENGINE=%CD%\build\search_balance\release\booot_atomic.exe"
python Booot-chess-engine\tests\test_root_balance.py -v
python Booot-chess-engine\tests\atomic_balance_probe.py "%BOOOT_TEST_ENGINE%" build\search_balance\repeat7
python Booot-chess-engine\tests\atomic_balance_probe.py "%BOOOT_TEST_ENGINE%" build\search_balance\repeat8 --depth 8
python Booot-chess-engine\tests\atomic_balance_probe.py "%BOOOT_TEST_ENGINE%" build\search_balance\repeat_book --epd weather-factory\atomic-p4-f12.epd
~~~
