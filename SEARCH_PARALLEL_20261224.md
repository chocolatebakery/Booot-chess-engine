# Paralelismo do Booot-Atomic

24 de dezembro de 2026. **Seis threads atingiram D7 e D8 mais depressa nesta máquina.** A D8, a pesquisa terminou antes da versão de uma thread em 20 das 23 posições. A 5+0.1, o SPRT entre 0 e +30 Elo ficou inconclusivo após 120 pares. Esta auditoria conserva o motor de `e2ae369`, com checkpoint `checkpoint/pre-parallel-audit-20261224` em `5a6e003`.

## Arquitetura

No Booot original, [CopyThread e Idle_loop](uThread.pas#L81) mantêm trabalhadores vivos com cópias da raiz, tabuleiro e árvore. Cada auxiliar executa [Iterate](uSearch.pas#L292), com aspiração e a TT global. [Think](uSearch.pas#L427) considera profundidade e score ao escolher a resposta.

Em Atomic, [ExecuteParallel](uAtomicUci.pas#L660) pesquisa o melhor lance anterior em série e usa o score como limite inferior. Distribui os restantes lances por grupos fixos em rotação. Cria tarefas a cada profundidade e espera que todas acabem. O primeiro lance usa a tabela do grupo zero antes do arranque dos grupos. Cada grupo tem TT e históricos privados. Os grupos recebem o limite inicial, sem propagar melhorias entre eles durante a iteração. Cada [pesquisa de grupo](uAtomicSearchAdvanced.pas#L1900) abre a janela para o primeiro lance e usa PVS nos restantes.

A aspiração da raiz só atua com uma thread. Por isso medimos também uma thread com janela aberta. Este controlo mantém a raiz sequencial e ajuda a interpretar diferenças no número de nós e nos cortes da TT.

## Tempo até à profundidade

Ryzen 5 3600XT, Windows x64, Gen01 v00, `Hash=16` MiB total, `PersistentTT=false`, `BoootProbCut=off`. Usámos o [executável e a rede identificados pelo SHA-256](SEARCH_PROBCUT_20261224.md). Os tempos medem de `go` a `bestmove` com processo já iniciado, incluindo alocação e coordenação. São medianas de quatro séries a D7 e duas a D8, com aquecimento e inversão de ordem entre séries consecutivas. Cada série cobre as mesmas 23 posições, sem relógio nem limite de nós. Os NPS são a mediana do quociente entre nós e tempo total de cada série.

| Threads | D7 (s) | D7 nós | D7 kN/s | D8 (s) | D8 nós | D8 kN/s | Aceleração D8 |
|---|---:|---:|---:|---:|---:|---:|---:|
| 1 | 3,556 | 2 603 028 | 732 | 11,285 | 8 246 738 | 732 | 1,00× |
| 2 | 3,187 | 2 899 417 | 910 | 8,660 | 8 164 924 | 945 | 1,30× |
| 4 | 3,125 | 3 401 048 | 1 088 | 8,043 | 9 837 894 | 1 224 | 1,40× |
| 6 | 2,739 | 3 399 704 | 1 241 | 7,325 | 10 201 386 | 1 393 | 1,54× |
| 8 | 3,212 | 4 127 019 | 1 285 | 9,098 | 12 044 439 | 1 324 | 1,24× |
| 1 sem aspiração | 3,200 | 2 334 556 | 729 | 9,098 | 6 751 345 | 742 | 1,24× |

A D8, seis threads processaram 1,90 vezes mais nós por segundo e visitaram mais 23,70% de nós. O tempo caiu 35,1%. Contra uma thread sem aspiração, a aceleração foi 1,24×. A diferença de nós inclui alterações na ordem dos lances, reavaliações e reduções. A D8 com seis threads, mudaram dois melhores lances e cinco scores em relação à configuração normal de uma thread. Não se pode inferir Elo destas medições.

## Distribuição e tabela de transposição

Uma compilação separada contabilizou os nós do primeiro lance e dos grupos e registou consultas de score à TT de profundidade positiva. Antes de aceitar os contadores, o teste exigiu os mesmos nós, profundidades, scores, PV e melhor lance do executável de jogo em cada iteração. Os tempos desta compilação ficam fora das medições.

| D8 | Nós em série | Maior grupo | Chave encontrada | Corte pela TT | Sobreposição por posição | Com histórico |
|---|---:|---:|---:|---:|---:|---:|
| 1 | — | — | 58,35% | 16,23% | — | — |
| 2 | 32,52% | 59,72% | 40,47% | 8,91% | 5,05% | 1,08% |
| 4 | 25,82% | 42,24% | 37,60% | 8,87% | 6,26% | 0,85% |
| 6 | 28,31% | 28,35% | 36,72% | 8,49% | 6,44% | 0,92% |
| 8 | 27,79% | 32,37% | 36,22% | 8,23% | 6,47% | 1,09% |
| 1 sem aspiração | — | — | 46,75% | 9,35% | — | — |

- **Nós em série** é a fração de nós do primeiro lance da raiz, somada sobre todas as iterações. **Maior grupo** soma os máximos de cada iteração e divide pelos nós da fase paralela. Estes valores medem trabalho em nós. O tempo de espera individual não foi medido.
- **Chave encontrada** inclui entradas só com lance. **Corte pela TT** exige que [ProbeScore](uAtomicSearchAdvanced.pas#L484) tenha devolvido um score. O denominador de ambos é o número de consultas de score. A D8 com seis threads houve 2 163 052 consultas e 183 730 cortes.
- Em cada `go`, contamos cada combinação de chave e profundidade restante uma vez por tabela. A sobreposição é a fração dessas combinações locais que excede a união global. A última coluna repete o cálculo incluindo a chave do histórico e o contador de 50 lances. Com seis threads foram 17 279 repetições em 1 887 016 combinações. A D7 foram 2,63% com histórico e 8,10% sem ele. A medição exclui quiescência e visitas repetidas dentro da mesma tabela. O reaproveitamento real ainda depende de janela, limite e ordem temporal.
- O orçamento é fixo. [AcquireTable](uAtomicUci.pas#L234) reparte-o pelos grupos efetivos e arredonda cada tabela para baixo a uma potência de dois de entradas. Com seis threads, o total efetivo foi de 12 MiB em 20 posições, 10 MiB em duas e 16 MiB numa. Com oito threads foram 16 MiB em 21 posições e 10 MiB em duas. As pesquisas com uma, duas e quatro threads usaram 16 MiB nas 23 posições.

## Resultado em partida

Em `build/search_parallel/sprt_01`, a Gen01 v00 jogou com seis contra uma thread, uma partida de cada vez, a 5+0.1. O orçamento total foi de 16 MiB de hash por motor. A única opção UCI diferente foi `Threads`. A escolha da pesquisa de raiz também altera o uso de aspiração, da reserva de tempo e da paragem por mate.

| Seis threads | Vitórias | Empates | Derrotas | Pontos | Pontuação |
|---|---:|---:|---:|---:|---:|
| Brancas | 77 | 13 | 30 | 83,5/120 | 69,58% |
| Pretas | 34 | 12 | 74 | 40/120 | 33,33% |
| Total | 111 | 25 | 104 | 123,5/240 | 51,46% |

As brancas marcaram 68,13% dos pontos. O pentanomial `[12, 10, 71, 13, 14]` dá 27 pares ganhos por seis threads, 71 empatados e 22 perdidos. Houve 70 pares com uma vitória de cada lado e um com dois empates. A pontuação equivale a +10,14 Elo observados. O LLR acumulado foi −1,392, −1,267, −0,935 e **−0,541**. Nenhum lote cruzou ±2,944. Mantemos a configuração atual e encerramos este teste sem aceitar H0 ou H1.

### Primeira decisão fora do livro

Comparámos as brancas nas duas partidas de cada abertura, após oito meios-lances, sempre com 5 100 ms em cada relógio. A profundidade publicada antes de `bestmove` teve média de 7,50 com seis threads e 7,76 com uma. Em dez pares, pelo menos um motor anunciou mate na última iteração concluída. A pesquisa paralela para ao encontrar mate, o que reduz a média. Mantivemos todas as partidas no SPRT.

Nos 110 pares restantes, seis threads chegaram mais fundo em 19 aberturas, à mesma profundidade em 69 e menos fundo em 22. As médias foram **7,86 com seis threads e 7,88 com uma**. A primeira jogada fora do livro mudou em 21 casos. O tempo médio entre `go` e `bestmove` foi de 553,2 e 562,5 ms, respetivamente. Nos 70 pares em que ambos concluíram D8, as medianas do tempo até à publicação dessa profundidade foram de 285,0 e 407,5 ms. Este subconjunto seleciona posições em que os dois motores conseguiram terminar D8.

Nos mesmos 110 pares, em 62 pesquisas com seis threads houve nós adicionais após a última iteração completa. A diferença entre o total final de `info nodes` e a contagem cumulativa da última linha `info depth` foi de **17 234 526 nós em 76 951 540 (22,40%)**. A pesquisa só publica a nova PV quando todos os grupos terminam. A mediana do intervalo entre a última publicação de profundidade e `bestmove` foi de 133 ms com seis threads e 1 ms com uma. A pesquisa de uma thread não emite a mesma contagem final com os diagnósticos desligados. Estes intervalos incluem coordenação e comunicação e não isolam o custo de esperar pelos grupos.

### Validação

Os oito hashes do manifesto coincidiram. Os registos e PGNs confirmaram as opções UCI, a rede, as 120 aberturas com cores trocadas, os lances legais e os resultados. Não houve derrotas por tempo nem falhas de processo. O recálculo decimal do LLR coincidiu nos quatro lotes com erro inferior a 10⁻¹³.

Fairy e python-chess confirmaram os dois finais `0000` nas partidas 25 e 26 do lote 4. A primeira terminou em mate e a segunda por explosão do rei preto. Ambas deram a vitória às brancas. O par valeu um ponto a cada motor. Excluí-lo daria LLR −0,523, ainda inconclusivo.

## Segurança e próximos passos

Em `game_44`, o modo paralelo termina a D5 com mate em quatro por `e1a5`. O modo de uma thread continua até D7 com o mesmo resultado. Medimos esta posição separadamente para evitar comparar profundidades diferentes. Nos 24 casos de mate a D5 e em `game_44` a D7, as cinco configurações mantiveram sinal e distância de mate. Em dois casos houve escolhas diferentes de mate em um, confirmadas com python-chess. Passaram os cinco testes de multithreading e os quatro testes das ferramentas.

1. Medir os nós de iterações interrompidas nos dois modos com diagnósticos ligados. Separar o tempo do primeiro lance, a criação de tarefas, a execução de cada grupo e a espera do coordenador.
2. Ensaiar primeiro trabalhadores persistentes e uma divisão de lances que tenha em conta o custo anterior. Medir separadamente a criação de tarefas e o desequilíbrio. Preservar os limites de nós, cancelamento e a última PV completa.
3. O modelo original de iterações independentes com TT partilhada é viável como experiência em Pascal. A sobreposição com histórico é pequena nesta divisão da raiz e pode mudar com Lazy SMP. Antes de partilhar scores, testar sugestões de lance com publicação sincronizada e validação legal. Uma entrada de 32 bytes escrita campo a campo permite leituras inconsistentes entre threads. Manter as verificações de histórico, relógio, rede e opções. A auditoria não altera a TT de produção.

## Reprodução no CMD

Usar pastas novas. O perfil requer Free Pascal 3.2.2 em `C:\lazarus\fpc\3.2.2\bin\x86_64-win64`. A [medição](tests/atomic_parallel_probe.py) usa o executável de jogo. O [perfil](tests/atomic_parallel_profile.py) altera apenas cópias numa pasta de compilação isolada.

~~~cmd
set "BOOOT_TEST_NET=%CD%\nets\gen01_v00.nnue"
set "ENGINE=build\search_probcut\candidate\booot_atomic.exe"
python Booot-chess-engine\tests\atomic_parallel_probe.py "%ENGINE%" build\search_parallel\repeat7 --wide
python Booot-chess-engine\tests\atomic_parallel_probe.py "%ENGINE%" build\search_parallel\repeat8 --wide --depth 8 --rounds 2
python Booot-chess-engine\tests\atomic_parallel_profile.py build\search_parallel\repeat8 build\search_parallel\repeat_profile8
~~~

As medições locais estão em `build/search_parallel/d7_23` e `d8_23`, os perfis validados em `profile7_c` e `profile8`. O primeiro protótipo do contador de chaves tinha um conflito de nomes em Pascal. O perfil preliminar `profile7_b` foi descartado. A versão corrigida verifica que cada corte também registou uma chave encontrada.

O [SPRT](tests/blast_sprt.py) usa uma partida de cada vez, 5+0.1, 16 MiB por motor, cores trocadas, lotes de 30 pares e até 120 pares. Escolhemos 0 contra +30 Elo para procurar um ganho substancial com seis threads. Os erros nominais são de 5%. O ensaio técnico de oito partidas com as quatro aberturas reservadas confirmou as opções, a rede e os PGNs. O ensaio decorreu durante outras verificações e fica fora do teste de força.

~~~cmd
python Booot-chess-engine\tests\blast_sprt.py --option Threads --concurrency 1 --output build\search_parallel\sprt_02
~~~
