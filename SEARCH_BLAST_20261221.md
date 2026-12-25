# Step 3 · Explosion threats

December 21, 2026 · `53f35f9` reference preserved in `checkpoint/pre-blast-20261221`. Previous game binary is [step 2](SEARCH_COST_20261221.md).

**Decision** — Keep the three options off by default. The `BlastWin` SPRT ended inconclusive. Reevaluate with the next Booot network. [TT-2](SEARCH_TT_20261221.md) is the next candidate for separate match.

## BlastWin's match with v17

In 600 pairs, `BlastWin=true` obtained **544 wins, 128 draws and 528 losses**, or 50.67%. As White it recorded 345 wins, 72 draws and 183 losses. As Black it recorded 199 wins, 56 draws and 345 losses. The White totaled 62.83% in the set of games. Each opening was played by the two settings with colors reversed.

Pentanomial by points on the ON side, from 0 to 2 in steps of 0.5, equal to `[44, 47, 407, 53, 49]`. The logistic SPRT had H0 of 0 and H1 of +10 Elo, errors of 5%, verification to each batch of 30 pairs and ceiling of 600 pairs. The final LLR of −0.092 was between −2.944 and +2.944. The descriptive estimate is +4.6 Elo, with an approximate 95% interval of −7.7 to +17.0 by the variance of the pairs. There was no statistical decision.

Cute Chess local, 6 simultaneous games to `5+0.1`, 1 thread and 16 MiB of hash per engine. Both used the `37262d9` executable, the v17 `04B2F8D9`, Atomic search, Booot LMR and QuietHistory. Killers, BlastLMR and BlastQ were shut down. The logs confirm the options and neural network. The 1,200 games were played and the PGN results checked with the logs.

