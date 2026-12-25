# Pawnitisation no Booot-Atomic

Experiência de 25 de dezembro de 2026, a partir de `65c3c91`. Em Cute Chess
usar `SearchMode=atomic` e ativar `Pawnitisation`. A opção começa desligada
e pode ser combinada com qualquer modo de `AtomicEndgames`.

## Ideia e limites

Illion explica [a defesa contra o bispo](https://illion-atomic.netlify.app/2017/10/06/pawnitisation-bad-b/)
e [as ruturas e o zugzwang](https://illion-atomic.netlify.app/2017/10/13/pawnitisation-breaking/).
O [estudo público](https://lichess.org/study/iS3Dp19A) fornece as posições
usadas nos testes. Os diagramas servem apenas para validação.

A [implementação em Pascal](uAtomicPawnitisation.pas) procura um bispo
extra, reis e igual número de peões, sem outras peças. A defesa pode ser
boa se todos os peões defensores estiverem fora da cor do bispo e a
estrutura resistir às trocas. A pesquisa pode assim escolher uma jogada
que **entra** nesse final ou evitar uma simplificação desfavorável.
Não há adjudicação de empates, alteração da geração de lances ou do datagen.

O teste estrutural reutiliza as máscaras de peões passados do Booot. Para
cada avanço possível por coluna, procura o primeiro bloqueio ou contacto
e simula a remoção dos dois peões numa troca. Se houver escolha, basta
ao defensor uma resposta que conserve a estrutura. Quando o contacto já
existe, o atacante pode escolher a captura ou o avanço. Uma troca pode
libertar outro peão, por isso o procedimento volta a examinar todas as
colunas. O modelo deixa as peças não peões para a pesquisa real.
Peões dobrados, passados ou esgotamento do orçamento de 128 estados
impedem o ajuste.

Para detetar risco de zugzwang, o rei defensor precisa de acesso próximo
a duas casas vizinhas fora da cor do bispo. Excluem-se casas ocupadas,
ataques dos peões e zonas de explosão após avanços imediatos. Em xeque,
perante ameaça de explosão imediata ou possível captura en passant, a
avaliação habitual prevalece. Estes filtros são aproximações.

Quando a estrutura parece estável, só a vantagem do lado do bispo é
dividida por 64. O fator experimental deixa uma pequena diferença entre
lances de espera. A opção também avalia em zero finais puros de um ou
dois pares de peões isolados nas mesmas colunas, frente a frente e sem
xeque. Isso cobre linhas em que o bispo desaparece na explosão e afeta
essas configurações independentemente de como foram atingidas.

## Teste local

Gen01 v00, uma thread, profundidade 6, sem tabelas de três peças. Valores
em centipeões do ponto de vista do lado a jogar.

| Posição | Desligado | Ligado | Escolha com a opção ligada |
|---|---:|---:|---|
| Defesa básica | +837 | +13 | Bb5+ |
| Peões ligados | +1014 | +15 | Kf2 |
| Peões separados estáveis | +980 | +16 | f4 |
| Peões separados vulneráveis | +1019 | +973 | b4 |
| Zugzwang com bispo | +1454 | +1248 | Bg5 |
| Depois de 24.d4 | −752 | −14 | ...d5 |
| Exemplo básico depois de g4 | −634 | −13 | ...fxg3 e.p. |

A profundidade 9, o caso básico manteve +13 e as defesas ...d5 e
...fxg3 continuaram a ser escolhidas. No [exemplo de peões separados](https://lichess.org/study/iS3Dp19A/8IPwtxaM)
o resultado voltou a +931. A avaliação pode mudar bruscamente quando uma
variante sai dos padrões reconhecidos. Ainda falta validar a estabilidade
em jogo e medir o efeito em Elo.

Exemplo UCI com a rede Gen01 v00 carregada. O comando `eval` apresenta
a avaliação da rede e a classificação estática. `go` pesquisa normalmente.

```text
uci
setoption name Pawnitisation value true
isready
position fen 4k3/8/B7/8/3p1p2/3P4/6P1/K7 w - - 0 1
eval
go depth 6
```

Para repetir os [testes](tests/test_pawnitisation.py), definir
`BOOOT_TEST_ENGINE` e `BOOOT_TEST_NET` e executar
`python tests/test_pawnitisation.py -v` a partir da pasta do motor.
O teste de lances a profundidade 6 usa a rede D79EE229.

## Estudos de Tipau e Illion

Os [testes adicionais](tests/test_study_endgames.py) usam posições dos
dois estudos para verificar lances e resultados. Os comentários e as
partidas não entram no treino. As opções são independentes.

- Com `AtomicEndgames=full`, [a manobra de rei e dama](https://lichess.org/study/ikJM4K3L/O9A1kApR)
  influencia KQKP e KQPKP. Com reis ligados, a avaliação favorece aproximar
  o rei do peão inimigo, pressionar esse peão com a dama e reduzir as casas
  disponíveis para o rei defensor manter o contacto. Para estimar a pressão
  depois de o defensor se mover, retira-se o rei defensor da ocupação usada
  nos raios da dama. A captura só restringe as casas de contacto se a
  explosão poupar o rei atacante. São estimativas geométricas. O gerador
  continua a determinar a legalidade. Mantém-se o limite global de 150 cp.
- Com `Pawnitisation=true`, [o segundo problema de Illion](https://lichess.org/study/iS3Dp19A/XXiVYZ87)
  motiva uma exceção ao cálculo do espaço de espera. Se o rei bloqueia
  o avanço duplo de um peão na coluna vizinha, o atacante a jogar pode
  preparar uma zona de explosão em dois avanços. Depois de Kd5, Kb7,
  c4, Kc7, Be7 e f5, a ameaça de c5 seguido de c6 impede que o motor
  reduza a avaliação de +895 para +13 cp. A profundidade 7, a Gen01 v00
  escolheu Kd5 no início do problema e c5 nessa posição intermédia.

### Ensaio de conversão

Comparámos a revisão anterior `bf33c8a` e esta alteração, ambas com
`AtomicEndgames=full` e `Pawnitisation=false`. As brancas tentaram
converter os quatro finais de Tipau com dama e peão adversário (Corners 2
e King Walk 1 a 3), uma vez a cada profundidade de 4 a 7. As pretas
usaram sempre a revisão anterior na mesma profundidade. Rede Gen01 v00,
uma thread, repetição e reclamações de empate pelo python-chess, limite
de 80 meios-lances por tentativa.

| Brancas | Vitórias | Empates | Sem conclusão |
|---|---:|---:|---:|
| Anterior | 4 | 11 | 1 |
| Com a manobra | 8 | 7 | 1 |

O conjunto é pequeno e foi usado no desenvolvimento. O resultado não
estima Elo. A proposta separada de bonificar o canto com duas damas foi
retirada depois de perder uma conversão a profundidade 7. A ligação dos
reis em KQK continua coberta pela tabela de três peças. A corrida de peões
do último capítulo fica como teste de regressão.
