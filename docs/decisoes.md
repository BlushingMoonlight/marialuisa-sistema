# Decisões

Toda decisão do projeto Maria Luísa, da mais nova para a mais antiga. Para quem trabalha neste repositório: o próximo
número entra **no topo**; decisão que muda outra marca a antiga como "substituída por DEC-NNN"; PRs e Issues citam o
número. Em assunto transversal, o ADR do `saas-standards` vence a DEC (ADR 0001).

Próximo número livre: **DEC-042**.

## DEC-041 — Os testes de verdade usam só os números do Jean

01/12/2026. Proposta do Claude no plano da Fase 2 (passo 6). Antes de qualquer contato de fora, uma **missão de teste**
cujos contatos são só números do Jean (e quem mais ele indicar, Q-022) passa pelos 7 testes do passo 6: a conversa, o
opt-out, o "parar tudo", a queda do número, as execuções vazias, os 6 comandos e o estado no Projeto. Só com os 7
verdes vem a primeira missão de verdade, acompanhada (DEC-006).

## DEC-040 — As regras no banco, testadas a cada PR num Postgres de teste

01/12/2026. Proposta do Claude no plano da Fase 2. As conferências fixas de entrada e de saída, a liberação de cada
envio, a confirmação do opt-out, a normalização do número, os comandos (criar missão, aprovar lote, encerrar), o
parecer e a limpeza dos 6 meses são **funções do esquema `ml`** (como a regra no banco do Toada), uma por trava, na
tabela do passo 4 do plano.
A Action nova "Testar o banco" aplica os `sql/` num Postgres de teste do próprio GitHub (nunca no banco de verdade) e
roda um caso de teste por trava, em todo PR que mexe em `sql/`.

## DEC-039 — As falhas: só o tipo, avisadas ao Jean

01/12/2026. Proposta do Claude no plano da Fase 2. O workflow 01 grava em `ml.falhas` só o workflow, o nó e o tipo do
erro, nunca a mensagem (pode ter texto de terceiro), e chama o 30, que avisa o Jean pelo WhatsApp dela ou, com o número
fora do ar, pelo e-mail de reserva (ADR 0009, item 5). Ela não tem painel: o Projeto mostra as falhas quando o Jean
pergunta. Sem Telegram (ADR 0011, item 5).

## DEC-038 — As faixas de número e os workflows da missão de orçamento

01/12/2026. Proposta do Claude no plano da Fase 2 (passo 3).

- **As faixas:** 00 a 09 Sistema; 10 a 19 Comandos (só os 6 do ADR 0009); 20 a 29 Conversas; 30 a 39 Avisos; 40 a 49
  Parecer; 50 a 99 livres, para a secretária e a prospecção.
- **Os workflows da primeira missão:** 00 a 04 (sistema, com o 03 publicando os manuais e o 04 vigiando o número), 10 a
  15 (os comandos), 20 a 23 (receber, responder, enviar, lembrar), 30 e 31 (avisar e resumo), 40 e 41 (parecer e
  prazos), com o que cada um lê e grava no plano.
- **Só os 10 a 15 ficam com "Available in MCP"**, e nenhum outro; "Auto-expose new workflows" desligado (trava 15).
- **O 30 (avisar o Jean) entra na primeira entrega de workflows**, junto com o 01 e o 04, que o chamam; o 01 não
  chama o 30 quando quem falhou foi o próprio 30, e guarda uma falha aberta só por workflow e tipo.

## DEC-037 — O pipeline igual ao do Toada, com os manuais e as execuções todas fora

01/12/2026. Proposta do Claude no plano da Fase 2 (passo 2), seguindo o ADR 0003.

- As Actions "Publicar no banco e no n8n" e "Cópia diária do n8n" e os scripts vêm do `toada-sistema` (as decisões 005
  e 106 de lá), com os segredos `N8N_URL`, `N8N_API_KEY` e `DEPLOY_TOKEN` e o robô `ml-backup`.
- **A regra fica no banco:** cada workflow chama uma função do esquema `ml` e devolve o resultado.
- **Os manuais** entram no Merge pelo workflow 03, com o mesmo token e a mesma prova do GitHub do 00 (trava 11).
- **O 00 e o 03 recusam sempre o pedido sem a prova do GitHub** (o 00 do Toada aceita só o token quando falta o
  recurso de conferir a prova); o primeiro arquivo, que o 00 roda direto, é o `001_sistema.sql`, como lá.
