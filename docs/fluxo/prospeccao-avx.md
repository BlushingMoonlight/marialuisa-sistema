# Fluxo: a empresa de agentes prospectando também para a AVX

O pedido do Jean de 17/12/2026: a empresa de agentes (a Pesquisadora, a Supervisora, a Revisora, a Analista, a
Diretora e a Maria) passa a prospectar também para a AVX, completa e natural como a da RXSync. Para quem constrói e
para o revisor de cada PR. Segue o método de [LEIA-ME.md](LEIA-ME.md): só o fluxo, sem visual. O que é igual à empresa
de hoje ([empresa.md](empresa.md)) e à prospecção ([prospeccao.md](prospeccao.md)) só é citado aqui.

**Estado:** aprovado pelo Jean em 17/12/2026, com as sugestões aceitas de antemão (DEC-460), e a construir, em partes
paralelas (seção 13), e a Política da AVX já saiu (seção 11). Até a construção sair, nada muda no que roda: a AVX fica só com o site (DEC-331), não prospecta
(DEC-336) e a cerca recusa a frente da AVX (`avx_so_site`, trava 108). A construção muda a DEC-331 e a DEC-336 só na
prospecção: o site continua chegando direto à Maria como hoje (seção 3.8 de [negocios.md](negocios.md)).

## 1. O que muda, em uma frase

A cerca passa a ter frentes de dois negócios, cada uma com o seu público, a sua abertura, o seu manual, a sua parte da
verba e a sua métrica, sem nada passar de um negócio para o outro (trava 82). O resto da empresa (os papéis, a cota, os
freios, a Revisora, a escalada, o diário, o CRM) é o mesmo, com a AVX dentro.

```mermaid
flowchart TD
  J["O Jean aprova a cerca no Projeto"] --> C["A cerca"]
  C --> PR["Parte da RXSync<br/>verba própria, métrica: clínica cadastrada ou reunião"]
  C --> PA["Parte da AVX<br/>verba própria, métrica: reunião com a equipe"]
  PR --> FR["Frentes da RXSync<br/>clínicas e consultórios"]
  PA --> FA["Frentes da AVX<br/>escritórios e construtoras, só nas cidades do Jean"]
  FR --> Q["A mesma cota: 15 abordagens novas por dia,<br/>repartidas pela vez entre as frentes"]
  FA --> Q
  Q --> M["A Maria, com o manual e o conhecimento<br/>só do negócio da frente"]
```

## 2. O público, a região e a oferta

| Item | O que vale | Por quê |
| --- | --- | --- |
| Público | só empresas: escritórios de arquitetura, escritórios de design de interiores, construtoras e incorporadoras de alto padrão | o público da DEC-133 e do material para arquitetos (DEC-177); quem anuncia o serviço publicamente (DEC-103) |
| Fora | pessoa física a frio, nunca: o morador chega só pelo site, como hoje (DEC-331) | o legítimo interesse vale para a oferta ligada à atividade da empresa ([prospeccao.md](prospeccao.md), seção 3) |
| Região | Balneário Camboriú, Itapema, Itajaí, Florianópolis e Joinville | a AVX é sediada em Florianópolis, e o prazo e o check-up fora de SC esperam o Jean (DEC-133, DEC-265) |
| Oferta | só a reunião com a equipe da AVX, gratuita e sem compromisso, como diz o material; a planta só na reunião, nunca pedida nem recebida na conversa | o material termina nela; na AVX, o próximo passo é sempre a reunião (DEC-133, DEC-319) |
| Nunca | preço, valor, desconto, condição, comissão ou reserva técnica (a RT só se perguntarem, como o manual já diz) | fechar e valor são do Jean (DEC-002); a trava 42 retém valor da AVX |

