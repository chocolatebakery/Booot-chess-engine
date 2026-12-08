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
scores distinguish the mode. Its playing strength has not been measured.
