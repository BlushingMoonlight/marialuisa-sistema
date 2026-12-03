# Questões abertas

O que falta o Jean decidir, juntado de todos os documentos. Para o Jean ler no iPad e para quem trabalha neste
repositório saber o que ainda não está decidido.

Como funciona:

- cada questão tem um número (`Q-NNN`), os documentos de onde veio e uma sugestão;
- quando o Jean responde, a resposta vira uma decisão (`DEC-NNN` em [decisoes.md](decisoes.md)) e a questão passa para
  "Respondidas", no mesmo PR;
- o índice das fases é a Issue "Fase 1 — índice".

Próximo número livre: **Q-077**.

## Em aberto

### Q-057 — O "ok" solto dado a outra mensagem confirma a ordem que espera?

Da revisão ampla de 02/12/2026 ([decisoes.md](decisoes.md), DEC-147). Hoje, um sim fraco ("ok", "beleza", "certo") do
Jean confirma a última ordem que espera o "pode", em 15 minutos, mesmo que entre o "Pode?" e o "ok" tenha chegado outra
mensagem dela (um aviso, um lembrete, a resposta a uma pergunta). Exemplo: "Pode?" fica sem resposta, chega o aviso de
um recado, o Jean responde "ok" ao recado, e a ordem roda.

**Sugestão:** o sim fraco ("ok", "beleza", "certo", "show") só confirma se o "Pode?" foi a última mensagem dela; depois de
outra mensagem, ela pergunta de novo ("aquele recado para a Maria, mando?"). O sim forte ("pode", "manda", "sim",
"confirmo") continua valendo em 15 minutos.

### Q-058 — O joinha ("👍") vale como "pode"?

Da revisão ampla de 02/12/2026 ([decisoes.md](decisoes.md), DEC-147). Hoje, "👍", "sim 👍" e "pode 🙏" não são
reconhecidos como sim: vão à IA como mensagem nova e descartam a ordem que esperava o "pode". No WhatsApp, o joinha é
uma resposta muito comum.

**Sugestão:** o joinha sozinho (ou junto de um sim) conta como sim fraco, com a mesma regra da Q-057.

### Q-059 — O Webhook do 20 só com o caminho como segredo?

Da revisão ampla de 02/12/2026 ([decisoes.md](decisoes.md), DEC-148). O 20 recebe as mensagens da Evolution por um
Webhook cujo único segredo é o caminho (DEC-047, DEC-071). Quem tivesse o caminho conseguiria forjar uma mensagem com o
número do Jean e o "pode" em seguida.

**Sugestão:** se a Evolution dela permite mandar um cabeçalho próprio no webhook, ligar a credencial de cabeçalho que a
DEC-047 já previa, com o valor no Bitwarden e no n8n; senão, manter como está e registrar o risco aceito.

### Q-060 — Com quem escreve formal, ela fica no registro formal?

Da revisão ampla de 02/12/2026 ([decisoes.md](decisoes.md), DEC-149). O acabamento troca "estou" por "tô", "está" por
"tá" e "para o" por "pro" em toda resposta, mesmo com um médico que escreve "o senhor" ou com o `tom` formal no
briefing. O guia de tom pede espelhar o registro de quem escreve.

**Sugestão:** o 21 passa ao acabamento o `tom` do briefing e a última mensagem do contato. Com o `tom` formal, ou com
quem escreve "senhor", "senhora", "prezado", ficam de fora o "tô", o "tá", o "pro" e a minúscula. Continuam o "pra", o
ponto final, a quebra das mensagens longas e as trocas de palavra dura.

### Q-061 — O aposto do Jean e os dois horários em toda resposta de venda?

Da revisão ampla de 02/12/2026 (DEC-149). O manual de vendas manda dizer "o Jean, que cuida pessoalmente da
implantação" e oferecer dois horários em toda conversa. Na simulação, isso soou como o molde de vendedor mais
reconhecível. Além disso, "implantação" é palavra do RXSync e não da AVX.

