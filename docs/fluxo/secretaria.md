# Fluxo: a missão de secretária

A terceira missão da Maria Luísa (DEC-090): o que ela faz **pelo Jean**, como uma secretária: atender quem o procura,
anotar e passar recados, lembrar o Jean do que ele pediu, levar a ele os pedidos de horário (a agenda é dele, pelo Projeto, DEC-114) e
saber quem é quem. A visão já dizia
"atender quem procura o Jean" ([produto/visao.md](../produto/visao.md)); este documento junta o resto. Para o Jean
aprovar o desenho e para quem constrói. Segue o método de [LEIA-ME.md](LEIA-ME.md): só o fluxo, sem visual.
O desenho foi aprovado com as respostas do Jean (DEC-102, DEC-103). A parte 1, atender e os recados (seções 1 a 3),
está construída (DEC-110), e a parte 2, os lembretes e a agenda (seções 4 e 5), também (DEC-111); a agenda só pelo
Projeto, sem Google no n8n dela (DEC-114).

## 1. O que muda em relação às outras missões

- **Ela não termina:** a secretária é uma missão sempre aberta (o papel `secretaria`), uma só, criada uma vez pelo
  "criar missão", sem contatos e sem mensagem, no Projeto ou pelo WhatsApp do Jean com o "pode" (DEC-110). Pausar e retomar valem como nas outras; encerrar desliga a secretária.
- **Ela não procura ninguém:** só fala com quem escreveu para ela. Fora a resposta na hora, a única mensagem que ela manda
  a essa pessoa depois é o recado do Jean (a resposta sobre o horário, por exemplo, seção 5), com o "pode" dele. A
  exceção é o recado avulso que o Jean pede a um número novo (DEC-125): o número que ele escreveu entra nela, e o
  recado sai com o sim dele. Ao Jean, ela manda os recados e os lembretes, pelo aviso.
- **Ela fala em nome do Jean, como a secretária dele** (DEC-032, DEC-333): no que é pessoal dele; com o cliente ou o
  lead da RXSync ou da AVX, diz "a equipe", nunca o nome dele (trava 101). Diz que é a assistente do Jean, sem dar dado dele
  que não esteja no "pode dizer" (o endereço, o celular, a agenda por dentro; trava 33).
- **Quem cai na secretária** (DEC-103): quem escreve para o número dela e **não é contato de uma missão aberta** (hoje,
  quem escreve de fora não recebe resposta). Contato de orçamento ou de prospecção continua na missão dele; a lista
  dos que ela não responde e o número do Jean continuam antes de tudo.
- **O contato da secretária fica ativo só enquanto a conversa está viva** (DEC-103): 7 dias depois da última mensagem,
  ele deixa de estar ativo, e o número fica livre para entrar num orçamento ou numa prospecção (um número só pode estar
  numa missão ativa de cada vez). Se a pessoa voltar a escrever, ela vira ativa de novo, com a conversa guardada e o estado de novo em "respondeu"
  (o "precisa do Jean" e o lead avisam de novo, DEC-145).

## 2. O briefing da secretária (no Projeto, uma vez)

| Item | Exemplo inventado | Grava em |
| --- | --- | --- |
| Como ela se apresenta | "Maria Luísa, assistente do Jean" | `missoes.em_nome_de` |
| O que ela pode dizer do Jean | "que ele trabalha com automação residencial e software" | `missoes.pode_dizer` |
| A janela | opcional (sem ela, a padrão, DEC-263); vale só para a iniciativa dela: a resposta a quem escreveu sai a qualquer hora (DEC-093, DEC-110) | `missoes.janela` |
| O que ela faz com cada assunto | "orçamento de cliente da AVX: passa como recado de cliente; vendedor: agradece e não passa" | o manual da secretária |
| A agenda | a Google Agenda do Jean, só no Projeto, pelo conector dele; pelo WhatsApp, o pedido de horário é recado (DEC-114) | o manual |
| Como passar os recados | na hora, ou num resumo (DEC-088) | `avisos_preferencias` |

## 3. Atender quem procura o Jean (no n8n)