Os nichos da AVX, na lista dos nichos da empresa, com o negócio `avx`: `escritorios de arquitetura`,
`escritorios de design de interiores` e `construtoras e incorporadoras`. Cada um tem o seu roteiro e a sua primeira
rodada. O de arquitetura já tem o teste de legítimo interesse
([`docs/juridico/legitimo-interesse-arquitetura.md`](../juridico/legitimo-interesse-arquitetura.md)); os de design
de interiores e de construtoras e incorporadoras saíram na parte 4, no mesmo molde. A versão aprovada pelo Jean e a data ficam na
lista (a `ml.testes_li`, DEC-553), só como registro: nada sai por causa dela. A ordem: arquitetura primeiro, depois design de interiores, depois construtoras e incorporadoras.

## 3. A abertura, o roteiro e a primeira rodada

Nada se inventa (trava 126): cada nicho só usa a abertura testada dele, a do roteiro que o Jean aprovou e que já saiu
numa prospecção. A AVX não tem nenhuma hoje.

```mermaid
flowchart TD
  A["O roteiro do nicho, escrito a partir do material para arquitetos<br/>e do manual da AVX"] --> B["O Jean aprova o texto no PR do manual"]
  B --> C["O Jean liga o avx.prospeccao"]
  C --> D["Primeira rodada do nicho como missão de prospecção, no Projeto:<br/>a busca, a lista, o lote e o pode do Jean"]
  D --> E{"A abertura saiu?"}
  E -->|"sim"| F["Vira a abertura testada do nicho, no negócio avx"]
  F --> G["O Jean põe a frente da AVX na cerca"]
  G --> H["A empresa segue sozinha, na cota"]
```

- **De onde sai o texto:** do material para arquitetos (a automação que não muda o projeto, a tecnologia que some na
  arquitetura, a obra que não atrasa, o suporte que é da AVX e não do arquiteto, a reunião com a equipe) e do
  "Com quem e para onde" do `manuais/negocio_avx.md`. As frases de redação fechada entram como estão, com a vírgula no
  lugar do travessão (DEC-107).
- **As duas aberturas** (DEC-105): a A pelo ângulo do projeto ("a automação que não desenha por cima do seu projeto"), a
  B pelo do cliente que liga para o arquiteto quando algo para (o suporte é da AVX). Cada uma com o nome dela e a AVX,
  por que escolheu aquele escritório e uma pergunta aberta sobre o trabalho dele; curta, sem emoji, sem link, sem citar
  a IA nem o Jean, com a origem "do Google" (os limites do `CLAUDE.md`, trava 36, DEC-347). Na construtora e
  incorporadora, o ângulo é o empreendimento de alto padrão e o que deixar previsto na obra (a ficha técnica).
- **Como o roteiro chega ao banco:** o roteiro de cada nicho fica no `manuais/negocio_avx.md`, aprovado pelo Jean no
  PR. Antes da primeira rodada, o Projeto faz a pesquisa do nicho, como sempre (DEC-105), e monta o roteiro a partir do
  do manual, sem trocar o texto aprovado; o "criar missão" grava a versão na `ml.roteiros` com o negócio `avx` e o
  nicho, e é essa versão que vira a abertura testada depois de sair.
- **A abertura é por negócio e por nicho:** a da RXSync nunca vai a uma frente da AVX, nem a da AVX a uma da RXSync
  (`ml.roteiros` já guarda o negócio; a leitura da abertura confere os dois).
- **A construtora como público:** o "nunca cite construtora" do manual da AVX continua para o portfólio e as obras (ela
  nunca diz que a AVX trabalhou com tal construtora); falar com a construtora que é o contato da conversa é outra coisa
  e pode.
- **As objeções do roteiro**, só com o que está no material e no manual: "já tenho um eletricista ou integrador" (o
  ponto único de contato e o suporte da AVX); "meu cliente não pede automação" (a tecnologia some na arquitetura, só o
  resultado aparece); "a obra já está adiantada" (a ficha técnica diz o que ainda dá para deixar previsto em cada ambiente); "e se
  cair a internet" ("processamento 100% local, a casa funciona com ou sem internet"); "quanto custa" ou "qual a RT" (a
  equipe trata na reunião, sem número); "vocês atendem a minha cidade" (no Sul, a equipe confirma na reunião).
- **Quando chamar o Jean** (o lead): a pessoa aceita a reunião, quer mandar uma planta, pergunta de valor,
  orçamento ou RT, pede o material por e-mail (DEC-158), ou conta uma obra de alto padrão em fase de projeto.

