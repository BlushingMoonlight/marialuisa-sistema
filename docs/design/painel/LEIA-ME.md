# O protótipo do painel de TV

Esta pasta guarda o desenho do painel de TV da Maria Luísa (o passo 3 do ADR 0004 do `saas-standards`): a pesquisa e o
protótipo, para o Jean aprovar antes de a página ser construída no `marialuisa-painel`. É o protótipo 5 (DEC-295): o
Jean achou o 4 (DEC-293) bonito e pediu mais respiro em tudo, o 3D girando um pouco mais rápido e com mais vida e o
painel um pouco mais "cyberpunk moderno e de bom gosto", sem ficar colorido. O conceito do 3D, as passagens, os blocos
e a trava 70 ficam. A direção vem do protótipo 2 (DEC-286); o primeiro não foi aprovado (DEC-281). Para o Jean, para quem constrói a página e para o revisor.

- [`pesquisa.md`](pesquisa.md): o mapa dos agentes ao vivo, o 3D, o quadro de indicadores, a TV lida de longe e, para o
  protótipo 3, a grade, o espaço e a hierarquia, para o 4, a cor com sentido e o acabamento do 3D e, para o 5, o
  respiro, o 3D com mais vida e a sala de controle de bom gosto, com as fontes.
- [`prototipo.html`](prototipo.html): a prancheta, com dados inventados que se mexem sozinhos. Os estados ficam no alto:
  normal, nada espera, sem conexão, a entrada (pedir o código e digitar o código) e movimento reduzido.
- [`capturas/`](capturas/): uma foto de cada estado em 1920 por 1080, a resolução da TV.
- [`capturas/antes-depois/`](capturas/antes-depois/): o antes (protótipo 4) e o depois (protótipo 5) de cada ajuste,
  em 1920 por 1080: o quadro inteiro, o alto, a cena, os negócios e a parte de baixo; e a foto da grade (as 24 colunas e
  a régua de 8 px por cima do quadro).
- O fluxo (o que aparece, em que ordem e de onde vem cada número) está em
  [`docs/fluxo/painel.md`](../../fluxo/painel.md).

## Como ver

- No iPad: o link da prancheta que vai na descrição do PR (ela mostra o movimento) ou as fotos de `capturas/` aqui no
  GitHub.
- No computador: baixar o `prototipo.html` e abrir no navegador. Com `?captura` no fim do endereço, a TV ocupa a tela
  inteira, como ficará no notebook ligado à TV; com `?grade`, a grade aparece por cima; com `?giro=` e um ângulo (em
  radianos), a cena começa naquele ângulo (só para medir os rótulos).

## O que o protótipo decide

- **Uma grade e uma régua:** 24 colunas e a régua de 8 px numa TV de 1080 linhas: 40 px de margem, 32 px entre todos os
  blocos, nas duas direções, 32 px dentro dos blocos do meio e de baixo e 12 px (em cima e embaixo) e 16 px (dos lados) dentro dos indicadores do
  alto; 24 px entre o título e o conteúdo; dentro dos blocos vale o meio passo (4 px). As fileiras têm 112, 512 e 312 px.
  As bordas dos blocos do alto, do meio e de baixo caem nas
  mesmas colunas: o "esperam você" ocupa 6 colunas, cada indicador 3, a cena e as frentes 12, e cada negócio, os passos
  por hora e a verba 6.
- **5 tamanhos de letra, sempre os mesmos:** 72 px no número do "esperam você", 48 nos números do alto, 36 nos números
  dentro dos blocos, 28 nos títulos e nos nomes dos papéis e 22 no texto (o menor da TV). Todo bloco tem o mesmo
  título: o nome à esquerda e uma nota curta à direita, em monoespaçada.
- **Duas fontes, as do sistema (protótipo 5):** a do sistema no texto e nos números grandes; a monoespaçada do sistema
  só no que é técnico (a hora, o "há 4 s", as notas dos títulos, os eixos, as contas e os números dos rótulos da cena).
  Nenhuma fonte de fora.
- **O visual de sala de controle (protótipo 5):** fundo quase preto com uma trama de pontos quase invisível; blocos de
  vidro escuro, com desfoque, borda de 1 px, um fio de luz no alto e dois cantos de mira finos; o "esperam você" é o
  único brilho fora da cena.

