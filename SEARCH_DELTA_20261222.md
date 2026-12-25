# Delta Pruning in Atomic Quiescence

December 22, 2026. [previous version](SEARCH_SEE_20261222.md) is in `checkpoint/pre-delta-20261222`, commit `8e5f59e`. Win64 Executable on `build/search_delta/release/booot_atomic.exe`, SHA-256 `a3284e373838946d551e067d460550141dea9d903226e91eba22d4d2861a8570`.

**Decision — Keep `DeltaPruning=off`.** In the general series at depth 6, the conservative version saved 0.45% of the nodes and took over 3.10%. The average depth with 50 ms was equal. There is not enough evidence to spend a tournament on this experience.

## Booot Criteria

In [FV function](uSearch.pas#L1167), Booot adds [80 points](uSearch.pas#L58) to the static evaluation used for stand pat. Protects the fate of the previous move and combines an estimate of the victim's value with a second condition for unearned exchanges. Atomic retains the margin, protection of destination and updating the best value with the estimate below or equal to alpha. Use [SEE OF EXPLOSION](uAtomicSee.pas) to count all losses and capture gains.

The final experience applies only the second condition, limited to strictly negative exchanges. There's no automatic cut by number of moves. The calculation requires NNUE, quiescence, null window away from mate scores and `stand pat + 80 <= alpha`. The first tactical move is always researched.

The engine excludes evasions, blast defenses, positions with adjacent kings, possibility of immediate explosion anywhere, en passant available, counter 50 moves from 90 plies and positions with less than two pieces besides pawns and king anywhere. Protects TT's move, promotions, home captures from the previous move, equal exchanges and material gains. For the remaining candidates, `AtomicCaptureTactic` protects endgames, sheikhs, explosion threats and new attack lines. The cost of these checks enters the measurements.

## Criterion selection

With `DeltaPruning=audit` the engine looks for candidates and counts those who hit beta. With `on` the tree changes and the missed catch count may be different. The three versions used the same 24 general cases at depth 6 and v17.

| Version | Candidates in audit | They hit beta | Nodes on | Changes of best move |
|---|---:|---:|---:|---:|
| Margin of 80 plus the positive part of SEE | 127 020 | 1 126 | 1 446 415 | 2 |
| Same margin, protecting the first move | 69 579 | 250 | 1 485 724 | 0 |
| First protected, only negative SEE | 54 521 | 45 | 1 430 301 | 0 |

In the final version, at depth 7, 116 out of 101 949 candidates reached beta. In the 24 matt positions to depth 5 none of the 1,027 candidates hit beta. The audit found no matt scores lost in these series. These numbers count occurrences in the tree, including the various iterations of the same position.

### Example of residual risk

```text
r2qk1r1/1bpn4/4pppp/pp1P4/Nb3P1P/2P4N/PP6/R1BQKB1R w KQq - 1 12
```

In `game_4_ply_16`, after `c3a4 d5e4 d4d5 f8b4 c2c3 b8d7`, the capture `c3b4` loses the pawn of c3 and the horse of a4 to eliminate the bishop of b4. The SEE is −100. Static evaluation of −73 plus margin is 7, below alpha (26). The search returned 275 in the window [26, 27], enough to achieve beta. The value returned in this window is a limit. This example shows the risk of omitting a move even after the tactical filters.

## Results of the conservative version

A thread, 16 MiB cold TT, neural network v17 and other reference options. Six pairs alternated by series after heating, no diagnoses during time measurements. The times are medians per execution and the percentage variations use the median of the paired relative differences.

| Series | Off | On |
|---|---:|---:|
| General, depth 6 | 1 436 750 nodes | 1 430 301 nodes |
| General, depth 6 | 1 999 ms | 2 063 ms |
| General, depth 7, diagnosis | 3 804 423 nodes | 3 789 185 nodes |
| Mates, depth 5 | 577 843 nodes | 576 836 nodes |
| 30 000 nodes per position | average depth 5.375 | 5,417 |
| 50 ms per position | average depth 5,500 | 5,500 |

The active version omitted 59 951 catches in the general series to depth 6. The net difference was 6 449 nodes. All the best moves coincided with depths 6 and 7. At depth 6 the evaluations changed from `game_6_ply_16` (+795 to +770) and `game_8_ply_16` (+353 to +359). At depth 7 there were three evaluation changes. In mate positions coincided the best moves, distances and final main variants.

They passed 27 Pascal programs and 64 Python tests on Windows. The off option reproduced the 24 positions of the version prior to depth 5. The audit preserved the iterations, scores, nodes and variants of the general series to depth 6. The tests cover the exact margin with NNUE zero, the previous destination, the first capture, the mate by `d4c2`, the mate windows, the TT 32 bytes, one and four threads and interruptions. The initial perft maintained 197 326 nodes.

## Reproduction

In `build/search_delta` were the tests `pilot-results.json`, `later-results.json` and `negative-results.json`, the measurements in `paired` and the TT profiles with the option switched on and off. The `negative` and `release` versions have the same SHA-256. To repeat tests from the workspace root, choose a new output folder.

```powershell
$p = 'Booot-chess-engine/tests'
$env:BOOOT_TEST_ENGINE = (Resolve-Path build/search_delta/release/booot_atomic.exe).Path
$env:BOOOT_TEST_NET = (Resolve-Path build/atomic_grouped_tt/gen00_v17.nnue).Path
python "$p/test_delta.py" -v
python "$p/atomic_mate_probe.py" $env:BOOOT_TEST_ENGINE build/search_delta/repeat_01 --option DeltaPruning
```

To inspect a case via UCI, use `setoption name SearchDiagnostics value true` and `setoption name DeltaPruning value audit`. The `delta_sample` line presents the remaining depth in the quiescence, ordinal, static evaluation, margin, beta, score and UCI sequence.
