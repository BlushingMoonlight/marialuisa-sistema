# Fluxo: a missão de secretária

A terceira missão da Maria Luísa (DEC-090): o que ela faz **pelo Jean**, como uma secretária: atender quem o procura,
anotar e passar recados, lembrar o Jean do que ele pediu, cuidar da agenda dele e saber quem é quem. A visão já dizia
"atender quem procura o Jean" ([produto/visao.md](../produto/visao.md)); este documento junta o resto. Para o Jean
aprovar o desenho e para quem constrói. Segue o método de [LEIA-ME.md](LEIA-ME.md): só o fluxo, sem visual.
O desenho foi aprovado com as respostas do Jean (DEC-102, DEC-103). A parte 1, atender e os recados (seções 1 a 3),
está construída (DEC-110), e a parte 2, os lembretes e a agenda (seções 4 e 5), também (DEC-111).

## 1. O que muda em relação às outras missões

- **Ela não termina:** a secretária é uma missão sempre aberta (o papel `secretaria`), uma só, criada uma vez pelo
  "criar missão", sem contatos e sem mensagem, no Projeto ou pelo WhatsApp do Jean com o "pode" (DEC-110). Pausar e retomar valem como nas outras; encerrar desliga a secretária.
- **Ela não procura ninguém:** só fala com quem escreveu para ela. Fora a resposta na hora, a única mensagem que ela manda
  a essa pessoa depois é a da marcação de horário (a confirmação, ou o "não pôde ser confirmado", seção 5). Ao Jean, ela manda os recados e os lembretes, pelo aviso.
- **Ela fala em nome do Jean, como a secretária dele** (DEC-032): diz que é a assistente do Jean, sem dar dado dele
  que não esteja no "pode dizer" (o endereço, o celular, a agenda por dentro; trava 33).
- **Quem cai na secretária** (DEC-103): quem escreve para o número dela e **não é contato de uma missão aberta** (hoje,
  quem escreve de fora não recebe resposta). Contato de orçamento ou de prospecção continua na missão dele; a lista
  dos que ela não responde e o número do Jean continuam antes de tudo.
- **O contato da secretária fica ativo só enquanto a conversa está viva** (DEC-103): 7 dias depois da última mensagem,
  ele deixa de estar ativo, e o número fica livre para entrar num orçamento ou numa prospecção (um número só pode estar
  numa missão ativa de cada vez). Se a pessoa voltar a escrever, ela vira ativa de novo, com a conversa guardada.

## 2. O briefing da secretária (no Projeto, uma vez)

| Item | Exemplo inventado | Grava em |
| --- | --- | --- |
| Como ela se apresenta | "Maria Luísa, assistente do Jean" | `missoes.em_nome_de` |
| O que ela pode dizer do Jean | "que ele trabalha com automação residencial e software" | `missoes.pode_dizer` |
| A janela | opcional; vale só para a iniciativa dela: a resposta a quem escreveu sai a qualquer hora (DEC-093, DEC-110) | `missoes.janela` |
| O que ela faz com cada assunto | "orçamento de cliente da AVX: passa como recado de cliente; vendedor: agradece e não passa" | o manual da secretária |
| A agenda | a Google Agenda do Jean: no Projeto, pelo conector dele; pelo WhatsApp, por uma credencial própria (DEC-102) | a credencial e o manual |
| Como passar os recados | na hora, ou num resumo (DEC-088) | `avisos_preferencias` |

## 3. Atender quem procura o Jean (no n8n)

