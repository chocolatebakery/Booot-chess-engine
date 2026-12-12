# Booot-Atomic search experiments

## Continuation history after capture cutoffs

The optional UCI setting `ContinuationCapturePenalty` defaults to `false`.
When continuation history is enabled, switching it on penalizes previously
searched quiet moves in continuation history after a capture causes a beta
cutoff. It uses the selected `ContinuationBonus`; it does not change ordinary
quiet history or omit moves. Transposition table scores distinguish the mode.

Correction: this behavior was previously attributed to the original Booot
`UpdateFullHistory` in error. In that function, quiet-move penalties are in
the quiet-best-move branch, not the capture branch. The option remains as a
separate experiment, not as an implementation of that original behavior.
In 14,576 paired games the estimate was approximately -1.0 Elo, with a paired
95% interval from -4.3 to +2.3 Elo; this is inconclusive. The option remains
off by default.

## Booot-style continuation updates

`BoootContinuationUpdates` is a separate experimental UCI option, disabled by
default. It adapts the original quiet-best-move continuation updates, the
quiet-move reward condition, and the depth adjustment at a margin of 80.
It uses the selected `ContinuationBonus`; select `booot` for Booot's formula.
Atomic promotions remain tactical. The experiment changes continuation history
only; ordinary quiet history and other original history updates remain separate.
In this mode, `ContinuationCapturePenalty` is ignored. Transposition table
scores distinguish the mode.

In 14,576 games at 5+0.1 with the diagnostic Stormphrax network, this mode
scored 6,583 wins, 6,537 losses and 1,456 draws against the previous update
mode, approximately +1.1 Elo with a paired 95% bootstrap interval of -3.1 to
+5.3 Elo. The result is inconclusive; continuation history and the Booot bonus
were enabled for both players. The option remains experimental and defaults
to off.

The next comparison tests this mode directly against continuation history
disabled. Both players use the same binary, Booot bonus and ordering, with
LMR and quiet history enabled. Only the `ContinuationHistory` option differs.
The local match runner and game files live outside this engine repository.

In that comparison, continuation history scored 6,415 wins, 6,662 losses and
1,499 draws in 14,576 games at 5+0.1 using the diagnostic Stormphrax network:
approximately -5.9 Elo, with a paired 95% bootstrap interval of -10.0 to -1.9.
The off-by-default setting remains in place. This measures the partial Atomic
adaptation in these conditions, not Booot's complete original implementation.

## Atomic countermoves

`CounterMoves` is an experimental UCI option, disabled by default. It records
quiet beta-cutoff responses by the previous move's piece and destination and
orders legal counters after killers in Booot-style phased ordering. Capturing
pieces are recorded before they explode; a quiet promotion uses the promoted
piece. The table is private to each worker. In-check evasions keep their own
ordering. It is independent of continuation history and does not prune moves.

This conservative version does not yet reproduce all original Booot updates:
quiet best moves without a cutoff, transposition-table cutoffs and the original
LMR interaction are not adapted. A paired test is prepared with continuation
history off, Booot ordering on, LMR and quiet history on, and killers off.
The engine, network and book are held constant; only `CounterMoves` differs.
The runner, test data and game files live outside this engine repository.

In 14,576 games at 5+0.1 with the diagnostic Stormphrax network, countermoves
scored 6,542 wins, 6,536 losses and 1,498 draws: approximately +0.14 Elo,
with a paired 95% bootstrap interval of -3.93 to +4.24 Elo. This is
inconclusive. The partial adaptation remains optional and disabled by default;
the result does not measure Booot's complete countermove implementation.

## Atomic capture history

`CaptureHistory` is experimental and disabled by default. It adapts Booot's
attacker/destination/victim table, gravity, depth bonus and score contribution;
Atomic SEE still classifies captures and accounts for explosion material.
En passant uses a pawn as victim for both scoring and updates, unlike the
original update's empty destination. Capture promotions use the original pawn
and victim; quiet promotions do not update this table.

Internal search nodes reward the alpha-improving capture and penalize earlier
unselected captures, but the original root updates are not yet adapted. Each
worker owns its table, and the transposition table distinguishes the mode.
The paired match runner, test files and game results are local and outside the
engine repository; the previous engine binaries remain preserved.

In 14,576 games at 5+0.1 with the diagnostic Stormphrax network, capture
history scored 6,552 wins, 6,492 losses and 1,532 draws: approximately +1.43
Elo, with a paired 95% bootstrap interval of -2.00 to +4.86 Elo. This is
inconclusive. The partial adaptation remains optional and disabled by default;
the result does not measure Booot's complete root-update behavior.

## Root capture history experiment

