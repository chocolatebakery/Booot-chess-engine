# Gestão de tempo do Booot em Atomic

23 de dezembro de 2026. A [versão anterior](SEARCH_DELTA_20261222.md) está preservada em `checkpoint/pre-booot-time-20261222`, commit `035fa01`. Executável Win64 em `build/search_time/release/booot_atomic.exe`, SHA-256 `2169a5acd278be9f6509e38cbe6ea63456a712f244e2adc2f378072b73d34a39`.

**Decisão — ativar `BoootTime=true` por defeito.** O SPRT a 5+0.1 aceitou H1 após 180 pares. O executável do confronto em `build/search_time/release` conserva o valor anterior. O checkpoint `checkpoint/pre-booot-time-default-20261223` preserva o código de `83dc118`.

A versão com a opção ativa por defeito está em `build/search_time/approved/booot_atomic.exe`, SHA-256 `60eadeebc3b756664ee3c68efff6a21844c079e9b0a22b4e8e3e5f093f20171f`. Apenas mudou o valor inicial e anunciado via UCI. Para recuperar a gestão anterior, usar `setoption name BoootTime value false`. Uma GUI com opções guardadas pode sobrepor-se ao novo valor.

## Confronto de força

Em `build/search_time/sprt_01`, o mesmo executável jogou com a v17, uma thread e 16 MiB de hash por motor, seis partidas simultâneas. Só variou `BoootTime`. O livro forneceu 180 linhas distintas de oito meios-lances, cada uma jogada com as duas cores. As 24 partidas de verificação ficaram de fora.

| BoootTime ligado | Vitórias | Empates | Derrotas | Pontos |
|---|---:|---:|---:|---:|
| Brancas | 112 | 18 | 50 | 67,22% |
| Pretas | 85 | 22 | 73 | 53,33% |
| Total | 197 | 40 | 123 | 60,28% |

O pentanomial foi `[8, 9, 101, 25, 37]`, de zero a dois pontos por par. A gestão dinâmica ganhou 62 pares, empatou 101 e perdeu 17. O SPRT logístico comparou H0 de 0 Elo com H1 de +10 Elo, com erros de 5% e verificação a cada 30 pares. O LLR passou de 2,843 no quinto lote para **3,320** no sexto, acima de 2,944. A estimativa descritiva de +72,45 Elo resulta do score observado numa amostra com paragem antecipada. A magnitude pode mudar com o ritmo, a rede e o número de threads.

Conferi os oito hashes do manifesto, as opções UCI, a rede carregada, as aberturas, os lances dos PGNs e os resultados dos seis lotes. Não houve derrotas por tempo, desconexões ou falhas do motor. No lote 5, o Cute Chess assinalou `d3h7` nas partidas 33 e 34. Fairy e python-chess concordaram na legalidade e nas respostas possíveis após cada uma das 31 defesas. Todas permitem a explosão imediata do rei branco. O par valeu um ponto a cada motor. Sem ele, o LLR ainda seria 3,303. Os avisos de variante sobre `f2h4` e `f8e8` também corresponderam a lances legais em ambos os validadores.

### Distribuição do tempo no SPRT

| Meio-lance da partida | Profundidade média ligada / desligada | Saldo mediano antes de jogar, ms, ligada / desligada |
|---|---:|---:|
| 9.º, primeira decisão das brancas | 7,49 / 6,46 | 5 100 / 5 100 |
| 9.º a 28.º | 6,97 / 6,05 | 3 261 / 4 644 |
| 29.º a 48.º | 6,10 / 6,05 | 1 154 / 3 745 |
| A partir do 49.º | 6,99 / 7,19 | 788 / 2 408 |

Usei o saldo do lado a jogar no comando `go` e a última profundidade publicada antes de `bestmove`. Das 25 833 decisões, uma não publicou profundidade e só entrou no cálculo do saldo. A primeira linha é um subconjunto da segunda. As primeiras decisões partem de posições iguais. Nas fases seguintes as partidas já podem divergir, pelo que a comparação descreve o uso do relógio sem isolar a causa das vitórias.

## Orçamentos da partida

