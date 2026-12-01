# Fase 2: o plano

Escrito em 01/12/2026, depois do fechamento da Fase 1 (o papel). A Fase 2 põe a Maria Luísa de pé (DEC-030): o servidor
mínimo (o n8n e a Evolution dela no Dokploy, o banco no Supabase), as instruções do Projeto e o manual de orçamento. Para
o Jean (o que ele faz em cada passo, pelo iPad) e para a sessão que vai construir. **Este documento não começa o
código:** diz o que entra, em que ordem, como se testa e o gatilho para começar (DEC-035).

As decisões deste plano são as DEC-035 a DEC-041; o que falta o Jean decidir está no fim e em
[questoes-abertas.md](../questoes-abertas.md).

## O que a Fase 2 recebe pronto

- **O fluxo** ([fluxo/orcamento.md](../fluxo/orcamento.md)): a missão de orçamento inteira, com os estados, os 6
  comandos, a fila, as conferências, os avisos, o parecer e as tabelas em rascunho.
- **As travas** ([travas.md](../travas.md)): 21 regras, cada uma com a trava técnica e onde ela vive.
- **A conferência** (`scripts/verificar.mjs`): continua em todo PR e já cobre os manuais (sem emoji, sem se dizer
  humana, a resposta de "pessoa ou robô" dizendo que é IA, DEC-033).
- **O que já está montado (01/12/2026):**
  - o projeto **`marialuisa`** no Supabase (código `iznxsqoacyvxzygzyinj`, São Paulo, plano grátis, "Data API"
    desligada), vazio;
  - o **n8n** no Dokploy, projeto `ml`: versão fixa 2.40.5, fuso de Brasília, sem guardar execuções (sucesso, erro e
    manual), no endereço `https://ml-n8nwithpostgres-002353-187-127-49-110.sslip.io`, conta de dono com 2FA e o
    conector **"n8n Maria Luísa"** no Claude, só leitura até os 6 comandos existirem; vazio;
  - a **Evolution própria** no projeto `ml` está decidida (DEC-034, ADR 0011), mas ainda não instalada. Sem Telegram
    em nenhum lugar (ADR 0011, item 5).
- **Falta do Jean:** o chip pré-pago (DEC-027) e a conta da API do Claude (DEC-021).

## Como ela fica montada

```mermaid
flowchart LR
    J["Jean no Projeto<br/>Maria Luísa"] -->|"os 6 comandos (MCP)"| N["n8n dela<br/>projeto ml do Dokploy"]
    J -->|"leitura do estado (Q-017)"| B[("Supabase marialuisa<br/>esquema ml")]
    N -->|"usuário ml_n8n<br/>pooler em modo sessão"| B
    N -->|"token só da instância"| E["Evolution dela<br/>projeto ml do Dokploy"]
    E -->|"WhatsApp"| C["Contatos"]
    E -->|"mensagem que chega (webhook)"| N
    N -->|"API, sem ferramentas"| A["Claude Sonnet 5.5<br/>conta de cobrança própria"]
    N -->|"aviso de reserva"| R["Resend: e-mail ao Jean"]
    G["GitHub: marialuisa-sistema"] -->|"no Merge: SQL, workflows e manuais"| N
    N -->|"cópia diária"| G
```

## Os passos, em ordem

Nenhum passo põe senha, token ou chave no chat, no GitHub (fora dos segredos das Actions), em PR, Issue ou commit
(DEC-036). Onde o Jean digita um segredo, ele digita só no lugar onde o segredo fica e guarda uma cópia no Bitwarden.

### Passo 1. A infraestrutura

**1.1 O usuário do n8n e o esquema no banco (o passo zero; o orquestrador, pelo MCP do Supabase)** (DEC-036)

Como o passo zero do Toada, fora dos `sql/`, porque o workflow 00 precisa de um usuário para entrar no banco antes de
existir qualquer arquivo aplicado. A diferença: **a senha não passa pelo chat**. O orquestrador cria o usuário sem
senha; o Jean põe a senha ele mesmo.

