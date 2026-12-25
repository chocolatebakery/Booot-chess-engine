# Choice of move stored in TT

## Update after OpenBench #10 with Gen01 v00

**Enable `BoootTTMove=true` by default in the Atomic UCI search.** The reference
previous is in `checkpoint/pre-boootttmove-gen01-20261224`, commit `ceced56`. The [test #10](https://booot-bench.duckdns.org/test/10/) kept BlastWin and ReversibleTT enabled on both sides, Gen01 v00, one thread, 16 MiB hash, paired openings of ATOMICDB_1102_val.epd and nominal clock 25+0.50 adjusted by the workers. It just varied BoootTTMove.

The server accepted H1 after 974 pairs. There were 852 wins, 795 losses and 301 draws. The pentanomial [30, 94, 694, 101, 55] gives LLR +3,0685 to 0 against +20 nElo, above the limit +2,9444. Descriptive estimate of +10.17 Elo, 95% interval from +2.11 to +18.24. No crashes or time losses.

The file contains 2 040 games, 92 above the official total, with 1 019 full pairs and two matchless games. The PGN do not identify the accepted pairs. The LLR of archived pairs is +3,2492, for diagnosis only. Fairy confirmed zero moves after the explosion at event 23. In event 24 Cute Chess rejected d5b5, which is cool. The two Black defenses lose by immediate explosion, d5b5 b8b5 or b4c4 a5d5. The pair made 1–1. Withdrawing a pair of this category would be LLR +3,0686, keeping the decision.

## Historical trial with v17

December 23, 2026. [IRI experience](SEARCH_IIR_20261223.md) is preserved in `checkpoint/pre-booot-ttmove-20261223`, commit `e99b04e`. The Win64 executable of this experience is in `build/search_ttmove/release/booot_atomic.exe`, SHA-256 `03a5b9abea0d7ea2a5d1ae8bb79448eb1989a5df364b6bf924aa815a01f6e4b3`.

**Decision after SPRT — maintain `BoootTTMove=false`.** The test reached the 600 pair limit without accepting any hypothesis. The option is available for re-evaluation with a new neural network of its own.

## Behavior

[Original Search](uSearch.pas#L1028) only proposes a move to the transposition table when it improves alpha. [HashSave](uHash.pas#L135) saves the previous move from the same key if you do not get a new suggestion. In [Atomic](uAtomicSearchAdvanced.pas), the option controls the move used to sort the next search of the same position, including the quiescence.

| Situation in a complete internal node | Off | On |
|---|---|---|
| A move improves alpha, including beta cutting | Keep that move | Keep that move |
| No alpha improvement and there is a suggestion for the same key | Saves the best searched move | Keeps the previous suggestion |
| No alpha improvement and no suggestion for key | Saves the best searched move if there is | Leaves the position without suggestion |

The root preserves the previous choice. The recording of scores and limits keeps the same rules. A valid upper limit continues to allow a cut even without a move. The replacement of a key never transfers the move from another position. The policy belongs to the table of each worker. Changing the option via UCI invalidates persistent tables. The capacity remains at 32 bytes per input. The datagen keeps the value by default.

## Validation with v17

A thread and 16 MiB of hash. I compared the nodes, scores, moves and variants of all iterations with the records of previous compilations in `build/search_iir/release` and `build/search_iir/alpha_move`. Each mode reproduced its reference. The files of differences compare the two modes in the last iteration.

| Series | Nodes off | Nodes on | Different best moves | Different evaluations |
|---|---:|---:|---:|---:|
| 24 general positions, depth 6 | 1 436 750 | 1 330 385 | 2 | 5 |
| 24 general positions, depth 7 | 3 804 423 | 3 739 664 | 2 | 3 |
| 24 general positions, depth 8 | 13 241 671 | 12 317 940 | 4 | 9 |
| 24 mates, depth 5 | 577 843 | 577 613 | 0 | 0 |

They passed 27 Pascal programs and 68 Python tests in Win64. The Bench maintained 197 326 nodes. The suite covers upper bounds without move, collisions, previous suggestions, beta cuts and policy exchange with persistent TT in one and four threads.

The `build/search_ttmove/smoke` test used the four reserved openings with changed colors. The linked option won two wins, one draw and five losses. The eight games validated the configuration, legality and concordance between the logs and the PGNs. They stay out of the SPRT.

## Playing strength SPRT

[script](tests/blast_sprt.py) uses the same binary and the same v17 on both sides. `MoveOn` moves with `BoootTTMove=true` and `MoveOff` with `false`. Remain `BoootTime=true`, `BoootIIR=off`, aspiration, Booot LMR and history of silent moves. The control is 5+0.1, with one thread and 16 MiB of hash per engine. The pentanomial SPRT compares 0 to +10 Elo, with 5% errors and decision for each batch of 30 pairs. There's a maximum of 600 pairs. Without crossing a border, the result is inconclusive.

### Result of December 23, 2026

In `build/search_ttmove/sprt_01`, the final LLR was **+0,495** with borders of ±2,944. In the 20 lots, the accumulated LLR ranged from −0.478 to +0.918. The test ended by pair limit (`inconclusive_max_pairs`).

| BoootTTMove on | Wins | Draws | Losses | Points |
|---|---:|---:|---:|---:|
| White | 339 | 55 | 206 | 61,08% |
| Black | 214 | 67 | 319 | 41,25% |
| Total | 553 | 122 | 525 | 51,17% |

The pentanomial was `[73, 53, 336, 49, 89]`, from zero to two points per pair. The on option won 138 pairs, tied 336 and lost 126. Of the 336 pairs tied, 326 had a win of each engine and ten had two draws. The colors exchanged by aperture allow comparing the two configurations despite the advantage of the White.

The 614 points in 1 200 games correspond to an estimate of +8,11 Elo. The descriptive range of approximately 95% ranges from −7.43 to +23.68 Elo. I used the average of the fractions of points per pair, more or less 1.96 sampling standard errors, and converted the limits to Logistic Elo. The decision follows the predefined SPRT.

### First decision out of the book

In the 600 equal positions after eight plies, White began with 5 100 ms on both sides of the match. The average depth of the last published iteration was 7.56 with the option on and 7.45 off. The mean time between `go` and `bestmove` in the log was 548.6 and 548.7 ms, respectively. The enabled option came deeper in 95 openings, at the same depth in 473 and less deep in 32. The chosen move differed in 74 openings. The small difference in depth in this decision does not establish a gain of strength throughout the match.

### Checks

I confirmed the eight hashes on the manifest and the UCI options. I played PGN moves and reconciled the 1,200 games with the logs and the 600 color apertures changed. The high-precision independent calculation reproduced the LLR of each batch. There were no losses by time, process failures or occurrences of `0000`.

In lot 5, departure 33, Cute Chess flagged `d3h7`. Fairy and python-chess agreed that the move was legal and that the 31 defenses allowed the immediate explosion of the white king. The match 34 also ended with victory of the Black. The pair was worth a point to each engine. To remove it would give LLR +0.496 without altering the conclusion. The variant warnings about `f2h4` and `f8e8` also referred to legal moves.

### Reproduction

To repeat in CMD from the root of workspace, use a new folder. The first match is complete.

```cmd
python Booot-chess-engine\tests\blast_sprt.py --option BoootTTMove --concurrency 6 --output build\search_ttmove\sprt_02
```

The validated summary of the first match is in `build/search_ttmove/sprt_01/result.json`. The previous script is preserved in `build/search_ttmove/blast_sprt_before_ttmove.py` and Git checkpoint.