O [cálculo original](uUci.pas#L296) foi transportado para [uAtomicClock.pas](uAtomicClock.pas). A opção UCI `BoootTime` só atua quando há relógio para o lado a jogar. As divisões são inteiras, em milissegundos. T é o tempo restante, I o incremento e N o número de lances até ao controlo.

| Condição | Orçamento normal | Máximo antes dos limites |
|---|---|---|
| N positivo | T/N, ou T/2 se N = 1. Acresce metade do orçamento na primeira metade do controlo | T/4 se T > 1 000 e N > 1, senão o normal |
| Sem N, com incremento | T/15 + I/2 | T/4 se T > 1 000, senão o normal |
| Sem N nem incremento | T/30 | Dobro do normal se T > 2 000, senão o normal |

O maior N observado desde `ucinewgame` define a duração de referência do controlo. O Atomic guarda esse máximo por cor. Como no Booot, `movestogo` tem prioridade sobre o incremento. O máximo nunca fica abaixo do orçamento normal.

Para comunicação e escalonamento, limitei ambos os prazos ao tempo disponível depois de reservar o menor de 20 ms e 10% de T. O mínimo operacional é 1 ms, mesmo com relógio a zero. Esse limite não garante que o processo responda em 1 ms, sobretudo durante a alocação da TT. O incremento futuro não permite ultrapassar o saldo atual.

## Decisões durante a pesquisa

- [Iterate](uSearch.pas#L343) e [RootSearch](uSearch.pas#L553) concedem tempo adicional para resolver uma falha da janela de aspiração ou confirmar um novo candidato na raiz. O Atomic aplica os mesmos sinais na pesquisa de uma thread. Os prazos contam sempre desde o início do comando `go`.
- Depois de uma iteração completa, a mudança de melhor lance autoriza o máximo. O primeiro lance conta como mudança. Um lance estável devolve o relógio ao orçamento normal. Se os dois prazos forem distintos e já tiver passado mais de 70% do normal, a pesquisa termina antes de iniciar outra profundidade.
- A pesquisa paralela do Atomic divide a raiz sem janela de aspiração. A partir da profundidade 6, o coordenador compara a nova avaliação do melhor lance anterior com a última avaliação completa. Uma oscilação de pelo menos 10 pontos, a meia largura inicial da janela do Booot, permite usar o máximo antes de iniciar os grupos. Só o coordenador altera o prazo e fá-lo fora da execução das tarefas paralelas.
- `movetime` usa o prazo fixo pedido. `infinite` ignora o relógio. Os limites de nós e profundidade continuam ativos quando combinados com relógio. `stop` pode interromper qualquer tentativa. A gestão dinâmica não implementa ponder.

Com `SearchDiagnostics=true`, as linhas `clock normal`, `clock extend` e `clock iteration` indicam os dois orçamentos, a margem para comunicação, o motivo das extensões e a decisão após cada profundidade. Um valor `next 0` indica paragem pelo relógio.

## Medições com a v17

Uma thread, 16 MiB de hash, TT fria e opções de pesquisa de referência. Os 24 casos são as aberturas 1, 26, 51 e assim sucessivamente até 576 de `build/search_blast/lichess-604.pgn`. Depois dos oito meios-lances de livro, repeti `go wtime 5100 btime 5100 winc 100 binc 100` em seis pares alternados após aquecimento, sem diagnóstico.

| Primeiro lance fora do livro | Referência | BoootTime |
|---|---:|---:|
| Orçamento normal | 220 ms | 390 ms |
| Máximo | 220 ms | 1 275 ms |
| Tempo médio por lance | 220,12 ms | 615,32 ms |
| Profundidade média concluída | 6,83 | 7,79 |

São medianas das médias de cada execução. A latência inclui a comunicação UCI. Em 89 das 144 pesquisas medidas com a opção ativa, o tempo observado superou 390 ms. O maior tempo observado foi de 1 275,16 ms. A maior profundidade reflete uma distribuição diferente do tempo de partida.

### Partidas de verificação

Cute Chess, duas partidas em simultâneo, quatro aberturas reservadas com cores trocadas em cada controlo. Validei as opções UCI, a rede, as aberturas, a legalidade no python-chess e os resultados contra os logs. Nenhum caso precisou de revisão adicional pelo Fairy.

| Controlo | Vitórias de BoootTime | Empates | Derrotas | Perdas por tempo, ambos os lados |
|---|---:|---:|---:|---:|
| 5+0.1 | 5 | 0 | 3 | 0 |
| 1+0.02 | 5 | 0 | 3 | 0 |
| 1+0 | 3 | 0 | 5 | 0 |

Em 5+0.1, a partir do 49.º meio-lance, houve 67 decisões por configuração. A mediana do saldo no início da decisão foi de 833 ms com a opção ligada e 2 768 ms com ela desligada. As profundidades médias foram 6,52 e 6,93, respetivamente. As partidas já seguiam linhas diferentes. Esta observação justifica medir o efeito ao longo da partida num teste maior.

## Regressões e reprodução

Depois de ativar a opção por defeito passaram 27 programas Pascal e 62 testes Python do repositório do motor, incluindo a verificação do orçamento inicial sem enviar `setoption` e a recuperação do prazo fixo. O bench manteve 197 326 nós. Passaram ainda quatro testes do modelo pentanomial e o cálculo independente de alta precisão reproduziu o LLR de cada lote.

### Verificações anteriores ao SPRT

Passaram 27 programas Pascal e 68 testes Python em Win64. O perft inicial manteve 197 326 nós. Com a opção desligada, as 24 posições gerais reproduziram a versão anterior à profundidade 5. Com relógio amplo e profundidade 6, os modos ligado e desligado coincidiram nos nós, scores, lances e variantes de todas as iterações. Nesse ensaio observei 42 extensões por nova candidatura na raiz, 10 por falha abaixo da janela e 3 por falha acima.

O diretório local `build/search_time` contém `clock`, `decisions.json`, `game_clocks.json`, `equivalence_d5` e os logs e PGNs de `smoke`, `increment` e `sudden`. O script de SPRT anterior foi preservado em `blast_sprt_before_time.py` e no checkpoint Git.

Para repetir a verificação de oito partidas a 5+0.1 a partir da raiz do workspace, escolher uma pasta de saída nova.

```powershell
python Booot-chess-engine/tests/blast_sprt.py --option BoootTime --smoke --concurrency 2 --output build/search_time/smoke_02
```

O confronto concluído tinha um limite de 600 pares. O script verifica o hash do executável de `release` e define explicitamente a opção de cada lado. Para uma repetição independente, usar uma pasta nova.

```powershell
python Booot-chess-engine/tests/blast_sprt.py --option BoootTime --concurrency 6 --output build/search_time/sprt_02
```