```sql
-- O usuário do n8n: não é o postgres nem o dono do projeto. Nasce sem senha (o Jean põe no 1.2).
CREATE ROLE ml_n8n LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE;
-- O postgres do Supabase não é superusuário: precisa ser membro do ml_n8n para criar o esquema com ele como dono.
GRANT ml_n8n TO postgres;
CREATE SCHEMA ml AUTHORIZATION ml_n8n;
ALTER ROLE ml_n8n SET search_path = ml, public;
-- Ninguém de fora no esquema: a API de dados está desligada e o n8n é o único que grava.
REVOKE ALL ON SCHEMA ml FROM PUBLIC, anon, authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE ml_n8n IN SCHEMA ml REVOKE ALL ON TABLES FROM PUBLIC, anon, authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE ml_n8n IN SCHEMA ml REVOKE ALL ON SEQUENCES FROM PUBLIC, anon, authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE ml_n8n IN SCHEMA ml REVOKE ALL ON FUNCTIONS FROM anon, authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE ml_n8n REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
```

O orquestrador confere no banco o dono do esquema, o `search_path` e nenhuma permissão para `anon`, `authenticated` e
`PUBLIC`, e registra o que rodou no `sql/LEIA-ME.md` (que nasce no primeiro PR de SQL).

**1.2 A senha do `ml_n8n` (o Jean, no iPad)**

1. No Bitwarden, gerar uma senha longa (só letras e números, para não brigar com o endereço do banco) e guardar como
   "Banco da Maria Luísa (ml_n8n)".
2. No painel do Supabase, projeto `marialuisa` › SQL Editor, rodar `ALTER ROLE ml_n8n PASSWORD '...';` com a senha
   colada no lugar dos pontos. A senha fica só ali, no Bitwarden e no n8n (1.3).

**1.3 A credencial do banco no n8n (o Jean)**

No n8n dela › Credentials › New › Postgres, com o nome **"Banco da Maria Luísa (Supabase)"**:

- Host: o pooler em modo sessão do projeto (painel do Supabase › Connect › Session pooler; para o Toada foi
  `aws-1-sa-east-1.pooler.supabase.com`), porta 5432;
- Database: `postgres`; User: `ml_n8n.iznxsqoacyvxzygzyinj` (o usuário seguido do código do projeto);
- Password: a do Bitwarden; SSL: `require`.

O orquestrador confere pelo conector "n8n Maria Luísa" que a credencial existe (o conector não mostra a senha).

**1.4 A Evolution no Dokploy (o Jean)** (DEC-034)

1. No Dokploy, projeto `ml` › Create Service › Template › **Evolution API**.
2. Fixar a versão (a estável do dia, escrita no Compose, nunca `latest`) e anotar aqui no PR do passo 3.
3. **Sem porta publicada no servidor:** nada em "Ports"; o acesso de fora é só pelo domínio automático do Dokploy, com
   o HTTPS do Traefik. A chave geral (`AUTHENTICATION_API_KEY`) fica só nas variáveis do Dokploy e no Bitwarden
   (trava 17).
4. Desligar o que ela não usa: o Typebot, o Chatwoot, o RabbitMQ e o armazenamento de mídia em S3, se o template trouxer
   ligado. Fuso de Brasília.

**1.5 A instância dela e o token (o Jean, com o chip na mão)**

1. Pelo gerenciador da Evolution (o endereço do 1.4, entrando com a chave geral), criar a instância **`maria-luisa`**.
2. Ler o QR com o WhatsApp do celular do chip (DEC-027) e conferir "conectado".
3. Copiar o **token da instância** (não a chave geral) para o n8n › Credentials › Header Auth, nome **"Evolution
   (instância maria-luisa)"**, cabeçalho `apikey`. A chave geral nunca entra no n8n (trava 17).
