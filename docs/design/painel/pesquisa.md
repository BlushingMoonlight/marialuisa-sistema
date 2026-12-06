# Pesquisa: o painel de TV

A pesquisa de design do painel de TV da Maria Luísa, o passo 2 do ADR 0004 do `saas-standards`. Foi feita em 05/12/2026,
depois do fluxo ([`docs/fluxo/painel.md`](../../fluxo/painel.md)) e antes do protótipo ([`LEIA-ME.md`](LEIA-ME.md)). A
segunda rodada é a DEC-286: o Jean não aprovou o primeiro protótipo ("muito simples, feinho") e pediu uma cena 3D, o
fluxo entre os agentes ao vivo, o que cada um faz agora, gráficos e as metas de cada frente, "parecendo um Power BI". A
terceira rodada é a DEC-288 (seção 6): a direção do protótipo 2 foi aprovada, e o protótipo 3 só afina a grade, o
espaço e a hierarquia. A quarta é a DEC-293 (seção 7): o protótipo 3 não foi aprovado, e o 4 faz ajustes finos na mesma
linha (o 3D com mais acabamento, menos cor e o layout medido). A quinta é a DEC-295 (seção 8): o Jean achou o 4
bonito e pediu mais respiro, o giro um pouco mais rápido, um 3D com mais vida e um visual "cyberpunk moderno e de bom
gosto", sem voltar a ficar colorido.
Este documento é para quem desenha e constrói a página no `marialuisa-painel` e para o revisor. Cada achado diz a fonte
e o que muda no protótipo.

## 1. O mapa dos agentes: cada passagem vira movimento na hora

As ferramentas de observar agentes de IA chegaram a um mesmo desenho: os agentes são nós, e cada chamada de um ao outro
acende a ligação entre eles, na hora.

- **New Relic, "Agents Service Map":** o mapa mostra as interações entre os agentes em tempo real, com uma ligação
  desenhada sempre que um agente chama outro, e cada agente leva ao painel de desempenho dele. Anunciado no lançamento
  do monitoramento de IA de agentes (04/11/2025) e descrito depois no blog da empresa.
- **Gravitee:** a cadeia dos agentes vira um grafo de linhagem (agente para modelo, para ferramenta e para outro agente),
  montado a partir dos rastros do OpenTelemetry, num painel atualizado sem parar. A página achada parece um texto feito
  para busca, não a documentação do produto: fica só como tendência, sem link nas fontes.
- **Redpanda, "Visualize your agent network":** o grafo põe os nós em colunas, com o tráfego andando da esquerda para a
  direita, e os totais (agentes, conversas, chamadas, custo) ficam no alto, valendo para a rede inteira mesmo quando o
  grafo está filtrado.
- **GitKraken, o "Agent Graph" do Kepler** (documentação de novembro de 2026): uma vista viva e animada de cada tarefa,
  sessão, turno e ferramenta, desenhada enquanto o trabalho acontece; os nós aparecem conforme os agentes trabalham. A
  própria documentação diz que é uma vista, não um lugar de trabalho.
- **NeuAIs, "Observatory":** um motor 3D em Three.js para acompanhar redes grandes de agentes, com os nós em formas e
  brilho próprio e as tarefas andando como partículas animadas pelas ligações. A documentação está num endereço de
  demonstração: serve de exemplo, não de referência de produto.

**No protótipo:** os 6 papéis são esferas; o n8n fica no meio, numa esfera cinza, porque os papéis não falam direto um
com o outro: as regras do n8n conferem e passam adiante ([`empresa.md`](../../fluxo/empresa.md), seção 1). O que fica
fora da empresa (o Jean, a internet e os contatos) são esferas cinzas, menores. Cada passagem do diário de bordo vira
um ponto de luz que sai de quem mandou e anda até quem recebeu, na cor de quem mandou. O ponto mostra só que houve uma
passagem e de que tipo, sem o conteúdo (trava 70). Os totais ficam no alto, como no Redpanda. As cadeias são as da
empresa: a do lead (o n8n, a Pesquisadora e a internet, a ficha, o lote, a Maria, a Revisora e o envio aos contatos),
a da resposta (os contatos, a Maria, a Revisora e o envio), a da exceção (a Supervisora resolve ou escala ao Jean), a
do plano (a Diretora e o Jean) e a da conta da noite (a Analista). Parte dessas passagens só passa a ser gravada no PR
da leitura nova ([`docs/fluxo/painel.md`](../../fluxo/painel.md), seção 3.2).

## 2. Como desenhar o 3D com movimento

- **Three.js** é a biblioteca de 3D no navegador que o NeuAIs e a 3d-force-graph usam. A **3d-force-graph** (Vasco
  Asturiano) junta o Three.js com o d3-force-3d, a física que espalha os nós sozinha, e tem partículas que andam nas
  ligações (`linkDirectionalParticles`).
