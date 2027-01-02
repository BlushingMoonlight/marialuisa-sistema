# Fluxo: a Maria conversando dentro do site da AVX (o chat e o mordomo da demonstração)

O que é: a missão nova da Maria no papel 3 (contratada pela AVX): conversar com quem visita o site da AVX,
em qualquer página e dentro do simulador, e fazer o mordomo da demonstração do app. Só o fluxo, sem visual: o que
entra e sai, o que lê e grava, os limites, os avisos e as travas. Para quem for construir. **Estado em 17/12/2026: aprovado pelo Jean, com as
respostas às seis questões dele como as sugestões (DEC-456).** A construção seguiu a ordem da seção 8, e
o Jean ligou as duas partes em 23/12/2026 (trava 87): o banco saiu (`sql/218`, DEC-458, travas 136 e 137) e o
workflow 98 também (`sql/219`, DEC-459); o mordomo ganhou o papel `mordomo` na tabela de modelos,
o Haiku com uma fala curta (`sql/226`, DEC-468). A pesquisa técnica que sustenta as escolhas fica fora
do repositório (relatórios de 17/12/2026 sobre o chat, a "casa viva" e o Home Assistant); as fontes estão no PR.
**A seção 4.1 (onde entra a conversa do site quando a pessoa deixa o contato, DEC-504) foi aprovada pelo Jean em
21/12/2026, com as respostas dele sobre o que fica e quem lê (DEC-504) e o pedido de não ser chamada no site; a construção saiu (DEC-506, `sql/255`),
junto do `avx.chat_site`, que o Jean ligou em 23/12/2026.**

## 1. O que o Jean decidiu (17/12/2026)

- **Um chat só**, aberto num canto discreto de qualquer página do site da AVX e dentro do simulador. Ela ajuda a
  pessoa a montar a casa, conversa e conhece a pessoa, sem parecer vendedora. Apresenta-se como "Maria, da AVX", nunca
  como assistente virtual sem ninguém perguntar (decisão do Jean, DEC-506), e nunca nega ser IA (o limite fixo de sempre).
- **Pede o contato o quanto antes**, com a Política junto. **WhatsApp nunca no site** (o padrão de marca do
  `avxautomacao-website`): quem deixou o contato segue com ela depois pelos canais que já existem (seção 3.8 do
  [`negocios.md`](negocios.md)).
- **O mesmo workflow faz o mordomo** da demonstração do app (desde 24/12/2026, com o nome Mordomo e nunca como a Maria, DEC-605; a Ava saiu do site em 28/12/2026): devolve só `{fala, acoes[]}`, de uma lista fechada que a
  página aplica. Nunca executa nada real.
- **Sem Turnstile e sem conta nova** em serviço nenhum: a proteção é o limite de conversa por pessoa igual ao que já
  existe na RXSync (seção 5).
- **Modelos:** Sonnet na Maria (o chat e o simulador); Haiku no mordomo. Tudo pela API do Claude, **dentro do teto de
  IA que já existe** (trava 62; sem teto novo).
- **A conversa continua entre páginas e recomeça do zero ao fechar o site**; a fonte da verdade do histórico é o n8n
  dela.
- **Só o conhecimento e o manual da AVX que já existem** (`maria/conhecimento.md` do `avxautomacao-website` e
  `manuais/negocio_avx.md`); nada de regra nem texto inventado.

## 2. O desenho

Um workflow novo, o **98 - API - Chat do site da AVX** (faixa 90 a 99, "API"), com um webhook público, como o 95. É a
segunda exceção ao ADR 0014 (o navegador falando direto com a Maria, seção 1.5 do `negocios.md`), registrada pelo
orquestrador no documento Padrões da operação, como a do 95. Dois touch points novos, os dois desligados ao nascer:

| Nome fixo | O que liga | Começa |
| --- | --- | --- |
| `avx.chat_site` | a Maria conversando no site (em qualquer página e no simulador) | ligado desde 23/12/2026 |
| `avx.mordomo_demo` | o mordomo da demonstração do app | ligado desde 23/12/2026 |

Desligado, o 98 responde só `desligado`, sem chamar a IA nem gravar; o site esconde o chat.

**Antes de mostrar a entrada da conversa, o site pergunta se a conversa está no ar (DEC-541):** uma vez por visita, só com
`{ modo: "estado" }` e o cabeçalho de origem, sem nada da pessoa. O 98 responde `ligado`, `desligado` ou `limite`, com as
mesmas condições de uma conversa nova (o `avx.chat_site`, o `avx.conhecimento`, o manual, o limite por endereço, o do dia e
a verba), e se o mordomo da demonstração responde (o `avx.mordomo_demo`); só lê: nada grava, nada conta, nada chama a IA. A entrada só aparece com o `ligado`; com outra resposta ou
sem resposta, a pessoa vê o site com o formulário, como sempre.

