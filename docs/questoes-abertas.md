# Questões abertas

O que falta o Jean decidir, juntado de todos os documentos. Para o Jean ler no iPad e para quem trabalha neste
repositório saber o que ainda não está decidido.

Como funciona:

- cada questão tem um número (`Q-NNN`), os documentos de onde veio e uma sugestão;
- quando o Jean responde, a resposta vira uma decisão (`DEC-NNN` em [decisoes.md](decisoes.md)) e a questão passa para
  "Respondidas", no mesmo PR;
- o índice das fases é a Issue "Fase 1 — índice".

Próximo número livre: **Q-026**.

## Em aberto

**Nenhuma das Q-001 a Q-015:** foram respondidas pelo Jean em 01/12/2026. As abaixo vieram do plano da Fase 2
(`docs/fase2/plano.md`).

### Q-016 — O que conta como "piloto do Supabase no Toada feito"

(plano da Fase 2, passo 7) A DEC-030 diz que o servidor dela entra depois do piloto do Toada, sem dizer quando o
piloto está feito.

**Sugestão:** quando o Toada tiver o `001` e o `002` aplicados pelo workflow 00 sem erro e a cópia diária verde por 7
dias seguidos. É o que prova o caminho Supabase, n8n e GitHub que ela vai repetir.

### Q-017 — Como o Projeto lê o estado sem ver o texto dos terceiros

(plano da Fase 2, passos 4 e 6; trava 9) O ADR 0009 diz que o Supabase entra no Projeto preso ao projeto dela e só de
leitura, e a trava 9 diz que o Projeto não lê o texto das mensagens. O usuário só de leitura do conector do Supabase,
pelo que se sabe, lê todas as tabelas (inclusive as do esquema `ml`), e os `REVOKE` do passo 1.1 não valem para ele.

**Sugestão:** o Projeto fica sem o conector do Supabase e lê o estado por um 7º comando só de leitura, "Ler estado",
que devolve as visões do `002`, sem o texto das mensagens (muda o ADR 0009, pelo orquestrador). Antes, no passo 1, o
orquestrador confere se o conector só de leitura lê mesmo `ml.mensagens`; se não ler, fica o conector e não há 7º
comando.

### Q-018 — "No Projeto, só os conectores dela": como garantir

(plano da Fase 2, passo 5; trava 9) Os conectores do app do Claude são da conta, não do Projeto.

**Sugestão:** conferir no app se dá para ligar e desligar conectores por Projeto. Se não der, o Jean desliga os outros
conectores nas conversas do Projeto "Maria Luísa", e o risco que sobra (um conector de outro projeto ligado sem querer)
fica registrado como aceito.

### Q-019 — De qual conta e remetente sai o e-mail de reserva

(plano da Fase 2, passo 1.7) O ADR 0011 pede conta própria de cada projeto, e ela não tem domínio.

**Sugestão:** uma conta do Resend só da Maria Luísa, mandando pelo remetente de teste do próprio Resend, que só entrega
para o e-mail do dono da conta, que é o Jean, sem domínio. Conferir isso no Resend ao criar a conta.

### Q-020 — Como o webhook da Evolution prova ao n8n que é ela

(plano da Fase 2, passo 1.5) O workflow 20 recebe as mensagens que chegam, e o endereço dele fica no domínio público do
n8n, mesmo que a Evolution o chame pela rede interna do Dokploy. Ninguém de fora pode fingir ser a Evolution.

**Sugestão:** sempre um segredo. Se a versão da Evolution mandar cabeçalho próprio no webhook, uma credencial de
cabeçalho conferida pelo n8n; se não mandar, um caminho longo e aleatório no endereço do 20, guardado no Bitwarden. Nos
dois casos, o 20 também confere o nome da instância (`maria-luisa`).

### Q-021 — Que versão da Evolution fixar

(plano da Fase 2, passo 1.4) A versão fixa evita uma atualização que mude a API sem aviso.

**Sugestão:** a estável mais recente do dia da instalação, conferida pela sessão que constrói, escrita no Compose e
neste plano; atualizar só por PR, depois de ler as notas da versão.

### Q-022 — Quem faz o papel de fornecedor nos testes

(plano da Fase 2, passo 6; DEC-041) A missão de teste usa só números do Jean.

