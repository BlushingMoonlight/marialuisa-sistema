# Fluxo: a missão de secretária

A terceira missão da Maria Luísa (DEC-090): o que ela faz **pelo Jean**, como uma secretária: atender quem o procura,
anotar e passar recados, lembrar o Jean do que ele pediu, cuidar da agenda dele e saber quem é quem. A visão já dizia
"atender quem procura o Jean" ([produto/visao.md](../produto/visao.md)); este documento junta o resto. Para o Jean
aprovar o desenho e para quem constrói. Segue o método de [LEIA-ME.md](LEIA-ME.md): só o fluxo, sem visual.
**Desenho para aprovação:** os pontos com "Q-" esperam a resposta do Jean
([questoes-abertas.md](../questoes-abertas.md)).

## 1. O que muda em relação às outras missões

- **Ela não termina:** a secretária é uma missão sempre aberta (o papel `secretaria`), criada uma vez pelo "criar
  missão", com o briefing dela (seção 2). Pausar e retomar valem como nas outras; encerrar desliga a secretária.
- **Ela não procura ninguém:** só fala com quem escreveu para ela. Fora a resposta na hora, a única mensagem que ela manda
  a essa pessoa depois é a da marcação de horário (a confirmação, ou o "não pôde ser confirmado", seção 5), pela fila e
  dentro da janela. Ao Jean, ela manda os recados e os lembretes, pelo aviso.
- **Ela fala em nome do Jean, como a secretária dele** (DEC-032): diz que é a assistente do Jean, sem dar dado dele
  que não esteja no "pode dizer" (o endereço, o celular, a agenda por dentro; trava 33).
- **Quem cai na secretária** (Q-049): quem escreve para o número dela e **não é contato de uma missão aberta** (hoje,
  quem escreve de fora não recebe resposta). Contato de orçamento ou de prospecção continua na missão dele; a lista
  dos que ela não responde e o número do Jean continuam antes de tudo.
- **O contato da secretária fica ativo só enquanto a conversa está viva** (Q-049): 7 dias depois da última mensagem,
  ele deixa de estar ativo, e o número fica livre para entrar num orçamento ou numa prospecção (um número só pode estar
  numa missão ativa de cada vez). Se a pessoa voltar a escrever, ela vira ativa de novo, com a conversa guardada.

## 2. O briefing da secretária (no Projeto, uma vez)

| Item | Exemplo inventado | Grava em |
| --- | --- | --- |
| Como ela se apresenta | "Maria Luísa, assistente do Jean" | `missoes.em_nome_de` |
| O que ela pode dizer do Jean | "que ele trabalha com automação residencial e software" | `missoes.pode_dizer` |
| A janela de atendimento | "todo dia, das 8h às 20h"; fora dela, a resposta espera na fila até a janela abrir (trava 2) | `missoes.janela` |
| O que ela faz com cada assunto | "orçamento de cliente da AVX: passa como recado de cliente; vendedor: agradece e não passa" | o manual da secretária |
| A agenda | qual agenda, e o que ela pode fazer nela (Q-050) | a credencial e o manual |
| Como passar os recados | na hora, ou num resumo (DEC-088) | `avisos_preferencias` |

## 3. Atender quem procura o Jean (no n8n)

```mermaid
flowchart TD
  M["Mensagem de quem não está em missão aberta"] --> SE{"A secretária está ligada?"}
  SE -->|"não"| FORA["Como hoje: nenhuma resposta, nem a confirmação de saída; o Jean fica sabendo uma vez por dia"]
  SE -->|"sim"| T{"As palavras fixas de sempre: sair, pessoa ou robô"}
  T -->|"sair"| BL[("Bloqueio para sempre, confirmação")]
  T -->|"pessoa ou robô"| FX["Resposta fixa: uma assistente virtual, uma IA, do Jean"]
  T -->|"nada disso"| IA["IA das conversas, com o manual da secretária"]
  IA --> A{"Qual o assunto?"}
  A -->|"recado para o Jean"| RE["Anota quem é, o assunto e a urgência; diz que passa ao Jean"]
  A -->|"quer marcar um horário"| AG["A agenda (seção 5)"]
  A -->|"cliente de um negócio do Jean"| LE["Passa ao Jean como recado de cliente, com o negócio"]
  A -->|"venda, spam"| NE["Agradece; não passa, ou passa no resumo"]
  A -->|"dúvida que o manual responde"| RP["Responde com o manual; o resto, o Jean responde"]
  RE --> AV["Aviso ao Jean: recado"]
  LE --> AV
```

- **O recado** vai ao Jean no aviso (Q-054): o nome que a pessoa deu, o assunto e a urgência, num resumo de até 200
  letras escrito pela IA e marcado como recado de terceiro; o texto inteiro fica na "Ler conversa". O recado urgente
  ("é urgente", "preciso falar hoje") avisa na hora, mesmo com "só no resumo".
- **Ela não promete pelo Jean:** nem prazo de retorno, nem preço, nem presença; diz que passa o recado (trava 32).
- **Quem procura de novo** é reconhecido pelo número (o HMAC): ela sabe que já falou com a pessoa e o que foi dito, pela
  conversa guardada (6 meses, trava 19).

## 4. Lembrar o Jean (os lembretes)

