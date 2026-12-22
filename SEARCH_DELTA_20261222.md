# Delta Pruning na quiescência Atomic

22 de dezembro de 2026. A [versão anterior](SEARCH_SEE_20261222.md) está em `checkpoint/pre-delta-20261222`, commit `8e5f59e`. Executável Win64 em `build/search_delta/release/booot_atomic.exe`, SHA-256 `a3284e373838946d551e067d460550141dea9d903226e91eba22d4d2861a8570`.

**Decisão — manter `DeltaPruning=off`.** Na série geral à profundidade 6, a versão conservadora poupou 0,45% dos nós e demorou mais 3,10%. A profundidade média com 50 ms ficou igual. Não há evidência suficiente para gastar um torneio nesta experiência.

## Critério do Booot

Na [função FV](uSearch.pas#L1167), o Booot soma [80 pontos](uSearch.pas#L58) à avaliação estática usada para stand pat. Protege o destino do lance anterior e combina uma estimativa do valor da vítima com uma segunda condição para trocas sem ganho. O Atomic conserva a margem, a proteção do destino e a atualização do melhor valor com a estimativa abaixo ou igual a alfa. Usa o [SEE de explosão](uAtomicSee.pas) para contar todas as perdas e ganhos da captura.

A experiência final aplica apenas a segunda condição, limitada a trocas estritamente negativas. Não há corte automático por número de lances. O cálculo exige NNUE, quiescência, janela nula longe dos scores de mate e `stand pat + 80 <= alfa`. A primeira jogada tática é sempre pesquisada.

O motor exclui evasões, defesas de explosão, posições com reis adjacentes, possibilidade de explosão imediata para qualquer lado, en passant disponível, contador de 50 lances a partir de 90 meios-lances e posições com menos de duas peças além de peões e rei em qualquer lado. Protege o lance da TT, promoções, capturas na casa do lance anterior, trocas iguais e ganhos materiais. Para os restantes candidatos, `AtomicCaptureTactic` protege finais, xeques, ameaças de explosão e novas linhas de ataque. O custo destas verificações entra nas medições.

## Seleção do critério

Com `DeltaPruning=audit` o motor pesquisa os candidatos e conta os que atingem beta. Com `on` a árvore muda e a contagem de capturas omitidas pode ser diferente. As três versões usaram os mesmos 24 casos gerais à profundidade 6 e a v17.

| Versão | Candidatos em audit | Atingiram beta | Nós em on | Mudanças de melhor lance |
|---|---:|---:|---:|---:|
| Margem de 80 mais a parte positiva do SEE | 127 020 | 1 126 | 1 446 415 | 2 |
| Mesma margem, protegendo a primeira jogada | 69 579 | 250 | 1 485 724 | 0 |
| Primeira protegida, apenas SEE negativo | 54 521 | 45 | 1 430 301 | 0 |

Na versão final, à profundidade 7, 116 dos 101 949 candidatos atingiram beta. Nas 24 posições de mate à profundidade 5 nenhum dos 1 027 candidatos atingiu beta. A auditoria não encontrou scores de mate perdidos nestas séries. Estes números contam ocorrências na árvore, incluindo as várias iterações da mesma posição.

### Exemplo de risco residual

```text
r2qk1r1/1bpn4/4pppp/pp1P4/Nb3P1P/2P4N/PP6/R1BQKB1R w KQq - 1 12
```

Em `game_4_ply_16`, depois de `c3a4 d5e4 d4d5 f8b4 c2c3 b8d7`, a captura `c3b4` perde o peão de c3 e o cavalo de a4 para eliminar o bispo de b4. O SEE é −100. A avaliação estática de −73 mais a margem dá 7, abaixo de alfa (26). A pesquisa devolveu 275 na janela [26, 27], suficiente para atingir beta. O valor devolvido nessa janela é um limite. Este exemplo mostra o risco de omitir um lance mesmo depois dos filtros táticos.

## Resultados da versão conservadora

Uma thread, TT fria de 16 MiB, rede v17 e restantes opções de referência. Seis pares alternados por série após aquecimento, sem diagnósticos durante as medições de tempo. Os tempos são medianas por execução e as variações percentuais usam a mediana das diferenças relativas emparelhadas.

| Série | Off | On |
|---|---:|---:|
| Gerais, profundidade 6 | 1 436 750 nós | 1 430 301 nós |
| Gerais, profundidade 6 | 1 999 ms | 2 063 ms |
| Gerais, profundidade 7, diagnóstico | 3 804 423 nós | 3 789 185 nós |
| Mates, profundidade 5 | 577 843 nós | 576 836 nós |
| 30 000 nós por posição | profundidade média 5,375 | 5,417 |
| 50 ms por posição | profundidade média 5,500 | 5,500 |

A versão ativa omitiu 59 951 capturas na série geral à profundidade 6. A diferença líquida foi de 6 449 nós. Todos os melhores lances coincidiram às profundidades 6 e 7. À profundidade 6 mudaram as avaliações de `game_6_ply_16` (+795 para +770) e `game_8_ply_16` (+353 para +359). À profundidade 7 houve três alterações de avaliação. Nas posições de mate coincidiram os melhores lances, distâncias e variantes principais finais.

Passaram 27 programas Pascal e 64 testes Python no Windows. A opção desligada reproduziu as 24 posições da versão anterior à profundidade 5. A auditoria preservou as iterações, scores, nós e variantes da série geral à profundidade 6. Os testes cobrem a margem exata com NNUE nula, o destino anterior, a primeira captura, o mate por descoberta `d4c2`, as janelas de mate, a TT de 32 bytes, uma e quatro threads e interrupções. O perft inicial manteve 197 326 nós.

## Reprodução

Em `build/search_delta` ficaram os ensaios `pilot-results.json`, `later-results.json` e `negative-results.json`, as medições em `paired` e os perfis de TT com a opção ligada e desligada. As versões `negative` e `release` têm o mesmo SHA-256. Para repetir os testes a partir da raiz do workspace, escolher uma pasta de saída nova.

```powershell
$p = 'Booot-chess-engine/tests'
$env:BOOOT_TEST_ENGINE = (Resolve-Path build/search_delta/release/booot_atomic.exe).Path
$env:BOOOT_TEST_NET = (Resolve-Path build/atomic_grouped_tt/gen00_v17.nnue).Path
python "$p/test_delta.py" -v
python "$p/atomic_mate_probe.py" $env:BOOOT_TEST_ENGINE build/search_delta/repeat_01 --option DeltaPruning
```

Para inspecionar um caso via UCI, usar `setoption name SearchDiagnostics value true` e `setoption name DeltaPruning value audit`. A linha `delta_sample` apresenta a profundidade restante na quiescência, ordinal, avaliação estática, margem, beta, score e sequência UCI.
