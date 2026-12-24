# Reutilização dos trabalhadores na pesquisa Atomic

24 de dezembro de 2026. **`BoootWorkerPool` fica desligado por defeito.** A reutilização reduziu o tempo a profundidade fixa. Com relógio, a profundidade média das duas versões de seis threads foi igual. A medição de tempo não permite concluir que houve ganho de força.

## Implementação

O [Booot original](uThread.pas#L101) mantém trabalhadores à espera de tarefas no seu ciclo de pesquisa. Em [uAtomicUci.pas](uAtomicUci.pas), a opção experimental reutiliza os trabalhadores entre profundidades de um mesmo comando `go`. Cada grupo recebe um trabalhador quando a primeira iteração chega à fase paralela. Dois eventos de reposição automática por trabalhador sinalizam a próxima tarefa e a conclusão da tarefa atual. Os trabalhadores ficam bloqueados entre tarefas sem ocupar o CPU a consultar uma variável.

O coordenador continua a pesquisar o primeiro lance em série e a repartir os restantes em grupos fixos. A TT, os históricos de ordenação e a correção mantêm a associação ao grupo. Antes de cada tarefa, o coordenador repõe o tabuleiro, os lances permitidos, o limite inferior e os contadores de diagnóstico. Só recolhe resultados depois da conclusão de todos os grupos. A última PV completa permanece disponível em caso de interrupção.

O fim de `go` acorda e termina os trabalhadores antes de libertar as tabelas e os históricos. Limitar a duração a uma pesquisa permite mudar a rede, as restrições de raiz, o hash e o número de threads entre pesquisas. A opção não afeta a pesquisa de uma thread nem o datagen. Não há escrita concorrente na mesma TT. O checkpoint `checkpoint/pre-worker-pool-20261224` aponta para `01c592d`.

## Resultados com a Gen01 v00

Ryzen 5 3600XT, Windows x64, Free Pascal 3.2.2, seis threads, 16 MiB de hash total, `PersistentTT=false`, `BoootProbCut=off`. Usámos as 23 posições da [auditoria de paralelismo](SEARCH_PARALLEL_20261224.md), com aquecimento e ordem alternada. Cada tempo é a mediana das somas de tempo entre `go` e `bestmove` das 23 posições por ronda, sem diagnósticos.

| Profundidade | Rondas | Executável anterior | Novo, desligado | Novo, ligado | Variação ligado vs. desligado |
|---|---:|---:|---:|---:|---:|
| 7 | 4 | 2 743 ms | 2 697 ms | 2 565 ms | −4,86% |
| 8 | 2 | 7 454 ms | 7 418 ms | 7 233 ms | −2,49% |

As três configurações reproduziram todos os lances, scores, contagens de nós e PV em cada iteração. Cada ronda a D7 teve 3 399 704 nós e cada ronda a D8 teve 10 201 386. As diferenças de tempo são locais, com poucas repetições a D8.

### Custo da coordenação

Em duas rondas separadas com `SearchDiagnostics=true`, a D8, o motor criou 2 144 trabalhadores sem reutilização e 268 com reutilização, somando as 46 pesquisas. A tabela mostra médias por posição, acumuladas sobre todas as profundidades.

| Intervalo em ms | Desligado | Ligado |
|---|---:|---:|
| Pesquisa do primeiro lance | 182,81 | 182,50 |
| Preparação e lançamento dos grupos | 4,33 | 0,78 |
| Espera do coordenador após o último lançamento | 154,30 | 153,40 |
| Libertação das tarefas | 0,12 | 0,29 |
| Distância entre o primeiro e o último grupo a acabar | 108,66 | 109,39 |

A linha UCI `info string parallel` identifica o modo, o número de grupos, os trabalhadores criados, as fases paralelas e a frequência do relógio em `hz`. Os tempos estão em ticks. `serial`, `dispatch`, `wait` e `release` medem as quatro primeiras linhas. `spread` soma a diferença entre a primeira e a última conclusão em cada fase. A espera do coordenador inclui pesquisa útil. Alguns grupos já pesquisam durante o lançamento. `work` soma a duração das pesquisas de todos os grupos e `idle` soma o intervalo entre o fim de cada grupo e o último a acabar. Estas últimas métricas sobrepõem-se ao tempo de parede.

### Relógio

Repetimos cada posição duas vezes com 5 100 ms por lado, incremento de 100 ms, `ucinewgame` antes de cada posição e diagnósticos ligados. Para cada modo, somámos os nós das iterações interrompidas e dividimos pelo total de nós das 46 pesquisas. A amostra difere das aberturas do SPRT anterior.

| Configuração | Profundidade média | Pesquisas com nós numa iteração incompleta | Fração de nós incompletos |
|---|---:|---:|---:|
| Uma thread | 8,30 | 8/46 | 6,83% |
| Seis, sem reutilização | 8,46 | 15/46 | 10,18% |
| Seis, com reutilização | 8,46 | 16/46 | 11,48% |

O lançamento ficou mais barato. A dispersão entre os tempos de conclusão manteve-se elevada. A próxima experiência deve medir o custo por lance da raiz na iteração anterior e comparar uma divisão por custo com a atual divisão em rotação. Mudar um lance de grupo pode mudar a TT privada e a ordenação, pelo que será necessário voltar a validar força, mates e limites de pesquisa.

## Validação

Passaram os cinco testes de multithreading da raiz e 33 testes do repositório do motor, incluindo os cinco novos testes de reutilização. Cobrem cancelamento, troca de opções, reinício de pesquisa, limite global de nós, TT persistente, contadores, mates e lances especiais. O bench manteve 197 326 nós. O perfil instrumentado da auditoria anterior reproduziu a D4 as 23 posições nos modos de uma thread com e sem aspiração e de seis threads. Validámos o executável Win64. A execução Linux fica por verificar.

## Reprodução no CMD

O executável de teste está em `build/search_pool/candidate/booot_atomic.exe`, SHA-256 `100dde06693293c41e092ce2680b0425ea37c27993e16aaba91831e851a141da`. O executável anterior, a rede e os seus hashes estão no [registo do ProbCut](SEARCH_PROBCUT_20261224.md). Os ficheiros locais de cada ronda e os resumos estão em `build/search_pool/d7` e `build/search_pool/d8`.

Na raiz do projeto, usar pastas de saída novas para repetir a [medição](tests/atomic_pool_probe.py) e os [testes](tests/test_worker_pool.py).

~~~cmd
set "BOOOT_TEST_NET=%CD%\nets\gen01_v00.nnue"
set "BOOOT_TEST_ENGINE=%CD%\build\search_pool\candidate\booot_atomic.exe"
set "BASE=%CD%\build\search_probcut\candidate\booot_atomic.exe"
python Booot-chess-engine\tests\test_worker_pool.py -v
python Booot-chess-engine\tests\atomic_pool_probe.py "%BOOOT_TEST_ENGINE%" "%BASE%" build\search_pool\repeat7
python Booot-chess-engine\tests\atomic_pool_probe.py "%BOOOT_TEST_ENGINE%" "%BASE%" build\search_pool\repeat8 --depth 8 --rounds 2 --clock-rounds 0
~~~
