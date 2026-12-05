# O protótipo do painel de TV

Esta pasta guarda o desenho do painel de TV da Maria Luísa (o passo 3 do ADR 0004 do `saas-standards`): a pesquisa e o
protótipo, para o Jean aprovar antes de a página ser construída no `marialuisa-painel`. É o protótipo 4 (DEC-293): o 3
(DEC-288) não foi aprovado, e o 4 faz ajustes finos na mesma linha, sem trocar o conceito: o 3D com mais acabamento,
profundidade, luz e movimento suave, o quadro menos colorido e o layout medido. A direção vem do protótipo 2 (DEC-286);
o primeiro não foi aprovado (DEC-281). Para o Jean, para quem constrói a página e para o revisor.

- [`pesquisa.md`](pesquisa.md): o mapa dos agentes ao vivo, o 3D, o quadro de indicadores, a TV lida de longe e, para o
  protótipo 3, a grade, o espaço e a hierarquia e, para o 4, a cor com sentido e o acabamento do 3D, com as fontes.
- [`prototipo.html`](prototipo.html): a prancheta, com dados inventados que se mexem sozinhos. Os estados ficam no alto:
  normal, nada espera, sem conexão, a entrada (pedir o código e digitar o código) e movimento reduzido.
- [`capturas/`](capturas/): uma foto de cada estado em 1920 por 1080, a resolução da TV.
- [`capturas/antes-depois/`](capturas/antes-depois/): o antes (protótipo 3) e o depois (protótipo 4) de cada ajuste,
  em 1920 por 1080: o quadro inteiro, o alto, os negócios, a cena e a parte de baixo; e a foto da grade (as 24 colunas e
  a régua de 8 px por cima do quadro).
- O fluxo (o que aparece, em que ordem e de onde vem cada número) está em
  [`docs/fluxo/painel.md`](../../fluxo/painel.md).

## Como ver

- No iPad: o link da prancheta que vai na descrição do PR (ela mostra o movimento) ou as fotos de `capturas/` aqui no
  GitHub.
- No computador: baixar o `prototipo.html` e abrir no navegador. Com `?captura` no fim do endereço, a TV ocupa a tela
  inteira, como ficará no notebook ligado à TV; com `?grade`, a grade aparece por cima.

## O que o protótipo decide

- **Uma grade e uma régua:** 24 colunas e a régua de 8 px numa TV de 1080 linhas: 32 px de margem, 24 px entre todos os
  blocos, nas duas direções, 24 px dentro dos blocos do meio e de baixo e 16 px dentro dos indicadores do alto; dentro
  dos blocos vale o meio passo (4 px). As bordas dos blocos do alto, do meio e de baixo caem nas
  mesmas colunas: o "esperam você" ocupa 6 colunas, cada indicador 3, a cena e as frentes 12, e cada negócio, os passos
  por hora e a verba 6.
- **5 tamanhos de letra, sempre os mesmos:** 72 px no número do "esperam você", 48 nos números do alto, 36 nos números
  dentro dos blocos, 28 nos títulos e nos nomes dos papéis e 22 no texto (o menor da TV). Todo bloco tem o mesmo
  título: o nome à esquerda e uma nota curta à direita.

- **No alto, os indicadores:** o "esperam você" (o único bloco vermelho, e só quando algo espera), os passos da última
  hora com a linha dos 60 minutos, os abordados de hoje e os leads dos 30 dias (com a diferença para ontem ao lado do
  número), as reuniões dos 7 dias, o teto do dia numa barra fina e a hora da leitura.
- **À esquerda, a empresa agora, em 3D:** os 6 papéis são esferas, cada uma com o nome, o que está fazendo agora (um tipo
  da lista fixa do fluxo, seção 3.1) e os passos de hoje; o n8n fica no meio, porque os papéis não falam direto um com
  o outro; o Jean, a internet e os contatos ficam fora, em cinza, só com o nome. Os rótulos ficam numa placa escura e procuram,
  entre 24 lugares em volta da esfera, o que não encosta em outro rótulo e menos cobre as esferas, com 8 px de folga. A
  cena tem névoa (o que está longe se apaga), uma luz do céu, uma principal e uma de contorno, uma sombra de contato sob
  cada esfera e um chão que some na borda, com 3 órbitas finas. Cada passagem vira um ponto de luz que sai e chega devagar,
  de quem mandou até quem recebeu; a esfera que recebe acende e pulsa aos poucos. A cena gira sozinha, uma volta a cada
  2 minutos e meio, e a câmera sobe e desce bem devagar.
- **À direita, os dois negócios,** com o mesmo desenho: os 4 números, as colunas dos 30 dias e o funil (abordados,
  responderam, leads e o resultado do negócio).
- **Embaixo:**
  - cada frente contra a meta dela (DEC-288), com quem a pôs e quando, a barra dos contatos da amostra e os resultados;
  - os passos por hora de hoje, por papel, com a legenda ao lado, na ordem da pilha;
  - a verba do mês, com o gasto, a linha da verba e a projeção (o valor do dia 31 escrito embaixo do gráfico).
- **Cor (protótipo 4): quase tudo em cinza; cor só onde carrega sentido.** Uma cor contida por papel (a mesma claridade,
  croma menor), sempre com o nome escrito ao lado; o vermelho só no "esperam você"; o verde com "✓" só na meta batida e
  no ponto da cerca ligada; a cor de atenção com "freada" só na frente parada e na barra do teto perto do limite. A
  diferença para ontem, as barras e o fundo da cena ficam em cinza, sem degradê. Nunca pizza.
- **Sem conexão,** o quadro fica apagado, os pontos param e a hora diz "sem dado novo".
- **Movimento reduzido** (no aparelho ou no estado do alto): a cena para de girar, e a ligação só se acende quando há
  passagem.

## A medição (protótipo 4)

O quadro foi medido com o Playwright em 1920 por 1080, nos estados normal, nada espera e sem conexão, com o movimento
de fundo parado; os rótulos da cena, numa amostra a cada 3 s, por 60 s.

| O que se mede | Protótipo 3 | Protótipo 4 |
|---|---|---|
| Margem da TV (esquerda, topo, direita, baixo) | 32, 32, 32, 32 px | 32, 32, 32, 32 px |
| Espaço entre os blocos (na fileira e entre fileiras) | 24 px | 24 px |
| Altura das fileiras | 128, 552 e 288 px, iguais na fileira | 128, 552 e 288 px, iguais na fileira |
| Blocos fora das 24 colunas | nenhum | nenhum |
| Texto ou desenho passando da área de dentro do bloco | 9 (as frentes, 12 px na margem de baixo; os rótulos das horas, 3 px) | nenhum |
| Texto cortado | nenhum | nenhum |
| Topo dos números do alto | 3 alturas (49, 54 e 55 px) | uma só (55 px); o "esperam você", com o número maior (72 px) numa fileira própria, fica em 60 px |
| Topo dos rótulos do alto | 3 alturas (105, 111 e 112 px) | uma só (111 px) |
| Topo dos títulos na mesma fileira | igual | igual |
| Tamanhos de letra | 72, 48, 36, 28 e 22 px | 72, 48, 36, 28 e 22 px |
| Rótulos da cena encostando um no outro | em 10 de 20 amostras | em 1 de 20, por poucos px (um rótulo passando; varia com o tempo) |
| Rótulos da cena fora da área do desenho (ou a menos de 8 px da borda) | em 11 de 20 amostras | nenhum |

## Questões abertas para o Jean

- Q-138: o Jean aprova o protótipo 4? Até a aprovação, a página não é construída (ADR 0004). Ele manda a ideia dele
  depois de ver.