```mermaid
flowchart TD
  RA["Recado avulso do Jean a um número novo, pelo WhatsApp ou pelo Projeto, com o sim dele (DEC-125, DEC-169)"] --> RS{"A secretária está ligada?"}
  RS -->|"não"| RN["Não sai; ela diz ao Jean para ligar a secretária"]
  RS -->|"sim"| RC[("O contato entra nela, com a origem indicação do Jean; o recado vai para a fila")]
  M["Mensagem de quem não está em missão aberta, fora de grupo"] --> DM{"Já conversou com ela numa missão de orçamento ou de prospecção (DEC-178)?"}
  DM -->|"sim"| DMR["Não é da secretária: a regra do fim da missão (orcamento.md, seção 6)"]
  DM -->|"não"| SE{"A secretária está ligada?"}
  SE -->|"não"| FORA["Como hoje: nenhuma resposta, nem a confirmação de saída; o Jean fica sabendo uma vez por dia (quem já esteve numa missão: voltou a escrever, com a missão antiga)"]
  SE -->|"sim"| S{"Pediu para sair?"}
  S -->|"sim"| BL[("Bloqueio para sempre, confirmação")]
  S -->|"não"| TT{"Chegou ao teto de respostas a ela?"}
  TT -->|"sim"| TTA["Guarda e não responde; aviso ao Jean, uma vez por dia"]
  TT -->|"não"| T{"As palavras fixas de sempre: pessoa ou robô"}
  T -->|"pessoa ou robô"| FX["Resposta fixa: uma assistente virtual, uma IA, do Jean"]
  T -->|"nada disso"| IA["IA das conversas, com o manual da secretária, a qualquer hora"]
  IA --> A{"Qual o assunto?"}
  A -->|"recado para o Jean"| RE["Anota quem é, o assunto e a urgência; diz que passa ao Jean"]
  A -->|"quer marcar um horário"| AG["Anota como recado, com a sugestão de horário da pessoa (seção 5)"]
  A -->|"cliente de um negócio do Jean"| LE["Passa ao Jean como recado de cliente, com o negócio"]
  A -->|"venda, spam"| NE["Agradece; não passa, ou passa no resumo"]
  A -->|"dúvida que o manual responde"| RP["Responde com o manual; o resto, o Jean responde"]
  RE --> AV["Aviso ao Jean: recado"]
  LE --> AV
```

- **As travas de sempre valem aqui também:** a saída, as palavras fixas, o teto de respostas e os sinais da IA (pediu para
  sair, perguntou se é IA, compromisso), que só bloqueiam, retêm ou põem a resposta fixa (DEC-115, DEC-118).
- **O recado** vai ao Jean no aviso (DEC-103, DEC-110): o nome que a pessoa deu, o assunto e a urgência, num resumo de
  até 200 letras escrito pela IA (`ml.gravar_recado`, guardado 6 meses em `recados`) e marcado como recado de quem
  escreveu; o texto inteiro fica na "Ler conversa". O recado urgente ("é urgente", "preciso falar hoje") avisa na
  hora, mesmo com "só no resumo". Um aviso por contato a cada 30 minutos: o que a pessoa completa depois atualiza o
  mesmo recado, e só avisa de novo se virou urgente.
- **O contato** abre quando a pessoa escreve (`ml.entrar_na_secretaria`), com o nome que ela pôs no WhatsApp, a origem
  e a base legal (seção 8), e fica ativo 7 dias depois da última mensagem. Quem pediu para sair um dia não cai nela;
  o "criar missão" de um orçamento ou de uma prospecção tira da secretária quem está ativo só nela.
- **Ela não promete pelo Jean:** nem prazo de retorno, nem preço, nem presença; diz que passa o recado (trava 32).
- **Quem volta depois da missão** (DEC-178): quem já conversou com ela numa missão de orçamento ou de prospecção não cai
  aqui; recebe uma resposta curta no assunto da missão, e o que é novo vai ao Jean (a seção 6 de
  [orcamento.md](orcamento.md)). Nada de recado nem ficha para essa pessoa.
- **Quem volta** (DEC-140, agora só para quem esteve numa missão sem chegar a conversar com ela, como o do lote
  recusado): o número que esteve numa missão, nos 6 meses de guarda, chega com um resumo curto das
  conversas anteriores (a missão, o estado, o combinado, as últimas mensagens), dentro do bloco de terceiro, e ela
  retoma o assunto. Sem a secretária ligada, o Jean recebe o aviso "voltou a escrever", com o nome da missão antiga,
  sem o texto.
- **Quem chega por indicação** (DEC-141): ela pergunta quem indicou e o que a pessoa procura; a origem vira "indicação
  de terceiro". Se o assunto é da AVX ou do RXSync, a conversa segue o manual de vendas e o do negócio, e quem topa
  a conversa com a equipe (na AVX, a reunião com a equipe) vira lead, com a ficha de passagem ao Jean no lugar do recado;
  para essa pessoa, ela fala da equipe, nunca do Jean pelo nome (DEC-333, trava 101).
- **O recado avulso do Jean** (DEC-125, DEC-169): pelo WhatsApp dele ou pelo Projeto, ele pede um recado a um número
  novo (no Projeto, só um número que ele escreveu, nunca um de texto de terceiro); com o sim dele, o
  contato entra na secretária, com a origem "indicação do Jean", e o recado sai na hora. A resposta da pessoa é atendida
  aqui, como a de quem escreve. Sem a secretária ligada, o recado não sai.
