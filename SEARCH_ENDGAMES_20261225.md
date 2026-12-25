# Atomic endgames in Booot

## OpenBench test 16

[Test 16](https://booot-bench.duckdns.org/test/16/) compared `bitbase` with
`off` on revision `eaf431b` using Gen01 v00. The server counted 697 opening
pairs, with 587 wins, 591 losses and 216 draws for the candidate. The
pentanomial counts [11, 33, 609, 37, 7] reproduce the LLR of −3.0529,
below the lower boundary of −2.9444 for [0, 20] nElo. The estimated
difference was −1.00 Elo (95% interval −6.82 to +4.82). The bitbase alone did not pass.

All 1,428 archived games replayed successfully. The archive contains 34
extra games, so the SPRT uses the server counts only. Just 35 archived
games reached KQK or KPK before a played move. All 35 reached KQK and
34 also reached KPK. Search can encounter these positions in side lines.
Use dedicated conversion tests to assess table accuracy.

## OpenBench test 17

[Test 17](https://booot-bench.duckdns.org/test/17/) compared `full` with
`off` on `2a8345a` with Gen01 v00. Both sides disabled Pawnitisation and
late move pruning. The server counted 2,233 pairs with 1,873 wins, 1,809
losses and 784 draws for the candidate. The pentanomial counts
[25, 122, 1880, 176, 30] reproduce the LLR of +3.4075, above +2.9444
for [0, 20] nElo. Estimated gain was +4.98 Elo (95% interval +1.51 to +8.44).

All 4,510 archived games replayed successfully. The archive contained
2,254 complete pairs and two unpaired games, 44 games beyond the official
count. The complete archive pairs give +4.78 Elo and a diagnostic LLR of
+2.9292. Only the server counts determine the SPRT decision.

Use `full` on both sides for the Pawnitisation experiment. Test 17 measures
the whole endgame package and cannot isolate the contribution of any one
heuristic. The tested executable defaulted to `off`. Master now enables `full` by default, including the queen endgame king walk. Pawnitisation remains on its experimental branch.

December 25, 2026. The previous reference is `604da6b`. The UCI `AtomicEndgames` option starts in `full`. It works in `SearchMode=atomic` and keeps the datagen and reference search intact.

| Mode | Evaluation |
|---|---|
| `off` | Usual assessment |
| `bitbase` | KPK and KQK by retrograde analysis |
| `full` | Tables and experimental adjustments for endgames with more material |

## Architecture and rules

[AtomicSpecialCases and AtomicEvaluateEnding](uAtomicEndgame.pas) follow the separation between recognition and evaluation of [uEndgame](uEndgame.pas). [Atomic table](uAtomicBitbase.pas) follows the [uKPK](uKPK.pas) principle. It standardizes the strong color for White and indexes the two kings, the additional piece, the type of the piece and the turn. The first activation generates the table in memory before starting the workers. The table occupies 1 MiB after construction. The mode change invalidates TT and the mode integrates the signing of scores.

Retrograde analysis starts from checkmates. The attacker minimizes the distance to mate and the defender maximizes it. A single escape without forced defeat is enough to hold the draw. Kings can touch and never capture. Promotion to a queen connects the graphs. The three underpromotions lead to insufficient material under the project rules. Search checks for checkmate, stalemate, explosions, insufficient material, repetition and the fifty-move rule before evaluation.

The table provides distance to mate in plies without history. At stake static evaluation uses ±(12,000 − 10 × distance) cp or zero. Only the search can announce mate. In KQK, if there are fewer plies left until the draw claim than until the mate, the evaluation is zero. In KPK, in this case, the evaluation returns to the neural network because a pawn move can restart the counter. The `eval` command shows separately the neural network value and the end value.

## Compared references in local repositories

- Fairy-Stockfish and MultiVariant, `src/endgame.cpp`. The Atomic Finals
  Fairy MPvM and MQvM match KPK and KQK. Table calculates leaks
  legal, including occupied contact squares, rather than estimating the
  result by the distance of the kings. KXK takes advantage of the pressure on the edge,
  separation of kings and composition of parts. KNK, KBK, KRK and KNNK
  They're still on [uAtomicOutcome](uAtomicOutcome.pas).
- Atomkraft, `endgame.cpp`. KRRK, KRBK and KRNK enter KXK. KQKP,
  KQPKP and KRPKP have their own settings. Strong pawn locked in a3, d3,
  e3, h3, d4 or e4 in KRPKP approximates the evaluation of zero
  are mirrored for Black. The old code itself points to exceptions
  Booot doesn't award these endgames.
- Atomic-Stockfish, `src/evaluate.cpp` and `src/api/atomic_outcome.cpp`.
  We have approved the reduction of the heuristic value as the counter
  is approaching the 100 plies. There are differences in material criteria
  Insufficient, in particular KRK. Existing Booot rules prevail.

The `full` mode moves the neuronal evaluation one-quarter of the difference to the heuristic target, limited to 150 cp per position. Ignore this check fit, with immediate explosion anywhere or with a weak pawn on the seventh. These coefficients are experimental. Unstandarded endings keep the NNUE.

## Verification

The [comprehensive test](tests/test_atomic_bitbase.pas) runs through the 1 048 576 indexes. Check invalid positions and for each valid position recalculate the result from all successors generated by Booot with make/unmake. It counts current mattes among the wins on the strong side.

| Material | Wins | Draws | Longer distance |
|---|---:|---:|---:|
| KPK | 60 918 | 309 362 | 23 |
| KQK | 294 160 | 126 372 | 22 |

In the 1 194 PGN available from [test #14](SEARCH_COMBINED_20261225.md), 55 games reached KPK or KQK before a move. The local test used Gen01 v00, depth 4, one thread, non-persistent TT, an occurrence per position with a counter below 75 and no previous history. The table itself ranked the position before and after the chosen move.

| Mode | Optimal distance or preserved draw | Victory lost | Lost draw | Another distance |
|---|---:|---:|---:|---:|
| off | 1 622 | 52 | 104 | 78 |
| bitbase | 1 856 | 0 | 0 | 0 |

The positions of the same match are related. This comparison measures local decisions according to the table. Elo strength and the additional effect of `full` remain to be measured.

Example of defense in which Black can save the draw with a6b5.

```text
uci
setoption name AtomicEndgames value bitbase
isready
position fen 8/8/k7/P7/8/8/6K1/8 b - - 2 85
eval
go depth 4
```

To play from the engine folder, use FPC and Python with python-chess. Set `BOOOT_TEST_ENGINE` and `BOOOT_TEST_NET` for the executable and neural network. The last command requires OpenBench PGN file.

```text
fpc -B -Mdelphi -Rintel -O2 -Fu. tests/test_atomic_bitbase.pas
tests/test_atomic_bitbase
python tests/test_atomic_endgames.py
python tests/atomic_endgame_probe.py ../build/blast_gen01/ob14-final.pgn.tar recheck.json
```
