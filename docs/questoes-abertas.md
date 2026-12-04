# Questões abertas

O que falta o Jean decidir, juntado de todos os documentos. Para o Jean ler no iPad e para quem trabalha neste
repositório saber o que ainda não está decidido.

Como funciona:

- cada questão tem um número (`Q-NNN`), os documentos de onde veio e uma sugestão;
- quando o Jean responde, a resposta vira uma decisão (`DEC-NNN` em [decisoes.md](decisoes.md)) e a questão passa para
  "Respondidas", no mesmo PR;
- o índice das fases é a Issue "Fase 1 — índice".

Próximo número livre: **Q-131**.

## Em aberto

### Q-113 — A Pesquisadora lê a página do site da empresa?

De `docs/fluxo/empresa.md` (seção 3) e da DEC-240. O plano diz "só o Google Maps" (DEC-224), e o manual da Pesquisadora
dizia "e nas páginas da própria empresa". Hoje ela lê só o que a empresa publicou no lugar dela no Maps (o site entra
como link, sem ser aberto). Ler a página do site daria mais fatos, mas traz texto de fora maior, com nome de pessoa
(o médico, o arquiteto) e às vezes depoimento de paciente ou cliente, que o código teria de tirar.
**Sugestão:** não, por enquanto; rever depois das 4 primeiras semanas do "bora trabalhar", se as fichas saírem vazias
demais.

### Q-114 — Na RXSync, o interessado quente espera o Jean ou recebe o link na hora?

