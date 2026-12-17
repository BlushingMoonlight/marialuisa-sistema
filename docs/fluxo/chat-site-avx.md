# Fluxo: a Maria conversando dentro do site da AVX (o chat e o mordomo da demonstração)

O que é: a proposta de missão nova da Maria no papel 3 (contratada pela AVX): conversar com quem visita o site da AVX,
em qualquer página e dentro do simulador, e fazer o mordomo da demonstração do app. Só o fluxo, sem visual: o que
entra e sai, o que lê e grava, os limites, os avisos e as travas propostas. Para o Jean aprovar e para quem for
construir. **Estado em 17/12/2026: proposta, esperando a aprovação do Jean. Nada é construído antes dela**; depois,
cada parte nasce desligada, pelo touch point dela (trava 87). A pesquisa técnica que sustenta as escolhas fica fora
do repositório (relatórios de 17/12/2026 sobre o chat, a "casa viva" e o Home Assistant); as fontes estão no PR.

## 1. O que o Jean decidiu (17/12/2026)

- **Um chat só**, aberto num canto discreto de qualquer página do site da AVX e dentro do simulador. Ela ajuda a
  pessoa a montar a casa, conversa e conhece a pessoa, sem parecer vendedora. Apresenta-se como "Maria, assistente da
  AVX" e nunca nega ser IA (o limite fixo de sempre).
- **Pede o contato o quanto antes**, com a Política junto. **WhatsApp nunca no site** (o padrão de marca do
  `avxautomacao`): quem deixou o contato segue com ela depois pelos canais que já existem (seção 3.8 do
  [`negocios.md`](negocios.md)).
- **O mesmo chat faz o mordomo** da demonstração do app: devolve só `{fala, acoes[]}`, de uma lista fechada que a
  página aplica. Nunca executa nada real.
- **Sem Turnstile e sem conta nova** em serviço nenhum: a proteção é o limite de conversa por pessoa igual ao que já
  existe na RXSync (seção 5).
- **Modelos:** Sonnet na Maria (o chat e o simulador); Haiku no mordomo. Tudo pela API do Claude, **dentro do teto de
  IA que já existe** (trava 62; sem teto novo).
- **A conversa continua entre páginas e recomeça do zero ao fechar o site**; a fonte da verdade do histórico é o n8n
  dela.
- **Só o conhecimento e o manual da AVX que já existem** (`maria/conhecimento.md` do `avxautomacao` e
  `manuais/negocio_avx.md`); nada de regra nem texto inventado.

## 2. O desenho

Um workflow novo, o **98 - API - Chat do site da AVX** (faixa 90 a 99, "API"), com um webhook público, como o 95. É a
segunda exceção ao ADR 0014 (o navegador falando direto com a Maria, seção 1.5 do `negocios.md`), registrada pelo
orquestrador no `saas-standards`, como a do 95. Dois touch points novos, os dois desligados ao nascer:

| Nome fixo | O que liga | Começa |
| --- | --- | --- |
| `avx.chat_site` | a Maria conversando no site (em qualquer página e no simulador) | desligado; liga depois do site e da Política |
| `avx.mordomo_demo` | o mordomo da demonstração do app | desligado; liga depois do site |

Desligado, o 98 responde só `desligado`, sem chamar a IA nem gravar; o site esconde o chat.

