# A Maria Luísa, em uma página

Quem ela é, o que faz, onde cada parte roda e o que funciona em cada fase. Para o Jean e para quem trabalha neste
repositório. As decisões estão em [decisoes.md](../decisoes.md); o passo a passo da missão de orçamento, em
[fluxo/orcamento.md](../fluxo/orcamento.md).

## Quem ela é

A agente secretária do Jean, **só para uso dele** (não é produto). Nome composto brasileiro, escolhido por ele. O Jean
fala com ela só por um Projeto "Maria Luísa" no app do Claude; ela fala com os outros pelo WhatsApp dela.

- **O jeito:** próxima, objetiva, firme quando precisa, sem jeito de vendedora (DEC-017); tom humano e natural de
  WhatsApp, sem emojis (DEC-007).
- **Por conta própria:** ela conversa como uma pessoa que pede um orçamento sem dizer para quem é, e só fala do Jean
  quando ele mandar (DEC-018). Se alguém perguntar para quem é, ela diz o contexto verdadeiro que o Jean confirmou no
  briefing (o Jean, a AVX, o RXSync ou o negócio da missão) e nunca inventa empresa, CNPJ nem pessoa (DEC-032).
- **Não nega ser IA:** se perguntarem a sério se é pessoa ou robô, diz com clareza que é uma assistente virtual, uma
  IA, que trabalha para quem a missão definiu (DEC-007, DEC-033).
- **Decide como uma pessoa** onde o Jean não disse nada: quando lembrar, quando avisar, abrir uma foto ou um áudio
  (DEC-023, DEC-029).
- **Fechar, o valor final e o pagamento são sempre do Jean** (DEC-002).

## Os papéis, em ordem

1. **Orçamento** (o primeiro): pedir preço a fornecedores, conversar com todos, comparar e entregar um parecer.
2. **Secretária:** atender quem procura o Jean.
3. **Prospecção de clientes** para os negócios dele, papel por papel.

Cada papel entra sozinho, com o seu fluxo, o seu manual e as suas travas (DEC-001).

## O ciclo de uma missão

```mermaid
flowchart LR
  A["Pedido do Jean"] --> B["Briefing"]
  B --> C["Pesquisa"]
  C --> D["Manual do papel"]
  D --> E["Execução"]
  E --> F["Avisos"]
  E --> G["Parecer"]
  G --> H{"Decisão do Jean"}
  H -->|"retomar"| E
  H -->|"encerrar"| I["Missão encerrada"]
  I --> J["Correção no manual, por PR"]
  J -.-> D
```

- **Pedido:** o Jean escreve no Projeto o que quer.
- **Briefing:** ela pergunta o que falta (objetivo, público, preço ou faixa, prazo, tom, o que pode dizer dele, em
  nome de quem, se ele quer aprovar antes, como quer ser avisado, a hora de falar). Nada sai antes de fechar (DEC-004).
- **Pesquisa:** o mercado, quem procurar (com o horário de atendimento de cada um), os concorrentes e a abordagem, no
  Projeto (DEC-005, DEC-026).
- **Manual:** ela segue o manual do papel, que vem do git e traz os fatos dos negócios do Jean (DEC-006, DEC-019).
- **Execução:** as mensagens e as conversas, no ritmo que o Jean mandar, dentro das travas
  ([travas.md](../travas.md), DEC-020).
- **Avisos:** do jeito que o Jean escolheu; se ele não escolheu, ela decide como uma secretária (DEC-023).
- **Parecer:** com quem vale seguir e por quê.
- **Decisão do Jean:** com quem seguir; se ela volta a falar (retomar) ou se a missão encerra.
- **Correção no manual:** o que o Jean corrigir vira um PR pequeno no manual.

## Onde cada parte roda

