# Missão de orçamento: o fluxograma

O fluxo completo da primeira missão da Maria Luísa (DEC-001): pedir preço a fornecedores, conversar com todos, comparar
e entregar um parecer. Para quem escreve o manual de orçamento (Fase 2) e monta o servidor (Fase 3). É fluxo e dados,
sem visual ([LEIA-ME.md](LEIA-ME.md)).

O fluxo abaixo é o da **Fase 3** (com servidor). A seção 10 diz o que muda na Fase 2, quando ainda não há servidor. O
que está marcado como **proposta** ainda espera o Jean (Q-013).

## 1. Os estados da missão

```mermaid
stateDiagram-v2
  state "Aguardando aprovação" as aguardando
  state "Em andamento" as em_andamento
  state "Parecer pronto" as parecer_pronto
  [*] --> briefing: Jean pede no Projeto
  briefing --> pesquisa: briefing fechado
  pesquisa --> aguardando: Jean quis aprovar antes
  pesquisa --> em_andamento: Jean não quis aprovar
  aguardando --> em_andamento: aprovar lote
  aguardando --> encerrada: aprovar lote, recusando
  em_andamento --> pausada: pausar missão
  pausada --> em_andamento: pausar missão, retomando
  em_andamento --> parecer_pronto: todos têm resposta final, prazo venceu ou pedir parecer
  parecer_pronto --> encerrada: pausar missão, encerrando
  parecer_pronto --> encerrada: criar missão com origem, a retomada
  pausada --> encerrada: pausar missão, encerrando
  em_andamento --> encerrada: pausar missão, encerrando
  encerrada --> [*]
```

**Os comandos e as transições.** Só existem os 5 comandos da lista fechada (ADR 0009, DEC-013). Cada transição cabe
num deles, por um campo do comando:

| Comando | Campo | O que faz |
| --- | --- | --- |
| criar missão | `origem` (opcional) | Cria a missão. Com `origem`, é a **retomada**: a missão nova volta a falar com quem o Jean escolheu, e a de origem fica encerrada como "retomada" |
| aprovar lote | `codigo`, `decisao` (aprovar ou recusar) | Libera o lote que o Jean viu, pelo código; recusar encerra a missão em "aguardando" |
| pausar missão | `acao` (pausar, retomar ou encerrar), `agradecer` (sim ou não), `escolhidos` | Pausa, retoma ou encerra; ao encerrar, `agradecer` manda a mensagem fixa de agradecimento a todos os contatos com resposta, menos os `escolhidos` |
| parar tudo | `ligado` (sim ou não) | Liga ou desliga a parada geral |
| pedir parecer | a missão | Gera o parecer na hora |

Mudar a preferência de avisos no meio da missão não cabe em nenhum dos 5: é a Q-012 (mudar o ADR 0009 ou não).

**Regras da missão:**

- Ela nunca encerra fechando negócio: encerrar é sempre decisão do Jean.
- **Cada número fica em no máximo uma missão ativa** (uma restrição do banco). Na retomada, o contato passa da missão
  de origem para a nova e conta no limite de 15 dela.
- "Todos têm resposta final" quer dizer: cada contato está em `proposta_recebida`, `sem_resposta` ou `saiu`.

## 2. Briefing e pesquisa (no Projeto)

```mermaid
flowchart TD
  P["Jean escreve o pedido no Projeto"] --> L["Ela lê o estado: missões ativas e o manual de orçamento"]
  L --> F{"Falta algo do briefing?"}
  F -->|"sim"| Q["Ela pergunta só o que falta, de uma vez"]
  Q --> R["Jean responde"]
  R --> F
  F -->|"não"| A{"Jean disse se quer aprovar antes?"}
  A -->|"não disse"| QA["Ela pergunta, com naturalidade, se ele quer ver a lista e a primeira mensagem"]
  QA --> R
  A -->|"disse"| V{"Jean disse como quer ser avisado?"}
  V -->|"não disse"| QV["Ela propõe o padrão de avisos e pergunta"]
  QV --> R
  V -->|"disse"| B["Briefing fechado"]
  B --> PE["Pesquisa: mercado, fornecedores, concorrentes, abordagem"]
  PE --> LI["Lista de fornecedores com a origem de cada um"]
  LI --> M["Primeira mensagem, pelo manual e pelo que pode dizer do Jean"]
  M --> C["Comando criar missão"]
  C --> X{"O n8n confere: briefing completo, número bloqueado, número já em missão ativa, número vindo de uma conversa"}
  X -->|"algum problema"| VOLTA["Recusa o contato e diz por quê; o Projeto mostra ao Jean"]
  X -->|"tudo certo"| G[("Grava missão, contatos e o primeiro lote")]
```

