# Questões abertas

O que falta o Jean decidir, juntado de todos os documentos. Para o Jean ler no iPad e para quem trabalha neste
repositório saber o que ainda não está decidido.

Como funciona:

- cada questão tem um número (`Q-NNN`), os documentos de onde veio e uma sugestão;
- quando o Jean responde, a resposta vira uma decisão (`DEC-NNN` em [decisoes.md](decisoes.md)) e a questão passa para
  "Respondidas", no mesmo PR;
- o índice da fase é a Issue "Fase 2 — índice" (#8);
- o que o Jean faz à mão não fica aqui: a lista é a saas-standards#2 (ADR 0015, DEC-264).

Próximo número livre: **Q-149**.

## Em aberto

### Q-147 — O contato da AVX só com e-mail: mostrar no CRM, juntar com a ficha que vier depois e proteger o resumo?

**De onde veio:** a DEC-331 ([`docs/fluxo/negocios.md`](fluxo/negocios.md), seção 3.8). O contato antigo só com e-mail
entra no CRM sem número. Duas coisas ficaram de fora: a "Ler CRM" não mostra o e-mail; e, se essa pessoa mandar depois a
ficha do site com um telefone, a ficha nova junta pelo telefone e vira um segundo contato (o e-mail só junta na
importação), e o "esquecer" de um deles não apaga o outro. E o resumo do e-mail (o identificador de quem não tem
número, e o que fica na `ml.esquecidos`) é calculado pelo banco sem a chave do servidor, diferente do HMAC do número
(trava 1): quem tiver o banco e um e-mail consegue conferir se ele está lá.

**Sugestão:** num PR pequeno, com fluxo primeiro, o 90 e o 95 calcularem também o HMAC do e-mail com a chave do
servidor (uma coluna nova no contato, no lugar do resumo), a entrada do site da AVX procurar também pelo e-mail antes de
criar o contato, e a "Ler CRM" mostrar só se o contato tem e-mail (sim ou não), sem o endereço.

### Q-146 — A saída para a AVX: tirar o ramo da AVX do 94?

**De onde veio:** a DEC-331 ([`docs/fluxo/negocios.md`](fluxo/negocios.md), seção 3.8). O n8n da AVX sai do Dokploy,
e o `avx.saida` ficou desligado e fora do ar; o 94 ainda tem o ramo da AVX (o host e a credencial "Saída para a AVX
(x-ml-chave)"), que não manda nada com o touch point fora do ar.

**Sugestão:** tirar o ramo da AVX do 94 (o `scripts/saida_destinos.json`) e a credencial no n8n dela num PR pequeno,
depois de o n8n da AVX sair de vez.

### Q-145 — A missão de prospecção para a AVX que o Jean cria à mão continua valendo?

**De onde veio:** a DEC-331. A AVX saiu do "bora trabalhar" (a cerca recusa a frente da AVX), mas o "criar missão" de
prospecção com o negócio `avx`, que é uma ordem do Jean pelo Projeto, continua aceito.

**Sugestão:** deixar como está (é uma ordem dele, uma por vez, com o lote aprovado por ele); se a regra for "nunca
mais prospectar para a AVX", o "criar missão" passa a recusar o negócio `avx` na prospecção, num PR pequeno.

### Q-144 — A medida do cache com a API de verdade: com uma chave da Anthropic no ambiente da sessão?

**De onde veio:** a DEC-330. O ganho do cache foi medido só sobre os pedidos que os ensaios gravaram, com os tokens
estimados (`scripts/medir_cache.mjs`), sem chamar a API. Para ver o `cache_read_input_tokens` e o
`cache_creation_input_tokens` de verdade, a sessão precisaria de uma chave da Anthropic numa variável de ambiente, o
que gasta créditos e põe uma chave na sessão.

**Sugestão:** sem a chave por agora; depois do Merge, o Jean roda o conjunto de testes da Maria pelo 80, e o diário
mostra a escrita e a leitura do cache de cada chamada. Se quiser a medida antes,
a chave entra pelo ambiente, por decisão dele.

### Q-143 — O ADR 0009 aceita a "Segurar a conversa" na leitura do Projeto?

**De onde veio:** a DEC-323 (o incidente de 07/12). Os comandos do Projeto esperam a aprovação do `execute_workflow`,
e a pausa chegou tarde. A saída foi uma ferramenta só de proteção no 18, a leitura, que não pede aprovação: ela só
segura a conversa de um contato (nada sai para ele, menos o recado do Jean), e soltar continua sendo o "retomar" do
comando 12, com aprovação. Só que o 18 e o usuário `ml_leitura` eram, até aqui, só de leitura (DEC-066).

**Sugestão:** o orquestrador confirma, antes do Merge, que o ADR 0009 aceita a exceção (uma escrita que só protege, na
lista fechada, conferida pelo `scripts/regras_n8n.mjs`). Se não aceitar, a ferramenta sai do 18 e a causa 3 do
incidente volta para "sem trava", com a pausa pelo comando 12.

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
- Q-113 → DEC-251 (a Pesquisadora lê a página do site da empresa antes da abordagem)
- Q-114 → DEC-252 (o interessado quente da RXSync recebe o link na hora; a reunião só se quiser)
- Q-115 → DEC-253 (o número fora de serviço conta como bloqueado para o freio)
- Q-116 → DEC-254 (o link da RXSync marca a frente, junto com a UTM e a origem)
- Q-117 → DEC-247 (o chat da Maria entra agora no site do RXSync; na AVX não, por enquanto; o jeito de cada empresa)
- Q-118 → DEC-247 (a mesma pessoa em duas marcas: a conversa fica com a marca que falou por último)
- Q-119 → DEC-247 (a resposta oficial pelo Merge do orquestrador até o ADR 0008 mudar)
- Q-120 → DEC-247 (a retomada vale para todos que pararam no meio, com ou sem a caixa)
- Q-121 → DEC-247 (12 meses para o cadastro parado no RXSync)
- Q-122 → DEC-247 (o texto da agenda duplicada, sem "nunca" nem "garante")
- Q-123 → DEC-247 (retirada: o Jean não lembra o contexto do "Scambal")
- Q-124 → DEC-247 (o resumo do dia às 17h50 e o da semana na sexta às 17h40)
- Q-125 → DEC-247 (o e-mail do cadastro novo leva o nome e o telefone)
- Q-126 → DEC-247 (o suporte de uso das clínicas pela Maria)
- Q-127 → DEC-247 (o "pare" vale para todas as marcas)
- Q-128 → DEC-247 (o Jean como operador)
- Q-129 → DEC-249 (a clínica "parou de usar" depois de 14 dias sem conversa)
- Q-130 → DEC-257 (a Pesquisadora lê só a primeira página do site e só os fatos da empresa)
- Q-133 → DEC-286 (o primeiro protótipo do painel não foi aprovado; veio o protótipo 2)
- Q-134 → DEC-288 (a direção do protótipo 2 aprovada; o protótipo 3 só afina o desenho)
- Q-135 → DEC-288 (uma meta por frente, com quem a pôs e quando)
- Q-136 → DEC-293 (o protótipo 3 não aprovado; o protótipo 4 com ajustes finos na mesma linha)
- Q-137 → DEC-292 (a Diretora propõe a meta de cada frente depois de 4 semanas de dados de verdade, num PR travado próprio)
- Q-138 → DEC-295 (o protótipo 4 bonito; o protótipo 5 com mais respiro, o giro em 120 s, um 3D mais vivo e a sala de controle de bom gosto)
- Q-139 → DEC-296 (o protótipo 5 aprovado; a página no `marialuisa-painel`, o usuário `ml_painel` e a origem da página no 84)
- Q-131 → DEC-302 (o fim da janela não entra; os testes usam a janela de todos os dias, sem hora)
- Q-132 → DEC-306 (o `rxsync.aviso_ia` ligado; depois de duas semanas, a comparação no resumo da semana e, com a queda de até 20%, a sugestão de ligar o da AVX)
- Q-140 → DEC-301 (o resumo, o plano, a proposta, o lote, o freio por dano e a mensagem retida continuam no WhatsApp)
- Q-142 → DEC-320 (o orçamento e a secretária comum continuam em nome do Jean; o "sem o Jean" vale só para a RXSync e a AVX)
- Q-141 → DEC-327 (quem só pediu a resposta e pede para ser chamado depois recebe aquele retorno, e só ele)
- Q-148 → DEC-331 (a chave dos eventos da AVX é revogada depois que a ficha passar pelo endereço novo e os contatos antigos forem entregues; a do conhecimento fica)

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