- **No alto, os indicadores:** o "esperam você" (o único bloco vermelho, e só quando algo espera), os passos da última
  hora com a linha dos 60 minutos, os abordados de hoje e os leads dos 30 dias (com a diferença para ontem ao lado do
  número), as reuniões dos 7 dias, o teto do dia (o gasto de hoje, com uma barra fina em pé à direita, que enche de baixo para cima) e a hora da leitura.
  Quando um número do alto muda, ele conta até o valor novo em 300 ms (no movimento reduzido, troca na hora).
- **À esquerda, a empresa agora, em 3D:** os 6 papéis são esferas; o n8n fica no meio, porque os papéis não falam
  direto um com o outro; o Jean, a internet e os contatos ficam fora, em cinza, só com o nome. Os rótulos dos papéis
  ficam em duas faixas fixas, à esquerda e à direita da cena, três em cada, na ordem da altura da esfera (suavizada em
  meio segundo), com 16 px entre um e outro; cada um tem o nome e os passos de hoje numa linha e, enquanto o papel
  trabalha (e 5 s depois), o que está fazendo (um tipo da lista fixa do fluxo, seção 3.1); se não houver lugar, fica só
  a primeira linha. Uma linha de 1 px na cor do papel liga o rótulo à esfera e contorna o n8n e as outras esferas. Dois
  papéis só trocam de faixa quando passam um do outro por mais de 40 px, e o rótulo que troca some e volta do outro
  lado. O rótulo do que fica fora é pequeno, perto da esfera, no lugar que não cobre esfera nem rótulo; longe da esfera,
  ganha uma linha cinza; se nenhum lugar ficar livre (o n8n, quando um papel passa na frente), some até abrir espaço.
  Os lugares são recalculados 12 vezes por segundo, e o tamanho de cada rótulo só é medido quando o texto muda. A cena tem névoa (o que está longe
  se apaga), uma luz do céu, uma principal e uma de contorno, uma sombra de contato sob cada esfera e um chão que some na
  borda, com 3 órbitas finas, uma moldura de marcas de régua e uma varredura muito fraca. Cada esfera tem um contorno de
  luz e um brilho em duas camadas, e flutua um pouco. Cada passagem vira um ponto de luz com rastro, que sai e chega
  devagar, de quem mandou até quem recebeu; a ligação acende enquanto ele passa, e onde ele chega uma onda fina se abre
  no chão. Uma poeira de luz sobe devagar o tempo todo. A cena gira sozinha, uma volta a cada 2 minutos (protótipo 5;
  antes, 2 minutos e meio), e a câmera sobe e desce bem devagar.
- **À direita, os dois negócios,** com o mesmo desenho: as reuniões dos 7 dias e as clínicas (na AVX, os pedidos de
  orçamento); as colunas dos 30 dias, com os abordados de hoje em número grande sobre a última, e a diferença para
  ontem; e o funil (abordados, responderam, leads, com a diferença dos 30 dias, e o resultado do negócio). Os 4 números
  do fluxo continuam todos na tela, em menos linhas (protótipo 5).
- **Embaixo:**
  - cada frente numa linha, contra a meta dela (DEC-288): o nome, a barra e a conta dos contatos da amostra, quem pôs
    a meta e quando (em monoespaçada) e o resultado ("✓ 2 de 1", "0 de 1" ou "freada");
  - os passos por hora de hoje, por papel, com a legenda ao lado, na ordem da pilha;
  - a verba do mês, com o gasto do mês em número, a linha da verba e a projeção (o valor do dia 31 no fim do eixo).
- **Cor (protótipos 4 e 5): quase tudo em cinza; cor só onde carrega sentido.** Uma cor contida por papel (a mesma claridade,
  croma menor), sempre com o nome escrito ao lado; o vermelho só no "esperam você"; o verde com "✓" só na meta batida e
  no ponto da cerca ligada; a cor de atenção com "freada" só na frente parada e na barra do teto perto do limite. A
  diferença para ontem, as barras e o fundo da cena ficam em cinza, sem degradê. Nunca pizza.
- **Sem conexão,** o quadro fica apagado, os pontos param e a hora diz "sem dado novo".
- **Movimento reduzido** (no aparelho ou no estado do alto): a cena para de girar, e a ligação só se acende quando há
  passagem.