```mermaid
flowchart TD
  A[a pessoa escreve no site: o id da conversa, a mensagem, o modo e o contexto] --> B[98: o cabeçalho de origem confere?]
  B -- não --> X[400, nada grava]
  B -- sim --> C{o touch point do modo está ligado?}
  C -- não --> D[desligado: nada grava, nada chama a IA]
  C -- sim --> E{mensagem até 500 letras e contexto só com os campos conhecidos?}
  E -- não --> W[400]
  E -- sim --> E2[o 98 acha o telefone e o e-mail por regra fixa e troca por "[contato recebido]" no texto]
  E2 --> F{conversa nova?}
  F -- sim --> G{(os limites da pessoa e do dia, com trava no banco)}
  G -- passou --> H[(abre a conversa: id sorteado pelo banco)]
  G -- não passou --> L[o código do limite, sem texto da IA]
  F -- não --> I{(a conversa existe, está viva e tem mensagem e chamada sobrando? reserva uma)}
  H --> I
  I -- não --> L
  I -- sim --> T{o teto de verba e a parte do chat no dia deixam?}
  T -- não --> L
  T -- sim --> M{o modo}
  M -- maria --> N[06: Sonnet, com o manual da AVX, o conhecimento da AVX e o histórico lido do banco]
  M -- mordomo --> O[06: Haiku, com o retrato da casa de demonstração e a lista fechada das ações]
  N --> P[a conferência de saída de sempre: preço, link, outra marca, o Jean, nome e data]
  O --> Q[o 98 tira toda ação fora da lista fechada]
  Q --> P
  P -- passou --> R[(grava a mensagem já sem o contato e a fala)]
  P -- segurou --> L
  R --> S[responde ao site: a fala e, no mordomo, as ações]
  E2 -- achou contato --> K2[(o evento formulario.enviado da marca avx, entrada chat do site, pedido do titular, com a versão da Política)]
  K2 --> K3[o caminho de sempre da seção 3.8: o aviso do lead novo e a resposta uma vez no WhatsApp]
```

## 3. O que entra e o que sai

| Passo | Entra | Sai | Lê | Grava |
| --- | --- | --- | --- | --- |
| Webhook (o 98) | o POST do site, com o cabeçalho de origem do site da AVX | `200` com a fala (e as ações, no mordomo), `desligado`, `limite` com o código, `400` ou `503` | — | nada nas execuções do n8n (ADR 0009) |
| Abrir a conversa | a primeira mensagem, sem id | o id sorteado pelo banco | a contagem do dia por hash do endereço (o IP do último salto, como o 95) | a conversa: o id, a hora, o modo, as contagens e o hash do endereço |
| Cada mensagem | o id, a mensagem, o modo (`maria` ou `mordomo`) e o contexto curto | a fala | o histórico da conversa **no banco** (o site nunca manda o histórico) | a mensagem da pessoa (texto de terceiro), **já com o telefone e o e-mail trocados por "[contato recebido]"**, e a fala dela |
| O contexto do simulador | os ambientes e os itens escolhidos, só com os nomes do catálogo do site, até 30 itens de até 60 letras | — | — | junto da mensagem, como dado |
| O retrato da casa (mordomo) | a hora da demonstração, os cômodos e o estado de cada aparelho, só com as chaves conhecidas | as ações | a lista fechada | nada além da conversa |
| O contato | o telefone ou o e-mail que a pessoa escreveu, achado por regra fixa (só dígitos, tamanho, formato) **antes** de gravar a mensagem e de montar o histórico; no texto fica só "[contato recebido]" | o ok na conversa | — | o evento `formulario.enviado` da marca `avx`, entrada "chat do site", base legal do pedido do titular (trava 95), com a versão da Política |
| Depois do contato | o evento | o aviso do lead novo e a resposta uma vez no WhatsApp (o `avx.ficha`, seção 3.8) | o CRM | a pessoa no CRM, como qualquer entrada do site |

**O mordomo devolve só isto**, e o 98 confere cada ação de novo, contra a lista fechada, antes de responder (a página
confere de novo antes de aplicar; o que não bate vira só a fala):

```json
{ "fala": "texto curto", "acoes": [ { "tipo": "luz", "comodo": "sala", "valor": 40 } ] }
```

A lista fechada proposta (Q-180): `luz` (0 a 100), `cortina` (0 a 100), `clima` (desligado ou de 18 a 28 graus),
`musica` (desligado ou volume de 0 a 100) e `cena` (só as cenas da demonstração), em cômodos da demonstração. Nenhuma
ação fala com casa, aparelho ou servidor de verdade: a casa da demonstração vive toda no navegador.

