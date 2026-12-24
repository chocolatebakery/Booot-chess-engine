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

The second command builds a generic producer that loads a network at runtime.
See the [Gen01 experiment](SEARCH_BLAST_GEN01_20261224.md) for validation.

## Homepage

https://github.com/booot76/Booot-chess-engine
