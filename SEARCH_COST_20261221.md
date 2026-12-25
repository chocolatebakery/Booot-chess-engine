# Booot-Atomic · Cost per node with v17

December 21, 2026 · Step 2 of the search plan

**Decision** — Use `0d7e53f` as a local game candidate. The tree remained the same in the comparisons performed and the time decreased in all 14 pairs of the final test. In the position of [previous diagnosis](SEARCH_PV_20261221.md), the engine went from depth 8 to 9 with the original clock. There's still no link measurement. The OpenBench #5 campaign continues in its original review.

## Independent tests

| `build/search_cost` Folder | Cumulative change |
|---|---|
| `base` | Reference `f218c12`, checkpoint `checkpoint/pre-cost-20261221`. SHA-256 coincides with step 1 executable. |
| `key` | Reuse the calculated repeat key before filtering the root by `searchmoves`. The reference search also reuses the legal list. |
| `material` | With both kings present, the existence of any pawn or queen suffices to exclude the draw by insufficient material. In other cases it continues to decide the original routine by color. |
| `q1` |Commit `7735f06`. Out of check, quiescence validates catches, including negative SEE. No legal capture seeks a legal silent move to rule out drowning. With a pawn in the penultimate queue filters the complete list, preserving the order of Booot promotions and subpromotions.|
| `staged` | Commit `0d7e53f`. Out of check on the main internal nodes, validate until you find a legal move and always validate the captures and promotions. Postponing the safety of the remaining silent ones until they are chosen. |

Roots and evasions keep the legal list complete. Castling continues to check traffic and destination. In `staged`, the chosen silent move is already executed when the king of whom it played is verified. If it's illegal, it falls apart right away. The cool moves get into the son without a new make. Only these count for LMR and history of moves researched. The relative order is maintained after excluding illegals. The main generation still creates silent candidates for the stable ordering of Booot. Late validation saves work when there's a cut.

## Speed

Windows x64, Ryzen 5 3600XT, FPC 3.2.2 Win64, `-B -Mdelphi -Rintel -O2`. A thread, Hash 16 MiB, SearchMode atomic, v17 itself, search options by default, without diagnosis or counters. A new lawsuit and cold TT by search. TT heats only between iterations of the same command. External time from `go` to `bestmove`. Seven pairs per position after heating, inverting the binary order. The last file is the median of variations within each pair.

| Position | Nodes | Base, median | q1, median | staged, median | staged vs. base |
|---|---:|---:|---:|---:|---:|
| Initial, Depth 8 | 253 001 | 1 068.4 ms | 480.0 ms | 290,4 ms | −72,06% |
| Game after 65 plies, Depth 9 | 80 548 | 235,9 ms | 138.9 ms | 99.0 ms | −58,06% |

In the initial series, `key` alone varied between −0.67% and −1.04%, a small difference from dispersion. With `material` the accumulated variation was −6.63% and −4.36%. In the final series, `q1` ranged from −55.37% and −41.12%. The final advantage of `staged` was between 70.50% and 73.97% in the initial and between 56.47% and 58.92% in the match. The percentages refer to the reduction of time.

### Limits of the previous step

Individual trials with `SearchDiagnostics=true`. In the match history, `go wtime 2572 btime 2614 winc 100 binc 100` assigned 137 ms to Black.

| Command | Threads | Base | staged |
|---|---:|---|---|
| Initial, Depth 9 | 1 | 4 933 ms | 1 401 ms |
| Initial, nodes 1000000 | 1 | Depth 8 in 4 146 ms | Depth 8 in 1 100 ms |
| Initial, movetime 1000 | 1 | department 7 | department 8 |
| Initial, movetime 1000 | 6 | department 8 | department 9 |
| Initial, movetime 5000 | 1 | department 8 | department 9 |
| Game with clock | 1 | department 8 | Depth 9, started at 10 |
| Game with clock | 6 | department 8 | Depth 9, started at 10 |

At the beginning of Depth 9, both versions chose `g1f3` with +220 cp in 1 167 891 nodes. With a million knots they were both in the middle of 9. The first deviation observed when limiting time was the conclusion of an additional iteration. Fixed-time performance varies with machine load.

## Where the search saved work

The sample uses the original 16 FEN in `tests/atomic_search_cost.fen`, four positions with the history of Cute Chess until plies 22, 35, 44 and 65, castling, en passant legal and self-destructive, and a final. All 24 searches use Depth 5 and v17. There are 73 377 positive depth nodes and 329 897 non-positive depth inputs, including terminals. Totals include iterations and aspiration attempts.

