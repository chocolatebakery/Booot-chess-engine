# Score sharing in the last two plies

December 24, 2026. **Maintain root split by default.** The experimental option `BoootSharedTT` reduced the time of [BoootSMP](SEARCH_SMP_20261224.md) by 31.5% to D8. The current root division has reached this depth in less time. The strength in games remains unmeasured.

## Results with Gen01 v00

| Six thread search | D7 | D8 | Nodes to D8 | Average depth at 150 ms |
|---|---:|---:|---:|---:|
| Root division | 2.566 s | 7.197 s | 10 201 386 | 7,30 |
| BoootSMP | 4.695 s | 14.431 s | 48 931 094 | 6,85 |
| BoootSMP with BoootSharedTT | 2,916 s | 9,889 s | 33 137 172 | 7,26 |

The [test](tests/atomic_smp_probe.py) used 23 general positions, excluding `game_44` by early mate stop, 16 MiB of Hash, `PersistentTT=false` and `BoootProbCut=off`. After heating, we performed two rounds in reverse order without diagnosis. Times are the median of sums per round from `go` to `bestmove`. The clock average includes 46 mode searches. Nodes include interrupted work and come from a third passage with diagnoses.

We registered 600 878 external cuts in 2 093 588 consultations with D7 and 1 552 790 in 7 564 712 consultations with D8. With 150 ms, the mean difference between the current division and the new option was only 0.04 plies. The two rounds and this small sample do not allow to conclude that the modes have equivalent force. We didn't start a SPRT.

## Implementation

The original Booot uses a global TT. The [audit](SEARCH_SMP_TT_AUDIT_20261224.md) found disagreements from three remaining plies. So we preserved the private tables and added a common score table limited to one or two plies. The option depends on `BoootSMP=true`, advanced Atomic search, charged neural network and at least two workers. Active evaluation corrections disable sharing because each worker learns their own.

In [uAtomicSearchAdvanced](uAtomicSearchAdvanced.pas), the position has to pass the terminal result tests and private consultation before you can use an external score. We only accept null windows, exactly the same depth, different author, complete key, neural network, repeat history and other `CompatibleScore` conditions, including the same plies watch below 90. The publication rejects scores in the mate band of any sign. A lower limit has to reach beta and a higher limit has to stay alpha or below. Isolated checks of null move, singular and ProbCut continue without access to the common table.

The input takes 32 bytes. The move field identifies the author in the shared copy. Sorting continues to use the suggestions of separate moves. Reading and writing protect the complete record with one of 256 blocks. If the lock is busy, the query fails or the writing is omitted immediately.

[coordinator](uAtomicUci.pas) reserves an eighth of Hash's budget for the common part. Capabilities are rounded down to two powers. With six workers and 16 MiB, the experimental version used 12 private MiB and 2 shared MiB. When there were only five workers, he used 10 private MiB and 2 shared MiB. The limit is the same in all three ways. Effective capabilities may vary. Synchronization metadata and play suggestions are out of the budget of entries, as in the previous BoootSMP.

The shared table is born in each `go` and is released after the auxiliaries join, even with `PersistentTT=true`. The `info string sharedtt` line shows the private and common bytes, queries, writing and cuts.

## Verification

The final evaluations coincided between one thread, root division and sharing in the 24 tactical positions to D5 and in the eight general positions to D6 without LMR. In the diagnostic passage of the 23 general positions with LMR, there were four D7 and three to D8 play differences between root division and sharing. We repeated these seven cases without LMR and the three modes coincided in the move and score. This does not guarantee general equivalence of a selective search.

They passed 55 Python tests, including [new option](tests/test_shared_tt.py) and the previous audit, and five Pascal test programs. The [collision test](tests/test_shared_tt.pas) forces a single input and also checks windows, depth, authorship, neural network, mates, history and rule of 50 moves. The benth kept 197 326 nodes. Local Windows x64 validation with FPC 3.2.2.

## Reproduction

Checkpoint `checkpoint/pre-shared-smp-20261224` points to `5650234`. We preserved the previous executable on `build/search_smp/release/booot_atomic.exe`. The candidate in `build/search_shared/candidate/booot_atomic.exe` has SHA-256 `c7d1c6f2a5f41a202eafacc18e8508c89bf966b916d9f544a40229cd763017de`. The manifests and records are in `build/search_shared/{d7,d8,clock150}` and the controls in `safety.json` and `no_lmr.json` in the upper folder.

At the project root, in CMD, choose new output directories.

~~~cmd
set "BOOOT_TEST_NET=%CD%\nets\gen01_v00.nnue"
set "BOOOT_TEST_ENGINE=%CD%\build\search_shared\candidate\booot_atomic.exe"
python Booot-chess-engine\tests\test_shared_tt.py -v
python Booot-chess-engine\tests\atomic_smp_probe.py "%BOOOT_TEST_ENGINE%" build\shared_repeat\d7 --shared
python Booot-chess-engine\tests\atomic_smp_probe.py "%BOOOT_TEST_ENGINE%" build\shared_repeat\d8 --shared --depth 8
python Booot-chess-engine\tests\atomic_smp_probe.py "%BOOOT_TEST_ENGINE%" build\shared_repeat\clock150 --shared --movetime 150
~~~
