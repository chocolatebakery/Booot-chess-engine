# Late Move Pruning no Booot-Atomic

## Confronto de 25 de dezembro de 2026

O [OpenBench #15](https://booot-bench.duckdns.org/test/15/) rejeitou
a hipótese de +20 nElo contra 0. Mantemos `LateMovePruning=off`.
Ambos os lados usaram `37f7cf21`, Gen01 v00, as seis alterações do #14,
uma thread, 16 MiB de hash, livro de validação e 25+0,50 nominal.
Com LMP houve 495 vitórias, 189 empates e 504 derrotas em 1 188 partidas.
O servidor registou [24, 62, 429, 57, 22], LLR −3,0036 (limite −2,9444)
e −2,63 Elo (IC 95% de −12,61 a +7,34). Zero crashes e perdas por tempo.

Os envios de PGN e de resultados diferem. O arquivo trouxe 594 pares
e uma partida solta. Os pares deram [24, 61, 429, 58, 22] e LLR −2,775,
insuficiente para reproduzir a decisão oficial. A profundidade média
no primeiro lance fora do livro passou de 9,12 para 9,26.

No [alerta #32](https://booot-bench.duckdns.org/event/32/), Fairy e
python-chess aceitam e6e5 entre oito lances legais. O ponto atribuído
ao LMP permanece contestado. Se o par de um ponto estiver na amostra
oficial, retirar esse par daria LLR −2,999, ainda abaixo do limite.

## Ensaio local inicial

22 de dezembro de 2026. A [referência anterior](SEARCH_NMP_20261222.md) está preservada em `checkpoint/pre-lmp-20261222`, commit `73e0e42`. Executável Win64 em `build/search_lmp/release/booot_atomic.exe`, SHA-256 `f429b93277ed072aaae81e92d43c8f746fd2224be83f52df4625010f9fff8336`.

**Decisão — manter `LateMovePruning=off`.** O tempo para atingir a profundidade 6 diminuiu 14,48% nas posições gerais. Com orçamento de 50 ms a profundidade média ficou igual. Em 24 aberturas adicionais, a profundidade média no primeiro lance fora do livro aumentou cerca de 0,08. A revisão tática favoreceu lances de ambas as versões. Não houve confronto de força nesta etapa.

## Contagem do Booot

No [search original](uSearch.pas#L930), `searched` conta todos os lances legais, incluindo capturas. Quando o limite é atingido, a chamada seguinte a [Next](uSort.pas#L450) pode saltar a fase dos lances tranquilos comuns. As capturas adiadas continuam disponíveis. O limite do [Booot](uSearch.pas#L1858) depende da profundidade restante e da comparação da avaliação estática do lado a jogar com a de dois meios-lances antes.

| Profundidade restante | Sem melhoria | Com melhoria |
|---|---:|---:|
| 2 | 4 | 9 |
| 3 | 7 | 14 |
| 4 | 10 | 21 |
| 5 | 15 | 30 |

A [implementação Atomic](uAtomicSearchAdvanced.pas) conserva `Round((5 + d*d) / 2)` e `5 + d*d`. O limite indica quantos lances têm de ser pesquisados antes da primeira omissão possível. A comparação da NNUE para o LMP é independente de `BoootImproving` no LMR. Um lance ilegal ou omitido não entra na contagem nem nas penalizações de History.

## Proteções da variante

Só consideramos profundidades restantes de 2 a 15 abaixo da raiz, com janela de um ponto e fora da zona de mate. Preservamos a pesquisa se o melhor lance já examinado ainda perde por mate, se houver xeque, reis adjacentes, uma explosão imediata de qualquer lado, menos de duas peças além do rei e dos peões de qualquer lado ou pelo menos 90 meios-lances no contador.

O motor mantém capturas, promoções, lances do rei, roques, o lance da TT, killers e contralances. Valida a legalidade de cada candidato depois de o jogar. Conserva xeques, ameaças de explosão, resultados terminais e repetições. Também conserva o lance se uma resposta legal promove, captura en passant ou elimina a peça movida diretamente ou por explosão. Há sacrifícios e defesas de vários lances que estes testes locais não conseguem identificar.

O modo ativo ocupa um bit na TT, mantendo entradas de 32 bytes. A mudança de modo UCI invalida as tabelas persistentes. A pesquisa de referência, as sondagens de passe e o datagen continuam sem LMP.

## Auditoria

Com `LateMovePruning=audit` o motor pesquisa os candidatos normalmente. Com `SearchDiagnostics=true`, `info string lmp` indica quantos lances teria omitido, quantos foram pesquisados até ao fim e quantos alcançaram beta. A linha `lmp_sample` regista o maior score entre estes últimos, o limite, a ordem e o caminho incluindo o lance. Com `LateMovePruning=on`, `candidates` conta omissões efetivas.

No primeiro ensaio, que incluía a profundidade restante 1, **2 047 de 254 186** candidatos atingiram beta nas 24 posições gerais à profundidade 6. Em 20 das 21 posições com amostras, o maior score guardado surgiu a um meio-lance da quiescência. Nessa altura a verificação tática já gera as respostas que a quiescência vai utilizar. Retirou-se esse nível da poda. A comparação seguinte reutiliza a amostra que orientou a decisão.

| Conjunto | Candidatos verificados | Atingiram beta | Indicaram mate favorável | Omissões com LMP ativo |
|---|---:|---:|---:|---:|
| Gerais, profundidade 6 | 82 753 | 139 | 0 | 78 819 |
| Gerais, profundidade 7 | 173 351 | 338 | 0 | 182 386 |
| Mates, profundidade 5 | 458 | 1 | 0 | 461 |

Um lance que atinge beta teria encerrado a pesquisa daquele nó. Outro lance pode conseguir o mesmo. Os totais de auditoria e de omissões efetivas diferem porque a poda altera a árvore e a ordenação.

## Medições com a v17

Uma thread, 16 MiB de hash frio e opções de origem, incluindo History e BoootLMR ativos. O ensaio alternou a ordem dos modos em seis pares após aquecimento, sem diagnóstico nos pares medidos. As colunas apresentam medianas e a variação temporal usa a mediana das diferenças percentuais emparelhadas.

| Condição | Desligado | Ligado |
|---|---:|---:|
| Gerais, profundidade 6 | 1 436 750 nós | 1 120 478 nós |
| Gerais, profundidade 6 | 2 009 ms | 1 706 ms |
| Mates, profundidade 5 | 577 843 nós | 575 552 nós |
| 30 000 nós por posição | profundidade média 5,375 | 5,417 |
| 50 ms por posição | profundidade média 5,500 | 5,500 |
| Primeiro lance após o livro a 5+0.1 | profundidade média 6,792 | 6,875 |

À profundidade 6 houve menos 22,01% de nós. À profundidade 7 houve menos 11,66%, de 3 804 423 para 3 360 666. Nos 24 mates coincidiram os lances, scores e variantes principais finais. Nas posições gerais mudaram três melhores lances à profundidade 6 e dois à profundidade 7.

Para a medição de relógio, usei as entradas 1, 26, 51 e assim sucessivamente até 576 de `lichess-604.pgn`, sem sobreposição com as posições gerais e os mates. Após oito meios-lances de livro, reproduzi o primeiro comando do Cute Chess com `go wtime 5100 btime 5100 winc 100 binc 100`. Em cada par houve três escolhas de lance diferentes. O ensaio mede uma decisão por abertura.

### Revisão das divergências

O executável anterior pesquisou cada opção separadamente à profundidade 8, com a mesma rede e LMR desligado. Os valores seguintes são estimativas em centipeões, do ponto de vista do lado a jogar.

| Posição e ensaio | Lance sem LMP | Lance com LMP |
|---|---|---|
| opening_166, profundidade 6 | a4c5 (−88) | g1f3 (−88) |
| game_3_ply_16, profundidade 6 | c2c3 (−830) | e1d1 (−590) |
| game_22, profundidade 6 | d3d4 (+708) | b3b4 (+661) |
| opening_73, profundidade 7 | g1f3 (+186) | g1h3 (+125) |
| game_3_ply_16, profundidade 7 | c4b5 (−620) | e1d1 (−590) |
| Livro 401, relógio | b1c3 (+67) | d1g4 (+82) |
| Livro 476, relógio | g2g4 (−277) | f2f3 (−232) |
| Livro 551, relógio | f1b5 (+86) | e4d5 (+57) |

## Verificação e reprodução

Passaram 26 programas Pascal e 55 testes Python em Win64. A referência foi reproduzida nas 24 posições à profundidade 5 com o LMP desligado. A verificação instrumentada da TT passou com o LMP desligado e ligado. O perft inicial manteve 197 326 nós.

A pasta local `build/search_lmp` conserva os executáveis, os resultados de auditoria `pilot-results.json` e `depth2-results.json`, as medições em `paired` e `clock` e as duas revisões em `verification.json` e `clock/verification.json`. A compilação `depth2` tem o mesmo SHA-256 que `release`.

Para repetir os testes UCI e a bateria de profundidade, nós e 50 ms a partir da raiz do workspace, escolher uma pasta de saída nova.

```powershell
$p = 'Booot-chess-engine/tests'
$env:BOOOT_TEST_ENGINE = (Resolve-Path build/search_lmp/release/booot_atomic.exe).Path
$env:BOOOT_TEST_NET = (Resolve-Path build/atomic_grouped_tt/gen00_v17.nnue).Path
python "$p/test_late_move.py" -v
python "$p/atomic_mate_probe.py" $env:BOOOT_TEST_ENGINE build/search_lmp/repeat_01 --option LateMovePruning
```
