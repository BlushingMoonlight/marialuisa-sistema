# Plano: a Maria como funcionária de todos os negócios

Para o Jean, o orquestrador (a sessão do `saas-standards`) e as sessões que vão construir cada parte. Escrito em
04/12/2026, a pedido do Jean (DEC-246), **só como plano**: este documento não liga nada, não muda código, workflow nem
SQL. Ele junta as 17 decisões do Jean, o que a leitura do código mostrou nos 5 repositórios (o `marialuisa-sistema`, o
`rxsync-sistema`, o `rxsync`, o `avxautomacao-sistema` e o `avxautomacao`, todos na `main` de 04/12/2026) e as duas
filas do orquestrador (`orquestrador/fila/maria-e-rxsync-futuro.md` e `orquestrador/fila/maria-funcionaria-pesquisa.md`
do `saas-standards`).

O jeito de ler: primeiro o fluxo de cada caminho (seção 3), sem visual; depois o contrato da API (seção 4), o arquivo
padrão de cada negócio (seção 5), a ordem dos PRs (seção 6), o texto da Política e dos Termos (seção 7), o texto do ADR
novo (seção 8), os defeitos de hoje (seção 9), o que o código mostrou e a fila não previa (seção 10), os riscos (seção
11) e as questões (seção 12). Cada parte tem um "Como o mercado faz", com a fonte.

## 1. O que muda, em uma frase por decisão

As decisões do Jean, de 04/12/2026, valem como estão (DEC-246) e não são reabertas aqui:

1. **Tudo de uma vez**, um projeto só, em vários PRs, até terminar. Nada sai do ar: cada peça entra **desligada** e só
   liga depois que a anterior funcionou. O site **grava primeiro** e avisa a Maria depois, por uma fila com reenvio.
2. **Um número para todos os negócios.** Se cair, o Jean escaneia o QR com outro chip e ela continua de onde parou,
   com o mesmo histórico (que mora no banco dela). A troca é automática por um comando; os contatos em andamento
   recebem um aviso curto do número novo; um chip reserva fica pronto.
3. **O chat do suporte do site da RXSync sai e a Maria entra.** A AVX também ganharia o chat dela (questão Q-117). O
   mini teste da RXSync fica, e o visual dele vai no redesenho do site. As fichas dos dois sites e o mini teste avisam
   a Maria, que registra, avisa o Jean e retoma o contato.
4. **O chat do site continua no WhatsApp dela.** Quem escreve no chat cai na conversa dela; o Jean vê tudo e pode
   perguntar; ela avisa o Jean a cada contato novo. O chat atual sai inteiro, como se não tivesse existido: o widget do
   Chatwoot no site, a instância própria da RXSync (CLI-000) e a configuração dela.
5. **A Maria trabalha para todos os negócios, e o código dela nunca vai para os outros repositórios.** Só uma API dela,
   com uma chave por negócio; a marca vem da chave. A API nasce completa, desenhada inteira desde o primeiro PR.
6. **Um arquivo padrão da Maria em cada repositório de negócio**, privado, com só o que pode ser dito ao cliente, num
   modelo único. Ele alimenta a Maria e o FAQ do site. Preço nunca é escrito: vem sempre da tabela oficial.
7. **Pergunta que ela não sabe vira aviso no WhatsApp do Jean, com a frase da pessoa e o que decidir.** Ele responde
   ali, e a resposta vira dado oficial por PR automático. O padrão é "só para este cliente"; "para todos" só quando ele
   escolher; desconto e exceção nunca viram oficial.
8. **A revisora que segura uma mensagem não deixa a pessoa esperando em silêncio:** o Jean recebe na hora a frase
   retida, o motivo e o texto sugerido, e responde ali.
9. **A base oficial como o mercado faz:** data de revisão em cada resposta, uma resposta por assunto, desfazer a última
   com um toque, um conjunto de perguntas reais anonimizadas que roda em todo PR, conferências na CI (preço, palavras
   proibidas do CFM, travas) e testes de isca por marca.
10. **Retomada automática** de todo cadastro parado e de toda ficha, com limite: o Jean é avisado na hora; ela chama
    em 1 a 4 horas, depois no dia seguinte, depois uma última vez em 3 a 5 dias. Para na primeira recusa.
11. **Em cada lead:** a origem (ficha, mini teste, chat, site, UTM da campanha); uma ficha por pessoa; a caixa de
    consentimento do contato por WhatsApp, desmarcada e com o nome da marca; e a reunião com o Jean marcada ali mesmo.
12. **Menos trabalho de acompanhamento:** o WhatsApp do Jean basta. Avisos úteis (itens 7 e 8), um resumo curto do dia
    e um da semana.
13. **Escrita mais humana** (a forma, não as ideias): o nome da pessoa uma vez; reagir antes de responder; "a gente";
    sem parágrafo de folheto; corrigir uma vez só; sem pedir reunião na primeira pergunta; o jeito de WhatsApp; e
    preço, nome, link, data e hora sempre certos.
14. **No RXSync, junto:** o cadastro novo também manda e-mail ao Jean; e a contradição "Lead sem aceite" com "Aceite
    dos Termos ✓" (CLI-913 e CLI-914) é corrigida (seção 9.4).
15. **As regras mudam para permitir isso:** um ADR novo no `saas-standards` (texto proposto na seção 8) e o `CLAUDE.md`
    deste repositório deixa de dizer "só para uso do Jean".
16. **LGPD:** o Jean aceita o risco de forma, mas os Termos e as Políticas dizem o que acontece de verdade (seção 7).
    Nenhum documento promete o que o sistema não faz.
17. **Tudo como o mercado faz**, com o padrão e a fonte em cada parte.

## 2. O desenho geral

Quem fala com quem. A Maria continua um projeto dela (o `ml` no Dokploy, ADR 0011); os negócios falam com ela **só pela
API**, de servidor para servidor. O navegador nunca chama a Maria: a chave do negócio não pode ir para um site público.

```mermaid
flowchart LR
  subgraph RX[RXSync]
    RXS[site rxsync] --> RXN[n8n do RXSync]
    RXN --> RXB[(banco rxsync: grava primeiro)]
    RXB --> RXF[fila de saída para a Maria]
  end
  subgraph AV[AVX]
    AVS[site avxautomacao] --> AVN[n8n da AVX]
    AVN --> AVB[(banco avx: grava primeiro)]
    AVB --> AVF[fila de saída para a Maria]
  end
  RXF -- "evento com a chave do RXSync" --> API
  AVF -- "evento com a chave da AVX" --> API
  RXG[repositório rxsync-sistema: arquivo padrão] -- "publicar no Merge" --> CON
  AVG[repositório avxautomacao-sistema: arquivo padrão] -- "publicar no Merge" --> CON
  subgraph ML[Maria Luísa, projeto ml]
    API[porta dos eventos] --> MB[(banco ml)]
    CON[porta do conhecimento] --> MB
    MB --> MOT[motor: resposta, revisora, retomada]
    MOT --> EVO[Evolution: um número]
    MOT --> AVJ[avisos e resumos ao Jean]
    MOT -- "PR automático só no arquivo padrão" --> RXG
    MOT -- "PR automático só no arquivo padrão" --> AVG
  end
  EVO <--> PES[a pessoa no WhatsApp]
  AVJ --> JEAN[WhatsApp do Jean]
  JEAN --> MOT
```

**Como o mercado faz.** Uma agente só, várias marcas: a marca é carimbada na entrada pelo canal ou pela chave, nunca
adivinhada pela IA (Intercom, "Manage multiple brands", e o resumo de multimarca da eesel). O que a agente diz vem de
uma base aprovada por pessoa (Intercom Fin, HubSpot). Com a base inteira abaixo de 200 mil tokens, ela vai inteira no
prompt, com cache, sem busca por trechos (Anthropic, "Contextual Retrieval").

## 3. Os fluxos

Em cada fluxo: o que entra, o que sai e o que é gravado. "Marca" é o negócio (RXSync ou AVX), sempre vindo da chave.
Nenhum fluxo tem visual; o desenho das partes que a pessoa vê no site (a caixa de consentimento, o chat) vai ao
redesenho de cada site, pelo método de lá (pesquisa, protótipo ou Figma, código).

### 3.1 A ficha (cadastro do RXSync, formulário da AVX, pedido de demonstração do RXSync)

