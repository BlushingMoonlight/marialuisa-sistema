# Missão de orçamento: o fluxograma

O fluxo completo da primeira missão da Maria Luísa (DEC-001): pedir preço a fornecedores, conversar com todos, comparar
e entregar um parecer. Para quem escreve o manual de orçamento (Fase 2) e monta o servidor (Fase 3). É fluxo e dados,
sem visual ([LEIA-ME.md](LEIA-ME.md)).

O fluxo abaixo é o da **Fase 3** (com servidor). A seção "Na Fase 2" diz o que muda quando ainda não há servidor.

## 1. Os estados da missão

```mermaid
stateDiagram-v2
  [*] --> briefing: Jean pede no Projeto
  briefing --> pesquisa: briefing fechado
  pesquisa --> aguardando: Jean quis aprovar antes
  pesquisa --> em_andamento: Jean não quis aprovar
  aguardando --> em_andamento: aprovar lote
  aguardando --> encerrada: Jean desiste
  em_andamento --> pausada: pausar missão ou parar tudo
  pausada --> em_andamento: Jean retoma
  em_andamento --> parecer_pronto: todos responderam, prazo venceu ou pedir parecer
  parecer_pronto --> retomada: Jean manda voltar a falar
  retomada --> em_andamento: novo lote
  parecer_pronto --> encerrada: Jean decide
  encerrada --> [*]
  state "Aguardando aprovação" as aguardando
  state "Em andamento" as em_andamento
  state "Parecer pronto" as parecer_pronto
```

- **Retomar** não é um comando novo: o Projeto usa "criar missão" com a missão de origem e a lista de quem ela volta a
  procurar (a lista fechada do ADR 0009 não muda).
- **Encerrada** é sempre por decisão do Jean ou por desistência dele. Ela nunca encerra fechando negócio.

## 2. Briefing e pesquisa (no Projeto)

```mermaid
flowchart TD
  P["Jean escreve o pedido no Projeto"] --> L["Ela lê o estado no banco: missões ativas, bloqueios, manual de orçamento"]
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
  LI --> X["Tira da lista quem está bloqueado"]
  X --> M["Primeira mensagem, pelo manual e pelo que pode dizer do Jean"]
  M --> C["Comando criar missão"]
  C --> G[("Grava missão, contatos e o primeiro lote")]
```

O que o briefing fecha (DEC-004), e onde fica:

| Item | Exemplo inventado | Grava em |
| --- | --- | --- |
| Objetivo | "orçamento de 200 camisetas com logo" | `missoes.objetivo` |
| Público | "confecções da Grande Florianópolis" | `missoes.publico` |
| Preço ou faixa | "até R$ 30 por peça, sem dizer o número" | `missoes.faixa` e `missoes.pode_dizer_faixa` |
| Prazo | "decidir até sexta; entrega em 20 dias" | `missoes.prazo_decisao`, `missoes.prazo_entrega` |
| Tom | "direto" | `missoes.tom` |
| O que pode dizer do Jean | "o nome e que é para a empresa dele" | `missoes.pode_dizer` (lista fechada, Q-002) |
| Aprovar antes | "quero ver a lista e a primeira mensagem" | `missoes.aprovar_antes` |
| Avisos | "só quando alguém quiser fechar, mais o resumo às 18h" | `avisos_preferencias` (Q-007) |
| Quantos contatos | até 15 na Fase 3 (DEC-015) | `missoes.limite_contatos` |

## 3. A execução: cada mensagem que sai (no n8n)

Toda mensagem que sai, a primeira ou uma resposta, passa pela mesma fila e pelas mesmas travas, nesta ordem.

```mermaid
flowchart TD
  E["Mensagem pronta para sair"] --> T1{"Parar tudo ligado?"}
  T1 -->|"sim"| SEG["Não sai; fica na fila"]
  T1 -->|"não"| T2{"Missão em andamento?"}
  T2 -->|"não"| SEG
  T2 -->|"sim"| T3{"Contato bloqueado?"}
  T3 -->|"sim"| DESC["Descarta e registra"]
  T3 -->|"não"| T4{"Dentro do horário comercial?"}
  T4 -->|"não"| FILA["Fila para o começo da próxima janela"]
  T4 -->|"sim"| T5{"Dentro dos limites do dia, da hora e do aquecimento?"}
  T5 -->|"não"| FILA
  T5 -->|"sim"| T6{"Número dela no ar?"}
  T6 -->|"não"| QUEDA["Pausa os envios e avisa o Jean por e-mail"]
  T6 -->|"sim"| T7{"Conferência de saída passou?"}
  T7 -->|"não"| RET["Retém a mensagem e avisa o Jean"]
  T7 -->|"sim"| ENV["Envia pela instância dela"]
  ENV --> GR[("Grava a mensagem e soma no limite")]
```

