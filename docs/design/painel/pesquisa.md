# Pesquisa: o painel de TV

A pesquisa de design do painel de TV da Maria Luísa (o passo 2 do ADR 0004 do `saas-standards`, DEC-281), feita em
05/12/2026, depois do fluxo ([`docs/fluxo/painel.md`](../../fluxo/painel.md)) e antes do protótipo
([`LEIA-ME.md`](LEIA-ME.md)). Para quem desenha e constrói a página no `marialuisa-painel` e para o revisor. Cada
achado diz a fonte e o que ele muda no protótipo.

## 1. A TV é lida de longe e de passagem

- **Pouca coisa na tela, grande e espaçada.** As diretrizes de TV da Amazon pedem simplicidade, pouca informação por
  tela e elementos grandes e afastados o bastante para ler de longe. O Google, no "Design for TV" do Android, e a
  Microsoft, no "Designing for Xbox and TV", dizem o mesmo: a letra é medida pela leitura à distância, não pela tela do
  computador.
- **A distância muda de casa para casa.** A Wikipédia ("10-foot user interface") lembra que os "3 metros" são uma
  convenção, e que a medida certa é em alturas da imagem. O tamanho do texto vai em proporção da altura da tela (`vh`),
  não em pixels fixos: a mesma página serve numa TV de 43 ou de 65 polegadas.
- **Poucos tamanhos de letra.** A Smashing Magazine (setembro de 2025) diz que uma escala de 5 ou 6 tamanhos dá conta
  de uma interface de TV. O protótipo usa 5.
- **No protótipo:** o menor texto fica em 2,2% da altura da tela (cerca de 24 px numa TV de 1080 linhas, o mínimo que
  os guias de TV citam), e o número principal em 11%.

## 2. Um painel de parede mostra poucos números

- **Os números que dizem se vai bem, e nada mais.** O Google, no capítulo "Monitoring Distributed Systems" do livro de
  SRE, pede que o painel de quem olha de longe mostre poucos sinais, e que o detalhe fique onde se age. O plano da Maria
  já segue isso (seção 7.12 do `docs/planos/maria-funcionaria.md`).
- **Arredondar e cortar o que sobra.** A Geckoboard (guia de boas práticas de painéis) e a Klipfolio (painéis em telas
  grandes) pedem números grandes, sem precisão desnecessária, e uma versão própria para a TV, só com o essencial. São
  fontes de fornecedor: valem como prática de mercado, não como estudo.
- **No protótipo:** no máximo 4 números por negócio, a verba em reais sem centavos e nenhuma tabela.

## 3. O que pede ação vem primeiro, e sozinho

- **Tecnologia calma.** Mark Weiser e John Seely Brown descreveram a tecnologia que fica na periferia da atenção e só
  vem para o centro quando precisa; Amber Case, no livro "Calm Technology", pede a menor atenção possível e a periferia
  que informa sem sobrecarregar.
- **O que se vê num relance.** O relatório técnico de Berkeley sobre telas periféricas (EECS-2006-113) define a tela
  "de relance" como a que se entende com pouco esforço, mesmo com a atenção dividida.
- **No protótipo:** o "esperam você" é o único número que ganha a cor de alerta, e só quando é maior que zero; o resto
  fica calmo. Quando nada espera, a frase diz isso, sem alerta.

## 4. O movimento: vivo, mas devagar

- **A empresa trabalhando.** A DEC-219 pede um panorama em 3D sempre em movimento. O movimento mostra que os papéis
  trabalham (uma pulsação lenta em quem fez algo na última hora), não enfeita.
- **LCD não marca como OLED, mas a imagem parada por horas ainda deixa resto.** Os guias de sinalização digital
  (DEV Community, "8 practical ways to reduce LCD image retention") pedem transições lentas e um fundo que se mexe
  devagar. A TV é LCD (DEC-223): o protótipo desloca a cena inteira poucos pixels a cada minuto.
- **Movimento reduzido.** O `prefers-reduced-motion` (MDN; web.dev, "Animation and motion") vem da configuração do
  aparelho: com ele ligado, o protótipo tira a pulsação e o giro e deixa só o deslocamento lento, que não dá enjoo.

## 5. A TV fica sozinha

- **Sem rede, o número velho com a hora.** Um painel que fica em branco quando a rede cai não diz nada; o que ficou e
  a hora dele dizem. A Klipfolio lembra que TVs com navegador próprio e computadores pequenos podem não dar conta: por
  isso a página é leve (sem biblioteca de 3D, só CSS) e roda no navegador de um notebook.
- **A entrada uma vez só.** O mesmo padrão do painel do RXSync (o código, a sessão e o aparelho lembrado), adaptado ao
  WhatsApp do Jean (seção 4 do fluxo).

## 6. O que não entrou

- **Gráficos.** Um gráfico de linha pede leitura de perto; a TV mostra o número e, no máximo, a seta do dia anterior
  (fica para depois, se o Jean quiser).
- **Rodízio de telas.** Uma tela que troca sozinha faz quem passa perder o número que procurava; tudo cabe numa só.
- **Som.** Nenhum: a TV fica numa sala com gente.

## Fontes (consultadas em 05/12/2026)

- [Amazon, Fire TV: Design and User Experience Guidelines](https://developer.amazon.com/docs/fire-tv/design-and-user-experience-guidelines.html)
- [Android Developers, Design for TV](https://developer.android.com/design/ui/tv/guides/foundations/design-for-tv)
- [Microsoft, Designing for Xbox and TV](https://learn.microsoft.com/windows/apps/design/devices/designing-for-tv)
- [Wikipédia, 10-foot user interface](https://en.wikipedia.org/wiki/10-foot_user_interface)
- [Smashing Magazine, Designing For TV: Principles, Patterns And Practical Guidance (Part 2), setembro de 2025](https://smashingmagazine.com/2025/09/designing-tv-principles-patterns-practical-guidance/)
- [Google, Site Reliability Engineering, "Monitoring Distributed Systems"](https://sre.google/sre-book/monitoring-distributed-systems/)
- [Geckoboard, data dashboards best practices](https://www.geckoboard.com/learn/guides/data-dashboards-best-practices) (fornecedor)
- [Klipfolio, best practices for displaying dashboards on large screens](https://www.klipfolio.com/articles/best-practices-large-screen-wallboard-tv-dashboard) (fornecedor)
- [Wikipédia, Calm technology](https://en.wikipedia.org/wiki/Calm_technology)
- [Berkeley EECS, relatório técnico 2006-113, telas periféricas de relance](https://www2.eecs.berkeley.edu/Pubs/TechRpts/2006/EECS-2006-113.pdf)
- [DEV Community, 8 practical ways to reduce LCD image retention](https://dev.to/alan12/building-247-digital-signage-systems-8-practical-ways-to-reduce-lcd-image-retention-3c2o) (opinião)
- [MDN, prefers-reduced-motion](https://developer.mozilla.org/docs/Web/CSS/@media/prefers-reduced-motion) e
  [web.dev, Animation and motion](https://web.dev/learn/accessibility/motion)