## A medição (protótipo 5)

O quadro foi medido com o Playwright em 1920 por 1080, nos seis estados (normal, nada espera, sem conexão, pedir,
código e movimento reduzido), com o movimento de fundo parado. No protótipo 4 e na primeira versão do 5, os rótulos da
cena foram medidos em 16 ângulos do giro, 3 amostras em cada (48 no total). Depois da revisão independente, numa série
de 20 s, uma amostra por segundo, a partir de 5 ângulos (`?giro=0.1`, `1.2`, `2.4`, `3.6` e `4.8`): 100 amostras, contra
o círculo de cada esfera na tela (o raio com 25% de folga, o brilho incluído) e a caixa inteira de cada rótulo.

| O que se mede | Protótipo 4 | Protótipo 5 |
|---|---|---|
| Margem da TV (esquerda, topo, direita, baixo) | 32, 32, 32, 32 px | 40, 40, 40, 40 px |
| Espaço entre os blocos (na fileira e entre fileiras) | 24 px | 32 px |
| Espaço dentro dos blocos do meio e de baixo | 24 px | 32 px |
| Altura das fileiras | 128, 552 e 288 px, iguais na fileira | 112, 512 e 312 px, iguais na fileira |
| Entre o título do bloco e o conteúdo | 16 px | 24 px |
| Entre o número do alto e o rótulo dele | 8 px | 12 px |
| A barra do teto até o número e até o rótulo | a barra na margem de baixo, passando pelas letras | em pé, à direita: 60 px do número, nada encostando |
| Folga mínima entre o texto das frentes e a divisória | 0 a 1 px | 14 px (cada frente numa linha de 63 px), nos seis estados |
| Linhas dos números dos negócios | 40 px | 48 px |
| Linhas do funil | 28 px | 32 px |
| Números na lista de cada negócio | 4 | 2 (os abordados de hoje no gráfico, os leads no funil) |
| Área do desenho da cena | 914 por 470 px | 902 por 510 px (o bloco inteiro) |
| Blocos fora das 24 colunas | nenhum | nenhum |
| Texto ou desenho passando da área de dentro do bloco | nenhum | nenhum, nos seis estados |
| Texto cortado | nenhum | nenhum, nos seis estados |
| Topo dos números e dos rótulos do alto | uma altura cada | uma altura cada (53 e 113 px) |
| Tamanhos de letra | 72, 48, 36, 28 e 22 px | 72, 48, 36, 28 e 22 px |
| Rótulos da cena um sobre o outro | 7 de 48 | 0 de 100 (antes da revisão, 4 de 48) |
| Rótulo da cena cobrindo uma esfera (a própria, a de outro papel, o n8n ou uma das de fora) | 2 de 48 | 0 de 100 (antes da revisão, 19 de 48) |
| Linha-guia passando por outra esfera | não havia linha | 1 de 100 (um instante, pela internet); pelo n8n, 0 |
| Menor espaço entre dois rótulos | encostavam | 7 px (16 px dentro de cada faixa) |
| Rótulos da cena fora do desenho ou sobre o título | nenhum | nenhum |
| Rótulo de um papel mais perto da esfera de outro papel do que da sua | — | não se aplica: o rótulo fica na faixa, longe de todas, e a ligação é a linha na cor do papel |
| Troca de faixa (o rótulo some e volta do outro lado) | — | 10 em 100 s |
| Rótulo de fora escondido por falta de lugar livre | — | 15 de 400 (o do n8n, quando um papel passa na frente) |
| Uma volta da cena | 150 s | 120 s |

O respiro custou altura à cena, e os rótulos colados às esferas passavam por cima das esferas dos outros papéis e do
n8n e pulavam de lugar. Na revisão, os rótulos dos papéis foram para as faixas das bordas, com linha-guia (pesquisa,
seção 8.5), e as esferas ficaram mais perto do meio, para a cena caber entre as faixas. A série de 100 amostras não
teve rótulo sobre rótulo nem rótulo sobre esfera; a linha-guia passou uma vez, por um instante, pela esfera da
internet.

## Questões abertas para o Jean

Nenhuma. A DEC-296 respondeu: o protótipo 5 está aprovado, e a página saiu no `marialuisa-painel` (as fotos dela em
[`pagina/`](pagina/LEIA-ME.md)).