De `docs/fluxo/empresa.md` (seções 4 e 6) e da DEC-241. A DEC-212 manda o interessado quente ao Jean na hora, com o
contato pausado até ele responder; a DEC-131 deixa a Maria mandar o link oficial da RXSync com o preço público. Hoje
vale a DEC-212: quem diz "quero contratar" numa missão da empresa espera o Jean liberar ("libera a escalada 4, manda o
link"). Mandar o link na hora fecharia mais rápido, mas tira o Jean do primeiro contato com quem quer comprar.
**Sugestão:** esperar o Jean, por enquanto; rever depois das 4 primeiras semanas do "bora trabalhar", pelo tempo que
os contatos ficaram pausados.

### Q-115 — O número fora do ar conta como o "número bloqueado" do freio?

De `docs/fluxo/empresa.md` (seção 7) e da DEC-242. A DEC-211 para a frente com "qualquer aviso de número bloqueado". A
Evolution diz se o número está conectado, não se o WhatsApp o bloqueou; uma queda de conexão (o celular sem bateria, um
reinício) parece igual. Hoje o número fora do ar com a cerca ligada freia todas as frentes, e o Jean solta cada uma.
**Sugestão:** manter assim, que erra para o lado seguro; se as quedas sem bloqueio forem frequentes, soltar sozinho
quando o número voltar em até 10 minutos.

### Q-116 — O link da RXSync diz de que frente veio a clínica?

De `docs/fluxo/empresa.md` (seção 8) e da DEC-243. Hoje a Maria manda o link oficial de contratar, igual para todos, e
a clínica cadastrada conta para a frente quando o Jean marca a etapa no CRM. Um link marcado por frente contaria
sozinho, mas mexe no site e no sistema da RXSync, que são de outro projeto (um PR em cada repositório, com a ordem do
Merge).
**Sugestão:** não, por enquanto; rever depois das 4 primeiras semanas do "bora trabalhar", se o Jean esquecer de
marcar o CRM.

### Q-117 — A AVX também ganha o chat da Maria no site?

De `docs/planos/maria-funcionaria.md` (seção 12) e da DEC-246. A favor: quem visita fora do horário recebe resposta na hora, e o formulário vira conversa. Contra: o público de alto padrão gosta menos de robô (estudo da NHH, dezembro de 2025), a AVX vende consultoria e a marca não usa WhatsApp no site.
**Sugestão:** não agora; o formulário com a caixa de consentimento avisa a Maria e ela chama; rever em 3 meses pelo número de formulários fora do horário.

### Q-118 — A prospecção a frio sai do mesmo número do atendimento?

De `docs/planos/maria-funcionaria.md` (seção 12) e da DEC-246. Um número só para tudo (DEC-246): a prospecção a frio é o que mais arrisca o bloqueio, e o bloqueio derruba o atendimento de todas as marcas.
**Sugestão:** sim, como decidido, com o freio por dano (trava 61) parando a prospecção antes de chegar perto do limite, e o atendimento continuando.

### Q-119 — A mesma pessoa em duas marcas

De `docs/planos/maria-funcionaria.md` (seção 12) e da DEC-246. No WhatsApp ela vê uma conversa só com a Maria; no banco dela são dois contatos, sem histórico cruzado.
**Sugestão:** a conversa fica com a marca que falou por último; se as duas estiverem abertas, ela pergunta de qual assunto a pessoa está falando.

### Q-120 — Quem dá o Merge na resposta oficial?

De `docs/planos/maria-funcionaria.md` (seção 12) e da DEC-246. A resposta "para todos" do Jean vira um PR automático no arquivo padrão do negócio.
**Sugestão:** o orquestrador, como em todo PR, com a CI verde; o Jean não faz nada além de responder no WhatsApp.

### Q-121 — A retomada precisa da caixa de consentimento marcada?

De `docs/planos/maria-funcionaria.md` (seção 12) e da DEC-246. A retomada chama até 3 vezes quem parou o cadastro no meio.
**Sugestão:** sim; sem a caixa, só o aviso ao Jean.

### Q-122 — Por quanto tempo guardar o cadastro parado no RXSync?

De `docs/planos/maria-funcionaria.md` (seção 12) e da DEC-246. Hoje o cadastro "Lead sem aceite" nunca é apagado, e a Política de lá não diz prazo.
**Sugestão:** 12 meses depois do último contato; na Maria, os 6 meses de sempre.

### Q-123 — A AVX pode escrever a palavra WhatsApp na caixa de consentimento e na Política?

De `docs/planos/maria-funcionaria.md` (seção 12) e da DEC-246. O `verificar_site.mjs` da AVX barra a palavra em todo o HTML ("WhatsApp nunca no site").
**Sugestão:** sim, só nesses dois lugares; nunca link nem número.

### Q-124 — O texto sobre a agenda duplicada

De `docs/planos/maria-funcionaria.md` (seção 12) e da DEC-246. A linguagem do CFM proíbe absolutos; a revisão da fila do orquestrador suavizou o texto.
**Sugestão:** "com a agenda conectada, a assistente só oferece horário livre, e a recepção acompanha e continua marcando", sem "nunca" nem "garante".

### Q-125 — O que é o "Scambal"?

De `docs/planos/maria-funcionaria.md` (seção 12) e da DEC-246. Não aparece em nenhum repositório, branch ou commit.
**Sugestão:** se for o Chatwoot, ele já está no plano; se for outro serviço, entra no PR que tirar o chat.

### Q-126 — O acento faltando: onde e quanto

De `docs/planos/maria-funcionaria.md` (seção 12) e da DEC-246. A escrita mais humana pede às vezes um acento faltando; a DEC-127 pedia português certo.
**Sugestão:** só em "nao", "voce", "ta" e "ja", em até 1 de cada 5 mensagens, nunca no registro formal nem perto de nome, preço, link, data ou hora.

### Q-127 — A hora dos resumos e os resumos de hoje

De `docs/planos/maria-funcionaria.md` (seção 12) e da DEC-246. O resumo do dia e o da semana são novos; hoje há o resumo por missão (workflow 31) e o relatório do dia da empresa (78).
**Sugestão:** o do dia às 17h50 em dia útil, o da semana na sexta às 17h40; o resumo por missão para quando o do dia ligar.

### Q-128 — O e-mail do cadastro novo do RXSync leva o nome?

De `docs/planos/maria-funcionaria.md` (seção 12) e da DEC-246. Os e-mails internos do RXSync não levam dado pessoal.
**Sugestão:** não; só o código, o passo e o plano; o nome vem pelo WhatsApp da Maria.

### Q-129 — O suporte das clínicas que já pagam passa pela Maria?

De `docs/planos/maria-funcionaria.md` (seção 12) e da DEC-246. Os Termos do RXSync prometem suporte pelo WhatsApp, e a instância CLI-000 sai.
**Sugestão:** sim, só dúvidas de uso e sem dado de paciente; o que for de conta, cobrança ou paciente vai ao Jean.

### Q-130 — A missão 6, quando o Jean retomar

De `docs/planos/maria-funcionaria.md` (seção 12) e da DEC-246. Duas mensagens esperam desde 04/12 de manhã (seção 9.1 do plano).
**Sugestão:** recomeçar com uma abertura nova numa mensagem só, sem responder ao "Posso ajudar?" do dia 04.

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
- Q-018 → DEC-044 (os conectores no Projeto; substituída pela DEC-057)
- Q-019 → DEC-046 (o e-mail de reserva)
- Q-020 → DEC-047 (o segredo do webhook)
- Q-021 → DEC-048 (a Evolution v2.3.8)
- Q-022 → DEC-049 (os testes com o segundo número do Jean)
- Q-023 → DEC-044 (as ferramentas de escrita liberadas; substituída pela DEC-057, que as desligou)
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
- Q-036 → DEC-072 (abrir depois da primeira missão testada), substituída pela DEC-116 (o código aberto saiu dos objetivos, sem data)
- Q-037 → DEC-072 (Issues e PRs de fora, revisados)
- Q-038 → DEC-073 (construir tudo já, em dois PRs, com o número conectado no fim)
- Q-039 → DEC-076 (o número da BR DID não recebe SMS: o caminho próprio da BR DID para o WhatsApp)
- Q-040 → DEC-077 (o WhatsApp dela num celular antigo do Jean)
- Q-041 → DEC-100 (a busca de empresas pela SerpAPI)
- Q-042 → DEC-103 (só quem anuncia o serviço publicamente)
- Q-043 → DEC-101 (o ritmo é o do Jean; a única pausa automática é a do número caído)
- Q-044 → DEC-101 (o mesmo número para tudo)
- Q-045 → DEC-103 (como ela se apresenta)
- Q-046 → DEC-103 ("não tenho interesse": 6 meses sem voltar ao negócio)
- Q-047 → DEC-103 (o lead)
- Q-048 → DEC-103 (sem o "Não me Ligue")
- Q-049 → DEC-103 (quem cai na secretária)
- Q-050 → DEC-102 (a Google Agenda do Jean; a agenda saiu do n8n pela DEC-114)
- Q-051 → DEC-103 (o comando de lembrete)
- Q-052 → DEC-103 (começar sem a lista de contatos)
- Q-053 → DEC-103 (o Projeto escreve, o Jean manda ao orquestrador)
- Q-054 → DEC-103 (o recado no aviso)
- Q-055 → DEC-107 (o claim da AVX com vírgula, no WhatsApp)
- Q-056 → DEC-107 (a mesma pergunta, aberta por engano; registrada na DEC-138)
- Q-057 → DEC-154 (o sim fraco só depois do "Pode?")
- Q-058 → DEC-155 (o joinha é o sim fraco)
- Q-059 → DEC-151 (o Webhook do 20 só com o caminho; risco aceito)
- Q-060 → DEC-156 (o registro formal no acabamento)
- Q-061 → DEC-157 (a frase sobre o Jean uma vez; os horários depois do interesse)
- Q-062 → DEC-158 ("manda por e-mail")
- Q-063 → DEC-159 (o desconto só por ordem do briefing)
- Q-064 → DEC-163 (o aviso dos comandos demais numa hora)
- Q-065 → DEC-169 (o recado avulso a um número novo também pelo Projeto)
- Q-066 → DEC-164 (a prospecção sem manual é recusada)
- Q-067 → DEC-162 (a falha que continua e a que voltou)
- Q-068 → DEC-160 (a OpenAI responde a mensagem que o Claude não conseguiu)
- Q-069 → DEC-152 (os segredos das Actions sem Environment; risco aceito)
- Q-070 → DEC-153 (a restauração da VPS já testada)
- Q-071 → DEC-161 (sai o aviso dos 80%)
- Q-072 → DEC-165 (a missão parada há 5 dias: "encerro?")
- Q-073 → DEC-168 (até 3 fotos da sequência vão à IA)
- Q-074 → DEC-167 ("as próximas" da busca começam de onde ela parou)
- Q-075 → DEC-166 (o lembrete sai sozinho, mesmo com "aprovar antes")
- Q-076 → DEC-170 (nenhum código de confirmação)
- Q-077 → DEC-171 (o esquecer só com o sim forte)
- Q-078 → DEC-179 (o n8n fora do ar em 03/12: o reinício da VPS)
- Q-079 → DEC-181 (quanto tempo o CRM guarda)
- Q-080 → DEC-182 (dois retornos)
- Q-081 → DEC-183 (retorno a frio só se o Jean ligar)
- Q-082 → DEC-184 (acompanhamento até um fim)
- Q-083 → DEC-185 (o comando "atualizar o CRM")
- Q-084 → DEC-186 (o retorno da proposta)
- Q-085 → DEC-187 (os avisos do CRM)
- Q-086 → DEC-188 (a mesma empresa)
- Q-087 → DEC-189 (o "agora não" sem data)
- Q-088 → DEC-190 (a temperatura)
- Q-089 → DEC-191 (os tipos de contato)
- Q-090 → DEC-192 (a janela depois da missão)
- Q-091 → DEC-197 (a agenda real: a leitura do endereço iCal)
- Q-092 → DEC-197 (a agenda real: o que se guarda)
- Q-093 → DEC-197 (a agenda real: ela pergunta, o servidor confere)
- Q-094 → DEC-198 (a revisão das conversas, sem teto)
- Q-095 → DEC-199 (a biblioteca: os tipos e o tamanho)
- Q-096 → DEC-199 (a biblioteca: no banco)
- Q-097 → DEC-199 (a biblioteca: pelo WhatsApp do Jean)
- Q-098 → DEC-199 (a biblioteca: o manual diz quando cabe)
- Q-099 → DEC-200 (quem decide pela Receita sai)
- Q-100 → DEC-200 (quem decide pela Receita sai)
- Q-101 → DEC-200 (quem decide pela Receita sai)
- Q-102 → DEC-200 (quem decide pela Receita sai)
- Q-104 → DEC-202 (a faixa de reunião por dia e as exceções pelo Projeto)
- Q-103 → DEC-221 (o endereço da agenda na variável `ML_AGENDA_ICAL` do servidor)
- Q-105 → DEC-222 (50 contatos por frente; a barra de 1 resultado a cada 50 e menos de 3 pedidos para sair)
- Q-106 → DEC-223 (a TV do painel é LCD)
- Q-107 → DEC-224 (sem a conferência do CNPJ: só o Google Maps)
- Q-108 → DEC-225 (o teto de R$ 150 soma a Anthropic e a OpenAI)
- Q-109 → DEC-226 (um parágrafo nas Políticas da AVX e do RXSync, depois da revisão jurídica)
- Q-110 → DEC-227 (a resposta à escalada pelo WhatsApp ou o "liberar contato" no Projeto)
- Q-111 → DEC-238 (o teto de R$ 15 por dia desde já)
- Q-112 → DEC-239 (a transcrição do áudio entra no teto)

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
- O guia de legítimo interesse da ANPD (Q-109, DEC-218), consultado em 03/12/2026: [Guia orientativo, hipóteses legais
  de tratamento de dados pessoais, legítimo interesse, fevereiro de 2024, cópia publicada pelo
  TCE-PB](https://tce.pb.gov.br/wp-content/uploads/2025/03/guia_legitimo_interesse.pdf) (o Anexo II, "Modelo de teste
  simplificado", nas páginas 45 a 52).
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
- **O teste A/B na abordagem a frio** (consultadas em 02/12/2026; fontes de fornecedores, opinião): a conta do tamanho
  da amostra (cerca de 1.500 mensagens por versão, com 3% de resposta e uma melhora de 20%) e o alerta de que 50 a 200
  por versão podem dar um vencedor falso, na [Instantly](https://www.instantly.ai/blog/email-sequence-a-b-testing-a-guide-to-statistically-valid-experiments/)
  e na [Woodpecker](https://www.woodpecker.co/cold-email-ab-test-calculator/); a análise das objeções nas conversas
  (a frequência e a ligação com a perda), na [Rework](https://resources.rework.com/libraries/ai-for-sales-operations/objection-mining-buyer-pushback).
- **A abordagem a frio pelo WhatsApp** (consultadas em 02/12/2026; fontes de fornecedores, opinião): mensagem curta,
  com uma pergunta no fim, e a cadência em vez da mensagem única, na [SocialHub](https://www.socialhub.pro/blog/prospeccao-ativa-whatsapp-outbound-scripts-leads-frios-2026/)
  e na [Agendor](https://www.agendor.com.br/blog/prospecao-ativa-whatsapp/).
