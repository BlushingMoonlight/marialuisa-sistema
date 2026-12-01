# A Maria Luísa, em uma página

Quem ela é, o que faz, onde cada parte roda e o que funciona em cada fase. Para o Jean e para quem trabalha neste
repositório. As decisões estão em [decisoes.md](../decisoes.md); o passo a passo da missão de orçamento, em
[fluxo/orcamento.md](../fluxo/orcamento.md).

## Quem ela é

A agente secretária do Jean, **só para uso dele** (não é produto). Nome composto brasileiro, escolhido por ele. O Jean
fala com ela só por um Projeto "Maria Luísa" no app do Claude; ela fala com os outros pelo WhatsApp dela, com um tom
humano e natural, sem emojis, e **não nega ser IA** a quem perguntar a sério (DEC-007). Ela conversa sozinha, mas
**fechar, o valor final e o pagamento são sempre do Jean** (DEC-002).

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
- **Briefing:** ela pergunta o que falta (objetivo, público, preço ou faixa, prazo, tom, o que pode dizer dele, se ele
  quer aprovar antes, como quer ser avisado). Nada sai antes de fechar (DEC-004).
- **Pesquisa:** o mercado, quem procurar, os concorrentes e a abordagem, no Projeto (DEC-005).
- **Manual:** ela segue o manual do papel, que vem do git (DEC-006).
- **Execução:** as mensagens e as conversas, dentro das travas ([travas.md](../travas.md)).
- **Avisos:** do jeito que o Jean escolheu no briefing (DEC-009).
- **Parecer:** com quem vale seguir e por quê.
- **Decisão do Jean:** com quem seguir; se ela volta a falar (retomar) ou se a missão encerra.
- **Correção no manual:** o que o Jean corrigir vira um PR pequeno no manual.

## Onde cada parte roda

| Parte | Onde | O que faz |
| --- | --- | --- |
| As instruções, o briefing, a pesquisa funda, o parecer lido pelo Jean | Projeto "Maria Luísa" no Claude | Conversa com o Jean; lê o estado pelos conectores dela; manda os comandos da lista fechada |
| As conversas 24 h, os limites, os avisos na hora | n8n dela, no Dokploy | Manda e recebe as mensagens, aplica as travas, chama a IA das conversas (sem ferramentas) |
| O estado (missões, contatos, conversas, pareceres, a cópia dos manuais, os avisos) | Supabase, um projeto dela | Faz qualquer conversa nova no Projeto saber onde as coisas pararam (DEC-008) |
| O WhatsApp dela | Evolution, na VPS compartilhada | Um número e um chip só dela, com o token só da instância dela (DEC-011) |
| O resumo com horário | Relógio do n8n ou tarefa agendada do Claude | Manda o resumo na hora escolhida |
| O aviso de reserva | Resend | E-mail ao Jean quando o número dela cair |
| Os manuais e as regras | Este repositório | O git é a fonte; o banco tem só a cópia do Merge |

## O que funciona em cada fase

| Fase | O que funciona |
| --- | --- |
| 1. Papel | Esta estrutura: a visão, o fluxograma do orçamento, as travas e as questões |
| 2. Só o Projeto | Briefing, pesquisa, a lista de fornecedores e as mensagens prontas; **o Jean envia à mão**. Sem banco, sem n8n, sem número dela. Pronta depois de 2 ou 3 orçamentos reais |
| 3. Servidor mínimo | Um chip, um n8n, poucas tabelas, a lista fechada de comandos, os avisos e o parecer; até 15 contatos por missão. Só depois do piloto do Supabase no Boora |
| 4. Secretária | Atender quem procura o Jean |
| 5. Prospecção | Um papel por vez, cada um com finalidade e teste de LGPD próprios |

## O que não entra na versão 1

A versão 1 é a Fase 3 com a missão de orçamento. Ficam de fora:

- fechar negócio, aceitar valor, pagar ou passar dado de pagamento (nunca entra: é do Jean);
- atender quem procura o Jean (Fase 4) e prospectar clientes (Fase 5);
- áudio, ligação, foto e documento enviados por ela, e grupos de WhatsApp (proposta, Q-013);
- mais de um número, ou um número de prospecção separado do de atendimento (entra com a Fase 4 ou 5);
- comandos fora da lista fechada (criar missão, aprovar lote, pausar missão, parar tudo, pedir parecer);
- o manual aprender sozinho com as conversas (ele só muda por correção do Jean, em PR);
- qualquer tela própria: a interface é a conversa no Projeto.

## Questões abertas para o Jean

A personalidade (Q-001), o modelo de IA e o custo (Q-005), o Supabase grátis ou pago (Q-006), o chip (Q-011) e o que
entra ou não na versão 1 (Q-013). Todas
com sugestão em [questoes-abertas.md](../questoes-abertas.md).