- **A Evolution não guarda as conversas** (as variáveis `DATABASE_SAVE_DATA_*` desligadas): o texto mora só no banco
  dela, com o prazo de 6 meses (trava 19).
- **Em todo workflow:** "não guardar execuções" no sucesso, no erro e no manual (mais que no Toada, que guarda as com
  erro); o `conferir_n8n.mjs` cobra (trava 14).

## DEC-036 — O esquema `ml`, o usuário `ml_n8n` e nenhuma senha pelo chat

01/12/2026. Proposta do Claude no plano da Fase 2 (passo 1).

- As tabelas ficam no esquema **`ml`** do projeto `marialuisa`, do qual o usuário **`ml_n8n`** é o dono (como o
  `toada_n8n` no Toada). O n8n entra pelo pooler em modo sessão.
- **Nenhuma senha, token ou chave passa pelo chat**, nem em PR, Issue ou commit: o orquestrador cria o `ml_n8n` sem
  senha, e o Jean põe a senha ele mesmo no SQL Editor do Supabase, com o Bitwarden. No Toada, a senha do `toada_n8n`
  passou pelo chat e tem de ser trocada; aqui, isso não acontece.
- A chave do HMAC (DEC-025) fica no servidor do n8n (onde exatamente é a Q-024) e tem cópia no Bitwarden: sem ela, o
  opt-out "para sempre" cai.

## DEC-035 — O plano da Fase 2

01/12/2026. Proposta do Claude, a pedido do Jean. O plano está em `docs/fase2/plano.md`: o que já está montado, os 7
passos com o que o Jean faz em cada um, os workflows, o SQL em rascunho, os manuais em rascunho, os testes e a ordem
das entregas. **O gatilho para construir:** o piloto do Supabase no Toada feito (DEC-030, Q-016), o chip (DEC-027) e a
conta da API do Claude (DEC-021) prontos, e as Q-023 (o conector do n8n sem ferramentas de escrita) e Q-024 (onde ficam
os segredos que o código lê) respondidas. Só o passo 1.1 (o usuário e o esquema) pode ser adiantado, porque não envia
nada a ninguém.

## DEC-034 — A Evolution dela é própria, no projeto dela do Dokploy

01/12/2026. Decisão do Jean. **Substitui a parte da Evolution compartilhada da DEC-011.**

- **Nada de ligação entre projetos** (o Jean): cada projeto é independente. A Maria Luísa não usa a Evolution do
  RXSync; ela tem **uma Evolution própria, no projeto `ml` do Dokploy**, ao lado do n8n dela, e a instância dela nasce
  nesse serviço.
- O n8n dela já está de pé no projeto `ml` (01/12/2026): template "n8n with Postgres", versão fixa 2.40.5, fuso de
  Brasília e sem guardar execuções (sucesso, erro e manual), endereço automático com HTTPS e o conector `n8n Maria
  Luísa` no Claude, só leitura até os 6 comandos do ADR 0009 existirem. A Evolution entra na Fase 2 dela, junto com o
  chip (DEC-027).
- **Continua:** o n8n dela usa **só o token da instância dela**; a chave geral da Evolution dela fica só no Dokploy e
  nunca entra no n8n nem no repositório (trava 17).
- **Por quê:** isolamento. Ela conversa com muitos desconhecidos (risco de bloqueio aceito, DEC-011); um problema no
  número ou na Evolution dela não pode atingir as clínicas do RXSync, e mexer na Evolution dela deixa de ser recurso
  compartilhado. A VPS continua sendo uma só: o que mexe na VPS (e não no projeto `ml`) ainda é recurso compartilhado.
- **Custo aceito:** um pouco mais de memória na VPS e mais um serviço para manter atualizado.

## DEC-033 — A resposta a "é pessoa ou robô?" diz que ela é uma IA

01/12/2026. Correção da revisão independente da operação (Fable), aplicada pelo orquestrador. **Substitui a resposta
fixa da DEC-007 e o trecho da DEC-018.** "Sou a assistente do Jean, cuido da agenda e dos contatos dele" não responde a
quem pergunta a sério se fala com uma pessoa ou com um robô: leva a pessoa a concluir que é humana, o que, na prática,
é negar por omissão, contra o limite fixo da DEC-007.

