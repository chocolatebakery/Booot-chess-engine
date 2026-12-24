# Histórico de correção do Booot em Atomic

24 de dezembro de 2026. **Manter `BoootCorrection=off`.** O SPRT com a Gen01 v00 aceitou H0 após 150 pares. A implementação experimental fica disponível nos três modos. O checkpoint `checkpoint/pre-booot-correction-20261224` aponta para `6995702`. O executável anterior continua em `build/search_singular/candidate/booot_atomic.exe`.

## Rede de referência

Em `weather-factory/gen01_v00_vs_gen00_v17_01`, a Gen01 v00 fez 117 vitórias, um empate e duas derrotas (97,92%) contra a v17. Ganhou as 60 partidas de brancas e fez 57 vitórias, um empate e duas derrotas de pretas. O pentanomial foi `[0, 0, 2, 1, 57]`. O SPRT de 0 contra +20 Elo aceitou H1 com LLR +3,355. As 60 aberturas vieram de `atomic-p4-f12.epd`, a 5+0.1. Os hashes dos ficheiros coincidiram e os PGNs foram reproduzidos. As partidas terminaram por explosão, mate ou repetição.

Esta comparação justifica mudar a rede nos testes de pesquisa seguintes. No confronto de correção, os dois lados usaram a mesma Gen01 v00. As experiências anteriores continuam associadas à v17.

## Adaptação