`RootCaptureHistory` is a separate UCI option, disabled by default and active
only when `CaptureHistory` is enabled in the advanced search with `Threads=1`.
It applies the same Atomic capture updates after a completed root search that
improves alpha: reward the best capture, and penalize previously searched
captures that did not improve alpha. No root update is made on interruption or
fail-low; `searchmoves` limits the candidates used. The history remains local
to the search worker and TT scores distinguish the option.

This is an adaptation, not a complete reproduction of original Booot root
search: Atomic currently has a fixed full upper bound instead of the original
aspiration beta. Its parallel search divides the root into groups; the new
root update is intentionally inactive with multiple threads rather than
learning from partial groups. Internal capture history still works as before.
The previous executable is preserved for comparison. A paired test is prepared
with the same executable and `CaptureHistory=true` on both sides; only
`RootCaptureHistory` differs. Match scripts and game files are local.

In 14,576 games at 5+0.1 with the diagnostic Stormphrax network, root capture
history scored 6,514 wins, 6,480 losses and 1,582 draws: approximately +0.81
Elo with a paired 95% bootstrap interval of -1.95 to +3.58 Elo. This is
inconclusive. It measures this partial, single-thread adaptation with internal
capture history enabled; the root option remains experimental and defaults to
off. The match used the recorded Cute Chess results, including 31 games marked
as illegal move (0000).

## Booot-style aspiration windows

`Aspiration` defaults to true. With advanced search and
one thread, depth six onwards starts with a window of 10 around the last
completed score. As in Booot, fail-low moves beta to the midpoint and lowers
alpha; fail-high raises beta; delta grows by delta div 4 plus 2. With the
separate retry-reduction option disabled, all attempts use the full iteration
depth and share its node and time limits. Interrupted
or unfinished retries retain the previous completed move. Atomic mate scores
and restricted root moves keep the existing rules. Parallel and reference
searches do not use the option.

This is a partial adaptation: original Booot also temporarily reduces retry
depth after fail-high and changes time reserves. The reduction is now a separate
experiment below; time reserves are still deferred. Root capture
history, if enabled, uses the current root beta for its original margin rule.
The preserved binary and new binary remain separate; the local match runner
uses the same new engine for both players and varies only `Aspiration`.

In 14,576 games at 5+0.1 with the diagnostic Stormphrax network and Booot
ordering enabled, aspiration scored 6,602 wins, 6,258 losses and 1,716 draws:
approximately +8.20 Elo, with a paired 95% bootstrap interval of +4.98 to
+11.40 Elo. This supports a gain under the tested conditions. Use aspiration
in subsequent single-thread experiments with this tested configuration.
The match used the recorded Cute Chess
results, including 21 games marked as illegal move (0000).

A follow-up match with `BoootOrdering=false`, the engine default, compared
aspiration on and off using the same engine, network, book and other settings.
In 14,576 games at 5+0.1, aspiration scored 6,588 wins, 6,304 losses and
1,684 draws: +6.77 Elo with a paired 95% bootstrap interval of +3.46 to
+10.09 Elo. Both orderings thus showed gains under these conditions. Aspiration
is now enabled by default and remains configurable through UCI; it applies
only to advanced single-thread search. Other time controls, networks and
threading configurations were not measured by these matches. Local match
files and analysis tools remain outside this engine repository.

## Verified fail-high retry reduction

`AspirationFailHighReduction` is a separate UCI option, disabled by default.
It applies only to advanced single-thread search with `Aspiration=true`. As in
Booot's `Iterate`, each fail-high with absolute score below 1200 increments a
retry reduction, bounded so depth remains at least one; fail-low resets it.
Unlike original Booot, an in-window reduced result is always verified at the
full iteration depth before the engine reports that iteration. If verification
misses the window, retries stay at full depth. Every attempt shares the same
node and time limits; interruption preserves the last completed iteration.

The reduced probes may still alter move ordering, TT state and histories, so
the verification does not make selective searches equivalent in all cases.
The 1200 threshold is inherited from Booot, and has not been tuned or proven
optimal for the Atomic evaluator. An optional compile-time trace is used only
by tests to confirm a reduced attempt is followed by full-depth verification.
The match compares the same new engine and settings with this option on/off;
the previous executable, local match runner and results are preserved separately.

In 14,576 games at 5+0.1 with the diagnostic Stormphrax network and Booot
ordering enabled, verified reduced retries scored 6,310 wins, 6,421 losses
and 1,845 draws: approximately -2.65 Elo, with a paired 95% bootstrap
interval of -5.63 to +0.29 Elo. The result is inconclusive, with a negative
estimate. This tests the verified adaptation, not the original Booot behavior
that can accept a reduced-depth result. The option remains off by default;
the previously tested aspiration windows remain enabled by default. The match
used the recorded Cute Chess results, including 16 games marked as illegal
move (0000).

