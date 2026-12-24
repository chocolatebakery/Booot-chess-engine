# Iterações independentes no Booot-Atomic

24 de dezembro de 2026. **Manter `BoootSMP=false` e a divisão da raiz por defeito.** A versão experimental precisou de mais do dobro do tempo a D8. A medição de custo justifica adiar o SPRT. A diferença de Elo continua desconhecida.

## O que recuperámos do Booot

No [Booot original](uSearch.pas#L420), `Think` prepara os auxiliares com `CopyThread`, executa `Iterate(1)`, interrompe os outros trabalhadores e compara as profundidades concluídas. Um empate favorece o score mais alto. Aplicámos esse critério em [ExecuteSMP](uAtomicUci.pas). Em igualdade de profundidade e score fica o primeiro trabalhador, a começar pelo principal.

Com `SearchMode=atomic`, `Threads>1` e `BoootSMP=true`, cada trabalhador percorre a raiz inteira pelo mesmo `Iterate` da pesquisa com uma thread. Conserva a sua PV, janelas de aspiração, histórico, acumuladores e TT. Só uma iteração completa, à profundidade pedida e dentro da janela, pode substituir a PV estável. O principal controla o relógio e a reserva. Um limite de nós vale para o conjunto. Depois de juntar os auxiliares, o principal publica a PV vencedora e um único `bestmove`. Se ninguém terminar D1, escolhe um lance legal da lista permitida.

A deteção de terminais e a filtragem de `searchmoves` precedem o lançamento. Limitamos os trabalhadores ao número de lances permitidos. A D1, se faltar uma sugestão privada, cada auxiliar dá prioridade ao lance do seu índice na lista filtrada. Esta variação inicial procura evitar que os trabalhadores repitam exatamente a mesma árvore. `BoootWorkerPool` e `BoootRootBalance` só se aplicam à divisão da raiz.

## Limite da partilha

O original tem uma TT global. Aqui, `Hash` continua a ser o orçamento total das TTs privadas. Uma [tabela auxiliar](uAtomicSMP.pas) por comando `go` acrescenta 1 024 entradas de metadados fora desse orçamento. Uma secção crítica protege a leitura e a escrita da entrada inteira. A chave completa tem de coincidir e o autor tem de ser outro trabalhador. A partir de três plies restantes, um nó concluído pode publicar o lance que elevou alfa. Uma entrada mais profunda fica protegida.

Em [Search](uAtomicSearchAdvanced.pas), a sugestão só participa na ordenação da lista gerada quando falta um lance privado. Mantêm-se a validação de lances silenciosos, o SEE Atomic e as condições privadas de pruning e extensão singular. As pesquisas auxiliares de verificação ficam isoladas. Não há transferência de scores, limites ou histórico de repetição. A ordem de chegada das sugestões pode alterar a árvore com LMR.

Com `SearchDiagnostics=true`, `smpworker` mostra os nós totais e os nós de iterações concluídas de cada trabalhador. A linha `smp` identifica o vencedor (zero é o principal), a profundidade, as consultas que devolveram uma sugestão externa e as escritas aceites. Uma consulta bem-sucedida não prova que o lance mudou a ordem ou poupou trabalho. A PV final indica a soma dos nós de iterações concluídas. `search end` inclui também os nós interrompidos.

## Medições locais

Windows x64, Ryzen 5 3600XT, FPC 3.2.2, Gen01 v00, 16 MiB de hash total, `PersistentTT=false`, `BoootProbCut=off`. Usámos as mesmas 23 posições gerais do ensaio anterior, excluindo `game_44` por paragem antecipada de mate. Após aquecimento, fizemos duas rondas em ordem inversa e uma terceira com diagnósticos. Os tempos são a mediana das somas por ronda de `go` a `bestmove`. A profundidade média a 150 ms inclui as 46 pesquisas sem diagnósticos. A coluna de nós usa a passagem separada com diagnósticos e inclui trabalho interrompido.

| Pesquisa | D7 | D8 | Nós a D8 | Profundidade média a 150 ms |
|---|---:|---:|---:|---:|
| Uma thread | 3,413 s | 10,668 s | 8 246 738 | 6,80 |
| Divisão atual, seis threads | 2,524 s | 6,994 s | 10 201 386 | 7,35 |
| BoootSMP, seis threads | 4,517 s | 14,517 s | 50 612 523 | 6,76 |

A D8 registámos 54 192 sugestões externas e 318 489 escritas. Os auxiliares venceram sete desempates por score. A 150 ms, na passagem de diagnóstico, um auxiliar chegou uma profundidade além do principal em cinco posições. Em conjunto, os trabalhadores pesquisaram 4,96 vezes os nós da divisão atual a D8. Este ensaio não separa o custo da sincronização do trabalho repetido.

Na passagem de diagnóstico houve diferenças de lance face à divisão atual em duas posições a D7 e uma a D8. Repetimos as três sem LMR. Os três modos coincidiram em `opening_166` (D7, `g1f3`, −85 cp), `game_7_ply_16` (D7, `h2h4`, −160 cp) e `opening_73` (D8, `d2d4`, +133 cp). Resultados em `build/search_smp/no_lmr.json`.

Passaram 46 testes Python e o [teste Pascal das sugestões](tests/test_smp_hints.pas). A cobertura inclui 24 posições táticas a D5, oito posições sem LMR a D6, repetição, explosão, subpromoções, TT persistente, cancelamento e 64 trabalhadores numa raiz com 88 lances legais. O bench manteve 197 326 nós. A validação desta versão foi feita em Windows.

## Reprodução

O checkpoint `checkpoint/pre-booot-smp-20261224` aponta para `a213b1c`. O executável anterior continua em `build/search_balance/release/booot_atomic.exe`. O candidato tem SHA-256 `673df8abba7eb71ba4934d014a1df36a645a6cc2290f70569505d83687a8ac13`. A rede tem SHA-256 `d79ee2299cfe36e4414994c40df470a97da780eaab4e5aa31eb505e2e07af31c`. Os manifestos e os registos estão em `build/search_smp/{depth7,depth8,clock150}`.

Na raiz do projeto, em CMD, escolher diretórios de saída novos.

~~~cmd
set "BOOOT_TEST_NET=%CD%\nets\gen01_v00.nnue"
set "BOOOT_TEST_ENGINE=%CD%\build\search_smp\release\booot_atomic.exe"
python Booot-chess-engine\tests\test_booot_smp.py -v
python Booot-chess-engine\tests\atomic_smp_probe.py "%BOOOT_TEST_ENGINE%" build\search_smp\repeat7
python Booot-chess-engine\tests\atomic_smp_probe.py "%BOOOT_TEST_ENGINE%" build\search_smp\repeat8 --depth 8
python Booot-chess-engine\tests\atomic_smp_probe.py "%BOOOT_TEST_ENGINE%" build\search_smp\repeat150 --movetime 150
~~~

Antes de partilhar scores, medir quantas consultas externas satisfariam as condições locais de profundidade, limites, histórico, regra dos 50 lances e distância de mate. Uma primeira medição pode contar oportunidades sem aplicar cortes.
