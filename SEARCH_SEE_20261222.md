# SEE for Atomic

December 22, 2026. [previous reference](SEARCH_FP_20261222.md) is in `checkpoint/pre-atomic-see-20261222`, commit `3782fb2`. Win64 Executable checked in `build/search_see/verified/booot_atomic.exe`, SHA-256 `fbc0357e1f459d9b0608fff3c5244dff13a25b0441bfec884ea888004ee742d5`.

**Decision — use the bitboard calculation for sorting and maintaining the quiescence without pruning by SEE.** The new implementation reproduced the tree researched by the previous version. The audit found material sacrifices that give mate.

## Comparison of the five local copies

| Engine and code consulted | Treatment of explosion and quiet moves |
|---|---|
| Fairy-Stockfish, `src/position.cpp`, `blast_see` and `see_ge` | Matches origin, destination and neighbors not pawns. For a quiet play uses the less expensive attacker in the destination. An attacker already included in the explosion has additional cost zero. |
| Stormphrax-atomic, `src/see.h`, `gain` and `gain_atomic` | Adds victims by color, treats the pawn of en passant explicitly and tests the kings. In the local copy the sum of the minimum for quiet moves is within the cycle of attackers, and can add several times. |
| MULTIVARIANT-STOCKFISH, `src/position.cpp`, `see<ATOMIC_VARIANT>` | Uses the half-game component of the piece/house table. For quiet moves tests the opponent attackers of fate against the threshold. Deletes origin and attacker from the collateral sum. |
| ATOMKRAFT, `position.cpp`, `Position::see` | The Atomic section sums up the initial difference and the non-peons neighbors. The empty destination branch returns zero, including en passant. |
| Atomic-Stockfish-main, `src/position.cpp`, `Position::see_ge` | Uses the less expensive attacker outside the king, considers the possibility of refusing a capture and distinguishes the explosions of both kings. The initial test treats moves of a special type as zero against the threshold. |

The SEE on [Pascal](uAtomicSee.pas) maintains the previous scale of 100/300/300/500/900 and the material equality at zero. Some of the engines apply a penalty of a unit to draw catch. Changing this threshold or the values of the pieces would alter the sorting and require an independent experience.

## Calculation and limits

1. `AtomicCaptureGain` creates a mask with the origin, victim and neighbors occupied by non-peons. The union avoids counting an adjacent attacker twice. No en passant the center is empty fate and the victim is after him. A promotion with capture consumes the pawn. The explosion of the king himself takes priority over that of the opponent in pseudolegal entries.
2. `AtomicStaticExchange` makes the move quiet and enumerates only the centers capable of removing the moved piece or tower from the rock. For each attacker check the safety of the king with the occupation after the explosion. An attacker can win immediately if he destroys only the opposing king. The opponent may refuse capture. The result measures local exchange, without assessing threats in other areas.
3. `AtomicCaptureTactic` distinguishes the king's explosion, mate, draw, sheik, immediate threat of explosion and new line of attack. `AtomicCaptureOpensLine` compares the rays of the bishops, rooks and surviving queens against opposing targets who also survived. A new line is a geometric warning. It does not show that a continuation is legal or forced.

The third step is optional and used in the audit. It does and undoes the capture to consult the engine's own rules, including endgames and evasions. The game executable uses only the exchange calculation to sort. There is no change to the classic `GoodSee`, NNUE, ordering weights or UCI options.

## A Sacrifice That Gives Mate

```text
8/1p1k2pp/2pPb3/p1K5/3n4/4b1P1/PPP2N1P/R5R1 b - - 1 24
```

Black play `d4c2` (`Nxc2#`). They lose the horse by pawn, with SEE material of −200. The exit of the d4 horse opens the diagonal e3–d4–c5 to the black bishop. The white king survives the explosion, but remains in undefended check. Python-chess confirmed the mate. A second test position allows `f3d4` and distinguishes the same sacrifice with check from a mate.

## Quiescence audit

The [tool](tests/atomic_see_profile.py) provides a local copy with [Pascal counters](tests/uAtomicSeeProfile.pas), a 16 MiB thread and TT. Checks the sequence of iterations, nodes, variants and best move against the normal executable. Counts researched catches, including repetitions between iterations and windows. The narrow window scores can be limits.

| Captures with negative SEE | Events | They improved alpha | They hit beta | They've improved alpha with mate score |
|---|---:|---:|---:|---:|
| 24 general positions, depth 6 | 158 502 | 828 | 795 | 0 |
| 24 matt positions, depth 5 | 27 720 | 419 | 419 | 10 |

The groups are exclusive. First we separate evasions, defenses, TT play, promotions, en passant, adjacent kings and immediate explosions available. Then the tactical classification applies. The ten mate results were eight immediate endgames and two continuations forced by check or threat. They are occurrences in the tree, without inference on the number of different games or mates.

In the general series, 25 out of 13 688 negative catches classified as line opening improved alpha. Even after all exclusions, 350 of the remaining 131 208 improved alpha and 341 reached beta. In the mate series there were still six alpha improvements in the remaining group. A future delta pruning experience will have to measure the risk with actual static assessment, margin and window.

## Validation and cost

The [Pascal differential test](tests/test_atomic_exchange.pas) checked 78 082 moves, including 6 746 catches and 1 096 line openings. Compares the gain with the actual material after executing the moves, lists all legal responses to quiet moves and checks the full restoration of the board. They passed 27 Pascal programs and 61 Python tests, including independent comparison with python-chess. The initial perft maintained 197 326 nodes.

With v17, one thread, 16 MiB cold TT and diagnostics off, I made six alternate pairs after heating. Each pair played exactly the iterations, nodes, scores, moves and main variants. The time variation is the median of paired relative differences.

| Series | Median time prior | New median time | Difference |
|---|---:|---:|---:|
| General, depth 6 | 1 978 ms | 1 861 ms | −5,77% |
| Mates, depth 5 | 785 ms | 771 ms | −1,59% |

No Elo Estimate. The local `build/search_see/paired` folder stores measurements with the SHA-256 binary specified above. The `tactics` folder contains the audit report, with examples of FEN, capture evaluation, window and UCI sequence per group.

To repeat the audit on Windows from the root of workspace, choose a new output directory.

```powershell
python Booot-chess-engine/tests/atomic_see_profile.py build/search_see/verified/booot_atomic.exe build/search_see/repeat_01
```
