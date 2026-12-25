# Booot-Atomic Correction History

December 24, 2026. **Keep `BoootCorrection=off`.** SPRT with Gen01 v00 accepted H0 after 150 pairs. Experimental implementation is available in all three modes. Checkpoint `checkpoint/pre-booot-correction-20261224` points to `6995702`. The previous executable continues in `build/search_singular/candidate/booot_atomic.exe`.

## Reference network

In `weather-factory/gen01_v00_vs_gen00_v17_01`, the Gen01 v00 made 117 wins, a draw and two losses (97.92%) against the v17. He won the 60 games of White and made 57 wins, a draw and two losses of Black. The pentanomial was `[0, 0, 2, 1, 57]`. SPRT 0 against +20 Elo accepted H1 with LLR +3,355. The 60 openings came from `atomic-p4-f12.epd`, to 5+0.1. The hashes of the files coincided and the PGNs were played. The games ended by explosion, kill or repeat.

This comparison justifies changing the neural network in the following search tests. In the correction match, both sides used the same Gen01 v00. Previous experiences continue to be associated with v17.

## Adaptation

The [Original ScaleEval](uSearch.pas#L254) adds three terms to the evaluation. [Atomic version](uAtomicCorrection.pas) reuses `TCorrHist`, `CorrSize`, `CorrDiv`, `CorrLimit` and `CellGravity` of [uSort](uSort.pas). Uses the 15 bits of the incremental keys of pawns and non-peon pieces of each color, with tables separated by the side to play. The entire divisions are independent.

~~~text
correction = (32 × pawns) div 512
         + (40 × White pieces) div 512
         + (40 × Black pieces) div 512
bonus    = clamp((result − static evaluation) × depth div 10, −128, +128)
~~~

- The `on` mode adjusts the static evaluation of the main search and the stand pat of the quiescence. The maximum effect is 112 centipawns. Sats are kept below matt values. The neural network and the direct UCI evaluation remain intact. The original `Rule50` scale would constitute another experience.
- The update occurs after a main search completed, out of check, with best silent move. Delete captures, promotions, mattes and no-play nodes searched. A lower limit only allows to increase the evaluation and a higher limit only allows you to lower it. Quiescence consults the tables without updating them.
- An immediate explosion available to either side or `Rule50 >= 90` prevents applying and updating the correction. Terminal result tests continue to precede the evaluation. Null auxiliary trees move and singular exclusion are isolated.
- Each worker maintains 384 KiB of tables during the iterations and attempts of aspiration of a `go`. A new `go` starts with empty tables. With active correction, persistent TT may order by previous moves, but only accepts current search scores. The TT input keeps the original size.
- In `audit`, the engine learns from the evaluation without correction and counts the possible adjustments. In `off`, do not allocate correction tables. With `SearchDiagnostics=true`, the line `info string correction` presents `updates`, `hits` and `abs_sum` (sum of absolute values of non-zero corrections).

## Checks and measurements

Ryzen 5 3600XT, Free Pascal 3.2.2 Win64, `-B -Mdelphi -Rintel -O2`. The search uses one thread and 16 MiB of hash per engine. SHA-256 are as follows.

| File | SHA-256 |
|---|---|
| `build/search_correction/candidate/booot_atomic.exe` | `b54b5da22fe94003f5e92204b9f0cf7572040e0aa58c6d967fa3af19bc49a60c` |
| `nets/gen01_v00.nnue` | `d79ee2299cfe36e4414994c40df470a97da780eaab4e5aa31eb505e2e07af31c` |

The benth maintained 197 326 nodes. They passed 28 Pascal tests and 77 Python tests of the usual suite with the v17. The four UCI correction tests also passed with the Gen01 v00, including four threads, persistent TT, stopping and nodes limits.

At depth 7, `off` and `audit` reproduced the scores, nodes and main variants of the previous executable in 24 general positions and 24 mates. The `general-*.json` and `mates-*.json` files are in `build/search_correction`.

| Gen01 v00 Series | Off | On |
|---|---:|---:|
| We in 24 general positions at depth 7 | 3 456 598 | 3 499 182 |
| We in the 24 kill to depth 7 | 16 073 251 | 16 123 801 |
| We in 24 general positions at depth 6 | 1 082 493 | 1 029 592 |
| Median time to depth 6 | 1 487 ms | 1 713 ms |
| Average depth of 30,000 knots per position | 5,54 | 5,54 |
| Median average depth with 50 ms per position | 5,67 | 5,54 |

At depth 7, active mode made 51 055 updates in general positions. The 2 369 480 non-null corrections had an average magnitude of 19.0 centipawns. Changed the move to `opening_26` (g1f3 to f1b5), `opening_41` (b1a3 to g1h3) and `game_22` (f1e2 to d3d4). He kept the moves and distances in the 24 mattes.

`build/search_correction/d6` times use six alternate pairs after heating. The median of the relative differences was +15.57% depth 6 and +14.46% with 30,000 nodes. Part of the series coincided with regression tests on the same machine. These times are indicative. The `build/search_correction/smoke` protocol trial ended with three wins, one draw and four losses of the active option in the four reserved openings. Stay out of SPRT.

## The SPRT result of 24 December 2026

The `build/search_correction/sprt_01` match used the `1d7cc0e` commit executable in both settings. Only `BoootCorrection` varied. The accumulated LLR of the five lots of 30 pairs was −0.876, −1.751, −2.627, −2.439 and **−2,977**. In the fifth lot crossed the lower limit of −2,944. The SPRT favored H0 from 0 to H1 from +10 Elo.

| BoootCorrection on | Wins | Draws | Losses | Score |
|---|---:|---:|---:|---:|
| White | 90 | 23 | 37 | 67,67% |
| Black | 26 | 16 | 108 | 22,67% |
| Total | 116 | 39 | 145 | 45,17% |

The White scored 72.50% in the set of 300 games. Each engine played once of each color in the same opening. The pentanomial `[9, 24, 108, 5, 4]` corresponds to 9 pairs earned by the linked option, 108 tied and 33 lost. Of the 108 pairs tied, 103 had a win from each engine and five had two draws. The 135.5 points in 300 games correspond to −33.69 Elo observed. The sequential stop limits the accuracy of this estimate.

### First decision out of the book

At 150 openings, White began with 5 100 ms after eight plies. The last depth published before `bestmove` had an average of 7.43 with correction and 7.52 without it. The enabled option reached deeper in 9 openings, at the same depth in 119 and less deep in 22. Picked another move in 20. The mean time between `go` and `bestmove` increased from 523.8 to 573.4 ms. These data cover only the first decision and do not isolate the effect of the evaluation effect time.

### Validation

The eight hashes on the manifest match. The logs confirmed the neural network and UCI options. The reproduction of PGNs confirmed the legal moves, changed colors, openings and results of the 300 games. There were 135 mates, 126 explosions, 30 draws per repetition and nine by the 50-play rule. There were no losses by time or process failures. A high-precision independent calculation reproduced the LLR of the five lots.

In the games 25 and 26 of lot 4, Cute Chess registered `0000` after the Black King's explosion in the same position. Fairy and python-chess confirmed the result of 1–0. The pair was worth a point to each engine. We kept the pair and confirmed that excluding it would give LLR −2,956, still below the H0 limit.

## Reproducing the test in CMD

At the root of workspace, to repeat measurements with a new directory, run

~~~cmd
set "BOOOT_TEST_NET=%CD%\nets\gen01_v00.nnue"
python Booot-chess-engine\tests\atomic_mate_probe.py build\search_correction\candidate\booot_atomic.exe build\search_correction\d6_repeat --option BoootCorrection --general-depth 6
~~~

The [SPRT](tests/blast_sprt.py) uses up to 600 openings of `build/search_blast/lichess-604.pgn`, changed colors, 5+0.1, six simultaneous games and lots of 30 pairs. Compare 0 to +10 Elo, with 5% errors. Without crossing ±2,944 up to 600 pairs, the result becomes inconclusive. `BoootTime`, `BoootLMR`, `QuietHistory` and aspiration stay on. `BoootSingular`, `BoootTTMove` and `BoootIIR` remain off. To repeat, use a new folder.

~~~cmd
python Booot-chess-engine\tests\blast_sprt.py --option BoootCorrection --concurrency 6 --output build\search_correction\sprt_02
~~~