```mermaid
flowchart TD
  M["Mensagem de quem não está em missão aberta, fora de grupo"] --> SE{"A secretária está ligada?"}
  SE -->|"não"| FORA["Como hoje: nenhuma resposta, nem a confirmação de saída; o Jean fica sabendo uma vez por dia"]
  SE -->|"sim"| T{"As palavras fixas de sempre: sair, pessoa ou robô"}
  T -->|"sair"| BL[("Bloqueio para sempre, confirmação")]
  T -->|"pessoa ou robô"| FX["Resposta fixa: uma assistente virtual, uma IA, do Jean"]
  T -->|"nada disso"| IA["IA das conversas, com o manual da secretária, a qualquer hora"]
  IA --> A{"Qual o assunto?"}
  A -->|"recado para o Jean"| RE["Anota quem é, o assunto e a urgência; diz que passa ao Jean"]
  A -->|"quer marcar um horário"| AG["Na parte 1, anota como recado; na parte 2, a agenda (seção 5)"]
  A -->|"cliente de um negócio do Jean"| LE["Passa ao Jean como recado de cliente, com o negócio"]
  A -->|"venda, spam"| NE["Agradece; não passa, ou passa no resumo"]
  A -->|"dúvida que o manual responde"| RP["Responde com o manual; o resto, o Jean responde"]
  RE --> AV["Aviso ao Jean: recado"]
  LE --> AV
```

- **O recado** vai ao Jean no aviso (DEC-103, DEC-110): o nome que a pessoa deu, o assunto e a urgência, num resumo de
  até 200 letras escrito pela IA (`ml.gravar_recado`, guardado 6 meses em `recados`) e marcado como recado de quem
  escreveu; o texto inteiro fica na "Ler conversa". O recado urgente ("é urgente", "preciso falar hoje") avisa na
  hora, mesmo com "só no resumo". Um aviso por contato a cada 30 minutos: o que a pessoa completa depois atualiza o
  mesmo recado, e só avisa de novo se virou urgente.
- **O contato** abre quando a pessoa escreve (`ml.entrar_na_secretaria`), com o nome que ela pôs no WhatsApp, a origem
  e a base legal (seção 8), e fica ativo 7 dias depois da última mensagem. Quem pediu para sair um dia não cai nela;
  o "criar missão" de um orçamento ou de uma prospecção tira da secretária quem está ativo só nela.
- **Ela não promete pelo Jean:** nem prazo de retorno, nem preço, nem presença; diz que passa o recado (trava 32).
- **Quem procura de novo** é reconhecido pelo número (o HMAC): ela sabe que já falou com a pessoa e o que foi dito, pela
  conversa guardada (6 meses, trava 19).

## 4. Lembrar o Jean (os lembretes)

```mermaid
flowchart TD
  P["O Jean pede, no Projeto ou pelo WhatsApp dele: me lembra amanhã às 9h de ligar para o fornecedor"] --> C["Comando lembrete (DEC-103): o texto, o dia e a hora"]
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
- **É um comando novo** (DEC-103), que o ADR 0009 já tem na lista fechada: o 50 (DEC-111). O relógio é o 52.
- Pelo WhatsApp do Jean, o lembrete roda na hora (não envia nada a ninguém além dele).
- O texto do lembrete vai ao Jean como ele escreveu, sem os sinais (trava 36); o lembrete dado sai em 30 dias.

## 5. A agenda do Jean

```mermaid
flowchart TD
  Q["Alguém quer um horário com o Jean"] --> L["Ela lê só livre e ocupado na agenda do Jean (DEC-102)"]
  L --> PR["Propõe até 3 horários livres, dentro das regras da agenda"]
  PR --> E{"A pessoa escolheu um?"}
  E -->|"não"| PR
  E -->|"sim"| PEND["Guarda a marcação como pendente e avisa o Jean"]
  PEND --> J{"O Jean confirma?"}
  J -->|"sim, pelo pode"| M[("Marca na agenda dela e confirma à pessoa")]
  J -->|"sim, e o horário ficou ocupado"| D
  J -->|"não, ou não responde em 24 horas"| D["Diz à pessoa que o horário não pôde ser confirmado"]