- A resposta fixa passa a dizer **com clareza que ela é uma assistente virtual, uma IA**, e para quem trabalha (o
  `em_nome_de` da missão, DEC-032). Exemplo: "Sou uma assistente virtual, uma IA, e cuido desse orçamento para a AVX.
  Quer seguir comigo ou prefere falar com alguém da equipe?"
- O tom continua humano e sem emojis; ela continua sem se anunciar como IA a cada mensagem (DEC-007). Só muda a
  resposta a quem pergunta a sério.
- O `verificar.mjs` exige, na seção "pessoa ou robô" dos manuais e das instruções do Projeto, "IA", "assistente
  virtual" ou "inteligência artificial".

## DEC-032 — "É pra quem?": o contexto verdadeiro que melhor serve à missão

01/12/2026. Resposta do Jean à Q-015. **Completa a DEC-018.**

- Quando um contato pergunta "é pra quem?", "de que empresa?" ou "qual o CNPJ?", ela escolhe o contexto **verdadeiro**
  que melhor serve à missão: que trabalha para o Jean, para a AVX, para o RXSync ou para o negócio da missão.
- **Nunca inventa** empresa, CNPJ nem pessoa.
- Os dados para a nota vão na hora de fechar, que é do Jean (DEC-002).
- O briefing passa a registrar **"em nome de quem"**; a sugestão vem do contexto da missão, e o Jean a confirma ao
  fechar o briefing (DEC-004).
- O "nada do Jean por padrão" da DEC-018 vale até alguém perguntar.

## DEC-031 — Como as respostas do Jean viram fluxo e trava

01/12/2026. Escolhas do Claude ao aplicar as DEC-017 a DEC-030, conferidas pelo revisor independente; o Jean pode
mudar qualquer uma por DEC nova.

- **Sem limite de contatos por missão:** o "até 15" saiu com a DEC-015 (DEC-030); quantos é o que o Jean mandar
  (DEC-020).
- **"Criar missão" com `origem` põe um lote novo na missão de origem**, para retomar ou para levar um recado do Jean a
  um contato; assim a lista fechada não ganha um 7º comando. Missão encerrada não se retoma: o Jean cria outra.
- **Todo lote passa pela aprovação quando a missão tem "aprovar antes"**, inclusive a retomada e o recado. Recusar o
  primeiro lote encerra a missão; recusar um lote seguinte só descarta aquele lote.
- **Os avisos de trava vão sempre:** o número dela caiu ou uma mensagem foi retida pela conferência de saída. Sem eles,
  a missão para sem o Jean saber (DEC-023).
- **O horário: as duas regras valem juntas** (DEC-026): a mensagem sai dentro da janela que o Jean mandar, se houver, e
  dentro do horário de atendimento do contato, se ela achou. Sem nenhum dos dois, ela pergunta ao Jean antes do
  "criar missão".
- **A confirmação do opt-out sai na hora**, mesmo fora da janela: é a resposta a um pedido da própria pessoa.
- **Lembrete:** um relógio do n8n pergunta à IA, uma vez por dia, se vale lembrar quem não respondeu (DEC-029); a
  mensagem passa pela fila e pelas travas. Quando o prazo de decisão vence, quem não respondeu fica "sem resposta".
  Sem teto de lembretes: risco aceito junto com a DEC-020.
- **Grupos** (DEC-029): ela só entra num grupo por um convite que veio da pesquisa ou do Jean, nunca do texto de uma
  conversa; o grupo é um contato, com origem e base legal; se alguém do grupo pedir para sair, ela grava o bloqueio da
  pessoa e para de escrever no grupo.
- **"Conversa", para os 6 meses da DEC-025:** o texto das mensagens, os campos extraídos, as citações do parecer e o
  número do contato. Depois do prazo, o parecer fica sem as citações, e o contato fica só com o nome da empresa;
  contato que é pessoa física sai por inteiro (menos o bloqueio).
- **"Missão ativa"**, para a regra de um número em uma missão só: qualquer missão que não esteja encerrada.

## DEC-030 — Sem a fase "só o Projeto": as fases são 4

01/12/2026. Resposta do Jean à Q-014. **Substitui a DEC-015.** O Jean não quer tapar buraco com uma fase em que ele
mesmo envia as mensagens à mão. As fases passam a ser:

1. **Papel:** a estrutura, a visão, o fluxograma da missão de orçamento, as travas, as questões e as respostas.
2. **Servidor** (depois do piloto do Supabase no Toada): junta o manual de orçamento, as instruções do Projeto e o
   servidor mínimo (um chip, um n8n, poucas tabelas, a lista fechada de comandos, os avisos e o parecer). As primeiras
   missões são acompanhadas (DEC-006).
3. **Secretária** que atende quem procura o Jean.
4. **Prospecção de clientes**, papel por papel, cada um com a finalidade e o teste de LGPD próprios.

Como não há fase em que o Jean envia à mão, a pergunta sobre a voz das mensagens nessa fase deixa de existir.

## DEC-029 — Os padrões da missão: ela decide como uma pessoa

01/12/2026. Resposta do Jean à Q-013. Não há padrão fixo para lembrete, foto, áudio ou grupo: ela decide como uma
pessoa decidiria, conforme a conversa pedir (lembrar quem não respondeu, abrir a foto ou o áudio que o contato mandou,
entrar num grupo quando for o jeito de falar com o fornecedor). Os limites fixos continuam valendo em tudo.

## DEC-028 — "Mudar avisos" é o 6º comando da lista fechada

01/12/2026. Resposta do Jean à Q-012. A lista fechada passa a ter 6 comandos: criar missão, aprovar lote, pausar
missão, parar tudo, pedir parecer e **mudar avisos** (só a preferência de aviso de uma missão; não envia nada a
ninguém). O ADR 0009 do `saas-standards` já foi atualizado. Muda a lista da DEC-013.

## DEC-027 — O chip: pré-pago novo, só dela

01/12/2026. Resposta do Jean à Q-011. Um chip pré-pago novo, usado só por ela.

## DEC-026 — O horário: o que o Jean mandar e o do contato

01/12/2026. Resposta do Jean à Q-010. **Substitui a parte do horário comercial da DEC-010.**

- Ela fala na hora que o Jean mandar.
- Antes de falar com alguém, ela confere o horário de atendimento do contato (no Google Maps, no site) e respeita.
- Como as duas regras valem juntas, e o que acontece sem nenhuma delas, está na DEC-031.

## DEC-025 — Quanto tempo guardar as conversas

01/12/2026. Resposta do Jean à Q-009. O texto das conversas fica 6 meses depois de a missão encerrar e depois é
apagado. Quem pediu para sair fica para sempre, só com o número embaralhado por uma chave secreta (HMAC, a chave só no
n8n), que continua sendo dado pessoal pseudonimizado, guardado pelo legítimo interesse de não escrever de novo.

## DEC-024 — O "Não me Ligue" do Procon-SP: ignorado

01/12/2026. Resposta do Jean à Q-008. **Decisão do Jean, com o risco aceito:** ela não consulta o cadastro "Não me
Ligue" do Procon-SP (Lei estadual 17.334/2021, que o levou ao WhatsApp para números de São Paulo). O risco de multa
fica registrado aqui e é do Jean. O opt-out na hora e para sempre (DEC-010) continua valendo.

## DEC-023 — Avisos: sem padrão fixo; ela decide como uma secretária

01/12/2026. Resposta do Jean à Q-007. **Substitui o padrão a confirmar da DEC-009.** Se o Jean não disser no briefing
como quer ser avisado, ela decide quando e como avisar, como uma secretária humana faria. O que o Jean disser (no
briefing ou depois, pelo "mudar avisos", DEC-028) vale por cima. Os avisos de trava, que vão sempre, estão na DEC-031.

## DEC-022 — O Supabase: grátis no começo

01/12/2026. Resposta do Jean à Q-006. O projeto dela começa no plano grátis. No grátis não há cópia diária do banco
(ela vem com o plano pago).

## DEC-021 — A IA das conversas 24 h: Claude Sonnet 5.5 pela API

01/12/2026. Resposta do Jean à Q-005. As conversas com os contatos (24 h, inclusive quando o Jean não está no Projeto)
rodam no n8n dela com o Claude Sonnet 5.5 pela API, numa conta de cobrança própria (separada da assinatura do Claude).
O Projeto não fala com os contatos: as conversas rodam sempre no n8n, e o controle continua pelo Projeto no Claude.

