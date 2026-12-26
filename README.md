# Booot chess engine

Multiplatform UCI chess engine written in Pascal by Alex Morozov.

This fork also contains Booot-Atomic, an Atomic chess engine with its own
entry point in `booot_atomic.dpr`.

*To my younger self, who never stopped dreaming about this project. Better late than never.*

## Build

*Booot* can be compiled either with Delphi or with Free Pascal.

To compile with Delphi, open the project file *booot7.dproj*.

To compile with Free Pascal, you can use the [Lazarus IDE](https://www.lazarus-ide.org). Open in Lazarus the project file *booot7.lpi*.

You can also compile from a terminal using the following command:

```
fpc -Mdelphi -Rintel booot7.dpr
```

### Booot-Atomic on OpenBench

Use Free Pascal 3.2.2, GNU Make and Python 3 for public play builds.
Supply a local Bullet Chess768 × 128 SCReLU file. The build embeds its
weights and reports the SHA-256 digest during the UCI handshake.

```sh
make EXE=booot_play EVALFILE=/path/to/network.nnue
make OPENBENCH_DATAGEN=1 EXE=booot_datagen
```

The first command enables the [OpenBench #24 play profile](SEARCH_GUARDED_20261226.md)
with 16-bit NNUE accumulators. Use `NNUE_I16=0` for networks outside the
16-bit bounds. The second command builds the existing generic producer
with runtime network loading and its own search settings.

Slider attacks use magic bitboards. On Intel or Zen 3 and later, `PEXT=1`
may be faster; the search tree and `bench` signature are the same.

`make test EVALFILE=...` builds the Pascal tests with the release defines and
runs them. `make debug EXE=booot_debug EVALFILE=...` builds a play engine with
range checks, assertions and line numbers.

### Bench signature

`booot_play bench` searches 20 fixed positions at depth 8 with the default
UCI options and prints the node total. It changes with the search, the
compiler defines and the internal network. The two roles therefore have
different signatures, listed in [tests/bench.json](tests/bench.json). Update
that file together with any intended change of the search tree.

The command also checks perft 4 from the initial position (197326 nodes) and
reports its speed as NPS. OpenBench scales the clock with this value, so it
keeps the meaning it had in older revisions, whose bench is 197326.
The timer now covers at least 500 ms of repeated perft runs to avoid
single-tick measurements. This rate measures move generation and board
updates. Use the UCI search output to measure search speed.

## Homepage

https://github.com/booot76/Booot-chess-engine
