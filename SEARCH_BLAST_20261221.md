# Etapa 3 · Ameaças de explosão

21 de dezembro de 2026 · Referência `53f35f9` preservada em `checkpoint/pre-blast-20261221`. O binário de jogo anterior é o da [etapa 2](SEARCH_COST_20261221.md).

**Decisão** — Manter as três opções desligadas por defeito. O SPRT de `BlastWin` terminou inconclusivo. Reavaliar com a próxima rede própria. A [TT-2](SEARCH_TT_20261221.md) é a próxima candidata a confronto separado.

## Confronto de BlastWin com a v17

Em 600 pares, `BlastWin=true` obteve **544 vitórias, 128 empates e 528 derrotas**, ou 50,67%. De brancas fez 345 V, 72 E e 183 D. De pretas fez 199 V, 56 E e 345 D. As brancas somaram 62,83% no conjunto das partidas. Cada abertura foi jogada pelas duas configurações com cores invertidas.

Pentanomial por pontos do lado ON, de 0 a 2 em passos de 0,5, igual a `[44, 47, 407, 53, 49]`. O SPRT logístico tinha H0 de 0 e H1 de +10 Elo, erros de 5%, verificação a cada lote de 30 pares e teto de 600 pares. O LLR final de −0,092 ficou entre −2,944 e +2,944. A estimativa descritiva é +4,6 Elo, com intervalo de 95% aproximado de −7,7 a +17,0 pela variância dos pares. Não houve decisão estatística.

Cute Chess local, 6 partidas simultâneas a `5+0.1`, 1 thread e 16 MiB de hash por motor. Ambos usaram o executável `37262d9`, a v17 `04B2F8D9`, pesquisa Atomic, LMR do Booot e QuietHistory. Killers, BlastLMR e BlastQ ficaram desligados. Os logs confirmam as opções e a rede. As 1 200 partidas foram reproduzidas e os resultados dos PGN conferidos com os logs.