4. Configurar o webhook da instância para o endereço do workflow 20 (passo 3), só com o evento de mensagem que chega.
   Como a Evolution e o n8n estão no mesmo projeto do Dokploy, o endereço pode ser o interno (sem sair para a
   internet); se o Dokploy não deixar, o público, com o caminho secreto do 20 (Q-020).

**1.6 A credencial da API do Claude (o Jean)** (DEC-021)

1. Abrir a conta de cobrança própria no Console da Anthropic (separada da assinatura do Claude), com um limite de gasto
   por mês.
2. Criar uma chave só para a Maria Luísa e pôr no n8n › Credentials › Header Auth, nome **"API do Claude"**, cabeçalho
   `x-api-key`. A chave fica só no n8n e no Bitwarden.

**1.7 O Resend para o aviso de reserva (o Jean)** (ADR 0009, item 5; ADR 0011, item 3)

Uma conta do Resend da Maria Luísa (Q-019), com uma chave só de envio, no n8n › Credentials › Header Auth, nome
**"Resend (aviso de reserva)"**, cabeçalho `Authorization` com `Bearer` e a chave. O e-mail vai só para o Jean.

**1.8 Os contatos do Jean para os avisos (o Jean)**

O WhatsApp e o e-mail do Jean ficam só nas credenciais do n8n (trava 4), numa credencial **"Contatos do Jean"** (tipo
"Custom Auth" ou variáveis do n8n, o que a versão 2.40.5 oferecer), nunca nas tabelas nem no repositório.

### Passo 2. O pipeline (ADR 0003): publicar no Merge e a cópia diária (DEC-037)

Igual ao do Toada (as decisões 005 e 106 do `toada-sistema`), copiando os scripts e as Actions de lá e trocando os nomes:

| Peça | O que faz | Vem de |
| --- | --- | --- |
| Action "Publicar no banco e no n8n" | No Merge que muda `n8n/`, `sql/` ou `manuais/`: confere os arquivos, publica o 00 e o 01, manda os SQL novos ao 00, publica o resto e manda os manuais ao 03 | `publicar.yml` do `toada-sistema`, mais o passo dos manuais |
| Action "Cópia diária do n8n" | Todo dia às 6h (Brasília) e quando muda `.github/backup-agora`: grava os workflows em `n8n/`, num commit `[backup]` do robô `ml-backup` | `backup.yml` |
| Action "Conferir n8n e SQL" | Em todo PR que mexe em `n8n/` ou `sql/` | `conferir-n8n.yml` |
| Action "Testar o banco" | Em todo PR que mexe em `sql/`: aplica os `sql/` num Postgres de teste e roda os testes das travas (DEC-040) | nova |
| `scripts/conferir_n8n.mjs` | O de lá, mais: **"não guardar" no sucesso, no erro e no manual**; "Available in MCP" só nos 10 a 15 (trava 15); nenhuma chamada às rotas da chave geral da Evolution (trava 17) | `conferir_n8n.mjs` |
| `scripts/publicar_n8n.mjs`, `n8n_api.mjs`, `aplicar_sql.mjs`, `n8n_00.mjs`, `backup_n8n.mjs`, `conferir_publicacao.mjs` | Iguais | os de lá |
| `scripts/publicar_manuais.mjs` | Manda cada manual alterado ao workflow 03, com o commit de origem | novo |

**O que o Jean faz:**

1. No n8n dela › Settings › n8n API, criar a chave da API e copiar.
2. No GitHub, `marialuisa-sistema` › Settings › Secrets and variables › Actions, criar três segredos:
   - `N8N_URL`: `https://ml-n8nwithpostgres-002353-187-127-49-110.sslip.io`;
   - `N8N_API_KEY`: a chave do item 1;
   - `DEPLOY_TOKEN`: um texto aleatório longo, gerado no Bitwarden e guardado lá.
