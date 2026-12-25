# BlastWin with Gen01 v00

## Update after distributed tests

On December 24, we promoted `BlastWin=true` and `ReversibleTT=true` in the Atomic UCI search. Checkpoint `checkpoint/pre-blastwin-reversiblett-20261224` preserves the `6d936dc` review. They're both still configurable. The reference search and the datagen maintain previous settings.

| OpenBench | Dev difference | W / L / D | Official LLR | Estimate |
|---|---|---|---:|---:|
| [#8](https://booot-bench.duckdns.org/test/8/) | BlastWin | 392 / 356 / 136 | 2,9506 | +14,16 Elo |
| [#9](https://booot-bench.duckdns.org/test/9/) | ReversibleTT with BlastWin in both | 1064 / 1001 / 379 | 3,0241 | +8.96 Elo |

OpenBench accepted H1 in the two pentanomial SPRTs of 0 against +20 nElo. The second finished 44 games after the suggested manual triage of 2400. We reproduce the LLR from the official pentanomials. The files include 29 and 34 additional games, respectively, without identifying exactly the counted pairs. The three 0000 alerts of the second test correspond to explosions by the black king without legal moves, confirmed by Fairy.

The new executioner with Gen01 v00 passed the 197326 Nodos Bench. In 24 positions the D5 was compared the iterations, nodes, PV and final play with the previous version explicitly configured, at startup and after alternating both options. The next test keeps the two active and varies only `BoootTTMove`.

## Initial test before promotion

December 24, 2026 · Reference `3a31d38`, preserved in `checkpoint/pre-gen01-blast-openbench-20261224`. [SPRT with v17](SEARCH_BLAST_20261221.md) was inconclusive. We keep `BlastWin=false` by default. The option lets you finish searching for the node when you find a legal capture that blows up the opposing king after terminal checks. The options `BlastQ` and `BlastLMR` remain disabled.

## Local Profile

Gen01 v00, SHA-256 `d79ee2299cfe36e4414994c40df470a97da780eaab4e5aa31eb505e2e07af31c`. One thread, 16 MiB of hash, TT cleans in each search, Booot's LMR and QuietHistory. Median total time of 23 positions in five rounds with alternating order after heating. Counters collected in a separate passage.

| Depth | OFF | ON | Time | Nodes OFF | Nodes ON |
|---|---:|---:|---:|---:|---:|
| 7 | 3448 ms | 3318 ms | −3,77% | 2 603 028 | 2 503 137 |
| 8 | 11080 ms | 10615 ms | −4,19% | 8 246 738 | 8 012 930 |

In D7, `opening_70` changed from h3f4 (+82) to f2f3 (+91). In D8, `opening_125` and `game_7_ply_16` switched to the same score. In `game_35`, c8b8 went from −1120 to −1091. By repeating these four searches without LMR, play and final score coincided between OFF and ON in all cases. With reductions, the operating order can affect the result.

In the 25 tactical controls at D5 without MRLs, the moves and final scores coincided. The nodes went from 619 764 to 322 775. The `BlastQ` defense tests separately verify f7f6 with v17 and f7f5 with Gen01 after 1.Nf3 a6 2.Ng5. None of these essays measure Elo.

## Public Compilation for Games

In the public client, the neural network reaches the `EVALFILE` compilation variable. The generator checks the size, fill Bullet and prefix of SHA-256 when the name is an eight-character hexadecimal ID. Compilation fails if the file is missing. The built-in weight is used at startup and reset `EvalFile <internal>`. The DATAGEN target keeps the selection of the neural network running. The 197326 nodes bench uses perft and itself does not identify the weights.

In Windows, FPC 3.2.2, the built-in neural network reproduced the iterations, nodes, PV and moves of the external neural network in 24 positions at D5 with the option in both states. The eight local games with the client and cutechess-ob were played in Atomic python-chess, four pairs with colors reversed. DATAGEN tests passed after recompiling in the same directory.

The first remote test is limited to an integration experience with target 24 games, 12,000 nodes per play and `ATOMICDB_1102_val.epd`. Check the two workers, the bench, neural network, pairs and PGN before deciding on a separate timed SPRT. Keep these PGN out of practice.

## Repeat in CMD at workspace root

Use new folders. Original results are in `build/blast_gen01`.

~~~cmd
set "BOOOT_TEST_NET=%CD%\nets\gen01_v00.nnue"
set "BOOOT_TEST_ENGINE=%CD%\build\search_shared\candidate\booot_atomic.exe"
set "BOOOT_PLAY_ENGINE=%CD%\build\blast_gen01\play2\booot_play.exe"
python Booot-chess-engine\tests\test_openbench_play.py -v
python Booot-chess-engine\tests\atomic_blast_gen01.py "%BOOOT_TEST_ENGINE%" build\blast_repeat\d7
python Booot-chess-engine\tests\atomic_blast_gen01.py "%BOOOT_TEST_ENGINE%" build\blast_repeat\d8 --depth 8
~~~
