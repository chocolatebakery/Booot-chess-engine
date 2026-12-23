# Reduções internas do Booot em Atomic

23 de dezembro de 2026. A [referência com BoootTime](SEARCH_TIME_20261223.md) está em `checkpoint/pre-booot-iir-20261223`, commit `8b0211d`. Executável experimental Win64 em `build/search_iir/release/booot_atomic.exe`, SHA-256 `82c1c6b0a984be3cd8a84091f41e486c18e852bbd7ab416136500a329d891389`.

**Decisão — manter `BoootIIR=off` e `BoootTime=true`.** Com a TT habitual, o IIR só atuou em sete das 24 posições gerais à profundidade 8 e o trabalho total aumentou ligeiramente. Não há sinal suficiente para justificar um SPRT agora.

## Regra original e adaptação

O [programa de jogo do Booot](booot7.dpr#L77) liga o IIR. O [datagen original](uSearch.pas#L1410) desliga-o. Em [Search](uSearch.pas#L887), sem lance da TT e sem lance excluído, a redução interna tira dois meios-lances à profundidade do nó inteiro. O limiar é 3 numa janela de variante principal (PV) e 7 num nó onde se espera um corte (cut). O LMR continua a decidir separadamente quanto reduzir nos lances tardios.

O Atomic conserva os limiares e a propagação de `cut` na PVS. Na raiz, a primeira pesquisa começa com `cut=false` e as sondagens dos lances seguintes com `true`. Na árvore, uma tentativa reduzida por LMR espera corte, a sondagem de profundidade normal alterna a expectativa e a confirmação em janela completa volta a `false`. A raiz e a quiescência nunca recebem IIR. A pesquisa de exclusão para extensões singulares ainda não existe. Quando for adicionada, deverá impedir a redução no nó de exclusão.

O [código Atomic](uAtomicSearchAdvanced.pas) exige pesquisa avançada com PVS, quiescência, NNUE e TT. Primeiro resolve posições terminais e consulta a TT à profundidade pedida. As sondagens isoladas de null move não usam IIR. Depois da redução, a pesquisa usa a profundidade efetiva para as restantes podas de lances, LMR, atualizações de histórico e gravação do score na TT. Um bit identifica a configuração de IIR para impedir a reutilização de scores incompatíveis. A entrada continua a ocupar 32 bytes.

Conservei a profundidade nos nós com xeque, captura, promoção, en passant disponível, ameaça imediata de explosão, reis adjacentes, limite de mate na janela ou contador da regra dos 50 lances a partir de 90. Exigi ainda duas escolhas legais e pelo menos duas peças além de rei e peões de cada lado. Estas proteções verificam a posição atual. Uma ameaça que só aparece depois de um lance silencioso pode continuar fora do horizonte.

## Modos UCI

| BoootIIR | Comportamento |
|---|---|
| `off` | Valor inicial. Preserva a pesquisa aprovada. |
| `audit` | Conta oportunidades e exclusões sem reduzir a árvore. |
| `on` | Aplica a redução de dois meios-lances aos nós elegíveis. |

Com `SearchDiagnostics=true`, a linha `info string iir` mostra os nós sem lance da TT que atingem o limiar em `pv` e `cut`. O campo `protected` conta as exclusões táticas e `reduced` conta reduções aplicadas. Os contadores abrangem todas as tentativas e iterações da pesquisa, incluindo o trabalho dos grupos paralelos. O modo `audit` não estima a avaliação que teria sido devolvida pela árvore reduzida.

## Resultados com a TT habitual

Rede v17, uma thread, TT fria de 16 MiB. A série geral à profundidade 8, os mates e os ensaios com orçamento fixo usam seis pares alternados depois do aquecimento. Os tempos são medianas das execuções sem diagnóstico. As profundidades 6 e 7 foram verificadas separadamente com diagnóstico.

| Série | IIR desligado | IIR ligado |
|---|---:|---:|
| 24 posições gerais, profundidade 6 | 1 436 750 nós | 1 436 750 nós |
| 24 posições gerais, profundidade 7 | 3 804 423 nós | 3 804 423 nós |
| 24 posições gerais, profundidade 8 | 13 241 671 nós | 13 287 399 nós |
| Tempo total à profundidade 8 | 17 545 ms | 17 720 ms |
| 24 mates, profundidade 5 | 577 843 nós | 577 843 nós |
| 30 000 nós por posição | profundidade média 5,375 | 5,375 |
| 50 ms por posição | profundidade média 5,458 | 5,500 |

Com IIR à profundidade 8, houve 11 nós PV e 67 de corte sem lance da TT nos limiares previstos. As proteções excluíram 64, ficando 14 reduções. O total de nós aumentou 0,35%. A mediana das variações relativas do tempo dentro de cada par foi +1,11%, com valores entre −1,87% e +3,26%. O melhor lance coincidiu nas 24 posições. Só em `opening_125` mudaram a avaliação final (124 para 114) e a variante. As duas pesquisas escolheram `e2e3`.

Nas profundidades 6 e 7, nos mates e com 30 000 nós não houve oportunidades. As 24 soluções de mate coincidiram em lance e distância, mas esses casos não exercitaram uma redução. O aquecimento com 50 ms também não registou oportunidades. A pequena diferença de profundidade com tempo fixo pode resultar da variação do tempo de execução.

## Experiência com o lance da TT

O [Booot original](uSearch.pas#L1028) só propõe um novo lance quando melhora alfa. Se nenhum lance o conseguir, [HashSave](uHash.pas#L135) conserva o lance anterior da mesma chave, se existir. O Atomic guarda o melhor lance pesquisado mesmo quando o valor final fica abaixo ou igual a alfa. Isso dá uma sugestão à iteração seguinte e pode impedir o IIR.

Para medir esta diferença, a cópia isolada `build/search_iir/alpha_move` passa `alphaMove` em vez de `bestMove` a `StoreTableMove` nos nós internos. Mantém a ordenação explícita da raiz. A experiência altera o lance disponível para ordenação, pelo que a comparação entre os dois binários também mede esse efeito. Para estimar o efeito do IIR dentro de cada política, compara-se `off` com `on` no mesmo executável.

| Profundidade | TT habitual, IIR off | Lance que melhora alfa, IIR off | Variação sem IIR | Lance que melhora alfa, IIR on |
|---|---:|---:|---:|---:|
| 6 | 1 436 750 | 1 330 385 | −7,40% | 1 308 728 |
| 7 | 3 804 423 | 3 739 664 | −1,70% | 3 717 489 |
| 8 | 13 241 671 | 12 317 940 | −6,98% | 12 172 088 |

São totais de nós nas mesmas 24 posições gerais. Na cópia isolada, o IIR atuou 8, 9 e 26 vezes, respetivamente. À profundidade 8, a redução adicional de nós pelo IIR foi de 1,18% sem mudar o melhor lance. A mudança da política da TT por si só alterou quatro melhores lances (`opening_78`, `opening_166`, `game_1_ply_16` e `endgame`). Conservou os lances e distâncias dos 24 mates à profundidade 5. A contagem de nós justifica testar a política da TT separadamente, com IIR desligado. A força de jogo continua por medir.

## Validação

A compilação de referência da experiência passou 27 programas Pascal e 66 testes Python em Win64. O bench manteve 197 326 nós. Com IIR desligado, as 24 posições gerais reproduziram todos os nós, scores, lances e variantes publicados pela versão anterior até à profundidade 6.

Os [testes Pascal](tests/test_deeper_tt.pas) forçam uma TT fria e verificam os limiares PV e cut, a profundidade armazenada, o isolamento de scores, a interrupção sem escrita incompleta e as proteções táticas. Os [testes UCI](tests/test_iir.py) comparam a auditoria com a pesquisa normal, reproduzem variantes legais e cobrem TT persistente, quatro threads, limite de nós, `stop` e o modo de referência.

## Reprodução

Executar na raiz do workspace e escolher um diretório de saída novo.

```powershell
python Booot-chess-engine/tests/atomic_mate_probe.py build/search_iir/release/booot_atomic.exe build/search_iir/d8_repeat --option BoootIIR --general-depth 8
```