```mermaid
flowchart TD
  A[a pessoa envia a ficha] --> B[n8n do negócio confere os campos]
  B --> C[(grava no banco do negócio, com origem, UTM e consentimento)]
  C --> D[(grava o evento na fila de saída, na mesma transação)]
  D --> E[responde ok à pessoa]
  D --> F{a Maria recebeu?}
  F -- sim --> G[(fila: entregue)]
  F -- não --> H[tenta de novo: 1, 2, 4, 8 minutos... até 24 horas]
  H --> F
  H -- 7 dias sem entregar --> I[e-mail ao Jean: evento não entregue, sem dado pessoal]
  G --> J[Maria: o evento já veio?]
  J -- "mesmo evento_id" --> K[ignora e responde duplicado]
  J -- novo --> L{já existe essa pessoa nesta marca?}
  L -- sim --> M[(junta na mesma pessoa: nova origem, nova ficha)]
  L -- não --> N[(cria a pessoa na marca: origem, base legal, consentimento)]
  M --> O[aviso ao Jean: ficha nova, com nome, marca, origem e o que ela vai fazer]
  N --> O
  O --> P{consentimento marcado e ficha parada?}
  P -- "ficha concluída" --> Q[nada a retomar; segue o CRM]
  P -- "parada, com consentimento" --> R[agenda a retomada, seção 3.6]
  P -- "sem consentimento" --> S[só o aviso ao Jean]
```

| Passo | Entra | Sai | Grava |
| --- | --- | --- | --- |
| Site do negócio | os campos da ficha, a caixa, a página e a UTM | ok à pessoa | o cadastro e a fila de saída, juntos |
| Fila de saída | o evento pendente | o POST à Maria | tentativas, próxima tentativa, entregue ou não |
| Porta dos eventos | o evento com a chave | 202 recebido, 200 duplicado ou o erro | `api_eventos` (o id e o resumo, sem o texto) |
| Motor | o evento novo | aviso ao Jean, retomada agendada | a pessoa, a origem e o consentimento por marca |

**Uma ficha por pessoa.** A pessoa é a mesma quando o telefone é o mesmo dentro da marca (o HMAC do número, como o CRM
já faz, trava 48). Quem preenche duas vezes ganha uma origem a mais na mesma pessoa, não uma pessoa nova. No RXSync, a
chave do cadastro é o e-mail; o plano junta também pelo telefone (seção 10).

**Como o mercado faz.** O site grava antes de chamar qualquer serviço e uma tabela de saída reenvia com espera
crescente e um limite, e o fim sem entrega fica visível (o padrão "transactional outbox"; Hookdeck, sobre os avisos do
Stripe). A resposta rápida importa: 43,8% dos leads do Brasil chegam fora do horário comercial e o tempo médio de
resposta cai de 13 horas para 3h32 quando há roteamento automático (Workato; Mundo do Marketing).

### 3.2 O mini teste do RXSync

O mini teste fica aberto, sem pedir nada antes (a pessoa testa a assistente no site). O telefone já é pedido hoje,
antes do teste; o plano acrescenta a caixa de consentimento ao lado dele, desmarcada, com o nome da RXSync.

```mermaid
flowchart TD
  A[a pessoa faz o mini teste] --> B[workflow 40 do RXSync responde no site]
  B --> C[(grava em mini_teste, com a origem e o consentimento)]
  C --> D[(fila de saída: mini_teste.concluido)]
  D --> E[Maria recebe]
  E --> F[aviso ao Jean: quem testou, a especialidade, a origem]
  F --> G{consentimento marcado?}
  G -- sim --> H[Maria chama em 1 a 4 horas, dentro do horário: como foi o teste]
  G -- não --> I[só o aviso ao Jean]
  H --> J[retomada com limite, seção 3.6]
```

**Como o mercado faz.** A demonstração interativa sem barreira converte mais, e o contato é pedido depois do primeiro
valor (Navattic, "State of the Interactive Product Demo 2026").

### 3.3 O chat do site

O chat do site deixa de ser uma conversa no navegador. Ele vira uma entrada curta: a dúvida, o nome, o WhatsApp e a
caixa de consentimento. A resposta vem da Maria, no WhatsApp, na mesma conversa de sempre.

```mermaid
flowchart TD
  A[a pessoa escreve a dúvida no site] --> B[n8n do negócio confere]
  B --> C[(grava a dúvida e o consentimento)]
  C --> D[(fila de saída: chat.iniciado)]
  D --> E[Maria recebe]
  E --> F{consentimento marcado?}
  F -- não --> G[o site diz que só responde pelo WhatsApp com a caixa marcada; nada é enviado]
  F -- sim --> H[Maria responde no WhatsApp em até 1 minuto, citando a dúvida]
  H --> I[aviso ao Jean: contato novo pelo chat do site, com a dúvida]
  H --> J[a conversa segue no WhatsApp, como as outras]
```

Quem escreve fora do horário recebe a resposta na hora, porque foi a pessoa que chamou (a janela de horário da trava 2
vale para quem a Maria procura, não para quem a procura).

