# Questões abertas

O que falta o Jean decidir, juntado de todos os documentos. Para o Jean ler no iPad e para quem trabalha neste
repositório saber o que ainda não está decidido.

Como funciona:

- cada questão tem um número (`Q-NNN`), os documentos de onde veio e uma sugestão;
- quando o Jean responde, a resposta vira uma decisão (`DEC-NNN` em [decisoes.md](decisoes.md)) e a questão passa para
  "Respondidas", no mesmo PR;
- o índice das fases é a Issue "Fase 1 — índice".

Próximo número livre: **Q-055**.

## Em aberto

As questões do desenho da prospecção e da secretária (DEC-091), de 02/12/2026. Cada uma vem de
[fluxo/prospeccao.md](fluxo/prospeccao.md) ou de [fluxo/secretaria.md](fluxo/secretaria.md) e traz uma sugestão. As
fontes, com a data, estão no fim.

**A prospecção**

### Q-041 — De onde vêm os prospects?

O Projeto precisa de uma lista de empresas com o telefone público. Opções,
consultadas em 02/12/2026:

- **a API de lugares do Google** (Places API, a busca por texto): os dados oficiais do Google Maps (o nome, o
  telefone, o site, o endereço, o horário). Na tabela de preços do Google, a busca por texto com o telefone e o site
  (o nível "Enterprise") tem 1.000 chamadas grátis por mês e custa US$ 35 por mil depois; cada chamada traz até 20
  empresas. Uma missão de 40 empresas cabe com folga no grátis. Pede uma conta no Google Cloud com cartão;
- **a SerpAPI**: o mesmo Google Maps, raspado da página. Na página de preços dela, 250 buscas grátis por mês, US$ 25
  por mês para mil e US$ 75 para cinco mil. Mais simples de começar, mas depende de raspar o Google, o que os termos
  do Google não permitem;
- **a busca na web do próprio Projeto** (a do app do Claude): sem custo nem chave, mas sem uma lista estruturada, com
  telefone faltando e mais trabalho do Jean para conferir.

**Sugestão:** a API de lugares do Google, numa **ferramenta nova só de leitura** ("Buscar empresas") no conector da
leitura do Projeto (o workflow 18), que não grava nada; ela muda o item 3 do ADR 0009, pelo orquestrador. A chave fica
numa credencial do n8n, com um teto de gasto no Google Cloud. Dois cuidados: os termos da Google Maps Platform permitem
guardar o identificador do lugar e limitam guardar o resto do conteúdo, então a construção confere os termos antes de
gravar o nome e o telefone no banco; e muitos telefones do Google Maps são fixos, então o servidor confere se o número
tem WhatsApp antes de mandar.

### Q-042 — Só empresas, ou pessoas físicas também?

**Sugestão:** só quem anuncia o serviço publicamente: a
empresa, ou o profissional liberal que publicou o telefone para ser procurado pelo trabalho (muitos arquitetos, por
exemplo, são pessoa física ou MEI). O telefone do profissional liberal é dado pessoal: vale o legítimo interesse, com a
saída na primeira mensagem. Nunca o celular pessoal achado fora disso.

### Q-043 — O limite por dia e o ritmo

As fontes (quase todas de fornecedores, e em desacordo entre si) dizem que a
mensagem a frio de um número novo é o que mais leva ao bloqueio, e falam em começar com 20 a 50 por dia, subindo
devagar. **Sugestão:** 15 mensagens a frio por dia na primeira semana, mais 10 por semana sem sinal ruim, teto de 50;
de 4 a 9 minutos (ao acaso) entre duas; só em dia útil, das 9h às 17h e no horário da empresa; pausa automática com
3 pedidos de saída no mesmo dia, com o número caído ou com o aviso de bloqueio do WhatsApp. As respostas não contam.
**O risco, com clareza:** os termos e as diretrizes do WhatsApp proíbem mensagem em massa e automática, e a Evolution
não é um cliente oficial; o limite diminui a chance, mas não a zera, e o bloqueio pode ser definitivo.

### Q-044 — Um número ou dois?

