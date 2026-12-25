# Booot Time Management in Atomic

December 23, 2026. [previous version](SEARCH_DELTA_20261222.md) is preserved in `checkpoint/pre-booot-time-20261222`, commit `035fa01`. Win64 Executable on `build/search_time/release/booot_atomic.exe`, SHA-256 `2169a5acd278be9f6509e38cbe6ea63456a712f244e2adc2f378072b73d34a39`.

**Decision — activate `BoootTime=true` by default.** SPRT at 5+0.1 accepted H1 after 180 pairs. The `build/search_time/release` match executable saves the previous value. Checkpoint `checkpoint/pre-booot-time-default-20261223` preserves the `83dc118` code.

The version with the option enabled by default is `build/search_time/approved/booot_atomic.exe`, SHA-256 `60eadeebc3b756664ee3c68efff6a21844c079e9b0a22b4e8e3e5f093f20171f`. Only changed the initial value and announced via UCI. To recover previous management, use `setoption name BoootTime value false`. A GUI with stored options can override the new value.

## Playing strength test

In `build/search_time/sprt_01`, the same executable played with v17, one thread and 16 MiB of hash per engine, six simultaneous games. It only varied `BoootTime`. The book provided 180 distinct lines of eight plies, each played with both colors. The 24 games of verification were left out.

| BoootTime on | Wins | Draws | Losses | Points |
|---|---:|---:|---:|---:|
| White | 112 | 18 | 50 | 67,22% |
| Black | 85 | 22 | 73 | 53,33% |
| Total | 197 | 40 | 123 | 60,28% |

The pentanomial was `[8, 9, 101, 25, 37]`, from zero to two points per pair. Dynamic management gained 62 pairs, tied 101 and lost 17. The logistic SPRT compared H0 of 0 Elo with H1 of +10 Elo, with errors of 5% and verification every 30 pairs. The LLR went from 2,843 in the fifth batch to **3,320** in the sixth, above 2,944. The descriptive estimate of +72.45 Elo results from the score observed in a sample with early stopping. The magnitude can change with the rhythm, neural network and number of threads.

I checked the eight hashes of the manifest, the UCI options, the neural network loaded, the openings, the PGN moves and the results of the six batches. There were no time-losts, disconnections or engine failures. In lot 5, Cute Chess scored `d3h7` in games 33 and 34. Fairy and python-chess agreed on the legality and possible responses after each of the 31 defenses. They all allow the immediate explosion of the white king. The pair was worth a point to each engine. Without it, the LLR would still be 3.303. The variant warnings about `f2h4` and `f8e8` also corresponded to legal moves on both validators.

### Time distribution in SPRT

| Half game of the match | Medium depth on/off | Median balance before playing, ms, on/off |
|---|---:|---:|
| 9, White' first decision | 7,49 / 6,46 | 5 100 / 5 100 |
| 9 to 28 | 6,97 / 6,05 | 3 261 / 4 644 |
| 29th to 48th | 6,10 / 6,05 | 1 154 / 3 745 |
| From 49 | 6,99 / 7,19 | 788 / 2 408 |

I used the balance on the side to play in the `go` command and the last depth published before `bestmove`. Of the 25 833 decisions, one did not publish depth and only entered the balance calculation. The first line is a subset of the second. The first decisions are based on equal positions. In the following phases the games can already diverge, so the comparison describes the use of the clock without isolating the cause of the wins.

## Starting budgets