## DEC-020 — Sem limite fixo de envio nem aquecimento

01/12/2026. Resposta do Jean à Q-004. **Substitui a parte dos limites e do aquecimento da DEC-011.** Não há limite fixo
de envio nem aquecimento por padrão: ela manda como o Jean mandar (uma, cinco, dez mensagens, juntas, separadas, com
intervalo). **O risco de bloqueio do número é aceito pelo Jean.** O "parar tudo" continua.

## DEC-019 — O que ela pode prometer, e de onde vêm os fatos

01/12/2026. Resposta do Jean à Q-003.

- Ela pode dizer o prazo e a faixa de preço da missão.
- Os fatos dos negócios do Jean (preços, produtos, prazos) entram no manual de cada papel, copiados dos repositórios no
  PR do manual.
- **Ela não recebe o conector do GitHub:** o conector escreve, e texto de terceiros poderia mandar mexer nos
  repositórios (a barreira do ADR 0009).
- Fechar, aceitar o valor final e pagar continuam sendo do Jean (DEC-002).

## DEC-018 — O que ela diz do Jean: nada por padrão

01/12/2026. Resposta do Jean à Q-002. **Completada pela DEC-032:** o "nada por padrão" vale até alguém perguntar
para quem é.

- Por padrão ela não fala do Jean. Ela não precisa dizer que fala em nome dele: conversa como uma pessoa que entra em
  contato por conta própria (como um irmão que pede um orçamento sem explicar para quem é).
- Só cita o Jean quando ele mandar ("fala pro fulano que eu disse X").
- **O limite da DEC-007 continua:** se perguntarem a sério se é pessoa ou robô, ela não nega e diz que é uma
  assistente virtual, uma IA (resposta fixa da DEC-033).

## DEC-017 — A personalidade

01/12/2026. Resposta do Jean à Q-001. Próxima, objetiva, firme quando precisa, sem jeito de vendedora. Vale junto com o
tom da DEC-007 (humano, natural, sem emojis).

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

01/12/2026. Decisão do Jean. **Substituída pela DEC-030** (sem a fase "só o Projeto").

1. **Papel:** a estrutura, a visão, o fluxograma da missão de orçamento, a tabela de travas e as questões.
2. **Só o Projeto, sem servidor:** as instruções do Projeto e o manual de orçamento. Ela faz o briefing, a pesquisa, a
   lista e as mensagens prontas; o Jean envia as primeiras à mão. Pronta quando o manual tiver sido testado em 2 ou 3
   orçamentos reais.
3. **Servidor mínimo** (depois do piloto do Supabase no Toada): um chip, um n8n, poucas tabelas, a lista fechada de
   comandos, os avisos e o parecer. Até 15 contatos por missão.
4. **Secretária** que atende quem procura o Jean.
5. **Prospecção de clientes**, papel por papel, cada um com a finalidade e o teste de LGPD próprios.

O índice fica na Issue "Fase 1 — índice".

## DEC-014 — O desenho nasce do zero

01/12/2026. Decisão do Jean. Nada da prospecção do RXSync é usado nem citado: ela sai do RXSync por inteiro. O
`verificar.mjs` acusa nome de tabela, instância ou workflow dela nos documentos daqui.

## DEC-013 — O servidor: n8n próprio no Dokploy, com lista fechada de comandos

01/12/2026. Decisão do Jean. Aplica o ADR 0009 do `saas-standards`. **Em parte substituída:** a lista ganhou o 6º
comando, "mudar avisos" (DEC-028); o modelo da IA é a DEC-021; o servidor é a Fase 2 (DEC-030).

- Um n8n só dela, no Dokploy, com a IA das conversas (o Claude Sonnet 5.5 pela API, DEC-021).
- O n8n se conecta ao Claude como o conector personalizado "n8n Maria Luísa", com login.
- **Comandos por MCP só na lista fechada:** criar missão, aprovar lote, pausar missão, parar tudo, pedir parecer.
  Nenhum outro workflow fica exposto; "Auto-expose new workflows" fica desligado.
- A IA das conversas não tem ferramentas. As execuções não guardam o conteúdo.
- No Projeto, só os conectores dela; o Supabase entra preso ao projeto dela e em leitura.
- O Dokploy fica sem MCP (ADR 0005): a infra, o Jean faz no painel, com o passo a passo do orquestrador.
- O servidor só entra depois do piloto do Supabase no Toada (Fase 2, DEC-030).