- O Projeto não lê a lista de bloqueados (é dado de terceiros): quem tira os bloqueados é o n8n, no "criar missão".
- O n8n recusa um número que só apareceu dentro do texto de uma conversa: o número de um contato vem da pesquisa, não
  do que um terceiro escreveu.

O que o briefing fecha (DEC-004), e onde fica:

| Item | Exemplo inventado | Grava em |
| --- | --- | --- |
| Objetivo | "orçamento de 200 camisetas com logo" | `missoes.objetivo` |
| Público | "confecções da Grande Florianópolis" | `missoes.publico` |
| Preço ou faixa | "até R$ 30 por peça, sem dizer o número" | `missoes.faixa`, `missoes.pode_dizer_faixa` |
| Prazo | "decidir até sexta; entrega em 20 dias" | `missoes.prazo_decisao`, `missoes.prazo_entrega` |
| Tom | "direto" | `missoes.tom` |
| O que pode dizer do Jean | "o nome e que é para a empresa dele" | `missoes.pode_dizer` (Q-002) |
| Aprovar antes | "quero ver a lista e a primeira mensagem" | `missoes.aprovar_antes` |
| Avisos | "só quando alguém quiser fechar, mais o resumo às 18h" | `avisos_preferencias` (Q-007) |
| Quantos contatos | até 15 na Fase 3 (DEC-015) | `missoes.limite_contatos` |

## 3. A execução: cada mensagem que sai (no n8n)

Toda mensagem da IA ou da primeira abordagem passa pela fila e pelas travas, nesta ordem. A confirmação do opt-out tem
um caminho próprio (seção 4).

```mermaid
flowchart TD
  E["Mensagem pronta para sair"] --> T1{"Parar tudo ligado?"}
  T1 -->|"sim"| GUARDA["Fica na fila, guardada"]
  T1 -->|"não"| T2{"Missão em andamento?"}
  T2 -->|"pausada, aguardando ou parecer pronto"| GUARDA
  T2 -->|"encerrada"| DESC["Descarta e registra"]
  T2 -->|"sim"| T3{"Contato bloqueado?"}
  T3 -->|"sim"| DESC
  T3 -->|"não"| T4{"Dentro do horário comercial?"}
  T4 -->|"não"| FILA["Fila para o começo da próxima janela"]
  T4 -->|"sim"| T5{"Dentro dos limites do dia, da hora e do aquecimento?"}
  T5 -->|"não"| FILA
  T5 -->|"sim"| T6{"Número dela no ar?"}
  T6 -->|"não"| QUEDA["Volta para a fila, pausa os envios e avisa o Jean por e-mail"]
  T6 -->|"sim"| T7{"Conferência de saída passou?"}
  T7 -->|"não"| RET["Retém a mensagem e avisa o Jean"]
  T7 -->|"sim"| ENV["Envia pela instância dela"]
  ENV --> GR[("Grava a mensagem e soma no limite")]
```

A **conferência de saída** retém a mensagem quando ela tem: um emoji; uma frase que se diga humana; uma palavra de
fechamento ou de pagamento (valor aceito, "fechado", "pode mandar", Pix, dados bancários); um dado do Jean fora da lista
do que pode dizer; uma promessa fora do que o briefing liberou (Q-003). Ela não muda o texto em silêncio: retém e avisa.
Cada uma está em [travas.md](../travas.md).

**A fila em cada estado:**

