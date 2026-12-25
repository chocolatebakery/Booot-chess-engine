# Pawnitisation on Booot-Atomic

Experiment of December 25, 2026, from `65c3c91`. In Cute Chess use `SearchMode=atomic` and activate `Pawnitisation`. The option starts off and can be combined with any `AtomicEndgames` mode.

## OpenBench test 18

[Test 18](https://booot-bench.duckdns.org/test/18/) toggled only
`Pawnitisation` on revision `2a8345a` with `AtomicEndgames=full` on both
sides. The candidate scored 180 wins, 195 losses and 89 draws in 232
opening pairs. Counts [3, 26, 188, 13, 2] reproduce the LLR of −3.1332,
below −2.9444 for [0, 20] nElo. The estimated difference was −11.24 Elo
(95% interval −22.44 to −0.05). Keep the option disabled by default.

All 475 archived games replayed successfully. The archive has 237 complete
pairs and one unpaired game, 11 games above the official count. A local
KingWalk replay with Gen01 v00 compared the UCI endgame and Pawnitisation
scores before each played move matching the material filter. Of 4,806
such positions in 163 games, 1,392 stable bishop positions in seven games
and 98 isolated pawn positions in one game changed score. All eight games
ended in draws. Repeated positions count separately. This diagnostic
cannot measure effects in search branches or establish why games were lost.

## Idea and limits

Illion explains [the defense against the bishop](https://illion-atomic.netlify.app/2017/10/06/pawnitisation-bad-b/) and [pawn breaks and zugzwang](https://illion-atomic.netlify.app/2017/10/13/pawnitisation-breaking/). The [public study](https://lichess.org/study/iS3Dp19A) provides the positions used in the tests. The diagrams are for validation only.

The [implementation in Pascal](uAtomicPawnitisation.pas) looks for positions with both kings, equal pawn counts, a single bishop and no other pieces. The defense can be good if all the defending pawns are on squares of the opposite color to the bishop and the structure resists trade. The search can thus choose a move that **enters** this endgame or avoid an unfavorable simplification. This does not adjudicate draws or change move generation or datagen.

The structural test reuses Booot's passed pawn masks. For every possible advance by file, look for the first block or contact and simulate the removal of the two pawns in a change. If there is a choice, it is sufficient for the defender to answer that will preserve the structure. When contact already exists, the attacker can choose capture or advance. An exchange can free another pawn, so the procedure goes back to examining all the files. The model leaves non-pawn pieces for the real search. Doubled or passed pawns and exhaustion of the 128-state budget prevent adjustment.

To detect the risk of zugzwang, the defending king needs close access to two neighboring squares outside the bishop's color. Occupied squares, pawn attacks and blast zones are excluded after immediate progress. In check, in the face of threat of immediate explosion or possible capture en passant, the usual assessment prevails. These filters are approximations.

When the structure seems stable, only the advantage of the bishop's side is divided by 64. The experimental factor leaves a small difference between waiting moves. The option also evaluates at zero pure pawn endings of one or two pairs of isolated pawns in the same files, face to face and without check. This covers lines in which the bishop disappears in the explosion and affects these settings regardless of how they were hit.

## Local test

Gen01 v00, one thread, depth 6, no three-piece tables. Values in centipawns from the perspective of the side to move.

| Position | Off | On | Move with the option enabled |
|---|---:|---:|---|
| Basic defense | +837 | +13 | Bb5+ |
| Linked pawns | +1014 | +15 | Kf2 |
| Separated stable pawns | +980 | +16 | f4 |
| Vulnerable separate pawns | +1019 | +973 | b4 |
| Zugzwang with bishop | +1454 | +1248 | Bg5 |
| After 24.d4 | −752 | −14 | ...d5 |
| Basic example after g4 | −634 | −13 | ...fxg3 e.p. |

Depth 9, the basic case maintained +13 and defenses ...d5 and ...fxg3 continued to be chosen. In [example of separate pawns](https://lichess.org/study/iS3Dp19A/8IPwtxaM) the result returned to +931. The evaluation can change abruptly when a variant comes out of the recognized standards. There is still a need to validate the stability in play and measure the effect on Elo.

Example UCI with loaded Gen01 v00 neural network. The `eval` command presents neural network evaluation and static classification. `go` searches normally.

```text
uci
setoption name Pawnitisation value true
isready
position fen 4k3/8/B7/8/3p1p2/3P4/6P1/K7 w - - 0 1
eval
go depth 6
```

To repeat [tests](tests/test_pawnitisation.py), set `BOOOT_TEST_ENGINE` and `BOOOT_TEST_NET` and run `python tests/test_pawnitisation.py -v` from the engine folder. The move test depth 6 uses the D79EE229 neural network.

## Studies by Tipau and Illion

[additional tests](tests/test_study_endgames.py) use positions from both studies to check moves and results. Comments and games do not enter training. Options are independent.

- With `AtomicEndgames=full`, [the maneuver of king and queen](https://lichess.org/study/ikJM4K3L/O9A1kApR)
  influences KQKP and KQPKP. With kings connected, the evaluation favors approximation
  The king of the enemy pawn, press this pawn with the queen and reduce the squares
  available to the defender king to maintain contact
  after the defender moves, withdraws the king defender of the occupation used
  The capture restricts the contact squares only if the
  The explosion saves the attacking king, it's geometric estimates
  The overall limit of 150 cp remains.
- With `Pawnitisation=true`, [Illion's second problem](https://lichess.org/study/iS3Dp19A/XXiVYZ87)
  motivates an exception to the calculation of the waiting space. If the king blocks
  the double advance of a pawn in the neighboring file, the attacker to play can
  Prepare a blast zone on two advances after Kd5, Kb7,
  c4, Kc7, Be7 and f5, the threat of c5 followed by c6 prevents the engine
  reduce the evaluation from +895 to +13 cp. Depth 7, to Gen01 v00
  chose Kd5 at the beginning of the problem and c5 at that intermediate position.

### Conversion test

We compared the previous revision `bf33c8a` and this amendment, both with `AtomicEndgames=full` and `Pawnitisation=false`. White tried to convert the four endgames of Tipau with queen and opposing pawn (Corners 2 and King Walk 1 to 3), once every depth from 4 to 7. Black always used the previous revision at the same depth. Gen01 v00 network, one thread, repetition and draw claims by python-chess, limit of 80 plies per attempt.

| White | Wins | Draws | Unfinished |
|---|---:|---:|---:|
| Prev | 4 | 11 | 1 |
| With the maneuver | 8 | 7 | 1 |

The set is small and was used in development. The result does not estimate Elo. The separate proposal to subsidize the corner with two queens was withdrawn after losing a conversion to depth 7. The connection of the kings in KQK remains covered by the three-piece table. The pawn race of the last chapter is as a regression test.
