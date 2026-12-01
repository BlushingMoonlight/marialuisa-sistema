# Questões abertas

O que falta o Jean decidir, juntado de todos os documentos. Para o Jean ler no iPad e para quem trabalha neste
repositório saber o que ainda não está decidido.

Como funciona:

- cada questão tem um número (`Q-NNN`), os documentos de onde veio e uma sugestão;
- quando o Jean responde, a resposta vira uma decisão (`DEC-NNN` em [decisoes.md](decisoes.md)) e a questão passa para
  "Respondidas", no mesmo PR;
- o índice das fases é a Issue "Fase 1 — índice".

Próximo número livre: **Q-023**.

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
leitura, e a trava 9 diz que o Projeto não lê o texto das mensagens. Mas o modo só de leitura do conector do Supabase
pode enxergar todas as tabelas, inclusive as mensagens; isso precisa ser conferido.

**Sugestão:** no passo 1, o orquestrador confere se o conector só de leitura, preso ao `marialuisa`, consegue ler
`ml.mensagens`. Se não conseguir, o Projeto lê só as visões do 001. Se conseguir, o Projeto lê o estado por um 7º
comando só de leitura, "Ler estado", que devolve as visões sem o texto (muda o ADR 0009, pelo orquestrador), e fica
sem o conector do Supabase.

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

(plano da Fase 2, passo 1.5) O workflow 20 recebe as mensagens que chegam; ninguém de fora pode fingir ser a Evolution.

**Sugestão:** o endereço interno do Dokploy, se a Evolution e o n8n se enxergarem no projeto `ml` (o webhook nem sai
para a internet). Se não der, o endereço público com um caminho longo e secreto e, se a versão da Evolution mandar
cabeçalho próprio no webhook, a credencial de cabeçalho conferida pelo n8n.

### Q-021 — Que versão da Evolution fixar

(plano da Fase 2, passo 1.4) A versão fixa evita uma atualização que mude a API sem aviso.

**Sugestão:** a estável mais recente do dia da instalação, conferida pela sessão que constrói, escrita no Compose e
neste plano; atualizar só por PR, depois de ler as notas da versão.

### Q-022 — Quem faz o papel de fornecedor nos testes

(plano da Fase 2, passo 6; DEC-041) A missão de teste usa só números do Jean.

**Sugestão:** o Jean, do WhatsApp dele, e mais uma ou duas pessoas de confiança que aceitem fazer o papel de
fornecedor, sabendo que falam com uma IA. Os números delas ficam só no banco, como os de qualquer contato, e saem nos 6
meses.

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