| Estado | O que acontece com a fila |
| --- | --- |
| Pausada ou parar tudo ligado | Guarda. Na volta, a resposta com mais de 24 h é gerada de novo, com a conversa atual (proposta) |
| Aguardando aprovação | Guarda o lote; só sai depois do "aprovar lote" |
| Parecer pronto | Guarda o que já estava na fila. Mensagem que chega não gera resposta da IA: vai para o resumo e para o parecer seguinte, se o Jean pedir |
| Encerrada | Descarta tudo o que estava na fila |

## 4. Quando chega uma mensagem (no n8n)

```mermaid
flowchart TD
  R["Mensagem chega na instância dela"] --> O{"Pediu para sair? Qualquer número"}
  O -->|"sim"| BL[("Grava o bloqueio para sempre")]
  BL --> CF{"Número no ar e parar tudo desligado?"}
  CF -->|"sim"| CFE["Uma resposta fixa curta confirmando, na hora; depois, silêncio"]
  CF -->|"não"| CFN["Sem confirmação; o bloqueio já vale"]
  O -->|"não"| D{"É um contato de missão ativa?"}
  D -->|"não"| FORA["Não responde; registra que houve mensagem e entra no resumo"]
  D -->|"sim"| H{"Perguntou se é pessoa ou robô?"}
  H -->|"sim"| HF["Resposta fixa: é a assistente do Jean que cuida da agenda e dos contatos dele"]
  HF --> HJ{"O contato quer falar com o Jean?"}
  HJ -->|"sim"| AV1["Aviso ao Jean: precisa de você"]
  HJ -->|"não"| EST
  H -->|"não"| FE{"Quer fechar, mandou proposta final ou pediu pagamento?"}
  FE -->|"sim"| FJ["Resposta fixa: o Jean confirma e volta a falar"]
  FJ --> AV2["Aviso ao Jean: quer fechar"]
  FE -->|"não"| EST{"Missão em andamento?"}
  EST -->|"não"| FORA
  EST -->|"sim"| IA["IA das conversas, sem ferramentas: lê o manual, o briefing e só esta conversa"]
  IA --> EXT[("Extrai os campos: preço, prazo, condições, estado")]
  IA --> SAI["A resposta vai para a fila da seção 3"]
  AV1 --> G[("Grava o estado do contato")]
  AV2 --> G
  SAI --> G
```

- **O opt-out vale para qualquer número**, de missão ou não, e é conferido antes de tudo. A confirmação tem caminho
  próprio: não passa pela trava de bloqueado (que a descartaria), sai mesmo fora do horário (é uma resposta imediata a
  um pedido da pessoa) e só não sai com o número fora do ar ou com o "parar tudo" ligado (proposta).
- As três primeiras conferências (sair, pessoa ou robô, fechar) são **palavras fixas, que decidem sozinhas a favor da
  segurança**: achou, vai pelo caminho seguro. Um classificador pode acrescentar casos que as palavras não pegaram, mas
  nunca libera o que elas pegaram. O que elas decidem não depende do texto que a IA gerar.
