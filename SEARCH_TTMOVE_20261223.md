# Escolha do lance guardado na TT

23 de dezembro de 2026. A [experiência de IIR](SEARCH_IIR_20261223.md) está preservada em `checkpoint/pre-booot-ttmove-20261223`, commit `e99b04e`. O executável Win64 desta experiência está em `build/search_ttmove/release/booot_atomic.exe`, SHA-256 `03a5b9abea0d7ea2a5d1ae8bb79448eb1989a5df364b6bf924aa815a01f6e4b3`.

**Estado experimental.** `BoootTTMove=false` continua a ser a referência. A redução de nós justifica medir a força em partidas com relógio.

## Comportamento

O [Search original](uSearch.pas#L1028) só propõe um lance à tabela de transposição quando melhora alfa. [HashSave](uHash.pas#L135) conserva o lance anterior da mesma chave se não receber uma nova sugestão. No [Atomic](uAtomicSearchAdvanced.pas), a opção controla o lance usado para ordenar a próxima pesquisa da mesma posição, incluindo a quiescência.

| Situação num nó interno completo | Desligado | Ligado |
|---|---|---|
| Um lance melhora alfa, incluindo corte beta | Guarda esse lance | Guarda esse lance |
| Nenhum melhora alfa e há uma sugestão para a mesma chave | Guarda o melhor lance pesquisado | Conserva a sugestão anterior |
| Nenhum melhora alfa e não há sugestão para a chave | Guarda o melhor lance pesquisado, se existir | Deixa a posição sem sugestão |

A raiz conserva a escolha anterior. A gravação dos scores e dos limites mantém as mesmas regras. Um limite superior válido continua a permitir um corte mesmo sem lance. A substituição de uma chave nunca transfere o lance de outra posição. A política pertence à tabela de cada trabalhador. Mudar a opção via UCI invalida as tabelas persistentes. A capacidade mantém-se em 32 bytes por entrada. O datagen conserva o valor por defeito.

## Verificação com a v17

Uma thread e 16 MiB de hash. Comparei os nós, scores, lances e variantes de todas as iterações com os registos das compilações anteriores em `build/search_iir/release` e `build/search_iir/alpha_move`. Cada modo reproduziu a sua referência. As colunas de diferenças comparam os dois modos entre si na última iteração.

| Série | Nós desligado | Nós ligado | Melhores lances diferentes | Avaliações diferentes |
|---|---:|---:|---:|---:|
| 24 posições gerais, profundidade 6 | 1 436 750 | 1 330 385 | 2 | 5 |
| 24 posições gerais, profundidade 7 | 3 804 423 | 3 739 664 | 2 | 3 |
| 24 posições gerais, profundidade 8 | 13 241 671 | 12 317 940 | 4 | 9 |
| 24 mates, profundidade 5 | 577 843 | 577 613 | 0 | 0 |

Passaram 27 programas Pascal e 68 testes Python em Win64. O bench manteve 197 326 nós. A suite cobre limites superiores sem lance, colisões, sugestões anteriores, cortes beta e a troca de política com TT persistente em uma e quatro threads.

O ensaio em `build/search_ttmove/smoke` usou as quatro aberturas reservadas com cores trocadas. A opção ligada obteve duas vitórias, um empate e cinco derrotas. As oito partidas validaram a configuração, a legalidade e a concordância entre os logs e os PGNs. Ficam fora do SPRT.

## SPRT de força

O [script](tests/blast_sprt.py) usa o mesmo binário e a mesma v17 em ambos os lados. `MoveOn` joga com `BoootTTMove=true` e `MoveOff` com `false`. Mantêm-se `BoootTime=true`, `BoootIIR=off`, aspiração, LMR do Booot e histórico de lances silenciosos. O controlo é 5+0.1, com uma thread e 16 MiB de hash por motor. O SPRT pentanomial compara 0 com +10 Elo, com erros de 5% e decisão a cada lote de 30 pares. Há um máximo de 600 pares. Sem cruzar uma fronteira, o resultado é inconclusivo.

Para iniciar no CMD a partir da raiz do workspace, executar uma vez.

```cmd
python Booot-chess-engine\tests\blast_sprt.py --option BoootTTMove --concurrency 6 --output build\search_ttmove\sprt_01
```

O resumo acumulado fica em `build/search_ttmove/sprt_01/result.json`. Para retomar entre lotes completos, acrescentar `--resume` ao mesmo comando. Um lote interrompido a meio exige revisão do log antes de continuar. O script anterior está preservado em `build/search_ttmove/blast_sprt_before_ttmove.py` e no checkpoint Git.
