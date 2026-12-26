# Singular extensions in Booot-Atomic

## Gen01 v00 decision

[OpenBench test 22](https://booot-bench.duckdns.org/test/22/) varied
`BoootSingular` with `BoootIIR=on` and `AtomicEndgames=full` on both sides.
The candidate scored 197 wins, 216 losses and 77 draws across 245 official
pairs. Counts [14, 23, 179, 26, 3] reproduce the LLR of −3.0940, below
the −2.9444 boundary for [0, 20] nElo. The Elo estimate was −13.48
(95% interval −28.47 to +1.47). Keep singular extensions disabled.

All 514 archived games replayed with matching outcomes. The archive had
257 complete opening pairs, 12 more than the official count. The following
means use the first move out of book in each archived game.

| BoootSingular | Depth | Time (ms) | Nodes |
|---|---:|---:|---:|
| Off | 9.14 | 640.81 | 248,925 |
| On | 8.49 | 728.59 | 273,459 |

With extensions, the engine completed fewer iterations in 153 pairs,
more in 15 and the same number in 89. Both worker result groups showed
the same direction for mean depth and time. Depth measures the completed
root iteration. Individual extended lines can reach farther.

A separate depth 8 run on 24 general positions with 16 MiB hash and
`ucinewgame` before each search increased total nodes from 4,292,342
to 5,578,392 (+30.0%). Exclusion searches used 346,927 nodes across
1,683 attempts. The engine extended 409 times and changed its best move
in seven positions. The measurements do not isolate the cause of the
match result or the interaction with IIR.

## Earlier v17 measurements

December 23, 2026. [previous reference](SEARCH_TTMOVE_20261223.md) is in `checkpoint/pre-booot-singular-20261223`, commit `c43582d`. The Win64 executable is in `build/search_singular/candidate/booot_atomic.exe`, SHA-256 `c0affe435f11c1f433a12c7b7c581f9896a14ef96ad590e927d958ec7c11c59a`.

**Decision of 24 of December 2026 — keep `BoootSingular=off`.** SPRT with v17 to 5+0.1 accepted H0 after 420 pairs. The extension marked 46.90% and the search reached a lower average depth in the first decision out of the book. We've preserved all three experimental modes. The reference holds `BoootTime=true`, `BoootIIR=off` and `BoootTTMove=false`.

## Original rule and limits in Atomic

[Original Search](uSearch.pas#L900) verifies whether the transposition table (TT) suggests a move with an exact or lower limit, outside the mate values. From depth D = 6, requires a minimum depth entry D − 3. In [singularity test](uSearch.pas#L950), remove this move and search for alternatives in the same position and at the same distance from the root. The depth of the test is `(D - 1) div 2` and the window is `[B - 1, B]`, with `B = score da TT - D`. If no alternative hits B, the move is candidate for extension.

[Atomic implementation](uAtomicSearchAdvanced.pas) conserves this test and starts with **an extra ply, at most once per line**. A confirmed move starts the child with depth D instead of D − 1. The brothers keep the extension budget. Root and quiescence don't start evidence. Double extensions, cuts and reductions in case of failure, and the modification of MRLs for unique silent moves were left for separate experiments.

- The input must be from the current search and correspond to the position, history, rule of 50 moves, neural network, search options and extension availability. The proof requires PVS, quiescence, TT and NNUE. A ordination suggestion that replaced the move without updating the evaluation cannot justify an extension.
- The proof requires a legal move from TT first. Excludes positions with immediate winning explosion, mate limit proximity, 50-play counter from 90 plies or lack of stack space. A sheik defense remains eligible.
- The engine tests the result of the position with all legal moves before deletion. Only deletes the move indicated in the first node of the test. Without alternatives, return the lower limit of the window to the test and search for the only move in the actual position. Thus, exclusion does not invent a draw or a mate.
- The auxiliary search receives the actual NNUE repetition history and accumulator. Uses a private state without TT, principal variation, history updates, null moves, reductions or recursive extensions. The cost counts for the nodo limits and time. An interruption cancels the test and spreads the stop.

## UCI modes and diagnosis

| BoootSingular | Effect |
|---|---|
| `off` | Reference without proof of exclusion |
| `audit` | Execute the evidence and count the nodes, maintaining the depth of the children |
| `on` | Apply extension to confirmed moves |

With `SearchDiagnostics=true`, the `info string singular` line indicates the number of tests started (`attempts`), auxiliary nodes (`probe_nodes`), positive tests (`confirmed`), cases without legal alternative (`forced`) and extensions applied (`extended`). Counters include iterations, new aspiration attempts and parallel groups. The trees of `audit` and `on` may diverge after the first extension.

## Results with v17

One thread and 16 MiB of hash, TT cold by position. The general series at depth 7 was measured in six alternate pairs after heating. The times are median of undiagnosed executions. Depth 8 and mattes at depth 7 were compared separately with diagnosis.

| Series | Off | On |
|---|---:|---:|
| General, depth 7 | 3 804 423 nodes | 4 562 531 nodes |
| Full time, depth 7 | 5 090 ms | 6 119 ms |
| General, depth 8 | 13 241 671 nodes | 16 460 826 nodes |
| 24 mattes, depth 7 | 16 018 372 nodes | 16 018 682 nodes |
| 30 000 nodes per position | average depth 5.375 | 5,292 |
| 50 ms per position | average depth 5,500 | 5,417 |

| Depth | Evidence on | Auxiliary nodes | Extensions | No alternative | Different best moves |
|---|---:|---:|---:|---:|---:|
| 7 | 697 | 67 878 | 174 | 1 | 4/24 |
| 8 | 3 125 | 722 220 | 664 | 8 | 7/24 |

At depth 7, the total number of nodes increased 19.93% and the median variation of time per pair was +20.24%. At depth 8, the increase was 24.31% in nodes. Excluding tests consumed 722 220 of the 3 219 155 additional nodes in this series. The rest reflects the changes of the main tree. In `game_1_ply_16`, depth 8 went from 820 760 to 1 710 583 nodes and the move changed from `g2g3` to `a1d1`.

## Correction and reproduction

The first prototype occupied 33 bytes per TT input and altered the effective capacity. It's separated into `build/search_singular/pilot_33byte`. The candidate uses seven bits for the 50-play counter, since the engine recognizes the draw from 100 before consulting the TT. The entrance is back to 32 bytes. With the option turned off, the nodes, scores, moves and variants published for the 24 general positions at depths 7 and 8 coincided with those of the reference. In `audit`, the variant and score coincided and the extra nodes corresponded to the evidence.

The 24 mates at depth 7 kept moving and away. There were six tests in this series and no extension. The [Pascal tests](tests/test_deeper_tt.pas) cover separately the `d7d6` single defense after `e1f1`, a sufficient alternative, immediate explosion, validity of TT and interruption during exclusion. The single defense received an extension and reproduced the reference score with an additional ply. The [UCI tests](tests/test_singular.py) cover audit, root restrictions, four threads, mode change, limits and stop. The benth kept 197 326 nodes.

The `build/search_singular/smoke` test used the four reserved openings with changed colors. The on option had three wins, one draw and four losses. The eight games validated the protocol and stay out of the strength test.

## SPRT of 24 December 2026

[SPRT](tests/blast_sprt.py) compared `SingularOn` with `SingularOff` on the same `2d9d407` commit executable with v17, 5+0.1, one thread, 16 MiB hash per engine, and six simultaneous games. Each opening of eight plies was played with the colors changed. The only different option was `BoootSingular`. The logistic pentanomial model compares H0 from 0 to H1 from +10 Elo, with errors of 5% and verification every 30 pairs, up to 600 pairs.

The LLR went from −2,895 in lot 13 to **−3,086 in the lot 14** and crossed for the first time the lower limit of −2,944. The test ended with `accept_h0`. The results are in `build/search_singular/sprt_01/result.json`.

| BoootSingular on | Wins | Draws | Losses | Points |
|---|---:|---:|---:|---:|
| White | 201 | 55 | 164 | 54,40% |
| Black | 145 | 41 | 234 | 39,40% |
| Total | 346 | 96 | 398 | 46,90% |

The pentanomial was `[62, 48, 231, 38, 41]`, from zero to two points per pair. The option on won 79 pairs, tied 231 and lost 110. In 226 of the pair tied each engine won a match. In the other five there were two draws. The White scored 57.50% in the 840 games set.

The 394 points of the enabled option correspond to **−21,54 Observed Elo**. This estimate describes the sample at the time of stopping. The SPRT decision favours 0 against +10 Elo in these conditions. The exact dimension of the loss remains uncertain.

### First decision out of the book

The White were 5 100 ms in the two games of each opening. In the 420 pairs, the last depth published before `bestmove` had an average of 7.33 with the extension and 7.51 without it. With the extension, the search came deeper in 15 positions, at the same depth in 319 and less deep in 86. The chosen move changed in 62 positions.

The mean time between `go` and `bestmove` increased from 575.9 to 641.0 ms and the median from 387.5 to 468.5 ms. The additional cost observed the fixed depth also manifests itself in this first decision with clock. The measurement only covers the first move of the White and does not allow all losses to be attributed to that cost.

### Validation

The eight hashes of the manifesto, UCI options, openings, PGN moves and log results coincided. An independent high-precision calculation reproduced the LLR of the 14 batches. There were no time losses or process failures.

- In lot 5, games 33 and 34, Fairy and python-chess confirmed that `d3h7` was legal. Each of the 31 defenses allowed the immediate explosion of the white king. The Black won both games. The variant warnings about `f2h4` and `f8e8` also concerned legal moves.
- In lot 10, match 7, the black king had already exploded when Cute Chess registered `0000`. The result of 1–0 was correct. The on option won both games in this pair.

We kept both pairs. As additional verification, excluding them together would give LLR −3.190 and the same decision.

## Reproduction

To repeat measurements with a new output directory, run at the root of workspace.

```cmd
python Booot-chess-engine\tests\atomic_mate_probe.py build\search_singular\candidate\booot_atomic.exe build\search_singular\d7_repeat --option BoootSingular --general-depth 7
```

To repeat the match in a new folder, use the `2d9d407` commit script. The previous experience script is stored in `build/search_singular/blast_sprt_before_singular.py` and Git checkpoint.

```cmd
python Booot-chess-engine\tests\blast_sprt.py --option BoootSingular --concurrency 6 --output build\search_singular\sprt_02
```