```mermaid
flowchart TD
  A[a pessoa escreve no site: o id da conversa, a mensagem, o modo e o contexto] --> B[98: o cabeçalho de origem confere?]
  B -- não --> X[400, nada grava]
  B -- sim, só a pergunta --> E0[(ligado, desligado ou limite: só lê)]
  B -- sim, a mensagem --> C{o touch point do modo está ligado?}
  C -- não --> D[desligado: nada grava, nada chama a IA]
  C -- sim --> E{mensagem até 500 letras e contexto só com os campos conhecidos?}
  E -- não --> W[400]
  E -- sim --> E2["o 98 acha o telefone e o e-mail por regra fixa e troca por '[contato recebido]' no texto"]
  E2 --> F{conversa nova?}
  F -- sim --> G{"os limites da pessoa e do dia, com trava no banco"}
  G -- passou --> H[(abre a conversa: id sorteado pelo banco)]
  G -- não passou --> L[o código do limite, sem texto da IA]
  F -- não --> I{"a conversa existe, está viva e tem mensagem e chamada sobrando? reserva uma"}
  H --> I
  I -- não --> L
  I -- sim --> T{o teto de verba e a parte do chat no dia deixam?}
  T -- não --> L
  T -- sim --> M{o modo}
  M -- maria --> N[06: Sonnet, com o manual da AVX, o conhecimento da AVX e o histórico lido do banco]
  M -- mordomo --> O[06 com o papel mordomo: Haiku, como o Mordomo, nunca a Maria, teto de saída de 600 tokens no Claude e de 8.000 na reserva da OpenAI, com o retrato da casa de demonstração e a lista fechada das ações]
  N --> P[a conferência de saída de sempre: preço, link, outra marca, o Jean, nome e data]
  O --> Q[o 98 tira toda ação fora da lista fechada]
  Q --> P
  P -- passou --> R[(grava a mensagem já sem o contato e a fala)]
  P -- segurou --> L
  R --> S[responde ao site: a fala e, no mordomo, as ações]
  E2 -- não montou ou não gravou o contato --> K4[a pessoa recebe a resposta de sempre, e a falha abre como lead]
  E2 -- achou contato --> K2[(o evento formulario.enviado da marca avx, entrada chat do site, pedido do titular, com a versão da Política)]
  K2 --> K3[o caminho de sempre da seção 3.8: o aviso do lead novo e a resposta uma vez no WhatsApp]
```

## 3. O que entra e o que sai

| Passo | Entra | Sai | Lê | Grava |
| --- | --- | --- | --- | --- |
| Webhook (o 98) | o POST do site, com o cabeçalho de origem do site da AVX | `200` com a fala (e as ações, no mordomo), `desligado`, `limite` com o código, `400` ou `503` | — | nada nas execuções do n8n (ADR 0009) |
| Abrir a conversa | a primeira mensagem, sem id | o id sorteado pelo banco | a contagem do dia por hash do endereço (o IP do último salto, como o 95) | a conversa: o id, a hora, o modo, as contagens e o hash do endereço |
| Cada mensagem | o id, a mensagem, o modo (`maria` ou `mordomo`), o contexto curto e, no mordomo, o `assistente`, opcional (o site não manda mais; sem ele ou com outro valor, `mordomo`; o 98 ainda aceita `ava`) | a fala | o histórico do mesmo modo **no banco** (o site nunca manda o histórico) | a mensagem da pessoa (texto de terceiro), **já com o telefone e o e-mail trocados por "[contato recebido]"**, e a fala dela |
| O contexto do simulador | os ambientes e os itens escolhidos, só com os nomes do catálogo do site, até 30 itens de até 60 letras | — | — | junto da mensagem, como dado |
| O retrato da casa (mordomo) | a hora da demonstração, os cômodos e o estado de cada aparelho, só com as chaves conhecidas | as ações | a lista fechada | nada além da conversa |
| O contato | o telefone ou o e-mail que a pessoa escreveu, achado por regra fixa (só dígitos, tamanho, formato) **antes** de gravar a mensagem e de montar o histórico; no texto fica só "[contato recebido]" | o ok na conversa | — | o evento `formulario.enviado` da marca `avx`, entrada "chat do site", base legal do pedido do titular (trava 95), com a versão da Política |
| Depois do contato | o evento | o aviso do lead novo e a resposta uma vez no WhatsApp (o `avx.ficha`, seção 3.8) | o CRM | a pessoa no CRM, como qualquer entrada do site |

**O mordomo devolve só isto**, e o 98 confere cada ação de novo, contra a lista fechada, antes de responder (a página
confere de novo antes de aplicar; o que não bate vira só a fala):