O [ScaleEval original](uSearch.pas#L254) soma três termos à avaliação. A [versão Atomic](uAtomicCorrection.pas) reutiliza `TCorrHist`, `CorrSize`, `CorrDiv`, `CorrLimit` e `CellGravity` de [uSort](uSort.pas). Usa os 15 bits baixos das chaves incrementais dos peões e das peças não peão de cada cor, com tabelas separadas pelo lado a jogar. As divisões inteiras são independentes.

~~~text
correção = (32 × peões) div 512
         + (40 × peças brancas) div 512
         + (40 × peças pretas) div 512
bónus    = limitar((resultado − avaliação estática) × profundidade div 10, −128, +128)
~~~

- O modo `on` ajusta a avaliação estática da pesquisa principal e o stand pat da quiescência. O efeito máximo é de 112 centipeões. Mantém-se a saturação abaixo dos valores de mate. A rede e a avaliação UCI direta ficam intactas. A escala de `Rule50` do original constituiria outra experiência.
- A atualização ocorre depois de uma pesquisa principal concluída, fora de xeque, com melhor lance silencioso. Exclui capturas, promoções, mates e nós sem lance pesquisado. Um limite inferior só permite subir a avaliação e um limite superior só permite descê-la. A quiescência consulta as tabelas sem as atualizar.
- Uma explosão imediata disponível para qualquer dos lados ou `Rule50 >= 90` impede aplicar e atualizar a correção. Os testes de resultado terminal continuam a preceder a avaliação. As árvores auxiliares de null move e exclusão singular ficam isoladas.
- Cada trabalhador mantém 384 KiB de tabelas durante as iterações e tentativas de aspiração de um `go`. Um novo `go` começa com tabelas vazias. Com a correção ativa, a TT persistente pode ordenar por lances anteriores, mas só aceita scores da pesquisa corrente. A entrada da TT mantém o tamanho original.
- Em `audit`, o motor aprende a partir da avaliação sem correção e conta os ajustes possíveis. Em `off`, não aloca tabelas de correção. Com `SearchDiagnostics=true`, a linha `info string correction` apresenta `updates`, `hits` e `abs_sum` (soma dos valores absolutos das correções não nulas).

## Verificações e medições

Ryzen 5 3600XT, Free Pascal 3.2.2 Win64, `-B -Mdelphi -Rintel -O2`. A pesquisa usa uma thread e 16 MiB de hash por motor. Os SHA-256 são os seguintes.

| Ficheiro | SHA-256 |
|---|---|
| `build/search_correction/candidate/booot_atomic.exe` | `b54b5da22fe94003f5e92204b9f0cf7572040e0aa58c6d967fa3af19bc49a60c` |
| `nets/gen01_v00.nnue` | `d79ee2299cfe36e4414994c40df470a97da780eaab4e5aa31eb505e2e07af31c` |

O bench manteve 197 326 nós. Passaram 28 testes Pascal e 77 testes Python da suite habitual com a v17. Os quatro testes UCI de correção passaram também com a Gen01 v00, incluindo quatro threads, TT persistente, paragem e limites de nós.

À profundidade 7, `off` e `audit` reproduziram os scores, os nós e as variantes principais do executável anterior nas 24 posições gerais e nos 24 mates. Os ficheiros `general-*.json` e `mates-*.json` estão em `build/search_correction`.

| Série com Gen01 v00 | Off | On |
|---|---:|---:|
| Nós nas 24 posições gerais a profundidade 7 | 3 456 598 | 3 499 182 |
| Nós nos 24 mates a profundidade 7 | 16 073 251 | 16 123 801 |
| Nós nas 24 posições gerais a profundidade 6 | 1 082 493 | 1 029 592 |
| Tempo mediano a profundidade 6 | 1 487 ms | 1 713 ms |
| Profundidade média com 30 000 nós por posição | 5,54 | 5,54 |
| Mediana da profundidade média com 50 ms por posição | 5,67 | 5,54 |

À profundidade 7, o modo ativo fez 51 055 atualizações nas posições gerais. As 2 369 480 correções não nulas tiveram magnitude média de 19,0 centipeões. Mudou o lance em `opening_26` (g1f3 para f1b5), `opening_41` (b1a3 para g1h3) e `game_22` (f1e2 para d3d4). Conservou os lances e distâncias nos 24 mates.

Os tempos em `build/search_correction/d6` usam seis pares alternados depois do aquecimento. A mediana das diferenças relativas foi +15,57% a profundidade 6 e +14,46% com 30 000 nós. Parte da série coincidiu com testes de regressão na mesma máquina. Estes tempos são indicativos. O ensaio de protocolo em `build/search_correction/smoke` terminou com três vitórias, um empate e quatro derrotas da opção ativa nas quatro aberturas reservadas. Fica fora do SPRT.

## Resultado do SPRT de 24 de dezembro de 2026

O confronto em `build/search_correction/sprt_01` usou o executável do commit `1d7cc0e` nas duas configurações. Apenas `BoootCorrection` variou. O LLR acumulado dos cinco lotes de 30 pares foi −0,876, −1,751, −2,627, −2,439 e **−2,977**. No quinto lote cruzou o limite inferior de −2,944. O SPRT favoreceu H0 de 0 face a H1 de +10 Elo.

| BoootCorrection ligado | Vitórias | Empates | Derrotas | Pontuação |
|---|---:|---:|---:|---:|
| Brancas | 90 | 23 | 37 | 67,67% |
| Pretas | 26 | 16 | 108 | 22,67% |
| Total | 116 | 39 | 145 | 45,17% |

As brancas marcaram 72,50% no conjunto das 300 partidas. Cada motor jogou uma vez de cada cor na mesma abertura. O pentanomial `[9, 24, 108, 5, 4]` corresponde a 9 pares ganhos pela opção ligada, 108 empatados e 33 perdidos. Dos 108 pares empatados, 103 tiveram uma vitória de cada motor e cinco tiveram dois empates. Os 135,5 pontos em 300 partidas correspondem a −33,69 Elo observados. A paragem sequencial limita a precisão dessa estimativa.

### Primeira decisão fora do livro

Nas 150 aberturas, as brancas começaram com 5 100 ms após oito meios-lances. A última profundidade publicada antes de `bestmove` teve média de 7,43 com a correção e 7,52 sem ela. A opção ligada chegou mais fundo em 9 aberturas, à mesma profundidade em 119 e menos fundo em 22. Escolheu outro lance em 20. O tempo médio entre `go` e `bestmove` passou de 523,8 para 573,4 ms. Estes dados cobrem apenas a primeira decisão e não isolam o efeito do tempo do efeito da avaliação.

### Validação

Os oito hashes do manifesto coincidiram. Os logs confirmaram a rede e as opções UCI. A reprodução dos PGNs confirmou os lances legais, as cores trocadas, as aberturas e os resultados das 300 partidas. Houve 135 mates, 126 explosões, 30 empates por repetição e nove pela regra dos 50 lances. Não houve derrotas por tempo nem falhas de processo. Um cálculo independente de alta precisão reproduziu o LLR dos cinco lotes.

Nas partidas 25 e 26 do lote 4, o Cute Chess registou `0000` depois da explosão do rei preto na mesma posição. Fairy e python-chess confirmaram o resultado de 1–0. O par valeu um ponto a cada motor. Mantivemos o par e confirmámos que excluí-lo daria LLR −2,956, ainda abaixo do limite de H0.

## Reprodução no CMD

Na raiz do workspace, para repetir as medições com um diretório novo, executar

~~~cmd
set "BOOOT_TEST_NET=%CD%\nets\gen01_v00.nnue"
python Booot-chess-engine\tests\atomic_mate_probe.py build\search_correction\candidate\booot_atomic.exe build\search_correction\d6_repeat --option BoootCorrection --general-depth 6
~~~

O [SPRT](tests/blast_sprt.py) usa até 600 aberturas de `build/search_blast/lichess-604.pgn`, cores trocadas, 5+0.1, seis partidas simultâneas e lotes de 30 pares. Compara 0 com +10 Elo, com erros de 5%. Sem cruzar ±2,944 até 600 pares, o resultado fica inconclusivo. `BoootTime`, `BoootLMR`, `QuietHistory` e aspiração ficam ligados. `BoootSingular`, `BoootTTMove` e `BoootIIR` ficam desligados. Para repetir, usar uma pasta nova.

~~~cmd
python Booot-chess-engine\tests\blast_sprt.py --option BoootCorrection --concurrency 6 --output build\search_correction\sprt_02
~~~
