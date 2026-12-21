# Booot-Atomic · Custo por nó com a v17

21 de dezembro de 2026 · Etapa 2 do plano de pesquisa

**Decisão** — Usar `0d7e53f` como candidata de jogo local. A árvore manteve-se igual nas comparações realizadas e o tempo diminuiu em todos os 14 pares do ensaio final. Na posição do [diagnóstico anterior](SEARCH_PV_20261221.md), o motor passou da profundidade 8 para a 9 com o relógio original. Ainda não há medição de Elo. A campanha OpenBench #5 continua na sua revisão original.

## Ensaios independentes

| Pasta em `build/search_cost` | Alteração acumulada |
|---|---|
| `base` | Referência `f218c12`, checkpoint `checkpoint/pre-cost-20261221`. O SHA-256 coincide com o executável da etapa 1. |
| `key` | Reutilizar a chave de repetição calculada antes de filtrar a raiz por `searchmoves`. A pesquisa de referência também reutiliza a lista legal. |
| `material` | Com ambos os reis presentes, a existência de qualquer peão ou dama basta para excluir o empate por material insuficiente. Nos outros casos continua a decidir a rotina original por cor. |
| `q1` | Commit `7735f06`. Fora de xeque, a quiescence valida as capturas, incluindo as de SEE negativo. Sem captura legal procura um lance silencioso legal para excluir afogamento. Com um peão na penúltima fila filtra a lista completa, preservando a ordem das promoções e subpromoções do Booot. |
| `staged` | Commit `0d7e53f`. Fora de xeque nos nós principais internos, validar até encontrar um lance legal e validar sempre as capturas e promoções. Adiar a segurança dos restantes silenciosos até serem escolhidos. |

A raiz e as evasões mantêm a lista legal completa. O roque continua a verificar trânsito e destino. Em `staged`, o lance silencioso escolhido já está executado quando se verifica o rei de quem jogou. Se for ilegal, desfaz-se de imediato. Os lances legais entram no filho sem novo make. Só estes contam para LMR e para o histórico de lances pesquisados. A ordem relativa mantém-se após excluir os ilegais. A geração principal ainda cria os candidatos silenciosos para a ordenação estável do Booot. A validação tardia poupa trabalho quando há um corte.

## Velocidade

Windows x64, Ryzen 5 3600XT, FPC 3.2.2 Win64, `-B -Mdelphi -Rintel -O2`. Uma thread, Hash 16 MiB, SearchMode atomic, v17 própria, opções de pesquisa por defeito, sem diagnóstico ou contadores. Um processo novo e TT fria por pesquisa. A TT aquece apenas entre iterações do mesmo comando. Tempo externo desde `go` até `bestmove`. Sete pares por posição após aquecimento, invertendo a ordem dos binários. A última coluna é a mediana das variações dentro de cada par.

| Posição | Nós | Base, mediana | q1, mediana | staged, mediana | staged vs. base |
|---|---:|---:|---:|---:|---:|
| Inicial, depth 8 | 253 001 | 1 068,4 ms | 480,0 ms | 290,4 ms | −72,06% |
| Partida após 65 meios-lances, depth 9 | 80 548 | 235,9 ms | 138,9 ms | 99,0 ms | −58,06% |

Na série inicial, `key` isolada variou −0,67% e −1,04%, uma diferença pequena face à dispersão. Com `material` a variação acumulada foi −6,63% e −4,36%. Na série final, `q1` variou −55,37% e −41,12%. A vantagem final de `staged` ficou entre 70,50% e 73,97% na inicial e entre 56,47% e 58,92% na partida. As percentagens referem-se à redução do tempo.

### Limites da etapa anterior

Ensaios individuais com `SearchDiagnostics=true`. No histórico da partida, `go wtime 2572 btime 2614 winc 100 binc 100` atribuiu 137 ms às pretas.

| Comando | Threads | Base | staged |
|---|---:|---|---|
| Inicial, depth 9 | 1 | 4 933 ms | 1 401 ms |
| Inicial, nodes 1000000 | 1 | depth 8 em 4 146 ms | depth 8 em 1 100 ms |
| Inicial, movetime 1000 | 1 | depth 7 | depth 8 |
| Inicial, movetime 1000 | 6 | depth 8 | depth 9 |
| Inicial, movetime 5000 | 1 | depth 8 | depth 9 |
| Partida com relógio | 1 | depth 8 | depth 9, iniciou a 10 |
| Partida com relógio | 6 | depth 8 | depth 9, iniciou a 10 |

Na inicial a depth 9, ambas as versões escolheram `g1f3` com +220 cp em 1 167 891 nós. Com um milhão de nós ambas ficaram a meio da 9. O primeiro desvio observado ao limitar o tempo foi a conclusão de uma iteração adicional. O desempenho a tempo fixo varia com a carga da máquina.

## Onde se poupou trabalho

A amostra usa as 16 FEN originais em `tests/atomic_search_cost.fen`, quatro posições com o histórico do Cute Chess até aos meios-lances 22, 35, 44 e 65, roque, en passant legal e autodestrutivo, e um final. Todas as 24 pesquisas usam depth 5 e v17. São 73 377 nós de profundidade positiva e 329 897 entradas de profundidade não positiva, incluindo terminais. Os totais incluem iterações e tentativas de aspiração.

