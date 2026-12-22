# Reverse Futility Pruning no Booot-Atomic

22 de dezembro de 2026. A referência é a [versão anterior](SEARCH_MDP_20261222.md), commit `294d091`, preservada em `checkpoint/pre-rfp-20261222`. O executável Win64 está em `build/search_rfp/release/booot_atomic.exe`, SHA-256 `be1669e46da20499f28df28a80b1bd0a35f51a43e310a4cc56f0ea121d3798d4`.

**Decisão — manter `ReverseFutility=false`.** À profundidade 6, o motor visitou menos 6,08% de nós nas posições gerais. O tempo mediano emparelhado aumentou 1,16%. À profundidade 7 surgiu uma mudança de lance que merece nova verificação com a próxima NNUE. Estes resultados não justificam ainda um confronto longo nem permitem inferir Elo.

## Regra original e limites em Atomic

O [Statix do Booot](uSearch.pas#L797) permite terminar um nó fora da variante principal se a avaliação estática, descontada uma margem, ainda atingir beta. A [adaptação](uAtomicSearchAdvanced.pas#L619) preserva a margem de 80 por nível, a redução de 80 quando a avaliação melhorou desde há dois meios-lances e o veto de um lance tranquilo da TT. O corte devolve a própria avaliação.

| Profundidade restante | Margem normal | Com melhoria |
|---|---:|---:|
| 1 | 80 | 0 |
| 2 | 160 | 80 |

O original admite profundidades inferiores a 7. Aqui só entram os níveis 1 e 2 da pesquisa principal, abaixo da raiz e com janela de um ponto. A NNUE fornece o valor estático. A comparação com o mesmo lado dois meios-lances antes é local à poda e não ativa `BoootImproving` no LMR. Um antepassado em xeque usa o valor sentinela do Booot. Sem rede, a poda fica inativa.

Os resultados terminais e a sondagem de scores da TT têm prioridade. Ficam protegidos os xeques, ameaças de explosão contra o nosso rei, qualquer captura legal (incluindo explosões vencedoras), promoções, casas en passant, janelas na zona de mate e posições com pelo menos 90 meios-lances no contador. Cada lado precisa de duas peças além do rei e dos peões. Estas restrições reduzem o risco de sacrificar táticas ou avaliar mal finais com poucas alternativas.

O corte não cria uma entrada para o nó por pesquisar. Os scores armazenados pelos antepassados incluem o modo de poda. A TT mantém 32 bytes por entrada. Mudar a opção via UCI invalida as tabelas persistentes. A pesquisa de referência e o datagen continuam com o comportamento anterior.

## Diagnóstico antes dos cortes

Com `SearchDiagnostics=true` e a poda desligada, cada `info string rfp` conta propostas por profundidade, pesquisas concluídas e resultados abaixo de beta. Uma pesquisa interrompida pode deixar propostas por verificar. O score de janela estreita pode ser um limite. Um resultado abaixo de beta contraria o corte proposto, mas não quantifica uma perda exata em centipeões. A linha `rfp_sample` guarda o caminho até ao menor score observado entre os casos abaixo de beta e o melhor lance encontrado nesse nó.

O primeiro ensaio permitia capturas sem vitória imediata e exigia apenas uma peça além do rei e dos peões do lado a jogar. Nas 24 posições gerais à profundidade 6, houve 170 resultados abaixo de beta em 108 481 propostas. Das 37 amostras guardadas entre posições gerais e mates, 32 permitiam capturas. Um final com bispo contra torre também mostrou uma divergência. Estes casos motivaram os dois filtros adicionais. Como os filtros foram escolhidos com esta amostra, as taxas seguintes precisam de confirmação noutras posições.

| Conjunto | Profundidade restante | Propostas verificadas | Abaixo de beta | Mates contra o próprio lado |
|---|---:|---:|---:|---:|
| Gerais, profundidade 6 | 1 | 16 025 | 11 | 0 |
| Gerais, profundidade 6 | 2 | 399 | 3 | 0 |
| Mates, profundidade 5 | 1 | 372 | 0 | 0 |
| Mates, profundidade 5 | 2 | 0 | 0 | 0 |
| Gerais, profundidade 7 | 1 | 34 712 | 34 | 0 |
| Gerais, profundidade 7 | 2 | 882 | 11 | 0 |

Em `opening_70`, após `b1c3 e7e6 c3b5`, a avaliação de −175 satisfazia a margem de 80 para beta de −301. A pesquisa devolveu −375 com `d8e7`. A ausência de capturas imediatas ainda deixa margem para erros.

Com a opção ligada, `candidates` conta cortes efetivos. A pesquisa já não visita os descendentes cortados e as alterações na TT e na ordenação afetam as iterações seguintes. Os totais podem diferir dos observados com a opção desligada. Houve 30 242 cortes nas posições gerais à profundidade 6 e 516 nos mates à profundidade 5.

## Ensaios emparelhados

NNUE própria v17 (`04B2F8D9`), uma thread, 16 MiB de hash frio e opções de pesquisa de origem. Cada condição inclui 24 posições, um par de aquecimento com diagnóstico e seis pares cronometrados sem diagnóstico, alternando a ordem. A variação temporal é a mediana das diferenças percentuais por par.

| Condição | Desligada | Ligada | Variação de tempo |
|---|---:|---:|---:|
| Gerais, profundidade 6 | 1 436 750 nós | 1 349 427 nós | +1,16% |
| Mates, profundidade 5 | 577 843 nós | 571 188 nós | +1,91% |
| 30 000 nós por posição | profundidade média 5,375 | 5,458 | +8,73% |
| 50 ms por posição | profundidade média 5,500 | 5,458 | −0,01% |

Nas posições gerais à profundidade 6, coincidiram os 24 lances e scores finais. Apenas a continuação de `game_35` mudou. Nos [24 mates](tests/atomic_mate.fen) coincidiram também todas as variantes principais finais. Com 30 000 nós mudaram dois melhores lances. Com 50 ms mudaram três a quatro por par. A avaliação estática adicional e as verificações táticas têm custo. A medição global não permite atribuir o tempo a cada componente.

### Caso para reavaliar

Na verificação adicional à profundidade 7, os nós passaram de 3 804 423 para 3 590 822. Mudaram quatro scores e um melhor lance. Em `opening_73`, o modo habitual escolheu `g1f3` (+197) e a poda escolheu `g1h3` (+194).

```text
position fen rnbqkbnr/1pp1pppp/3p4/p7/8/PP6/2PPPPPP/RNBQKBNR w KQkq - 0 1
```

Repeti a posição com a versão anterior, v17, LMR desligado e cada lance pesquisado separadamente com `go depth 8 searchmoves`. Obtive +186 para `g1f3` e +125 para `g1h3`. Esta segunda opinião favorece o lance original. A posição continua por resolver.

## Verificação e reprodução

Passaram 26 programas Pascal e 48 testes Python em Win64. A TT instrumentada passou a verificação e o perft inicial a profundidade 4 manteve 197 326 nós. Com a opção desligada, as 24 pesquisas a profundidade 5 reproduziram a versão anterior. Os testes cobrem a fronteira da margem, proteções táticas, isolamento de scores, validade dos caminhos, modos combinados, uma e quatro threads e interrupção UCI.

A pasta local `build/search_rfp` conserva os executáveis, os ficheiros de diagnóstico `pilot-shadow.json`, `release*-shadow.json` e `release*-active.json`, os pares em `paired` e a análise dos dois lances em `verify73.json`. Para repetir a bateria emparelhada a partir da raiz do workspace, escolher uma pasta nova.

```powershell
$p = 'Booot-chess-engine/tests'
$env:BOOOT_TEST_ENGINE = (Resolve-Path build/search_rfp/release/booot_atomic.exe).Path
$env:BOOOT_TEST_NET = (Resolve-Path build/atomic_grouped_tt/gen00_v17.nnue).Path
python "$p/test_reverse_futility.py" -v
python "$p/atomic_mate_probe.py" $env:BOOOT_TEST_ENGINE build/search_rfp/repeat_01 --option ReverseFutility
```
