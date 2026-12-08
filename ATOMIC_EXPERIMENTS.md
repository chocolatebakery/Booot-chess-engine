# Booot-Atomic search experiments

## Continuation history after capture cutoffs

The optional UCI setting `ContinuationCapturePenalty` defaults to `false`.
When continuation history is enabled, switching it on penalizes previously
searched quiet moves in continuation history after a capture causes a beta
cutoff. It uses the selected `ContinuationBonus`; it does not change ordinary
quiet history or omit moves. Transposition table scores distinguish the mode.

This isolates one part of the original Booot `UpdateFullHistory` behavior.
It does not implement its complete update rules, other best-move updates,
margin adjustment, capture history, or transposition-table update conditions.
The effect on playing strength has not been measured. Both the existing search
behavior and the original Atomic rules remain available unchanged by default.