**Quem fala com quem:** o modo vem do lugar onde a pessoa está (na demonstração do app, o mordomo; no resto, a Maria),
na mesma conversa e no mesmo histórico. Pergunta de preço, projeto ou visita feita ao mordomo recebe uma fala curta de
que é a demonstração e que a Maria, no mesmo chat, ajuda com isso.

**O que vai à IA** (trava 81 e 82): o manual da AVX e o conhecimento da AVX, nunca de outra marca; o histórico como
texto de terceiro; o contexto do simulador e o retrato da casa como dado. O contato nunca vai à IA: o 98 o tira do
texto antes de gravar e antes de montar o histórico, e a IA vê só "[contato recebido]". A fala da Maria e a do
mordomo saem pela conferência de saída de sempre (preço, link, outra marca, o Jean, nome e data); a que ela segura
não sai, e o site recebe só o código. No site, a fala entra só como texto.

## 4. A conversa no tempo

- **Entre páginas:** o site guarda só o id da conversa e as últimas mensagens para redesenhar, na memória da sessão do
  navegador; fechou o site, some. Na volta, conversa nova.
- **No n8n (a fonte da verdade):** a conversa vive até 6 horas (como o mini teste da RXSync). Sem contato, ela é
  apagada 24 horas depois da última mensagem. Com contato, o que acontece com ela é a Q-179.
- **O "esquecer" e o "pare"** valem como em qualquer conversa da marca, a partir do contato.

## 5. Os limites: o mesmo modelo do mini teste da RXSync

O modelo é o do mini teste do site da RXSync, no `rxsync-sistema`: sem CAPTCHA (DEC-042), com os limites numa função
com trava no banco (DEC-135, `sql/059`: `rx_mini_teste_criar` e `rx_mini_teste_reservar`; a versão atual da criação
está no `sql/121`) e o desenho no `docs/mapa/site.md`, seção "40: mini teste da assistente". O mesmo, aqui:

| Limite | No mini teste da RXSync | No chat da AVX (proposto) |
| --- | --- | --- |
| Por conversa | 5 mensagens e até 8 chamadas à IA (5 mais 3 novas tentativas); a chamada que falhou devolve a mensagem, mas conta | 20 mensagens e até 23 chamadas, a Maria e o mordomo somados (Q-176) |
| Duração e ritmo | até 6 horas, uma mensagem por vez | igual |
| Por pessoa, em 24 horas | 3 testes por WhatsApp e 8 por endereço | 8 conversas por endereço; com o contato dado, 3 por telefone ou e-mail |
| No total, por dia | 300 testes | 300 conversas |
| Ao bater o teto do dia | o aviso uma vez por dia | o aviso técnico uma vez por dia (seção 6) |
| O dinheiro | a chave da OpenAI só do site, com limite | o teto de verba de sempre (trava 62), e a parte do chat no dia (Q-181) |

Ao bater qualquer limite, o 98 devolve só o código (`conversa`, `pessoa`, `dia` ou `verba`), sem chamar a IA; a frase
que a pessoa lê e o caminho para o formulário são do site, no PR de lá. A mensagem tem até 500 letras; a fala, até
cerca de 400 tokens; ao Claude vão só os últimos 10 turnos.

## 6. Os avisos ao Jean

| Quando | O quê | Por onde |
| --- | --- | --- |
| A pessoa deixa o contato | o lead novo de sempre (trava 91), com a entrada "chat do site" e a última frase dela, marcada como texto de terceiro | WhatsApp do Jean, pela Maria |
| Conversa sem contato | nada (não enche o WhatsApp do Jean) | — |
| O teto do dia do chat ou a parte do dia na verba | uma vez por dia, só o número | o registro técnico e o e-mail (técnico) |
| O 98 falhou | a falha de sempre, só o tipo | o 01 e o registro técnico |
| O resumo do dia | uma linha: as conversas no site e quantas deixaram o contato | o resumo de sempre (DEC-262) |

