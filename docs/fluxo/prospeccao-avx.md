# Fluxo: a prospecção da AVX

A prospecção que o Jean manda fazer para a AVX: o que é próprio dela. O caminho de toda prospecção (o pedido, a lista ou a
busca, o lote, o ritmo, a conversa) é o de [prospeccao.md](prospeccao.md). Para quem constrói e para o revisor de cada
PR. Segue o método de [LEIA-ME.md](LEIA-ME.md): só o fluxo, sem visual.

**Estado:** no ar desde 17/12/2026, com o `avx.prospeccao` ligado pelo Jean (DEC-460, DEC-462, DEC-464, DEC-617). O que chega pelo site da AVX é
outro fluxo (seção 3.8 de [negocios.md](negocios.md)).

## 1. O público, a região e a oferta

| Item | O que vale | Por quê |
| --- | --- | --- |
| Público | só empresas: escritórios de arquitetura, escritórios de design de interiores, construtoras e incorporadoras de alto padrão | o público da DEC-133 e do material para arquitetos (DEC-177); quem anuncia o serviço publicamente (DEC-103) |
| Fora | pessoa física a frio, nunca: o morador chega só pelo site, como hoje (DEC-331) | o legítimo interesse vale para a oferta ligada à atividade da empresa ([prospeccao.md](prospeccao.md), seção 3) |
| Região | Balneário Camboriú, Itapema, Itajaí, Florianópolis e Joinville | a AVX é sediada em Florianópolis, e o prazo e o check-up fora de SC esperam o Jean (DEC-133, DEC-265) |
| Oferta | só a reunião com a equipe da AVX, gratuita e sem compromisso, como diz o material; a planta só na reunião, nunca pedida nem recebida na conversa | o material termina nela; na AVX, o próximo passo é sempre a reunião (DEC-133, DEC-319) |
| Nunca | preço, valor, desconto, condição, comissão ou reserva técnica (a RT só se perguntarem, como o manual já diz) | fechar e valor são do Jean (DEC-002); a trava 42 retém valor da AVX |

Os nichos da AVX (a lista fixa da `ml.prospeccao_avx_recusa`): escritórios de arquitetura, escritórios de design de interiores e
construtoras e incorporadoras. Cada um tem o seu roteiro e a sua primeira
rodada. O teste de legítimo
interesse de cada um está em [`docs/juridico/`](../juridico/LEIA-ME.md). A ordem: arquitetura primeiro, depois design de interiores, depois construtoras e incorporadoras.

## 2. A abertura e o roteiro

```mermaid
flowchart TD
  A["O roteiro do nicho, no manual da AVX, com as aberturas<br/>que a AVX publica, aprovadas pelo Jean"] --> B["O Jean pede a prospecção no Projeto:<br/>o nicho, a cidade e a lista dele ou a busca"]
  B --> C{"O avx.prospeccao está ligado,<br/>e o nicho é da AVX?"}
  C -->|"não"| D["Recusada, com o motivo"]
  C -->|"sim"| E["A Maria mostra o lote com a abertura; o Jean dá o pode"]
  E --> F["As mensagens saem no ritmo e na janela dele"]
```

- **De onde sai o texto:** do material para arquitetos (a automação que não muda o projeto, a tecnologia que some na
  arquitetura, a obra que não atrasa, o suporte que é da AVX e não do arquiteto, a reunião com a equipe) e do
  "Com quem e para onde" do `manuais/negocio_avx.md`. As frases de redação fechada entram como estão, com a vírgula no
  lugar do travessão (DEC-107).
- **As duas aberturas** (DEC-105): a A pelo ângulo do projeto ("a automação que não desenha por cima do seu projeto"), a
  B pelo do cliente que liga para o arquiteto quando algo para (o suporte é da AVX). Cada uma com o nome dela e a AVX,
  por que escolheu aquele escritório e uma pergunta aberta sobre o trabalho dele; curta, sem emoji, sem link, sem citar
  a IA nem o Jean, com a origem "do Google", ou "por indicação" no número que o Jean passou (DEC-501; os limites do `CLAUDE.md`, trava 36, DEC-347). Na construtora e
  incorporadora, o ângulo é o empreendimento de alto padrão e o que deixar previsto na obra (a ficha técnica).
- **Como o roteiro chega ao banco:** o roteiro de cada nicho fica no `manuais/negocio_avx.md`, aprovado pelo Jean no
  PR, e as aberturas, no `maria/conhecimento.md` do `avxautomacao-website`, de onde chegam ao manual pela API (DEC-634).
  Antes da primeira rodada, o Projeto faz a pesquisa do nicho, como sempre (DEC-105), e monta o roteiro a partir dos
  dois, sem trocar o texto aprovado; o "criar missão" grava a versão na `ml.roteiros` com o negócio `avx` e o
  nicho.
