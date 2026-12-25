# Escolha do lance guardado na TT

## Atualização após o OpenBench #10 com a Gen01 v00

**Ativar `BoootTTMove=true` por defeito na pesquisa UCI Atomic.** A referência
anterior está em `checkpoint/pre-boootttmove-gen01-20261224`, commit `ceced56`.
O [teste #10](https://booot-bench.duckdns.org/test/10/) manteve BlastWin e
ReversibleTT ligados nos dois lados, Gen01 v00, uma thread, 16 MiB de hash,
aberturas emparelhadas de ATOMICDB_1102_val.epd e relógio nominal 25+0.50
ajustado pelos workers. Só variou BoootTTMove.

O servidor aceitou H1 após 974 pares. Foram 852 vitórias, 795 derrotas e
301 empates. O pentanomial [30, 94, 694, 101, 55] dá LLR +3,0685 para
0 contra +20 nElo, acima do limite +2,9444. Estimativa descritiva de
+10,17 Elo, intervalo de 95% de +2,11 a +18,24. Sem crashes ou perdas por tempo.

O arquivo contém 2 040 partidas, 92 acima do total oficial, com 1 019
pares completos e duas partidas sem par. Os PGN não identificam os pares
aceites. O LLR dos pares arquivados é +3,2492, apenas para diagnóstico.
O Fairy confirmou zero lances após a explosão no evento 23. No evento 24
o Cute Chess rejeitou d5b5, que é legal. As duas defesas das pretas perdem
por explosão imediata, d5b5 b8b5 ou b4c4 a5d5. O par fez 1–1. Retirar
um par dessa categoria daria LLR +3,0686, mantendo a decisão.

## Ensaio histórico com a v17

23 de dezembro de 2026. A [experiência de IIR](SEARCH_IIR_20261223.md) está preservada em `checkpoint/pre-booot-ttmove-20261223`, commit `e99b04e`. O executável Win64 desta experiência está em `build/search_ttmove/release/booot_atomic.exe`, SHA-256 `03a5b9abea0d7ea2a5d1ae8bb79448eb1989a5df364b6bf924aa815a01f6e4b3`.

**Decisão após o SPRT — manter `BoootTTMove=false`.** O teste atingiu o limite de 600 pares sem aceitar nenhuma hipótese. A opção fica disponível para reavaliação com uma nova rede própria.

## Comportamento

O [Search original](uSearch.pas#L1028) só propõe um lance à tabela de transposição quando melhora alfa. [HashSave](uHash.pas#L135) conserva o lance anterior da mesma chave se não receber uma nova sugestão. No [Atomic](uAtomicSearchAdvanced.pas), a opção controla o lance usado para ordenar a próxima pesquisa da mesma posição, incluindo a quiescência.

| Situação num nó interno completo | Desligado | Ligado |
|---|---|---|
| Um lance melhora alfa, incluindo corte beta | Guarda esse lance | Guarda esse lance |
| Nenhum melhora alfa e há uma sugestão para a mesma chave | Guarda o melhor lance pesquisado | Conserva a sugestão anterior |
| Nenhum melhora alfa e não há sugestão para a chave | Guarda o melhor lance pesquisado, se existir | Deixa a posição sem sugestão |

A raiz conserva a escolha anterior. A gravação dos scores e dos limites mantém as mesmas regras. Um limite superior válido continua a permitir um corte mesmo sem lance. A substituição de uma chave nunca transfere o lance de outra posição. A política pertence à tabela de cada trabalhador. Mudar a opção via UCI invalida as tabelas persistentes. A capacidade mantém-se em 32 bytes por entrada. O datagen conserva o valor por defeito.

## Verificação com a v17

Uma thread e 16 MiB de hash. Comparei os nós, scores, lances e variantes de todas as iterações com os registos das compilações anteriores em `build/search_iir/release` e `build/search_iir/alpha_move`. Cada modo reproduziu a sua referência. As colunas de diferenças comparam os dois modos entre si na última iteração.

| Série | Nós desligado | Nós ligado | Melhores lances diferentes | Avaliações diferentes |
|---|---:|---:|---:|---:|
| 24 posições gerais, profundidade 6 | 1 436 750 | 1 330 385 | 2 | 5 |
| 24 posições gerais, profundidade 7 | 3 804 423 | 3 739 664 | 2 | 3 |
| 24 posições gerais, profundidade 8 | 13 241 671 | 12 317 940 | 4 | 9 |
| 24 mates, profundidade 5 | 577 843 | 577 613 | 0 | 0 |

Passaram 27 programas Pascal e 68 testes Python em Win64. O bench manteve 197 326 nós. A suite cobre limites superiores sem lance, colisões, sugestões anteriores, cortes beta e a troca de política com TT persistente em uma e quatro threads.

O ensaio em `build/search_ttmove/smoke` usou as quatro aberturas reservadas com cores trocadas. A opção ligada obteve duas vitórias, um empate e cinco derrotas. As oito partidas validaram a configuração, a legalidade e a concordância entre os logs e os PGNs. Ficam fora do SPRT.

## SPRT de força

O [script](tests/blast_sprt.py) usa o mesmo binário e a mesma v17 em ambos os lados. `MoveOn` joga com `BoootTTMove=true` e `MoveOff` com `false`. Mantêm-se `BoootTime=true`, `BoootIIR=off`, aspiração, LMR do Booot e histórico de lances silenciosos. O controlo é 5+0.1, com uma thread e 16 MiB de hash por motor. O SPRT pentanomial compara 0 com +10 Elo, com erros de 5% e decisão a cada lote de 30 pares. Há um máximo de 600 pares. Sem cruzar uma fronteira, o resultado é inconclusivo.

### Resultado de 23 de dezembro de 2026

Em `build/search_ttmove/sprt_01`, o LLR final foi **+0,495** com fronteiras de ±2,944. Nos 20 lotes, o LLR acumulado variou entre −0,478 e +0,918. O teste terminou por limite de pares (`inconclusive_max_pairs`).

| BoootTTMove ligado | Vitórias | Empates | Derrotas | Pontos |
|---|---:|---:|---:|---:|
| Brancas | 339 | 55 | 206 | 61,08% |
| Pretas | 214 | 67 | 319 | 41,25% |
| Total | 553 | 122 | 525 | 51,17% |

O pentanomial foi `[73, 53, 336, 49, 89]`, de zero a dois pontos por par. A opção ligada venceu 138 pares, empatou 336 e perdeu 126. Dos 336 pares empatados, 326 tiveram uma vitória de cada motor e dez tiveram dois empates. As cores trocadas por abertura permitem comparar as duas configurações apesar da vantagem das brancas.

Os 614 pontos em 1 200 partidas correspondem a uma estimativa de +8,11 Elo. O intervalo descritivo aproximado de 95% vai de −7,43 a +23,68 Elo. Usei a média das frações de pontos por par, mais ou menos 1,96 erros-padrão amostrais, e converti os limites para Elo logístico. A decisão segue o SPRT pré-definido.

### Primeira decisão fora do livro

Nas 600 posições iguais após oito meios-lances, as brancas começaram com 5 100 ms em ambos os lados do confronto. A profundidade média da última iteração publicada foi 7,56 com a opção ligada e 7,45 desligada. O tempo médio entre `go` e `bestmove` no log foi 548,6 e 548,7 ms, respetivamente. A opção ligada chegou mais fundo em 95 aberturas, à mesma profundidade em 473 e menos fundo em 32. O lance escolhido diferiu em 74 aberturas. A pequena diferença de profundidade nesta decisão não estabelece um ganho de força ao longo da partida.

### Verificações

Confirmei os oito hashes do manifesto e as opções UCI. Reproduzi os lances dos PGNs e reconciliei as 1 200 partidas com os logs e as 600 aberturas de cores trocadas. O cálculo independente de alta precisão reproduziu o LLR de cada lote. Não houve derrotas por tempo, falhas de processo ou ocorrências de `0000`.

No lote 5, partida 33, o Cute Chess assinalou `d3h7`. Fairy e python-chess concordaram que o lance era legal e que as 31 defesas permitiam a explosão imediata do rei branco. A partida 34 também terminou com vitória das pretas. O par valeu um ponto a cada motor. Retirá-lo daria LLR +0,496, sem alterar a conclusão. Os avisos de variante sobre `f2h4` e `f8e8` referiam-se igualmente a lances legais.

### Reprodução

Para repetir no CMD a partir da raiz do workspace, usar uma pasta nova. O primeiro confronto está concluído.

```cmd
python Booot-chess-engine\tests\blast_sprt.py --option BoootTTMove --concurrency 6 --output build\search_ttmove\sprt_02
```

O resumo validado do primeiro confronto está em `build/search_ttmove/sprt_01/result.json`. O script anterior está preservado em `build/search_ttmove/blast_sprt_before_ttmove.py` e no checkpoint Git.