## Booot LMR base table experiment

`BoootLMR` is a separate UCI option, enabled by default, requiring `LMR=true`
in advanced search. It replaces the existing fixed one-ply reduction with the
original Booot base table for `improving=true`, indexed by node depth and the
one-based number of the searched move. Indices clamp to 1..64 as in the
original upper bound. Atomic's existing reduction eligibility, check and mate
guards, and full-depth re-search remain in place; reductions are bounded so
the child retains at least one ply. The table may request zero reductions.

This is not the complete original Booot LMR: Atomic has not yet implemented
the original improving evaluation or its TT/PV, cutoff, killer, countermove,
history and singular-move adjustments, nor its root LMR and dynamic re-search
depth. The Atomic check guard is stricter than the original. The TT separates
the two modes and each parallel worker receives the configured mode.
The paired match holds `LMR=true`, `Aspiration=true`, `BoootOrdering=true`
and the other settings constant and changes only `BoootLMR`; the engine,
network, runner and game files are preserved as separate local artifacts.

In 14,576 games at 5+0.1 with the diagnostic Stormphrax network and Booot
ordering enabled, this partial Booot LMR adaptation scored 6,508 wins, 6,234
losses and 1,834 draws: approximately +6.53 Elo, with a paired 95% bootstrap
interval of +2.45 to +10.56 Elo. This supports a gain under the tested
conditions. The previously approved Atomic LMR remains available by setting
`BoootLMR=false`. The result does not measure Booot's complete original LMR.
The recorded Cute Chess results include 23 games marked illegal move (0000).

A follow-up match was run with `BoootOrdering=false`, the engine default.
It compares `BoootLMR` on and off using the same engine, network, book and
other settings as the previous match; the local runner verifies their hashes
against the previous manifest. This measures the table adaptation under the
default ordering and provides another condition for deciding whether to
enable it by default. In 14,576 games BoootLMR scored 6,572 wins, 6,203
losses and 1,801 draws: +8.80 Elo, with a paired bootstrap 95% interval of
+4.62 to +12.88 Elo. The hashes matched and all 7,288 opening pairs were
validated. These results retain 28 0000 adjudications and one illegal-move
adjudication for e1c1; the latter was legal according to Booot, Fairy and
python-chess in the recorded position. The reason Cute Chess rejected it
cannot be established from the available log. The 28 0000 positions were
also checked against Fairy. Local match files and analysis tools are outside
this engine repository. After both matches, the UCI default was changed to
`BoootLMR=true`; the existing datagen search does not enable LMR and is
unchanged. The tested executable remains preserved separately.

## Experimental Booot improving for LMR

`BoootImproving` defaults to false and only applies with advanced search,
`LMR=true` and `BoootLMR=true`. It compares the side-to-move static
evaluation with that two plies earlier and uses the original non-improving
LMR table where applicable. As in Booot, check uses a negative-infinity
sentinel; Atomic uses its own NNUE without Booot's ScaleEval and keeps its
conservative LMR eligibility and re-search. The option incurs extra static
evaluations and does not implement the complete original LMR.

Both 4,096-cell tables were compared with the original, non-improving
reductions and TT mode isolation exercised, and the disabled UCI option
matched the preserved executable in move, score and node count in a small
depth-6 sample. Threaded searches, node limits and Atomic positions were
also checked. A local paired match is prepared with this option on and off;
four integration games verified the settings but do not measure playing
strength. The datagen path remains unchanged.

In the complete 14,576-game match, improving scored 6,326 wins, 6,454 losses
and 1,796 draws: approximately -3.05 Elo, with a paired bootstrap 95% interval
of -7.03 to +1.00 Elo. The result is inconclusive; the option remains available
and disabled by default for possible retesting with an independently trained
network. The tested baseline executable and match artifacts are preserved.

## Quiescence tactical-only ordering experiment

The compile-time define `ATOMIC_Q_ORDER_TACTICAL`, disabled by default,
filters quiet moves before quiescence ordering when not in check, after
terminal detection has used the full legal list. Captures and promotions
retain their relative order; check evasions are unchanged. This changes no
quiescence pruning or rules. The two binaries agreed in move, score, nodes
and depth in selected positions and UCI settings, and the variant passed
independent quiescence tests. On 16 positions at depth 6, four paired runs
showed 20.463 s for baseline and 20.417 s for the variant, with identical
3,958,856 nodes. The roughly 0.22% timing difference is inconclusive; the
experiment remains compile-time only. Match binaries remain preserved.
