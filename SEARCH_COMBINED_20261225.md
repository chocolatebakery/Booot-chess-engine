# Seis melhorias de pesquisa com a Gen01 v00

Em 25 de dezembro de 2026, o [OpenBench #14](https://booot-bench.duckdns.org/test/14/)
mediu **+58,85 Elo** (IC 95% de +47,12 a +70,71) para as seis alterações
dos testes #8 a #13 em conjunto. Mantemos os seis valores por defeito.

Ambos os lados usaram a revisão `37f7cf21cf2ff8f7e477f4eb90cfc99c8d2fab8d`,
a rede `D79EE229`, uma thread, 16 MiB de hash, LMR, BoootLMR e QuietHistory.
O candidato ativou BlastWin, ReversibleTT, BoootTTMove, PersistentTT,
GroupedTT e NullMovePruning. A referência desligou as seis opções.
Usámos o livro separado `ATOMICDB_1102_test.epd`, cores trocadas e relógio
nominal 25+0,50 ajustado por máquina. O teste de tamanho fixo visava 1 200 partidas.

| Máquina | Vitórias | Empates | Derrotas | Pontos |
|---|---:|---:|---:|---:|
| #2 | 217 | 62 | 145 | 58,49% |
| #3 | 395 | 120 | 265 | 58,33% |
| Total | 612 | 182 | 410 | 58,39% |

O servidor registou 602 pares, distribuição pentanomial [12, 26, 388, 100, 76],
zero crashes e zero derrotas por tempo. O ganho mede o efeito conjunto nesta rede e cadência.

## Auditoria independente

O arquivo PGN (SHA-256 `8b521ebf13370b0a88487c2c61df1ae4c453bda8d1df68028081c65cf4861709`)
contém 597 pares completos de aberturas distintas. Com 798 partidas no relógio
de cerca de 8 segundos e 396 no de 3,8 segundos, os totais por máquina diferem
dos oficiais (780 e 424). Os envios de PGN e de resultados são separados.
Não conseguimos reconstruir exatamente a amostra oficial. O arquivo por si
só dá +59,05 Elo com a distribuição [12, 26, 384, 99, 76].

No primeiro lance fora do livro, a profundidade média passou de 7,61 para
9,18. O candidato pesquisou mais fundo em 512 pares, igualou a referência
em 81 e ficou abaixo em 4. Esta comparação usa a mesma posição, cor e relógio em cada par.

O python-chess confirmou 1 193 resultados. Na partida 4 de `14.22.172.pgn.bz2`,
o empate registado em `3k4/1B6/8/8/8/8/4b3/4K3 w - - 0 28`
não corresponde a uma posição terminal segundo essa biblioteca. Conservámos
a pontuação reportada e assinalámos a divergência na auditoria.
