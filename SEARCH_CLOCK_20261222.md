# Accuracy of the UCI clock on Windows

December 22, 2026. The reference is [TT-4](SEARCH_TT4_20261222.md), preserved in `checkpoint/pre-clock-20261222` in the `ae0dbcf` commit. The new Win64 binary is in `build/search_clock/release/booot_atomic.exe`, SHA-256 `c41b4406ab16dd9e3a710d68cddd790115165aac01f4428e98e1fa2fab524076`.

## Diagnosis and decision

The `GetTickCount64` counter advanced 12 times in jumps of 15 ms and 20 times in jumps of 16 ms on a local sample. A 50 ms deadline required four jumps. The engine reported 62 or 63 ms, although the time to response varied with the moment when the first jump began.

The fix is enabled in Windows. [uAtomicClock.pas](uAtomicClock.pas) reads `QueryPerformanceCounter` and saves the frequency once. The `go` command fixes the source before filtering allowed moves and creating the worker. All groups compare the same term in counter units. Conversion of the budget round upwards and reports use full milliseconds elapsed. When there is no deadline, the search continues to check `stop` without checking the clock by node.

The [Original Booot](uUci.pas) calculates the budget and reserve according to time control. This step preserves the Atomic formula and contracts of `movetime`, `nodes`, `infinite` and `stop`. Communication reserves and `movestogo` stay for the time management experience. The Linux path saves `GetTickCount64` from FPC. Only Win64 compiler was available.

## Measurements

FPC 3.2.2 in Win64, v17, initial position, 16 MiB of hash, `PersistentTT=false`, active diagnoses. One process per version, a pair of heating followed by 12 pairs in alternating order per condition. External time uses `time.perf_counter()` from sending `go` to reading `bestmove`. It includes local communication and the stopping of tasks. The intern comes from `info string search end`.

| Threads | Request | Internal TT-4 | New internal | External media TT-4 | New external media |
|---:|---|---:|---:|---:|---:|
| 1 | 5 ms | 15–16 | 5 | 9,20 | 5,11 |
| 1 | 20 ms | 31–32 | 20 | 24,61 | 20,14 |
| 1 | 50 ms | 62–63 | 50 | 56,74 | 50,16 |
| 1 | 100 ms | 109–110 | 100 | 107,38 | 100,14 |
| 1 | 900 ms + 40 ms increment | 62–63 | 50 | 56,62 | 50,14 |
| 4 | 50 ms | 62–63 | 50 | 56,40 | 50,78 |
| 4 | 900 ms + 40 ms increment | 62–63 | 50 | 55,32 | 50,79 |

Following 33 Black positions used in TT-4, repeated with and without persistence, all 66 searches reported 50 ms. The longest external time was 50.26 ms. The results depend on the load of the machine.

With 120 000 nodes and one thread, the median percentage differences paired in time was +0.33% without time and −0.03% with a 10-second deadline. The two versions coincided in the nodes, scores, moves and PV of all iterations completed. These tests measure accuracy and cost. The game force remains unmeasured.

**Limit of 1 Ms.** With one thread and 16 MiB of new TT per search, the response took 3.16 ms in the median. It dropped to 1.10 ms with 1 MiB and 1.11 ms with 16 MiB already allocated and persistent. The allocation of TT can consume the entire budget before the first iteration. Memory policies and datagen remain the same.

## Validation

They passed 25 Pascal programs and 38 Python tests. The initial perft to depth 4 maintained 197 326 nodes. The search coincided with TT-4 in 24 positions at depth 5. The new tests cover monotonicity, conversion up to 2 147 483 647 ms, UCI limit priorities, both sides, iteration times and stopping with one and four threads.

The final records are in `build/search_clock/final`. To repeat the measurement at the root of workspace, use a new output folder.

```powershell
$p = 'Booot-chess-engine/tests'
$env:BOOOT_TEST_ENGINE = (Resolve-Path build/search_clock/release/booot_atomic.exe).Path
$env:BOOOT_TEST_NET = (Resolve-Path build/atomic_grouped_tt/gen00_v17.nnue).Path
python "$p/test_atomic_clock.py" -v
python "$p/atomic_clock_probe.py" build/search_tt4/candidate/booot_atomic.exe $env:BOOOT_TEST_ENGINE build/search_clock/repeat_01
```
