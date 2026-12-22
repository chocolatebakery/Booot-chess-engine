# Precisão do relógio UCI no Windows

22 de dezembro de 2026. A referência é a [TT-4](SEARCH_TT4_20261222.md), preservada em `checkpoint/pre-clock-20261222` no commit `ae0dbcf`. O novo binário Win64 está em `build/search_clock/release/booot_atomic.exe`, SHA-256 `c41b4406ab16dd9e3a710d68cddd790115165aac01f4428e98e1fa2fab524076`.

## Diagnóstico e decisão

O contador `GetTickCount64` avançou 12 vezes em saltos de 15 ms e 20 vezes em saltos de 16 ms numa amostra local. Um prazo de 50 ms exigia quatro saltos. O motor reportava 62 ou 63 ms, embora o tempo até à resposta variasse com o instante em que começava o primeiro salto.

A correção fica ativa no Windows. [uAtomicClock.pas](uAtomicClock.pas) lê `QueryPerformanceCounter` e guarda a frequência uma vez. O comando `go` fixa a origem antes de filtrar os lances permitidos e criar o worker. Todos os grupos comparam o mesmo prazo em unidades do contador. A conversão do orçamento arredonda para cima e os relatórios usam milissegundos inteiros decorridos. Quando não há prazo, a pesquisa continua a verificar `stop` sem consultar o relógio por nó.

O [Booot original](uUci.pas) calcula o orçamento e a reserva conforme o controlo de tempo. Esta etapa preserva a fórmula do Atomic e os contratos de `movetime`, `nodes`, `infinite` e `stop`. Reservas de comunicação e `movestogo` ficam para a experiência de gestão de tempo. O caminho Linux conserva `GetTickCount64` do FPC. Só estava disponível o compilador Win64.

## Medições

FPC 3.2.2 em Win64, v17, posição inicial, 16 MiB de hash, `PersistentTT=false`, diagnósticos ativos. Um processo por versão, um par de aquecimento seguido de 12 pares em ordem alternada por condição. O tempo externo usa `time.perf_counter()` desde o envio de `go` até à leitura de `bestmove`. Inclui a comunicação local e a paragem das tarefas. O interno vem de `info string search end`.

| Threads | Pedido | Interno TT-4 | Interno novo | Mediana externa TT-4 | Mediana externa nova |
|---:|---|---:|---:|---:|---:|
| 1 | 5 ms | 15–16 | 5 | 9,20 | 5,11 |
| 1 | 20 ms | 31–32 | 20 | 24,61 | 20,14 |
| 1 | 50 ms | 62–63 | 50 | 56,74 | 50,16 |
| 1 | 100 ms | 109–110 | 100 | 107,38 | 100,14 |
| 1 | 900 ms + 40 ms de incremento | 62–63 | 50 | 56,62 | 50,14 |
| 4 | 50 ms | 62–63 | 50 | 56,40 | 50,78 |
| 4 | 900 ms + 40 ms de incremento | 62–63 | 50 | 55,32 | 50,79 |

Na sequência de 33 posições das pretas usada na TT-4, repetida com e sem persistência, todas as 66 pesquisas reportaram 50 ms. O maior tempo externo foi 50,26 ms. Os resultados dependem da carga da máquina.

Com 120 000 nós e uma thread, a mediana das diferenças percentuais emparelhadas de tempo foi +0,33% sem prazo e −0,03% com um prazo de 10 segundos. As duas versões coincidiram nos nós, scores, lances e PV de todas as iterações concluídas. Estes ensaios medem precisão e custo. A força de jogo continua por medir.

**Limite de 1 ms.** Com uma thread e 16 MiB de TT nova por pesquisa, a resposta demorou 3,16 ms na mediana. Baixou para 1,10 ms com 1 MiB e 1,11 ms com 16 MiB já alocados e persistentes. A alocação da TT pode consumir todo o orçamento antes da primeira iteração. As políticas de memória e o datagen permanecem iguais.

## Validação

Passaram 25 programas Pascal e 38 testes Python. O perft inicial a profundidade 4 manteve 197 326 nós. A pesquisa coincidiu com a TT-4 em 24 posições a profundidade 5. Os testes novos cobrem monotonicidade, conversão até 2 147 483 647 ms, prioridades dos limites UCI, ambos os lados, tempos de iteração e paragem com uma e quatro threads.

Os registos finais estão em `build/search_clock/final`. Para repetir a medição na raiz do workspace, usar uma pasta de saída nova.

```powershell
$p = 'Booot-chess-engine/tests'
$env:BOOOT_TEST_ENGINE = (Resolve-Path build/search_clock/release/booot_atomic.exe).Path
$env:BOOOT_TEST_NET = (Resolve-Path build/atomic_grouped_tt/gen00_v17.nnue).Path
python "$p/test_atomic_clock.py" -v
python "$p/atomic_clock_probe.py" build/search_tt4/candidate/booot_atomic.exe $env:BOOOT_TEST_ENGINE build/search_clock/repeat_01
```