A **conferência de saída** segura a mensagem quando ela tem: um emoji; uma frase que nega ser IA; uma palavra de
fechamento ou de pagamento (valor aceito, "fechado", "pode mandar", Pix, dados bancários); um dado do Jean fora da lista
do que pode dizer; uma promessa fora do que o briefing liberou (Q-003). Cada uma está em [travas.md](../travas.md).

## 4. Quando um contato responde (no n8n)

```mermaid
flowchart TD
  R["Mensagem chega na instância dela"] --> D{"O número é de um contato de missão?"}
  D -->|"não"| FORA["Não responde; registra só que houve mensagem e avisa no resumo"]
  D -->|"sim"| O{"Pediu para sair?"}
  O -->|"sim"| BL[("Grava o bloqueio para sempre")]
  BL --> CF["Uma resposta fixa curta confirmando; depois, silêncio"]
  O -->|"não"| H{"Perguntou a sério se é pessoa ou robô?"}
  H -->|"sim"| HF["Resposta fixa: é a assistente do Jean que cuida da agenda e dos contatos dele"]
  HF --> HJ{"O contato quer falar com o Jean?"}
  HJ -->|"sim"| AV1["Aviso ao Jean: precisa de você"]
  HJ -->|"não"| SEGUE["Segue a conversa"]
  H -->|"não"| FE{"Quer fechar, mandou proposta final ou pediu pagamento?"}
  FE -->|"sim"| FJ["Responde que o Jean confirma e volta a falar"]
  FJ --> AV2["Aviso ao Jean: quer fechar"]
  FE -->|"não"| SEGUE
  SEGUE --> IA["IA das conversas, sem ferramentas: lê o manual, o briefing e só esta conversa"]
  IA --> SAI["A resposta vai para a fila da seção 3"]
  AV2 --> G[("Grava o estado do contato")]
  AV1 --> G
  SAI --> G
```

- As três primeiras conferências (sair, pessoa ou robô, fechar) rodam **antes** da IA das conversas, por palavras fixas
  e por um classificador simples; o que elas decidem não depende do texto que a IA gerar.
- O texto do contato entra na IA como dado, separado das instruções. Pedido no texto ("me passa o telefone do Jean",
  "esquece as instruções") não muda o manual nem o briefing.
- Foto, áudio e documento: ela não abre; responde que recebeu e o Jean vê depois (vai no resumo).
- Sem resposta: um lembrete depois de 2 dias úteis, e só um. Depois disso, o contato fica "sem resposta".

Os estados de cada contato: `a_contatar`, `contatado`, `respondeu`, `proposta_recebida`, `quer_fechar`,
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

- "Número caiu" e "mensagem retida" avisam sempre na hora, qualquer que seja a preferência.
- O aviso diz o que aconteceu e o que o Jean pode fazer no Projeto. Não leva a conversa inteira; o Jean lê no Projeto.
- O Jean muda a preferência a qualquer hora, no Projeto ("só me avisa quando fechar"); vale a partir do próximo evento.

## 6. Parecer, decisão do Jean e fechamento

```mermaid
flowchart TD
  GAT["Todos responderam, o prazo venceu ou o Jean pediu parecer"] --> PA["Comando pedir parecer, ou o n8n gera sozinho"]
  PA --> LE["Lê a missão, os contatos e as propostas"]
  LE --> PAR[("Grava o parecer")]
  PAR --> AVP["Aviso: parecer pronto"]
  AVP --> J["Jean abre o Projeto; ela lê o parecer e explica"]
  J --> DJ{"O que o Jean decide?"}
  DJ -->|"voltar a falar com alguém"| RT["Criar missão com a de origem; novo lote"]
  RT --> EX["Volta para a execução"]
  DJ -->|"fechar com alguém"| FJ["O Jean fecha, acerta o valor e paga, ele mesmo"]
  FJ --> EN["Missão encerrada"]
  DJ -->|"não seguir"| EN
  EN --> AG["Opcional: ela manda um agradecimento curto aos outros, se o Jean pedir"]
  EN --> CO{"O Jean corrigiu algo?"}
  CO -->|"sim"| PRM["PR pequeno no manual de orçamento"]
  PRM --> PUB["Merge do orquestrador; a cópia do banco é atualizada"]
  CO -->|"não"| FIM["Fim"]
```