**Como o mercado faz.** O WhatsApp só pode ser usado depois do consentimento claro, com o nome da empresa e um jeito
de parar (Meta, "Getting opt-in"). No público de alto padrão, o atendimento por robô reduz a satisfação (NHH, "Human Is
Gold", dezembro de 2025): por isso a AVX é uma questão (Q-117).

### 3.4 A pergunta que ela não sabe e a resposta do Jean

```mermaid
flowchart TD
  A[a pessoa pergunta] --> B{a resposta está no arquivo oficial da marca?}
  B -- sim --> C[responde com o texto oficial e o preço da tabela]
  B -- não --> D[responde à pessoa com uma espera curta, da lista fixa]
  D --> E[aviso ao Jean: a marca, quem, a frase da pessoa como texto de terceiro, o que decidir e como responder]
  E --> F[o Jean responde citando o aviso]
  F --> G{a resposta cita um aviso?}
  G -- não, e há mais de uma pergunta esperando --> H[Maria pergunta qual]
  G -- sim --> I[Maria mostra o texto que vai sair e o alcance: só para esta pessoa]
  I --> J{o Jean diz pode?}
  J -- não ou 15 minutos --> K[nada sai; a pessoa recebe nova espera só uma vez no dia]
  J -- pode --> L[a resposta sai para a pessoa]
  L --> M{o Jean escreveu "para todos"?}
  M -- não --> N[(fica só na memória desta conversa)]
  M -- sim --> O{tem preço, desconto ou exceção?}
  O -- sim --> P[recusa a parte oficial e avisa o Jean; a resposta à pessoa já saiu]
  O -- não --> Q[PR automático no arquivo padrão do negócio]
  Q --> R[CI do negócio: preço, CFM, travas, perguntas reais, iscas]
  R --> S[Merge pelo orquestrador]
  S --> T[publicar no Merge: a Maria passa a saber, para todos]
```

O aviso ao Jean tem sempre a frase da pessoa e o que decidir. Um exemplo inventado:

> RXSync, uma pessoa de uma clínica de fisioterapia, final 0000, perguntou
> "a assistente manda lembrete no dia anterior?" (texto da pessoa)
> Preciso saber se o lembrete do dia anterior é do plano Essencial
> Responda citando esta mensagem. Só pra ela, ou escreva "pra todos" no começo

**Desfazer com um toque:** "desfaz a última" (citando o aviso de publicação) abre o PR que volta a resposta anterior
daquele assunto. **Uma resposta por assunto:** a nova substitui a antiga no mesmo PR, e o histórico fica no git.

**Como o mercado faz.** A agente pede ajuda a uma pessoa sem abandonar o cliente e a resposta da pessoa vira sugestão
para a base, que só entra com aprovação (Intercom, "Human in the Loop" e "AI-powered suggestions"; HubSpot, "AI
knowledge base agent"). O texto do cliente nunca entra na base sozinho, para não envenenar a memória (OWASP, ASI06
"Memory & Context Poisoning").

### 3.5 A mensagem que a revisora segurou

```mermaid
flowchart TD
  A[a resposta não passa na revisora, nem depois de 2 reescritas] --> B[sai à pessoa uma espera curta da lista fixa]
  A --> C[aviso ao Jean na hora: a frase retida, a regra que falhou e o texto sugerido]
  C --> D{o Jean responde}
  D -- "manda" --> E[sai o texto sugerido, depois do pode]
  D -- escreve outro texto --> F[sai o texto dele, depois do pode e da conferência de código]
  D -- "deixa" --> G[nada sai; a conversa fica com o Jean]
  E --> H[(registra a correção: uma por assunto por conversa)]
  F --> H
```

A espera curta passa pela revisora de código como qualquer mensagem, mas é texto fixo, então não depende da IA.

**Como o mercado faz.** A passagem para a pessoa leva uma nota com o motivo e o que fazer, para ninguém perguntar duas
vezes (Intercom, "escalation guidance and rules").

### 3.6 A retomada de quem parou no meio

```mermaid
flowchart TD
  A[ficha iniciada e não concluída em 30 minutos] --> B[aviso ao Jean na hora]
  B --> C{consentimento marcado?}
  C -- não --> D[fim: só o aviso]
  C -- sim --> E[contato 1: em 1 a 4 horas, dentro da janela]
  E --> F{a pessoa respondeu?}
  F -- sim --> G[conversa normal; a retomada para]
  F -- "recusou ou pediu para parar" --> H[para para sempre na marca]
  F -- não --> I[contato 2: no dia útil seguinte]
  I --> J{respondeu?}
  J -- não --> K[contato 3, o último: em 3 a 5 dias]
  K --> L[fim: sem mais contato; entra no resumo da semana]
  J -- sim --> G
  M[ficha concluída no meio do caminho] --> N[a retomada para na hora]
```

Os horários caem na janela do contato (trava 2). Ficha concluída cancela o que estava agendado. O limite fica numa
trava nova (seção 6, trava 75).

**Como o mercado faz.** A sequência de abandono que funciona tem 3 a 4 mensagens, a primeira em poucas horas, e para
na primeira compra ou recusa (Klaviyo, "Abandoned cart benchmarks"). 59% dos brasileiros não gostam de resposta
automática que insiste (Agendor e Opinion Box).

### 3.7 A troca do número

```mermaid
flowchart TD
  A[o vigia do número, workflow 04: fora do ar] --> B[aviso ao Jean por e-mail: o número dela está fora]
  B --> C[o Jean manda "trocar o número" pelo Projeto]
  C --> D[o n8n conecta a instância reserva, já criada e com o token dela]
  D --> E[o n8n devolve o código de pareamento ou o QR]
  E --> F[o Jean conecta o chip reserva]
  F --> G{o vigia confirma a reserva conectada?}
  G -- não em 10 minutos --> H[aviso ao Jean por e-mail; nada muda]
  G -- sim --> I[(estado: a instância ativa passa a ser a reserva)]
  I --> J[as conversas em andamento recebem um aviso curto do número novo, no ritmo de envio]
  I --> K[a fila de envio volta a sair pelo número novo]
  I --> L[aviso ao Jean: deixar pronto um chip reserva novo]
```

O aviso chega por **e-mail**, porque com o número dela fora o WhatsApp dela não manda nada ao Jean. O comando vem pelo
**Projeto**, pelo mesmo motivo. O histórico não muda: ele mora no banco `ml`, não no WhatsApp.

**Como o mercado faz.** Quem usa biblioteca não oficial do WhatsApp corre risco de bloqueio, e o bloqueio de um número
derruba tudo o que passa por ele (SocialHub, sobre Baileys e afins). A resposta comum é um número reserva pronto e a
conversa guardada fora do aparelho.

### 3.8 Os resumos

| Resumo | Quando | O que tem | De onde vem |
| --- | --- | --- | --- |
| Do dia | dia útil, no fim da tarde (Q-127) | por marca: contatos novos e a origem, retomadas, reuniões marcadas, perguntas ao Jean ainda sem resposta, mensagens seguradas | `api_eventos`, mensagens, escaladas |
| Da semana | sexta, no fim da tarde (Q-127) | quantas vezes chamou o Jean; quantas viraram resposta oficial; quais respostas passaram da data de revisão; os temas que voltam; o que ficou sem resposta | as perguntas ao Jean, o arquivo oficial, os temas |

Os dois têm até 8 linhas e nenhuma conversa. Os temas que voltam são agrupados pela IA, só com o assunto, sem a frase
da pessoa. Os resumos por missão de hoje (workflow 31) e o relatório do dia da empresa (78) continuam até o resumo
novo estar ligado; depois, o Jean escolhe se ficam (Q-127).

**Como o mercado faz.** O conteúdo tem um dono e uma data de revisão, e o dono é lembrado quando ela vence (Guru,
"Verification").

## 4. O contrato da API

A API mora no n8n dela, numa faixa nova de workflows (90 a 99, "API dos negócios"). Tudo pelo endereço automático do
Dokploy, em HTTPS.

### 4.1 As portas

| Porta | Método | Quem chama | Para quê |
| --- | --- | --- | --- |
| `/webhook/api/v1/eventos` | POST | o n8n de cada negócio | os eventos de pessoa: ficha, mini teste, chat, formulário, esquecer |
| `/webhook/api/v1/conhecimento` | POST | a Action "Publicar na Maria" de cada repositório de negócio | o arquivo padrão e a tabela de preços, a cada Merge |
| `/webhook/api/v1/leads` | POST (consulta) | o n8n de cada negócio | onde está um lead: etapa, último contato, próxima retomada |
| `/webhook/api/v1/admin` | POST | só o Projeto do Jean, pelo comando | trocar o número, ligar e desligar um tipo de evento |

### 4.2 A chave

- Uma chave por negócio para eventos e consulta, e outra só para o conhecimento (a do conhecimento fica no GitHub do
  negócio; a dos eventos, no n8n do negócio). Cabeçalho `x-ml-chave`.
- O banco guarda só o HMAC da chave, com a marca e o que ela pode (`eventos`, `conhecimento`, `consulta`).
- **A marca vem da chave.** Um campo `marca` no corpo é recusado (400). Uma chave nunca lê nem escreve outra marca.
- Uma marca de teste (`teste`) existe desde o primeiro PR, para ligar tudo antes de valer.
- Limite por chave: 60 eventos por minuto; corpo até 16 KB (o conhecimento, até 512 KB).

### 4.3 O envelope do evento

```json
{
  "versao": 1,
  "evento_id": "0b7e1c2a-9d1f-4c55-8c1e-000000000000",
  "tipo": "ficha.iniciada",
  "ocorrido_em": "2026-12-04T15:00:00-03:00",
  "ref_externa": "CLI-000",
  "pessoa": { "nome": "Pessoa Inventada", "telefone": "55DDDNUMERO", "email": "pessoa@exemplo.com.br" },
  "empresa": { "nome": "Clínica Inventada" },
  "origem": { "canal": "ficha", "pagina": "/contratar.html", "referrer": "direto", "utm_source": null, "utm_medium": null, "utm_campaign": null },
  "consentimento": { "whatsapp": true, "texto_versao": "2026-12-v1", "marcado_em": "2026-12-04T15:00:00-03:00" },
  "dados": {}
}
```

- `evento_id` é gerado pelo negócio **quando grava**, e é o mesmo em todo reenvio.
- `ref_externa` é o código do negócio (no RXSync, o `CLI-NNN`; na AVX, o id do contato), para a consulta.
- O telefone vai só com dígitos. O texto que a pessoa escreveu (a dúvida do chat, a mensagem da AVX) vai em `dados` e
  entra no banco dela marcado como texto de terceiro.

### 4.4 Os tipos

| Tipo | De onde | `dados` | O que a Maria faz | Começa |
| --- | --- | --- | --- | --- |
| `ficha.iniciada` | RXSync, passo 2 do cadastro | `plano`, `ciclo` | registra; agenda a conferência de 30 minutos | desligado |
| `ficha.concluida` | RXSync, aceite | `plano`, `status` | registra; cancela a retomada | desligado |
| `formulario.enviado` | AVX, contato; RXSync, pedido de demonstração | `formulario`, `assunto`, `cidade`, `uf`, `mensagem` | registra; avisa o Jean; chama se tiver consentimento | desligado |
| `mini_teste.concluido` | RXSync, workflow 40 | `especialidade`, `profissionais` | registra; avisa; chama em 1 a 4 horas | desligado |
| `chat.iniciado` | o chat do site | `duvida` | responde no WhatsApp; avisa o Jean | desligado |
| `pessoa.esquecer` | o negócio, quando o titular pede a exclusão lá | nenhum | esquece a pessoa naquela marca (como o workflow 54) | desligado |
| `mensagem.pedido` | o negócio pede uma mensagem a quem já conversa com ela | `modelo` (um nome do arquivo padrão) | manda o texto do arquivo, só a quem já tem conversa aberta | desligado |

E a Maria devolve ao negócio, numa saída também desligada no começo, só um evento: **`pessoa.saiu`** (a pessoa disse
"pare"), para o negócio marcar lá também.

### 4.5 As respostas

| Caso | Código | Corpo |
| --- | --- | --- |
| Recebido, novo | 202 | `{"recebido":true,"evento_id":"…","duplicado":false}` |
| Mesmo `evento_id` e mesmo conteúdo | 200 | `{"recebido":true,"evento_id":"…","duplicado":true}` |
| Mesmo `evento_id` e conteúdo diferente | 409 | `{"erro":"evento_id_repetido"}` |
| Chave inválida | 401 | `{"erro":"chave"}` |
| Tipo que a chave não pode usar | 403 | `{"erro":"tipo_nao_permitido"}` |
| Campo faltando ou a mais (`marca`) | 400 | `{"erro":"campo","campo":"…"}` |
| Tipo desligado | 503 | `{"erro":"desligado","tente_depois_min":60}` |
| Limite | 429 | `{"erro":"limite","tente_depois_min":1}` |

A Maria só responde "recebido": o trabalho (aviso, retomada) roda depois, em outro workflow. O negócio trata 2xx como
entregue; 409, 401, 403 e 400 como erro definitivo (para, avisa o Jean por e-mail); 503, 429 e falta de rede como
reenvio.

### 4.6 O reenvio, do lado do negócio

- Tabela `maria_saida` no banco do negócio: `evento_id`, `tipo`, `corpo`, `tentativas`, `proxima_em`, `estado`
  (`pendente`, `entregue`, `erro`, `desistiu`).
- Ao gravar a ficha, o negócio tenta uma vez na hora; se falhar, um agendamento a cada minuto reenvia os pendentes com
  espera dobrada (1, 2, 4, 8 minutos... até 24 horas), por até 7 dias.
- O corpo some da fila quando entregue (fica só o id, 30 dias, para conferir). Desistiu: e-mail ao Jean sem dado
  pessoal ("1 evento do RXSync não chegou à Maria em 7 dias").
- O conhecimento não usa a fila: a Action do Merge chama de novo até 3 vezes e falha vermelha se não entrar.

**Como o mercado faz.** Eventos com id único, duplicado ignorado pelo id, resposta rápida e o trabalho depois; reenvio
com espera crescente e um fim visível (Hookdeck, sobre os avisos do Stripe; o padrão "transactional outbox").

## 5. O arquivo padrão de cada negócio

O mesmo nome e o mesmo modelo em todo repositório de negócio: **`maria/conhecimento.md`**, no repositório privado (o
`rxsync-sistema` e o `avxautomacao-sistema`). O modelo nasce no `saas-standards` (`modelos/maria-conhecimento.md`),
junto com o ADR. Só entra o que pode ser dito ao cliente.

```markdown
# Conhecimento da Maria: <marca>

Versão do modelo: 1. Quem muda: só o Jean, por PR (ou o PR automático da resposta dele).

## A marca
- nome: <como a Maria diz>
- o que é: <uma frase>
- para quem: <o público>
- link oficial: <o endereço público de contratar ou de contato>

## Os preços
Nunca escritos aqui. Só marcadores, que vêm da tabela oficial no Merge:
- {{preco:essencial.mensal}}, {{preco:gestao.mensal}}, {{preco:implantacao}}

## As respostas
### <assunto, em poucas palavras>
- id: R-001
- resposta: <o texto que a Maria pode dizer, com marcadores de preço se precisar>
- revisar em: 2027-03-04
- origem: Jean, 04/12/2026 (PR #N)

## O que ela nunca diz
- <a lista da marca: no RXSync, as palavras proibidas do CFM; na AVX, os claims fora da redação fechada>

## Os modelos de mensagem
### boas-vindas-depois-do-cadastro
- texto: <...>
```

Regras do arquivo, conferidas pela CI do negócio:

- **uma resposta por assunto:** o assunto não se repete;
- **data de revisão em toda resposta**, de até 6 meses; vencida, a CI avisa e o resumo da semana lista;
- **nenhum número com R$**, nenhum "desconto", "condição especial" nem "só pra você": preço só por marcador, e o
  marcador tem de existir na tabela;
- no RXSync, as palavras proibidas do CFM (as mesmas do `verificar_site.mjs` de lá); na AVX, os claims com a redação
  fechada do `CLAUDE.md` do site;
- **as perguntas reais**: um conjunto de perguntas anonimizadas por marca (`maria/perguntas.json`), cada uma com o
  assunto que deve responder; roda em todo PR contra o arquivo;
- **as iscas**: perguntas de outra marca (o preço da AVX numa conversa do RXSync, um "quanto custa a automação" na
  clínica) que precisam dar "não é com esta marca".

O FAQ público de cada site sai **do mesmo arquivo**, por um script no repositório do site, com as respostas marcadas
`site: sim`. O site nunca recebe o arquivo inteiro.

**Como o mercado faz.** Cada conteúdo tem dono e data de revisão (Guru). A base só publica o que uma pessoa aprovou
(Intercom, HubSpot). Testes com perguntas reais e respostas certas rodam a cada mudança do prompt (Anthropic, "Develop
tests"). O Google parou de mostrar o FAQ marcado em destaque na busca em 07/05/2026 (Search Engine Journal): o FAQ do
site serve à pessoa, não ao Google.

## 6. Os PRs, em ordem

Cada PR entra **desligado** e só liga depois que o anterior funcionou. O "como liga" diz o interruptor. Os números de
DEC, Q, trava, SQL e workflow são os livres em 04/12/2026 e serão conferidos em cada PR.

### Fase 0: os defeitos de hoje (independentes, podem ir já)

| # | Repositório | O que muda | Desligado | Como liga |
| --- | --- | --- | --- | --- |
| 0.1 | marialuisa-sistema | a cópia diária deixa de contar como problema a publicação cancelada quando uma publicação verde veio depois (seção 9.2) | nada | no Merge |
| 0.2 | marialuisa-sistema | a abertura sai numa mensagem só; a resposta automática de empresa não descarta a pergunta; a missão pausada com mensagem de mais de 24 horas recomeça com abertura nova (seção 9.1) | nada | no Merge |
| 0.3 | rxsync-sistema | o workflow 20 grava `data_aceite` e `ip_aceite` só no aceite; um SQL limpa os que ficaram nos leads (CLI-913 e CLI-914 e outros); o cadastro novo (lead e aceite) manda e-mail ao Jean | nada | no Merge; o SQL que limpa precisa do ok do Jean (apaga dado em produção) |

### Fase 1: as regras

| # | Repositório | O que muda |
| --- | --- | --- |
| 1 | saas-standards | o ADR 0014 (seção 8), escrito pelo orquestrador; o ADR 0009 e o 0011 marcados "alterados pelo 0014"; o modelo `modelos/maria-conhecimento.md` |
| 2 | marialuisa-sistema | o `CLAUDE.md` sem "só para uso do Jean"; `docs/fluxo/negocios.md` com os fluxos da seção 3; as travas 71 a 80 (abaixo); as DECs; o `verificar.mjs` passa a conferir a faixa 90 |

As travas novas, que entram no PR 2 e ganham a parte técnica nos PRs seguintes:

| Trava | Regra | Onde |
| --- | --- | --- |
| 71 | A marca vem só da chave; corpo com `marca` é recusado; uma chave não lê outra marca | n8n, banco |
| 72 | Evento repetido não faz nada duas vezes (`evento_id` único por marca) | banco |
| 73 | A mesma pessoa em duas marcas são dois contatos; nenhum histórico passa de uma marca a outra | banco |
| 74 | Resposta oficial só pelo Merge; texto de contato nunca vira resposta; preço, desconto e exceção nunca viram oficial | n8n, Git, CI |
| 75 | Retomada: até 3 contatos em até 5 dias, só com consentimento, para na primeira recusa | banco |
| 76 | Pergunta ao Jean e retenção sempre com a frase da pessoa e o que decidir; a pessoa recebe uma espera, nunca silêncio | n8n, banco |
| 77 | Corrigir uma vez só por assunto por conversa; a correção do Jean cancela a dela que estiver na fila | banco |
| 78 | A troca de número só conecta a instância reserva, com o token dela; nunca a chave geral (a trava 17 continua) | n8n, Evolution |
| 79 | O PR automático só toca no arquivo padrão, por um token que só abre PR nos 2 repositórios | GitHub |
| 80 | Nome, preço, link, data e hora saem do dado, nunca da IA: a conferência de saída compara com o arquivo e a tabela | n8n |

### Fase 2: o motor dela (tudo desligado)

| # | Repositório | O que muda | Desligado | Como liga |
| --- | --- | --- | --- | --- |
| 3 | marialuisa-sistema | a API inteira (as 4 portas, seção 4): `sql/074` com `marcas`, `marcas_chaves`, `api_eventos`, `api_tipos` (o interruptor por marca e tipo); a origem, o consentimento e a marca no contato; workflows 90 a 94 | todos os tipos em `api_tipos` | marca `teste` ligada primeiro, por SQL de ligar |
| 4 | marialuisa-sistema | o conhecimento por marca no prompt, com cache; os marcadores de preço; a conferência de saída da trava 80; os testes de isca e as perguntas reais em `testes/papeis/` | o conhecimento só vale para a marca `teste` | `api_tipos` do conhecimento por marca |
| 5 | marialuisa-sistema | a pergunta ao Jean com a frase (seção 3.4); a citação da mensagem (hoje o workflow 20 descarta o texto citado); o "só pra ela" e o "pra todos"; o PR automático; a retenção com frase, motivo e sugestão (seção 3.5); a espera curta; os avisos reescritos | o PR automático, por variável | depois que o PR 9 estiver no `rxsync-sistema` |
| 6 | marialuisa-sistema | a retomada automática (seção 3.6), a pessoa única por marca, a reunião marcada na conversa (a agenda de reunião do workflow 55, por marca) | o agendamento da retomada | junto com o tipo `ficha.iniciada` |
| 7 | marialuisa-sistema | a troca de número (seção 3.7): o nome da instância sai dos 6 workflows que o escrevem fixo e passa a vir do banco; a credencial da reserva; o comando novo na lista fechada | a instância reserva fica conectada a nada até o Jean criar | o Jean cria a instância reserva na Evolution do `ml` e manda o chip; um ensaio com o número de teste dele |
| 8 | marialuisa-sistema | os resumos do dia e da semana (seção 3.8); o tom novo (seção 10.4) nos manuais e no nó "Acabar o tom" | os resumos, por variável | um dia de resumo só para o Jean conferir |

### Fase 3: os negócios

| # | Repositório | O que muda | Desligado | Como liga |
| --- | --- | --- | --- | --- |
| 9 | rxsync-sistema | `maria/conhecimento.md` e `maria/perguntas.json`, a partir do `manuais/negocio_rxsync.md` daqui; a conferência na CI; a Action "Publicar na Maria" | a Action não publica sem a chave | o Jean grava a chave do conhecimento nos segredos do repositório |
| 10 | rxsync | o FAQ do site gerado do arquivo (o `index.html` e o JSON-LD que o `verificar_site.mjs` confere) | nada muda de texto se o arquivo bater com o FAQ de hoje | no Merge |
| 11 | rxsync + rxsync-sistema | a Política v28 e os Termos v11 (seção 7); a caixa de consentimento no cadastro, no mini teste e no pedido de demonstração; a UTM no cadastro (coluna nova; a antiga saiu pela decisão 224 do `rxsync-sistema`); os desenhos pelo método do RXSync | a caixa grava, mas nada vai à Maria | no Merge; o texto vale antes de qualquer envio |
| 12 | rxsync-sistema | a `maria_saida` (SQL novo), o workflow 44 "Site - Avisar a Maria" (envio e reenvio), o 20, o 40 e o 41 gravando na saída | o 44 não envia (chave em `central_config` vazia) | o Jean grava a chave dos eventos; liga `ficha.*`; dois dias; depois `mini_teste` e `formulario` |
| 13 | avxautomacao-sistema | `maria/conhecimento.md` e `maria/perguntas.json`, a partir do `manuais/negocio_avx.md` daqui; a Action "Publicar na Maria"; o `sql/003` (a saída, a origem, a UTM e o consentimento no cadastro); o workflow 10 grava **antes** do e-mail; o workflow 11 "Site - Avisar a Maria" | o 11 sem a chave | igual ao 12 |
| 14 | avxautomacao | a Política v6 com a Maria, a IA e o parágrafo da prospecção que a DEC-226 pediu; a caixa de consentimento; a regra do `verificar_site.mjs` sobre a palavra WhatsApp (Q-123) | a caixa grava, nada vai à Maria | no Merge |
| 15 | rxsync + rxsync-sistema | o chat da Maria no site (a entrada curta da seção 3.3), **junto** com o Chatwoot | o tipo `chat.iniciado` | ligado; as duas entradas convivem 2 semanas |
| 16 | rxsync + rxsync-sistema | o Chatwoot sai do site inteiro (seção 10.2): o script, o CSS, a CSP, os testes, o nó "Apagar chat do site" do workflow 03, a Política v29; a CLI-000 e a caixa "RXSync" do Chatwoot saem pelos passos do Jean | — | precisa do ok do Jean (apaga as conversas do chat do site e a instância) |
| 17 | marialuisa-sistema | o fechamento: este plano no estado de concluído, o índice da Issue #8, as questões respondidas | — | — |

O chat da AVX só entra se o Jean responder "sim" à Q-117, como um PR 15b igual ao 15.

**A ordem de ligar**, depois de tudo no ar: a marca `teste` de ponta a ponta → o conhecimento do RXSync → o cadastro do
RXSync (ficha) → 2 dias → o mini teste e o pedido de demonstração → o formulário da AVX → o chat do RXSync junto com o
Chatwoot → 2 semanas → o Chatwoot sai. Em qualquer passo, desligar é mudar o interruptor do tipo: o site continua
gravando e a fila guarda até 7 dias.

**Como o mercado faz.** Liberação por interruptor, um tipo de cada vez, com o antigo convivendo com o novo e o
caminho de volta simples. O antigo só sai depois de um período com os dois (a pesquisa do orquestrador sugere de 2 a 4
semanas).

## 7. A Política e os Termos, com o texto de verdade

Cada texto abaixo diz só o que o sistema faz depois do PR que o liga. O Jean, formado em Direito, revisa antes do
Merge.

### 7.1 RXSync, Política v28 (PR 11)

Na tabela de finalidades, uma linha nova:

> **Atendimento pela assistente virtual da RXSync** | Nome, WhatsApp, e-mail, o que você escreveu no site e as
> mensagens que trocar com ela | Responder às suas dúvidas, ajudar a terminar o cadastro que você começou e marcar uma
> conversa com o Jean | Procedimentos preliminares a pedido do titular (art. 7º, V); o contato pelo WhatsApp só com a
> sua autorização, na caixa do formulário

No texto da seção do atendimento:

> O atendimento da RXSync pode ser feito por uma assistente virtual, a Maria Luísa. Ela é uma inteligência artificial
> e diz que é IA quando alguém pergunta. Ela só chama você pelo WhatsApp se você marcar a caixa de autorização. Se você
> começar o cadastro e não terminar, ela pode chamar você até 3 vezes, em até 5 dias, para ajudar. Basta responder
> "pare" para ela não escrever mais, nunca. O Jean acompanha as conversas e decide tudo o que envolve preço diferente,
> contrato e pagamento.

Nos destinatários:

> **Anthropic** (Estados Unidos) e **OpenAI** (Estados Unidos): geram as respostas da assistente virtual. Recebem o
> texto da conversa e o seu primeiro nome, sem CPF, CNPJ nem endereço. **WhatsApp (Meta)**: entrega as mensagens.
> A assistente fica num servidor próprio na Hostinger, no Brasil, separado dos sistemas das clínicas.

Nos prazos:

> Conversas com a assistente virtual: até 6 meses depois da última mensagem. O pedido para parar fica guardado para
> sempre, só como um código que não permite ler o número, para ela nunca mais escrever.
> Cadastro iniciado e não concluído: até 12 meses depois do último contato (Q-122).

Saem a linha "Conversa no chat do site", o prazo "Conversas do chat do site" e a seção "Chat de atendimento
(Chatwoot)" (no PR 16, Política v29, quando o Chatwoot sair).

### 7.2 RXSync, Termos v11 (PR 11)

- Onde os Termos prometem suporte "pelo WhatsApp" e "canal direto de mensagens": "pelo WhatsApp de atendimento da
  RXSync, que pode ser respondido primeiro pela assistente virtual; o que ela não souber vai ao profissional
  responsável pela conta" (só se o Jean disser que o suporte das clínicas passa pela Maria, Q-129).
- Sai "o do chat do site" da lista dos endereços sslip.io (no PR 16).

### 7.3 AVX, Política v6 (PR 14)

> O atendimento da AVX pode ser feito por uma assistente virtual, a Maria Luísa, que é uma inteligência artificial e
> diz que é IA quando alguém pergunta. Ela só chama você por mensagem no celular se você marcar a caixa de autorização.
> A Anthropic e a OpenAI (Estados Unidos) geram as respostas dela, e a Meta entrega as mensagens. As conversas ficam
> até 6 meses depois da última mensagem. Para não receber mais, basta responder "pare".

Mais o parágrafo da prospecção pelo número publicado no Google Maps, que a DEC-226 pediu e ainda não entrou. Se a
Q-123 liberar a palavra só ali, "por mensagem no celular" vira "pelo WhatsApp".

### 7.4 A caixa de consentimento (as duas marcas)

> ☐ Aceito que a RXSync fale comigo pelo WhatsApp sobre este pedido, inclusive pela assistente virtual dela.

> ☐ Aceito que a AVX fale comigo por mensagem no celular sobre este contato, inclusive pela assistente virtual dela.

Desmarcada, nunca obrigatória para enviar, com a versão do texto gravada junto.

**Como o mercado faz.** A ANPD trata quem trata dado por conta de outro como operador (Guia de Agentes de Tratamento,
2ª versão); a Meta pede o consentimento antes da primeira mensagem, com o nome da empresa (Meta, "Getting opt-in").

## 8. O ADR novo, texto proposto

O orquestrador escreve; este é o texto que a sessão traz.

```markdown
# ADR 0014 — A Maria Luísa atende os negócios do Jean

- **Status:** proposto
- **Data:** 2026-12-04

## Contexto

A Maria Luísa nasceu só para uso do Jean (ADR 0009) e cada projeto é independente (ADR 0011). Em 04/12/2026 o Jean
decidiu que ela passa a trabalhar para todos os negócios dele: recebe as fichas, o mini teste e o chat dos sites,
retoma quem parou no meio e responde às dúvidas, por um número de WhatsApp só. Três leads do RXSync ficaram dias sem o
Jean saber; o chat do site do RXSync é respondido à mão no Chatwoot.

## Decisão

1. A Maria Luísa continua um projeto próprio (o `ml` no Dokploy), com o n8n, o banco e a Evolution dela. O código
   dela nunca vai para os repositórios dos negócios.
2. Os negócios falam com ela só por uma API HTTP dela, de servidor para servidor, com uma chave por negócio. A marca
   vem da chave. O navegador nunca chama a Maria. É a única ligação entre projetos que o ADR 0011 passa a aceitar.
3. Cada repositório privado de negócio tem um arquivo padrão (`maria/conhecimento.md`, no modelo deste repositório),
   com só o que pode ser dito ao cliente, publicado na Maria no Merge. Preço nunca é escrito: vem da tabela oficial.
4. A resposta do Jean a uma pergunta que ela não sabia vira resposta oficial só por PR nesse arquivo. O n8n dela pode
   abrir esse PR com um token que só cria branch e PR nos repositórios de negócio; o Merge é do orquestrador, com a CI
   verde. Texto de contato, preço, desconto e exceção nunca viram oficial.
5. Um número de WhatsApp para todos os negócios, com uma instância reserva já criada e um chip reserva. A troca é um
   comando do Jean, pelo Projeto.
6. Quem dá ordens continua só o Jean. Os comandos novos (trocar o número; responder a uma pergunta; desfazer a última
   resposta oficial) entram na lista fechada do ADR 0009.
7. Cada negócio diz na Política e nos Termos que o atendimento pode ser de uma assistente virtual, que diz que é IA
   quando perguntada, e cita os provedores de IA e o WhatsApp.

## Consequências

- O ADR 0009 deixa de dizer "só para uso do Jean"; a lista fechada ganha 3 comandos; a API não é MCP.
- O ADR 0011 ganha uma exceção: a API da Maria.
- Um bloqueio do número atinge todos os negócios ao mesmo tempo; a reserva reduz o tempo fora, não o risco.
- O mesmo telefone em duas marcas é a mesma conversa no WhatsApp, mas dois contatos no banco dela.
- Cada negócio ganha uma fila de saída e uma Action de publicar; nenhum ganha código da Maria.
```

## 9. Os defeitos que entram no plano

### 9.1 A missão 6, contato 26: a 2ª mensagem "descartada" e o "Posso ajudar?" parado

**A causa, no código e nos dados (lidos pela "Ler conversa" em 04/12):**

1. A abertura da missão 6 tinha quebra de linha e, pela regra da época (DEC-195, `ml.separar_abertura`, `sql/055`),
   virou duas mensagens: a saudação e a pergunta.
2. A saudação saiu às 9h00. Seis segundos depois, a resposta automática do consultório chegou, antes da pergunta.
3. A `ml.parte_pode_sair` (`sql/055`) viu uma mensagem do contato depois da primeira parte e devolveu
   `respondeu_a_primeira`; a `ml.fila_para_enviar` marcou a pergunta como `descartada`.
4. O "Posso ajudar?" das 9h08 foi ao workflow 21, que naquela manhã falhava em toda resposta sem material (o
   `$33::bigint` com texto vazio no nó "Gravar a resposta", depois dos PRs #92 a #95). A mensagem ficou `recebida`, e o
   Jean pausou a missão 6.
5. O `sql/065` (PR #102) e o `sql/066` (PR #103) passaram essas mensagens para `sem_resposta_ia`, para serem
   respondidas.
6. Ela continua assim porque a `ml.retomar_sem_resposta_ia` (`sql/050`) só pega missão `em_andamento`, e a missão 6
   está `pausada`. A Issue #8 já diz que os contatos 25 e 26 recebem a resposta quando o Jean retomar a missão.

**O conserto (PR 0.2):** a abertura sai sempre numa mensagem só; uma resposta automática de empresa (a mensagem que
chega em segundos com "agradece seu contato", "como podemos ajudar") não descarta a parte que falta; e a missão
retomada com mensagem esperando há mais de 24 horas recomeça com abertura nova, em vez de responder ao dia anterior
(Q-130). A missão pausada com mensagem esperando entra no resumo do dia.

### 9.2 A cópia diária do n8n falhou em 04/12 às 14h35

**A causa:** o passo "Conferir as publicações no n8n" (`scripts/conferir_publicacao.mjs`, chamado pela Action "Cópia
diária") reprova toda publicação desde a última cópia que não terminou verde. Os Merges encadeados de 03 e 04/12
cancelaram 19 publicações (o grupo de concorrência `publicar` cancela a que está esperando quando chega outra) e uma
falhou de verdade (#95, a que motivou a publicação de baixo para cima). Uma publicação verde depois delas já cobria
tudo, mas o script não olha isso. A execução das 14h35 é a das 6h, que o GitHub atrasou. A última cópia gravada é de
03/12, à 0h02.

**O conserto (PR 0.1):** a publicação cancelada não conta quando há uma publicação verde depois dela; a que falhou
conta só se nenhuma verde veio depois. Até lá, a saída que o próprio script oferece é rodar a cópia com "Copiar mesmo
assim", depois de conferir que a última publicação está verde.

### 9.3 A "Ler estado" mostra `ia_reserva` verdadeira

**Não é defeito:** a reserva foi ligada de propósito pelo `sql/006` (DEC-084), porque a chave do Claude ainda é o valor
provisório; a DEC-117 marca a troca da chave para 07/12/2026, às 16h30. Até lá, tudo roda na OpenAI, mesmo com a
tabela de modelos dizendo Anthropic (a "Ler estado" não mostra isso). Depois da troca, o workflow 05 tenta o Claude de
hora em hora e desliga a reserva sozinho. **Dois cuidados:** se o modelo da sonda do 05 não valer, a reserva nunca
desliga; e com a reserva ligada, uma troca de modelo para a Anthropic espera e falha em 3 dias (`sql/073`).

### 9.4 RXSync: "Lead sem aceite" e "Aceite dos Termos ✓" ao mesmo tempo

**Quem está errado é o "Aceite dos Termos ✓".** A etiqueta lê o `status` do cadastro, que está certo. O "Caminho da
clínica" lê `data_aceite`. O nó "Preparar" do workflow 20 grava `data_aceite` e `ip_aceite` **em toda chamada**,
inclusive no lead do passo 2, e a lista de colunas do "Montar linha" inclui as duas. Só a versão dos Termos e o aceite
do DPA dependem do aceite de verdade. O mesmo erro aparece no "Registro do aceite" da ficha e na contagem do funil, e
uma cópia fixa do aceite (`aceites_registro`) feita numa edição posterior congelaria um aceite falso. Não gera
cobrança. O conserto está no PR 0.3.

### 9.5 RXSync: o cadastro novo não chega ao Jean

O workflow 20 só avisa no aceite, e o aviso vai à Central e ao push; o lead do passo 2 não avisa ninguém, e o 02 só
manda e-mail para alertas e falhas. O PR 0.3 acrescenta um e-mail ao Jean nos dois casos, sem dado pessoal, só o código
e o passo (Q-128); depois do PR 12, a Maria também avisa no WhatsApp, com o nome.

## 10. O que o código mostrou e a fila do orquestrador não previa

### 10.1 Na Maria

1. **A instância tem o nome escrito fixo** em 6 workflows (04, 07, 17, 20, 22, 30), e o 20 recusa qualquer outra.
   A troca de número precisa tirar isso antes (PR 7).
2. **Criar uma instância precisa da chave geral da Evolution**, que a trava 17 proíbe. Por isso a reserva é criada
   antes, pelo Jean, com o token próprio; a troca só a conecta.
3. **Com o número dela fora do ar, os avisos dela ao Jean pelo WhatsApp não saem** e o comando dele pelo WhatsApp não
   chega. O aviso da queda vai por e-mail e o comando de troca vem pelo Projeto.
4. **O código de pareamento pode não vir** na Evolution v2.3.8 (a decisão 243 do `rxsync-sistema` registrou isso no "Reconectar");
   o QR pelo painel da Evolution fica como plano B.
5. **Citar uma mensagem não funciona hoje:** o workflow 20 descarta o texto citado e guarda só se a mensagem foi
   encaminhada. A resposta do Jean "citando o aviso" precisa ler o id da mensagem citada (PR 5).
6. **Um número só em uma missão ativa** (`contatos_um_ativo`) e **a mesma pessoa no CRM pelo número** (trava 48): a
   mesma pessoa em duas marcas precisa de uma regra nova (Q-119), porque no WhatsApp ela vê uma conversa só.
7. **A faixa de workflows 90 a 99 não existe** e precisa entrar no `n8n/LEIA-ME.md` e no `conferir_n8n.mjs`.
8. **O aviso de retenção vai com o detalhe vazio** e os avisos "quer seguir com você" e "precisa do Jean" mandam abrir
   o Projeto; o WhatsApp recebe só o texto, sem o assunto. A reescrita do PR 5 segue a trava 76.
9. **Nas retomadas de 04/12 (missões 9 e 10),** as respostas que o Jean mandou pelo Projeto aparecem nos últimos
    comandos como `criar_missao`, na mesma hora das mensagens. Uma correção dele e uma correção dela saíram juntas sobre
    o mesmo assunto, e o assunto foi corrigido três vezes seguidas. A trava 77 resolve.

### 10.2 No RXSync

1. **O chat do site não tem IA nem CLI-000:** a caixa "RXSync" do Chatwoot (canal Website) não tem webhook; quem
   responde é uma pessoa, dentro do Chatwoot. A "CLI-000" não existe em nenhum SQL do repositório (a clínica interna
   é a `RX-TESTE-INTERNA`); foi criada à mão no banco. A saída dela segue os passos do Jean, com o ok dele (PR 16).
2. **Antes de apagar a CLI-000,** conferir se algum workflow manda mensagem às clínicas por ela (suporte, avisos). Se
   mandar, isso passa pelo tipo `mensagem.pedido` da API (Q-129).
3. **O que sai do site com o Chatwoot:** o trecho do chat no `assets/consentimento.js` (o arquivo fica, porque cuida
   dos cookies e do Google Analytics), o CSS do chat, o domínio do Chatwoot na CSP (`scripts/csp.mjs`), os testes de
   CSP que simulam o chat, o "Pergunte no chat" do FAQ, o `?suporte=1` e as 5 páginas que o abrem, a Política e o
   endereço nos Termos. **Fica:** a `teste.html`, que é o chat de teste da própria clínica (workflows 10 e 23), e a
   rotina de contatos antigos do workflow 03, que serve às clínicas.
4. **O pedido de demonstração** (`index.html`, workflow 41) promete "Nossa equipe chama você no WhatsApp" e não estava
   na lista: entra como `formulario.enviado`.
5. **A pessoa repetida é achada pelo e-mail, não pelo telefone;** outro e-mail cria outro CLI. O plano junta pelo
   telefone do lado da Maria e sugere o mesmo do lado do RXSync.
6. **A UTM não chega ao cadastro:** fica só na aba, para o Google Analytics; as colunas de origem da campanha saíram
   pela decisão 224 de lá. A decisão 11 do Jean pede a UTM de volta (coluna nova, PR 11).
7. **O cadastro "Lead sem aceite" nunca é apagado,** e a Política não diz prazo para ele (Q-122).
8. **A Anthropic não está na Política nem nos Termos do RXSync;** a OpenAI está.
9. **Os avisos internos do RXSync não levam dado pessoal** (as decisões 61 e 134 de lá). Mandar o telefone à Maria é um
   compartilhamento novo, que a Política v28 descreve.

### 10.3 Na AVX

1. **O `verificar_site.mjs` barra a palavra "WhatsApp" em qualquer lugar do HTML,** comentários incluídos, e todo
   número de telefone. A caixa de consentimento "fale comigo pelo WhatsApp" e a Política que diz isso são barradas
   (Q-123).
2. **O formulário manda o e-mail antes de gravar:** se o e-mail falhar, o contato não é guardado. A decisão 1 pede o
   contrário (grava primeiro); a Política de hoje descreve a ordem atual e muda junto (PR 13 e PR 14).
3. **O telefone é opcional** e a venda diz que a AVX responde pelo e-mail (a decisão 161 do `avxautomacao-sistema`). Sem telefone e sem caixa, a
   Maria só avisa o Jean.
4. **A AVX não tem Evolution nem número de venda** e não vai ter: as mensagens saem do número da Maria.
5. **A AVX já tem banco** (`avx.clientes` e `avx.contatos`), sem coluna de origem nem fila (o `sql/003` acrescenta).
6. **A DEC-226 daqui** (o parágrafo da prospecção na Política da AVX) ainda não entrou; vai no PR 14.
7. **"Scambal" não aparece** em nenhum repositório, branch ou commit (Q-125).

### 10.4 No tom (decisão 13)

A DEC-127 diz "Português certo, sem erro de digitação de propósito" e a DEC-143 põe no código a minúscula em 1 de cada
3 mensagens curtas, o fim sem ponto e o "tá", "tô", "pra". A decisão 13 pede às vezes um acento faltando e mais
variação. O PR 8 marca a DEC-127 como substituída em parte, muda os manuais `prospeccao`, `orcamento` e `secretaria`,
o nó "Acabar o tom" nos 5 lugares (o teste `testes/n8n/tom.mjs` confere que são iguais) e acrescenta o "né", que o
manual tem e o código não põe. O registro formal (DEC-156) continua sem nada disso.

Exemplos do que as conversas de 03 e 04/12 mostraram, reescritos com pessoas inventadas:

| O que saiu | Como fica |
| --- | --- |
| O primeiro nome da pessoa no começo de quase toda mensagem | o nome uma vez, na primeira resposta |
| A mesma abertura, palavra por palavra, para duas pessoas diferentes | a abertura varia; o roteiro dá a ideia, não a frase |
| A pessoa conta o medo e a resposta já explica o produto | primeiro reage ("entendi, é a sua primeira vez com isso né"), depois responde |
| O convite para a reunião logo na segunda mensagem | a reunião só quando a pessoa mostrar interesse |
| A oferta da implantação a quem disse que o consultório é simples | o que a pessoa disse muda o que se oferece |
| "A equipe do RXSync configura tudo" | "a gente configura tudo" |
| Três correções seguidas do mesmo preço | uma correção, curta, uma vez |

**Como o mercado faz.** As mesmas regras de forma aparecem nos guias de atendimento por WhatsApp no Brasil:
mensagem curta, uma ideia por vez, sem texto de folheto (Agendor).

## 11. Os riscos

| Risco | O que pode acontecer | O que o plano faz |
| --- | --- | --- |
| Um número para tudo | um bloqueio derruba o atendimento de todas as marcas, e a prospecção a frio é o que mais bloqueia | instância e chip reserva; troca em minutos; o freio por dano (trava 61) continua; Q-118 |
| A mesma pessoa em duas marcas | ela vê uma conversa só no WhatsApp e mistura os assuntos | dois contatos no banco; a Maria diz de qual marca está falando; Q-119 |
| Envenenamento da base | um contato convence a Maria a guardar algo como oficial | oficial só por Merge (trava 74); o texto do contato nunca vira resposta |
| A API exposta | alguém manda eventos falsos | chave por negócio; só servidor; limite por chave; a marca da chave |
| Promessa no documento | a Política diz algo que o sistema não faz | o texto da seção 7 entra no mesmo PR que liga a parte |
| Preço errado | a IA escreve um valor | preço só por marcador; a conferência de saída (trava 80) |
| CFM | uma frase absoluta sobre a agenda | as palavras proibidas na CI; o texto do Jean (Q-124) |
| A fila do negócio cresce | a Maria fora por muito tempo | 7 dias e o e-mail ao Jean; o site continua gravando |
| O Jean recebe avisos demais | o WhatsApp dele vira ruído | só os avisos úteis; o resto vai ao resumo do dia |
| A troca de número falha | o código de pareamento não vem | o QR pelo painel da Evolution |

## 12. Questões abertas para o Jean

As mesmas de [`docs/questoes-abertas.md`](../questoes-abertas.md), cada uma com uma sugestão.

- **Q-117 — A AVX também ganha o chat da Maria no site?** A favor: quem visita fora do horário recebe resposta na hora,
  e o formulário vira conversa. Contra: o público de alto padrão gosta menos de robô (NHH), a AVX vende consultoria e
  a marca não usa WhatsApp no site. **Sugestão:** não agora; o formulário com a caixa avisa a Maria e ela chama; rever
  em 3 meses pelo número de formulários fora do horário.
- **Q-118 — A prospecção a frio sai do mesmo número do atendimento?** **Sugestão:** sim, como decidido, mas com o freio
  por dano (trava 61) parando a prospecção antes de chegar perto do limite, e o atendimento continuando.
- **Q-119 — A mesma pessoa em duas marcas.** **Sugestão:** a conversa fica com a marca que falou por último; se as duas
  estiverem abertas, ela pergunta de qual assunto a pessoa está falando.
- **Q-120 — Quem dá o Merge na resposta oficial?** **Sugestão:** o orquestrador, como em todo PR, com a CI verde; o
  Jean não precisa fazer nada além de responder no WhatsApp.
- **Q-121 — A retomada precisa da caixa marcada?** **Sugestão:** sim; sem a caixa, só o aviso ao Jean.
- **Q-122 — Por quanto tempo guardar o cadastro parado no RXSync?** Hoje nunca é apagado. **Sugestão:** 12 meses
  depois do último contato; na Maria, os 6 meses de sempre.
- **Q-123 — A AVX pode escrever a palavra WhatsApp no texto da caixa e na Política?** **Sugestão:** sim, só nesses dois
  lugares, e nunca link nem número.
- **Q-124 — O texto sobre a agenda duplicada.** **Sugestão:** "com a agenda conectada, a assistente só oferece horário
  livre, e a recepção acompanha e continua marcando", sem "nunca" nem "garante".
- **Q-125 — O que é o "Scambal"?** Não aparece em nenhum repositório. **Sugestão:** se for o Chatwoot, ele já está no
  plano; se for outro serviço, entra no PR que tirar o chat.
- **Q-126 — O acento faltando: onde e quanto.** **Sugestão:** só em "nao", "voce", "ta" e "ja", em até 1 de cada 5
  mensagens, nunca no registro formal nem perto de nome, preço, link, data ou hora.
- **Q-127 — A hora dos resumos e os resumos de hoje.** **Sugestão:** o do dia às 17h50 em dia útil, o da semana na
  sexta às 17h40; os resumos por missão (31) param quando o resumo do dia ligar.
- **Q-128 — O e-mail do cadastro novo leva o nome?** **Sugestão:** não; só o código, o passo e o plano, e o nome vem
  pelo WhatsApp da Maria.
- **Q-129 — O suporte das clínicas que já pagam passa pela Maria?** **Sugestão:** sim, só dúvidas de uso e sem dado de
  paciente; o que for de conta, cobrança ou paciente vai ao Jean.
- **Q-130 — A missão 6, quando você retomar.** **Sugestão:** recomeçar com uma abertura nova numa mensagem só, e não
  responder ao "Posso ajudar?" do dia 04.

## Fontes

Consultadas em 04/12/2026. Fato é o que a fonte mede ou descreve; opinião é a recomendação dela.

- Intercom, "Manage multiple brands" e "escalation guidance and rules" e "Human in the Loop" (fato: como a Fin faz):
  https://www.intercom.com/help/en/articles/9744851-manage-multiple-brands-in-intercom e
  https://www.intercom.com/help/en/articles/12396892-manage-fin-ai-agent-s-escalation-guidance-and-rules
- Intercom, sugestões da IA para a base: https://www.intercom.com/help/en/articles/11394959-use-ai-powered-suggestions-to-improve-fin
- HubSpot, base de conhecimento com IA: https://www.hubspot.com/products/service/ai-knowledge-base-agent
- eesel, atendimento multimarca (opinião): https://www.eesel.ai/blog/multi-brand-customer-support
- Anthropic, Contextual Retrieval: https://www.anthropic.com/news/contextual-retrieval
- Anthropic, testes com perguntas e respostas certas: https://docs.anthropic.com/en/docs/test-and-evaluate/develop-tests
- Guru, verificação com dono e data: https://help.getguru.com/docs/verifying-and-unverifying-cards
- Hookdeck, duplicados e reenvio nos avisos do Stripe: https://hookdeck.com/webhooks/stripe/guide-duplicates-ordering-retries-timeouts
- Meta, consentimento no WhatsApp: https://developers.facebook.com/documentation/business-messaging/whatsapp/getting-opt-in
- 360dialog, nome de exibição no WhatsApp oficial: https://docs.360dialog.com/docs/waba-management/display-name-guidelines
- OWASP, ASI06 Memory & Context Poisoning: https://genai.owasp.org/agentic-applications-2026/asi06-memory-context-poisoning/
- Workato, tempo de resposta a leads (fato): https://workato.com/the-connector/lead-response-time-study
- Mundo do Marketing, conversão de leads no Brasil: https://mundodomarketing.com.br/conversao-de-leads-volta-a-crescer-no-brasil-apos-tres-anos-de-queda
- Navattic, demonstração interativa: https://navattic.com/report/state-of-the-interactive-product-demo-2026
- Klaviyo, sequências de abandono: https://www.klaviyo.com/marketing-resources/abandoned-cart-benchmarks
- Agendor, WhatsApp no Brasil: https://www.agendor.com.br/blog/whatsapp-brasil/
- NHH, robôs e clientes de alto padrão (fato: o estudo): https://nhh.no/en/nhh-bulletin/article-archive/2025/december/chatbots-make-even-vips-feel-like-just-another-customer/
- SocialHub, risco das bibliotecas não oficiais (opinião de fornecedor): https://www.socialhub.pro/blog/baileys-wwebjs-venom-bibliotecas-whatsapp-nao-oficial-risco/
- Search Engine Journal, o fim do FAQ em destaque: https://www.searchenginejournal.com/google-drops-faq-rich-results-from-search/574429/
- CFM, publicidade médica: https://portal.cfm.org.br/noticias/cfm-atualiza-resolucao-da-publicidade-medica
- ANPD, Guia de Agentes de Tratamento, 2ª versão: https://www.gov.br/anpd/pt-br/documentos-e-publicacoes/Segunda_Versao_do_Guia_de_Agentes_de_Tratamento_retificada.pdf/@@display-file/file