- **Partículas na proporção do volume:** o **sFlow-RT particle** desenha cada fluxo de rede como partículas animadas,
  em tempo real. A ideia vale aqui: quanto mais passagens numa ligação, mais pontos andam nela e mais acesa ela fica.
  (O "jt-gelflow", citado na pesquisa adiantada pelo orquestrador, não foi achado numa fonte pública em 05/12/2026.)
- **No protótipo:** o Three.js puro, sem a 3d-force-graph. São só 9 nós, que ficam sempre no mesmo lugar, para quem
  olha de longe saber onde cada papel está; a física de forças mexeria os nós a cada leitura. As ligações são curvas; o
  ponto tem um rastro curto; a esfera de quem recebe pulsa e solta um anel; o número ao lado do nome é o total de passos
  do dia. A cena gira sozinha, uma volta a cada 2 minutos e meio, e a câmera sobe e desce devagar. Sem WebGL, a página diz
  que não desenha a cena, e os números seguem.
- **Na página de verdade,** o Three.js vai copiado para dentro do `marialuisa-painel`, numa versão fixa, sem buscar em
  servidor de terceiro (como o RXSync faz com as fontes). O protótipo busca no cdnjs só para ser visto no iPad.

## 3. O quadro de indicadores, "parecendo um Power BI"

- **Tudo numa tela, sem rolar.** A Microsoft, nas dicas de painel do Power BI, pede todos os blocos numa tela só, a
  mesma escala e as mesmas cores em todo o painel, e diz que um monitor grande aguenta mais conteúdo que um celular. A
  mesma página pede para evitar gráficos em 3D. Por isso o 3D fica só no mapa dos agentes, e os gráficos são planos.
- **O número sozinho não diz se está subindo.** O blog do Power BI ("The Art and Science of Effective Dashboard Design")
  lembra que um total sem a tendência não tem contexto e pede de 3 a 5 números principais.
- **O medidor só para "onde está contra a meta".** A Microsoft recomenda o medidor para o valor contra uma meta, mas o
  mesmo blog põe os gráficos redondos (pizza, rosca, medidor) entre os que mais confundem. Nunca pizza; o medidor
  aparece uma vez, no teto do dia; as metas das frentes são barras.
- **No protótipo:**
  - no alto, os indicadores, cada um com a comparação com ontem ou com os 30 dias anteriores:
    1. o que espera o Jean;
    2. os passos da última hora, com a linha de 5 em 5 minutos;
    3. os abordados de hoje;
    4. os leads dos 30 dias;
    5. as reuniões dos próximos 7 dias;
    6. o teto do dia, num medidor;
    7. a hora da leitura;
  - um bloco para cada negócio, com o mesmo desenho e a mesma escala:
    - os 4 números;
    - as colunas dos abordados por dia, nos 30 dias, com hoje destacado;
    - o funil dos 30 dias (abordados, responderam, leads e o resultado do negócio, DEC-207);
  - as frentes, uma por linha, com a meta no título (uma só para a empresa, DEC-222) e quem a pôs (o Jean, na cerca, ou
    a Diretora, no plano que ele aprovou), e quando:
    - a barra dos contatos da amostra (até 50);
    - os resultados contra a meta;
    - quando a meta é batida, o verde, o sinal "✓" e "meta batida", nunca só a cor;
    - quando a frente é freada, a cor de atenção, o quadrado e a palavra "freada";
  - os passos por hora de hoje, em colunas empilhadas por papel, com a legenda dos nomes;
  - a verba do mês, numa área com o gasto, a linha da verba e a projeção no ritmo do mês.

## 4. A TV é lida de longe e de passagem (o que já valia e continua valendo)