```json
{ "fala": "texto curto", "acoes": [ { "tipo": "luz", "comodo": "sala", "valor": 40 } ] }
```

A lista fechada (DEC-456): `luz` (0 a 100), `cortina` (0 a 100), `clima` (desligado ou de 18 a 28 graus),
`musica` (desligado ou volume de 0 a 100) e `cena` (só as cenas da demonstração), em cômodos da demonstração. Nenhuma
ação fala com casa, aparelho ou servidor de verdade: a casa da demonstração vive toda no navegador.

**Quem fala com quem:** o modo vem do lugar onde a pessoa está (na demonstração do app, o Mordomo; no resto, a Maria).
**A Maria não existe na casa de demonstração** (decisão do Jean de 24/12/2026, DEC-605): ali quem fala é o **Mordomo**, o único assistente
desde 28/12/2026, quando a Ava saiu do site. Ele fala só daquela casa, diz que é uma IA, se
perguntarem, e nunca se diz Maria (nem Luísa, nem Malu); a fala que fizer isso não sai (o código `segurou`). Cada uma só lê o que foi dito a ela: o
id da conversa e os limites (as 20 mensagens, o contato, o pedido para não ser chamada) continuam um só, e o histórico, não; do contato deixado na casa, a Maria sabe só que a equipe já o tem, para não pedir de novo. Pergunta de
produto e pedido de proposta, preço, projeto, visita ou reunião feito à casa recebe uma fala curta que indica o "Marcar a reunião" do site. O mordomo não pede contato; se a pessoa escrever um ali, ele
entra como no chat (seção 3), e o mordomo agradece e diz que a equipe da AVX vai falar com ela, só quando o contato
foi gravado; se não foi, indica o formulário (DEC-541). **A Maria também só agradece o contato gravado:** com o telefone ou
o e-mail fora do formato, pede de novo uma vez e, na segunda, indica o formulário; com a gravação que não entrou, o formulário.

**De quem é cada parte do Mordomo (DEC-641):** quem ele é, a casa e o que ele não responde são o fato `mordomo`, que a AVX publica pela porta do
conhecimento e muda lá. Daqui são a porta e as regras dela: a lista fechada das ações, o contato, os limites fixos (não nega ser IA, sem preço, sem
outra marca) e o formato da resposta. O campo `assistente` do pedido não vale mais nada.

**O que vai à IA** (trava 81 e 82): o manual da AVX e o conhecimento da AVX, nunca de outra marca; o histórico como
texto de terceiro; o contexto do simulador e o retrato da casa como dado. O contato nunca vai à IA: o 98 o tira do
texto antes de gravar e antes de montar o histórico, e a IA vê só "[contato recebido]". A fala da Maria e a do
mordomo saem pela conferência de saída de sempre (preço, link, outra marca, o Jean, nome e data); a que ela segura
não sai, e o site recebe só o código. No site, a fala entra só como texto.

**Só o e-mail** (DEC-561; vale também para a ficha do site, o 95):

| Passo | O que acontece |
| --- | --- |
| A pessoa deixa só o e-mail | vira contato da AVX sem número, parado e só para responder, com a conversa ligada; fica 6 meses depois do último envio, o prazo de quem deixa telefone (a Política do site passa a dizer isso na v14) |
| O Jean | recebe o lead novo com o endereço. Ninguém escreve ao lead por e-mail (DEC-673 e DEC-688): sem o celular, não há resposta. Nada sai por WhatsApp |
| A fala da Maria | agradece, diz que a equipe responde só por mensagem no celular e pede o celular com DDD, uma vez (DEC-688). O mordomo não pede: indica o formulário |
| O telefone vem depois, na mesma conversa | entra, com a conversa, e a resposta de sempre sai. O contato do e-mail passa ao do telefone só se nasceu nessa conversa; quem já era contato fica como está |
| O mesmo e-mail em outra conversa | o mesmo contato, e um aviso só em 24 horas |
| O pedido para não ser chamada ou sobre os dados | segura e avisa, com o endereço, como com o telefone (seção 4.1) |

O e-mail digitado nunca junta sozinho com um contato que já tem telefone: qualquer um pode digitar o e-mail de outra pessoa.

## 4. A conversa no tempo

- **Entre páginas:** o site guarda só o id da conversa e as últimas mensagens para redesenhar, na memória da sessão do
  navegador; fechou o site, some. Na volta, conversa nova.
- **No n8n (a fonte da verdade):** a conversa vive até 6 horas (como o mini teste da RXSync). Sem contato, ela é
  apagada 24 horas depois da última mensagem, na limpeza de hora em hora (em até 25 horas, DEC-547). Com contato, ela fica ligada à pessoa na marca AVX, como texto
  de terceiro, e segue o prazo de guarda de sempre (DEC-456); onde e como, na seção 4.1 (DEC-504, construída pela
  DEC-506, `sql/255`).