| Parte | Onde | O que faz |
| --- | --- | --- |
| As instruções, o briefing, a pesquisa funda, o parecer lido pelo Jean | Projeto "Maria Luísa" no Claude | Conversa com o Jean; lê o estado e, quando precisa, as conversas pelo workflow de leitura do n8n dela, num conector próprio (DEC-066); manda os comandos pelo conector do n8n, com a escrita desligada e cada comando pedindo aprovação no app (DEC-057, DEC-066); sem o conector do GitHub |
| As conversas 24 h e os avisos na hora | n8n dela, no Dokploy | Manda e recebe as mensagens, aplica as travas e chama a IA das conversas (a API do Claude, pelos créditos do plano Max do Jean, sem ferramentas; a OpenAI só para o áudio; DEC-055 e DEC-056); reconhece o número do Jean e recebe as ordens dele (DEC-061) |
| O estado (missões, contatos, conversas, pareceres, a cópia dos manuais, os avisos) | O banco `ml`, no Postgres do projeto `ml` do Dokploy, separado do banco do n8n, sem porta pública (DEC-064) | Faz qualquer conversa nova no Projeto saber onde as coisas pararam (DEC-008); a cópia é o backup da VPS da Hostinger (DEC-067) |
| O WhatsApp dela | Evolution própria, no projeto `ml` do Dokploy (DEC-034) | Um chip pré-pago novo, só dela, com o token só da instância dela (DEC-011, DEC-027) |
| O resumo, quando houver | Relógio do n8n (o workflow 31), pelo WhatsApp ou pelo e-mail; uma tarefa agendada do Claude, só com o conector da leitura, mostraria no app (DEC-066) | Manda o resumo na hora escolhida |
| O aviso de reserva | Resend, do domínio do Jean | E-mail ao Jean quando o número dela cair (DEC-046) |
| Os manuais e as regras | Este repositório | O git é a fonte; o banco tem só a cópia do Merge |

## O que funciona em cada fase

| Fase | O que funciona |
| --- | --- |
| 1. Papel | Esta estrutura: a visão, o fluxograma do orçamento, as travas, as questões e as respostas do Jean |
| 2. Servidor | O manual de orçamento, as instruções do Projeto e o servidor mínimo: um chip, um n8n, poucas tabelas, os 7 comandos, os avisos e o parecer. As primeiras missões são acompanhadas. Começa quando o pipeline do Toada funcionar no banco do Dokploy (DEC-065) |
| 3. Secretária | Atender quem procura o Jean |
| 4. Prospecção | Um papel por vez, cada um com finalidade e teste de LGPD próprios |

Não há fase em que o Jean envia as mensagens à mão (DEC-030).

## O que não entra na versão 1

A versão 1 é a Fase 2 com a missão de orçamento. Ficam de fora:

- fechar negócio, aceitar o valor final, pagar ou passar dado de pagamento (nunca entra: é do Jean);
- atender quem procura o Jean (Fase 3) e prospectar clientes (Fase 4);
- mais de um número, ou um número de prospecção separado do de atendimento (entra com a Fase 3 ou 4);
- comandos fora da lista fechada (criar missão, aprovar lote, pausar missão, parar tudo, pedir parecer, mudar avisos,
  números que ela não responde; e as 2 leituras do Projeto, pelo workflow 18);
- o conector do GitHub no Projeto (DEC-019);
- o manual aprender sozinho com as conversas (ele só muda por correção do Jean, em PR);
- qualquer tela própria: a interface é a conversa no Projeto.

## Riscos aceitos pelo Jean

- Bloqueio do número, sem limite fixo de envio nem aquecimento (DEC-020).
- Multa pelo "Não me Ligue" do Procon-SP, que ela não consulta (DEC-024).
- A cópia depende do backup da VPS da Hostinger: se a VPS cai, caem juntos o n8n, a Evolution e o banco, sem o aviso
  de reserva; uma restauração volta ao dia da cópia e perde o que entrou depois, até um opt-out (DEC-067).
- Os segredos que o código lê em variáveis do servidor, que o código dos workflows consegue ler todas (DEC-050,
  DEC-058); o código só entra pelo git ou pela tela do n8n, que só o Jean usa.
- Os dados das conversas nos provedores de IA, sem pedido de retenção zero (DEC-063).
- O Projeto lê conteúdo de terceiro e tem comandos que enviam (a tríade letal, DEC-045): seguram as travas 24 a 27 e
  a aprovação de cada comando no app (DEC-066).
- O endereço do conector da leitura e os dos comandos são segredos de caminho: quem os tiver lê o estado e as
  conversas, ou dispara um comando sem o Projeto (DEC-066, Q-031).
- Quando os créditos de API do mês acabam, as chamadas ao Claude param; o que acontece com as conversas é a Q-030
  (DEC-055).