| Counter | Base | key + material | q1 | staged |
|---|---:|---:|---:|---:|
| Nodes | 403 274 | 403 274 | 403 274 | 403 274 |
| Applicants generated | 12 059 118 | 11 790 594 | 4 354 579 | 4 354 579 |
| Make calls | 12 648 739 | 12 375 620 | 3 480 584 | 1 472 032 |
| Unmake calls | 12 550 924 | 12 280 122 | 3 462 406 | 1 453 854 |
| Regenerations to en passant key | 9 058 | 0 | 0 | 0 |
| Positions with material scanning | 388 805 | 1 | 1 | 1 |
| NNUE evaluations | 312 255 | 312 255 | 312 255 | 312 255 |
| NNUE Updates | 402 281 | 402 281 | 402 281 | 402 281 |
| Cuts per stand pat | 255 947 | 255 947 | 255 947 | 255 947 |
| TT score cuts | 10 310 | 10 310 | 10 310 | 10 310 |
| Cuts on first play / cuts per play on internal nodes | 55 916 / 66 852 | 55 916 / 66 852 | 55 916 / 66 852 | 55 916 / 66 852 |

Counters include auxiliary work. Castling transit test executes a move on a disposable copy of the board. Hence there are more make calls than unmake. Board restoration was checked by comparison byte to byte.

The instrumented copies sample one in 67 calls per section with `QueryPerformanceCounter`. Estimate of the weight in the search time of the copy itself, without discounting the cost of the probes. The generation includes rock tests. Validation measures the filtering cycle before sorting. The King's late test is included in the remaining search work.

| Section | Base | staged |
|---|---:|---:|
| Generation | 7,3% | 12,9% |
| Early validation | 66,7% | 24,0% |
| Material | 4,7% | 1,3% |
| NNUE assessment | 9,5% | 28,9% |
| Deltas NNUE | 3,2% | 9,4% |
| Remaining search and instrumentation | 8,6% | 23,5% |

The relative weights of the NNUE increased because the search was shorter. The number of evaluations remained the same. Speed measurement exclusively uses executables without probes.

## Verification and reproduction

21 Pascal programs and 68 Python tests have passed. Two historical tests of Killers and QuietHistory were left without the specific old versions. The perft bench gave 197 326 nodes. The new Pascal test compared the filtered list with `AtomicLegalMoves`, order, results, repetition key and restoration in 13 543 positions, 294 in check. UCI checks included on and off LMR, sorting Booot, TT, promotions, en passant with restricted root, PV, interruptions and various threads. They passed the local OpenBench, Incremental NNUE tests and Bullet/Pascal mapping.

There was no divergence of depth, score, nodes or PV in any common iteration of comparisons to fixed depth. The main test only uses v17. Some historical regressions continue to use the diagnostic neural network. No match or evaluation has entered the training line.

Local executables in `build/search_cost/<version>/booot_atomic.exe`. In Cute Chess create a separate profile for `staged` and choose the absolute path of `build/atomic_grouped_tt/gen00_v17.nnue`. The previous profile remains available. SHA-256 of the files used in the final test on `pairs3/sha.json`.

| File | SHA-256 |
|---|---|
| base | `f5abf2e6be84b82d03b8c04c236914ca8c36c31167d9a269f3f4855e49272c74` |
| q1 | `58a3b7dcf13bb182e1631f45ac98d29335c89dddaa022736690d55f0c805084a` |
| staged | `4510f63aa92e2b231b331fc6140385224ffc4b5052a1cb0c8cd7fe792b8afbfd` |
| v17 | `04b2f8d9d9a902af6634fc5b9d354b21823b960c69d320d9c11ec2dfad22fdc7` |

PowerShell from workspace, with Python 3.10+, python-chess and preserved binaries. Each output folder must be new.

```powershell
$p = 'Booot-chess-engine/tests/atomic_search_cost.py'
$b = 'build/search_cost'
$r = "$b/run-" + (Get-Date -Format yyyyMMdd-HHmmss)
$env:BOOOT_TEST_NET = (Resolve-Path build/atomic_grouped_tt/gen00_v17.nnue).Path
$env:BOOOT_TEST_ENGINE = (Resolve-Path "$b/staged/booot_atomic.exe").Path
$env:BOOOT_PV_BASELINE = (Resolve-Path "$b/base/booot_atomic.exe").Path
python $p "$r/check" --compare "$b/base" "$b/q1" "$b/staged"
python $p "$r/time" --compare "$b/base" "$b/q1" "$b/staged" --pairs 7
python Booot-chess-engine/tests/test_atomic_pv.py -v
```

To recreate a binary, use `python $p "$r/new" --src Booot-chess-engine` with the code of the selected revision. The script copies the fonts and compiles them in the new folder. Add `--profile` only for counts and sampling in one thread. `--compare` records complete transcripts and signals the first divergent position.

Local records are in `build/search_cost`. See `equivalent`, `profile1`, `profile2`, `pairs1` to `pairs3`, `limits` and `validation`. The next trial should study the explosion threats of step 3 in tactical positions before any new pruning.