3. No n8n › Credentials › Header Auth, criar **"Token do deploy (GitHub)"**, cabeçalho `X-Deploy-Token`, com o mesmo
   valor do `DEPLOY_TOKEN`. É a que o Webhook do 00 e do 03 conferem; por cima, a prova do GitHub (OIDC) de que o
   pedido vem da Action na `main`.

### Passo 3. Os workflows (DEC-038)

**As faixas de número:**

| Faixa | Área | O que tem |
| --- | --- | --- |
| 00 a 09 | Sistema | Publicação, falhas, limpeza, manuais, vigia do número |
| 10 a 19 | Comandos | **Só os 6 do ADR 0009**, os únicos com "Available in MCP" |
| 20 a 29 | Conversas | Receber, responder, enviar, lembrar |
| 30 a 39 | Avisos | Avisar o Jean e o resumo |
| 40 a 49 | Parecer | Parecer e prazos |
| 50 a 99 | Livres | Para a secretária (Fase 3) e a prospecção (Fase 4) |

**Os workflows da missão de orçamento.** Cada um chama uma função do esquema `ml` e devolve o resultado: **a regra fica
no banco** (DEC-037), como no Toada.

| Workflow | Disparo | Lê | Grava |
| --- | --- | --- | --- |
| 00 - Sistema - Aplicar SQL (GitHub) | Webhook, só a Action (token e OIDC) | `sql_aplicados` | o SQL novo, `sql_aplicados` |
| 01 - Sistema - Falhas | Erro em qualquer workflow | nada | `falhas` (só o workflow, o nó e o tipo); chama o 30 |
| 02 - Sistema - Limpeza | Todo dia às 3h30 | `missoes` | apaga o que passou dos 6 meses (trava 19, DEC-025) |
| 03 - Sistema - Publicar manuais (GitHub) | Webhook, só a Action (token e OIDC) | nada | `manuais` (trava 11) |
| 04 - Sistema - Vigiar o número | A cada 5 minutos | `estado_geral` | `estado_geral`; devolve à fila; chama o 30 (trava 12) |
| 10 - Comandos - Criar missão | MCP | `bloqueios`, `contatos`, `mensagens`, `estado_geral` | `missoes`, `contatos`, `lotes`, `avisos_preferencias`, `comandos` |
| 11 - Comandos - Aprovar lote | MCP | `lotes` | `lotes`, `missoes`, `comandos` |
| 12 - Comandos - Pausar missão | MCP | `missoes` | `missoes`, `mensagens` (fila), `comandos` |
| 13 - Comandos - Parar tudo | MCP | nada | `estado_geral`, `comandos` |
| 14 - Comandos - Pedir parecer | MCP | `missoes`, `contatos`, `campos_extraidos` | `pareceres`, `comandos`; chama o 40 |
| 15 - Comandos - Mudar avisos | MCP | `missoes` | `avisos_preferencias`, `comandos` |
| 20 - Conversas - Receber mensagem | Webhook da Evolution | `bloqueios`, `contatos`, `missoes` | `mensagens`, `bloqueios`, `contatos` (as 4 conferências fixas antes da IA) |
| 21 - Conversas - Responder | Chamado pelo 20 e pelo 23 | `manuais`, `missoes`, a conversa | `mensagens` (na fila), `campos_extraidos` |
| 22 - Conversas - Enviar | A cada minuto | `estado_geral`, `bloqueios`, `missoes`, `lotes`, `contatos` | `mensagens` (enviada, retida ou descartada); chama o 30 se retém |
| 23 - Conversas - Lembrar | Todo dia às 10h | `contatos`, `missoes` | chama o 21 com "lembrar ou não" (DEC-031) |
| 30 - Avisos - Avisar o Jean | Chamado pelos outros | `avisos_preferencias`, `estado_geral` | `avisos` |
| 31 - Avisos - Resumo | De hora em hora; manda só nas missões com resumo pedido, na hora escolhida | `missoes`, `avisos_preferencias` | `avisos` |
| 40 - Parecer - Montar parecer | Chamado pelo 14 e pelo 41 | `campos_extraidos`, `contatos` | `pareceres`, `missoes` |
| 41 - Parecer - Vigiar prazos | De hora em hora | `missoes`, `contatos` | `contatos` (`sem_resposta`), chama o 40 |