- **A abertura é por negócio e por nicho:** a da RXSync nunca vai a uma missão da AVX, nem a da AVX a uma da RXSync
  (`ml.roteiros` guarda o negócio).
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

## 3. A conversa até a reunião

A mesma da seção 6 de [prospeccao.md](prospeccao.md), com o manual de prospecção, o de vendas e o da AVX, e o roteiro
do nicho. O que é próprio da AVX:

```mermaid
flowchart TD
  R["Resposta do escritório"] --> S{"Pediu para sair?"}
  S -->|"sim"| BL[("Bloqueio para sempre, confirmação, fim")]
  S -->|"não"| E["Escuta primeiro: só o tipo de projeto e a fase da obra (DEC-392)"]
  E --> Q{"Em que pé está?"}
  Q -->|"sem interesse"| SI["Agradece, sem insistir; sem_interesse na AVX"]
  Q -->|"quer entender melhor"| MA["Responde pelo roteiro; o material para arquitetos pela biblioteca, quando cabe (DEC-401)"]
  Q -->|"não é comigo"| QD["Pergunta quem cuida dos projetos (a indicação de quem decide)"]
  Q -->|"o que o roteiro chama de lead"| LE["Oferece a reunião com a equipe pelos 2 horários livres da agenda (DEC-384)"]
  MA --> Q
  LE --> FI[("A ficha de passagem: o escritório, o tipo de obra, a fase, quem decide, tem planta: sim ou não, o próximo passo")]
  FI --> AV["Aviso ao Jean, na hora, com a marca AVX; ele confirma a reunião"]
```

- **Só o escritório, nunca o cliente dele** (DEC-339): a escuta fica no tipo de projeto e na fase da obra;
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

## 4. O CRM

O mesmo funil do [crm.md](crm.md), com a marca AVX: a empresa entra como contatado quando a abertura sai, vira
conversando quando responde e segue até a reunião. A pessoa e a empresa são uma só em todas as missões; o escritório
que já é contato do site da AVX (seção 3.8 de [negocios.md](negocios.md)) não entra numa prospecção (a lista recusa
quem tem missão aberta ou já falou com a marca). O retorno de quem disse "depois" segue a seção 4 do CRM.

Uma marca não aborda a frio quem já é contato da outra: a abordagem a frio da AVX recusa quem já é contato da RXSync, e
o inverso, salvo quando o Jean indica a pessoa na missão dele (DEC-342). Construído no `sql/247` (DEC-496): a
`ml.contato_da_outra_marca` e o motivo `contato_da_outra_marca`, na lista inteira e no "pular recusados".

## 5. As travas

| Trava | O que garante |
| --- | --- |
| 140 | a AVX só prospecta empresas, nos nichos dela, por missão que ele cria, e só com o `avx.prospeccao` ligado (desligado ao nascer, trava 87) |
| 82 | nada da RXSync entra na conversa da AVX, nem o inverso |
| 108 | o que chega pelo site é outra porta (a do 95), com uma resposta só |

Valem também o opt-out na hora e para sempre, a origem de cada contato, a frio uma vez só (DEC-391), a janela, o teto da
IA, a trava 42 (nenhum valor) e só o escritório, nunca o cliente dele.

## 6. Os avisos e as mensagens do Jean

- **O lead e a reunião da AVX:** o aviso de sempre, com a marca AVX no começo, e o pedido de reunião num aviso só, com a
  ficha de passagem (DEC-575); quem confirma a reunião é ele (DEC-137, trava 32).
- **A indicação de quem decide:** o aviso com o lote para o ok, como na RXSync.
- **O resumo do painel** ([painel-whatsapp.md](painel-whatsapp.md)) mostra a AVX separada: os abordados, os leads e as
  reuniões.
- **Mensagens do Jean:** 2 para ligar o `avx.prospeccao` (o pedido e o "pode") e 3 em cada prospecção (o pedido, o "manda as
  primeiras" com o intervalo e o "pode").

## 7. A Política da AVX

O parágrafo que a DEC-226 pede está no site da AVX: que a AVX contata empresas pelo número comercial publicado no Google
(versão 11, aprovada pelo Jean em 17/12/2026) ou indicado a ela por alguém (versão `2026-12-v18`), com que finalidade, por
quanto tempo guarda e como pedir para sair.