```

- **Ela só vê livre e ocupado** da agenda principal do Jean: nunca o título, o lugar ou quem está nos compromissos, e
  nunca conta a terceiros o que ele faz (trava 33).
- **Ela marca numa agenda própria**, uma agenda "Maria Luísa" criada por ela dentro da conta do Jean, que ele vê junto
  com a dele. Na agenda do Google, isso são duas permissões separadas: uma que só lê livre e ocupado, e outra que só
  mexe nas agendas que o próprio aplicativo criou (DEC-102). Assim, nem a credencial consegue ler os compromissos dele.
- **Nada entra na agenda sem o "pode" do Jean** (DEC-102, trava 40): a marcação fica pendente por 24 horas; o aviso
  ao Jean já deixa o "pode" esperando (15 minutos, como as ordens, trava 29, DEC-097), a não ser que ele tenha uma
  ordem dele esperando, que um pedido de terceiro nunca descarta; depois disso, ele pede no
  Projeto (o 51) ou pelo WhatsApp, e o servidor pede o "pode" de novo. "Confirmar marcação" já está na lista fechada
  do ADR 0009 (DEC-111). Antes de marcar, ela confere de novo o livre e ocupado. Horários pré-autorizados ("terças à
  tarde para clientes da AVX") só por DEC nova.
- **As regras da agenda** (DEC-111): de segunda a sexta, das 9h às 18h, uma hora cada, até 2 horários por dia nos
  próximos 7 dias, sem os horários que ela já tomou (`agenda_config`, muda por PR). Ela só propõe horários que o
  servidor leu; o banco recusa qualquer outro.
- **Sem a credencial da agenda** (ou com o Google fora), ela anota o pedido de horário como recado. Se a pessoa
  escolher um horário que não pode mais ser guardado, o pedido vai ao Jean como recado.

## 6. Os contatos do Jean (quem é quem)

- **Por padrão, sem lista** (DEC-103): quem escreve se apresenta, e ela anota no recado. Ela não guarda uma agenda de
  contatos do Jean.
- **Se o Jean quiser uma lista** de quem é quem (o sócio, o contador, a escola dos filhos), ela guarda só o nome, a
  relação e o que pode dizer a cada um, ligados ao número embaralhado (HMAC), mudados só pelo Jean, por um comando, e
  apagados a pedido. A pessoa da lista é atendida pelo nome ("Oi, Fulano, o Jean está em reunião, quer deixar
  recado?"). É dado de terceiro: entra no registro da LGPD.

## 7. No fim de cada período: as sugestões para o manual

Como a secretária não termina, as sugestões para o manual (a seção 8 de [prospeccao.md](prospeccao.md), trava 34) vêm
**uma vez por mês**, no Projeto, quando o Jean pedir o relatório da secretária: quantas pessoas ela atendeu, os
recados, os horários, o que ela não soube responder e até 5 sugestões, cada uma com o trecho do manual e o motivo.
As aprovadas, o Projeto escreve num bloco pronto, que o Jean manda ao orquestrador, e viram PR (DEC-112).

## 8. Cada passo: o que entra, o que sai, o que lê e o que grava

| Passo | Lê | Grava |
| --- | --- | --- |
| Criar a secretária | o briefing | `missoes` (o papel `secretaria`), `avisos_preferencias` |
| Atender | o manual da secretária, só esta conversa, a lista dos que ela não responde, os bloqueios | `mensagens`, `contatos` (quem procurou, com a origem "procurou o Jean"), `recados` |
| Recado | o nome, o assunto e a urgência que a IA anotou | `recados`, o aviso ao Jean |
| Lembrete | o texto, o dia e a hora | `lembretes`, o aviso ao Jean na hora |
| Agenda | livre e ocupado (DEC-102), `agenda_config` | `marcacoes` (pendentes), o aviso ao Jean, o evento na agenda "Maria Luísa", depois do "pode", e a resposta à pessoa |
| Relatório do mês | os recados, as conversas (no Projeto, como texto de terceiro) | nada |

**A origem de quem procura** (trava 18): quem escreve para ela vira contato com a origem `procurou_o_jean` e a base
legal do legítimo interesse (LGPD, art. 7º, IX), para atender o pedido que a própria pessoa fez ao escrever; como a
secretária não encerra, a conversa sai em 6 meses pela idade de cada mensagem, e quem não escreve há 6 meses sai por
inteiro.

As mensagens do Jean no Projeto: uma vez, o briefing da secretária (duas ou três mensagens); depois, só quando ele quer
um lembrete, confirmar um horário (o "pode") ou ler o relatório do mês.

## Questões abertas para o Jean

Nenhuma. As da secretária foram respondidas: a DEC-102 (a agenda) e a DEC-103 (quem cai na secretária, o lembrete, os
contatos do Jean, as sugestões para o manual e o recado no aviso).
