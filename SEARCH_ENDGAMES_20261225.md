# Finais Atomic do Booot

25 de dezembro de 2026. A referência anterior é `604da6b`. A opção UCI
`AtomicEndgames` começa em `off`. Funciona em `SearchMode=atomic` e
mantém o datagen e a pesquisa de referência intactos.

| Modo | Avaliação |
|---|---|
| `off` | Avaliação habitual |
| `bitbase` | KPK e KQK por análise retrógrada |
| `full` | Tabelas e ajustes experimentais para finais com mais material |

## Arquitetura e regras

[AtomicSpecialCases e AtomicEvaluateEnding](uAtomicEndgame.pas) seguem a
separação entre reconhecimento e avaliação de [uEndgame](uEndgame.pas).
A [tabela Atomic](uAtomicBitbase.pas) segue o princípio de [uKPK](uKPK.pas).
Normaliza a cor forte para brancas e indexa os dois reis, a peça adicional,
o tipo da peça e o turno. A primeira ativação gera a tabela em memória
antes de arrancarem os workers. A tabela ocupa 1 MiB depois da construção.
A mudança de modo invalida a TT e o modo integra a assinatura das pontuações.

O grafo parte dos mates. O atacante minimiza a distância e o defensor
maximiza-a. Um único escape sem derrota forçada basta para segurar o empate.
Os reis podem tocar-se e nunca capturam. A promoção a dama liga os grafos.
As três subpromoções conduzem a material insuficiente segundo as regras
do projeto. A pesquisa continua a verificar xeque-mate, afogamento,
explosões, material insuficiente, repetições e relógio antes da avaliação.

A tabela fornece distância ao mate em meios-lances sem histórico. Em jogo
a avaliação estática usa ±(12 000 − 10 × distância) cp ou zero. Só a pesquisa
pode anunciar mate. Em KQK, se faltam menos meios-lances até à reclamação
de empate do que até ao mate, a avaliação fica a zero. Em KPK, nesse caso,
a avaliação volta à rede porque um lance de peão pode reiniciar o contador.
O comando `eval` mostra separadamente o valor da rede e o do final.

## Referências comparadas nos repositórios locais

- Fairy-Stockfish e MultiVariant, `src/endgame.cpp`. Os finais Atomic
  MPvM e MQvM do Fairy correspondem a KPK e KQK. A tabela calcula as fugas
  legais, incluindo casas de contacto ocupadas, em vez de estimar o
  resultado pela distância dos reis. KXK aproveita a pressão na borda,
  separação dos reis e composição das peças. KNK, KBK, KRK e KNNK
  continuam em [uAtomicOutcome](uAtomicOutcome.pas).
- Atomkraft, `endgame.cpp`. KRRK, KRBK e KRNK entram em KXK. KQKP,
  KQPKP e KRPKP têm ajustes próprios. O peão forte bloqueado em a3, d3,
  e3, h3, d4 ou e4 em KRPKP aproxima a avaliação de zero. As estruturas
  são espelhadas para as pretas. O próprio código antigo aponta exceções
  às vitórias por material. O Booot não adjudica estes finais.
- Atomic-Stockfish, `src/evaluate.cpp` e `src/api/atomic_outcome.cpp`.
  Aproveitámos a redução do valor heurístico à medida que o contador
  se aproxima dos 100 meios-lances. Há diferenças nos critérios de material
  insuficiente, nomeadamente KRK. Prevalecem as regras existentes do Booot.

O modo `full` move a avaliação neuronal um quarto da diferença até ao
alvo heurístico, limitado a 150 cp por posição. Ignora esse ajuste em xeque,
com explosão imediata para qualquer lado ou com o peão fraco na sétima.
Estes coeficientes são experimentais. Finais sem padrão mantêm a NNUE.

## Verificação

O [teste exaustivo](tests/test_atomic_bitbase.pas) percorre os 1 048 576
índices. Verifica as posições inválidas e, para cada posição válida,
recalcula o resultado a partir de todos os sucessores gerados pelo
Booot com make/unmake. Conta mates atuais entre as vitórias do lado forte.

| Material | Vitórias | Empates | Maior distância |
|---|---:|---:|---:|
| KPK | 60 918 | 309 362 | 23 |
| KQK | 294 160 | 126 372 | 22 |

Nos 1 194 PGN disponíveis do [teste #14](SEARCH_COMBINED_20261225.md),
55 partidas chegaram a KPK ou KQK antes de um lance. O teste local usou
a Gen01 v00, profundidade 4, uma thread, TT não persistente, uma ocorrência
por posição com contador inferior a 75 e sem histórico anterior.
A própria tabela classificou a posição antes e depois do lance escolhido.

| Modo | Distância ótima ou empate preservado | Vitória perdida | Empate perdido | Outra distância |
|---|---:|---:|---:|---:|
| off | 1 622 | 52 | 104 | 78 |
| bitbase | 1 856 | 0 | 0 | 0 |

As posições da mesma partida estão relacionadas. Esta comparação mede
decisões locais segundo a tabela. A força em Elo e o efeito adicional
de `full` continuam por medir.

Exemplo de defesa em que as pretas podem salvar o empate com a6b5.

```text
uci
setoption name AtomicEndgames value bitbase
isready
position fen 8/8/k7/P7/8/8/6K1/8 b - - 2 85
eval
go depth 4
```

Para reproduzir a partir da pasta do motor, usar FPC e Python com
python-chess. Definir `BOOOT_TEST_ENGINE` e `BOOOT_TEST_NET` para o
executável e a rede. O último comando requer o arquivo PGN do OpenBench.

```text
fpc -B -Mdelphi -Rintel -O2 -Fu. tests/test_atomic_bitbase.pas
tests/test_atomic_bitbase
python tests/test_atomic_endgames.py
python tests/atomic_endgame_probe.py ../build/blast_gen01/ob14-final.pgn.tar recheck.json
```