The [original calculation](uUci.pas#L296) has been transported to [uAtomicClock.pas](uAtomicClock.pas). The UCI `BoootTime` option only acts when there is clock to the side playing. The divisions are whole, in milliseconds. T is the remaining time, I increment and N the number of moves to control.

| Condition | Normal budget | Maximum before limits |
|---|---|---|
| N positive | T/N, or T/2 if N = 1. Plus half the budget in the first half of control | T/4 if T > 1 000 and N > 1, if not normal |
| No N, with increment | T/15 + I/2 | T/4 if T > 1 000, if not normal |
| No N and no increment | T/30 | Double normal if T > 2 000, if not normal |

The largest N observed since `ucinewgame` defines the reference duration of the control. Atomic saves this maximum by color. As in Booot, `movestogo` has priority over the increment. Maximum is never below the normal budget.

For communication and scheduling, I limited both deadlines to the time available after booking the less than 20 ms and 10% of T. The minimum operational is 1 ms, even with clock zero. This limit does not guarantee that the process responds in 1 ms, especially during TT allocation. The future increase does not allow to exceed the current balance.

## Decisions during search

- [Iterate](uSearch.pas#L343) and [RootSearch](uSearch.pas#L553) provide additional time to resolve a vacuum window failure or confirm a new candidate at the root. Atomic applies the same signals in search of one thread. Time limits always count from the beginning of the `go` command.
- After a complete iteration, the change of best move authorizes maximum. The first move counts as change. A stable move returns the clock to the normal budget. If the two deadlines are different and have already passed more than 70% of normal, the search ends before starting another depth.
- The parallel search for Atomic divides the root without aspiration window. From depth 6, the coordinator compares the new evaluation of the previous best move with the last full assessment. An oscillation of at least 10 points, the initial half width of the Booot window, allows you to use maximum before starting groups. Only the coordinator changes the deadline and does so outside the execution of parallel tasks.
- `movetime` uses fixed order time. `infinite` ignores the clock. Nodes and depth limits remain active when combined with clock. `stop` can interrupt any attempt. Dynamic management does not implement weighting.

With `SearchDiagnostics=true`, the lines `clock normal`, `clock extend` and `clock iteration` indicate both budgets, margin for communication, reason for extensions and decision after each depth. A `next 0` value indicates stop by clock.

## Measurements with v17

A thread, 16 MiB of hash, cold TT and reference search options. The 24 cases are openings 1, 26, 51 and so on up to 576 of `build/search_blast/lichess-604.pgn`. After the eight book plies, I repeated `go wtime 5100 btime 5100 winc 100 binc 100` in six alternate pairs after heating, without diagnosis.

| First move out of book | Reference | BoootTime |
|---|---:|---:|
| Normal budget | 220 ms | 390 ms |
| Maximum | 220 ms | 1 275 ms |
| Average time per move | 220,12 ms | 615.32 ms |
| Medium depth complete | 6,83 | 7,79 |

They are medians of the averages of each execution. The latency includes UCI communication. In 89 of the 144 searches measured with the active option, the observed time exceeded 390 ms. The longest time observed was 1 275.16 ms. The greater depth reflects a different distribution of the starting time.

### Verification departures

Cute Chess, two games simultaneously, four reserved openings with colors exchanged at each control. I validated the UCI options, neural network, openings, legality in python-chess and results against logs. No case required further review by Fairy.

| Control | BoootTime Wins | Draws | Losses | Losses by time, both sides |
|---|---:|---:|---:|---:|
| 5+0.1 | 5 | 0 | 3 | 0 |
| 1+0.02 | 5 | 0 | 3 | 0 |
| 1+0 | 3 | 0 | 5 | 0 |

In 5+0.1, from the 49th ply, there were 67 decisions per configuration. The median balance at the beginning of the decision was 833 ms with the option on and 2 768 ms with it off. The mean depths were 6.52 and 6.93, respectively. The games already followed different lines. This observation justifies measuring the effect during the match in a larger test.

## Regressions and reproduction

After activating the default option passed 27 Pascal programs and 62 Python tests from the engine repository, including checking the initial budget without sending `setoption` and recovery from the fixed deadline. The benth kept 197 326 nodes. They also passed four tests of the pentanomial model and the high precision independent calculation reproduced the LLR of each batch.

### Checks prior to SPRT

They passed 27 Pascal programs and 68 Python tests in Win64. The initial perft maintained 197 326 nodes. With the option turned off, the 24 general positions reproduced the version before depth 5. With wide clock and depth 6, the modes on and off coincided in the nodes, scores, moves and variants of all iterations. In this essay I observed 42 extensions per new application at the root, 10 for failure below the window and 3 for failure above.

The local directory `build/search_time` contains `clock`, `decisions.json`, `game_clocks.json`, `equivalence_d5` and the logs and PGNs of `smoke`, `increment` and `sudden`. The previous SPRT script was preserved in `blast_sprt_before_time.py` and Git checkpoint.

To repeat verification of eight games at 5+0.1 from the workspace root, choose a new output folder.

```powershell
python Booot-chess-engine/tests/blast_sprt.py --option BoootTime --smoke --concurrency 2 --output build/search_time/smoke_02
```

The finished match had a limit of 600 pairs. The script checks the hash of the `release` executable and explicitly defines the option on each side. For an independent repetition, use a new folder.

```powershell
python Booot-chess-engine/tests/blast_sprt.py --option BoootTime --concurrency 6 --output build/search_time/sprt_02
```
