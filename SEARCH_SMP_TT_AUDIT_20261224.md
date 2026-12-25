# Sharing scores among BoootSMP workers

December 24, 2026. **It is worth testing cuts limited to the nodes with one or two plies remaining.** The audit did not apply any external cut. The game engine continues with root division and `BoootSMP=false`.

## Results

We used Gen01 v00, six threads, 16 MiB of private TT in total, `PersistentTT=false`, `BoootProbCut=off` and two tickets per series. The general series cover the 23 positions of [SMP test](SEARCH_SMP_20261224.md). The tactical series uses the 24 positions of [atomic_mate.fen](tests/atomic_mate.fen). D7 and D8 indicate the depth requested at the root. The file ‘up to 2’ refers to the remaining depth in the consulted node.

| Series | Hypothetical cuts checked | Opposite decisions | Checked up to 2 | Opposite up to 2 | Different Scores Up to 2 |
|---|---:|---:|---:|---:|---:|
| General D7 | 3 430 603 | 266 | 3 229 008 | 0 | 39 147 |
| General D8 | 9 131 402 | 883 | 8 566 127 | 0 | 214 835 |
| Tactics D6 | 2 605 600 | 0 | 2 475 858 | 0 | 78 |
| General D7 without MRLs | 10 642 732 | 0 | 10 038 265 | 0 | 197 062 |

Each decision compares the external score, adjusted to the reader's ply, with the result of the local search in the same null window. They're opposite when only one of the scores hits beta. In the first trial D7 in `opening_26`, worker 5 published a lower limit of −69. The main one had beta of −69 and found −70 to four plies remaining. A cut would have changed the answer to the window.

All 1 149 LMR-opposed decisions occurred from three remaining plies. Control without LMR points to an interaction with selectivity and the order of moves. The tree changes when turning off LMR, so the control does not isolate a single cause. **Keep LMR.** Even when the two scores fall from the same side of the window, the numerical difference can affect future limits and the father's search. The D8 had 987 070 checks with at least one score in the mate band, 499 numerical differences and zero opposite decisions in this subset.

## How much work was under these nodes

We counted the descendants actually visited in the local search. When a father and a son meet the same criteria, we only count the father's tree. The query node has already been visited and is left out. The denominator includes all the workers' notions, including interrupted work.

| Series | Same decision, any depth | Same decision up to 2 | Same score up to 2 |
|---|---:|---:|---:|
| General D7 | 76,82% | 60,74% | 59,84% |
| General D8 | 72,94% | 49,35% | 47,94% |
| Tactics D6 | 76,99% | 66,93% | 66,93% |
| General D7 without MRLs | 80,17% | 55,35% | 53,85% |

These percentages describe the tree observed. The local score is only known after searching. In fact, cutting would change the order of publication, availability of entries, statistics and the following searches. The instrumentation also changes the schedule. You can't infer acceleration or a link to these numbers.

## How We Measured

The [script](tests/atomic_smp_tt_audit.py) creates isolated copies of the sources and inserts [Pascal instrumentation](tests/smp_tt_audit.inc) only in those copies. Checkpoint `checkpoint/pre-smp-tt-audit-20261224` points to `d4d9a47`. The game executable in `build/search_smp/release` maintains the SHA-256 `673df8abba7eb71ba4934d014a1df36a645a6cc2290f70569505d83687a8ac13`.

Each `go` begins with 65 536 empty auxiliary entries, outside the private TTs budget. The last script replaces the previous entry in the same index. There are 64 critical sections to copy complete entries. The reader uses a local copy and never directly consults another worker's TT. The neural network and configuration are common to that `go`. We exclude active evaluation corrections because each worker learns their own.

We only consult after the terminal tests, the immediate wins configured and the private cuts. We require null window, positive depth, plies clock less than 90, TT and neural network present. The code checks different author, complete key, clock, repetition history and compatibility via `CompatibleScore`. We require equal depth, convert matt distances with `FromTableScore` and check the lower limit, higher or exact value. Auxiliary searches without SMP context are excluded.

The D8, of 19 835 619 eligible consultations, 13 174 850 found the same key written by another worker. The filter sequence rejected 858 377 per watch, 2 468 250 per history, 654 735 per depth and 62 059 by window limit. Of the 9 131 429 candidates, 27 were interrupted. Each rejection counts only on the first filter that fails.

To control the effect of the instrumentation, two copies of D6 ignored suggestions for external moves and let all workers finish. In eight positions coincided the records per worker, the signatures of the sequence of keys, depths and windows, the PV and the final result. The instrumented copy verified 257 052 opportunities. In the main series we kept the suggestions and the normal stop of the BoootSMP. The number of opportunities varies between executions.

## Reproduction

Windows x64, FPC 3.2.2. In CMD, from the project root, choose new folders. The original results are in `build/smp_tt_audit` in the `d7`, `d8`, `mates` and `d7-no-lmr` subfolders. Each folder contains the manifest, UCI records per position, totals and diagnostic executable. The `info string conflict` lines hold the first disagreement of each worker by search.

~~~cmd
set "BOOOT_TEST_NET=%CD%\nets\gen01_v00.nnue"
set "BOOOT_TEST_ENGINE=%CD%\build\search_smp\release\booot_atomic.exe"
set "PROBE=Booot-chess-engine\tests\atomic_smp_tt_audit.py"
python "%PROBE%" build\smp_tt_repeat\d7 --verify
python "%PROBE%" build\smp_tt_repeat\d8 --depth 8
python "%PROBE%" build\smp_tt_repeat\mates --depth 6 --mates
python "%PROBE%" build\smp_tt_repeat\d7-no-lmr --no-lmr
set "BOOOT_AUDIT_ENGINE=%CD%\build\smp_tt_repeat\d7\live\bin\booot_atomic.exe"
python Booot-chess-engine\tests\test_smp_tt_audit.py -v
~~~

The next test shall restrict the sharing to null windows with one or two remaining piles, maintain context checks and initially exclude matt scores. First compare tactical correction and then time in equivalent memory conditions, including the shared table in the budget. Root division remains the performance reference.