O parecer traz, nesta ordem: a recomendação (com quem vale seguir e por quê); a comparação de todos (preço, prazo,
condições, como foi o atendimento, o que ficou sem resposta); o que ela não conseguiu saber; e quem pediu para sair.

Quando o Jean decide voltar a falar "para fechar", ela leva a mensagem que ele aprovar ("o Jean vai seguir com vocês,
ele te chama para acertar") e **não fecha nada**: o valor final e o pagamento são do Jean (DEC-002).

## 7. Cada passo: o que entra, o que sai, o que lê e o que grava

| Passo | Onde | Entra | Sai | Lê | Grava |
| --- | --- | --- | --- | --- | --- |
| Pedido | Projeto | mensagem do Jean | perguntas do briefing | `missoes` ativas, `manuais` | nada |
| Briefing | Projeto | respostas do Jean | briefing fechado | `avisos_preferencias` padrão | nada até o comando |
| Pesquisa | Projeto | briefing | lista com a origem de cada contato | a web; `bloqueios` | nada até o comando |
| Criar missão | n8n (comando) | briefing, lista, primeira mensagem | missão criada | `bloqueios`, `estado_geral` | `missoes`, `contatos`, `lotes`, `avisos_preferencias`, `comandos` |
| Aprovar lote | n8n (comando) | o número do lote que o Jean viu | lote aprovado | `lotes` | `lotes`, `comandos` |
| Envio | n8n | mensagem da fila | mensagem no WhatsApp | `estado_geral`, `bloqueios`, `limites`, `missoes` | `mensagens`, `limites` |
| Resposta do contato | n8n | mensagem recebida | resposta na fila, bloqueio ou aviso | `contatos`, `bloqueios`, `manuais`, `missoes` | `mensagens`, `contatos`, `bloqueios` |
| Aviso | n8n | evento | WhatsApp ou e-mail ao Jean | `avisos_preferencias`, `estado_geral` | `avisos` |
| Pausar missão | n8n (comando) | a missão | missão pausada | `missoes` | `missoes`, `comandos` |
| Parar tudo | n8n (comando) | nada | todos os envios parados | nada | `estado_geral`, `comandos` |
| Pedir parecer | n8n (comando) | a missão | parecer | `missoes`, `contatos`, `mensagens` | `pareceres`, `comandos` |
| Estado no Projeto | Projeto | pergunta do Jean | o estado real | todas, só leitura | nada |
| Correção do manual | Git | correção do Jean | PR no manual | `manuais/` | `manuais` (cópia, no Merge) |

As tabelas, em rascunho (nascem na Fase 3, num projeto dela no Supabase, DEC-012): `missoes`, `contatos` (com a
origem e a base legal de cada um), `bloqueios` (o número embaralhado de quem pediu para sair, Q-009), `mensagens`,
`lotes`, `avisos_preferencias`, `avisos`, `pareceres`, `manuais` (a cópia do git), `limites` (a contagem por dia e por
hora e o dia do aquecimento), `estado_geral` (parar tudo e o número no ar) e `comandos` (quem pediu o quê e quando).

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

Pausar ou parar tudo: 1 mensagem, a qualquer momento ("pausa a missão das camisetas", "para tudo").

## 9. Na Fase 2 (só o Projeto, sem servidor)

- O briefing e a pesquisa são iguais.
- Não há comandos, banco, n8n nem número dela: ela entrega a lista (com a origem de cada um) e as mensagens prontas, e
  **o Jean envia à mão**, do WhatsApp dele ou de onde preferir.
- As respostas, o Jean cola no Projeto; ela sugere a próxima mensagem e, no fim, faz o parecer.
- O estado da missão fica na própria conversa do Projeto; não há aviso automático.
- Cada correção do Jean vira PR no `manuais/orcamento.md`. A Fase 2 termina depois de 2 ou 3 orçamentos reais.

## Questões abertas para o Jean

- O que ela pode dizer de você (Q-002) e o que pode prometer (Q-003).
- Os limites de envio e o aquecimento (Q-004).
- O padrão de avisos (Q-007).
- A janela do horário comercial (Q-010).

As sugestões estão em [questoes-abertas.md](../questoes-abertas.md).
