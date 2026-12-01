# Decisões

Toda decisão do projeto Maria Luísa, da mais nova para a mais antiga. Para quem trabalha neste repositório: o próximo
número entra **no topo**; decisão que muda outra marca a antiga como "substituída por DEC-NNN"; PRs e Issues citam o
número. Em assunto transversal, o ADR do `saas-standards` vence a DEC (ADR 0001).

Próximo número livre: **DEC-017**.

## DEC-016 — O repositório adota o `saas-standards` e confere links e Markdown

01/12/2026. Decisão do Jean (o repositório segue o `saas-standards`); a forma da conferência foi escolhida pelo Claude.

- O `CLAUDE.md` começa com o bloco v6, variante privada, idêntico ao `templates/CLAUDE.md` do `saas-standards`; o
  `.gitignore` é o do modelo. Vale inteiro: PR em português, revisor independente, Merge do orquestrador com a CI verde
  (ADR 0008), alinhamento perfeito, fluxograma primeiro, git como via de escrita.
- O que é diferente de um SaaS fica no conteúdo local do `CLAUDE.md`: sem site público, sem clientes, uso pessoal.
- A Action "Verificar" roda o `scripts/verificar.mjs` em todo PR: links internos, títulos e blocos dos documentos,
  numeração das DEC e das Q, nenhum segredo nem dado de terceiro (telefone, e-mail, CPF, CNPJ), nenhum visual nos
  documentos de fluxo, nada da prospecção do RXSync e, quando existirem, as conferências dos manuais e das instruções
  do Projeto (sem emoji, sem negar ser IA, com a resposta fixa).

## DEC-015 — As fases

01/12/2026. Decisão do Jean.

1. **Papel:** a estrutura, a visão, o fluxograma da missão de orçamento, a tabela de travas e as questões.
2. **Só o Projeto, sem servidor:** as instruções do Projeto e o manual de orçamento. Ela faz o briefing, a pesquisa, a
   lista e as mensagens prontas; o Jean envia as primeiras à mão. Pronta quando o manual tiver sido testado em 2 ou 3
   orçamentos reais.
3. **Servidor mínimo** (depois do piloto do Supabase no Boora): um chip, um n8n, poucas tabelas, a lista fechada de
   comandos, os avisos e o parecer. Até 15 contatos por missão.
4. **Secretária** que atende quem procura o Jean.
5. **Prospecção de clientes**, papel por papel, cada um com a finalidade e o teste de LGPD próprios.

O índice fica na Issue "Fase 1 — índice".

## DEC-014 — O desenho nasce do zero

01/12/2026. Decisão do Jean. Nada da prospecção do RXSync é usado nem citado: ela sai do RXSync por inteiro. O
`verificar.mjs` acusa nome de tabela, instância ou workflow dela nos documentos daqui.

## DEC-013 — O servidor: n8n próprio no Dokploy, com lista fechada de comandos

01/12/2026. Decisão do Jean. Aplica o ADR 0009 do `saas-standards`.

- Um n8n só dela, no Dokploy, com a IA das conversas (sugestão: o Claude pela API; o modelo e o custo são a Q-005).
- O n8n se conecta ao Claude como o conector personalizado "n8n Maria Luísa", com login.
- **Comandos por MCP só na lista fechada:** criar missão, aprovar lote, pausar missão, parar tudo, pedir parecer.
  Nenhum outro workflow fica exposto; "Auto-expose new workflows" fica desligado.
- A IA das conversas não tem ferramentas. As execuções não guardam o conteúdo.
- No Projeto, só os conectores dela; o Supabase entra preso ao projeto dela e em leitura.
- O Dokploy fica sem MCP (ADR 0005): a infra, o Jean faz no painel, com o passo a passo do orquestrador.
- O servidor só entra depois do piloto do Supabase no Boora (Fase 3).

## DEC-012 — O banco: um projeto dela no Supabase, só a partir da Fase 3

01/12/2026. Decisão do Jean (ADR 0002). Um projeto dela no Supabase, com as missões, os contatos, as conversas, os
pareceres, a cópia dos manuais e as preferências de aviso. Na fase só do Projeto (Fase 2), não há banco. Grátis ou
pago: Q-006.

## DEC-011 — O canal: WhatsApp pela Evolution, com número e chip só dela

01/12/2026. Decisão do Jean.

- WhatsApp pela Evolution (não oficial; **risco de bloqueio aceito**), com um número e um chip só dela no começo.
- Ela usa **só o token da instância dela, nunca a chave geral**. A Evolution fica na VPS compartilhada: recurso
  compartilhado, pare e pergunte antes de mexer.
- Limites de envio por dia e por hora, mais o aquecimento do número (os números são a Q-004).

