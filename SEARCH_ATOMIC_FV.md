# Atomic FV and early stand pat, 26 December 2026

## Design

The reference is the guarded Gen01 play build at 6b41c6d. The original Pascal engine transfers Search to FV at nonpositive depth in uSearch.pas. AtomicFV follows that split and recurses directly on tactical moves. Shared helpers handle stop requests, node accounting, outcomes, blast wins, move ordering and history restoration. The handoff counts one node. The principal search retains PVS, reductions, extensions and quiet pruning.

In check, FV searches legal evasions with no stand pat. Outside check, the normal tactical generator covers captures and all promotions, including en passant and underpromotions. BlastQ can still spend its single defensive turn. Delta pruning and its audit remain available with their existing defaults.

A sufficient proof of legal play allows a stand-pat cutoff before generating captures. Both kings must exist, the side to move must be out of check, the halfmove clock below 100, the EP square absent, and the current key below the repetition threshold. An unobstructed single pawn push from outside all visible sliding rays of the friendly king cannot expose that king. The pawn also rules out insufficient material. Failing this proof returns to normal adjudication. A possible winning explosion with BlastWin enabled goes through the full list to preserve the precise PV move. The shortcut is disabled for evaluator callbacks, BlastQ, exclusions and the hard ply limit.

## Local measurements

Win64, FPC 3.2.2, -O2, embedded Gen01 v00, one thread, Hash 16 MiB. Six interleaved runs used every permutation of the three builds. Each run searched the 16 general positions at depth 9 with ucinewgame before each position. Wall time was measured from go to bestmove. These are medians, not Elo estimates.

| Build | Nodes | Time in ms | kN/s |
| --- | ---: | ---: | ---: |
| 6b41c6d control | 816721 | 1170.45 | 697.8 |
| Separate FV | 816721 | 1143.82 | 714.0 |
| FV and legal pawn push proof | 816721 | 1080.86 | 755.6 |

Two additional experiments remain separate. The depth-zero score prototype ae0fa4c with ATOMIC_FV_TT used 771473 nodes. Median time fell from 1067.0 to 1056.4 ms in a separate paired run, but 11 of 16 scores and two best moves changed. All 24 mate scores survived. Earlier main-search probing at e0faf0a preserved the tested trees but saved only 0.4% of median time in its own comparison. Neither experiment is part of the candidate. The candidate uses TT moves for FV ordering and retains the original guarded replacement policy.

## Checks

Build both play engines with the same Gen01 network. The paired test checks all completed iterations and replays every PV for legality. It covers the 24 general and special positions, 24 signed mates and 64 deterministic legal histories searched with a 10000-node budget.

```sh
python tests/atomic_fv_probe.py path/to/control path/to/candidate
python tests/atomic_guarded_probe.py path/to/candidate
python tests/atomic_tt_history_probe.py path/to/candidate path/to/gen01_v00.nnue
```

All 112 searches matched. The Pascal qmoves test checked 13547 positions, including 11287 successful early proofs and 294 positions in check. The blast oracle checked 13415 positions. The 19 Python search tests and six OpenBench datagen tests passed. Two older mate tests also failed on the reference before adjustment. One now disables BlastWin explicitly to exercise distance pruning. The other verifies both tied pawn defences with reference search before testing TT reuse. A one-thread 128-record OpenBench sample matched the guarded producer byte for byte with seed 2911646557 and 3000/12000 nodes at depth cap 10. The perft benchmark remains 197326.