## 4. A conversa até a reunião

A mesma da seção 6 de [prospeccao.md](prospeccao.md), com o manual de prospecção, o de vendas e o da AVX, e o roteiro
do nicho. O que é próprio da AVX:

```mermaid
flowchart TD
  R["Resposta do escritório"] --> S{"Pediu para sair?"}
  S -->|"sim"| BL[("Bloqueio para sempre, confirmação, fim")]
  S -->|"não"| E["Escuta primeiro: só o tipo de projeto e a fase da obra (DEC-392, trava 68)"]
  E --> Q{"Em que pé está?"}
  Q -->|"sem interesse"| SI["Agradece, sem insistir; sem_interesse na AVX"]
  Q -->|"quer entender melhor"| MA["Responde pelo roteiro; o material para arquitetos pela biblioteca, quando cabe (DEC-401)"]
  Q -->|"não é comigo"| QD["Pergunta quem cuida dos projetos (a indicação de quem decide)"]
  Q -->|"o que o roteiro chama de lead"| LE["Oferece a reunião com a equipe pelos 2 horários livres da agenda (DEC-384)"]
  MA --> Q
  LE --> FI[("A ficha de passagem: o escritório, o tipo de obra, a fase, quem decide, tem planta: sim ou não, o próximo passo")]
  FI --> AV["Aviso ao Jean, na hora, com a marca AVX; ele confirma a reunião"]
```

- **Só o escritório, nunca o cliente dele** (trava 68, DEC-339): a escuta fica no tipo de projeto e na fase da obra;
  ela nunca pergunta nem guarda o nome, o endereço, a casa ou a vida do cliente do escritório. A planta é só da reunião
  com a equipe: ela nunca pede nem recebe planta na conversa; se a pessoa mandar uma, o arquivo vai ao Jean sem a IA
  ler, e ela responde que a equipe vê na reunião.
- **O tom:** o do manual da AVX, de quem entende de projeto: o assunto é iluminação e cortinas pensadas no projeto, não
  "tecnologia"; o melhor momento é o projeto executivo, antes do forro e da marcenaria; a promessa é não expor o
  arquiteto diante do cliente. No máximo 2 ou 3 perguntas na conversa toda (DEC-270).
- **Para fora, a equipe** (trava 101): "a equipe da AVX, que cuida pessoalmente de cada projeto", só na primeira vez;
  nunca o nome do Jean.
- **A indicação de quem decide** (DEC-196, trava 55): igual à RXSync. Quando o escritório (quase sempre a recepção)
  passa o número de quem cuida dos projetos, o servidor anota no CRM, põe a pessoa na mesma missão com a primeira
  mensagem que cita quem indicou, num lote que espera o ok do Jean, e avisa o Jean.
- **O material:** "AVX, material para arquitetos" ao escritório de arquitetura e de interiores, "AVX, ficha técnica" à
  construtora; nunca na primeira mensagem, um por vez (DEC-401).
- **Depois do fim da missão** (DEC-178, trava 47) e **a frio, uma vez só** (DEC-391): iguais à RXSync. Quem já recebeu
  a frio da AVX antes da DEC-331 não recebe outra.

## 5. O CRM

O mesmo funil do [crm.md](crm.md), com a marca AVX: a empresa entra como contatado quando a abertura sai, vira
conversando quando responde e segue até a reunião. A pessoa e a empresa são uma só em todas as missões; o escritório
que já é contato do site da AVX (seção 3.8 de [negocios.md](negocios.md)) não entra numa prospecção (a lista recusa
quem tem missão aberta ou já falou com a marca). O retorno de quem disse "depois" segue a seção 4 do CRM.

Uma marca não aborda a frio quem já é contato da outra: a abordagem a frio da AVX recusa quem já é contato da RXSync, e
o inverso, salvo quando o Jean indica a pessoa na missão dele (DEC-342). Construído no `sql/247` (DEC-496): a
`ml.contato_da_outra_marca` e o motivo `contato_da_outra_marca`, na lista inteira e no "pular recusados".

