# Questões abertas

O que falta o Jean decidir, juntado de todos os documentos. Para o Jean ler no iPad e para quem trabalha neste
repositório saber o que ainda não está decidido.

Como funciona:

- cada questão tem um número (`Q-NNN`), os documentos de onde veio e uma sugestão;
- quando o Jean responde, a resposta vira uma decisão (`DEC-NNN` em [decisoes.md](decisoes.md)) e a questão passa para
  "Respondidas", no mesmo PR;
- o índice das fases é a Issue "Fase 1 — índice".

Próximo número livre: **Q-091**.

## Em aberto

### Q-079 — Quanto tempo o CRM guarda cada pessoa?

Do CRM ([fluxo/crm.md](fluxo/crm.md), seção 8). Hoje tudo sai 6 meses depois de a missão encerrar (DEC-025). O CRM vive
mais que a missão, então precisa de um prazo próprio, que a LGPD pede curto e justificado (o legítimo interesse).

**Sugestão** (a pesquisa, capítulos 7 e 8): o frio que nunca respondeu sai em 6 meses, como hoje; o perdido por "sem
interesse", junto com a lista dos 6 meses; o perdido por outro motivo, 12 meses depois da perda (o tempo da volta que
as fontes citam); o ganho, 6 meses depois do ganho (o cliente vive no sistema do
negócio); o "agora não", na data de voltar mais 6 meses sem resposta; e qualquer pessoa sem conversa há 12 meses sai.
A conversa que continua numa oportunidade aberta depois da missão fica pelo prazo da pessoa, não pelos 6 meses da
missão: **isso muda a DEC-025** só nesse caso. No "pare", a pessoa sai do CRM na hora (as mensagens seguem a guarda de hoje). O bloqueio e a lista do "não" ficam
como hoje, só com o número embaralhado.

### Q-080 — A cadência de retorno e o ritmo

Do CRM ([fluxo/crm.md](fluxo/crm.md), seção 4). Vale para quem respondeu e sumiu e para o retorno da proposta. **Muda a
DEC-134**, que deixa quantas tentativas e quando parar para o briefing de cada missão, sem ela insistir sozinha.

**Sugestão** (a pesquisa, capítulo 3): até 3 retornos, 2 a 3 dias úteis, 7 dias e 30 dias depois da última mensagem
dela, como padrão, que o briefing de cada missão pode mudar (menos, nenhum, outras datas). O terceiro é a última
mensagem, que fecha sem pressão. Sem resposta, antes do lead, a oportunidade vira perdida ("sem resposta"); do lead
em diante, vai ao Jean (a IA não rebaixa um lead, DEC-104). No máximo 10 retornos por dia no
número dela, somados às mensagens a frio do dia, os mais quentes primeiro; sempre dentro da janela e do horário da
empresa.

### Q-081 — Retorno a quem nunca respondeu à abertura?

Do CRM ([fluxo/crm.md](fluxo/crm.md), seção 4). Hoje a prospecção não tem segundo toque a frio (DEC-104), por causa do
risco de bloqueio do número. A sugestão mantém a DEC-104 como padrão e a muda só quando o Jean ligar o retorno.

**Sugestão:** manter sem retorno a frio, salvo um retorno só, de 3 a 5 dias úteis depois, que o Jean ligue por missão
ao criá-la ("com um retorno"). Desligado por padrão. A pesquisa de vendas (`relatorio.md`) fala em até 2 retornos a
frio; com um número comum na Evolution, um só pesa menos no risco de bloqueio.

### Q-082 — A oportunidade continua depois do fim da prospecção?

Do CRM ([fluxo/crm.md](fluxo/crm.md), seções 1 e 4). Hoje, quando a missão acaba, ela só responde uma vez, curto, a
quem voltar, sem estado novo na missão que acabou (DEC-178, trava 47). **A sugestão muda a DEC-178 e a trava 47 na
prospecção.**

**Sugestão:** sim, para quem já está de "interessado" em diante. O fim da prospecção para só as mensagens a frio. A
oportunidade aberta continua, com os retornos e o próximo passo, até ganho, perdido ou "agora não". A DEC-178
continua valendo para quem não tem oportunidade aberta e para o orçamento.

### Q-083 — Como o Jean conta pelo Projeto?

Do CRM ([fluxo/crm.md](fluxo/crm.md), seção 6). Pelo Projeto, ela só roda os 10 comandos da lista fechada do ADR 0009;
pelo WhatsApp, o 17 só traduz a ordem do Jean num desses comandos (trava 29). Hoje não há como o Jean contar.

**Sugestão:** um 11º comando na lista fechada, "atualizar o CRM", pelo Projeto e pelo WhatsApp: só grava a etapa, o
próximo passo, a nota de uma pessoa e a parada dos retornos ("para de falar com a U", "pausa os retornos"), e nunca
manda mensagem. Precisa do ok do orquestrador, porque muda a lista do ADR 0009. Mudar o que vai para a
pessoa continua pedindo o "pode".

### Q-084 — Quem manda a proposta, e o que ela faz depois?

Do CRM ([fluxo/crm.md](fluxo/crm.md), seções 2 e 3).