- **O recado a quem já está no banco** (DEC-354): o Jean diz o recado e o contato (o número do contato que o aviso
  "Um contato respondeu" mostra) ou o nome do CRM, sem digitar o telefone; o recado sai na conversa daquele contato.
  Só o nome igual escolhe sozinho; o pedaço de um nome ou o nome que serve a duas pessoas volta com as opções (o contato, o nome e a marca, nunca o telefone), e o Jean escolhe.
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

## 5. A agenda do Jean (só no Projeto)

```mermaid
flowchart TD
  Q["Alguém pede, pelo WhatsApp, um horário com o Jean"] --> R["Ela responde como uma pessoa, pergunta o assunto e o dia e a hora que a pessoa prefere"]
  R --> RE["Recado ao Jean: o nome, o assunto e a sugestão de horário da pessoa"]
  RE --> P["O Jean, no Projeto, vê a agenda dele pelo conector da Google Agenda"]
  P --> M{"Ele marca?"}
  M -->|"sim"| E["O Projeto põe o evento na agenda dele, com a aprovação dele no app"]
  M -->|"não, ou outro horário"| X["Ele decide o que dizer"]
  E --> RS["Ele manda a Maria responder à pessoa: o recado na secretária, com o pode"]
  X --> RS
```

- **O n8n dela não tem Google** (DEC-114): nenhuma credencial nem integração do Google, nenhum Google Cloud. A agenda
  do Jean só passa pelo conector da Google Agenda que ele já tem no app do Claude, dentro do Projeto (ADR 0009); lá, o
  Projeto vê os horários e marca, com a aprovação dele a cada uso.
- **Pelo WhatsApp, o pedido de horário é recado** (DEC-114): ela responde como uma pessoa, pergunta o assunto e o dia
  e a hora que a pessoa prefere, e passa ao Jean o nome, o assunto e a sugestão. Ela nunca propõe horário, nunca diz
  se ele está livre e nunca diz que está marcado (trava 32).
- **A resposta à pessoa** é do Jean: depois de marcar no Projeto, ele manda a Maria responder (pelo Projeto ou pelo
  WhatsApp dele), com o recado na secretária (o "criar missão" com a origem e o tipo recado), que mostra o texto e
  espera o "pode" dele (trava 29) e sai na hora. Mesmo dias depois: o recado reabre o contato que ficou inativo pelos 7
  dias, menos o de quem pediu para sair ou está noutra missão aberta.
- **Ela não abre a vida do Jean** (trava 33): no WhatsApp, ela não vê a agenda; no Projeto, o que a agenda mostra não
  vai a terceiros.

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
| Atender | o manual da secretária, esta conversa e as anteriores do mesmo número noutras missões (DEC-140), a lista dos que ela não responde, os bloqueios | `mensagens`, `contatos` (quem procurou, com a origem "procurou o Jean" ou, se disse que foi indicado, "indicação de terceiro" e o negócio, DEC-141), `recados`, a ficha de passagem do lead da AVX ou do RXSync |
| Recado | o nome, o assunto e a urgência que a IA anotou | `recados`, o aviso ao Jean |
| Lembrete | o texto, o dia e a hora | `lembretes`, o aviso ao Jean na hora |
| Agenda | no WhatsApp, nada (o pedido é recado); no Projeto, a agenda do Jean pelo conector dele | o recado ao Jean; no Projeto, o evento na agenda dele, com a aprovação dele; a resposta à pessoa, pelo recado com o "pode" |
| Relatório do mês | os recados, as conversas (no Projeto, como texto de terceiro) | nada |

**A origem de quem procura** (trava 18): quem recebe o recado avulso do Jean vira contato com a origem `indicacao_jean`,
o detalhe "recado avulso que o Jean pediu pelo WhatsApp dele em" (ou "pelo Projeto em", DEC-169) a data e a base legal escrita (DEC-125). Quem escreve
para ela vira contato com a origem `procurou_o_jean` e a base
legal do legítimo interesse (LGPD, art. 7º, IX), para atender o pedido que a própria pessoa fez ao escrever; como a
secretária não encerra, a conversa sai em 6 meses pela idade de cada mensagem, e quem não escreve há 6 meses sai por
inteiro.

As mensagens do Jean no Projeto: uma vez, o briefing da secretária (duas ou três mensagens); depois, só quando ele quer
um lembrete, confirmar um horário (o "pode") ou ler o relatório do mês.

## Questões abertas para o Jean

Nenhuma. As da secretária foram respondidas: a DEC-102 (a agenda) e a DEC-103 (quem cai na secretária, o lembrete, os
contatos do Jean, as sugestões para o manual e o recado no aviso).