## 6. A cerca, as frentes e a verba

| Campo da cerca | Hoje | Com a AVX |
| --- | --- | --- |
| frentes | só da RXSync; a da AVX é recusada (`avx_so_site`) | cada frente com o seu negócio (a `ml.frentes` já tem a coluna); a recusa `avx_so_site` sai e, no lugar, a frente da AVX só entra com o `avx.prospeccao` ligado |
| região ou cidades | a região ou as frentes do Jean | a RXSync como hoje; a AVX só nas cidades que o Jean der: a Diretora não abre frente da AVX |
| verba do mês e teto do dia | uma só, dentro dos R$ 600 e dos R$ 40 (DEC-343) | o mesmo teto, partido em duas partes, uma por negócio; a frente para o trabalho novo quando a parte do negócio dela acaba, sem usar a do outro; as respostas seguem |
| a cota de abordagens | 15 por dia, 5 por horário, repartidas pela vez (DEC-423) | a mesma cota, sem aumento, repartida pela vez entre todas as frentes dos dois negócios |
| a meta e a amostra | uma meta por frente (DEC-288) | igual; a frente da AVX é julgada pela métrica da AVX |
| o que a Analista pode mudar | a A ou a B da abertura do nicho e a pausa de uma frente | igual, dentro do negócio da frente |

- **A verba:** a AVX começa com 30% do teto (R$ 180 por mês e R$ 12 por dia) e a RXSync com 70%. Só o Jean muda a
  divisão, no "bora trabalhar" ou no "mudar verba e meta". A Diretora move verba entre as frentes de um mesmo negócio e
  nunca entre os negócios, porque as métricas não se somam (DEC-207). O gasto de cada parte é o do diário de bordo das
  frentes dela; o gasto sem frente (as respostas, o Projeto) conta só no teto total, como hoje.
- **Mensagens do Jean para ligar:** 2 (o pedido e o "pode" da cerca com as duas partes), como hoje.

## 7. O que muda em cada papel

| Papel | Com a AVX |
| --- | --- |
| Diretora | o plano com as duas partes separadas: as frentes, a verba e a hipótese de cada negócio; nas frentes da AVX, só a decisão (seguir, testar, pausar) e a verba, dentro das cidades do Jean; nicho novo da AVX só como pergunta ao Jean |
| Pesquisadora | a ficha do lead da AVX: o escritório ou a construtora, a cidade, o tipo de obra que mostra (residencial de alto padrão), o site, só das fontes de sempre (DEC-216); nunca o celular pessoal |
| Maria | fala pela AVX com o manual e o conhecimento só da AVX: escuta primeiro e chega à reunião quando fizer sentido (DEC-392); o material pela biblioteca (DEC-401); "a equipe", nunca o Jean (trava 101) |
| Revisora | os mesmos vereditos, com os casos da AVX: sem valor, sem desconto, sem claim fora da redação fechada, sem o nome da RXSync na conversa da AVX (e o inverso), sem prometer cidade, prazo fora do Sul nem parceiro |
| Supervisora | as mesmas 3 saídas; escala ao Jean a pergunta de valor, de RT ou comissão, de prazo fora do Sul e o pedido de reunião sem horário livre |
| Analista | julga a frente da AVX pela reunião com a equipe e só mexe na A ou na B da abertura da AVX |

## 8. As travas

| Trava | O que muda |
| --- | --- |
| 108 | sai "a AVX não entra no bora trabalhar" e a recusa `avx_so_site`; fica tudo o que é do site (a porta do 95, a resposta uma vez), e os contatos da prospecção antiga da AVX continuam só para responder |
| 126 | a abertura testada é por negócio e por nicho; a cota de 15 por dia fica a mesma, para os dois negócios juntos |
| 60 | o nicho da frente pode ser o de um roteiro aprovado da RXSync ou da AVX, sempre do mesmo negócio da frente |
| 138 (nova) | a frente leva o negócio, e tudo dela é desse negócio: a busca, a ficha, a abertura, o manual, o conhecimento, a verba, a métrica e o aviso; o banco recusa a mistura, e a Diretora não cria frente da AVX |
| 139 (nova) | a verba é separada por negócio: a frente para o trabalho novo quando a parte do negócio dela acaba, e só o Jean muda a divisão |
| 140 (nova) | a AVX só prospecta empresas, nos nichos da AVX da lista e nas cidades que o Jean der; a missão de prospecção da AVX e a frente da AVX só com o `avx.prospeccao` ligado (desligado ao nascer, trava 87) |

