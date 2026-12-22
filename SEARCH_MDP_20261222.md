# Mate Distance Pruning no Booot-Atomic

22 de dezembro de 2026. A referência é a [TT-5](SEARCH_TT5_20261222.md) no checkpoint `checkpoint/pre-mdp-20261222`, commit `a59dc33`. O executável Win64 está em `build/search_mdp/release/booot_atomic.exe`, SHA-256 `ab0c3a6138c9456afc9e3209468fbe8b2588cec3766356961be19509cf1950e9`.

**Decisão** — A opção UCI `MateDistancePruning` fica desligada por defeito. Reduziu bastante o trabalho em posições com mate forçado. Nas posições gerais não houve cortes até à profundidade 7. A força em partida continua por medir.

## Herança e adaptação

O [Booot original](uSearch.pas#L655) limita a janela da pesquisa principal em função da distância à raiz. A [versão Atomic](uAtomicSearchAdvanced.pas) segue os mesmos limites, com `ply` em meios-lances.

```text
alpha = max(alpha, -AtomicMateScore + ply)
beta  = min(beta,   AtomicMateScore - ply)
se alpha >= beta, devolver alpha
```

Uma linha que só consegue igualar ou piorar uma distância de mate já estabelecida pode deixar de justificar pesquisa adicional. A posição atual é resolvida primeiro, incluindo explosões, xeque-mate, afogamento, material insuficiente, repetição e contador de meios-lances. A poda só se aplica abaixo da raiz e com profundidade positiva. O limite de pilha continua a ter prioridade. A quiescência mantém a implementação anterior.

A janela fechada termina antes da sondagem da TT e não grava um score nem uma continuação nesse nó. A TT inclui o modo de poda num dos bits disponíveis e mantém entradas de 32 bytes. Alterar a opção UCI aguarda o fim dos workers e invalida as tabelas persistentes. O datagen e a pesquisa de referência conservam o comportamento anterior.

Com `SearchDiagnostics=true`, a linha `info string mdp enabled 0 lower ... upper ...` conta as janelas que fechariam com cada limite enquanto se continua a pesquisar. Com `enabled 1` conta os cortes efetivos. Cada tarefa tem contadores privados, agregados após a sua conclusão. Uma pesquisa sem poda pode contar vários descendentes de uma linha que a poda elimina no primeiro corte.

## Validação tática

As [24 posições](tests/atomic_mate.fen) vêm do PGN de integração da TT-4, em `build/search_tt4/smoke/batch-0001.pgn`. Selecionei até cinco posições antes do fim de cada partida decisiva, a partir do fim do livro de oito meios-lances, removendo FEN repetidas. O nome identifica o número da partida no ficheiro e quantos meios-lances faltavam. As posições foram pesquisadas a partir da FEN, sem o histórico anterior.

A pesquisa de referência, sem TT, LMR nem quiescência, confirmou o primeiro nível em que existe mate forçado em cada posição. Os resultados incluem seis mates em +1, cinco em −1, cinco em +2, quatro em −2 e quatro em +3, segundo a convenção UCI. O teste reproduziu as linhas em `python-chess` e verificou o vencedor por explosão ou xeque-mate. Os testes Pascal exercitaram separadamente as duas fronteiras da janela, o empate antes da poda, a ausência de uma entrada artificial após o corte e a normalização de mates positivos e negativos na TT.

Com a opção desligada, o diagnóstico contou 28 669 janelas que fechariam pelo limite inferior e 10 516 pelo superior na amostra tática a profundidade 5. Com a opção ligada, houve 14 225 cortes pelo inferior e nenhum pelo superior. As duas versões coincidiram nos 24 scores, melhores lances e variantes principais finais. Em 20 posições diminuíram os nós.

## Medições locais

FPC 3.2.2 em Win64, v17, uma thread, 16 MiB de hash direto, TT fria a cada pesquisa e opções de pesquisa habituais. Usei o mesmo executável para os dois modos. Cada condição teve um par de aquecimento com diagnóstico e seis pares alternados sem diagnóstico. Os tempos são medianas das somas de 24 pesquisas entre `go` e `bestmove`. A variação temporal é a mediana das diferenças percentuais de cada par.

| Conjunto e limite | Tempo desligada | Tempo ligada | Variação | Resultado |
|---|---:|---:|---:|---|
| Geral, profundidade 6 | 2 143 ms | 2 125 ms | −0,51% | 1 436 750 nós em ambos |
| Mates, profundidade 5 | 852 ms | 281 ms | −67,06% | 577 843 → 143 476 nós, −75,17% |
| Geral, 30 000 nós | 1 042 ms | 1 055 ms | +1,23% | Mesmas iterações concluídas, profundidade média 5,375 |
| Geral, 50 ms | 1 203 ms | 1 203 ms | −0,01% | Quatro escolhas diferentes em 144 pares de pesquisas |

As diferenças a 50 ms ocorreram em `illegal_ep` e `game_8_ply_16`. Os dois modos concluíram profundidades diferentes. Todas as iterações concluídas em comum coincidiram nos nós, scores, lances e PV. A amostra de mates concentra situações favoráveis a esta poda. A redução de 75,17% aplica-se apenas a esse conjunto e profundidade.

Passaram 26 programas Pascal e 45 testes Python. O perft inicial manteve 197 326 nós. Com a opção desligada, a comparação com a TT-5 reproduziu as 24 pesquisas a profundidade 5. A verificação instrumentada da TT também passou. O ambiente disponível permitiu validar Win64.

## Reprodução

Os resultados ficam em `build/search_mdp`. O ficheiro `shadow.json` contém a observação inicial a profundidade 7. A pasta `paired` guarda os pares medidos e o aquecimento com diagnóstico. Para repetir os testes na raiz do workspace, escolher uma pasta de saída nova.

```powershell
$p = 'Booot-chess-engine/tests'
$env:BOOOT_TEST_ENGINE = (Resolve-Path build/search_mdp/release/booot_atomic.exe).Path
$env:BOOOT_TEST_NET = (Resolve-Path build/atomic_grouped_tt/gen00_v17.nnue).Path
python "$p/test_mate_pruning.py" -v
python "$p/atomic_mate_probe.py" $env:BOOOT_TEST_ENGINE build/search_mdp/repeat_01
```