**Sugestão:** começar com o mesmo número e o limite baixo; se a prospecção crescer, um
segundo número da BR DID, só para ela, num segundo celular, para um bloqueio não levar o orçamento e a secretária.
Com um número só, um bloqueio definitivo leva as três missões juntas.

### Q-045 — Como ela se apresenta na mensagem a frio?

**Sugestão:** o nome dela e o negócio ("Sou a Maria Luísa, da
AVX"), por que escolheu aquela empresa, a oferta em uma frase e a saída ("se não quiser receber mais, é só me
dizer"). Ela não se anuncia como IA na primeira mensagem e nunca nega ser IA (DEC-033).

### Q-046 — "Não tenho interesse"

**Sugestão:** não é a palavra de saída: ela agradece, encerra o contato naquela
missão, sem lembrete, e o número não volta numa prospecção do mesmo negócio por 6 meses. "Pare" e "não quero mais
mensagens" continuam bloqueando para sempre.

### Q-047 — O que vira lead, e o que ela faz com ele?

**Sugestão:** é lead quem pede proposta, preço, reunião ou
visita, ou diz que tem a necessidade; o briefing pode mudar o critério. Ela pergunta o melhor horário e o jeito de
falar, avisa o Jean na hora com um resumo, e quem segue é ele; ela não marca reunião pelo Jean até a agenda da
secretária existir.

### Q-048 — O "Não me Ligue" na prospecção

A DEC-024 deixou a consulta de lado para o orçamento. **Sugestão:** manter
(ela não consulta), com o risco escrito maior na prospecção, e reduzido pela Q-042 (só empresas).

**A secretária**

### Q-049 — Quem cai na secretária?

**Sugestão:** quem escreve para o número dela e não é contato de uma missão aberta
(hoje, essa pessoa não recebe resposta). O Jean passa a dar o número dela como o da secretária dele. O contato da
secretária fica ativo só por 7 dias depois da última mensagem, para o número poder entrar num orçamento ou numa
prospecção depois (um número só pode estar numa missão ativa de cada vez).

### Q-050 — Qual agenda, e o que ela pode fazer nela?

**Sugestão:** a agenda do Google do Jean (se for outra, diga qual), com duas permissões separadas: uma que só lê livre e
ocupado da agenda principal e outra que só mexe numa agenda "Maria Luísa" criada por ela na conta dele, que ele vê
junto com a dele. Assim, nem a credencial lê os compromissos dele. Ela propõe até 3 horários; a marcação fica pendente
por 24 horas e só entra com a confirmação do Jean, com um código de 15 minutos, como as ordens do WhatsApp. Confirmar a
marcação é um comando novo, que muda a lista fechada do ADR 0009, pelo orquestrador.

### Q-051 — O comando de lembrete

Lembrar o Jean é um comando novo, que muda a lista fechada do ADR 0009.
**Sugestão:** "lembrete" (o texto, o dia e a hora), pelo Projeto e pelo WhatsApp dele, avisado no WhatsApp dele na
hora; pelo WhatsApp, roda na hora (só manda para ele).

### Q-052 — Os contatos do Jean

**Sugestão:** começar sem lista (quem escreve se apresenta e ela anota no recado); se o
Jean quiser uma lista de quem é quem, o nome, a relação e o que ela pode dizer, ligados ao número embaralhado,
mudados só por ele.

### Q-054 — O recado no aviso

Os avisos não levam texto de conversa (DEC-078). **Sugestão:** o recado leva o nome que a
pessoa deu, o assunto e a urgência, num resumo de até 200 letras escrito pela IA e marcado como recado de terceiro; o
texto inteiro fica na "Ler conversa". O recado urgente avisa na hora, mesmo com "só no resumo".

**As três missões**

### Q-053 — Como a sugestão aprovada vira PR?

O Projeto não tem o conector do GitHub (DEC-019). **Sugestão:** o Projeto
escreve as sugestões aprovadas num texto pronto; o Jean o manda ao orquestrador, que abre a sessão do Claude Code
para o PR no manual.

## Respondidas

- Q-001 → DEC-017 (a personalidade)
- Q-002 → DEC-018 (o que ela diz do Jean)
- Q-003 → DEC-019 (o que ela pode prometer)
- Q-004 → DEC-020 (sem limite fixo de envio)
- Q-005 → DEC-021 (a IA das conversas)
- Q-006 → DEC-022 (o Supabase; substituída pela DEC-067, a cópia da VPS)
- Q-007 → DEC-023 (os avisos)
- Q-008 → DEC-024 (o "Não me Ligue")
- Q-009 → DEC-025 (quanto tempo guardar)
- Q-010 → DEC-026 (o horário)
- Q-011 → DEC-027 (o chip; substituída pela DEC-074, o número da BR DID)
- Q-012 → DEC-028 (o 6º comando)
- Q-013 → DEC-029 (os padrões da missão)
- Q-014 → DEC-030 (as fases)
- Q-015 → DEC-032 ("é pra quem?")
- Q-016 → DEC-042 (o gatilho: o primeiro SQL do Toada; substituída pela DEC-065)
- Q-017 → DEC-043 (o Projeto lê pelo Supabase só de leitura; substituída pela DEC-066)
- Q-018 → DEC-044 (os conectores no Projeto)
- Q-019 → DEC-046 (o e-mail de reserva)
- Q-020 → DEC-047 (o segredo do webhook)
- Q-021 → DEC-048 (a Evolution v2.3.8)
- Q-022 → DEC-049 (os testes com o segundo número do Jean)
- Q-023 → DEC-044 (as ferramentas de escrita liberadas)
- Q-024 → DEC-050 (os segredos em variáveis do Dokploy)
- Q-025 → DEC-051 (a OpenAI no n8n; depois, a DEC-055 deixou a OpenAI só no áudio, e a DEC-069 a fez reserva)
- Q-026 → DEC-062 (a chave do Resend pelo chat, uma vez)
- Q-027 → DEC-063 (sem retenção zero nem registro extra)
- Q-028 → DEC-058 (os segredos seguem nas variáveis, com o risco de antes)
- Q-029 → DEC-057 (as ferramentas de escrita desligadas)
- Q-030 → DEC-069 (a OpenAI de reserva quando os créditos do Claude acabam)
- Q-031 → DEC-071 (os comandos seguem pelo Webhook, com o endereço como segredo)
- Q-032 → DEC-072 (um repositório público novo, sem histórico)
- Q-033 → DEC-072 (MIT e CC BY 4.0)
- Q-034 → DEC-072 (o nome "Maria Luísa" como exemplo)
- Q-035 → DEC-072 (só o resumo das decisões de desenho)
- Q-036 → DEC-072 (abrir depois da primeira missão testada)
- Q-037 → DEC-072 (Issues e PRs de fora, revisados)
- Q-038 → DEC-073 (construir tudo já, em dois PRs, com o número conectado no fim)
- Q-039 → DEC-076 (o número da BR DID não recebe SMS: o caminho próprio da BR DID para o WhatsApp)
- Q-040 → DEC-077 (o WhatsApp dela num celular antigo do Jean)

## Fontes

- A agenda (Q-050), consultada em 02/12/2026: [as permissões da API da agenda do Google](https://developers.google.com/workspace/calendar/api/auth)
  (a de só ler livre e ocupado das agendas da própria conta; e a de criar agendas secundárias e mexer só nos eventos
  delas).
- O WhatsApp e a mensagem automática (Q-043, Q-044), consultados em 02/12/2026: [as diretrizes de mensagens do
  WhatsApp](https://www.whatsapp.com/legal/messaging-guidelines) (proíbem a mensagem em massa e a automática) e [os
  termos de uso para empresas](https://www.whatsapp.com/legal/business-terms).
- Os termos da Google Maps Platform sobre guardar o conteúdo (Q-041), consultados em 02/12/2026: [os termos
  específicos do serviço](https://cloud.google.com/maps-platform/terms/maps-service-terms) (o identificador do lugar
  pode ser guardado; o resto, com limites, conferidos na construção).

- A busca de prospects (Q-041), consultada em 02/12/2026: [os preços da SerpAPI](https://serpapi.com/pricing) e [os
  planos de volume](https://serpapi.com/high-volume); [o uso e os preços da API de lugares do
  Google](https://developers.google.com/maps/documentation/places/web-service/usage-and-billing) e [a tabela de preços
  da Google Maps Platform](https://developers.google.com/maps/billing-and-pricing/pricing) (desde março de 2025, um
  limite grátis por mês para cada nível, no lugar do crédito de US$ 200). A construção confere os preços e o nível que
  traz o telefone antes de usar.
- O bloqueio de número por mensagem a frio (Q-043), consultado em 02/12/2026, quase tudo de fornecedores, com números em
  desacordo: [Whapi, como evitar o bloqueio](https://whapi.cloud/blog/how-to-avoid-whatsapp-ban-2026); [Whapi, aquecer
  o número](https://whapi.cloud/blog/how-to-warm-up-whatsapp-number-real-inbound-conversations); [Green API, dicas
  contra o bloqueio](https://green-api.com/articles/en/blog/these-tips-will-help-you-avoid-bans-in-whatsapp-and-telegram/).
- A LGPD na prospecção entre empresas (Q-042, Q-045), consultada em 02/12/2026, de fontes não oficiais: [Social Hub, é
  legal prospectar pelo CNPJ?](https://www.socialhub.pro/blog/e-legal-prospectar-cnpj-lgpd/); [Migalhas, vendas por
  WhatsApp e a LGPD](https://www.migalhas.com.br/depeso/411038/vendas-por-whatsapp-no-contexto-da-lgpd). A base legal
  é o legítimo interesse (LGPD, art. 7º, IX), com transparência e saída; o guia de legítimo interesse da ANPD é a
  referência oficial, a conferir pelo Jean (tarefa jurídica dele).

- O número virtual e a verificação do WhatsApp (DEC-074), consultados em 01/12/2026: [Sinch, WhatsApp Business com
  número fixo](https://sinch.com/blog/whatsapp-business-using-landline/) (o "Call me" quando o SMS não chega);
  [Trengo, WhatsApp Business com número fixo](https://trengo.com/blog/whatsapp-business-landline); [a página dos
  números do WhatsApp Business Platform, da Meta](https://developers.facebook.com/documentation/business-messaging/whatsapp/business-phone-numbers/phone-numbers/)
  (verificação por SMS ou ligação; sem desvio de chamada nem URA); [Wati, número virtual para WhatsApp
  Business](https://www.wati.io/pt-br/blog/virtual-number-for-whatsapp-business-setup/) (número fixo e 0800 pela
  ligação). As fontes são quase todas de fornecedores: o que vale para o número da BR DID é conferido na Q-039.

- Injeção de instruções (DEC-045), consultadas em 01/12/2026: [OWASP, LLM Prompt Injection Prevention Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/LLM_Prompt_Injection_Prevention_Cheat_Sheet.html);
  [OWASP, AI Agent Security Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/AI_Agent_Security_Cheat_Sheet.html);
  [Simon Willison, The lethal trifecta for AI agents (16/06/2025)](https://simonwillison.net/2025/Jun/16/the-lethal-trifecta/);
  [Beurer-Kellner e outros, Design Patterns for Securing LLM Agents against Prompt Injections (arXiv 2506.08837)](https://arxiv.org/abs/2506.08837).
- A Evolution (DEC-048), consultada em 01/12/2026: [as versões no GitHub](https://github.com/evolution-foundation/evolution-api/releases).
- Os modelos (DEC-056), consultados em 01/12/2026: [a página de modelos da Anthropic](https://platform.claude.com/docs/en/about-claude/models/overview),
  [os preços da OpenAI](https://developers.openai.com/api/docs/pricing) e [os planos do Claude](https://claude.com/pricing) (os créditos de API do Max).

- Lei 17.334/2021 e o "Não me Ligue" com WhatsApp e SMS (DEC-024): [Teletime, 12/03/2021](https://teletime.com.br/12/03/2021/lei-estadual-inclui-sms-e-whatsapp-em-cadastro-nao-me-ligue-do-procon-sp/)
  e [Canaltech](https://canaltech.com.br/legislacao/procon-sp-amplia-lei-e-proibe-telemarketing-por-sms-ou-whatsapp-180681/),
  consultados em 01/12/2026.
