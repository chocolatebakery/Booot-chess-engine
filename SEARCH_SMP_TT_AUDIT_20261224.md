# Partilha de scores entre trabalhadores do BoootSMP

24 de dezembro de 2026. **Vale a pena testar cortes limitados aos nós com um ou dois plies restantes.** A auditoria não aplicou nenhum corte externo. O motor de jogo continua com a divisão da raiz e `BoootSMP=false`.

## Resultados

Usámos a Gen01 v00, seis threads, 16 MiB de TT privada no total, `PersistentTT=false`, `BoootProbCut=off` e duas passagens por série. As séries gerais cobrem as 23 posições do [ensaio SMP](SEARCH_SMP_20261224.md). A série tática usa as 24 posições de [atomic_mate.fen](tests/atomic_mate.fen). D7 e D8 indicam a profundidade pedida na raiz. A coluna «até 2» refere-se à profundidade restante no nó consultado.

| Série | Cortes hipotéticos verificados | Decisões opostas | Verificados até 2 | Opostas até 2 | Scores diferentes até 2 |
|---|---:|---:|---:|---:|---:|
| Gerais D7 | 3 430 603 | 266 | 3 229 008 | 0 | 39 147 |
| Gerais D8 | 9 131 402 | 883 | 8 566 127 | 0 | 214 835 |
| Táticas D6 | 2 605 600 | 0 | 2 475 858 | 0 | 78 |
| Gerais D7 sem LMR | 10 642 732 | 0 | 10 038 265 | 0 | 197 062 |

Cada decisão compara o score externo, ajustado ao ply do leitor, com o resultado da pesquisa local na mesma janela nula. São opostas quando apenas um dos scores atinge beta. No primeiro ensaio D7 em `opening_26`, o trabalhador 5 publicou um limite inferior de −69. O principal tinha beta de −69 e encontrou −70 a quatro plies restantes. Um corte teria mudado a resposta à janela.

Todas as 1 149 decisões opostas com LMR ocorreram a partir de três plies restantes. O controlo sem LMR aponta para uma interação com a seletividade e a ordem de lances. A árvore muda ao desligar LMR, pelo que o controlo não isola uma causa única. **Manter LMR.** Mesmo quando os dois scores caem do mesmo lado da janela, a diferença numérica pode afetar limites futuros e a pesquisa do pai. A D8 houve 987 070 verificações com pelo menos um score na banda de mate, 499 diferenças numéricas e zero decisões opostas nesse subconjunto.

## Quanto trabalho estava abaixo destes nós

Contámos os descendentes realmente visitados na pesquisa local. Quando um pai e um filho satisfazem o mesmo critério, só contamos a subárvore do pai. O nó da consulta já foi visitado e fica de fora. O denominador inclui todos os nós dos trabalhadores, incluindo trabalho interrompido.

| Série | Mesma decisão, qualquer profundidade | Mesma decisão até 2 | Mesmo score até 2 |
|---|---:|---:|---:|
| Gerais D7 | 76,82% | 60,74% | 59,84% |
| Gerais D8 | 72,94% | 49,35% | 47,94% |
| Táticas D6 | 76,99% | 66,93% | 66,93% |
| Gerais D7 sem LMR | 80,17% | 55,35% | 53,85% |

Estas percentagens descrevem a árvore observada. O score local só é conhecido depois de pesquisar. Cortar de facto alteraria a ordem de publicação, a disponibilidade de entradas, as estatísticas e as pesquisas seguintes. A instrumentação também altera o escalonamento. Não se pode inferir aceleração ou Elo destes números.

## Como medimos

O [script](tests/atomic_smp_tt_audit.py) cria cópias isoladas dos fontes e insere [instrumentação Pascal](tests/smp_tt_audit.inc) apenas nessas cópias. O checkpoint `checkpoint/pre-smp-tt-audit-20261224` aponta para `d4d9a47`. O executável de jogo em `build/search_smp/release` mantém o SHA-256 `673df8abba7eb71ba4934d014a1df36a645a6cc2290f70569505d83687a8ac13`.

Cada `go` começa com 65 536 entradas auxiliares vazias, fora do orçamento das TTs privadas. A última escrita substitui a entrada anterior no mesmo índice. Há 64 secções críticas para copiar entradas completas. O leitor usa uma cópia local e nunca consulta diretamente a TT de outro trabalhador. A rede e a configuração são comuns a esse `go`. Excluímos correções de avaliação ativas porque cada trabalhador aprende as suas.

Só consultamos após os testes terminais, as vitórias imediatas configuradas e os cortes privados. Exigimos janela nula, profundidade positiva, relógio de meios-lances inferior a 90, TT e rede presentes. O código verifica autor diferente, chave completa, relógio, histórico de repetição e compatibilidade através de `CompatibleScore`. Exigimos profundidade igual, convertemos distâncias de mate com `FromTableScore` e verificamos o limite inferior, superior ou valor exato. As pesquisas auxiliares sem contexto SMP ficam excluídas.

A D8, de 19 835 619 consultas elegíveis, 13 174 850 encontraram a mesma chave escrita por outro trabalhador. A sequência de filtros rejeitou 858 377 por relógio, 2 468 250 por histórico, 654 735 por profundidade e 62 059 pelo limite da janela. Das 9 131 429 candidatas, 27 ficaram interrompidas. Cada rejeição conta apenas no primeiro filtro que falha.

Para controlar o efeito da instrumentação, duas cópias a D6 ignoraram sugestões de lances externas e deixaram todos os trabalhadores terminar. Em oito posições coincidiram os registos por trabalhador, as assinaturas da sequência de chaves, profundidades e janelas, as PV e o resultado final. A cópia instrumentada verificou 257 052 oportunidades. Nas séries principais mantivemos as sugestões e a paragem normal do BoootSMP. O número de oportunidades varia entre execuções.

## Reprodução

Windows x64, FPC 3.2.2. No CMD, a partir da raiz do projeto, escolher pastas novas. Os resultados originais estão em `build/smp_tt_audit` nas subpastas `d7`, `d8`, `mates` e `d7-no-lmr`. Cada pasta contém o manifesto, os registos UCI por posição, os totais e o executável de diagnóstico. As linhas `info string conflict` guardam o primeiro desacordo de cada trabalhador por pesquisa.

~~~cmd
set "BOOOT_TEST_NET=%CD%\nets\gen01_v00.nnue"
set "BOOOT_TEST_ENGINE=%CD%\build\search_smp\release\booot_atomic.exe"
set "PROBE=Booot-chess-engine\tests\atomic_smp_tt_audit.py"
python "%PROBE%" build\smp_tt_repeat\d7 --verify
python "%PROBE%" build\smp_tt_repeat\d8 --depth 8
python "%PROBE%" build\smp_tt_repeat\mates --depth 6 --mates
python "%PROBE%" build\smp_tt_repeat\d7-no-lmr --no-lmr
set "BOOOT_AUDIT_ENGINE=%CD%\build\smp_tt_repeat\d7\live\bin\booot_atomic.exe"
python Booot-chess-engine\tests\test_smp_tt_audit.py -v
~~~

O próximo ensaio deve restringir a partilha a janelas nulas com um ou dois plies restantes, manter as verificações de contexto e excluir inicialmente scores de mate. Comparar primeiro a correção tática e depois o tempo em condições de memória equivalente, incluindo a tabela partilhada no orçamento. A divisão da raiz continua a ser a referência de desempenho.