- **O "esquecer" e o "pare"** valem como em qualquer conversa da marca, a partir do contato.

### 4.1 A conversa do site com o contato: onde ela entra (DEC-504, aprovada pelo Jean em 21/12/2026)

**Antes** (o `sql/218`), toda conversa do site, com ou sem contato, saía na limpeza de 24 horas, e só a última frase
da pessoa seguia, no evento `formulario.enviado` e no aviso do lead (trava 91). A DEC-456 decidiu que, com o contato, a
conversa entra na conversa da pessoa na marca AVX; esta seção diz onde e como. **O Jean aprovou este fluxo em
21/12/2026, e ele saiu construído (DEC-506, `sql/255`, a trava 147 com o teste `testes/banco/255_chat_site_com_o_contato.sql`)**,
junto do `avx.chat_site` (trava 87), que o Jean ligou em 23/12/2026.

**Onde entra: fica nas tabelas do chat do site, ligada ao contato da pessoa na marca AVX; nunca em `ml.mensagens`.**

- **Por que não em `ml.mensagens`:** é dela que o 21, o 22, o CRM e o resumo leem a conversa do WhatsApp. A fala da
  Maria no site gravada como saída "enviada" pareceria a resposta da ficha já mandada, e a resposta uma vez (DEC-331,
  trava 108) não sairia; a mensagem da pessoa pareceria "a pessoa respondeu", e o funil, o "conversando" e as contagens
  mudariam por uma conversa que não aconteceu no WhatsApp.
- **Por que não só um campo de texto** (como o detalhe da retomada do chat da RXSync): um campo junta tudo num texto
  só, sem quem disse o quê nem a hora, e o esquecer teria de achar a conversa dentro de outro registro.
- **O vínculo:** a conversa (`ml.chat_site_conversas`) ganha o contato da marca AVX. Quem grava é o motor, na mesma
  transação em que o evento `formulario.enviado` vira (ou junta) o contato no CRM, e só a partir do evento que a
  própria conversa gerou (o `evento_id`, que já existe). O 98 e o site nunca escolhem o contato.
- **O evento recusado** (a pessoa saiu, foi esquecida ou está na lista do Jean, o `avx.site` desligado, nenhum contato
  válido): sem vínculo, a conversa sai na limpeza de 24 horas, como a sem contato.
- **O evento ainda na fila do motor:** a limpeza espera o motor até 3 dias depois da última mensagem; passou disso, a
  conversa sai do mesmo jeito. Nunca fica guardada sem vínculo além disso.
- **Mais de uma conversa** com o mesmo contato (até 3 em 24 horas, trava 136): cada uma ganha o mesmo vínculo. As
  mensagens que a pessoa manda depois de deixar o contato, na mesma conversa, ficam também: o vínculo é da conversa
  inteira, até ela fechar (6 horas).

```mermaid
flowchart TD
  A[a pessoa deixa o contato no chat do site] --> B[(o 98 grava o formulario.enviado da AVX, com o evento_id na conversa)]
  B --> C{o motor aceita o evento?}
  C -- sim --> D[(o contato no CRM, na marca AVX, e o vínculo da conversa com ele, na mesma transação)]
  C -- não --> E[sem vínculo]
  D --> F[24 horas depois da última mensagem: sai o que não é da pessoa]
  F --> G[(fica: o texto da pessoa, a fala da Maria, o último contexto do simulador)]
  G --> H{6 meses sem conversa na AVX, o esquecer ou o apagar a pedido?}
  H -- sim --> I[(sai com o contato)]
  E --> J[24 horas depois da última mensagem: a conversa inteira sai]
  K[a pessoa não deixa contato] --> J
```

**Que dado passa** (DEC-504, resposta do Jean em 21/12/2026: o texto inteiro da conversa, sem o telefone e o e-mail, por 6 meses, como as outras conversas):

| O quê | Depois das 24 horas |
| --- | --- |
| O texto da pessoa, já com "[contato recebido]" no lugar do telefone e do e-mail | fica, como texto de terceiro |
| A fala da Maria | fica |
| O último contexto do simulador (os ambientes e os itens do catálogo que a pessoa escolheu) | fica, como dado; os anteriores saem |
| A fala do mordomo, as ações dele e o retrato da casa da demonstração | saem (é a demonstração, não diz nada da pessoa) |
| O hash do endereço e o do contato | saem (só servem aos limites de 24 horas) |
| O id, a hora de cada mensagem e o modo | ficam |
| O telefone e o e-mail | nunca no texto: estão só no contato do CRM, à parte, como sempre |

