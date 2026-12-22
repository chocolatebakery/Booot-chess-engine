# SEE para Atomic

22 de dezembro de 2026. A [referência anterior](SEARCH_FP_20261222.md) fica em `checkpoint/pre-atomic-see-20261222`, commit `3782fb2`. Executável Win64 verificado em `build/search_see/verified/booot_atomic.exe`, SHA-256 `fbc0357e1f459d9b0608fff3c5244dff13a25b0441bfec884ea888004ee742d5`.

**Decisão — usar o cálculo por bitboards para a ordenação e manter a quiescência sem poda por SEE.** A nova implementação reproduziu a árvore pesquisada pela versão anterior. A auditoria encontrou sacrifícios de material que dão mate.

## Comparação das cinco cópias locais

| Motor e código consultado | Tratamento da explosão e dos lances tranquilos |
|---|---|
| Fairy-Stockfish, `src/position.cpp`, `blast_see` e `see_ge` | Combina origem, destino e vizinhos não peões. Para um lance tranquilo usa o atacante de menor custo no destino. Um atacante já incluído na explosão tem custo adicional zero. |
| Stormphrax-atomic, `src/see.h`, `gain` e `gain_atomic` | Soma vítimas por cor, trata o peão de en passant explicitamente e testa os reis. Na cópia local a soma do mínimo para lances tranquilos está dentro do ciclo de atacantes, podendo somar várias vezes. |
| MULTIVARIANT-STOCKFISH, `src/position.cpp`, `see<ATOMIC_VARIANT>` | Usa a componente de meio-jogo da tabela peça/casa. Para lances tranquilos testa os atacantes adversários do destino contra o limiar. Exclui origem e atacante da soma colateral. |
| ATOMKRAFT, `position.cpp`, `Position::see` | A secção Atomic soma a diferença inicial e os vizinhos não peões. O ramo de destino vazio devolve zero, incluindo en passant. |
| Atomic-Stockfish-main, `src/position.cpp`, `Position::see_ge` | Usa o atacante de menor custo fora do rei, considera a possibilidade de recusar uma captura e distingue as explosões de ambos os reis. O teste inicial trata lances de tipo especial como zero contra o limiar. |

O SEE em [Pascal](uAtomicSee.pas) mantém a escala anterior de 100/300/300/500/900 e a igualdade material em zero. Alguns dos motores aplicam uma penalização de uma unidade para desempatar capturas. Mudar esse limiar ou os valores das peças alteraria a ordenação e exigiria uma experiência independente.

## Cálculo e limites

1. `AtomicCaptureGain` cria uma máscara com a origem, a vítima e os vizinhos ocupados por não peões. A união evita contar duas vezes um atacante adjacente. No en passant o centro é o destino vazio e a vítima está atrás dele. Uma promoção com captura consome o peão. A explosão do rei próprio tem prioridade sobre a do adversário em entradas pseudolegais.
2. `AtomicStaticExchange` faz o lance tranquilo e enumera apenas os centros capazes de remover a peça movida ou a torre do roque. Para cada atacante verifica a segurança do rei com a ocupação após a explosão. Um atacante cravado pode ganhar imediatamente se destruir apenas o rei adversário. O adversário pode recusar a captura. O resultado mede a troca local, sem avaliar ameaças noutras zonas.
3. `AtomicCaptureTactic` distingue explosão do rei, mate, empate, xeque, ameaça imediata de explosão e nova linha de ataque. `AtomicCaptureOpensLine` compara os raios dos bispos, torres e damas sobreviventes contra alvos adversários que também sobreviveram. Uma nova linha é um aviso geométrico. Não demonstra que uma continuação seja legal ou forçada.

O terceiro passo é opcional e usado na auditoria. Faz e desfaz a captura para consultar as regras do próprio motor, incluindo finais e evasões. O executável de jogo usa apenas o cálculo de troca para ordenar. Não há alteração ao `GoodSee` clássico, à NNUE, aos pesos de ordenação ou às opções UCI.

## Um sacrifício que dá mate

```text
8/1p1k2pp/2pPb3/p1K5/3n4/4b1P1/PPP2N1P/R5R1 b - - 1 24
```

As pretas jogam `d4c2` (`Nxc2#`). Perdem o cavalo pelo peão, com SEE material de −200. A saída do cavalo de d4 abre a diagonal e3–d4–c5 para o bispo preto. O rei branco sobrevive à explosão, mas fica em xeque sem defesa. O python-chess confirmou o mate. Uma segunda posição de teste permite `f3d4` e distingue o mesmo sacrifício com xeque de um mate.

## Auditoria da quiescência

A [ferramenta](tests/atomic_see_profile.py) instrumenta uma cópia local com [contadores Pascal](tests/uAtomicSeeProfile.pas), uma thread e TT de 16 MiB. Confere a sequência das iterações, nós, variantes e melhor lance contra o executável normal. Conta capturas pesquisadas, incluindo repetições entre iterações e janelas. Os scores em janela estreita podem ser limites.

| Capturas com SEE negativo | Ocorrências | Melhoraram alfa | Atingiram beta | Melhoraram alfa com score de mate |
|---|---:|---:|---:|---:|
| 24 posições gerais, profundidade 6 | 158 502 | 828 | 795 | 0 |
| 24 posições de mate, profundidade 5 | 27 720 | 419 | 419 | 10 |

Os grupos são exclusivos. Primeiro separam-se evasões, defesas, lance da TT, promoções, en passant, reis adjacentes e explosões imediatas disponíveis. Depois aplica-se a classificação tática. Os dez resultados de mate foram oito finais imediatos e duas continuações forçadas por xeque ou ameaça. São ocorrências na árvore, sem inferência sobre o número de partidas ou de mates distintos.

Na série geral, 25 das 13 688 capturas negativas classificadas como abertura de linha melhoraram alfa. Mesmo depois de todas as exclusões, 350 das 131 208 restantes melhoraram alfa e 341 atingiram beta. Na série de mate ainda houve seis melhorias de alfa no grupo restante. Uma futura experiência de delta pruning terá de medir o risco com a avaliação estática, a margem e a janela reais.

## Validação e custo

O [teste diferencial Pascal](tests/test_atomic_exchange.pas) verificou 78 082 lances, incluindo 6 746 capturas e 1 096 aberturas de linha. Compara o ganho com o material real após executar os lances, enumera todas as respostas legais para lances tranquilos e verifica a restauração integral do tabuleiro. Passaram 27 programas Pascal e 61 testes Python, incluindo a comparação independente com python-chess. O perft inicial manteve 197 326 nós.

Com a v17, uma thread, TT fria de 16 MiB e diagnósticos desligados, fiz seis pares alternados após aquecimento. Cada par reproduziu exatamente as iterações, nós, scores, lances e variantes principais. A variação de tempo é a mediana das diferenças relativas emparelhadas.

| Série | Tempo mediano anterior | Tempo mediano novo | Variação |
|---|---:|---:|---:|
| Gerais, profundidade 6 | 1 978 ms | 1 861 ms | −5,77% |
| Mates, profundidade 5 | 785 ms | 771 ms | −1,59% |

Sem estimativa de Elo. A pasta local `build/search_see/paired` guarda as medições com o binário de SHA-256 indicado acima. A pasta `tactics` contém o relatório de auditoria, com exemplos de FEN, avaliação da captura, janela e sequência UCI por grupo.

Para repetir a auditoria no Windows a partir da raiz do workspace, escolher um diretório de saída novo.

```powershell
python Booot-chess-engine/tests/atomic_see_profile.py build/search_see/verified/booot_atomic.exe build/search_see/repeat_01
```