**Sugestão:** o Jean, do WhatsApp dele, e mais uma ou duas pessoas de confiança que aceitem fazer o papel de
fornecedor, sabendo que falam com uma IA. Os números delas ficam só no banco, como os de qualquer contato, e saem nos 6
meses.

### Q-023 — Como tirar do Projeto as ferramentas de escrita do conector do n8n

(plano da Fase 2, passo 3; trava 15) O conector "n8n Maria Luísa" oferece também criar, mudar, publicar e rodar
workflows. O ADR 0009 só deixa no Projeto os 6 comandos, e o Projeto lê texto de terceiros: com essas ferramentas, um
texto manipulado poderia levá-lo a criar e publicar um workflow.

**Sugestão:** na instalação, conferir se o n8n 2.40.5 deixa o MCP só com os workflows expostos (sem as ferramentas de
construção) ou se o conector, ligado por um usuário do n8n com o mínimo de acesso (sem poder criar nem editar),
perde essas ferramentas. Se nenhum dos dois der, os comandos não vão ao Projeto até achar um jeito, e o orquestrador
leva ao ADR 0009. É condição para começar (passo 7).

### Q-024 — Onde ficam os segredos que o código do n8n lê

(plano da Fase 2, passos 1.8 e 1.9; travas 1 e 4) A chave do HMAC e os contatos do Jean (o WhatsApp e o e-mail dos
avisos) precisam ser lidos pelo código dos workflows. Um nó de código não lê o valor de uma credencial, as variáveis
do n8n são de licença paga e o acesso às variáveis do servidor vem bloqueado por padrão na versão 2.

**Sugestão:** variáveis do servidor no Dokploy (`ML_HMAC_CHAVE`, `ML_JEAN_WHATSAPP`, `ML_JEAN_EMAIL`), com o acesso a
elas liberado no n8n dela (`N8N_BLOCK_ENV_ACCESS_IN_NODE=false`). **O tamanho do risco:** o código dos workflows passa
a ler todas as variáveis do servidor, inclusive a `N8N_ENCRYPTION_KEY`, que abre todas as credenciais (o token da
Evolution, a chave da API do Claude, a do Resend). O que segura é que o código só entra pelo git, conferido em PR, e o
`conferir_n8n.mjs` pode reprovar qualquer leitura de variável fora das três. Se o risco for grande demais: um serviço
pequeno à parte, no projeto `ml`, só com essas três variáveis, que o n8n chama. Cópia da chave do HMAC no Bitwarden. É
condição para começar (passo 7).

### Q-025 — Quem transcreve o áudio que os contatos mandam

(plano da Fase 2, passo 3; DEC-029) Ela decide abrir o áudio como uma pessoa, mas a API do Claude não recebe áudio. Pelo
ADR 0011, o serviço de transcrição teria de ser uma conta dela.

**Sugestão:** uma conta própria num serviço de transcrição (com a chave no n8n, como a do Claude), só para o áudio dos
contatos, sem guardar o áudio. Até a conta existir, ela responde ao áudio pedindo, com educação, que a pessoa escreva.

## Respondidas

- Q-001 → DEC-017 (a personalidade)
- Q-002 → DEC-018 (o que ela diz do Jean)
- Q-003 → DEC-019 (o que ela pode prometer)
- Q-004 → DEC-020 (sem limite fixo de envio)
- Q-005 → DEC-021 (a IA das conversas)
- Q-006 → DEC-022 (o Supabase)
- Q-007 → DEC-023 (os avisos)
- Q-008 → DEC-024 (o "Não me Ligue")
- Q-009 → DEC-025 (quanto tempo guardar)
- Q-010 → DEC-026 (o horário)
- Q-011 → DEC-027 (o chip)
- Q-012 → DEC-028 (o 6º comando)
- Q-013 → DEC-029 (os padrões da missão)
- Q-014 → DEC-030 (as fases)
- Q-015 → DEC-032 ("é pra quem?")

## Fontes

- Lei 17.334/2021 e o "Não me Ligue" com WhatsApp e SMS (DEC-024): [Teletime, 12/03/2021](https://teletime.com.br/12/03/2021/lei-estadual-inclui-sms-e-whatsapp-em-cadastro-nao-me-ligue-do-procon-sp/)
  e [Canaltech](https://canaltech.com.br/legislacao/procon-sp-amplia-lei-e-proibe-telemarketing-por-sms-ou-whatsapp-180681/),
  consultados em 01/12/2026.