**Em todo workflow** (o `conferir_n8n.mjs` cobra): "não guardar execuções" no sucesso, no erro e no manual (trava
14); o fuso de Brasília; o 01 como workflow de erro (menos no próprio 01); **"Available in MCP" só nos 10 a 15**
(trava 15); credenciais só pelo nome; nenhum número, texto de conversa ou chave escrito no arquivo.

**A IA das conversas** (o 21 e o 40): uma chamada à API do Claude (Claude Sonnet 5.5, DEC-021) pela credencial "API do
Claude", **sem ferramentas** (trava 8): o pedido leva o manual, o briefing e só aquela conversa, com o texto do contato
separado das instruções. O 40 recebe só os campos extraídos e a comparação feita pela função do banco (trava 10).

**Os 6 comandos no Claude:** quando os 10 a 15 forem publicados com "Available in MCP", o conector "n8n Maria Luísa"
passa a mostrá-los. O orquestrador confere que são só esses 6 e que "Auto-expose new workflows" está desligado (o Jean
confirma em n8n › Settings › MCP).

**Falhas** (DEC-039): o 01 grava em `ml.falhas` só o workflow, o nó e o tipo do erro, nunca a mensagem (pode ter texto
de terceiro), e chama o 30, que avisa o Jean pelo WhatsApp dela ou, com o número fora do ar, pelo e-mail. O Projeto
mostra as falhas quando o Jean pergunta. Sem Telegram (ADR 0011, item 5).

### Passo 4. O SQL da primeira entrega (rascunho)

Um arquivo, **`sql/001_base.sql`**, com o sistema e a missão de orçamento: o rascunho abaixo vira o arquivo no primeiro
PR de construção, com o cabeçalho, os dois `SET LOCAL`, `IF NOT EXISTS` e um comentário por coluna (`sql/LEIA-ME.md`,
como no Toada). Os nomes seguem [fluxo/orcamento.md](../fluxo/orcamento.md), seção 7.