As aberturas vieram do [arquivo público Atomic do Lichess de janeiro de 2016](https://database.lichess.org/atomic/lichess_db_atomic_rated_2016-01.pgn.zst). O extrator escolhe 604 posições distintas após oito meios-lances, ratings de pelo menos 1800 de ambos os lados, término normal, sem título BOT declarado, xeque direto ou captura explosiva vencedora no fim do prefixo. Só as primeiras 600 entraram no teste. As restantes quatro serviram para verificação prévia. Estes PGN ficam fora do treino.

### Divergência do Cute Chess

O lote 5 parou na validação da partida 33. O Cute Chess declarou `d3h7` ilegal em `r1b1k1nr/pppp1ppp/2n1p3/2b1P3/5q2/3B1N2/PPPP1PPP/RNBQ1K1R w kq - 3 6`. Fairy e python-chess concordaram nas 31 jogadas legais, incluindo `d3h7`, e nas respostas legais após cada alternativa. Todas permitem uma explosão imediata do rei branco. Para `d3h7` a resposta é `c5f2`. O resultado original de 0–1 foi preservado. Na partida 34 as pretas também ganharam, pelo que o par valeu um ponto a cada configuração. Nenhum par foi substituído. Não houve casos `0000`.

A regra de verificação desta divergência foi introduzida após o incidente. Os manifestos original e revisto estão em `build/search_blast/sprt_01`, juntamente com os logs, PGN e `result.json`. Só mudou o verificador. A retoma revalidou os lotes anteriores e manteve todos os parâmetros. Os quatro casos de regressão estão em `tests/test_blast_sprt.py`.

### Reproduzir o confronto

Com o arquivo descomprimido em `build/search_blast`, o extrator usa a semente 20261221 e produz o livro de SHA-256 `d4bdc7ff74ec58bff06ddf6d541e62990d9daf98152c4b574e4fbf1c4305f256`. Executar a primeira linha apenas se o livro ainda não existir. O runner depende do modelo pentanomial e do verificador em `weather-factory`, do Fairy local, da v17 e do executável original desta etapa. Usar `--resume` apenas para retomar uma pasta existente após um lote completo.

```powershell
python Booot-chess-engine/tests/blast_openings.py build/search_blast/lichess_db_atomic_rated_2016-01.pgn build/search_blast/lichess-604.pgn
python Booot-chess-engine/tests/blast_sprt.py --output build/search_blast/sprt_repeat --concurrency 6
```

## Semântica

- `AtomicInCheck` continua a representar xeque direto. Em `uAtomicBlast.pas`, uma ameaça é uma captura que pode explodir o rei adversário e deixar o próprio rei no tabuleiro. A classificação tática é independente de relógios e repetições. A pesquisa resolve primeiro os terminais.
- `AtomicHasWinningCapture` procura alvos adversários adjacentes ao rei adversário e fora do alcance da explosão do próprio rei. Um atacante que deixe o seu rei sob ataque direto pode ganhar se a explosão acabar imediatamente a partida. A captura en passant usa a casa de destino vazia como centro. A função devolve um lance testemunha. Na pesquisa, `AtomicWinningCaptureInList` reutiliza as capturas já validadas e mantém a ordem e a promoção exata permitida pela raiz.
- `AtomicUnderBlastThreat` testa a hipótese de o adversário poder jogar agora, mantendo a colocação das peças. Não transfere o direito en passant, não joga um lance nulo e não altera as chaves nem o histórico.
- `AtomicCreatesBlastThreat` exige a transição de nenhuma vitória imediata para pelo menos uma oportunidade de explosão do mesmo jogador após o lance. `AtomicResolvesBlastThreat` exige uma ameaça anterior e eliminações de todas as vitórias imediatas adversárias, incluindo a defesa por vitória própria. Os dois auxiliares recebem lances legais. Na pesquisa, o LMR aproveita o tabuleiro já atualizado.

## Experiências UCI

| Opção | Comportamento |
|---|---|
| `BlastWin` | Após resolver terminais e aplicar `searchmoves`, devolve a captura vencedora com mate em um. Nos nós internos usa a distância desde a raiz. A PV termina na explosão. Um acerto imediato na raiz visita zero filhos. |
| `BlastLMR` | Protege de redução apenas os silenciosos que criam uma ameaça e que receberiam redução positiva após os critérios normais do Booot. |
| `BlastQ` | Na quiescence reconhece vitórias imediatas. Se estiver ameaçado fora de xeque, suspende o stand pat e pesquisa todas as respostas legais durante um turno defensivo por caminho. As respostas podem incluir um empate ou uma vitória própria. As evasões de xeque continuam disponíveis. |

`SearchDiagnostics=true` mostra os contadores cumulativos por pesquisa em `info string blast`. Cada tarefa incrementa os seus próprios contadores. A TT verifica a combinação de opções antes de reutilizar scores. A métrica `wins` conta atalhos de pesquisa, incluindo repetições de uma posição, e não partidas ganhas.

## Validação

O oráculo em `tests/test_atomic_blast.pas` executa capturas da lista legal e restaura o tabuleiro. Para testar o adversário usa uma cópia com a vez trocada e o en passant cancelado. A comparação incluiu 13 592 posições, das quais 177 vieram de duas partidas locais da etapa 1. Houve 2 390 posições com vitória imediata, 2 486 com ameaça adversária e 13 409 transições verificadas. Não houve divergências. Na mesma amostra cíclica de 1 024 posições, o oráculo demorou 203 ms para 65 536 consultas e os bitboards demoraram 297 ms para 4 194 304 consultas. Isto mede apenas o detetor.

| Sequência | Verificação com v17 |
|---|---|
| `g1f3 a7a6 f3g5` | Ameaça sem xeque. A depth 1, forçando `f3g5` a partir da posição anterior, a PV de `BlastWin` termina em `f3g5`. Com `BlastQ` inclui a resposta `f7f6`. |
| `g1f3 a7a6 f3g5 a6a5` | `g5f7` dá mate em um. Os peões em e7 e g7 sobrevivem. Forçar `a6a5` no lance anterior dá mate em −1 e a PV `a6a5 g5f7`. |
| `g1f3 a7a6 f3g5 f7f6` | A captura em f7 desaparece. O teste não pressupõe igualdade de avaliação. |

Passaram 22 programas Pascal e 73 testes Python. Dois testes históricos de Killers e QuietHistory ficaram sem os executáveis antigos específicos. Perft inicial a depth 4 de 197 326 nós. Cobertos reis adjacentes, explosão simultânea dos reis, peça removida que abre uma linha, contra-ataque vencedor, captura em xeque, promoção restrita a cavalo, en passant, repetição, regra dos 50 lances, interrupções e pesquisa paralela. Com as opções desligadas, as 24 posições mantiveram profundidade, nós, score e PV da etapa 2 em todas as iterações até à 5.

### Roque em separado

Na FEN `7r/pp6/3p4/8/2P1R1b1/8/PP1k4/R3K3 w Q - 11 28`, Booot, Fairy e python-chess 1.9.1 incluem `e1c1`. O perft de Booot e Fairy deu 22 e 682 aos dois primeiros níveis. O Cute Chess local recebeu a FEN exata por PGN e declarou o lance ilegal quando um cliente de teste o enviou. Ver `build/search_blast/arbiter/comparison.json` e `castle_pgn.log`. A causa interna no árbitro não foi investigada.

## Medições

Win64, Ryzen 5 3600XT, FPC 3.2.2, `-B -Mdelphi -Rintel -O2`, uma thread, Hash 16 MiB, rede v17, processo e TT novos por posição. A amostra de 24 posições é a da etapa 2. A coluna de defesas conta nós com extensão. Para isolar o turno defensivo comparar `Win+Q` com `Win`.

| Depth | Opções | Nós | Qnodes | Ameaças entre candidatos a LMR | Defesas |
|---:|---|---:|---:|---:|---:|
| 5 | Desligadas | 403 274 | 329 897 | 351 / 10 738 | 0 |
| 5 | Win | 385 790 | 313 645 | 353 / 10 735 | 0 |
| 5 | LMR | 412 203 | 338 220 | 354 / 10 755 | 0 |
| 5 | Win+Q | 552 788 | 479 085 | 392 / 10 850 | 11 577 |
| 6 | Desligadas | 1 455 854 | 1 112 006 | 1 530 / 52 471 | 0 |
| 6 | Win | 1 378 728 | 1 044 786 | 1 533 / 52 081 | 0 |
| 6 | LMR | 1 487 774 | 1 137 620 | 1 504 / 52 649 | 0 |
| 6 | Win+Q | 1 771 492 | 1 430 896 | 1 874 / 54 874 | 30 896 |

Na profundidade 6, `BlastWin` reduziu os nós em 5,30% e manteve os 24 melhores lances. Os primeiros desvios de score ocorreram nessa profundidade em `opening_125` (+163 → +143) e `game_8_ply_16` (+353 → +359). Sem LMR, todas as iterações das 24 posições deram o mesmo score e lance com e sem o atalho. Isto sugere interação com a pesquisa seletiva. Não prova que um score seja melhor.

Com as opções desligadas, 2,92% dos lances reduzidos criavam uma nova ameaça. A proteção `BlastLMR` aumentou os nós em 2,19% e mudou dois melhores lances. A extensão de `BlastQ` aumentou os qnodes em 36,96% face a `BlastWin` e em 52,75% na profundidade 5. Em `opening_26` já muda o score na primeira iteração. As diferenças por posição estão nos ficheiros `summary.json`.

Sem diagnóstico, em sete pares alternados após aquecimento, a candidata com tudo desligado variou +1,30% e +1,19% em tempo contra a etapa 2 na inicial a depth 8 e na partida após 65 meios-lances a depth 9. Contra a própria candidata desligada, `BlastWin` variou −6,75% e +0,10%, `BlastLMR` +9,55% e −0,14%, e `BlastWin` com `BlastQ` −7,19% e −5,59%. As árvores podem mudar. Estes dois ensaios de tempo não medem Elo.

## Repetir

PowerShell a partir do workspace, com python-chess e a v17. Cada pasta de saída é nova.

```powershell
$p = 'Booot-chess-engine/tests'
$env:BOOOT_TEST_ENGINE = (Resolve-Path build/search_blast/candidate/booot_atomic.exe).Path
$env:BOOOT_TEST_NET = (Resolve-Path build/atomic_grouped_tt/gen00_v17.nnue).Path
$r = 'build/search_blast/repeat-' + (Get-Date -Format yyyyMMdd-HHmmss)
python "$p/test_atomic_blast.py" -v
python "$p/atomic_blast_profile.py" $env:BOOOT_TEST_ENGINE "$r/depth5" --depth 5
python "$p/atomic_blast_profile.py" $env:BOOOT_TEST_ENGINE "$r/depth6" --depth 6
python "$p/atomic_blast_profile.py" $env:BOOOT_TEST_ENGINE "$r/control" --depth 6 --no-lmr
Get-Content build/search_blast/checks/games.fen | build/search_blast/checks/blast.exe replay
```

O executável de jogo está em `build/search_blast/candidate/booot_atomic.exe`, SHA-256 `ec1e579a973571e9c2b024078e0dcb247fcc21a87e45db60cf569c7717a67a0f`. Usar o caminho absoluto da v17 no Cute Chess. Os artefactos locais estão em `build/search_blast`, incluindo `checks`, `validation`, `equivalence`, `pairs`, `timing`, `depth5`, `depth6` e `control`. A referência permanece em `build/search_cost/staged/booot_atomic.exe`.