**Quanto tempo fica:** o prazo das conversas da Maria, o mesmo das mensagens do contato ([`crm.md`](crm.md), seção 8):
sai 6 meses depois da última conversa do contato na marca AVX, ou do último envio dele pelo site. A Política da AVX já
diz isso (seção 3, "A conversa passa então a seguir o prazo das conversas com a assistente virtual", e a seção 7: até 6
meses depois da última mensagem), e a base legal é a do contato, o pedido do titular (art. 7º, V; trava 95): nada muda
na Política. O **esquecer** e o apagar a pedido (o `privacidade@` da AVX, pelo `pessoa.esquecer`) apagam a conversa do
site junto com o resto ([`esquecer.md`](esquecer.md), seção 2); o contato que sai do CRM leva a conversa junto. O
**"pare"** pelo WhatsApp vale como em qualquer conversa: nada mais sai por iniciativa dela, e a conversa guardada segue
o prazo das outras mensagens do contato. O pedido escrito no chat do site, a seguir.

**Quando a pessoa pede no site para não ser chamada** (resposta do Jean em 21/12/2026): depois de deixar o contato, a
pessoa escreve no chat do site "não me chamem", "pare" ou algo parecido.

- **A mensagem da equipe para ela fica segurada:** o 98 reconhece o pedido pela mesma conferência do "pare" do
  WhatsApp e marca a conversa; o motor, ao ligar a conversa ao contato (ou já ligada), põe no contato a marca da
  "Segurar a conversa" ([`negocios.md`](negocios.md), seção 3.18): o que estava na fila fica retido e nada novo sai
  para ela por iniciativa da Maria, nem a resposta uma vez da ficha.
- **Quem já conversava no WhatsApp (DEC-661):** se o contato já tinha escrito no WhatsApp antes de o telefone ser deixado no site, a conversa dele não é
  segurada, e a IA não lê a do site. Só a resposta uma vez da ficha para. O Jean recebe o aviso de sempre, que diz que ela não segurou, e decide; ele
  continua lendo a conversa do site.
- **A leitura, em ordem, da mensagem inteira:** 1. o que fala da casa ("não ligue a luz da sala") não conta, nem, na demonstração, a ordem para a casa
  de exemplo ("pare", "não ligue"): ali, as ordens para a casa saem da leitura, e só
  é lido o que fala de contato; o que serve às duas coisas ("pare de ligar", "não mande nada") avisa o Jean, uma vez por frase e até 2 por conversa, sem segurar, e também o que saiu como da casa mas, lido inteiro, seria um pedido (DEC-548, DEC-549); 2. há convite, ou só um limite de hora ou de meio?; 3. é o pedido? O que a conferência do "pare" do WhatsApp
  reconhece e fala da pessoa sempre segura. Vale mesmo com o limite ou a verba do chat estourados: a mensagem não entra e
  a IA não é chamada, mas o que ela disse fica anotado.

| O que ela disse | O contato | A resposta uma vez da ficha | O Jean |
| --- | --- | --- | --- |
| O pedido claro ("não me chamem", "me tirem da lista") | segurado | não sai | o aviso, uma vez, com o apelido e a frase (DEC-600) |
| O pedido de não usar ou apagar os dados ("não usem meu número", "apaguem tudo sobre mim"; DEC-554) | segurado | não sai | o aviso de que é um pedido sobre os dados pessoais, com o apelido, a frase e o prazo de 15 dias; quem apaga é ele, pelo "esquecer alguém" |
| A pergunta ou a negação sobre apagar, tirar ou não usar os dados ("vocês apagam meus dados depois?", "não pedi pra apagar meus dados?"; DEC-600) | livre, e a Maria segue respondendo | sai | o aviso, uma vez por conversa, com o apelido e a frase, e que não segurou |
| Só a negação simples e completa ("não quero apagar meus dados") | livre | sai | nada |
| A dúvida, ou o pedido junto com um convite ("não me mande mais mensagem, me ligue"), ou o convite depois do pedido | segurado | não sai | o aviso, com o apelido e a frase |
| Só a hora ou outro meio ("não me ligue antes das 9h", "prefiro e-mail") | livre | não sai (é automática e pelo WhatsApp) | o aviso, com o apelido e a frase; ele chama ou pede o recado |
| O WhatsApp no lugar da ligação | livre | sai | o aviso do lead, como sempre |

- **O pedido sobre os dados pessoais (DEC-554):** vale igual com a Maria e com o mordomo, também no limite, e também dito antes do
  contato, na mesma conversa. A pergunta sobre o uso ("vocês usam meus dados para quê?") e a ordem
  para a casa ("apaga os dados da câmera") não contam. O primeiro sempre avisa, mesmo com o teto de avisos gasto. Sem contato nenhum, a conversa sai em 24 horas, como sempre.