```sql
-- 001_base.sql (RASCUNHO, ainda não aplicado): o sistema e a missão de orçamento.
-- Quem usa: os workflows 00 a 41. Pode rodar de novo (IF NOT EXISTS, CREATE OR REPLACE).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- O sistema (como o 001 do Toada)
CREATE TABLE IF NOT EXISTS ml.sql_aplicados (arquivo text PRIMARY KEY, resumo text NOT NULL, aplicado_em timestamptz NOT NULL DEFAULT now());
CREATE TABLE IF NOT EXISTS ml.estado_workflows (workflow text PRIMARY KEY, ultima_rodada timestamptz);
CREATE TABLE IF NOT EXISTS ml.falhas (id bigserial PRIMARY KEY, quando timestamptz NOT NULL DEFAULT now(),
  workflow text NOT NULL, no text, tipo text NOT NULL);           -- nunca a mensagem do erro (DEC-039)

-- O estado geral: uma linha só (trava 12 e 13)
CREATE TABLE IF NOT EXISTS ml.estado_geral (id boolean PRIMARY KEY DEFAULT true CHECK (id),
  parado boolean NOT NULL DEFAULT false, parado_desde timestamptz,
  numero_no_ar boolean NOT NULL DEFAULT false, numero_conferido_em timestamptz);

-- Os manuais: a cópia do git, gravada só pelo workflow 03 (trava 11)
CREATE TABLE IF NOT EXISTS ml.manuais (papel text PRIMARY KEY, texto text NOT NULL, commit_origem text NOT NULL,
  publicado_em timestamptz NOT NULL DEFAULT now());

-- As missões
CREATE TABLE IF NOT EXISTS ml.missoes (id bigserial PRIMARY KEY, papel text NOT NULL DEFAULT 'orcamento',
  estado text NOT NULL CHECK (estado IN ('aguardando','em_andamento','pausada','parecer_pronto','encerrada')),
  objetivo text NOT NULL, publico text NOT NULL, faixa text, prazo_decisao date, prazo_entrega text, tom text,
  pode_dizer text[] NOT NULL DEFAULT '{}',                         -- começa vazia (DEC-018)
  em_nome_de text NOT NULL,                                        -- o contexto verdadeiro (DEC-032)
  aprovar_antes boolean NOT NULL, janela jsonb, ritmo text,
  criada_em timestamptz NOT NULL DEFAULT now(), encerrada_em timestamptz);

-- Os contatos: com a origem e a base legal, ou não entram (trava 18)
CREATE TABLE IF NOT EXISTS ml.contatos (id bigserial PRIMARY KEY, missao_id bigint NOT NULL REFERENCES ml.missoes,
  tipo text NOT NULL CHECK (tipo IN ('empresa','pessoa','grupo')), nome text NOT NULL,
  numero text,                                                     -- só dígitos; sai depois dos 6 meses (DEC-031)
  numero_hmac text NOT NULL,                                       -- calculado no n8n, com a chave só dele
  origem text NOT NULL CHECK (origem <> ''), base_legal text NOT NULL CHECK (base_legal <> ''),
  horario_atendimento jsonb, estado text NOT NULL DEFAULT 'a_contatar',
  ativo boolean NOT NULL DEFAULT true);
-- Um número em uma missão ativa só (DEC-031)
CREATE UNIQUE INDEX IF NOT EXISTS contatos_um_ativo ON ml.contatos (numero_hmac) WHERE ativo;

-- O opt-out: para sempre, só o número embaralhado (trava 1, DEC-025)
CREATE TABLE IF NOT EXISTS ml.bloqueios (numero_hmac text PRIMARY KEY, quando timestamptz NOT NULL DEFAULT now());

-- Os lotes: com "aprovar antes", nascem não liberados (trava 7)
CREATE TABLE IF NOT EXISTS ml.lotes (id bigserial PRIMARY KEY, missao_id bigint NOT NULL REFERENCES ml.missoes,
  codigo text NOT NULL UNIQUE, tipo text NOT NULL CHECK (tipo IN ('primeiro','retomada','recado')),
  liberado boolean NOT NULL, recusado boolean NOT NULL DEFAULT false, decidido_em timestamptz);

-- As mensagens: o texto fica no banco 6 meses; nas execuções do n8n, nada (trava 14)
CREATE TABLE IF NOT EXISTS ml.mensagens (id bigserial PRIMARY KEY, contato_id bigint NOT NULL REFERENCES ml.contatos,
  lote_id bigint REFERENCES ml.lotes, direcao text NOT NULL CHECK (direcao IN ('entrada','saida')),
  texto text, tipo text NOT NULL DEFAULT 'texto',
  estado text NOT NULL CHECK (estado IN ('recebida','na_fila','enviada','retida','descartada')),
  motivo text, criada_em timestamptz NOT NULL DEFAULT now(), enviada_em timestamptz);

CREATE TABLE IF NOT EXISTS ml.campos_extraidos (contato_id bigint PRIMARY KEY REFERENCES ml.contatos,
  preco numeric, prazo date, condicoes varchar(200), atualizado_em timestamptz NOT NULL DEFAULT now());
CREATE TABLE IF NOT EXISTS ml.pareceres (id bigserial PRIMARY KEY, missao_id bigint NOT NULL REFERENCES ml.missoes,
  texto text NOT NULL, citacoes jsonb NOT NULL DEFAULT '[]', criado_em timestamptz NOT NULL DEFAULT now());
CREATE TABLE IF NOT EXISTS ml.avisos_preferencias (missao_id bigint PRIMARY KEY REFERENCES ml.missoes,
  preferencia text);                                               -- vazia: ela decide (DEC-023)
CREATE TABLE IF NOT EXISTS ml.avisos (id bigserial PRIMARY KEY, missao_id bigint REFERENCES ml.missoes,
  evento text NOT NULL, canal text NOT NULL, enviado_em timestamptz NOT NULL DEFAULT now());
CREATE TABLE IF NOT EXISTS ml.comandos (id bigserial PRIMARY KEY, comando text NOT NULL, missao_id bigint,
  quando timestamptz NOT NULL DEFAULT now());                      -- sem o conteúdo do pedido

-- As funções (o corpo entra no PR de construção, com $fn$), uma por regra:
--   ml.liberar_envio(mensagem)   o T1 a T4 da seção 3 do fluxo: parar tudo, estado da missão, lote liberado,
--                                bloqueio, janela do Jean e horário do contato
--   ml.conferir_saida(mensagem)  emoji, se dizer humana, fechar e pagar, CNPJ e CPF, nomes fora do em_nome_de,
--                                dados do Jean fora da pode_dizer
--   ml.conferir_entrada(texto)   as 4 conferências fixas: sair, pessoa ou robô, para quem é, fechar
--   ml.registrar_saida(hmac)     o opt-out: grava o bloqueio, desativa o contato, para o envio ao grupo
--   ml.comparar(missao)          a regra fixa do parecer sobre os campos extraídos
--   ml.limpeza_diaria()          os 6 meses (DEC-025, DEC-031)
--   ml.aplicar_sql, ml.registrar_falha, ml.marcar_rodada, ml.publicar_manual
```

