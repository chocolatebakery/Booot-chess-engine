# Guarded OpenBench self-play pilot, 26 December 2026

## Why a separate producer

The previous producer at aae173f and the DATAGEN target at 05c1b34 produced identical Bullet bytes on the sample below. The play target at 05c1b34 used different compiler defines and search options. Updating the engine revision alone to that play release would leave self-play on the old profile.

Build this branch with `make OPENBENCH_DATAGEN=1 EXE=booot_datagen`. The network is supplied at runtime. Both targets use the guarded search and 16-bit NNUE accumulators by default. Loading rejects weights outside the accumulator bound. Use `NNUE_I16=0` for the wider accumulator. The producer at 6b41c6d reports the 197326-node perft as its OpenBench benchmark. Later revisions report a search signature, described in the [README](README.md#bench-signature).

Opening verification and play use the same search settings. They include PVS, quiescence, quiet history, Booot LMR and improving, immediate blast wins, NMP, LMP, futility pruning, IIR and full Atomic endgames. Each worker uses a private grouped 16 MiB TT with move ordering, reversible history, deeper probes and age advanced once per decision. Games and opening retries clear the table. The decision loop uses full windows and node budgets with the last completed depth. UCI time management and aspiration are outside this loop. Reverse futility and mate distance pruning remain off.

For filtered guarded Booot self-play, discard samples in check, capture and promotion decisions, and scores with absolute value at least 32636. Filtering changes what is written, never what is played. Keep WDL from completed games, including draws. Discard all samples of games still unfinished after 250 plies. This avoids inventing labels but can underrepresent long endings. JSON uses White's perspective. Bullet uses the side to move for both score and result. The OpenBench chunk adapter can take a prefix of a finished game's records to meet the exact count. Keep validation chunks separate before shuffling.

## Local verification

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