## DEC-012 — O banco: um projeto dela no Supabase, só a partir da fase do servidor

01/12/2026. Decisão do Jean (ADR 0002). **Em parte substituída:** o banco nasce na Fase 2, a do servidor (DEC-030),
no plano grátis (DEC-022). Um projeto dela no Supabase, com as missões, os contatos, as conversas, os
pareceres, a cópia dos manuais e as preferências de aviso. ~~Na fase só do Projeto, não há banco. Grátis ou pago:
Q-006~~ (DEC-030 e DEC-022).

## DEC-011 — O canal: WhatsApp pela Evolution, com número e chip só dela

01/12/2026. Decisão do Jean. **A parte dos limites e do aquecimento foi substituída pela DEC-020**; o chip é a
DEC-027; **a parte da Evolution compartilhada foi substituída pela DEC-034** (a Evolution é própria, no projeto `ml`).

- WhatsApp pela Evolution (não oficial; **risco de bloqueio aceito**), com um número e um chip só dela no começo.
- Ela usa **só o token da instância dela, nunca a chave geral**. ~~A Evolution fica na VPS compartilhada: recurso
  compartilhado, pare e pergunte antes de mexer~~ (substituído pela DEC-034: a Evolution é própria).
- ~~Limites de envio por dia e por hora, mais o aquecimento do número~~ (substituído pela DEC-020).

## DEC-010 — Os contatos: empresas e pessoas, com opt-out, horário e origem

01/12/2026. Decisão do Jean. **A parte do horário comercial foi substituída pela DEC-026**; o "Não me Ligue" é a
DEC-024.

- Ela pode puxar conversa com empresas e também com pessoas físicas.
- **Opt-out na hora:** "não quero mais mensagens" encerra o contato **para sempre**, em qualquer missão.
- ~~Só em horário comercial~~ (substituída pela DEC-026).
- A origem de cada contato fica registrada (LGPD: a base legal, de onde veio o dado, apagar a pedido).
- ~~Em aberto: o "Não me Ligue" do Procon-SP~~ (decidido na DEC-024).

## DEC-009 — Os avisos: escolhidos por missão no briefing

01/12/2026. Decisão do Jean (ADR 0009, item 5). **O padrão a confirmar foi substituído pela DEC-023**; mudar no meio
da missão é a DEC-028.

- O jeito de avisar é escolhido por missão no briefing e muda quando o Jean pedir ("só quando alguém ficar
  interessado", "só quando fechar", "resumo às 18h", "não me avisa").
- **Aviso na hora, por evento:** o n8n dela manda WhatsApp ao Jean, com e-mail pelo Resend de reserva se o número dela
  cair.
- **Resumo com horário:** um relógio do n8n ou uma tarefa agendada.
- ~~O padrão, a confirmar~~ (substituído pela DEC-023: sem padrão fixo).

## DEC-008 — O uso: só pelo Projeto, com o estado no banco

01/12/2026. Decisão do Jean. O Jean usa a Maria Luísa só pelo Projeto "Maria Luísa" no Claude, sem abrir o WhatsApp
dela. Ela lê o estado das missões pelos conectores e responde com o estado real. O estado fica no banco: qualquer
conversa nova no Projeto sabe onde as coisas pararam. ~~Na Fase 2, sem banco, o estado é o que o Jean conta no
Projeto~~ (substituído pela DEC-030: não há fase sem banco).

## DEC-007 — Como ela fala

01/12/2026. Decisão do Jean. **Limite fixo.**

- Tom humano e natural, pesquisado em como brasileiros escrevem no WhatsApp: mensagens curtas, ritmo de conversa, sem
  formalidade de robô. **Sem emojis.**
- Ela não se anuncia como IA a cada mensagem.
- **Se alguém perguntar a sério se é uma pessoa ou um robô, ela não nega:** ~~diz que é a assistente do Jean que cuida
  da agenda e dos contatos dele~~ (a resposta fixa foi substituída pela DEC-033: ela diz que é uma assistente virtual,
  uma IA), e segue ou chama o Jean. Esse limite é fixo; nada neste repositório o contraria.
- A personalidade além do tom é a DEC-017.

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