- **A segunda leitura, da IA:** na mesma resposta da fala, sem outra chamada, a IA diz o que a mensagem quer sobre ser
  chamada (nenhum, parar, preferencia, duvida). Ela só soma à regra: se achou o pedido que a regra não achou, segura e avisa
  o Jean; nunca solta. Sem a IA (o teto, a falha, o limite), vale a regra, que não depende dela.
- **A resposta da ficha que já estava sendo escrita** quando a pessoa falou é recusada na hora de gravar.
- **Por onde a preferência chega:** a frase fica na conversa ligada, também quando a mensagem não entrou pelo limite: o 21 a
  recebe numa linha própria do bloco do site, e a "Ler conversa" (o 17 e o 18) a mostra.
- **Sem bloquear o número para sempre:** o número digitado no site não é confirmado (pode ser o de outra pessoa), e o
  bloqueio para sempre (trava 1) só vem do "pare" escrito pelo próprio número no WhatsApp ou do esquecer.
- **Quem solta é só o Jean** (o retomar, como na seção 3.18), por exemplo quando a própria pessoa escreve pelo WhatsApp.
  Ele vê a marca quando pergunta pela pessoa (o 17 e o 18).
- **No site,** a Maria responde só que entendeu e que a equipe não vai chamar, sem pedir mais nada (na dúvida, que vai
  passar para a equipe).
- **Sem contato,** não há a quem segurar: nada sai, como hoje.

**Só na marca AVX** (trava 82): a conversa do site nunca aparece na conversa, na IA nem na leitura de outra marca, mesmo
que a mesma pessoa seja contato da RXSync ou da secretária.

**Quem lê** (DEC-504, resposta do Jean em 21/12/2026, como a sugestão):

- **A IA da conversa da AVX no WhatsApp (o 21):** recebe a conversa do site num bloco à parte do histórico, marcado
  como "conversa no site, texto de terceiro", só a mais recente, os últimos 10 turnos (a pessoa e a Maria) e o último
  contexto do simulador; nunca misturada às mensagens do WhatsApp. Assim ela não repete o que a pessoa já respondeu no
  site. O bloco segue a trava 81 (sem contato no texto) e entra só na marca AVX.
- **O Jean:** o aviso do lead fica como está (a última frase, trava 91). Quando ele pergunta pela pessoa pelo Projeto
  (o 18) ou pelo WhatsApp (o 17), a parte do site aparece separada, marcada como do site.
- **Ninguém mais.**

**Como não mexe na resposta única da ficha nem nas contagens:**

- Nada do chat entra em `ml.mensagens`, nos lotes nem nas filas do 22. A resposta uma vez da ficha (o `avx.ficha`,
  DEC-331, trava 108) continua decidida só pelo evento e pelo que saiu no WhatsApp: a conversa do site não conta como
  "já respondeu" nem como "a pessoa respondeu".
- O CRM (a etapa, o "conversando", os 6 meses da última conversa) conta como hoje: o evento do contato conta como o
  envio pelo site; as mensagens do site não contam como conversa.
- A `ml.chat_site_dia` guarda só números por dia: guardar a conversa não muda a conta. Os limites do chat
  (8 conversas por endereço, 3 por contato, 300 no dia) seguem contados em 24 horas, e os hashes saem nesse prazo, na mesma limpeza.
- A verba: o bloco do site vai no mesmo pedido do 21, dentro do teto de sempre (trava 62).

**Sem contato** (como hoje): a conversa inteira sai 24 horas depois da última mensagem; nada é guardado e nada vai ao
Jean.

**Mensagens do Jean e avisos:** nenhuma mensagem nova, e um aviso novo (`chat_site_pedido`): a dúvida, a preferência e o pedido sobre os dados ditos
no chat, com o apelido e a frase, até 3 por conversa (o primeiro pedido sobre os dados avisa sempre; o ambíguo da demonstração, até 2, e o que só cita os dados, 1, à parte).

**A construção** (saiu, DEC-506, `sql/255` e `sql/269`): o vínculo e a limpeza no banco (`ml.chat_site_ligar`, que só o motor
chama, e o gatilho que recusa outro caminho; a `ml.chat_site_limpar` nova), o motor gravando o vínculo e a marca de
segurada (`ml.api_trabalhar_eventos`), o que ela diz sobre ser chamada (`ml.chat_site_ler_pedido` e `ml.chat_site_pedido_de_parar`, na "Ler o histórico" do 98, que
responde sem a IA), o bloco `<conversa_no_site>` no 21 (`ml.chat_site_da_conversa`, na "Ler o contexto"), a leitura no 17
e no 18 (a `ml.ler_conversa`, com a parte do site à parte e a marca de segurada), o esquecer (o gatilho no contato) e o
teste no banco da trava 147.