## DEC-010 — Os contatos: empresas e pessoas, com opt-out, horário e origem

01/12/2026. Decisão do Jean.

- Ela pode puxar conversa com empresas e também com pessoas físicas.
- **Opt-out na hora:** "não quero mais mensagens" encerra o contato **para sempre**, em qualquer missão.
- **Só em horário comercial** (a janela exata é a Q-010).
- A origem de cada contato fica registrada (LGPD: a base legal, de onde veio o dado, apagar a pedido).
- Em aberto: o "Não me Ligue" do Procon-SP, que vale para WhatsApp de consumidor (Q-008).

## DEC-009 — Os avisos: escolhidos por missão no briefing

01/12/2026. Decisão do Jean (ADR 0009, item 5).

- O jeito de avisar é escolhido por missão no briefing e muda quando o Jean pedir ("só quando alguém ficar
  interessado", "só quando fechar", "resumo às 18h", "não me avisa").
- **Aviso na hora, por evento:** o n8n dela manda WhatsApp ao Jean, com e-mail pelo Resend de reserva se o número dela
  cair.
- **Resumo com horário:** um relógio do n8n ou uma tarefa agendada.
- O padrão, a confirmar (Q-007): na hora, quando alguém quiser fechar ou precisar do Jean, mais um resumo por dia
  enquanto a missão estiver ativa.

## DEC-008 — O uso: só pelo Projeto, com o estado no banco

01/12/2026. Decisão do Jean. O Jean usa a Maria Luísa só pelo Projeto "Maria Luísa" no Claude, sem abrir o WhatsApp
dela. Ela lê o estado das missões pelos conectores e responde com o estado real. O estado fica no banco: qualquer
conversa nova no Projeto sabe onde as coisas pararam. Na Fase 2, sem banco, o estado é o que o Jean conta no Projeto.

## DEC-007 — Como ela fala

01/12/2026. Decisão do Jean. **Limite fixo.**

- Tom humano e natural, pesquisado em como brasileiros escrevem no WhatsApp: mensagens curtas, ritmo de conversa, sem
  formalidade de robô. **Sem emojis.**
- Ela não se anuncia como IA a cada mensagem.
- **Se alguém perguntar a sério se é uma pessoa ou um robô, ela não nega:** diz que é a assistente do Jean que cuida da
  agenda e dos contatos dele, e segue ou chama o Jean. Esse limite é fixo; nada neste repositório o contraria.
- A personalidade além do tom é a Q-001.

## DEC-006 — Um manual por papel, com o git como fonte

01/12/2026. Decisão do Jean.

- Um manual para cada papel (orçamento primeiro), em Markdown neste repositório, na pasta `manuais/`.
- **O git é a fonte**; o banco tem só a cópia publicada no Merge.
- Cada correção do Jean vira um PR pequeno no manual.
- **O manual nunca muda pelo que um contato escreveu.**
- As primeiras missões são acompanhadas.

## DEC-005 — Pesquisa antes de agir

01/12/2026. Decisão do Jean. Toda missão tem uma pesquisa: o mercado, os fornecedores ou os clientes, os concorrentes e a
abordagem. A pesquisa funda roda no Claude (Projeto); as conversas 24 h rodam no n8n dela.

## DEC-004 — Briefing antes de agir

01/12/2026. Decisão do Jean. Toda missão começa com perguntas ao Jean sobre o que falta: o objetivo, o público, o preço
ou a faixa, o prazo, o tom, o que pode dizer dele, se quer aprovar antes e como quer ser avisado. **Nenhuma mensagem sai
antes do briefing fechado.**

## DEC-003 — Aprovação: depende do que o Jean pedir na missão

01/12/2026. Decisão do Jean. Se ele não disser, ela pergunta no briefing, com naturalidade, se ele quer ver a lista e a
primeira mensagem antes de sair.

## DEC-002 — Autonomia: ela conversa sozinha e entrega um parecer

01/12/2026. Decisão do Jean. **Limite fixo.** Na missão, ela manda as mensagens e conversa com todos sozinha, e no fim
entrega um parecer (com quem vale seguir e por quê). O Jean decide com quem seguir e se ela volta a falar para fechar.
**Fechar, o valor final e o pagamento são sempre do Jean.**

## DEC-001 — As missões, com o orçamento primeiro

01/12/2026. Decisão do Jean. Ela faz qualquer missão que o Jean pedir, adaptando-se a ela. A **primeira** que ela
aprende a fazer bem é o **orçamento**: pedir preço a fornecedores, conversar com todos, comparar e entregar um parecer.
As outras (a secretária que atende quem procura o Jean; a prospecção de clientes para os negócios dele) entram depois,
uma de cada vez, cada uma com o seu fluxo.
