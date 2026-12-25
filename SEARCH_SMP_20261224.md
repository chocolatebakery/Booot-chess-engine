# Independent Iterations in Booot-Atomic

December 24, 2026. **Keep `BoootSMP=false` and the root division by default.** The experimental version required more than twice the time to D8. Cost measurement justifies delaying SPRT. The difference of Elo remains unknown.

## What we got from Booot

In [Original Booot](uSearch.pas#L420), `Think` prepares the assistants with `CopyThread`, executes `Iterate(1)`, interrupts the other workers and compares the completed depths. A draw favors the highest score. We applied this criterion in [RunSMP](uAtomicUci.pas). In equal depth and score is the first worker, starting with the main one.

With `SearchMode=atomic`, `Threads>1` and `BoootSMP=true`, each worker runs the entire root through the same `Iterate` of the search with one thread. It preserves its PV, suction windows, history, accumulators and TT. Only a complete iteration, at the required depth and inside the window, can replace the stable PV. The main one controls the watch and the reservation. A limit of nodes is valid for the set. After joining the auxiliaries, the principal publishes the winning PV and a single `bestmove`. If no one finishes D1, chooses a legal move from the allowed list.

Terminal detection and `searchmoves` filtering precede launch. We limit workers to the number of moves allowed. The D1, if a private suggestion is missing, each assistant gives priority to the move of its index in the filtered list. This initial variation seeks to prevent workers from repeating exactly the same tree. `BoootWorkerPool` and `BoootRootBalance` only apply to root division.

## Sharing limit

The original has a global TT. Here, `Hash` remains the total budget of private TTs. A [auxiliary table](uAtomicSMP.pas) per `go` command adds 1 024 metadata entries out of that budget. A critical section protects reading and writing from the entire entry. The complete key has to match and the author has to be another worker. From three remaining plies, a completed node can publish the move that raised alpha. A deeper entrance is protected.

In [Search](uAtomicSearchAdvanced.pas), the suggestion only participates in sorting the generated list when a private move is missing. The validation of silent moves, Atomic SEE and private conditions of running and singular extension are maintained. Auxiliary verification searches are isolated. There is no transfer of scores, limits or repetition history. The order of arrival of the suggestions may change the tree with LMR.

With `SearchDiagnostics=true`, `smpworker` shows the completed total nodes and iteration nodes of each worker. The `smp` line identifies the winner (zero is the principal), the depth, the queries that returned an external suggestion and the accepted writings. A successful consultation does not prove that the move changed order or saved work. The final PV indicates the sum of the completed iteration nodes. `search end` also includes the interrupted nodes.

## Local measurements

Windows x64, Ryzen 5 3600XT, FPC 3.2.2, Gen01 v00, 16 MiB of total hash, `PersistentTT=false`, `BoootProbCut=off`. We used the same 23 general positions from the previous test, excluding `game_44` by early mate stop. After heating, we did two rounds in reverse and a third with diagnostics. Times are the median of sums per round from `go` to `bestmove`. The average depth at 150 ms includes 46 undiagnosed searches. The node file uses separate passage with diagnostics and includes interrupted work.

| Search | D7 | D8 | Nodes to D8 | Average depth at 150 ms |
|---|---:|---:|---:|---:|
| A thread | 3.413 s | 10,668 s | 8 246 738 | 6,80 |
| Current division, six threads | 2,524 s | 6.994 s | 10 201 386 | 7,35 |
| BoootSMP, six threads | 4.517 s | 14.517 s | 50 612 523 | 6,76 |

D8 recorded 54 192 external suggestions and 318 489 written. The auxiliaries won seven tiebreakers by score. At 150 ms, in the passage of diagnosis, an auxiliary arrived a depth beyond the main in five positions. Together, the workers researched 4.96 times the nodes of the current division to D8. This test does not separate the cost of synchronization from repeated work.

In the passage of diagnosis there were differences in play compared to the current division in two positions the D7 and one to D8. We repeat all three without LMR. The three modes coincided in `opening_166` (D7, `g1f3`, −85 cp), `game_7_ply_16` (D7, `h2h4`, −160 cp) and `opening_73` (D8, `d2d4`, +133 cp). Results on `build/search_smp/no_lmr.json`.

46 Python and [Pascal test of suggestions](tests/test_smp_hints.pas) tests passed. The coverage includes 24 tactical positions at D5, eight positions without LMR at D6, repetition, explosion, subpromotions, persistent TT, cancellation and 64 workers at a root with 88 legal moves. The benth kept 197 326 nodes. Validation of this version was done on Windows.

## Reproduction

Checkpoint `checkpoint/pre-booot-smp-20261224` points to `a213b1c`. The previous executable continues in `build/search_balance/release/booot_atomic.exe`. The candidate has SHA-256 `673df8abba7eb71ba4934d014a1df36a645a6cc2290f70569505d83687a8ac13`. The neural network has SHA-256 `d79ee2299cfe36e4414994c40df470a97da780eaab4e5aa31eb505e2e07af31c`. The manifests and records are in `build/search_smp/{depth7,depth8,clock150}`.

At the project root, in CMD, choose new output directories.

~~~cmd
set "BOOOT_TEST_NET=%CD%\nets\gen01_v00.nnue"
set "BOOOT_TEST_ENGINE=%CD%\build\search_smp\release\booot_atomic.exe"
python Booot-chess-engine\tests\test_booot_smp.py -v
python Booot-chess-engine\tests\atomic_smp_probe.py "%BOOOT_TEST_ENGINE%" build\search_smp\repeat7
python Booot-chess-engine\tests\atomic_smp_probe.py "%BOOOT_TEST_ENGINE%" build\search_smp\repeat8 --depth 8
python Booot-chess-engine\tests\atomic_smp_probe.py "%BOOOT_TEST_ENGINE%" build\search_smp\repeat150 --movetime 150
~~~

Before sharing scores, measuring how many external queries would satisfy local conditions of depth, limits, history, rule of 50 moves and mate distance. A first measurement can count opportunities without applying cuts.