## 5. Os limites: o mesmo modelo do mini teste da RXSync

O modelo é o do mini teste do site da RXSync, no `rxsync-sistema`: sem CAPTCHA (DEC-042), com os limites numa função
com trava no banco (DEC-135, `sql/059`: `rx_mini_teste_criar` e `rx_mini_teste_reservar`; a versão atual da criação
está no `sql/121`) e o desenho no `docs/mapa/site.md`, seção "40: mini teste da assistente". O mesmo, aqui:

| Limite | No mini teste da RXSync | No chat da AVX (DEC-456) |
| --- | --- | --- |
| Por conversa | 5 mensagens e até 8 chamadas à IA (5 mais 3 novas tentativas); a chamada que falhou devolve a mensagem, mas conta | 20 mensagens e até 23 chamadas, a Maria e o mordomo somados (DEC-456) |
| Duração e ritmo | até 6 horas, uma mensagem por vez | igual |
| Por pessoa, em 24 horas | 3 testes por WhatsApp e 8 por endereço | 8 conversas por endereço; com o contato dado, 3 por telefone ou e-mail |
| No total, por dia | 300 testes | 300 conversas |
| Ao bater o teto do dia | o aviso uma vez por dia | o aviso técnico uma vez por dia (seção 6) |
| O dinheiro | a chave da OpenAI só do site, com limite | o teto de verba de sempre (trava 62), e a parte do chat no dia: para na metade do teto do dia, R$ 20 (DEC-456) |

Ao bater qualquer limite, o 98 devolve só o código (`conversa`, `pessoa`, `dia` ou `verba`), sem chamar a IA; a frase
que a pessoa lê e o caminho para o formulário são do site, no PR de lá. A mensagem tem até 500 letras; a fala da Maria
segue o teto de saída de sempre; ao Claude vão só os últimos 10 turnos. O mordomo chama o 06 com o papel `mordomo` (a linha dele na
tabela de modelos: o Haiku e a reserva `gpt-6-luna`) e o teto de saída de 600 tokens no Claude, que cabe a fala de uma ou duas
frases e até 10 ações (as regras pedem e o 98 corta por código, sem limite no esquema); a Maria, com o papel `maria` e o teto de sempre (DEC-468). Na
reserva, o limite é de 8.000 tokens nos dois, porque o raciocínio da OpenAI gasta o mesmo limite (DEC-600).

## 6. Os avisos ao Jean

| Quando | O quê | Por onde |
| --- | --- | --- |
| A pessoa deixa o contato | o lead novo de sempre (trava 91), com a entrada "chat do site" e a última frase dela, marcada como texto de terceiro | WhatsApp do Jean, pela Maria |
| A pessoa deixa só o e-mail (DEC-561) | o mesmo lead novo, com o endereço, e que a Maria não escreve por e-mail | WhatsApp do Jean, pela Maria |
| No chat, depois do contato, ela disse a hora ou o meio em que quer ser chamada, algo que pode ser o pedido para não ser chamada, ou pediu para não usarem ou apagarem os dados dela, ou só falou disso (DEC-554, DEC-600) | o apelido e a frase dela (texto de terceiro), se a conversa ficou segurada e o que fazer; até 3 por conversa (DEC-506) | WhatsApp do Jean, pela Maria (o 93 e o 30) |
| Conversa sem contato | nada (não enche o WhatsApp do Jean) | — |
| O teto do dia do chat ou a parte do dia na verba | uma vez por dia, só o número | o registro técnico e o e-mail (técnico) |
| O 98 falhou | a falha de sempre, só o tipo | o 01 e o registro técnico |
| O contato não entrou (montar falhou 3 vezes, ou o banco) | "um lead pode não ter chegado", sem o contato (DEC-538), mesmo com a falha da IA aberta ou na mesma mensagem (DEC-540) | o alarme de sempre: WhatsApp (DEC-626) |

## 7. As travas (136 e 137, DEC-458)

- **O chat do site (trava 136):** o webhook confere a origem, o tamanho e os campos conhecidos; os limites da seção 5 numa função
  com trava no banco; o id da conversa sorteado pelo banco; o histórico só no banco (o site nunca manda o histórico);
  a execução não guarda conteúdo; o contato só por regra fixa, nunca pelo que a IA escreveu, e tirado do texto (fica
  "[contato recebido]") antes de gravar a mensagem e antes do histórico que vai à IA (trava 81); o contato entra só como o
  pedido do titular (trava 95); a conversa do site sem vínculo apagada em 24 horas (a ligada ao contato segue a trava 147); sem o `avx.chat_site`, nada grava nem
  chama a IA.
