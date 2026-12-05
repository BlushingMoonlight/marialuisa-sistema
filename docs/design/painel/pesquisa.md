# Pesquisa: o painel de TV

A pesquisa de design do painel de TV da Maria Luísa, o passo 2 do ADR 0004 do `saas-standards`. Foi feita em 05/12/2026,
depois do fluxo ([`docs/fluxo/painel.md`](../../fluxo/painel.md)) e antes do protótipo ([`LEIA-ME.md`](LEIA-ME.md)). A
segunda rodada é a DEC-286: o Jean não aprovou o primeiro protótipo ("muito simples, feinho") e pediu uma cena 3D, o
fluxo entre os agentes ao vivo, o que cada um faz agora, gráficos e as metas de cada frente, "parecendo um Power BI".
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

## 5. O que muda em relação ao primeiro protótipo

| Antes (DEC-281) | Agora (DEC-286) |
| --- | --- |
| Seis quadrados num piso em 3D só de CSS | Uma cena 3D em Three.js, girando, com as partículas nas ligações |
| Sala acesa ou apagada | O que cada papel está fazendo agora, num tipo de uma lista fixa |
| Sem gráficos (a seção 6 da pesquisa anterior) | Colunas, linhas, área, funil, barras de meta e um medidor; nunca pizza |
| 4 números por negócio | 4 números, os 30 dias e o funil por negócio |
| Leitura de minuto em minuto | Leitura a cada 15 segundos, com as passagens desse intervalo |
| Sem as frentes | As frentes contra a meta, com quem a pôs e quando |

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
