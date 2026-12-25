# Six search improvements with Gen01 v00

On December 25, 2026, the [OpenBench #14](https://booot-bench.duckdns.org/test/14/) measured **+58,85 Elo** (95% CI from +47.12 to +70.71) for the six tests changes #8 to #13 together. We kept the six values by default.

Both sides used the `37f7cf21cf2ff8f7e477f4eb90cfc99c8d2fab8d` review, the neural network `D79EE229`, one thread, 16 MiB of hash, LMR, BoootLMR and QuietHistory. The candidate activated BlastWin, ReversibleTT, BoootTTMove, PersistentTT, GroupedTT and NullMovePruning. The reference turned off all six options. We used the separate book `ATOMICDB_1102_test.epd`, changed colors and nominal clock 25+0.50 adjusted by machine. The fixed-size test aimed at 1,200 games.

| Host | Wins | Draws | Losses | Points |
|---|---:|---:|---:|---:|
| #2 | 217 | 62 | 145 | 58,49% |
| #3 | 395 | 120 | 265 | 58,33% |
| Total | 612 | 182 | 410 | 58,39% |

The server registered 602 pairs, pentanomial distribution [12, 26, 388, 100, 76], zero crashes and zero time losses. Gain measures the joint effect on this neural network and cadence.

## Independent audit

The PGN file (SHA-256 `8b521ebf13370b0a88487c2c61df1ae4c453bda8d1df68028081c65cf4861709`) contains 597 complete pairs of distinct openings. With 798 games on the clock of about 8 seconds and 396 at 3.8 seconds, totals per machine differ from officers (780 and 424). Posts of PGN and results are separated. We couldn't exactly reconstruct the official sample. The file itself gives +59.05 Elo with the distribution [12, 26, 384, 99, 76].

In the first move out of the book, the average depth went from 7.61 to 9.18. The candidate searched deeper into 512 pairs, equalled the reference in 81 and was below in 4. This comparison uses the same position, color and clock on each pair.

Python-chess confirmed 1 193 results. In the match 4 of `14.22.172.pgn.bz2`, the draw on `3k4/1B6/8/8/8/8/4b3/4K3 w - - 0 28` does not correspond to a terminal position according to that library. We kept the score reported and pointed out the divergence in the audit.