- **A conversa do site guardada com o contato (trava 147, DEC-504, construída pela DEC-506 no `sql/255`):** o vínculo com
  o contato só pelo motor, a partir do evento que a própria conversa gerou, e só na marca AVX; nada do chat entra em
  `ml.mensagens`, nas filas do 22 nem nas contagens; o que não é da pessoa (o mordomo, o retrato da casa, os hashes)
  sai em 24 horas; o resto sai com o prazo do contato, no esquecer e no apagar a pedido; sem vínculo, sai como a
  conversa sem contato; o pedido para não ser chamada no site segura a conversa do contato, menos a de quem já conversava no WhatsApp (DEC-661), sem o
  bloqueio para sempre (seção 4.1).
- **O mordomo da demonstração (trava 137):** só as ações da lista fechada, conferidas no 98 contra a lista e as faixas; a fala
  dele passa pela mesma conferência de saída da Maria (preço, link, outra marca, o Jean, nome e data); nenhuma
  chamada a casa, aparelho ou servidor real; o mordomo não pede contato nem dado pessoal; sem o `avx.mordomo_demo`, ou
  sem o texto dele publicado pela AVX (DEC-641), nada chama a IA, e o site responde pela própria página.

## 8. A ordem de construir

1. Aqui: o SQL (a conversa, os limites com trava, a limpeza de 24 horas, os dois touch points; saiu no `sql/218`,
   DEC-458) e o 98, desligados (saiu, DEC-459).
2. No `avxautomacao-website`: o chat e a demonstração, pelo método do site (fluxo, prancheta, código), o endereço do 98 na CSP,
   a linha do chat e da IA na Política no mesmo PR (o `CLAUDE.md` de lá pede). A ordem do Merge: a
   decisão do site que deixa a demonstração voltar (a DEC-239 de lá, que muda a DEC-221) entra antes deste
   fluxo; na construção, o PR daqui (o banco e o 98) entra antes do PR do chat no site, e os dois se citam.
3. O manual: uma parte curta do chat do site no `manuais/negocio_avx.md` (DEC-456), escrita a partir do jeito que já
   existe, por PR; o Jean aprovou o texto em 21/12/2026 (saiu, DEC-502).
4. O dia de ligar foi 23/12/2026. O passo: o orquestrador põe o endereço do 98 no `assets/chat/chat.js` do `avxautomacao-website` (sozinho, não mostra
   nada: a entrada espera o `ligado`), e o Jean liga o `avx.conhecimento`, o `avx.chat_site` e o `avx.mordomo_demo`,
   construídos desde o `sql/290` (DEC-541). Sem o `avx.conhecimento`, a conversa não fica no ar.

## 9. Mensagens do Jean

Nenhuma por conversa. Para ligar ou desligar cada parte: 2 (o pedido e o "pode"). O lead que deixou o contato segue as
mensagens de sempre da seção 3.8.

## 10. O que ficou de fora (de propósito)

- A resposta aparecendo enquanto é escrita (streaming): na primeira versão, a resposta inteira, e a página mostra que
  ela está escrevendo; o streaming fica como melhoria só da Maria (o mordomo precisa do JSON inteiro).
- O CAPTCHA (Turnstile) e qualquer conta nova: o Jean decidiu pelos limites.
- O Home Assistant de verdade na demonstração: a casa da demonstração vive no navegador, sem servidor.
- O WhatsApp no site, em qualquer forma.

## As respostas do Jean (DEC-456)

As seis questões do fluxo foram respondidas em 17/12/2026, como as sugestões:

- **As mensagens por conversa:** 20 mensagens por conversa, a Maria e o mordomo somados, e até 23 chamadas à IA; o resto igual ao mini
  teste.
- **A demonstração e o mordomo no site:** a demonstração e o mordomo voltam ao site só como demonstração (a DEC-239 do `avxautomacao-website`); até o conhecimento da AVX dizer o que o mordomo é, ele só mexe na casa da demonstração, e o que for
  sobre produto vai à Maria e à reunião com a equipe.
- **A parte do chat no manual:** uma parte curta no `manuais/negocio_avx.md`, escrita a partir do jeito que já existe; o Jean aprova o
  texto no PR.
- **A conversa do site com o contato:** com o contato, a conversa do site entra na conversa da pessoa na marca AVX, como texto de terceiro; sem
  contato, apagada em 24 horas.
- **As ações do mordomo:** a lista fechada da seção 3; a final sai com a planta da demonstração, no PR do site, e muda só por PR nos
  dois repositórios.
- **A parte do teto do dia:** o chat do site para quando o gasto do dia dele chega à metade do teto do dia (R$ 20), com o aviso técnico
  uma vez por dia; não é teto novo.