```mermaid
flowchart TD
  P["O Jean pede, no Projeto ou pelo WhatsApp dele: me lembra amanhã às 9h de ligar para o fornecedor"] --> C["Comando lembrete (Q-051): o texto, o dia e a hora"]
  C --> G[("Grava o lembrete")]
  G --> R["Relógio do n8n, a cada minuto"]
  R --> H{"Chegou a hora?"}
  H -->|"não"| R
  H -->|"sim"| AV["Aviso ao Jean, no WhatsApp dele (ou e-mail, com o número fora do ar)"]
  AV --> F[("Marca o lembrete como dado")]
```

- O lembrete é **só para o Jean**: ela nunca manda lembrete a terceiro por conta própria (o lembrete a um fornecedor é
  o do orçamento, dentro da missão).
- O texto do lembrete é do Jean e vai só para ele; fica no banco até ser dado e mais 30 dias.
- **É um comando novo** (Q-051): a lista fechada do ADR 0009 muda pelo orquestrador antes da construção.
- Pelo WhatsApp do Jean, o lembrete roda na hora (não envia nada a ninguém além dele).

## 5. A agenda do Jean

```mermaid
flowchart TD
  Q["Alguém quer um horário com o Jean, ou o Jean pede para marcar"] --> L["Ela lê só livre e ocupado na agenda do Jean (Q-050)"]
  L --> PR["Propõe até 3 horários livres, dentro das regras do briefing"]
  PR --> E{"A pessoa escolheu um?"}
  E -->|"não"| PR
  E -->|"sim"| PEND["Guarda a marcação como pendente e avisa o Jean"]
  PEND --> J{"O Jean confirma?"}
  J -->|"sim, pelo pode e o código"| M[("Marca na agenda dela e confirma à pessoa")]
  J -->|"não, ou não responde em 24 horas"| D["Diz à pessoa que o horário não pôde ser confirmado e propõe outros"]
```

- **Ela só vê livre e ocupado** da agenda principal do Jean: nunca o título, o lugar ou quem está nos compromissos, e
  nunca conta a terceiros o que ele faz (trava 33).
- **Ela marca numa agenda própria**, uma agenda "Maria Luísa" criada por ela dentro da conta do Jean, que ele vê junto
  com a dele. Na agenda do Google, isso são duas permissões separadas: uma que só lê livre e ocupado, e outra que só
  mexe nas agendas que o próprio aplicativo criou (Q-050). Assim, nem a credencial consegue ler os compromissos dele.
- **Nada entra na agenda sem o "pode" do Jean** (Q-050): a marcação fica pendente por 24 horas; para confirmar, o Jean
  pede no Projeto ou pelo WhatsApp, e o servidor responde com um código de 15 minutos, como as ordens (trava 29).
  Confirmar a marcação é um comando novo, que muda a lista fechada do ADR 0009, pelo orquestrador. Horários
  pré-autorizados ("terças à tarde para clientes da AVX") só por DEC nova.

## 6. Os contatos do Jean (quem é quem)

- **Por padrão, sem lista** (Q-052): quem escreve se apresenta, e ela anota no recado. Ela não guarda uma agenda de
  contatos do Jean.
- **Se o Jean quiser uma lista** de quem é quem (o sócio, o contador, a escola dos filhos), ela guarda só o nome, a
  relação e o que pode dizer a cada um, ligados ao número embaralhado (HMAC), mudados só pelo Jean, por um comando, e
  apagados a pedido. A pessoa da lista é atendida pelo nome ("Oi, Fulano, o Jean está em reunião, quer deixar
  recado?"). É dado de terceiro: entra no registro da LGPD.

## 7. No fim de cada período: as sugestões para o manual

Como a secretária não termina, as sugestões para o manual (a seção 8 de [prospeccao.md](prospeccao.md), trava 34) vêm
**uma vez por mês**, no Projeto, quando o Jean pedir o relatório da secretária: quantas pessoas ela atendeu, os
recados, o que ela não soube responder e até 5 sugestões, cada uma com o trecho do manual e o motivo. As aprovadas
viram PR.

## 8. Cada passo: o que entra, o que sai, o que lê e o que grava

| Passo | Lê | Grava |
| --- | --- | --- |
| Criar a secretária | o briefing | `missoes` (o papel `secretaria`), `avisos_preferencias` |
| Atender | o manual da secretária, só esta conversa, a lista dos que ela não responde, os bloqueios | `mensagens`, `contatos` (quem procurou, com a origem "procurou o Jean"), `recados` |
| Recado | o resumo | o aviso ao Jean |
| Lembrete | `lembretes` | o aviso ao Jean |
| Agenda | livre e ocupado (Q-050) | `marcacoes` (pendentes), o evento na agenda, depois do "pode" |
| Relatório do mês | os recados, as conversas (no Projeto, como texto de terceiro) | nada |

**A origem de quem procura** (trava 18): quem escreve para ela vira contato com a origem `procurou_o_jean` e a base
legal do legítimo interesse (LGPD, art. 7º, IX), para atender o pedido que a própria pessoa fez ao escrever; sai em 6
meses como as conversas.

As mensagens do Jean no Projeto: uma vez, o briefing da secretária (duas ou três mensagens); depois, só quando ele quer
um lembrete, confirmar um horário ("pode" e o código) ou ler o relatório do mês.

## Questões abertas para o Jean

As da secretária estão em [questoes-abertas.md](../questoes-abertas.md): Q-049 (quem cai na secretária), Q-050 (a
agenda), Q-051 (o comando de lembrete), Q-052 (os contatos do Jean), Q-053 (as sugestões para o manual) e Q-054 (o
recado no aviso).