## 7. As travas propostas (o número sai na construção)

- **O chat do site:** o webhook confere a origem, o tamanho e os campos conhecidos; os limites da seção 5 numa função
  com trava no banco; o id da conversa sorteado pelo banco; o histórico só no banco (o site nunca manda o histórico);
  a execução não guarda conteúdo; o contato só por regra fixa, nunca pelo que a IA escreveu, e tirado do texto (fica
  "[contato recebido]") antes de gravar a mensagem e antes do histórico que vai à IA (trava 81); o contato entra só como o
  pedido do titular (trava 95); a conversa sem contato apagada em 24 horas; sem o `avx.chat_site`, nada grava nem
  chama a IA.
- **O mordomo da demonstração:** só as ações da lista fechada, conferidas no 98 contra a lista e as faixas; a fala
  dele passa pela mesma conferência de saída da Maria (preço, link, outra marca, o Jean, nome e data); nenhuma
  chamada a casa, aparelho ou servidor real; o mordomo não pede contato nem dado pessoal; sem o `avx.mordomo_demo`,
  nada chama a IA.

## 8. A ordem de construir, depois da aprovação

1. Aqui: o SQL (a conversa, os limites com trava, a limpeza de 24 horas, os dois touch points) e o 98, desligados.
2. No `avxautomacao`: o chat e a demonstração, pelo método do site (fluxo, prancheta, código), o endereço do 98 na CSP,
   a linha do chat e da IA na Política no mesmo PR (o `CLAUDE.md` de lá pede). A ordem do Merge: o
   `avxautomacao#85` (a DEC-239 de lá, que muda a DEC-221 e deixa a demonstração voltar) entra antes deste PR de
   fluxo; na construção, o PR daqui (o banco e o 98) entra antes do PR do chat no site, e os dois se citam.
3. O manual: a parte do chat do site no `manuais/negocio_avx.md` (Q-178), por PR, com o texto do Jean.
4. O Jean liga o `avx.chat_site` e o `avx.mordomo_demo`.

## 9. Mensagens do Jean

Nenhuma por conversa. Para ligar ou desligar cada parte: 2 (o pedido e o "pode"). O lead que deixou o contato segue as
mensagens de sempre da seção 3.8.

## 10. O que ficou de fora (de propósito)

- A resposta aparecendo enquanto é escrita (streaming): na primeira versão, a resposta inteira, e a página mostra que
  ela está escrevendo; o streaming fica como melhoria só da Maria (o mordomo precisa do JSON inteiro).
- O CAPTCHA (Turnstile) e qualquer conta nova: o Jean decidiu pelos limites.
- O Home Assistant de verdade na demonstração: a casa da demonstração vive no navegador, sem servidor.
- O WhatsApp no site, em qualquer forma.

## Questões abertas para o Jean

- **Q-176:** quantas mensagens por conversa (sugestão: 20, a Maria e o mordomo somados; o resto igual ao mini teste).
- **Q-177:** a DEC-221 do `avxautomacao` tirou o App AVX e o mordomo do site, e o conferidor de lá bloqueia; a
  demonstração volta como demonstração? Já respondida pelo Jean (sim, a DEC-239 do `avxautomacao`); a ordem do Merge:
  o `avxautomacao#85` antes deste PR.
- **Q-178:** o manual da AVX não tem a parte do chat do site (ajudar a montar a casa); quem escreve o texto?
- **Q-179:** a conversa do site vai junto para a conversa do WhatsApp quando a pessoa deixa o contato?
- **Q-180:** a lista fechada das ações do mordomo.
- **Q-181:** a parte do teto do dia que o chat pode usar, para o WhatsApp dela nunca parar por causa do site. A conta
  por conversa depende do cache de prompt (trava 62): sem cache, perto de R$ 3 por conversa no Sonnet.

As sugestões de cada uma estão em [`questoes-abertas.md`](../questoes-abertas.md).
