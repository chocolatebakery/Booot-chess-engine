# Distribuição dos lances da raiz por custo

24 de dezembro de 2026. **Manter `BoootRootBalance=false` e `BoootWorkerPool=false`.** O checkpoint `checkpoint/pre-root-balance-20261224` aponta para `cf20b44`. O executável anterior continua em `build/search_pool/candidate/booot_atomic.exe`.

## Hipótese

Em [ExecuteParallel](uAtomicUci.pas), o coordenador pesquisa o primeiro lance em série e distribui os restantes por grupos. Todos têm de terminar para publicar a nova variante principal. A [medição anterior](SEARCH_WORKER_POOL_20261224.md) mostrou que o intervalo entre o primeiro e o último grupo a concluir continuava elevado mesmo reutilizando trabalhadores. A hipótese era que o número de nós por lance na última iteração permitiria reduzir esse intervalo.

Esta é uma experiência própria da divisão da raiz em Atomic. O [Booot original](uSearch.pas#L292) usa outra organização, com iterações independentes e TT global. A experiência mantém os grupos com TT e históricos privados, o primeiro lance em série e a ordenação de cada grupo.

## Algoritmo

1. Cada tarefa conta os nós por lance em [AtomicAdvancedSearch](uAtomicSearchAdvanced.pas), incluindo a segunda pesquisa PVS quando há melhoria de alpha. O custo é identificado pela codificação completa do lance, incluindo a peça da promoção.
2. O coordenador espera por todas as tarefas. Só uma iteração completa pode fornecer a próxima estimativa. Uma interrupção não substitui a última PV publicada. Os custos duram apenas um comando `go`.
3. O [distribuidor](uAtomicRootBalance.pas) conserva a rotação habitual até D5. A partir de D6, se o primeiro lance mudou ou faltam dados, volta à rotação. O primeiro lance é pesquisado com uma janela diferente, por isso o seu custo não entra na previsão da fase paralela.
4. Com o primeiro lance estável, parte dos grupos anteriores. Se a carga prevista do grupo mais pesado for pelo menos o dobro da do mais leve, avalia a transferência de um único lance entre eles. Protege o lance mais caro, escolhe a transferência que mais aproxima as duas cargas e exige uma redução prevista de pelo menos 10% do máximo desse par. Os limiares são experimentais. Manter um lance no grupo pesado impede que a transferência crie um grupo vazio.

O modo de referência, uma thread e raízes com menos de dois grupos não usam o distribuidor. O filtro `searchmoves` precede a distribuição. Não se alteraram as regras de Atomic, a rede ou os parâmetros de pesquisa. Trocar um lance de grupo pode mudar a ordem e a informação disponível na TT.

## Ensaios exploratórios

Mantivemos as cópias locais em `build/search_balance`, com as fontes e os registos de cada versão. A D8 com seis threads e reutilização, a rotação visitou 10 201 386 nós. A distribuição de todos os lances por ordem decrescente de custo para o grupo de menor carga (`candidate`) visitou 12 722 051. O segundo ensaio (`stable`) preservou os grupos e transferiu no máximo um lance por profundidade, mas permitiu mudanças logo a D2 e trocou o primeiro lance quando a PV mudou. Visitou 11 085 508 nós. A versão com as proteções acima (`release`) visitou 10 435 223. As medições usam os mesmos casos, pelo que a comparação entre protótipos é exploratória.

## Comparação das quatro configurações

| Amostra | Rotação | Só reutilização | Só redistribuição | Ambas | Ambas vs. rotação |
|---|---:|---:|---:|---:|---:|
| 23 posições gerais a D7 | 2 856 ms | 2 822 ms | 2 913 ms | 2 810 ms | −1,61% |
| 23 posições gerais a D8 | 7 764 ms | 7 787 ms | 8 248 ms | 8 072 ms | +3,97% |
| 32 aberturas Fairy a D7 | 5 401 ms | 5 125 ms | 5 540 ms | 5 370 ms | −0,58% |

O livro `weather-factory/atomic-p4-f12.epd` forneceu uma segunda amostra sem reposição, com a seed 20261225. Os ficheiros das três séries ficaram em `build/search_balance/d7`, `d8` e `book`. A reutilização dos trabalhadores conservou a árvore para cada tipo de distribuição. A distribuição desligada reproduziu as iterações de `cf20b44` a D7 e D8 com e sem reutilização.

| Amostra | Transferências | Nós com rotação | Nós com redistribuição | Fração do maior grupo antes → depois |
|---|---:|---:|---:|---:|
| Geral a D7 | 9 | 3 399 704 | 3 399 181 | 31,06% → 31,19% |
| Geral a D8 | 19 | 10 201 386 | 10 435 223 | 28,35% → 29,40% |
| Fairy a D7 | 9 | 6 241 976 | 6 342 993 | 35,80% → 35,91% |

Os tempos têm poucas repetições, mas o desequilíbrio medido em nós aumentou nas três séries. O custo de um lance pode mudar quando muda de grupo, de ordem ou de janela. A medição não separa estes efeitos. **Encerramos a experiência sem SPRT.** A próxima experiência estrutural deve comparar a divisão da raiz com iterações independentes inspiradas no Booot original. Antes de partilhar scores, testar sugestões de lance com validação legal e publicação sincronizada.

## Validação

Nas posições gerais, as duas distribuições coincidiram no lance e no score finais. No livro houve uma diferença em 32 aberturas. Na posição de índice 3225, a D7, a rotação escolheu `g1f3` (+71 cp) e a redistribuição `g2g3` (+51 cp). Ambas escolheram `g1f3` (+71 cp) a D8 e divergiram novamente a D9. Sem LMR, a D7, todas escolheram `g1f3` (+57 cp), mas nessa execução a opção não transferiu lances. Por isso verificámos também `opening_26`, `opening_41` e `game_1_ply_16` sem LMR, com transferências reais. Os scores coincidiram em todas as iterações até D7.

O [teste Pascal](tests/test_root_balance.pas) verificou custos com repetições de PVS, interrupção, grupos vazios, empates de custo e 64 grupos. Passaram 42 testes Python, incluindo os de [distribuição da raiz](tests/test_root_balance.py), promoções, mates, TT persistente, cancelamento e limite global de nós. O bench manteve 197 326 nós. A validação foi feita em Windows.

## Reprodução

Ryzen 5 3600XT, Windows x64, Free Pascal 3.2.2, Gen01 v00, seis threads, 16 MiB de hash total, `PersistentTT=false`, `BoootProbCut=off`. O executável é `build/search_balance/release/booot_atomic.exe`, SHA-256 `49361717cde5a705a89c7c63b8c1e40658b9422e9db062a0f48bc203594a8052`. Os manifestos incluem o identificador da rede e as posições completas.

O [ensaio](tests/atomic_balance_probe.py) usa duas rondas em ordem inversa após aquecimento. Cada tempo é a mediana das somas de tempo de `go` a `bestmove` de cada ronda. A terceira passagem com diagnósticos serve para verificar a pesquisa e medir a carga, ficando fora dos tempos. A linha UCI `info string rootbalance` regista iterações completas com amostras, planos usados, transferências, nós paralelos e soma dos máximos por iteração. A fração do maior grupo é `largest / groups`, sem os nós do lance em série.

Na raiz do projeto, no CMD, escolher diretórios de saída novos.

~~~cmd
set "BOOOT_TEST_NET=%CD%\nets\gen01_v00.nnue"
set "BOOOT_TEST_ENGINE=%CD%\build\search_balance\release\booot_atomic.exe"
python Booot-chess-engine\tests\test_root_balance.py -v
python Booot-chess-engine\tests\atomic_balance_probe.py "%BOOOT_TEST_ENGINE%" build\search_balance\repeat7
python Booot-chess-engine\tests\atomic_balance_probe.py "%BOOOT_TEST_ENGINE%" build\search_balance\repeat8 --depth 8
python Booot-chess-engine\tests\atomic_balance_probe.py "%BOOOT_TEST_ENGINE%" build\search_balance\repeat_book --epd weather-factory\atomic-p4-f12.epd
~~~