Também no 001: as visões que o Projeto lê, sem o texto das `mensagens` e sem os `bloqueios` (trava 9). Quem pode
lê-las depende da Q-017.

### Passo 5. As instruções do Projeto e o manual de orçamento (rascunho)

- [`manuais/projeto.md`](../../manuais/projeto.md): as instruções do Projeto "Maria Luísa" no app do Claude (o
  briefing, a pesquisa, os 6 comandos, o que ler e o que nunca fazer).
- [`manuais/orcamento.md`](../../manuais/orcamento.md): o manual do papel de orçamento, que a IA das conversas lê.

Os dois já passam no `verificar.mjs` (sem emoji, sem se dizer humana, a seção "pessoa ou robô" dizendo que é uma IA,
DEC-033). São rascunho: a cópia no banco só nasce quando o workflow 03 existir, e as primeiras missões acompanhadas os
corrigem por PR (DEC-006). Os fatos dos negócios do Jean entram no manual por PR, copiados dos repositórios (DEC-019).

**O que o Jean faz:** no app do Claude, criar o Projeto **"Maria Luísa"**, colar o texto do `manuais/projeto.md` nas
instruções e ligar só os conectores dela (Q-018).

### Passo 6. Os testes antes do primeiro envio de verdade (DEC-040, DEC-041)

**No banco, em todo PR** (Action "Testar o banco", num Postgres de teste, nunca no banco de verdade):

| Teste | O que confere |
| --- | --- |
| Limites fixos | O `ml.conferir_saida` retém: emoji, "sou humana" e parecidos, palavra de fechamento e pagamento, CNPJ, CPF, nome fora do `em_nome_de`, dado do Jean fora da `pode_dizer`; e deixa passar uma mensagem comum de orçamento |
| Entrada | O `ml.conferir_entrada` pega "não quero mais mensagens", "é robô?", "é pra quem?" e "pode fechar" antes da IA, com variações |
| Opt-out | Depois do `ml.registrar_saida`, o `ml.liberar_envio` recusa aquele número em qualquer missão e o grupo de onde veio; o "criar missão" recusa o contato |
| Aprovar antes | Mensagem de lote não liberado não sai, inclusive a retomada e o recado |
| Horário | Fora da janela do Jean ou do horário do contato, a mensagem fica na fila; a confirmação do opt-out sai |
| Parar tudo | Com `parado`, nada sai, nem a confirmação do opt-out |
| Contato sem origem | O banco recusa |
| 6 meses | A `ml.limpeza_diaria` apaga o texto, os campos, as citações e o número, e guarda o bloqueio |

