# BlastWin com a Gen01 v00

## Atualização após os testes distribuídos

Em 24 de dezembro, promovemos `BlastWin=true` e `ReversibleTT=true` na
pesquisa Atomic UCI. O checkpoint `checkpoint/pre-blastwin-reversiblett-20261224`
preserva a revisão `6d936dc`. Ambos continuam configuráveis. A pesquisa de
referência e o datagen mantêm as configurações anteriores.

| OpenBench | Diferença em dev | V / D / E | LLR oficial | Estimativa |
|---|---|---|---:|---:|
| [#8](https://booot-bench.duckdns.org/test/8/) | BlastWin | 392 / 356 / 136 | 2,9506 | +14,16 Elo |
| [#9](https://booot-bench.duckdns.org/test/9/) | ReversibleTT com BlastWin em ambos | 1064 / 1001 / 379 | 3,0241 | +8,96 Elo |

O OpenBench aceitou H1 nos dois SPRT pentanomiais de 0 contra +20 nElo.
O segundo terminou 44 partidas depois da triagem manual sugerida de 2400.
Reproduzimos os LLR a partir dos pentanomiais oficiais. Os arquivos incluem
29 e 34 partidas adicionais, respetivamente, sem identificarem exatamente
os pares contabilizados. Os três alertas 0000 do segundo teste correspondem
a explosões do rei preto sem lances legais, confirmadas pelo Fairy.

O novo executável com a Gen01 v00 passou o bench de 197326 nós. Em 24 posições
a D5 foram comparadas as iterações, nós, PV e lance final com a versão anterior
configurada explicitamente, no arranque e depois de alternar ambas as opções.
O próximo ensaio mantém as duas ativas e varia apenas `BoootTTMove`.

## Ensaio inicial antes da promoção

24 de dezembro de 2026 · Referência `3a31d38`, preservada em
`checkpoint/pre-gen01-blast-openbench-20261224`.
O [SPRT com a v17](SEARCH_BLAST_20261221.md) ficou inconclusivo.
Mantemos `BlastWin=false` por defeito. A opção permite terminar a pesquisa do nó
ao encontrar uma captura legal que explode o rei adversário, após as verificações
terminais. As opções `BlastQ` e `BlastLMR` continuam desligadas.

## Perfil local

Gen01 v00, SHA-256 `d79ee2299cfe36e4414994c40df470a97da780eaab4e5aa31eb505e2e07af31c`.
Uma thread, 16 MiB de hash, TT limpa em cada pesquisa, LMR do Booot e
QuietHistory. Mediana do tempo total de 23 posições em cinco rondas com ordem
alternada, após aquecimento. Contadores recolhidos numa passagem separada.

| Profundidade | OFF | ON | Tempo | Nós OFF | Nós ON |
|---|---:|---:|---:|---:|---:|
| 7 | 3448 ms | 3318 ms | −3,77% | 2 603 028 | 2 503 137 |
| 8 | 11080 ms | 10615 ms | −4,19% | 8 246 738 | 8 012 930 |

Em D7, `opening_70` mudou de h3f4 (+82) para f2f3 (+91). Em D8,
`opening_125` e `game_7_ply_16` trocaram de lance com a mesma pontuação.
Em `game_35`, c8b8 passou de −1120 para −1091. Ao repetir essas quatro
pesquisas sem LMR, lance e pontuação finais coincidiram entre OFF e ON em
todos os casos. Com reduções, a ordem de exploração pode afetar o resultado.

Nos 25 controlos táticos a D5 sem LMR, coincidiram os lances e pontuações
finais. Os nós passaram de 619 764 para 322 775. Os testes de defesa de
`BlastQ` verificam separadamente f7f6 com a v17 e f7f5 com a Gen01 após
1.Nf3 a6 2.Ng5. Nenhum destes ensaios mede Elo.

## Compilação pública para partidas

No cliente público, a rede chega na variável de compilação `EVALFILE`.
O gerador verifica tamanho, preenchimento Bullet e prefixo do SHA-256
quando o nome é um ID hexadecimal de oito caracteres. A compilação falha se
faltar o ficheiro. O peso incorporado é usado no arranque e ao repor
`EvalFile <internal>`. O alvo DATAGEN conserva a seleção da rede em execução.
O bench de 197326 nós usa perft e por si só não identifica os pesos.

Em Windows, FPC 3.2.2, a rede incorporada reproduziu as iterações, nós,
PV e lances da rede externa em 24 posições a D5 com a opção nos dois estados.
As oito partidas locais com o cliente e cutechess-ob foram reproduzidas em
python-chess Atomic, quatro pares com cores invertidas. Os testes DATAGEN
passaram após recompilar no mesmo diretório.

O primeiro teste remoto fica limitado a uma experiência de integração com
alvo de 24 partidas, 12 000 nós por lance e `ATOMICDB_1102_val.epd`.
Verificar os dois workers, o bench, a rede, os pares e os PGN antes de
decidir sobre um SPRT cronometrado separado. Manter estes PGN fora do treino.

## Repetir em CMD na raiz do workspace

Usar pastas novas. Os resultados originais estão em `build/blast_gen01`.

~~~cmd
set "BOOOT_TEST_NET=%CD%\nets\gen01_v00.nnue"
set "BOOOT_TEST_ENGINE=%CD%\build\search_shared\candidate\booot_atomic.exe"
set "BOOOT_PLAY_ENGINE=%CD%\build\blast_gen01\play2\booot_play.exe"
python Booot-chess-engine\tests\test_openbench_play.py -v
python Booot-chess-engine\tests\atomic_blast_gen01.py "%BOOOT_TEST_ENGINE%" build\blast_repeat\d7
python Booot-chess-engine\tests\atomic_blast_gen01.py "%BOOOT_TEST_ENGINE%" build\blast_repeat\d8 --depth 8
~~~
