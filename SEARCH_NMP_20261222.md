# Null Move Pruning no Booot-Atomic

## Atualização de 25 de dezembro de 2026

**Ativar NullMovePruning por defeito na pesquisa UCI Atomic.** A referência
anterior é 8016581, preservada em `checkpoint/pre-nullmove-gen01-20261225`.
Mantêm-se os modos off e audit. O datagen conserva a sua configuração.

No [OpenBench #13](https://booot-bench.duckdns.org/test/13/), apenas variou
NullMovePruning. Ambos os lados usaram a revisão 37f7cf21, Gen01 v00,
uma thread, hash de 16 MiB, BlastWin, ReversibleTT, BoootTTMove,
PersistentTT e GroupedTT ligados. O servidor aceitou H1 após 281 pares.
Foram 261 vitórias, 224 derrotas e 77 empates (53,29%). O pentanomial
[7, 24, 198, 29, 23] reproduz o LLR +2,9860 para 0 contra +20 nElo,
acima do limite +2,9444. Estimativa descritiva de +22,91 Elo com intervalo
de 95% de +7,16 a +38,74. Sem crashes ou derrotas por tempo reportados.

O arquivo tem 574 partidas, com 287 aberturas distintas e cores invertidas.
Todas foram reproduzidas em python-chess Atomic. Os clientes têm 214 e 360
partidas no arquivo e 204 e 358 na contagem oficial. Os PGN não identificam
exatamente os pares aceites. O LLR de todos os pares arquivados é +2,9855.
Na primeira jogada após o livro, a profundidade média dos 287 pares passou
de 7,93 para 9,16. Esta medição descreve apenas essa primeira decisão.

## Ensaio histórico com a v17

22 de dezembro de 2026. A [versão anterior](SEARCH_RFP_20261222.md) está preservada em `checkpoint/pre-nmp-20261222`, commit `077e39e`. O novo executável Win64 é `build/search_nmp/release/booot_atomic.exe`, SHA-256 `b197543efb1eefd0f4e238266e4ff1a3fa49458b7292cf64fab0cb4ca1f233da`.

**Decisão após o SPRT — manter `NullMovePruning=off`.** O Booot pesquisou mais fundo no primeiro lance fora do livro, mas o ensaio com a v17 terminou inconclusivo ao atingir 600 pares. Conservamos os modos `audit` e `on` para reavaliação com uma nova rede. O datagen mantém a configuração anterior.

## Herança do Booot

O [Booot original](uSearch.pas#L803) testa se o lado a jogar pode ceder a vez e ainda assim atingir beta. A [adaptação em Pascal](uAtomicSearchAdvanced.pas) conserva a condição estática e a redução variável. Usamos a avaliação da NNUE do lado a jogar, sem substituir esse valor por um limite da TT.

```text
eval >= beta
eval >= beta - 14 * profundidade + 90
R = 4 + profundidade div 3 + min(4, (eval - beta) div PawnValueEnd)
profundidade reduzida = max(0, profundidade - R)
```

`PawnValueEnd` vale 100. A janela do adversário é `[-beta, -alpha]`. A profundidade zero utiliza a mesma política de quiescência da pesquisa. Um score de mate favorável após o passe fica limitado a beta. A partir da profundidade restante 12, o corte exige também uma pesquisa na posição real com o histórico verdadeiro, à profundidade reduzida e com pelo menos um meio-lance real.

## Proteções em Atomic

- Só são elegíveis nós abaixo da raiz com pelo menos três meios-lances por pesquisar, janela de um ponto, fora de xeque e fora da zona de mate. Os resultados terminais e os scores utilizáveis da TT têm prioridade.
- Ficam excluídos reis adjacentes, explosões imediatas de qualquer lado, promoções, en passant legal e contador de meios-lances a partir de 90. Exigem-se duas peças além do rei e dos peões de cada lado e pelo menos dois lances legais. Estes filtros limitam o risco de zugzwang sem o eliminar.
- O passe usa `MakeNullMove` e `UnMakeNullMove` do Booot. Expira o alvo en passant, troca o lado e atualiza a chave. O contador de empate conserva o valor real. O acumulador é copiado porque nenhuma peça mudou de casa. A reposição ocorre também se houver uma interrupção.
- A pesquisa do passe começa com histórico vazio e exclui a posição fictícia da contagem de repetições. Um resultado terminal criado pelo próprio passe invalida a tentativa. Os lances reais seguintes podem repetir entre si.
- Cada pesquisa de raiz usa um estado auxiliar privado. O passe e a confirmação não atualizam a TT, a variante principal ou as tabelas de ordenação da partida. Não há LMR nem outros passes dentro destas pesquisas. Esta restrição é mais conservadora do que a suspensão temporária por cor do original. Todos os nós contam para o orçamento e respeitam o relógio e `stop`.
- A TT continua com 32 bytes por entrada. O tipo de limite ocupa dois bits e um bit identifica scores produzidos com a poda. Mudar o modo UCI invalida as tabelas persistentes.

## Auditoria dos cortes

A opção UCI `NullMovePruning` admite `off`, `audit` e `on`. Em `audit` o motor executa a tentativa e depois pesquisa os lances reais, mesmo que o passe tenha atingido beta. Em `on` pode terminar o nó nesse ponto. Com `SearchDiagnostics=true` as linhas `info string nmp` mostram as contagens. `nmp_sample` mostra o caminho real até ao menor score observado abaixo de beta. Para comparar a árvore com o modo desligado, usar profundidade fixa e descontar `probe_nodes` do total de auditoria.

| Conjunto de 24 posições | Tentativas | Cortes propostos e verificados | Abaixo de beta | Mates perdidos observados |
|---|---:|---:|---:|---:|
| Gerais, profundidade 6 | 6 574 | 4 121 | 36 | 0 |
| Gerais, profundidade 7 | 15 258 | 9 936 | 80 | 0 |
| Mates, profundidade 5 | 35 | 28 | 0 | 0 |

Cada divergência indica um limite que a pesquisa normal não confirmou. Uma janela de um ponto pode devolver apenas um limite. A taxa observada depende da rede e das posições. Ao ligar a poda, a árvore muda. À profundidade 6 houve 3 771 cortes efetivos e 13 190 nós de sondagem incluídos no total.

## Custo e decisões

Rede v17 `04B2F8D9`, uma thread, TT fria de 16 MiB. Cada ensaio teve aquecimento com diagnóstico e seis pares cronometrados sem diagnóstico, alternando a ordem. Os tempos são medianas dos totais de 24 posições. As variações percentuais usam a mediana das diferenças relativas de cada par.

| Condição | Desligada | Ligada | Variação |
|---|---:|---:|---:|
| Gerais, profundidade 6, nós | 1 436 750 | 946 329 | −34,13% |
| Gerais, profundidade 6, tempo | 2 114 ms | 1 448 ms | −31,31% |
| Mates, profundidade 5, nós | 577 843 | 575 129 | −0,47% |
| Mates, profundidade 5, tempo | 840 ms | 842 ms | +0,40% |
| 30 000 nós, profundidade média | 5,375 | 5,750 | +6,98% |
| 50 ms, profundidade média | 5,417 | 5,875 | +8,43% |

Nos 24 mates coincidiram os lances, scores e variantes principais finais. Nas posições gerais à profundidade 6 mudaram sete scores e um melhor lance. À profundidade 7 os nós passaram de 3 804 423 para 2 628 317, com três scores e um melhor lance diferentes. Para rever os lances, usei o executável anterior com a mesma rede, LMR desligado e cada lance pesquisado separadamente à profundidade 8.

| Posição | Lance habitual | Lance com poda | Revisão a profundidade 8 |
|---|---|---|---|
| `game_1_ply_16`, profundidade 6 | `a1d1` (+335) | `h1g1` (+335) | +287 contra +208, favorável ao primeiro |
| `opening_166`, profundidade 7 | `a4c5` (−21) | `g1f3` (−21) | −88 para ambos, com transposição |

O primeiro caso merece acompanhamento. A pesquisa adicional também é uma estimativa. Nenhum destes ensaios mede Elo.

## Validação e confronto

Passaram 26 programas Pascal e 52 testes Python em Win64. A versão com a opção desligada reproduziu as 24 pesquisas anteriores à profundidade 5. O perft inicial manteve 197 326 nós. A verificação instrumentada da TT passou. Os testes incluem reposição após interrupção dentro do passe e da confirmação, falsa repetição, único lance legal, afogamento fictício, profundidade reduzida positiva e combinação com outras opções em uma e quatro threads.

O ensaio de integração no Cute Chess usou as quatro aberturas reservadas. A candidata obteve duas vitórias, um empate e cinco derrotas. As oito partidas passaram a validação. Ficam fora da amostra competitiva.

O SPRT usa as primeiras 600 aberturas distintas de `lichess-604.pgn`, oito meios-lances de livro, cores invertidas, relógio `5+0.1`, uma thread e 16 MiB por motor. Ambos usam o mesmo executável e a v17. Apenas `NullMovePruning` varia. O modelo pentanomial testa 0 contra +10 Elo com erros de 5%, em lotes de 30 pares. Sem cruzar uma fronteira até aos 600 pares, o resultado fica inconclusivo.

## Resultado do SPRT com a v17

A campanha local `build/search_nmp/sprt_01` terminou em 20 lotes, com 600 pares completos. A tabela mostra o desempenho da versão com a poda ligada.

| Cor | Vitórias | Empates | Derrotas | Pontos | Percentagem |
|---|---:|---:|---:|---:|---:|
| Brancas | 310 | 80 | 210 | 350/600 | 58,33% |
| Pretas | 217 | 58 | 325 | 246/600 | 41,00% |
| Total | 527 | 138 | 535 | 596/1 200 | 49,67% |

O pentanomial para 0, ½, 1, 1½ e 2 pontos por par foi `[78, 61, 329, 55, 77]`. Dos 329 pares equilibrados, 318 tiveram uma vitória de cada versão e 11 tiveram dois empates. As brancas somaram 58,67% dos pontos no conjunto. Cada versão jogou a mesma abertura com ambas as cores.

O LLR variou entre −1,953 e +0,134 nos fechos de lote e terminou em **−1,182**, dentro dos limites de ±2,944. A decisão foi `inconclusive_max_pairs`. A estimativa pontual foi −2,3 Elo. O intervalo descritivo aproximado de 95% vai de −17,7 a +13,1 Elo, usando a variância amostral das pontuações por par e a transformação logística. Os resultados continuam compatíveis com perda, igualdade ou ganho de força.

### Profundidade nas partidas

Comparei a última linha UCI `info depth` antes de `bestmove` no primeiro lance das brancas após os oito meios-lances de livro. Os 600 pares começaram essa pesquisa com a mesma posição e o mesmo relógio. A profundidade média foi 7,10 com a poda e 6,32 sem ela. A versão com poda chegou mais fundo em 370 aberturas, igualou a profundidade em 226 e ficou abaixo em quatro. As duas escolheram o mesmo lance em 509 aberturas. A medição cobre apenas esta primeira decisão, antes de as partidas poderem divergir.

### Verificações

Confirmei os hashes dos oito ficheiros de entrada, a configuração UCI, as 600 aberturas distintas e as cores invertidas. Reproduzi os lances dos PGN e confrontei os resultados com os logs. Os 20 resultados cumulativos e o resultado final coincidiram com o recálculo. Não houve derrotas por tempo nem falhas de processo.

O Fairy confirmou que os dois casos `0000` dos lotes 16 e 20 eram terminais. Nos jogos 33 e 34 do lote 5, `d3h7` era legal e todas as 31 defesas permitiam uma explosão vencedora imediata. Mantiveram-se os quatro resultados.

## Reprodução

Para repetir o confronto numa pasta nova a partir da raiz do workspace, em CMD ou PowerShell, usar o comando seguinte. A campanha original fica preservada.

```text
python Booot-chess-engine/tests/blast_sprt.py --option NullMovePruning --output build/search_nmp/sprt_02 --concurrency 6
```

Para repetir apenas as medições de velocidade, usar outra pasta nova.

```text
python Booot-chess-engine/tests/atomic_mate_probe.py build/search_nmp/release/booot_atomic.exe build/search_nmp/repeat_01 --option NullMovePruning
```

Os resultados locais em `build/search_nmp` incluem `release-results.json` para a auditoria, `paired` para os pares cronometrados, `verification.json` para a revisão dos lances e `smoke` para as oito partidas de integração.
