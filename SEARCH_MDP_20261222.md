# Mate Distance Pruning on Booot-Atomic

December 22, 2026. The reference is [TT-5](SEARCH_TT5_20261222.md) at checkpoint `checkpoint/pre-mdp-20261222`, commit `a59dc33`. The Win64 executable is in `build/search_mdp/release/booot_atomic.exe`, SHA-256 `ab0c3a6138c9456afc9e3209468fbe8b2588cec3766356961be19509cf1950e9`.

**Decision** — The UCI `MateDistancePruning` option is turned off by default. It greatly reduced the work in positions with forced mate. In general positions there were no cuts to depth 7. The starting force remains to be measured.

## Inheritance and adaptation

[Original Booot](uSearch.pas#L655) limits the main search window as a function of the distance to the root. [Atomic version](uAtomicSearchAdvanced.pas) follows the same limits, with `ply` in plies.

```text
alpha = max(alpha, -AtomicMateScore + ply)
beta  = min(beta,   AtomicMateScore - ply)
if alpha >= beta, return alpha
```

A line that can only match or worsen a mate distance already established may no longer justify further search. The current position is resolved first, including explosions, checkmate, drowning, insufficient material, repetition and plies counter. Pruning only applies below the root and with positive depth. The battery limit continues to take priority. The quiescence maintains the previous implementation.

The closed window ends before the TT scan and does not record a score or a continuation in that node. TT includes pruning mode in one of the available bits and maintains 32 bytes inputs. Changing the UCI option awaits the end of the workers and invalidates persistent tables. The datagen and reference search preserve the previous behavior.

With `SearchDiagnostics=true`, the `info string mdp enabled 0 lower ... upper ...` line counts the windows that would close with each limit while continuing to search. With `enabled 1` counts the effective cuts. Each task has private counters, aggregated after completion. A pruningless search can count several descendants of a line that the pruning eliminates in the first cut.

## Tactical validation

[24 positions](tests/atomic_mate.fen) comes from the TT-4 integration PGN in `build/search_tt4/smoke/batch-0001.pgn`. I selected up to five positions before the end of each decisive match, from the end of the eight-plies book, removing repeated FEN. The name identifies the start number in the file and how many plies were missing. The positions were researched from the FEN, without the previous history.

The reference search, without TT, LMR or quiescence, confirmed the first level at which there is forced mate in each position. The results include six mates in +1, five in −1, five in +2, four in −2 and four in +3, according to the UCI convention. The test reproduced the lines in `python-chess` and verified the winner by blast or checkmate. The Pascal tests exercised separately the two boundaries of the window, the draw before pruning, the absence of an artificial entry after cutting and the normalization of positive and negative mattes in TT.

With the option turned off, the diagnosis counted 28 669 windows that would close by the lower limit and 10 516 by the upper in the tactical sample depth 5. With the option on, there were 14 225 cuts to the lower and none to the upper. The two versions coincided in the 24 scores, best moves and final main variants. In 20 positions, the nodes decreased.

## Local measurements

FPC 3.2.2 in Win64, v17, one thread, 16 MiB of direct hash, cold TT with each usual search and search options. I used the same executable for both modes. Each condition had a pair of heating with diagnosis and six pairs alternated without diagnosis. The times are median of the sum of 24 searches between `go` and `bestmove`. The temporal variation is the median of the percentage differences of each pair.

| Set and limit | Time off | Time on | Difference | Result |
|---|---:|---:|---:|---|
| General, depth 6 | 2 143 ms | 2 125 ms | −0,51% | 1 436 750 nodes in both |
| Mates, depth 5 | 852 ms | 281 ms | −67,06% | 577 843 → 143 476 nodes, − 75.17% |
| General, 30 000 nodes | 1 042 ms | 1 055 ms | +1,23% | Same iterations completed, average depth 5.375 |
| General, 50 ms | 1 203 ms | 1 203 ms | −0,01% | Four different choices in 144 search pairs |

Differences at 50 ms occurred in `illegal_ep` and `game_8_ply_16`. The two modes concluded different depths. All the iterations completed in common coincided in nodes, scores, moves and PV. The sample of mates concentrates favorable situations to this pruning. The 75.17% reduction applies only to this set and depth.

They've passed 26 Pascal and 45 Python tests. The initial perft maintained 197 326 nodes. With the option turned off, comparison with TT-5 reproduced the 24 searches at depth 5. The instrumented TT check has also passed. The available environment allowed you to validate Win64.

## Reproduction

The results are in `build/search_mdp`. The `shadow.json` file contains the initial observation at depth 7. The `paired` folder stores the measured pairs and heating with diagnosis. To repeat tests at the workspace root, choose a new output folder.

```powershell
$p = 'Booot-chess-engine/tests'
$env:BOOOT_TEST_ENGINE = (Resolve-Path build/search_mdp/release/booot_atomic.exe).Path
$env:BOOOT_TEST_NET = (Resolve-Path build/atomic_grouped_tt/gen00_v17.nnue).Path
python "$p/test_mate_pruning.py" -v
python "$p/atomic_mate_probe.py" $env:BOOOT_TEST_ENGINE build/search_mdp/repeat_01
```
