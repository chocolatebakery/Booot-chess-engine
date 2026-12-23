# Extensões singulares do Booot em Atomic

23 de dezembro de 2026. A [referência anterior](SEARCH_TTMOVE_20261223.md) está em `checkpoint/pre-booot-singular-20261223`, commit `c43582d`. O executável Win64 está em `build/search_singular/candidate/booot_atomic.exe`, SHA-256 `c0affe435f11c1f433a12c7b7c581f9896a14ef96ad590e927d958ec7c11c59a`.

**Decisão experimental — manter `BoootSingular=off`.** A extensão mudou sete melhores lances em 24 posições à profundidade 8. O aumento de trabalho é significativo e a força com relógio ainda está por medir. A referência mantém `BoootTime=true`, `BoootIIR=off` e `BoootTTMove=false`.

## Regra original e limites em Atomic

O [Search original](uSearch.pas#L900) verifica se a tabela de transposição (TT) sugere um lance com avaliação exata ou limite inferior, fora dos valores de mate. A partir da profundidade D = 6, exige uma entrada com profundidade mínima D − 3. No [teste de singularidade](uSearch.pas#L950), retira esse lance e pesquisa as alternativas na mesma posição e à mesma distância da raiz. A profundidade da prova é `(D - 1) div 2` e a janela é `[B - 1, B]`, com `B = score da TT - D`. Se nenhuma alternativa atingir B, o lance é candidato a extensão.

A [implementação Atomic](uAtomicSearchAdvanced.pas) conserva esse teste e começa com **um meio-lance extra, no máximo uma vez por linha**. Um lance confirmado inicia o filho com profundidade D em vez de D − 1. Os irmãos conservam o orçamento de extensão. A raiz e a quiescência não iniciam provas. Ficaram para experiências separadas as extensões duplas, os cortes e reduções em caso de falha e a alteração de LMR para lances singulares silenciosos.

- A entrada tem de ser da pesquisa atual e corresponder à posição, histórico, regra dos 50 lances, rede, opções de pesquisa e disponibilidade de extensão. A prova exige PVS, quiescência, TT e NNUE. Uma sugestão de ordenação que substituiu o lance sem atualizar a avaliação não pode justificar uma extensão.
- A prova exige um lance legal da TT em primeiro lugar. Exclui posições com explosão vencedora imediata, proximidade do limite de mate, contador de 50 lances a partir de 90 meios-lances ou falta de espaço na pilha. Uma defesa em xeque continua elegível.
- O motor testa o resultado da posição com todos os lances legais antes da exclusão. Só exclui o lance indicado no primeiro nó da prova. Sem alternativas, devolve o limite inferior da janela à prova e pesquisa o único lance na posição real. Assim, a exclusão não inventa um empate ou um mate.
- A pesquisa auxiliar recebe o histórico de repetição e o acumulador NNUE reais. Usa um estado privado sem TT, variante principal, atualizações de histórico, null move, reduções ou extensões recursivas. O custo conta para os limites de nós e tempo. Uma interrupção cancela a prova e propaga a paragem.

## Modos UCI e diagnóstico

| BoootSingular | Efeito |
|---|---|
| `off` | Referência sem provas de exclusão |
| `audit` | Executa as provas e contabiliza os nós, mantendo a profundidade dos filhos |
| `on` | Aplica a extensão aos lances confirmados |

Com `SearchDiagnostics=true`, a linha `info string singular` indica o número de provas iniciadas (`attempts`), os nós auxiliares (`probe_nodes`), os testes positivos (`confirmed`), os casos sem alternativa legal (`forced`) e as extensões aplicadas (`extended`). Os contadores incluem as iterações, novas tentativas de aspiração e grupos paralelos. As árvores de `audit` e `on` podem divergir depois da primeira extensão.

## Resultados com a v17

Uma thread e 16 MiB de hash, TT fria por posição. A série geral à profundidade 7 foi medida em seis pares alternados depois do aquecimento. Os tempos são medianas das execuções sem diagnóstico. A profundidade 8 e os mates à profundidade 7 foram comparados separadamente com diagnóstico.

| Série | Desligado | Ligado |
|---|---:|---:|
| Gerais, profundidade 7 | 3 804 423 nós | 4 562 531 nós |
| Tempo total, profundidade 7 | 5 090 ms | 6 119 ms |
| Gerais, profundidade 8 | 13 241 671 nós | 16 460 826 nós |
| 24 mates, profundidade 7 | 16 018 372 nós | 16 018 682 nós |
| 30 000 nós por posição | profundidade média 5,375 | 5,292 |
| 50 ms por posição | profundidade média 5,500 | 5,417 |

| Profundidade | Provas em on | Nós auxiliares | Extensões | Sem alternativa | Melhores lances diferentes |
|---|---:|---:|---:|---:|---:|
| 7 | 697 | 67 878 | 174 | 1 | 4/24 |
| 8 | 3 125 | 722 220 | 664 | 8 | 7/24 |

À profundidade 7, o total de nós aumentou 19,93% e a variação mediana do tempo por par foi +20,24%. À profundidade 8, o aumento foi de 24,31% em nós. As provas de exclusão consumiram 722 220 dos 3 219 155 nós adicionais nessa série. O restante reflete as mudanças da árvore principal. Em `game_1_ply_16`, a profundidade 8 passou de 820 760 para 1 710 583 nós e o lance mudou de `g2g3` para `a1d1`.

## Correção e reprodução

O primeiro protótipo ocupava 33 bytes por entrada da TT e alterava a capacidade efetiva. Está separado em `build/search_singular/pilot_33byte`. A candidata usa sete bits para o contador de 50 lances, uma vez que o motor reconhece o empate a partir de 100 antes de consultar a TT. A entrada voltou a 32 bytes. Com a opção desligada, os nós, scores, lances e variantes publicados para as 24 posições gerais às profundidades 7 e 8 coincidiram com os da referência. Em `audit`, a variante e o score coincidiram e os nós extra corresponderam às provas.

Os 24 mates à profundidade 7 mantiveram lance e distância. Houve seis provas nessa série e nenhuma extensão. Os [testes Pascal](tests/test_deeper_tt.pas) cobrem separadamente a defesa única `d7d6` depois de `e1f1`, uma alternativa suficiente, a explosão imediata, a validade da TT e a interrupção durante a exclusão. A defesa única recebeu uma extensão e reproduziu o score da referência com um meio-lance adicional. Os [testes UCI](tests/test_singular.py) cobrem auditoria, restrições de raiz, quatro threads, mudança de modo, limites e paragem. O bench manteve 197 326 nós.

O ensaio em `build/search_singular/smoke` utilizou as quatro aberturas reservadas com cores trocadas. A opção ligada teve três vitórias, um empate e quatro derrotas. As oito partidas validaram o protocolo e ficam fora do teste de força.

Para repetir as medições com um diretório de saída novo, executar na raiz do workspace.

```cmd
python Booot-chess-engine\tests\atomic_mate_probe.py build\search_singular\candidate\booot_atomic.exe build\search_singular\d7_repeat --option BoootSingular --general-depth 7
```

O [SPRT](tests/blast_sprt.py) compara `on` com `off` no mesmo executável, com v17, 5+0.1, uma thread, 16 MiB por motor e seis partidas simultâneas. O teste pentanomial compara 0 com +10 Elo, erros de 5%, lotes de 30 pares, máximo de 600 pares. Sem cruzar uma fronteira, o resultado é inconclusivo. O script da experiência anterior está guardado em `build/search_singular/blast_sprt_before_singular.py` e no checkpoint Git.

```cmd
python Booot-chess-engine\tests\blast_sprt.py --option BoootSingular --concurrency 6 --output build\search_singular\sprt_01
```
