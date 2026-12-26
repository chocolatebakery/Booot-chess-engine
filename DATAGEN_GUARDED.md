# Guarded OpenBench self-play

## Gen02 pilot recommendation, 26 December 2026

Use Gen01 v00 (D79EE229), 3000 soft nodes, 12000 hard nodes and a depth
cap of 10. Verify the opening at 6000 nodes with a 1000 cp limit. Start with
one million positions in 20 chunks across the intended workers. Use a fresh
campaign seed. Check upload throughput, duplicate rates and class balance
before committing to a production volume. Reserve entire chunks for validation.

The guarded producer now shares the UCI defaults for TreeRepetition and
ReverseFutility. Both the opening check and self-play use them. A second
occurrence strictly inside the search tree can score as a draw. The game
still requires three occurrences for a repetition result. The producer uses
full windows and stores the move and score of the same completed iteration.
PartialIteration, aspiration retries and UCI time management stay outside
the data loop. No sample is kept without a completed iteration.

### Measurements

One local Win64 run per row, 48 attempted games, one thread, JSON and
Bullet output, seed 2400580966 for paired starts. The old build is 5c8e996.
Rates extrapolate short runs and include the opening search and rejected games.
Unique positions count distinct first four FEN fields within each row.

| Producer | Soft / hard / cap | Finished | Records | Unique | Mean depth | Records/hour |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Old | 1500 / 6000 / 7 | 44 | 2234 | 2167 | 5.58 | 1,242,143 |
| Updated | 1500 / 6000 / 7 | 46 | 2300 | 2187 | 5.36 | 1,371,847 |
| Updated | 3000 / 12000 / 10 | 48 | 2099 | 2067 | 6.57 | 737,430 |
| Updated | 5000 / 20000 / 12 | 43 | 2100 | 1991 | 7.46 | 329,520 |

Replayed all 192 games against python-chess, including the 11 unfinished
games that supplied no samples. All 8733 records matched the Rust Bullet
converter byte for byte. At the recommended budget the local OpenBench
adapter delivered 1600 records in 8.69 s with one thread and 4096 in
7.56 s with four. The single-thread output matched the direct producer
prefix. These measurements exclude server transfers.

For a stability diagnostic, sample up to five retained positions per old
game (Python Random seed 92173) and replay their history. Run Gen01 at
40000 nodes with aspiration and partial iterations disabled. Select earlier
completed iterations from that same trace under each budget, stopping at
the first soft limit or last iteration within the hard and depth limits.
The three budgets agreed with the final move in 137, 154 and 172 of 220
positions respectively. This measures consistency with a deeper search
using the same network. Only a training experiment can establish the
effect on the next network's playing strength.

## Original pilot before TreeRepetition and ReverseFutility

### Why a separate producer

The previous producer at aae173f and the DATAGEN target at 05c1b34 produced identical Bullet bytes on the sample below. The play target at 05c1b34 used different compiler defines and search options. Updating the engine revision alone to that play release would leave self-play on the old profile.

Build this branch with `make OPENBENCH_DATAGEN=1 EXE=booot_datagen`. The network is supplied at runtime. Both targets use the guarded search and 16-bit NNUE accumulators by default. Loading rejects weights outside the accumulator bound. Use `NNUE_I16=0` for the wider accumulator. The producer at 6b41c6d reports the 197326-node perft as its OpenBench benchmark. Later revisions report a search signature, described in the [README](README.md#bench-signature).

Opening verification and play use the same search settings. They include PVS, quiescence, quiet history, Booot LMR and improving, immediate blast wins, NMP, LMP, futility pruning, IIR and full Atomic endgames. Each worker uses a private grouped 16 MiB TT with move ordering, reversible history, deeper probes and age advanced once per decision. Games and opening retries clear the table. The decision loop uses full windows and node budgets with the last completed depth. UCI time management and aspiration are outside this loop. Reverse futility and mate distance pruning remain off.

For filtered guarded Booot self-play, discard samples in check, capture and promotion decisions, and scores with absolute value at least 32636. Filtering changes what is written, never what is played. Keep WDL from completed games, including draws. Discard all samples of games still unfinished after 250 plies. This avoids inventing labels but can underrepresent long endings. JSON uses White's perspective. Bullet uses the side to move for both score and result. The OpenBench chunk adapter can take a prefix of a finished game's records to meet the exact count. Keep validation chunks separate before shuffling.

### Local verification

Win64, FPC 3.2.2, Gen01 D79EE229, one thread, 32 attempted games per row, seed 2911646557 with global-v2, 8 or 9 random plies, opening check at 6000 nodes with a 1000 score limit. The comparison uses the same seed across builds. Opening acceptance and later moves may differ. Use a fresh campaign seed for production.

| Producer | Soft / hard / depth cap | Finished | Written | Passing all filters | Mean completed depth after filters |
| --- | --- | ---: | ---: | ---: | ---: |
| aae173f | 1500 / 6000 / 7 | 30 | 1211 | 984 | 3.94 |
| 05c1b34 | 1500 / 6000 / 7 | 30 | 1211 | 984 | 3.94 |
| Guarded | 1500 / 6000 / 7 | 31 | 1402 | 1402 | 5.54 |
| Guarded | 3000 / 12000 / 10 | 31 | 1426 | 1426 | 6.65 |

Each old sample contained 143 checks and 115 mate scores with 31 in both groups. The two guarded runs yielded approximately 171 and 83 retained positions per second respectively in the direct child process. These are small single runs. Actual distributed throughput includes child process startup, final chunk truncation, network transfers and machine load.

Replayed the games with python-chess Atomic and compared all 5250 records with the Rust Bullet converter byte for byte. The first 128 records for the deeper run also matched the OpenBench command across two child batches. For regression checks set BOOOT_TEST_ENGINE and BOOOT_TEST_NET to absolute paths and run the following with python-chess installed.

```sh
python tests/test_openbench_datagen.py -v
python tests/test_guarded_datagen.py -v
```

Pilot with a fresh workload and a pinned revision and network. Check different worker platforms, chunk counts, score distribution, result balance, and duplicates before scaling up. Compare two training runs with equal retained sample counts and identical schedules at fixed search nodes before claiming strength gains.