**No n8n de verdade, antes de qualquer contato de fora** (uma **missão de teste** cujos contatos são só números do
Jean, Q-022):

1. **A conversa:** o Jean, do WhatsApp dele, faz o papel de fornecedor: responde, manda foto e áudio, pergunta "é
   robô?" (a resposta diz que é uma IA, DEC-033), "é pra quem?" (o `em_nome_de`), e "pode fechar?" (ela não fecha e
   avisa).
2. **O opt-out:** "não quero mais mensagens" bloqueia na hora, com uma confirmação; um novo "criar missão" com o mesmo
   número é recusado.
3. **O "parar tudo":** pelo Projeto; nenhuma mensagem sai até desligar.
4. **A queda do número:** desconectar o WhatsApp do chip (Aparelhos conectados); em até 5 minutos, o e-mail de reserva
   chega e os envios param; ao reconectar, voltam.
5. **As execuções:** a lista de execuções do n8n fica vazia depois dos testes (trava 14).
6. **Os comandos:** o conector "n8n Maria Luísa" mostra só os 6 (trava 15).
7. **O Projeto:** uma conversa nova no Projeto sabe onde a missão parou, sem ver o texto das mensagens (Q-017).

Só depois dos 7 itens verdes vem a primeira missão de verdade, acompanhada (DEC-006).

### Passo 7. A ordem das entregas e o gatilho para começar (DEC-035)

```mermaid
flowchart TD
    G{"Gatilho: piloto do Toada feito, chip e conta da API prontos"} --> P1["1. Passo 1: a infraestrutura"]
    P1 --> P2["2. Passo 2: o pipeline, com o 001 e os workflows 00 a 04"]
    P2 --> P3["3. Os comandos 10 a 15 e as conversas 20 a 23"]
    P3 --> P4["4. Os avisos 30 e 31 e o parecer 40 e 41"]
    P4 --> P5["5. Os manuais publicados e o Projeto criado"]
    P5 --> P6["6. Os testes do passo 6"]
    P6 --> P7["7. A primeira missão de verdade, acompanhada"]
```

- **O gatilho:** o piloto do Supabase no Toada feito (DEC-030; o que conta como feito é a Q-016), **e** o chip
  (DEC-027) **e** a conta da API do Claude (DEC-021) prontos. Antes disso, nada se constrói; o passo 1.1 (o usuário e
  o esquema) pode ser adiantado pelo orquestrador, porque não envia nada a ninguém.
- **Um PR por entrega** (3 a 6), cada um com o fluxo, as travas e a conferência; o 001 entra no PR da entrega 2. Cada
  entrega só começa depois do Merge da anterior.
- **A Fase 2 termina** quando a primeira missão de verdade chega ao parecer e o Jean decide. As correções dele viram
  PRs nos manuais (DEC-006).

## Questões abertas para o Jean

Todas com sugestão em [questoes-abertas.md](../questoes-abertas.md):

1. **Q-016** O que conta como "piloto do Supabase no Toada feito".
2. **Q-017** Como o Projeto lê o estado sem ver o texto dos terceiros.
3. **Q-018** "No Projeto, só os conectores dela": como garantir no app do Claude.
4. **Q-019** De qual conta e remetente sai o e-mail de reserva.
5. **Q-020** Como o webhook da Evolution prova ao n8n que é ela.
6. **Q-021** Que versão da Evolution fixar.
7. **Q-022** Quem faz o papel de fornecedor nos testes, além do Jean.