Continuam iguais: o opt-out na hora e para sempre, a origem de cada contato, a frio uma vez só (DEC-391), a janela, os
freios, o teto de gasto, a trava 42, a trava 68 (só o escritório, nunca o cliente dele) e a trava 82.

## 9. Os avisos ao Jean

- **O lead e a reunião da AVX:** o aviso de sempre, com a marca AVX no começo, e a ficha de passagem com o checklist da
  reunião; quem confirma a reunião é ele (DEC-137, trava 32).
- **A indicação de quem decide:** o aviso com o lote para o ok, como na RXSync.
- **O resumo do dia** (o relatório do 78 e o resumo da seção 3.10 de [negocios.md](negocios.md)): um bloco por negócio,
  só com números, nunca somados.
- **A parte da verba acabou:** um aviso por dia, dizendo qual negócio parou o trabalho novo e que o outro segue.
- **O plano da semana:** as duas partes separadas no mesmo plano; ele veta como hoje ("veta o plano N").
- **Os freios e o número fora do ar:** como hoje; o número caído para as frentes dos dois negócios, porque o número é
  um só.

## 10. A medição e o painel

| Negócio | A métrica (DEC-207) | O que também se olha |
| --- | --- | --- |
| RXSync | clínica cadastrada ou reunião marcada | como hoje |
| AVX | reunião marcada com a equipe | as respostas, os pedidos para sair, o custo por reunião e qual abertura (A ou B) levou a ela |

A amostra mínima e a barra começam iguais às da RXSync (50 contatos; ao menos 1 reunião a cada 50 e menos de 3 pedidos
para sair) e são revistas na 4ª semana (DEC-222). O painel de TV já mostra cada negócio separado ([painel.md](painel.md),
linha 4): a AVX entra com os abordados, os leads e as reuniões, como a RXSync.

## 11. A Política da AVX

O parágrafo que a DEC-226 pede (que a AVX contata empresas a partir do número comercial publicado no Google, com que
finalidade, por quanto tempo guarda e como pedir para sair) já saiu no `avxautomacao#86`, na versão 11 da Política,
aprovada pelo Jean em 17/12/2026. Não é mais parte da construção.

## 12. As mensagens do Jean

Do fim da construção até a empresa trabalhar para a AVX (o "liga" só com a Política no ar, seção 11): 2 para ligar
o `avx.prospeccao` (o pedido e o "pode"), 3 na
primeira rodada de cada nicho (o pedido da pesquisa, o "manda as primeiras" com o intervalo e o "pode") e 2 na cerca
(o "bora trabalhar" com a frente da AVX e o "pode").

## 13. Construção em partes paralelas

Quatro partes independentes, cada uma num agente e num PR, sem mexer nos arquivos das outras. Os arquivos que todas
tocam só no fim (o `docs/decisoes.md`, com a DEC da parte no topo; o `docs/travas.md`, só a linha da trava da parte; e
o `docs/indice.md`, gerado) se resolvem assim: cada parte escreve só o seu bloco, e quem entra depois atualiza com a
`main` e roda `node scripts/indice.mjs --gravar` de novo. A ordem do Merge: 4 quando quiser; 1, depois 2, depois 3. A
empresa só fala pela AVX depois das quatro e do "liga" do Jean.

