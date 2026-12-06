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
  número), as reuniões dos 7 dias, o teto do dia numa barra fina e a hora da leitura.
- **À esquerda, a empresa agora, em 3D:** os 6 papéis são esferas, cada uma com o nome, o que está fazendo agora (um tipo
  da lista fixa do fluxo, seção 3.1) e os passos de hoje; o n8n fica no meio, porque os papéis não falam direto um com
  o outro; o Jean, a internet e os contatos ficam fora, em cinza, só com o nome. Os rótulos ficam numa plaqueta escura com
  um fio na cor do papel e procuram, entre 32 lugares em volta da esfera, o que não encosta em outro rótulo nem na
  própria esfera e menos cobre as outras, com 8 px de folga, sempre abaixo do título. A cena tem névoa (o que está longe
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
  - cada frente contra a meta dela (DEC-288), com quem a pôs e quando, a barra dos contatos da amostra e os resultados;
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
código e movimento reduzido), com o movimento de fundo parado. Os rótulos da cena foram medidos em 16 ângulos do giro,
3 amostras em cada (48 no total), contra a caixa de verdade de cada esfera na tela.

| O que se mede | Protótipo 4 | Protótipo 5 |
|---|---|---|
| Margem da TV (esquerda, topo, direita, baixo) | 32, 32, 32, 32 px | 40, 40, 40, 40 px |
| Espaço entre os blocos (na fileira e entre fileiras) | 24 px | 32 px |
| Espaço dentro dos blocos do meio e de baixo | 24 px | 32 px |
| Altura das fileiras | 128, 552 e 288 px, iguais na fileira | 112, 512 e 312 px, iguais na fileira |
| Entre o título do bloco e o conteúdo | 16 px | 24 px |
| Entre o número do alto e o rótulo dele | 8 px | 12 px |
| Linhas dos números dos negócios | 40 px | 48 px |
| Linhas do funil | 28 px | 32 px |
| Números na lista de cada negócio | 4 | 2 (os abordados de hoje no gráfico, os leads no funil) |
| Área do desenho da cena | 914 por 470 px | 902 por 510 px (o bloco inteiro) |
| Blocos fora das 24 colunas | nenhum | nenhum |
| Texto ou desenho passando da área de dentro do bloco | nenhum | nenhum, nos seis estados |
| Texto cortado | nenhum | nenhum, nos seis estados |
| Topo dos números e dos rótulos do alto | uma altura cada | uma altura cada (53 e 113 px) |
| Tamanhos de letra | 72, 48, 36, 28 e 22 px | 72, 48, 36, 28 e 22 px |
| Rótulos da cena um sobre o outro | 7 de 48 | 4 de 48 |
| Rótulo da cena sobre a própria esfera | 0 de 48 | 2 de 48, por poucos px |
| Rótulo da cena cobrindo mais de 8 px da esfera de outro papel | 2 de 48 | 17 de 48 (de leve, a borda da esfera; ela continua à vista) |
| Rótulos da cena fora do desenho ou sobre o título | nenhum | nenhum |
| Uma volta da cena | 150 s | 120 s |

O respiro custou altura à cena: com os blocos mais afastados, as esferas ficam mais juntas na tela, e o rótulo de um
papel passa mais vezes por cima da borda da esfera de outro. Testamos a câmera mais alta e mais perto, o anel de fora
mais fechado e pesos diferentes na escolha do lugar do rótulo; nenhuma variação tirou isso sem piorar os rótulos um
sobre o outro. A cena começa num ângulo em que nenhum rótulo encosta em outro (é o das fotos).

## Questões abertas para o Jean

- Q-139: o protótipo 5 está aprovado? Até a aprovação, a página não é construída (ADR 0004). Se o rótulo passando por
  cima da borda de outra esfera incomodar, a sugestão é devolver altura à cena (a fileira de baixo um pouco menor).
