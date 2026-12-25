# Booot-Atomic ProbCut

December 24, 2026. **SPRT inconclusive to 600 pairs. We keep `BoootProbCut=off` by default.** Checkpoint `checkpoint/pre-booot-probcut-20261224` points to `7452703`. The previous reference continues in `build/search_correction/candidate/booot_atomic.exe`.

## Hypothesis and implementation

If a capture continues above beta even with an additional margin and after two checks, Booot can save the cost of searching the node to full depth. The risk is that the short search will miss a defense, in particular a counterexplosion.

[Original ProbCut](uSearch.pas#L843) and [NextProbCut](uSort.pas#L589) determine the parameters and order of operations. In [uAtomicSearchAdvanced](uAtomicSearchAdvanced.pas), the experiment maintains the test after the null moves and before the IIR. It is eligible in a null window node out of check, from D = 5. As the root has its own search, the first opportunity is in depth iteration 6.

1. Calculate threshold B = beta + 85. A TT-compatible input of current search, with depth at least D − 3 and score below B, veto the attempt.
2. First try TT suggestion if it is among the legal catches. Sort the rest with Atomic routine. Require Atomic SEE at least equal to B minus static evaluation. A capture that fails filter remains available in normal search.
3. After capturing and updating the NNUE accumulator, test the quiescence. If hit B, confirm D − 4, again with null window. Reject matt values at any stage.
4. If both tests pass, the active mode returns the confirmation score and saves a lower limit on the TT to D − 3, including the capture ply.

### Atomic Protections

- Do not try cutting near the mate limit or pile, with less than two legal choices, adjacent kings, en passant available, promotions, immediate threat of explosion from either side, `Rule50 >= 90` or reduced material. At least two pieces are required in addition to the king and pawns on either side before and after the explosion.
- [tactical classification](uAtomicSee.pas) excludes terminal results, sheikhs, explosion threats and new attack lines. After capture, also check if the opponent can blow up the king. In the regression test after `g1f3`, the capture `e5d4` vacates the file d and allows `d1d7` with immediate White victory.
- The two auxiliary searches have been private, without writing on TT, PV or main search history, without LMR and without recursive ProbCut. An explosion removes material irreversibly, so repetition only needs the history after capture. The evidence counts for the limits of nodes and time. The interruption undoes the capture and cancels the cut.
- The TT distinguishes the active mode from the uncut modes at table level. The input continues to occupy 32 bytes. The data generator and the NNUE inference remain the same.

## Audit

In `audit`, the engine verifies each proposed cut by continuing the normal search in the original window, with the same heuristics of the reference. A glitch means that this search is below beta. In `on`, the cuts alter the tree and TT, so the two series can visit different nodes. The audit measures the risk in the reference tree and does not show that the algorithm is accurate.

With `SearchDiagnostics=true`, the `info string probcut` line contains attempts, auxiliary nodes, confirmations initiated, cuts, checks, failures, lost mates and TT vetoes. Audit mode includes the `probcut_sample` line with the path and capture of a fault when it exists.

| Gen01 v00 | Nodes off | Nodes on | Difference | Verified cuts in audit | Failures | Cuts on |
|---|---:|---:|---:|---:|---:|---:|
| 24 general positions, D7 | 3 456 598 | 3 343 991 | −3,26% | 127 | 0 | 326 |
| 24 general positions, D8 | 11 129 015 | 10 793 817 | −3,01% | 889 | 0 | 1 609 |
| 64 openings Fairy, D7 | 7 549 902 | 7 520 907 | −0,38% | 64 | 0 | 128 |
| 24 mates, D7 | 16 073 251 | 16 073 251 | 0% | 0 | 0 | 0 |

The off mode reproduced reference iterations in general positions and mattes. In auditing, the additional nodes coincided with the cost of the evidence. The published variants coincided with the reference. The 24 mates kept moving and away, without activating the mechanism. The 64 additional openings were drawn without `weather-factory/atomic-p4-f12.epd` replacement with the Seed 20261224.

With the option on, you changed one move in the general positions at each depth. The D7, `opening_70` went from `h3f4` to `f2f3` (+82 to +91 cp). The D8, `game_7_ply_16` went from `h2h4` to `d2d3` with the same score of −251 cp. In `game_22` kept `d3d4` and went from +687 to +691 cp. In the 64 additional openings did not change the best move.

In six pairs of measurements with alternating order after heating, the median time per pair was −6.21% in the 24 general positions at D7. The off-set times ranged from 4.71 to 5.91 seconds per series, so the time measurement is indicative. For each series we calculated the average depth in 24 positions. With 30,000 nodes per position, the median was 5.54 in both modes. With 50 ms per position, it went from 5.58 to 5.63. These local measurements do not allow us to conclude that there has been Elo gain.

## The SPRT result of 24 December 2026

In `build/search_probcut/sprt_01`, both settings used the `e2ae369` executable with Gen01 v00. Only `BoootProbCut` varied. The LLR reached a maximum of +2.756 after 510 pairs and ended in **+2,274** in 600 pairs. None of the 20 lots crossed the limits of ±2,944. The test between 0 and +10 Elo ended without a decision. The option is available for new validation with independent openings, without prolonging this test.

| ProbCut on | Wins | Draws | Losses | Points | Score |
|---|---:|---:|---:|---:|---:|
| White | 386 | 70 | 144 | 421/600 | 70,17% |
| Black | 161 | 82 | 357 | 202/600 | 33,67% |
| Total | 547 | 152 | 501 | 623/1 200 | 51,92% |

White scored 68.25% of the points. ProbCut won 23 points against control with each color. The pentanomial `[33, 49, 405, 65, 48]` corresponds to 113 pairs won, 405 tied and 82 lost. Of the pair tied, 386 had a win from each engine and 19 had two draws. The score is equivalent to an estimate of +13.32 Elo in this sample. The decision follows the limits of the SPRT.

### First decision out of the book

In the 600 openings, White began searching with 5 100 ms after eight plies. The last depth published before `bestmove` increased from 7.537 to 7.645 on average. With ProbCut, the engine reached deeper in 72 openings, at the same depth in 520 and less bottom in eight. Changed the move in 25. The average time from `go` to `bestmove` increased from 527.3 to 534.0 ms. This comparison covers only the first decision and the time consumed also varied.

### Validation of the match

The eight hashes on the manifest match. The records confirmed the neural network, the UCI options and the absence of process failures or time-losses. The reproduction of the PGNs confirmed the legality, the apertures with changed colors and the agreement with the results of the records. A second decimal precision calculation reproduced the LLR of each lot with an error less than 10⁻¹³.

Fairy and python-chess confirmed the four endgames with `0000` after explosion of the black king, in the games 5, 25 and 26 of lot 4 and 28 of lot 9. We kept the results. Delete the three affected pairs would give LLR +2,377 and the same decision.

## Checks and playback

Ryzen 5 3600XT, Free Pascal 3.2.2 Win64, `-B -Mdelphi -Rintel -O2`. One thread and 16 MiB of hash per engine. SHA-256 are as follows.

| File | SHA-256 |
|---|---|
| `build/search_probcut/candidate/booot_atomic.exe` | `b656fb8fc5a20f0691e0513d3d08c417fc25b3c1bfc32adc3641831d49ddcebb` |
| `nets/gen01_v00.nnue` | `d79ee2299cfe36e4414994c40df470a97da780eaab4e5aa31eb505e2e07af31c` |

The benth kept 197 326 nodes. They passed the 28 Pascal tests, the 81 usual Python tests with v17 and the four [UCI specific tests](tests/test_probcut.py) tests with Gen01 v00. The [Pascal tests](tests/test_deeper_tt.pas) include the history key veto, the lower limit on TT, interruptions in both phases and tactical protections.

At the root of the workspace, repeat the audit and measurements in the CMD with new outputs.

~~~cmd
set "BOOOT_TEST_NET=%CD%\nets\gen01_v00.nnue"
set "ENGINE=build\search_probcut\candidate\booot_atomic.exe"
python Booot-chess-engine\tests\atomic_probcut_audit.py "%ENGINE%" build\search_probcut\d8_repeat.json --depth 8
python Booot-chess-engine\tests\atomic_probcut_audit.py "%ENGINE%" build\search_probcut\epd_repeat.json --epd weather-factory\atomic-p4-f12.epd
python Booot-chess-engine\tests\atomic_mate_probe.py "%ENGINE%" build\search_probcut\d7_repeat --option BoootProbCut --general-depth 7
~~~

The `build/search_probcut/smoke` test confirmed the setting of Cute Chess and the neural network on both sides. There were five wins and three losses for the active option in the four reserved openings. The eight games are out of the force test.

[SPRT](tests/blast_sprt.py) compares `BoootProbCut=on` with `off` on the same executable, to 5+0.1. It uses up to 600 pairs of `build/search_blast/lichess-604.pgn`, changed colors, six simultaneous games and lots of 30 pairs. Hypotheses of 0 and +10 Elo, errors of 5%, limits ±2,944. Without crossing a limit, the result becomes inconclusive. `BoootTime`, `BoootLMR`, `QuietHistory` and aspiration stay on. `BoootCorrection`, `BoootSingular`, `BoootTTMove` and `BoootIIR` remain off.

~~~cmd
python Booot-chess-engine\tests\blast_sprt.py --option BoootProbCut --concurrency 6 --output build\search_probcut\sprt_02
~~~