| Parte | O que faz | Arquivos | Números reservados |
| --- | --- | --- | --- |
| 1. A cerca e a verba (travado) | o touch point `avx.prospeccao` construído e desligado, a `ml.bora_trabalhar` aceita a frente da AVX só com ele ligado (sai o `avx_so_site`), a lista dos nichos guarda o negócio do roteiro, a parte da verba por negócio (na cerca e na `ml.frentes_do_dia`), a Diretora sem frente nova da AVX (na `ml.gravar_plano`), o relatório do 78 por negócio e o aviso da parte que acabou (o 30); as travas 60, 108 e 126 | `sql/222_prospeccao_avx_cerca.sql`, `testes/banco/223_prospeccao_avx_cerca.sql`, `docs/fluxo/empresa.md`, `n8n/74 - Empresa - Bora trabalhar.json`, `n8n/78 - Empresa - Trabalho do dia.json`, `n8n/30 - Avisos - Avisar o Jean.json` | `sql/222`, a decisão 461, travas 138 e 139 |
| 2. A missão da AVX | o "criar missão" de prospecção com o negócio `avx` só com o `avx.prospeccao` ligado e só nos nichos da AVX (substitui a DEC-336; o touch point vem da parte 1), os três nichos da AVX na lista, as instruções do Projeto (a recusa nova no lugar do `avx_so_site`, a AVX entre os negócios com manual) | `sql/223_prospeccao_avx_missao.sql`, `testes/banco/222_prospeccao_avx_missao.sql`, `docs/fluxo/prospeccao.md`, `docs/fluxo/negocios.md`, `manuais/projeto_detalhe.md`, `manuais/projeto.md`, `manuais/projeto.txt` | `sql/223`, a decisão 462, trava 140 |
| 3. Os papéis (travado) | a Diretora com as duas partes, a Pesquisadora com a ficha da AVX, a Supervisora e a Revisora com os casos da AVX, a Analista pela reunião; os conjuntos de teste de cada papel; o `sql/224` só se a Revisora precisar de regra nova no banco | `manuais/papeis/*.md`, `testes/papeis/`, `n8n/71 - Empresa - Ler as pesquisas.json`, `n8n/72 - Empresa - Supervisionar.json`, `n8n/76 - Empresa - Diretora.json`, `n8n/83 - Empresa - Analista.json` (só os pedidos à IA), `sql/224` se precisar | `sql/224`, a decisão 463, trava 141 se precisar |
| 4. O manual e os roteiros | a parte da prospecção no manual da AVX (o público, o tom, as objeções, quando chamar o Jean, a indicação, o material) e os roteiros dos três nichos (as aberturas A e B, as objeções, quando chamar), escritos a partir do material, para o Jean aprovar no PR; a AVX de volta no manual de prospecção; os testes de legítimo interesse de design de interiores e de construtoras e incorporadoras, no molde do de arquitetura | `manuais/negocio_avx.md`, `manuais/prospeccao.md`, `manuais/vendas.md`, `docs/juridico/legitimo-interesse-design-de-interiores.md`, `docs/juridico/legitimo-interesse-construtoras.md`, `docs/juridico/LEIA-ME.md` | a decisão 464 |

## As respostas do Jean (DEC-460)

As oito questões do fluxo foram respondidas em 17/12/2026, como as sugestões:

- **O público:** só empresas: escritórios de arquitetura e de design de interiores, construtoras e incorporadoras de
  alto padrão; pessoa física a frio, nunca.
- **As cidades:** Balneário Camboriú, Itapema, Itajaí, Florianópolis e Joinville; o resto do Sul depois de o Jean
  confirmar o prazo e o check-up fora de SC.
- **A verba:** uma parte própria da verba que já existe: 30% para a AVX e 70% para a RXSync, que só o Jean muda.
- **A cota:** as mesmas 15 abordagens por dia, repartidas pela vez entre as frentes dos dois negócios.
- **A abertura:** escrita a partir do material para arquitetos, aprovada pelo Jean no PR do manual, com a primeira
  rodada de cada nicho como missão no Projeto.
- **A métrica:** reunião marcada com a equipe; a amostra e a barra iguais às da RXSync, revistas na 4ª semana.
- **A Política da AVX:** o parágrafo da prospecção entra antes da primeira mensagem (saiu no `avxautomacao#86`, v11).
- **O material na conversa:** pela biblioteca, nunca na primeira mensagem, quando a pessoa pede ou depois do
  interesse.
