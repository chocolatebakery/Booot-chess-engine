# Partilha de scores nos últimos dois plies

24 de dezembro de 2026. **Manter a divisão da raiz por defeito.** A opção experimental `BoootSharedTT` reduziu o tempo do [BoootSMP](SEARCH_SMP_20261224.md) em 31,5% a D8. A divisão atual da raiz ainda chegou a essa profundidade em menos tempo. A força em partidas continua por medir.

## Resultados com a Gen01 v00

| Pesquisa com seis threads | D7 | D8 | Nós a D8 | Profundidade média em 150 ms |
|---|---:|---:|---:|---:|
| Divisão da raiz | 2,566 s | 7,197 s | 10 201 386 | 7,30 |
| BoootSMP | 4,695 s | 14,431 s | 48 931 094 | 6,85 |
| BoootSMP com BoootSharedTT | 2,916 s | 9,889 s | 33 137 172 | 7,26 |

O [ensaio](tests/atomic_smp_probe.py) usou 23 posições gerais, excluindo `game_44` por paragem antecipada de mate, 16 MiB de Hash, `PersistentTT=false` e `BoootProbCut=off`. Após aquecimento, executámos duas rondas em ordem inversa sem diagnósticos. Os tempos são a mediana das somas por ronda de `go` a `bestmove`. A média com relógio inclui as 46 pesquisas por modo. Os nós incluem trabalho interrompido e provêm de uma terceira passagem com diagnósticos.

Registámos 600 878 cortes externos em 2 093 588 consultas a D7 e 1 552 790 em 7 564 712 consultas a D8. Com 150 ms, a diferença média entre a divisão atual e a nova opção foi de apenas 0,04 plies. As duas rondas e esta amostra pequena não permitem concluir que os modos tenham força equivalente. Não iniciámos um SPRT.

## Implementação

O Booot original usa uma TT global. A [auditoria](SEARCH_SMP_TT_AUDIT_20261224.md) encontrou desacordos a partir de três plies restantes. Por isso preservámos as tabelas privadas e acrescentámos uma tabela comum de scores limitada a um ou dois plies. A opção depende de `BoootSMP=true`, pesquisa Atomic avançada, rede carregada e pelo menos dois trabalhadores. As correções de avaliação ativas desabilitam a partilha porque cada trabalhador aprende as suas.

Em [uAtomicSearchAdvanced](uAtomicSearchAdvanced.pas), a posição tem de passar pelos testes de resultado terminal e pela consulta privada antes de poder usar um score externo. Só aceitamos janelas nulas, profundidade exatamente igual, autor diferente, chave completa, rede, histórico de repetição e restantes condições de `CompatibleScore`, incluindo o mesmo relógio de meios-lances abaixo de 90. A publicação rejeita scores na banda de mate de qualquer sinal. Um limite inferior tem de alcançar beta e um superior tem de ficar em alfa ou abaixo. As verificações isoladas de null move, singular e ProbCut continuam sem acesso à tabela comum.

A entrada ocupa 32 bytes. O campo de lance identifica o autor na cópia partilhada. A ordenação continua a usar as sugestões de lances separadas. A leitura e a escrita protegem o registo completo com um de 256 bloqueios. Se o bloqueio estiver ocupado, a consulta falha ou a escrita é omitida imediatamente.

O [coordenador](uAtomicUci.pas) reserva um oitavo do orçamento de Hash para a parte comum. As capacidades são arredondadas para baixo a potências de dois. Com seis trabalhadores e 16 MiB, a versão experimental usou 12 MiB privados e 2 MiB partilhados. Quando só houve cinco trabalhadores, usou 10 MiB privados e 2 MiB partilhados. O limite é o mesmo nos três modos. As capacidades efetivas podem variar. Os metadados de sincronização e as sugestões de lances ficam fora do orçamento das entradas, como no BoootSMP anterior.

A tabela partilhada nasce em cada `go` e é libertada depois da junção dos auxiliares, mesmo com `PersistentTT=true`. A linha `info string sharedtt` mostra os bytes privados e comuns, consultas, escritas e cortes.

## Verificação

As avaliações finais coincidiram entre uma thread, divisão da raiz e partilha nas 24 posições táticas a D5 e nas oito posições gerais a D6 sem LMR. Na passagem de diagnóstico das 23 posições gerais com LMR, houve quatro diferenças de lance a D7 e três a D8 entre divisão da raiz e partilha. Repetimos esses sete casos sem LMR e os três modos coincidiram no lance e no score. Isto não garante equivalência geral de uma pesquisa seletiva.

Passaram 55 testes Python, incluindo a [nova opção](tests/test_shared_tt.py) e a auditoria anterior, e cinco programas de teste Pascal. O [teste de colisões](tests/test_shared_tt.pas) força uma única entrada e verifica também janelas, profundidade, autoria, rede, mates, histórico e regra dos 50 lances. O bench manteve 197 326 nós. Validação local em Windows x64 com FPC 3.2.2.

## Reprodução

O checkpoint `checkpoint/pre-shared-smp-20261224` aponta para `5650234`. Preservámos o executável anterior em `build/search_smp/release/booot_atomic.exe`. O candidato em `build/search_shared/candidate/booot_atomic.exe` tem SHA-256 `c7d1c6f2a5f41a202eafacc18e8508c89bf966b916d9f544a40229cd763017de`. Os manifestos e os registos estão em `build/search_shared/{d7,d8,clock150}` e os controlos em `safety.json` e `no_lmr.json` na pasta superior.

Na raiz do projeto, em CMD, escolher diretórios de saída novos.

~~~cmd
set "BOOOT_TEST_NET=%CD%\nets\gen01_v00.nnue"
set "BOOOT_TEST_ENGINE=%CD%\build\search_shared\candidate\booot_atomic.exe"
python Booot-chess-engine\tests\test_shared_tt.py -v
python Booot-chess-engine\tests\atomic_smp_probe.py "%BOOOT_TEST_ENGINE%" build\shared_repeat\d7 --shared
python Booot-chess-engine\tests\atomic_smp_probe.py "%BOOOT_TEST_ENGINE%" build\shared_repeat\d8 --shared --depth 8
python Booot-chess-engine\tests\atomic_smp_probe.py "%BOOOT_TEST_ENGINE%" build\shared_repeat\clock150 --shared --movetime 150
~~~
