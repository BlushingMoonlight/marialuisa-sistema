# Questões abertas

O que falta o Jean decidir, juntado de todos os documentos. Para o Jean ler no iPad e para quem trabalha neste
repositório saber o que ainda não está decidido.

Como funciona:

- cada questão tem um número (`Q-NNN`), os documentos de onde veio e uma sugestão;
- quando o Jean responde, a resposta vira uma decisão (`DEC-NNN` em [decisoes.md](decisoes.md)) e a questão passa para
  "Respondidas", no mesmo PR;
- o índice das fases é a Issue "Fase 1 — índice".

Próximo número livre: **Q-111**.

## Em aberto

### Q-103 — Onde fica o endereço secreto da agenda

De: `docs/decisoes.md` (DEC-197), `docs/fluxo/mecanismos.md` (seção 1), o ADR 0009 do `saas-standards`.

A resposta de 03/12/2026 foi "credencial do n8n, como o ADR 0009 já diz; nunca variável de ambiente, nunca no git".
Conferido de novo no código do n8n em 03/12/2026: **não há como o nó de leitura usar o endereço guardado numa
credencial.** O segredo do endereço iCal do Google está no meio do caminho do link (`.../private-.../basic.ics`). As
credenciais que o nó HTTP do n8n usa só acrescentam cabeçalho, parâmetro de busca ou corpo ao pedido, nunca o
endereço (o "Custom Auth" aceita só `headers`, `qs` e `body`). Uma expressão também não lê o valor de uma credencial,
e o nó de código não abre credencial. O Google não aceita o segredo em cabeçalho nem em parâmetro.

Os caminhos possíveis:
1. **A variável do servidor** (`ML_AGENDA_ICAL`, o que está construído e vazio): fora do git e do banco, só o 09 lê, o
   `regras_n8n.mjs` e o vigia conferem. Pede o ADR 0009 dizer "credencial ou variável do servidor".
2. **Uma tabela própria no banco dela,** lida só pelo 09: fora do git, mas a cópia diária da VPS levaria o segredo.
3. **Sem o endereço:** a conferência fica só pela faixa e pelas exceções (DEC-202), e você confirma cada reserva
   olhando a sua agenda.

**Sugestão:** o caminho 1. É o único que guarda o segredo fora do git e do banco com o código de hoje. Até a
resposta, a variável continua vazia, e a conferência é só pela faixa e pelas exceções.

### Q-105 — A amostra mínima e a barra de cada frente

De: `docs/decisoes.md` (DEC-208, DEC-209), `docs/fluxo/empresa.md` (seções 8 e 12).

O plano diz que a Diretora propõe, nas 4 primeiras semanas, quantos contatos uma frente precisa antes de ser julgada
(a amostra mínima) e o que conta como passar (a barra), e que você aprova. Os números de referência que existem vêm
do e-mail a frio nos Estados Unidos, não do WhatsApp no Brasil.

**Sugestão:** partir de 50 contatos por frente (o mesmo número do freio e do alarme da Analista) e, como barra, ao
menos 1 resultado da métrica da frente (DEC-207) a cada 50 contatos, com menos de 3 pedidos para sair. A Diretora
revê os dois números no fim da 4ª semana, com os dados de verdade, e você aprova ou troca.

### Q-106 — A TV do painel é OLED ou LCD?

De: `docs/decisoes.md` (DEC-219), o plano (seção 9).

O painel fica sempre ligado e sempre em movimento. Numa TV OLED, uma imagem parada por horas pode marcar a tela, e o
desenho precisa mover tudo, inclusive os números fixos; numa LCD, isso não preocupa.

**Sugestão:** se não souber, olhe o nome do modelo na etiqueta de trás ou no menu da TV; na dúvida, o painel é
desenhado como se fosse OLED (nada parado na mesma posição por muito tempo), que serve para as duas.

### Q-107 — De onde vem o CNPJ ativo

De: `docs/decisoes.md` (DEC-216, DEC-200), `docs/fluxo/empresa.md` (seção 3).

O plano pede conferir o CNPJ ativo na Receita antes de pesquisar um lead e cita as Q-099 a Q-102 como abertas, mas
elas foram respondidas na DEC-200 (a busca de quem decide pela Receita saiu). A conferência nova é outra: só a
situação cadastral (ativa ou não), nunca os sócios. Falta escolher a fonte: a consulta do site da Receita tem
verificação contra robôs; os dados abertos do CNPJ, que a Receita publica por mês, são um arquivo grande; e há
serviços de terceiros que leem esses dados.

**Sugestão:** os dados abertos da Receita, baixados uma vez por mês para uma tabela só com o CNPJ e a situação, sem os
sócios, e lidos só pela Pesquisadora. O endereço de download entra na trava 26 no PR da Pesquisadora. Nenhum serviço
de terceiro.

### Q-108 — O gasto na OpenAI conta dentro dos R$ 150?

De: `docs/decisoes.md` (DEC-205, DEC-206), trava 62.

Os créditos do Max só pagam a API da Anthropic. O papel que você puser na OpenAI (e a reserva da DEC-069) é cobrado
na conta da OpenAI, que tem o limite de gasto próprio.

**Sugestão:** o teto de R$ 150 soma as duas empresas, pelo diário de bordo; a conta da OpenAI continua com o limite
dela como segunda trava.

### Q-109 — A transparência da prospecção nas Políticas da AVX e da RXSync

De: `docs/juridico/` (os dois testes de legítimo interesse), `docs/decisoes.md` (DEC-214, DEC-218).

O guia da ANPD pergunta, no balanceamento (LGPD, art. 10, §2º, e art. 9º), que informação clara e fácil de achar a pessoa tem sobre o tratamento.
Como a primeira mensagem não diz a origem nem a saída (DEC-214), a informação pública que sobra é a Política de cada
negócio. Mexer nelas é um PR em cada repositório público (o `avxautomacao` e o `rxsync`), por isso é recurso
compartilhado.

**Sugestão:** um parágrafo curto na Política de cada um: que a empresa contata outras empresas a partir do número
comercial publicado no Google Maps, com que finalidade, por quanto tempo guarda e como pedir para sair. Os PRs vão
pelo orquestrador, depois da sua revisão jurídica dos testes.

### Q-110 — Como a resposta do Jean a uma escalada tira o contato da pausa

De: `docs/decisoes.md` (DEC-212), `docs/fluxo/empresa.md` (seção 6), trava 69.

Na escalada, o contato fica pausado até o Jean responder. Pelo WhatsApp, o 17 só lê e não tem comando (DEC-095); o
recado do Jean (DEC-097) manda uma mensagem, mas não diz "pode seguir" ao contato pausado.

**Sugestão:** a resposta do Jean pelo WhatsApp vira uma ordem pendente com o "pode", como o "tira o material" (DEC-199),
e pelo Projeto, uma ação do comando novo de pausar e retomar (ADR 0009, PR 1b). As duas tiram a pausa só daquele
contato. Fica decidido no PR 6, o das escaladas.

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