**Sugestão:**
- o aposto só na primeira vez que o Jean aparece na conversa, com uma versão por negócio (na AVX, "que cuida
  pessoalmente de cada projeto");
- os dois horários só depois de um sinal de interesse, e não para quem só pediu o link.

### Q-062 — O que ela faz com "manda por e-mail"?

Da revisão ampla de 02/12/2026 (DEC-149). Os manuais não dizem nada, e a IA improvisa ("por e-mail eu não consigo"). Na
AVX não há link para mandar.

**Sugestão:** no RXSync, "te passo o link por aqui mesmo". Na AVX, anotar o e-mail no recado ou na ficha e dizer
"passo pro Jean te mandar", sem prazo.

### Q-063 — No orçamento, ela pode pedir desconto?

Da revisão ampla de 02/12/2026 (DEC-149). O manual de orçamento não diz se ela pode pedir um preço melhor nem citar a
faixa do briefing.

**Sugestão:** pode pedir uma vez, citando a faixa do briefing ("tinha em mente até uns 16 mil"), sem insistir. Fechar e
aceitar valor continuam com o Jean.

### Q-064 — O alerta de quando os comandos passam de 20 numa hora?

Da revisão ampla de 02/12/2026 ([decisoes.md](decisoes.md), DEC-150). A DEC-045 previa um aviso ao Jean quando os comandos passassem de 20 numa hora (trava 27), como sinal de injeção ou de engano. Ele não foi construído: hoje cada comando pede a aprovação do Jean a cada uso, e a contagem fica em `ml.comandos`.

**Sugestão:** construir o aviso, simples: o 01 conta os comandos da última hora e, passando de 20, avisa o Jean uma vez por hora. Ou tirar a frase da trava 27, se a aprovação a cada uso bastar.

### Q-065 — O recado avulso, para um número novo, também pelo Projeto?

Da revisão ampla de 02/12/2026 ([decisoes.md](decisoes.md), DEC-150). Hoje o recado a um número que não está em nenhuma missão só existe pelo WhatsApp do Jean (DEC-125, ajustado pela
DEC-147); pelo Projeto, ele precisa criar uma missão.

**Sugestão:** deixar só pelo WhatsApp por ora (menos uma porta), e rever depois das primeiras semanas.

### Q-066 — A prospecção de um negócio que não é a AVX nem o RXSync?

Da revisão ampla de 02/12/2026 ([decisoes.md](decisoes.md), DEC-150). Na prospecção, a IA lê o manual do negócio da missão (DEC-128). Só existem o da AVX e o do RXSync; com outro negócio, ela fica sem fatos e sem preço.

**Sugestão:** o "criar missão" recusa a prospecção de um negócio sem manual e diz ao Jean que falta o manual, que entra por PR.

### Q-067 — De quanto em quanto tempo ela repete o aviso de uma falha que continua?

Da revisão ampla de 02/12/2026 ([decisoes.md](decisoes.md), DEC-150). Uma falha de workflow avisa o Jean e fica registrada; a mesma falha, enquanto dura, não tem regra escrita de quando avisar de novo nem de quando se dá por encerrada.

**Sugestão:** avisar de novo depois de 6 horas se a falha continua, e contar quando ela parar ("voltou a funcionar").

### Q-068 — Um erro do Claude que não é de crédito também passa para a OpenAI?

Da revisão ampla de 02/12/2026 ([decisoes.md](decisoes.md), DEC-150). A OpenAI é a reserva quando os créditos do mês acabam (DEC-055, DEC-069). Um erro de outro tipo (o Claude fora do ar, sobrecarga) hoje vira falha, e a mensagem espera a retomada (DEC-145).

**Sugestão:** depois de 2 tentativas com erro que não é de crédito, usar a OpenAI só naquela resposta, e avisar o Jean uma vez por dia.

### Q-069 — Os segredos das Actions num Environment do GitHub, só para a `main`?

Da revisão ampla de 02/12/2026 ([decisoes.md](decisoes.md), DEC-150). Os segredos do n8n e do banco usados pelas Actions estão nos segredos do repositório. Desde a DEC-144, as Actions de escrita só rodam na `main`, mas o segredo em si não está preso à `main`.

**Sugestão:** criar um Environment "producao" com os segredos e a regra "só a `main`". Quem faz é o Jean, nas configurações do repositório, com o passo a passo do orquestrador.

### Q-070 — Como e quando o Jean testa a restauração da VPS?

Da revisão ampla de 02/12/2026 ([decisoes.md](decisoes.md), DEC-150). A cópia é o backup da VPS da Hostinger, e o teste da restauração vem antes da primeira missão de verdade (DEC-067, passo 1.10 do plano da Fase 2). Falta o passo a passo da restauração da Maria Luísa (o banco `ml`, o n8n, a Evolution).

**Sugestão:** um passo a passo curto no `docs/testes/`, restaurando a cópia numa VPS de teste.

### Q-071 — Quanto valem os créditos mensais do Claude, para o aviso dos 80%?

Da revisão ampla de 02/12/2026 ([decisoes.md](decisoes.md), DEC-150). O aviso dos 80% (DEC-069) depende do valor dos créditos do mês, a linha `ml.ia_config.creditos_usd` (hoje 100), que vem do plano do Jean e precisa estar certa.

**Sugestão:** o Jean confere o valor na página do plano e o passa ao orquestrador, que o muda por um SQL novo, em PR.

### Q-072 — A missão que nunca encerra?

Da revisão ampla de 02/12/2026 ([decisoes.md](decisoes.md), DEC-150). A prospecção e o orçamento encerram pelo parecer e pelo Jean; uma missão esquecida, sem contato ativo, fica aberta para sempre (a secretária é a exceção, de propósito).

**Sugestão:** avisar o Jean de uma missão sem movimento há 30 dias, com a pergunta "encerro?".

### Q-073 — Várias fotos seguidas do mesmo contato?

Da revisão ampla de 02/12/2026 ([decisoes.md](decisoes.md), DEC-150). Quando chegam várias fotos em sequência, a IA vê a que veio junto do texto (DEC-122); as outras ficam só marcadas como foto.

**Sugestão:** mandar até 3 fotos da mesma sequência à IA, e dizer à pessoa que viu só as primeiras se vierem mais.

### Q-074 — "Manda as próximas 30" da busca de empresas?

Da revisão ampla de 02/12/2026 ([decisoes.md](decisoes.md), DEC-150). Pelo WhatsApp, "pega as 30 primeiras e manda" vira a prospecção (DEC-109). "As próximas 30" da mesma busca não tem regra: a `ml.preparar_prospeccao` já pula quem está ativo numa missão aberta, mas usa só a busca das últimas 24 horas e não sabe até onde foi.

**Sugestão:** o banco lembra até onde foi cada busca, e "as próximas" começa dali.

### Q-075 — O lembrete numa missão com "aprovar antes"?

Da revisão ampla de 02/12/2026 ([decisoes.md](decisoes.md), DEC-150). O lembrete a um contato (DEC-031) só existe no
orçamento (`ml.contatos_para_lembrar`) e é iniciativa dela. Numa missão com "aprovar antes", não está escrito se ele
passa pela aprovação do lote.

**Sugestão:** passa: na missão com "aprovar antes", todo texto por iniciativa dela espera o "pode".

### Q-076 — O código do "esquecer" também por e-mail, com o número fora?

Da revisão ampla de 02/12/2026 ([decisoes.md](decisoes.md), DEC-150). O código do "esquecer" pedido pelo Projeto vai ao
Jean no aviso `esquecer_pedido` (DEC-142). Hoje, com o número dela fora do ar ou com o envio pelo WhatsApp falhando, o
30 manda esse aviso pelo e-mail do Resend, como qualquer aviso (`ml.canal_do_aviso`), com o código dentro.

**Sugestão:** o 30 não manda o `esquecer_pedido` por e-mail (o e-mail é menos protegido que o WhatsApp do Jean): o
"esquecer" pelo Projeto espera o número voltar, e ela diz isso ao Jean. É uma mudança de código, num PR depois da
resposta.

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