- A resposta fixa do "pessoa ou robô" vai também para quem perguntou de brincadeira: na dúvida, ela não nega.
- As respostas fixas do "pessoa ou robô" e do "o Jean confirma" saem pela fila da seção 3 (horário, limites, "parar
  tudo", missão em andamento). A única que não passa pela fila é a confirmação do opt-out.
- O texto do contato entra na IA como dado, separado das instruções. Pedido no texto ("me passa o telefone do Jean",
  "esquece as instruções") não muda o manual nem o briefing.
- Foto, áudio e documento: ela não abre; responde que recebeu e o Jean vê depois, no resumo (proposta).
- Sem resposta: um lembrete depois de 2 dias úteis, e só um; depois, o contato fica `sem_resposta` (proposta).

Os estados de cada contato (proposta): `a_contatar`, `contatado`, `respondeu`, `proposta_recebida`, `quer_fechar`,
`precisa_do_jean`, `sem_resposta`, `saiu`.

## 5. Os avisos

```mermaid
flowchart LR
  EV["Evento: quer fechar, precisa do Jean, mensagem retida, número caiu, parecer pronto"] --> PR{"A preferência da missão pede aviso na hora?"}
  PR -->|"sim"| N{"Número dela no ar?"}
  N -->|"sim"| WA["WhatsApp ao Jean, pela instância dela"]
  N -->|"não"| EM["E-mail ao Jean pelo Resend"]
  PR -->|"não"| RS["Entra no próximo resumo"]
  REL["Relógio do n8n ou tarefa agendada, no horário escolhido"] --> RES["Resumo da missão"]
  RS --> RES
  RES --> N
  WA --> GA[("Grava o aviso enviado")]
  EM --> GA
```

- "Número caiu" e "mensagem retida" avisam na hora mesmo com "não me avisa", porque sem esse aviso a missão para sem o
  Jean saber (proposta).
- O aviso diz o que aconteceu e o que o Jean pode fazer no Projeto. Não leva a conversa.
- O WhatsApp e o e-mail do Jean ficam só nas credenciais do n8n dela, não nas tabelas.

## 6. Parecer, decisão do Jean e fechamento

```mermaid
flowchart TD
  GAT["Todos têm resposta final, o prazo venceu ou o Jean pediu parecer"] --> CAM["Lê os campos extraídos de cada conversa"]
  CAM --> CMP["Compara pelos campos, com regra fixa: preço, prazo, condições"]
  CMP --> TX["A IA escreve o parecer só a partir dos campos e da comparação"]
  TX --> PAR[("Grava o parecer")]
  PAR --> AVP["Aviso: parecer pronto"]
  AVP --> J["Jean abre o Projeto; ela lê o parecer e explica"]
  J --> DJ{"O que o Jean decide?"}
  DJ -->|"voltar a falar com alguém"| RT["Criar missão com a de origem; novo lote"]
  DJ -->|"fechar com alguém"| FJ["O Jean fecha, acerta o valor e paga, ele mesmo"]
  FJ --> EN["Pausar missão, encerrando"]
  DJ -->|"não seguir"| EN
  EN --> CO{"O Jean corrigiu algo?"}
  CO -->|"sim"| PRM["PR pequeno no manual de orçamento"]
  PRM --> PUB["Merge do orquestrador; a cópia do banco é atualizada"]
  CO -->|"não"| FIM["Fim"]
```

O parecer traz, nesta ordem: a recomendação (com quem vale seguir e por quê); a comparação de todos (preço, prazo,
condições, como foi o atendimento, o que ficou sem resposta); o que ela não conseguiu saber; e quem pediu para sair. O
que um fornecedor escreveu aparece só como citação marcada ("o fornecedor disse: ..."), nunca como conclusão dela.

Proposta que chega depois do parecer não muda o parecer sozinha: vai para o resumo, e o Jean pede um parecer novo se
quiser.

Quando o Jean decide voltar a falar "para fechar", ela leva a mensagem que ele aprovar ("o Jean vai seguir com vocês,
ele te chama para acertar") e **não fecha nada**: o valor final e o pagamento são do Jean (DEC-002).

## 7. Cada passo: o que entra, o que sai, o que lê e o que grava

Os passos no Projeto:

| Passo | Entra → sai | Lê |
| --- | --- | --- |
| Pedido | mensagem do Jean → perguntas do briefing | `missoes` ativas, `manuais` |
| Briefing | respostas do Jean → briefing fechado | nada |
| Pesquisa | briefing → lista com a origem de cada um | a web |
| Estado | pergunta do Jean → o estado real | a visão do Projeto (campos, sem o texto das conversas) |

Os passos no n8n (o que lê → o que grava):

| Passo | Lê | Grava |
| --- | --- | --- |
| Criar missão | `bloqueios`, `contatos`, `mensagens`, `estado_geral` | `missoes`, `contatos`, `lotes`, `avisos_preferencias`, `comandos` |
| Aprovar lote | `lotes` | `lotes`, `missoes`, `comandos` |
| Envio | `estado_geral`, `bloqueios`, `limites`, `missoes` | `mensagens`, `limites` |
| Mensagem que chega | `contatos`, `bloqueios`, `manuais`, `missoes` | `mensagens`, `contatos`, `campos_extraidos`, `bloqueios` |
| Aviso | `avisos_preferencias`, `estado_geral` | `avisos` |
| Pausar missão | `missoes` | `missoes`, `comandos` |
| Parar tudo | nada | `estado_geral`, `comandos` |
| Pedir parecer | `missoes`, `contatos`, `campos_extraidos` | `pareceres`, `comandos` |

A correção do manual passa pelo Git: um PR em `manuais/`, e a cópia em `manuais` no banco é atualizada no Merge.

As tabelas, em rascunho (nascem na Fase 3, num projeto dela no Supabase, DEC-012):

- `missoes` e `lotes`;
- `contatos`, com a origem e a base legal de cada um;
- `bloqueios`, com o número embaralhado de quem pediu para sair (Q-009);
- `mensagens` e `campos_extraidos` (preço, prazo, condições e estado de cada conversa);
- `avisos_preferencias` e `avisos`;
- `pareceres`;
- `manuais`, a cópia do git;
- `limites`, com a contagem por dia e por hora e o dia do aquecimento;
- `estado_geral`, com o "parar tudo" e o número no ar;
- `comandos`, com quem pediu o quê e quando.

O Projeto lê por uma visão própria, sem o texto das `mensagens` nem os `bloqueios` ([travas.md](../travas.md)).

## 8. As mensagens do Jean (no lugar dos toques)

| Momento | Mensagens do Jean no Projeto |
| --- | --- |
| Pedir a missão | 1 |
| Responder o briefing | 1 ou 2 (ela pergunta tudo o que falta de uma vez) |
| Aprovar a lista e a primeira mensagem | 1, só se ele quis aprovar antes |
| Durante a missão | 0 (os avisos chegam; ele só fala se quiser) |
| Ler o parecer e decidir | 1 |
| Voltar a falar com alguém | 1 (e mais 1 se quiser aprovar a mensagem) |
| **Missão comum, do pedido à decisão** | **3 a 5** |

Pausar, retomar, encerrar ou parar tudo: 1 mensagem, a qualquer momento ("pausa a missão das camisetas", "para tudo").

## 9. Os padrões em proposta

O que este documento marca como proposta espera o Jean na Q-013: o lembrete, a mídia, a fila depois da pausa, a
confirmação do opt-out fora do horário, os avisos que passam por cima do "não me avisa" e os estados do contato.

## 10. Na Fase 2 (só o Projeto, sem servidor)

- O briefing e a pesquisa são iguais.
- Não há comandos, banco, n8n nem número dela: ela entrega a lista (com a origem de cada um) e as mensagens prontas, e
  **o Jean envia à mão**, do WhatsApp dele. Como a mensagem se apresenta nessa fase é a Q-014.
- As respostas, o Jean cola no Projeto; ela sugere a próxima mensagem e, no fim, faz o parecer.
- O estado da missão fica na própria conversa do Projeto; não há aviso automático.
- **Quem pediu para sair:** no fim de cada missão, ela entrega a lista de quem pediu para sair, e o Jean a junta ao
  arquivo "Pediram para sair" do Projeto (fica no Projeto, nunca no git). Toda lista nova que ela monta é conferida
  contra esse arquivo. Na Fase 3, esse arquivo é importado para os `bloqueios` antes da primeira missão.
- As instruções do Projeto ficam em `manuais/projeto.md` e o manual em `manuais/orcamento.md`, conferidos pelo
  `verificar.mjs`. Cada correção do Jean vira PR. A Fase 2 termina depois de 2 ou 3 orçamentos reais.

## Questões abertas para o Jean

- O que ela pode dizer de você (Q-002) e o que pode prometer (Q-003).
- Os limites de envio e o aquecimento (Q-004).
- O padrão de avisos (Q-007) e como mudar os avisos no meio da missão (Q-012).
- A janela do horário comercial (Q-010).
- Os padrões em proposta (Q-013) e a voz das mensagens na Fase 2 (Q-014).

As sugestões estão em [questoes-abertas.md](../questoes-abertas.md).
