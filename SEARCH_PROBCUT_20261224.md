# ProbCut do Booot em Atomic

24 de dezembro de 2026. **SPRT inconclusivo aos 600 pares. Mantemos `BoootProbCut=off` por defeito.** O checkpoint `checkpoint/pre-booot-probcut-20261224` aponta para `7452703`. A referência anterior continua em `build/search_correction/candidate/booot_atomic.exe`.

## Hipótese e implementação

Se uma captura continuar acima de beta mesmo com uma margem adicional e após duas verificações, o Booot pode poupar o custo de pesquisar o nó à profundidade completa. O risco é que a pesquisa curta deixe escapar uma defesa, em particular uma contraexplosão.

O [ProbCut original](uSearch.pas#L843) e [NextProbCut](uSort.pas#L589) determinam os parâmetros e a ordem das operações. Em [uAtomicSearchAdvanced](uAtomicSearchAdvanced.pas), a experiência mantém o teste depois do null move e antes do IIR. É elegível num nó de janela nula fora de xeque, a partir de D = 5. Como a raiz tem uma pesquisa própria, a primeira oportunidade é na iteração de profundidade 6.

1. Calcular o limiar B = beta + 85. Uma entrada compatível da TT da pesquisa corrente, com profundidade pelo menos D − 3 e score abaixo de B, veta a tentativa.
2. Tentar primeiro a sugestão da TT se estiver entre as capturas legais. Ordenar as restantes com a rotina Atomic. Exigir SEE Atomic pelo menos igual a B menos a avaliação estática. Uma captura que falhe o filtro continua disponível na pesquisa normal.
3. Após fazer a captura e atualizar o acumulador NNUE, testar a quiescência. Se atingir B, confirmar a D − 4, novamente com janela nula. Rejeitar valores de mate em qualquer fase.
4. Se ambos os testes passarem, o modo ativo devolve o score da confirmação e guarda um limite inferior na TT a D − 3, incluindo o meio-lance da captura.

### Proteções Atomic

- Não tentar cortes perto do limite de mate ou da pilha, com menos de duas escolhas legais, reis adjacentes, en passant disponível, promoções, ameaça imediata de explosão de qualquer lado, `Rule50 >= 90` ou material reduzido. Exigem-se pelo menos duas peças além do rei e dos peões de cada lado antes e depois da explosão.
- A [classificação tática](uAtomicSee.pas) exclui resultados terminais, xeques, ameaças de explosão e novas linhas de ataque. Depois da captura, verificar também se o adversário pode explodir o rei. No teste de regressão após `g1f3`, a captura `e5d4` desocupa a coluna d e permite `d1d7` com vitória imediata das brancas.
- As duas pesquisas auxiliares têm estado privado, sem escrita na TT, PV ou históricos da pesquisa principal, sem LMR e sem ProbCut recursivo. Uma explosão remove material de forma irreversível, pelo que a repetição só precisa do histórico posterior à captura. As provas contam para os limites de nós e tempo. A interrupção desfaz a captura e cancela o corte.
- A TT distingue o modo ativo dos modos sem cortes ao nível da tabela. A entrada continua a ocupar 32 bytes. O gerador de dados e a inferência NNUE permanecem iguais.

## Auditoria

Em `audit`, o motor verifica cada corte proposto continuando a pesquisa normal na janela original, com as mesmas heurísticas da referência. Uma falha significa que essa pesquisa ficou abaixo de beta. Em `on`, os cortes alteram a árvore e a TT, pelo que as duas séries podem visitar nós diferentes. A auditoria mede o risco na árvore de referência e não demonstra que o algoritmo é exato.

Com `SearchDiagnostics=true`, a linha `info string probcut` contém tentativas, nós auxiliares, confirmações iniciadas, cortes, verificações, falhas, mates perdidos e vetos da TT. O modo de auditoria inclui a linha `probcut_sample` com o caminho e a captura de uma falha, quando existe.

| Gen01 v00 | Nós off | Nós on | Variação | Cortes verificados em audit | Falhas | Cortes em on |
|---|---:|---:|---:|---:|---:|---:|
| 24 posições gerais, D7 | 3 456 598 | 3 343 991 | −3,26% | 127 | 0 | 326 |
| 24 posições gerais, D8 | 11 129 015 | 10 793 817 | −3,01% | 889 | 0 | 1 609 |
| 64 aberturas Fairy, D7 | 7 549 902 | 7 520 907 | −0,38% | 64 | 0 | 128 |
| 24 mates, D7 | 16 073 251 | 16 073 251 | 0% | 0 | 0 | 0 |

O modo desligado reproduziu as iterações da referência nas posições gerais e nos mates. Em auditoria, os nós adicionais coincidiram com os custos das provas. As variantes publicadas coincidiram com a referência. Os 24 mates mantiveram lance e distância, sem ativar o mecanismo. As 64 aberturas adicionais foram sorteadas sem reposição de `weather-factory/atomic-p4-f12.epd` com a seed 20261224.

Com a opção ligada, mudou um lance nas posições gerais a cada profundidade. A D7, `opening_70` passou de `h3f4` para `f2f3` (+82 para +91 cp). A D8, `game_7_ply_16` passou de `h2h4` para `d2d3` com o mesmo score de −251 cp. Em `game_22` manteve `d3d4` e passou de +687 para +691 cp. Nas 64 aberturas adicionais não mudou o melhor lance.

Em seis pares de medições com ordem alternada após aquecimento, a mediana da variação do tempo por par foi de −6,21% nas 24 posições gerais a D7. Os tempos com a opção desligada variaram entre 4,71 e 5,91 segundos por série, pelo que a medição de tempo é indicativa. Para cada série calculámos a profundidade média nas 24 posições. Com 30 000 nós por posição, a mediana foi de 5,54 em ambos os modos. Com 50 ms por posição, passou de 5,58 para 5,63. Estas medições locais não permitem concluir que houve ganho de Elo.

## Resultado do SPRT de 24 de dezembro de 2026

Em `build/search_probcut/sprt_01`, as duas configurações usaram o executável de `e2ae369` com a Gen01 v00. Apenas `BoootProbCut` variou. O LLR atingiu o máximo de +2,756 após 510 pares e terminou em **+2,274** aos 600 pares. Nenhum dos 20 lotes cruzou os limites de ±2,944. O teste entre 0 e +10 Elo terminou sem decisão. A opção fica disponível para nova validação com aberturas independentes, sem prolongar este teste.

| ProbCut ligado | Vitórias | Empates | Derrotas | Pontos | Pontuação |
|---|---:|---:|---:|---:|---:|
| Brancas | 386 | 70 | 144 | 421/600 | 70,17% |
| Pretas | 161 | 82 | 357 | 202/600 | 33,67% |
| Total | 547 | 152 | 501 | 623/1 200 | 51,92% |

As brancas marcaram 68,25% dos pontos. O ProbCut ganhou 23 pontos face ao controlo com cada cor. O pentanomial `[33, 49, 405, 65, 48]` corresponde a 113 pares ganhos, 405 empatados e 82 perdidos. Dos pares empatados, 386 tiveram uma vitória de cada motor e 19 tiveram dois empates. A pontuação equivale a uma estimativa de +13,32 Elo nesta amostra. A decisão segue os limites do SPRT.

### Primeira decisão fora do livro

Nas 600 aberturas, as brancas começaram a pesquisar com 5 100 ms após oito meios-lances. A última profundidade publicada antes de `bestmove` passou de 7,537 para 7,645 em média. Com ProbCut, o motor chegou mais fundo em 72 aberturas, à mesma profundidade em 520 e menos fundo em oito. Mudou o lance em 25. O tempo médio de `go` a `bestmove` passou de 527,3 para 534,0 ms. Esta comparação cobre apenas a primeira decisão e o tempo consumido também variou.

### Validação do confronto

Os oito hashes do manifesto coincidiram. Os registos confirmaram a rede, as opções UCI e a ausência de falhas de processo ou derrotas por tempo. A reprodução dos PGNs confirmou a legalidade, as aberturas com cores trocadas e a concordância com os resultados dos registos. Um segundo cálculo em precisão decimal reproduziu o LLR de cada lote com erro inferior a 10⁻¹³.

Fairy e python-chess confirmaram os quatro finais com `0000` após explosão do rei preto, nas partidas 5, 25 e 26 do lote 4 e 28 do lote 9. Mantivemos os resultados. Excluir os três pares afetados daria LLR +2,377 e a mesma decisão.

## Verificações e reprodução

Ryzen 5 3600XT, Free Pascal 3.2.2 Win64, `-B -Mdelphi -Rintel -O2`. Uma thread e 16 MiB de hash por motor. Os SHA-256 são os seguintes.

| Ficheiro | SHA-256 |
|---|---|
| `build/search_probcut/candidate/booot_atomic.exe` | `b656fb8fc5a20f0691e0513d3d08c417fc25b3c1bfc32adc3641831d49ddcebb` |
| `nets/gen01_v00.nnue` | `d79ee2299cfe36e4414994c40df470a97da780eaab4e5aa31eb505e2e07af31c` |

O bench manteve 197 326 nós. Passaram os 28 testes Pascal, os 81 testes Python habituais com a v17 e os quatro [testes UCI específicos](tests/test_probcut.py) com a Gen01 v00. Os [testes Pascal](tests/test_deeper_tt.pas) incluem o veto por chave de histórico, o limite inferior na TT, interrupções nas duas fases e as proteções táticas.

Na raiz do workspace, repetir a auditoria e as medições no CMD com saídas novas.

~~~cmd
set "BOOOT_TEST_NET=%CD%\nets\gen01_v00.nnue"
set "ENGINE=build\search_probcut\candidate\booot_atomic.exe"
python Booot-chess-engine\tests\atomic_probcut_audit.py "%ENGINE%" build\search_probcut\d8_repeat.json --depth 8
python Booot-chess-engine\tests\atomic_probcut_audit.py "%ENGINE%" build\search_probcut\epd_repeat.json --epd weather-factory\atomic-p4-f12.epd
python Booot-chess-engine\tests\atomic_mate_probe.py "%ENGINE%" build\search_probcut\d7_repeat --option BoootProbCut --general-depth 7
~~~

O ensaio em `build/search_probcut/smoke` confirmou a configuração do Cute Chess e a rede nos dois lados. Foram cinco vitórias e três derrotas para a opção ativa nas quatro aberturas reservadas. As oito partidas ficam fora do teste de força.

O [SPRT](tests/blast_sprt.py) compara `BoootProbCut=on` com `off` no mesmo executável, a 5+0.1. Usa até 600 pares de `build/search_blast/lichess-604.pgn`, cores trocadas, seis partidas simultâneas e lotes de 30 pares. Hipóteses de 0 e +10 Elo, erros de 5%, limites ±2,944. Sem cruzar um limite, o resultado fica inconclusivo. `BoootTime`, `BoootLMR`, `QuietHistory` e aspiração ficam ligados. `BoootCorrection`, `BoootSingular`, `BoootTTMove` e `BoootIIR` ficam desligados.

~~~cmd
python Booot-chess-engine\tests\blast_sprt.py --option BoootProbCut --concurrency 6 --output build\search_probcut\sprt_02
~~~