The openings came from [Atomic Public Archive of the January Lichess 2016](https://database.lichess.org/atomic/lichess_db_atomic_rated_2016-01.pgn.zst). The extractor chooses 604 distinct positions after eight plies, ratings of at least 1800 on both sides, normal end, untitled BOT declared, direct check or explosive capture winning at the end of the prefix. Only the first 600 entered the test. The remaining four served for prior verification. These PGN stay out of practice.

### Cute Chess Divergence

Lot 5 stopped in the validation of departure 33. Cute Chess declared `d3h7` illegal on `r1b1k1nr/pppp1ppp/2n1p3/2b1P3/5q2/3B1N2/PPPP1PPP/RNBQ1K1R w kq - 3 6`. Fairy and python-chess agreed on 31 legal moves, including `d3h7`, and legal responses after each alternative. They all allow an immediate explosion of the white king. For `d3h7` the answer is `c5f2`. The original result of 0–1 has been preserved. In match 34 the Black also won, so the pair earned a point for each configuration. No pair has been replaced. There were no `0000` cases.

The rule of verification of this divergence was introduced after the incident. The original and revised manifests are in `build/search_blast/sprt_01`, along with the logs, PGN and `result.json`. You just changed the checker. The recovery revalidated the previous batches and maintained all parameters. The four regression cases are in `tests/test_blast_sprt.py`.

### Move Match

With the file decompressed in `build/search_blast`, the extractor uses the seed 20261221 and produces the book of SHA-256 `d4bdc7ff74ec58bff06ddf6d541e62990d9daf98152c4b574e4fbf1c4305f256`. Run the first line only if the book does not yet exist. The runner depends on the pentanomial model and the checker in `weather-factory`, the local Fairy, v17 and the original executable of this step. Use `--resume` only to resume an existing folder after a full batch.

```powershell
python Booot-chess-engine/tests/blast_openings.py build/search_blast/lichess_db_atomic_rated_2016-01.pgn build/search_blast/lichess-604.pgn
python Booot-chess-engine/tests/blast_sprt.py --output build/search_blast/sprt_repeat --concurrency 6
```

## Semantics

- `AtomicInCheck` continues to represent direct check. In `uAtomicBlast.pas`, a threat is a capture that can blow up the opposing king and leave the king himself on the board. The tactical classification is independent of clocks and repetitions. The search solves the terminals first.
- `AtomicHasWinningCapture` seeks adversaries adjacent to the opposing king and out of reach of the King's own explosion. An attacker who leaves his king under direct attack can win if the explosion ends immediately. The capture en passant uses the empty destination house as a center. The function returns a witness move. In the search, `AtomicWinningCaptureInList` reuses already validated catches and maintains the order and exact promotion allowed by the root.
- `AtomicUnderBlastThreat` tests the hypothesis that the opponent can play now, maintaining the placement of the pieces. It does not transfer the right en passant, does not play a null move and does not change the keys or history.
- `AtomicCreatesBlastThreat` requires the transition from no immediate win to at least one blast opportunity from the same player after the move. `AtomicResolvesBlastThreat` requires a previous threat and eliminations of all immediate opposing wins, including self-defence. The two auxiliaries get legal moves. In the search, the LMR takes advantage of the already updated board.

## UCI Experiments

| Option | Behavior |
|---|---|
| `BlastWin` | After solving terminals and applying `searchmoves`, returns the winning capture with mate in one. In the internal nodes uses the distance from the root. The PV ends in the explosion. An immediate hit on the root visits zero children. |
| `BlastLMR` | Protects from reduction only the silent who create a threat and who would receive positive reduction after the normal Booot criteria. |
| `BlastQ` |In the quiescence recognizes immediate wins. If you are threatened out of check, suspend the stand pat and search for all legal answers during a defensive shift on the way. The answers may include a draw or a win of its own. Sheikh evasions are still available.|

`SearchDiagnostics=true` shows the cumulative `info string blast` search counters. Each task increases its own counters. TT checks the combination of options before reusing scores. The `wins` metric counts search shortcuts, including repetitions of a position, and not winning games.

## Validation

The oracle in `tests/test_atomic_blast.pas` executes captures from the legal list and restores the board. To test the opponent uses a copy with the turn changed and the en passant cancelled. The comparison included 13 592 positions, of which 177 came from two local games in stage 1. There were 2 390 positions with immediate victory, 2 486 with opposing threat and 13 409 transitions verified. There were no differences. In the same cyclic sample of 1,024 positions, the oracle took 203 ms to 65 536 queries and the bitboards took 297 ms to 4 194 304 queries. This only measures the detector.

| Sequence | v17 verification |
|---|---|
| `g1f3 a7a6 f3g5` | Threat without sheik. Depth 1, forcing `f3g5` from the previous position, `BlastWin` PV ends in `f3g5`. With `BlastQ` includes the `f7f6` response. |
| `g1f3 a7a6 f3g5 a6a5` | `g5f7` gives mate in one. The pawns in e7 and g7 survive. Force `a6a5` in the previous move gives matt in −1 and PV `a6a5 g5f7`. |
| `g1f3 a7a6 f3g5 f7f6` | F7 capture disappears. The test does not presuppose equality of assessment. |

They've passed 22 Pascal and 73 Python tests. Two historical tests of Killers and QuietHistory were left without the specific old executables. Initial Perft to Depth 4 of 197 326 nodes. Covered adjacent kings, simultaneous explosion of kings, removed piece that opens a line, winning counterattack, sheikh capture, restricted promotion to horse, en passant, repetition, rule of 50 moves, interruptions and parallel search. With the options turned off, the 24 positions maintained depth, nodes, score and PV of step 2 in all iterations up to 5.

### Separate Castling

At FEN `7r/pp6/3p4/8/2P1R1b1/8/PP1k4/R3K3 w Q - 11 28`, Booot, Fairy and python-chess 1.9.1 include `e1c1`. Booot and Fairy's perft gave 22 and 682 to the first two levels. The local Cute Chess received the exact FEN by PGN and declared the move illegal when a test client sent it. See `build/search_blast/arbiter/comparison.json` and `castle_pgn.log`. The internal cause of the referee has not been investigated.

## Measurements

Win64, Ryzen 5 3600XT, FPC 3.2.2, `-B -Mdelphi -Rintel -O2`, one thread, Hash 16 MiB, neural network v17, process and new TT by position. The 24-position sample is that of step 2. The file of defenses counts nodes with extension. To isolate the defensive shift compare `Win+Q` with `Win`.

| Depth | Options | Nodes | Qnodes | Threats between LMR candidates | Defences |
|---:|---|---:|---:|---:|---:|
| 5 | Off | 403 274 | 329 897 | 351 / 10 738 | 0 |
| 5 | Win | 385 790 | 313 645 | 353 / 10 735 | 0 |
| 5 | LMR | 412 203 | 338 220 | 354 / 10 755 | 0 |
| 5 | Win+Q | 552 788 | 479 085 | 392 / 10 850 | 11 577 |
| 6 | Off | 1 455 854 | 1 112 006 | 1 530 / 52 471 | 0 |
| 6 | Win | 1 378 728 | 1 044 786 | 1 533 / 52 081 | 0 |
| 6 | LMR | 1 487 774 | 1 137 620 | 1 504 / 52 649 | 0 |
| 6 | Win+Q | 1 771 492 | 1 430 896 | 1 874 / 54 874 | 30 896 |

At depth 6, `BlastWin` reduced the nodes by 5.30% and kept the 24 best moves. The first deviations of the score occurred at this depth in `opening_125` (+163 → +143) and `game_8_ply_16` (+353 → +359). Without LMR, all iterations of the 24 positions gave the same score and played with and without the shortcut. This suggests interaction with selective search. Doesn't prove a score is any better.

With the options off, 2.92% of the reduced moves created a new threat. The `BlastLMR` protection increased the nodes by 2.19% and changed two best moves. The extension of `BlastQ` increased qnodes by 36.96% compared to `BlastWin` and 52.75% at depth 5. In `opening_26` already changes the score in the first iteration. The position differences are in the `summary.json` files.

Without diagnosis, in seven pairs alternated after heating, the candidate with everything turned off varied +1.30% and +1.19% in time against step 2 in the initial a depth 8 and in the match after 65 plies a depth 9. Against the unplugged candidate herself, `BlastWin` varied −6,75% and +0,10%, `BlastLMR` +9,55% and −0,14%, and `BlastWin` with `BlastQ` −7,19% and −5,59%. Trees can change. These two time trials don't measure Elo.

## Repeat

PowerShell from workspace, with python-chess and v17. Each output folder is new.

```powershell
$p = 'Booot-chess-engine/tests'
$env:BOOOT_TEST_ENGINE = (Resolve-Path build/search_blast/candidate/booot_atomic.exe).Path
$env:BOOOT_TEST_NET = (Resolve-Path build/atomic_grouped_tt/gen00_v17.nnue).Path
$r = 'build/search_blast/repeat-' + (Get-Date -Format yyyyMMdd-HHmmss)
python "$p/test_atomic_blast.py" -v
python "$p/atomic_blast_profile.py" $env:BOOOT_TEST_ENGINE "$r/depth5" --depth 5
python "$p/atomic_blast_profile.py" $env:BOOOT_TEST_ENGINE "$r/depth6" --depth 6
python "$p/atomic_blast_profile.py" $env:BOOOT_TEST_ENGINE "$r/control" --depth 6 --no-lmr
Get-Content build/search_blast/checks/games.fen | build/search_blast/checks/blast.exe replay
```

The game executable is in `build/search_blast/candidate/booot_atomic.exe`, SHA-256 `ec1e579a973571e9c2b024078e0dcb247fcc21a87e45db60cf569c7717a67a0f`. Use the absolute path of v17 in Cute Chess. The local artifacts are in `build/search_blast`, including `checks`, `validation`, `equivalence`, `pairs`, `timing`, `depth5`, `depth6` and `control`. The reference remains in `build/search_cost/staged/booot_atomic.exe`.