**Sugestão:** o Jean manda a proposta, do jeito dele, e conta a ela ("mandei a proposta para a clínica X"). Ela marca
"proposta enviada" e, 3 dias úteis depois, faz o retorno: pergunta se a pessoa viu e se ficou alguma dúvida, sem
negociar. O que for preço, desconto ou condição vai ao Jean na hora. A outra opção, que a pesquisa (capítulo 3) cita,
é o retorno da proposta ficar com o Jean, e ela só lembrar a ele na data.

### Q-085 — O que vai ao Jean na hora, no aviso do dia e no resumo?

Do CRM ([fluxo/crm.md](fluxo/crm.md), seção 5).

**Sugestão:**
- **na hora**, como hoje: lead, reunião marcada, "quer fechar", resposta à proposta e negociação;
- **num aviso por dia útil, de manhã:** os passos do Jean que vencem no dia;
- **no resumo**, quando ele pergunta e às segundas de manhã: os passos dele parados há 3 dias úteis, as oportunidades
  sem atividade há 30 dias, o "agora não" sem data que fez 90 dias, os perdidos da semana e as possíveis empresas
  repetidas.

### Q-086 — Quando duas pessoas são a mesma empresa?

Do CRM ([fluxo/crm.md](fluxo/crm.md), seção 1). O mesmo número é sempre a mesma pessoa. Uma empresa pode ter vários
números.

**Sugestão:** a mesma empresa só pelo mesmo CNPJ (ou a mesma raiz, para matriz e filiais), o mesmo site ou o mesmo
endereço da busca, ou pelo Jean. Nome
parecido não basta: ficam separadas, e ela pergunta no resumo. Duas pessoas da mesma empresa nunca recebem mensagem a
frio na mesma rodada, e quem tem oportunidade aberta num negócio não entra numa prospecção nova dele.

### Q-087 — O "agora não" sem data

Do CRM ([fluxo/crm.md](fluxo/crm.md), seção 4). Com data ("me chama em março"), ela volta na data, uma vez.

**Sugestão:** sem data, ela não volta sozinha. Aos 90 dias, a pessoa sobe no resumo, e o Jean decide se ela manda uma
mensagem. A outra opção, da pesquisa e do `relatorio.md` de vendas, é uma volta só, sozinha, depois de 30 dias.

### Q-088 — A temperatura do lead

Do CRM ([fluxo/crm.md](fluxo/crm.md), seção 6). Uma operação pequena não tem dados para uma pontuação em número.

**Sugestão:** três palavras (quente, morna, fria), por uma regra simples de etapa e de dias desde a última resposta:
- **quente:** de lead a negociação, com resposta nos últimos 7 dias;
- **morna:** interessado, proposta enviada, ou uma quente parada há mais de 7 dias;
- **fria:** o resto, ou sem resposta há mais de 21 dias.

A temperatura serve para ordenar o resumo e os retornos do dia, nunca para decidir sozinha ganho ou perda.

### Q-089 — Os fornecedores do orçamento entram no CRM?

Do CRM ([fluxo/crm.md](fluxo/crm.md), seção 7). O caso da madeireira da missão da madeira é um fornecedor.

**Sugestão:** sim, como pessoa (e empresa), com o histórico do que cotou: o quê, quando, o preço, o prazo, se respondeu
e se ganhou a compra. Assim, a próxima missão de orçamento sabe quem respondeu bem. Sem funil de venda e sem retorno:
o fornecedor só recebe mensagem dentro de uma missão de orçamento.

### Q-090 — A janela e o ritmo dos retornos depois da missão

Do CRM ([fluxo/crm.md](fluxo/crm.md), seção 4). A janela e o ritmo são de cada missão (travas 2 e 30). Se a oportunidade
continua depois do fim da prospecção (Q-082), falta dizer quais valem.

**Sugestão:** a oportunidade guarda a janela da missão de origem e usa o ritmo de até 10 retornos por dia (Q-080),
sempre com o horário da empresa. O Jean segura os retornos pelo comando novo (Q-083); o "parar tudo" segura tudo, como
hoje.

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
- **O teste A/B na abordagem a frio** (consultadas em 02/12/2026; fontes de fornecedores, opinião): a conta do tamanho
  da amostra (cerca de 1.500 mensagens por versão, com 3% de resposta e uma melhora de 20%) e o alerta de que 50 a 200
  por versão podem dar um vencedor falso, na [Instantly](https://www.instantly.ai/blog/email-sequence-a-b-testing-a-guide-to-statistically-valid-experiments/)
  e na [Woodpecker](https://www.woodpecker.co/cold-email-ab-test-calculator/); a análise das objeções nas conversas
  (a frequência e a ligação com a perda), na [Rework](https://resources.rework.com/libraries/ai-for-sales-operations/objection-mining-buyer-pushback).
- **A abordagem a frio pelo WhatsApp** (consultadas em 02/12/2026; fontes de fornecedores, opinião): mensagem curta,
  com uma pergunta no fim, e a cadência em vez da mensagem única, na [SocialHub](https://www.socialhub.pro/blog/prospeccao-ativa-whatsapp-outbound-scripts-leads-frios-2026/)
  e na [Agendor](https://www.agendor.com.br/blog/prospecao-ativa-whatsapp/).