| Contador | Base | key + material | q1 | staged |
|---|---:|---:|---:|---:|
| Nós | 403 274 | 403 274 | 403 274 | 403 274 |
| Candidatos gerados | 12 059 118 | 11 790 594 | 4 354 579 | 4 354 579 |
| Chamadas make | 12 648 739 | 12 375 620 | 3 480 584 | 1 472 032 |
| Chamadas unmake | 12 550 924 | 12 280 122 | 3 462 406 | 1 453 854 |
| Regenerações para a chave en passant | 9 058 | 0 | 0 | 0 |
| Posições com varrimento de material | 388 805 | 1 | 1 | 1 |
| Avaliações NNUE | 312 255 | 312 255 | 312 255 | 312 255 |
| Atualizações NNUE | 402 281 | 402 281 | 402 281 | 402 281 |
| Cortes por stand pat | 255 947 | 255 947 | 255 947 | 255 947 |
| Cortes por score da TT | 10 310 | 10 310 | 10 310 | 10 310 |
| Cortes no primeiro lance / cortes por lance nos nós internos | 55 916 / 66 852 | 55 916 / 66 852 | 55 916 / 66 852 | 55 916 / 66 852 |

Os contadores incluem trabalho auxiliar. O teste de trânsito do roque executa um lance numa cópia descartável do tabuleiro. Daí haver mais chamadas make do que unmake. A restauração do tabuleiro foi verificada por comparação byte a byte.

As cópias instrumentadas amostram uma em cada 67 chamadas por secção com `QueryPerformanceCounter`. Estimativa do peso no tempo de pesquisa da própria cópia, sem descontar o custo das sondas. A geração inclui os testes de roque. A validação mede o ciclo de filtragem antes da ordenação. O teste tardio do rei está incluído no restante trabalho de pesquisa.

| Secção | Base | staged |
|---|---:|---:|
| Geração | 7,3% | 12,9% |
| Validação antecipada | 66,7% | 24,0% |
| Material | 4,7% | 1,3% |
| Avaliação NNUE | 9,5% | 28,9% |
| Deltas NNUE | 3,2% | 9,4% |
| Restante pesquisa e instrumentação | 8,6% | 23,5% |

Os pesos relativos da NNUE aumentaram porque a pesquisa ficou mais curta. O número de avaliações permaneceu igual. A medição de velocidade usa exclusivamente os executáveis sem sondas.

## Verificação e reprodução

Passaram 21 programas Pascal e 68 testes Python. Dois testes históricos de Killers e QuietHistory ficaram sem as versões antigas específicas. O bench de perft deu 197 326 nós. O novo teste Pascal comparou a lista filtrada com `AtomicLegalMoves`, ordem, resultados, chave de repetição e restauração em 13 543 posições, 294 em xeque. As verificações UCI incluíram LMR ligado e desligado, ordenação Booot, TT, promoções, en passant com raiz restrita, PV, interrupções e várias threads. Passaram os testes locais de OpenBench, NNUE incremental e mapeamento Bullet/Pascal.

Não houve divergência de profundidade, score, nós ou PV em nenhuma iteração comum das comparações a profundidade fixa. O teste principal usa apenas a v17. Algumas regressões históricas continuam a usar a rede de diagnóstico. Nenhuma partida ou avaliação entrou na linhagem de treino.

Executáveis locais em `build/search_cost/<versão>/booot_atomic.exe`. No Cute Chess criar um perfil separado para `staged` e escolher o caminho absoluto de `build/atomic_grouped_tt/gen00_v17.nnue`. O perfil anterior continua disponível. SHA-256 dos ficheiros usados no ensaio final em `pairs3/sha.json`.

| Ficheiro | SHA-256 |
|---|---|
| base | `f5abf2e6be84b82d03b8c04c236914ca8c36c31167d9a269f3f4855e49272c74` |
| q1 | `58a3b7dcf13bb182e1631f45ac98d29335c89dddaa022736690d55f0c805084a` |
| staged | `4510f63aa92e2b231b331fc6140385224ffc4b5052a1cb0c8cd7fe792b8afbfd` |
| v17 | `04b2f8d9d9a902af6634fc5b9d354b21823b960c69d320d9c11ec2dfad22fdc7` |

PowerShell a partir do workspace, com Python 3.10+, python-chess e os binários preservados. Cada pasta de saída tem de ser nova.

```powershell
$p = 'Booot-chess-engine/tests/atomic_search_cost.py'
$b = 'build/search_cost'
$r = "$b/run-" + (Get-Date -Format yyyyMMdd-HHmmss)
$env:BOOOT_TEST_NET = (Resolve-Path build/atomic_grouped_tt/gen00_v17.nnue).Path
$env:BOOOT_TEST_ENGINE = (Resolve-Path "$b/staged/booot_atomic.exe").Path
$env:BOOOT_PV_BASELINE = (Resolve-Path "$b/base/booot_atomic.exe").Path
python $p "$r/check" --compare "$b/base" "$b/q1" "$b/staged"
python $p "$r/time" --compare "$b/base" "$b/q1" "$b/staged" --pairs 7
python Booot-chess-engine/tests/test_atomic_pv.py -v
```

Para recriar um binário, usar `python $p "$r/new" --src Booot-chess-engine` com o código da revisão escolhida. O script copia as fontes e compila na pasta nova. Acrescentar `--profile` apenas para contagens e amostragem numa thread. `--compare` grava transcrições completas e assinala a primeira posição divergente.

Os registos locais estão em `build/search_cost`. Ver `equivalent`, `profile1`, `profile2`, `pairs1` a `pairs3`, `limits` e `validation`. O próximo ensaio deve estudar as ameaças de explosão da etapa 3 em posições táticas antes de qualquer poda nova.