- **Letra pela altura da tela.** As diretrizes de TV da Amazon, do Google ("Design for TV") e da Microsoft ("Designing
  for Xbox and TV") medem a letra pela leitura à distância. Os tamanhos vão em proporção da altura da TV, e o menor
  texto fica em 2,05% da altura, cerca de 22 px numa TV de 1080 linhas.
- **Poucos tamanhos.** A Smashing Magazine (setembro de 2025) diz que 5 ou 6 tamanhos dão conta de uma interface de TV;
  o protótipo usa 5.
- **Uma versão só para a TV, em 1920 por 1080**, e a leitura nova a cada 15 segundos, abaixo dos 30 pedidos pelo
  orquestrador. A Klipfolio, fornecedora de painéis, também pede uma versão própria para a tela grande.
- **O que pede ação vem primeiro.** Na tecnologia calma (Weiser e Brown; Amber Case) e nas telas de relance (Berkeley,
  relatório EECS-2006-113), o que pede atenção sai da periferia só quando precisa. O "esperam você" é o único bloco
  vermelho, e só quando é maior que zero.
- **TV LCD** (DEC-223): o movimento é do desenho, não para proteger a tela; o quadro ainda se desloca poucos pixels a
  cada minuto.
- **Movimento reduzido:** com o `prefers-reduced-motion` do aparelho (MDN; web.dev, "Animation and motion"), a cena para
  de girar, os pontos não andam e a ligação só se acende quando há passagem.

## 5. O que mudou do primeiro para o segundo protótipo

| Antes (DEC-281) | Agora (DEC-286) |
| --- | --- |
| Seis quadrados num piso em 3D só de CSS | Uma cena 3D em Three.js, girando, com as partículas nas ligações |
| Sala acesa ou apagada | O que cada papel está fazendo agora, num tipo de uma lista fixa |
| Sem gráficos (a seção 6 da pesquisa anterior) | Colunas, linhas, área, funil, barras de meta e um medidor; nunca pizza |
| 4 números por negócio | 4 números, os 30 dias e o funil por negócio |
| Leitura de minuto em minuto | Leitura a cada 15 segundos, com as passagens desse intervalo |
| Sem as frentes | As frentes contra a meta, com quem a pôs e quando |

## 6. O protótipo 3: a grade, o espaço e a hierarquia (DEC-288)

O Jean aprovou a direção do protótipo 2 e pediu só afinar: mais espaço entre os blocos (as caixas dos negócios
encostavam nas de cima), menos coisa disputando o olho e as informações numa grade, com a mesma hierarquia em todo o
painel. Pesquisa feita em 05/12/2026.

- **Uma régua de 8 px.** Os sistemas de design da Atlassian, do CMS.gov (governo dos EUA) e do GitLab medem margem,
  espaço e tamanho em múltiplos de 8 px; o argumento é a consistência e menos decisões soltas. O Spec.fm e o artigo da
  Manifold (que usou a régua no painel dela) dizem o mesmo e lembram que o que importa manter são as margens e os
  espaços, e o conteúdo se ajusta ao que sobra. **No protótipo:** numa TV de 1080 linhas, 32 px de margem, 24 px entre
  os blocos (nas duas direções; antes eram 14 px na vertical e 21 px na horizontal), 24 px dentro dos blocos do meio e de
  baixo, 16 px dentro dos indicadores do alto e as três fileiras com 128, 552 e 288 px, medidos pela altura da TV; dentro
  dos blocos vale o meio passo (4 px), e a largura das colunas é o que sobra da TV.
- **Proximidade e alinhamento (Gestalt).** A Nielsen Norman Group: o que está perto é lido como do mesmo grupo, e o que
  está longe, como de outro. A Playfair Data e o guia do Cognos (IBM) aplicam isso ao painel: espaço igual entre os
  blocos e mais espaço dentro do grupo do que entre grupos não deixa o olho juntar o que não é junto. **No
  protótipo:** o espaço entre os blocos é sempre o mesmo e maior que o espaço entre as linhas de dentro; uma grade de
  24 colunas, com as bordas do alto, do meio e de baixo nas mesmas colunas; os dois negócios com a mesma largura e o
  mesmo desenho.
- **Hierarquia: o mais importante maior e no lugar de mais destaque.** Stephen Few (Information Dashboard Design;
  resenha da UXmatters) define o painel como o que se acompanha "de relance" e pede o mais importante maior e no alto;
  as diretrizes de autoria de painéis da Esri repetem. **No protótipo:** 5 tamanhos fixos (72, 48, 36, 28 e 22 px),
  sempre no mesmo papel: o "esperam você" é o maior e o primeiro; os números do alto em 48; os números dentro dos blocos
  em 36; todo título em 28, com a nota em 22.
- **Menos tinta que não é dado.** Few, a partir de Tufte: cada pixel ou mostra dado ou não, e o que não mostra sai ou
  fica apagado (bordas, linhas de grade, enfeites). **No protótipo:** o medidor em arco do teto vira uma barra fina; sai
  a linha com o número do topo dos gráficos de colunas; a diferença para ontem vai ao lado do número, e não no rótulo;
  na cena, o que fica fora (o Jean, a internet, os contatos, o n8n) leva só o nome, porque os números dele já estão no
  alto; a projeção da verba sai de cima da linha e vai escrita embaixo do gráfico.
- **Centro de comando: lido do fundo da sala, poucas prioridades por tela.** O artigo da EuroVis 2026 sobre
  visualização em salas de controle (King's College London) junta 15 diretrizes e lembra que mudança de tela pede
  cuidado com o mapa mental de quem já usa; a Activu (fornecedor) pede alto contraste, poucas prioridades disputando a
  mesma tela e cor e símbolo padronizados. **No protótipo:** a cena 3D e a ordem dos blocos ficam como no protótipo 2
  (o Jean já aprovou), só o espaço e a hierarquia mudam; o vermelho continua só no "esperam você".
- **A cena: legível sem mudar o conceito.** Os rótulos ficam numa placa escura e translúcida (antes, só a sombra do
  texto, que se perdia sobre as linhas) e procuram, entre 8 lugares em volta da esfera, o que menos cobre as esferas e os
  outros rótulos (cobrir uma esfera pesa mais que cobrir um rótulo); uma luz ambiente e uma do alto, fracas, dão volume
  às esferas, mantendo a cor de cada papel.

O antes e o depois de cada ajuste estão em [`capturas/antes-depois/`](capturas/antes-depois/).

## 7. O protótipo 4: menos cor, o 3D com acabamento e o layout medido (DEC-293)

O Jean não aprovou o protótipo 3 e pediu ajustes finos na mesma linha, sem trocar o conceito (o "sistema planetário"
que gira com as passagens): o 3D melhor na direção que estava seguindo (mais acabamento, profundidade, luz e movimento
suave), a interface mais limpa e menos colorida (cor só onde carrega sentido) e o layout verificado com rigor. Pesquisa
feita em 05/12/2026. Em cada item, primeiro o que a fonte diz (o fato) e depois, em "No protótipo", a escolha que
fizemos a partir dela (a opinião).

- **Cor só para destacar, e o fundo sempre o mesmo.** Stephen Few ("Practical Rules for Using Color in Charts",
  Perceptual Edge, 2008): o fundo é o mesmo em todo o quadro e sem degradê, porque o degradê muda como cada cor é
  vista; poucas cores; cor forte só para o que precisa saltar, e o resto em tons calmos e parecidos. **No protótipo:**
  sai o degradê azul atrás da cena (ela fica com o mesmo fundo dos outros blocos); sai a pílula verde da cerca (fica
  um ponto verde na nota do título, como a nota de todo bloco); a diferença para ontem (+4, +9) fica em cinza, porque o
  sinal já diz que subiu; a barra do teto e a da verba ficam em cinza claro e só viram cor de atenção perto do teto.
  Sobram, com sentido: o vermelho só no "esperam você", o verde com "✓" só na meta batida e o laranja com "freada" só na
  frente parada.
- **Cores saturadas cansam no fundo escuro.** O guia do tema escuro do Material Design (Google) pede cores menos
  saturadas sobre superfícies escuras, porque as saturadas "vibram" e perdem contraste de leitura. A paleta de dados do
  Carbon (IBM) mantém as cores de categoria numa mesma faixa de claridade, para nenhuma gritar mais que a outra. **No
  protótipo:** as 6 cores dos papéis ficam com a mesma claridade e o croma menor: o croma médio (OKLCH) caiu de 0,169
  para 0,130. A paleta nova passou no validador de paletas (contraste com o fundo, diferença entre as cores e as três
  formas de daltonismo; a pior diferença, a do deuteranope, ficou em 9,0, acima do mínimo) e continua sempre com o nome
  escrito ao lado.
- **Profundidade com névoa.** O manual do three.js (Fog): a névoa na cor do fundo faz o que está longe se apagar aos
  poucos, o que dá profundidade sem desenho a mais. **No protótipo:** névoa na cor do bloco, começando no meio da cena;
  o chão vira um disco que some na borda, com 3 órbitas finas, em vez da grade polar.
- **Sombra sem custo.** O manual do three.js (Shadows): sombra de verdade é cara, e em cena de muitos objetos o
  costume é a sombra falsa, um plano com uma mancha escura e macia sob cada objeto. **No protótipo:** cada esfera tem
  uma sombra de contato assim, o que a "assenta" no chão e mostra a altura dela.
- **A cor certa e a luz suave.** A documentação do three.js sobre o gerenciamento de cor e o mapeamento de tom (e a
  discussão do fórum do three.js sobre a mudança na versão 152): a saída em sRGB, as cores convertidas para o espaço
  linear e o mapeamento de tom ACES evitam o brilho estourado e as cores lavadas. **No protótipo** (three.js r128, a
  mesma versão do protótipo 3): a saída em sRGB, as cores convertidas, o ACES; uma luz do céu e do chão, uma principal e
  uma de contorno; o material das esferas com um pouco de brilho, para aparecer o volume.
- **Telas grandes.** O manual do three.js (Responsive): o desenho acompanha o tamanho real da tela e a densidade de
  pixels, com um limite, para não pesar. **No protótipo:** continua como no 3 (o desenho segue o tamanho da TV, com a
  densidade limitada).
- **Movimento suave.** A calm technology (seção 4) e as diretrizes de TV já pediam movimento que não chama o olho.
  **No protótipo:** os pontos de luz aceleram e freiam (em vez de andar em velocidade fixa); o halo de quem recebe
  acende e apaga aos poucos; o pulso ficou mais lento e mais curto; a câmera sobe e desce bem devagar (uma volta a cada
  90 s), o que dá profundidade sem distrair.
- **O layout medido, não só olhado.** Pelas mesmas regras da seção 6 (a régua de 8 px, a proximidade e a hierarquia),
  medimos o quadro com o Playwright em 1920 por 1080: margens, espaços entre os blocos, as colunas da grade, se algo
  passa da área de dentro do bloco, se algum texto é cortado, a linha dos números e dos rótulos do alto, o topo dos
  títulos, os tamanhos de letra e os rótulos da cena (uma amostra a cada 3 s, por 60 s). O resultado está no
  [`LEIA-ME.md`](LEIA-ME.md), seção "A medição"; o que a medição achou no protótipo 3 foi corrigido no 4.

O antes e o depois de cada ajuste estão em [`capturas/antes-depois/`](capturas/antes-depois/).

## 8. O protótipo 5: respiro, um 3D com mais vida e a sala de controle de bom gosto (DEC-295)

O Jean achou o protótipo 4 bonito e pediu quatro ajustes: mais respiro em tudo ("tudo muito próximo"), o 3D girando um
pouco mais rápido, um 3D ainda mais bonito e vivo numa tela sem toque e o painel inteiro um pouco mais "cyberpunk
moderno e de bom gosto", limpo e sem ficar colorido. O conceito do 3D, as passagens, os blocos e a trava 70 ficam.
Pesquisa feita em 05/12/2026. Em cada item, primeiro o que a fonte diz (o fato) e depois, em "No protótipo", a escolha
que fizemos a partir dela (a opinião).

### 8.1 Respiro

- **Proximidade agrupa, distância separa.** O princípio da proximidade (Nielsen Norman Group, seção 6) diz que o que
  está perto é lido como um grupo; quando tudo fica a poucos pixels, os grupos se confundem. A régua de 8 px (Spec.fm,
  seção 6) pede que os espaços sejam múltiplos de 8, em poucos degraus. **No protótipo:** o mesmo esquema, um degrau
  acima: margem da TV de 32 para 40 px, 32 px entre os blocos (antes 24) e 32 px dentro deles (antes 24); 24 px entre o
  título e o conteúdo (antes 16); 12 px entre o número e o rótulo do alto (antes 8); linhas de 48 px nos números dos
  negócios (antes 40) e de 32 px no funil (antes 28).
- **Menos itens, em vez de tudo menor.** As diretrizes de TV (seção 4) e a de salas de controle (FAA, Human Factors
  Design Standard, capítulo 5) dizem que a leitura de longe depende do tamanho, do contraste e da distância; encolher a
  letra para caber mais piora a leitura. **No protótipo:** os 5 tamanhos de letra continuam os mesmos, e cada negócio
  mostra 2 números na lista em vez de 4, sem perder dado: os abordados de hoje passam para o gráfico dos 30 dias (o
  número de hoje grande, sobre a última barra, com a diferença para ontem) e os leads dos 30 dias passam para o funil
  (a linha "leads", com a diferença). Na verba, o gasto do mês vira o número do bloco, como nos outros, e a projeção
  vira o rótulo do fim do eixo.

### 8.2 O giro

- **Movimento lento e contínuo cansa menos.** A calm technology e as diretrizes de movimento (seção 4) pedem que o
  movimento de fundo não chame o olho. **No protótipo:** uma volta a cada 120 s (antes 150 s): cerca de 25% mais
  rápido, ainda bem devagar; o movimento reduzido continua parando tudo.

### 8.3 Um 3D com mais vida numa tela sem toque

- **Brilho (bloom) contido.** O exemplo oficial do three.js de brilho seletivo e a discussão do fórum do three.js
  ("Selective UnrealBloomPass issues") mostram o brilho de verdade como um passo a mais depois do desenho, com o
  EffectComposer, que fica nos exemplos do three.js e não no arquivo principal. A cdnjs serve, na versão r128, só os
  arquivos principais (three.js, three.min.js e os módulos): sem o EffectComposer. **No protótipo:** o brilho é
  feito com luz somada (sprites com mistura aditiva), em duas camadas: um miolo perto da esfera e uma névoa larga e
  fraca; ele cresce quando o papel trabalha e dá um lampejo quando a passagem sai ou chega. Nenhuma fonte nova.
- **Contorno de luz (Fresnel).** O fórum do three.js ("Fresnel Shader or similar effect" e "How to create an
  atmospheric glow effect on surface of globe/sphere") descreve o contorno de atmosfera: uma esfera um pouco maior,
  desenhada por dentro (o lado de trás), transparente, com mistura aditiva, mais forte na borda; o mesmo fórum avisa
  que o efeito some com a câmera muito perto. **No protótipo:** cada papel tem esse contorno fino na cor dele (a câmera
  fica sempre longe, então o aviso não se aplica); é o único "neon" da cena.
- **Partículas e micro-interações sem toque.** A calm technology e as diretrizes de TV (seção 4): numa tela que só se
  olha, a vida vem do que muda sozinho e devagar, sem piscar. **No protótipo:** uma poeira de luz (220 pontos) sobe
  devagar em volta da empresa; cada passagem acende a ligação por onde passa e a apaga aos poucos; onde ela chega, uma
  onda fina se abre no chão (1,4 s) na cor de quem mandou; as esferas flutuam um pouco, cada uma no seu tempo; a
  partícula tem um miolo quase branco e um rastro de 6 pontos; uma moldura de marcas de régua gira devagar ao contrário
  e uma varredura muito fraca passa pelo chão a cada 24 s. Tudo para no movimento reduzido. Depois da revisão, os
  papéis ficaram mais perto do n8n e o que fica fora num anel menor, para a cena caber entre as duas faixas de rótulos
  (seção 8.5) e na altura do bloco.
- **Transição nos números.** As diretrizes de movimento (seção 4) pedem animação curta e que diga o que mudou. **No
  protótipo:** o número do alto que muda conta até o valor novo em 300 ms, desacelerando; no movimento reduzido, troca
  na hora.

### 8.4 A sala de controle de bom gosto

- **Interface de ficção com regra.** David Sheldon-Hicks (Territory Studio, que fez as telas de "The Martian",
  "Blade Runner 2049" e "Guardiões da Galáxia"), em entrevista ao Pushing Pixels: telas de ficção pedem rigor, e a
  interface leva o olho ao que importa na história. A análise de UX do HUD de Cyberpunk 2077 (Super Jump) põe o
  problema como o equilíbrio entre o estilo e a comunicação, e uma crítica do mapa (Pixso) aponta o excesso de ícones
  perto demais como o que atrapalha. **No protótipo:** o estilo vem de poucos elementos repetidos com regra (linhas
  finas de 1 px, dois cantos de mira em cada bloco, uma trama de pontos quase invisível no fundo), nunca de cor nova.
- **Vidro escuro, com parcimônia.** O Nielsen Norman Group ("Glassmorphism: Definition and Best Practices") diz que o
  vidro funciona usado com parcimônia, para dar profundidade, e que é preciso respeitar o contraste do que fica por
  cima; o guia da Axess Lab pede um fundo semitransparente atrás do texto, sem confiar só no desfoque. **No
  protótipo:** os blocos são de vidro escuro (74% opaco, com desfoque e um fio de luz no alto), sobre um fundo quase
  preto e calmo; o texto fica sempre sobre um fundo quase sólido, e os rótulos da cena têm a mesma plaqueta escura.
- **O fundo: a fonte pede cinza; aqui ele é escuro, por escolha.** O white paper do ASM Consortium ("Why Gray
  Backgrounds for DCS Operating Displays", Honeywell) diz que as telas de sala de controle são desenhadas para o
  operador ler bem, e não para serem "atraentes", e recomenda o fundo **cinza**, e não o preto, porque pouca diferença
  de luz entre a tela e a sala cansa menos o olho. É um contraponto, e não um apoio: a sala de controle tem luz acesa e
  gente olhando a tela por horas; esta TV fica numa sala com pouca luz, é olhada de passagem, e no OLED o pixel preto
  apaga e não gasta. Fica da fonte o resto: nada "atraente" que não ajude a ler. **No protótipo:** o fundo quase preto
  e liso, sem degradê forte, e a cor guardada para o sentido: uma cor contida por papel, o vermelho
  só no "esperam você" (o único brilho fora da cena, porque é o que pede ação), o verde com "✓" só na meta batida e o
  laranja com "freada" só na frente parada.
- **Tipografia técnica sem fonte de fora.** A MDN define `ui-monospace` como a fonte monoespaçada da interface do
  sistema; o Can I use mostra que nem todo navegador a reconhece, e o fórum de suporte da Mozilla relata texto caindo
  numa fonte com serifa quando ela falta, por isso a lista precisa de outras fontes depois. **No protótipo:** a fonte
  do sistema para o texto e os números grandes, e a monoespaçada do sistema (`ui-monospace`, depois SF Mono, Cascadia
  Mono, Roboto Mono, DejaVu Sans Mono, Menlo, Consolas e `monospace`) só no que é técnico: a hora, o "há 4 s", as notas
  dos títulos, os eixos, as contas das frentes e do funil e os números dos rótulos da cena. Nenhuma fonte de fora.

### 8.5 Os rótulos em faixas, com linha-guia (a revisão do protótipo 5)

- **O problema.** Com mais respiro, a cena ficou menor, e os rótulos colados às esferas passaram a cobrir as esferas
  dos outros papéis e o n8n, e a pular de lugar enquanto a cena gira; de longe, um rótulo ao lado da esfera errada
  parece ser dela.
- **A rotulagem pela borda.** Bekos, Kaufmann, Symvonis e Wolff ("Boundary labeling: Models and efficient algorithms
  for rectangular maps", Computational Geometry, 2007) descrevem os rótulos postos fora do desenho, nas bordas, cada
  um ligado ao seu ponto por uma linha-guia: o desenho fica livre, e a ligação não depende de o rótulo estar perto.
  **No protótipo:** os 6 papéis ficam em duas faixas fixas, à esquerda e à direita da cena, três em cada, na ordem da
  altura da esfera na tela (suavizada em meio segundo); cada rótulo tem uma linha de 1 px na cor do papel até a
  esfera, contornando o n8n e as outras esferas, e a mesma cor na borda. Dois papéis só trocam de faixa quando passam
  um do outro por mais de 40 px, e o rótulo que troca some e volta do outro lado, em vez de atravessar a cena. O que
  fica fora (o Jean, a internet, os contatos e o n8n) mantém o rótulo pequeno perto da esfera, num lugar que não cobre
  nada. Cada rótulo de papel tem o nome e os passos de hoje numa linha e, embaixo, o que está fazendo agora (a lista
  fixa da seção 3.1 do fluxo).

O antes e o depois de cada ajuste estão em [`capturas/antes-depois/`](capturas/antes-depois/), e a medição, no
[`LEIA-ME.md`](LEIA-ME.md).

## Fontes (consultadas em 05/12/2026)

- [New Relic, blog "Beyond the black box: next-gen agentic AI monitoring"](https://newrelic.com/blog/ai/beyond-the-black-box-next-gen-agentic-ai-monitoring)
  e [comunicado de 04/11/2025](https://www.businesswire.com/news/home/20251104183664/en/New-Relic-Launches-Agentic-AI-Monitoring-and-MCP-Server-Support);
  [documentação, "View AI agents"](https://docs.newrelic.com/docs/ai-monitoring/explore-ai-data/view-ai-agents/) (fornecedor)
- [Redpanda, "Visualize your agent network"](https://docs.redpanda.com/agentic-data-plane/monitor/agent-network/) (fornecedor)
- [GitKraken, documentação dos agentes (novembro de 2026)](https://help.gitkraken.com/gitkraken-desktop/agents/) e
  [blog "Why we stopped reading agent logs like a waterfall"](https://gitkraken.com/blog/why-we-stopped-reading-agent-logs-like-a-waterfall) (fornecedor)
- [NeuAIs, "Observatory"](https://demo-neuais-docs.pages.dev/platform/observatory) (documentação de demonstração)
- [3d-force-graph (Vasco Asturiano)](https://github.com/vasturiano/3d-force-graph) e
  [three-forcegraph](https://github.com/vasturiano/three-forcegraph)
- [sFlow-RT particle](https://github.com/sflow-rt/particle)
- [Microsoft Learn, dicas para um bom painel do Power BI](https://learn.microsoft.com/power-bi/create-reports/service-dashboards-design-tips)
- [Blog do Power BI, "The Art and Science of Effective Dashboard Design"](https://community.fabric.microsoft.com/t5/Power-BI-Updates-Blog/The-Art-and-Science-of-Effective-Dashboard-Design/ba-p/5175553)
- [Amazon, Fire TV: Design and User Experience Guidelines](https://developer.amazon.com/docs/fire-tv/design-and-user-experience-guidelines.html)
- [Android Developers, Design for TV](https://developer.android.com/design/ui/tv/guides/foundations/design-for-tv)
- [Microsoft, Designing for Xbox and TV](https://learn.microsoft.com/windows/apps/design/devices/designing-for-tv)
- [Smashing Magazine, Designing For TV (Part 2), setembro de 2025](https://smashingmagazine.com/2025/09/designing-tv-principles-patterns-practical-guidance/)
- [Klipfolio, painéis em telas grandes](https://www.klipfolio.com/articles/best-practices-large-screen-wallboard-tv-dashboard) (fornecedor)
- [Wikipédia, Calm technology](https://en.wikipedia.org/wiki/Calm_technology) e
  [Berkeley EECS, relatório técnico 2006-113](https://www2.eecs.berkeley.edu/Pubs/TechRpts/2006/EECS-2006-113.pdf)
- [MDN, prefers-reduced-motion](https://developer.mozilla.org/docs/Web/CSS/@media/prefers-reduced-motion) e
  [web.dev, Animation and motion](https://web.dev/learn/accessibility/motion)
- Protótipo 3 (DEC-288):
  [Atlassian, Spacing](https://atlassian.design/foundations/spacing),
  [CMS Design System, Spacing](https://design.cms.gov/foundation/spacing),
  [GitLab, Spacing](https://design.gitlab.com/product-foundations/spacing),
  [Spec.fm, 8-Point Grid](https://spec.fm/specifics/8-pt-grid),
  [Manifold, "Why Manifold uses an 8pt grid"](https://medium.com/manifoldco/why-manifold-uses-an-8pt-grid-b068e9287ba9),
  [Nielsen Norman Group, "Proximity Principle in Visual Design"](https://www.nngroup.com/articles/gestalt-proximity/),
  [Playfair Data, "Applying Gestalt Principles to Dashboard Design"](https://playfairdata.com/applying-gestalt-principles-to-dashboard-design/),
  [IBM Cognos, "How can I use proximity"](https://public.dhe.ibm.com/software/data/sw-library/cognos/mobile/C11/book/How_can_I_use_proximity.pdf),
  [UXmatters, resenha de "Information Dashboard Design" (Stephen Few)](https://uxmatters.com/mt/archives/2007/04/book-review-information-dashboard-design.php),
  [Esri, "Author effective dashboards"](https://doc.arcgis.com/en/dashboards/latest/reference/author-effective-dashboards.htm),
  [EuroVis 2026, visualização em salas de controle (King's College London)](https://kclpure.kcl.ac.uk/ws/files/367867010/egPublStyle_EuroVis2026_ControlRoomVisualization_ACCEPTED.pdf) e
  [Activu, painéis de centro de operações](https://www.activu.com/security-operations-center-dashboard-best-practices-a-checklist-for-critical-situational-awareness/) (fornecedor)
- Protótipo 4 (DEC-293):
  [Stephen Few, "Practical Rules for Using Color in Charts" (Perceptual Edge, 2008)](https://www.perceptualedge.com/articles/visual_business_intelligence/rules_for_using_color.pdf),
  [Material Design, Dark theme](https://m2.material.io/design/color/dark-theme.html),
  [IBM Carbon, Data visualization: color palettes](https://carbondesignsystem.com/data-visualization/color-palettes/),
  [three.js manual, Fog](https://threejs.org/manual/#en/fog),
  [three.js manual, Shadows](https://threejs.org/manual/#en/shadows),
  [three.js manual, Responsive Design](https://threejs.org/manual/#en/responsive),
  [three.js, Color management](https://threejs.org/docs/#manual/en/introduction/Color-management) e
  [fórum do three.js, "Updates to color management in three.js r152"](https://discourse.threejs.org/t/updates-to-color-management-in-three-js-r152/50791)
- Protótipo 5 (DEC-295):
  [three.js, exemplo do brilho seletivo (webgl_postprocessing_unreal_bloom_selective)](https://threejs.org/examples/webgl_postprocessing_unreal_bloom_selective.html),
  [fórum do three.js, "Selective UnrealBloomPass issues"](https://discourse.threejs.org/t/selective-unrealbloompass-issues/9331),
  [cdnjs, arquivos do three.js r128](https://api.cdnjs.com/libraries/three.js/r128?fields=files),
  [fórum do three.js, "Fresnel Shader or similar effect"](https://discourse.threejs.org/t/fresnel-shader-or-similar-effect/9997),
  [fórum do three.js, "How to create an atmospheric glow effect on surface of globe/sphere"](https://discourse.threejs.org/t/how-to-create-an-atmospheric-glow-effect-on-surface-of-globe-sphere/32852),
  [fórum do three.js, "Glow effect disappears when the camera is near"](https://discourse.threejs.org/t/glow-effect-disappears-when-the-camera-is-near/40878),
  [Pushing Pixels, entrevista com David Sheldon-Hicks (Territory Studio)](https://www.pushing-pixels.org/2014/08/07/the-craft-of-screen-graphics-and-movie-user-interfaces-interview-with-david-sheldon-hicks-of-territory-studio.html),
  [Super Jump, "A UX analysis of Cyberpunk 2077's HUD"](https://medium.com/super-jump/a-ux-analysis-of-cyberpunk-2077s-hud-f74afe6b9961),
  [GDC Vault, "User Interface in Cyberpunk 2077"](https://gdcvault.com/play/1034160/User-Interface-in-Cyberpunk-2077),
  [Pixso, análise da interface de Cyberpunk 2077](https://pixso.net/tips/cyberpunk-ui/) (fornecedor),
  [Nielsen Norman Group, "Glassmorphism: Definition and Best Practices"](https://www.nngroup.com/articles/glassmorphism/),
  [Axess Lab, "Glassmorphism Meets Accessibility: Can Glass Be Inclusive?"](https://axesslab.com/glassmorphism-meets-accessibility-can-frosted-glass-be-inclusive/),
  [FAA, Human Factors Design Standard, capítulo 5 (telas)](https://hf.tc.faa.gov/hfds/download-hfds/hfds_pdfs/Ch5_Displays_and_printers.pdf),
  [ASM Consortium, "Why Gray Backgrounds for DCS Operating Displays" (Honeywell, 2011)](https://process.honeywell.com/content/dam/process/en/documents/document-lists/doc_asm-consortium/white-papers/February%2028%202011%20-%20Why%20Gray%20Backgrounds%20for%20DCS%20Operating%20Displays.pdf),
  [MDN, generic-family (ui-monospace)](https://developer.mozilla.org/en-US/docs/Web/CSS/generic-family),
  [Can I use, ui-monospace](https://caniuse.com/mdn-css_properties_font-family_ui-monospace) e
  [Mozilla Support, "ui-monospace breaks monospace"](https://support.mozilla.org/da/questions/1397254);
  na revisão, [Bekos, Kaufmann, Symvonis e Wolff, "Boundary labeling: Models and efficient algorithms for rectangular maps" (Computational Geometry, 2007)](https://doi.org/10.1016/j.comgeo.2006.05.003)
