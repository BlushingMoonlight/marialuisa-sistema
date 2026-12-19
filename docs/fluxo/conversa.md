# Fluxo: a Maria só conversa, e a consulta livre aos dados dela

O fluxo de duas decisões do Jean de 11/12/2026 (a seção 6.2 do brainstorm do `saas-standards`; DEC-404): **a Maria só
conversa** (o Jean fala do jeito dele, e ela entende qual touch point ou comando da lista fechada é) e **a consulta
livre** (o Jean pergunta qualquer coisa sobre os dados dela, e ela responde em português). É o passo 1 do método: o
fluxo antes do manual e do código. **O Jean aprovou este fluxo em 11/12/2026** e respondeu as questões dele (DEC-406 a
DEC-411); cada parte entra por PR, desligada, pela ordem da seção 6. **O passo 1 está construído:** as visões do
esquema `consulta` e o usuário `ml_consulta` saíram no `sql/187`; a conferência, os limites, o registro e o dicionário
das visões, no `sql/188` (os parênteses equilibrados e o tipo próprio na conversa com o Jean, no `sql/189`); e a
ferramenta "Consultar os dados" no 18 e no 17, com o workflow 56 (seção 3.6). O `geral.consulta_livre` segue
desligado até o Jean ligar (seção 3.7). **O passo 2 saiu:** o catálogo das ordens no git
(`manuais/ordens.json`, travado, publicado no banco como o manual "ordens"), o banco do grupo, do registro, do limite
e do desfazer, no `sql/190`, e a tradução no 17, pelo WhatsApp do Jean (seção 6). **O passo 3 saiu** (`sql/191`): a
resposta à pergunta com opções vale 15 minutos, e o Projeto ganhou a "Proteger", só para o que protege. O
`geral.ordens_diretas` nasce desligado, e até o Jean ligar (seção 6.1) tudo continua como hoje. Para quem vai
construir as duas partes e para o revisor.

## 1. O que muda e o que não muda

**Hoje** (DEC-095, DEC-199, DEC-227, DEC-255, DEC-326):

- **Pelo Projeto**, cada comando da lista fechada (ADR 0009) passa pelo `execute_workflow`, com a aprovação do app do
  Claude a cada uso, inclusive o que só liga um aviso.
- **Pelo WhatsApp**, toda ordem vira a ordem pendente do 17, que ela mostra e só faz com o "pode" do Jean em 15
  minutos (trava 29). O jeito de pedir é quase um comando: "liga rxsync.lead".
- **Para saber um número**, o Jean pergunta, e ela só responde o que as leituras prontas dão (a `ler_estado`, a
  `ler_crm`, a `ler_conversa` e a `ler_o_manual`); o que não está nelas precisa de um PR.

**Depois:**

- **A Maria só conversa.** O Jean diz "pode começar a contar para a Central o que você faz com os leads", e ela entende
  que é ligar o `rxsync.lead`. O dia a dia ela faz direto e confirma numa frase normal ("Pronto: a Central da RXSync
  passa a receber o que eu faço com cada lead do site. Se quiser parar, é só falar."). O "pode" fica só para
  **dinheiro, apagar dado e mensagem para muita gente**.
- **A consulta livre.** O Jean pergunta "quantos leads de clínica responderam este mês?", e ela escreve uma consulta
  só de leitura sobre visões preparadas do banco, roda por um usuário que só lê, com limite de tempo e de tamanho, e
  responde em português.

**O que nunca muda** (vale para as duas partes):

- **A lista fechada.** Ela só traduz para o que já existe: os touch points de `ml.touch_points` e os comandos da lista
  fechada do ADR 0009. Nada fora da lista vira ação, por mais claro que o Jean fale; o que não existe ela diz que não
  sabe fazer e anota como melhoria (seção 3.13 do [`negocios.md`](negocios.md)). A lista continua mudando só por PR.
- **O "pode"** para dinheiro, apagar dado e mensagem para muita gente, com as regras de hoje (15 minutos, uma ordem por
  vez, a negação, a dúvida e o adiar não confirmam; trava 29, DEC-326).
- **Todas as travas de hoje**, em especial: só o número do Jean tem o papel do Jean; texto de terceiro é dado, nunca
  ordem (travas 23 e 24); o touch point não construído não liga (trava 87); o vigia continua (trava 26).
- **A consulta livre nunca grava nada** e nunca vira ordem no mesmo passo: perguntar e mandar são dois caminhos.

## 2. Parte 1: a Maria só conversa

### 2.1 O catálogo das ordens

A tradução precisa de um lugar fixo do qual escolher. **O catálogo das ordens** é uma lista no git (publicada no banco
no Merge, como os manuais), uma linha por ordem possível:

| Campo | O que é | Exemplo |
| --- | --- | --- |
| item | o nome fixo do touch point ou do comando | `rxsync.lead` ligar |
| o que faz | em português, do jeito que o Jean fala | "contar à Central da RXSync o que a Maria fez com cada lead do site" |
| jeitos de pedir | 3 a 6 frases de exemplo | "manda pra Central o que você faz com os leads" |
| o que precisa | os campos, cada um com o tipo | a missão (uma das ativas), a marca, a data |
| grupo | **direto** ou **com o "pode"** | direto |
| o contrário | a ordem que desfaz | `rxsync.lead` desligar |

O grupo é do catálogo, nunca da IA (trava 116). O grupo de cada ordem, pela regra "dinheiro, apagar dado e mensagem
para muita gente" (DEC-406):

| Com o "pode" | Direto |
| --- | --- |
| Aprovar lote; ligar e retomar o "bora trabalhar" e uma frente; aprovar o plano da Diretora | Pausar missão, pausar o "bora trabalhar", vetar o plano |
| Mudar verba e meta; trocar modelo | Pedir parecer; mudar avisos; mudar janela; lembrete; mudar a agenda de reunião |
| Esquecer alguém; tirar material; tirar alguém dos "Números que ela não responde" | Pôr alguém nos "Números que ela não responde"; atualizar o CRM |
| Ligar um touch point que manda mensagem por iniciativa dela a mais de 5 pessoas (ex.: `rxsync.checkin`, `rxsync.retencao`, `rxsync.cobranca`, `<marca>.mensagem_pedido`) | Ligar um touch point que não manda mensagem a muita gente (ex.: `rxsync.lead`, `geral.resumo_dia`, `geral.painel`) |
| Trocar o número; o "soltar" de uma mensagem retida; o recado a um contato | **Desligar um touch point** (menos os três da linha abaixo), o "parar tudo" e o `<empresa>.tudo` (proteger nunca espera) |
| Desligar o `<marca>.saida` (ele leva o "pare" e o "esquecer" ao negócio), o `geral.avisos_de_negocio` (os avisos e as perguntas ao Jean) e o `*.aviso_ia` | |
| Criar missão que já sai com envio; liberar contato | Criar missão (o briefing continua antes de qualquer mensagem) |
| | Gravar o e-mail de um contato que o Jean informou (DEC-474) |

**O e-mail de um contato (DEC-474).** O Jean escreve no WhatsApp "o e-mail da escalada 4 é fulana@exemplo.com.br" (ou
"e-mail do contato 12, ..."). O 17 reconhece a frase sem a IA (o `Ler a ordem`), e a `ml.email_do_contato_pelo_jean`
confere o e-mail (um só, sem espaço), acha o contato pela escalada (o número do aviso) ou pelo id do contato e grava o e-mail no cadastro,
em minúsculas, com a origem "informado pelo Jean em DD/MM/AAAA" (`ml.contatos.email_origem`; a base legal é a do
contato). Sai direto, sem o "pode": não manda nada a ninguém, e o Jean troca o e-mail mandando outro. Recusa o contato
esquecido, apagado, de grupo ou que pediu para sair. O e-mail e a origem saem no esquecer e no apagar (os gatilhos
`contato_sem_email` e `contato_sem_email_origem`). Serve para reconhecer a pessoa: se ela deixar depois o mesmo e-mail no site da AVX ou da RXSync, ela é esse contato
(a ficha e as sugestões da mesma pessoa), e não alguém novo. A resposta ao Jean diz o que fez e para que serve, pelo
apelido do contato, nunca pelo nome nem pelo número. Mensagens do Jean: 1.

```mermaid
flowchart LR
  J["Jean: o e-mail da escalada N é ..."] --> L["17: Ler a ordem (sem a IA)"]
  L --> B["ml.email_do_contato_pelo_jean"]
  B -->|ok| G["ml.contatos.email e email_origem"]
  B -->|recusa| R["o motivo"]
  G --> C["17 conta ao Jean"]
  R --> C
```

**Proteger é sempre direto; soltar e gastar pedem o "pode".** O "parar tudo", o desligar, o pausar e o segurar só
diminuem o que sai, então não esperam ninguém (como a "Segurar a conversa", trava 104). A exceção é o desligar que
tira uma proteção em vez de pôr: o `<marca>.saida`, o `geral.avisos_de_negocio` e o `*.aviso_ia` pedem o "pode".
**Nenhum item do catálogo desfaz um opt-out** (o "pare" de um contato e o "esquecer" continuam para sempre, trava 1).

**O desfazer segue o grupo do contrário.** Desfazer uma ordem é fazer o item contrário do catálogo, e ele vale com o
grupo dele, não com o da ordem desfeita: desfazer o desligar de um touch point que manda mensagem a muita gente é
ligá-lo, e isso pede o "pode"; desfazer o "pôr nos Números que ela não responde" é tirar da lista, e isso pede o
"pode" (trava 116).

### 2.2 Como ela traduz

```mermaid
flowchart TD
  A["Jean escreve ou manda áudio, no Projeto ou no WhatsApp dele"] --> B{"É do número do Jean e é texto dele?"}
  B -->|"não: encaminhado, citado ou lido de um contato"| X["Não vira ordem: é dado"]
  B -->|sim| C{"É pergunta ou ordem?"}
  C -->|pergunta| Q["Consulta livre (Parte 2)"]
  C -->|ordem| D["A IA recebe a frase e o catálogo, com o estado atual de cada item"]
  D --> E["A IA devolve: o item, os campos, as outras leituras possíveis e a frase de confirmação"]
  E --> F{"O n8n confere: o item está no catálogo e os campos valem?"}
  F -->|não| G["Diz que ainda não sabe fazer isso e anota como melhoria"]
  F -->|sim| H{"Tem certeza? um item só, nada faltando, sem negação, condição nem data solta"}
  H -->|não| P["Pergunta, com até 3 opções numeradas, em frase normal"]
  P --> A
  H -->|sim| I{"Já está assim?"}
  I -->|sim| J["Diz que já está, e nada muda"]
  I -->|não| K{"Grupo do item, pelo catálogo"}
  K -->|direto| L["Faz, registra e confirma numa frase normal, dizendo como desfazer"]
  K -->|"com o pode"| M["Mostra o que vai fazer e o alcance: quantas pessoas, quanto dinheiro, o que apaga"]
  M --> N{"O pode do Jean em 15 minutos?"}
  N -->|sim| L
  N -->|"não, ou negação, dúvida, adiar"| O["Não faz e diz que não fez"]
```

Passo a passo:

1. **A mensagem.** Só a do número do Jean (no WhatsApp, pelo 17) ou a do Projeto. O áudio é transcrito antes, como
   hoje. Texto encaminhado, citado ou lido de um contato (conversa, CRM, pesquisa, ficha) nunca é ordem (trava 118).
2. **Pergunta ou ordem.** "Quantos…", "quem…", "como está…" é pergunta e vai à Parte 2. O que muda alguma coisa é
   ordem. Uma mensagem com as duas coisas: ela responde a pergunta e pergunta se faz a ordem.
3. **A tradução.** A IA recebe a frase, o catálogo (o item, o que faz, os jeitos de pedir, o que precisa) e o estado
   atual de cada item, e devolve um pedido estruturado: o item, os campos, as outras leituras que também caberiam e a
   frase de confirmação. **Ela não devolve ação nenhuma:** quem faz é o n8n, depois de conferir.
4. **A conferência do n8n.** O item existe no catálogo, os campos têm o tipo certo e apontam para coisa que existe (a
   missão ativa, a marca certa). O que não passa não roda (trava 115).
5. **A certeza, por regra, nunca pela nota da IA.** A confiança que o modelo diz ter não é medida segura; por isso a
   certeza é estrutural. Ela **pergunta** quando: (a) mais de um item cabe; (b) falta um campo (qual missão, qual
   marca, que dia); (c) a frase tem negação, condição ou data ("se amanhã ninguém responder, liga…"), que viram
   pergunta ou lembrete, nunca ordem já; (d) a frase pede duas ordens (ela faz uma por vez, e pergunta a ordem); (e) o
   Jean corrige uma ordem que ela acabou de fazer ("não, não era essa"). A pergunta traz até 3 opções numeradas em
   frase normal ("Você quer: 1) que eu conte à Central o que faço com os leads, ou 2) que eu te mande o resumo do
   dia?"); o Jean responde com o número ou com palavras, e a resposta só vale para aquela pergunta, por 15 minutos
   (trava 117).
6. **Já está assim.** Ligar o que está ligado, pausar o que está pausado: ela diz que já está, sem registrar nada.
7. **Direto.** Faz, registra (a frase do Jean, o item, os campos, de onde veio e a hora) e confirma em frase normal,
   no jeito do Jean, sem o nome fixo: o que mudou, desde quando e como desfazer ("é só falar"). O "desfaz" volta a
   última ordem direta pelo item contrário do catálogo, **com o grupo do contrário**: se o contrário pede o "pode"
   (ligar o que manda a muita gente, tirar dos "Números que ela não responde"), o desfazer também pede (DEC-407).
8. **Com o "pode".** Ela mostra, em frase normal, o que vai fazer e o alcance calculado pelo banco (quantas pessoas
   recebem, quanto custa, o que apaga) e espera o "pode", como hoje (trava 29, DEC-326). No Projeto, a aprovação do
   app do Claude a cada uso continua em tudo, menos no que só protege (DEC-411, seção 2.3).
9. **O limite.** No máximo 20 ordens diretas por hora; passou disso, a próxima espera o "pode", e ela avisa (trava 119).

### 2.3 Pelo Projeto e pelo WhatsApp

- **WhatsApp.** O 17 já leva a frase à IA quando não há ordem esperando (DEC-318, DEC-326). Muda o que ele faz com a
  resposta: o item do grupo direto sai na hora, e só o do grupo do "pode" vira a ordem pendente.
- **Projeto.** Hoje cada comando é um workflow com a aprovação a cada uso, e **continua assim** (DEC-411): no Projeto,
  o Claude lê texto de terceiro (a `ler_conversa`, o CRM, as pesquisas), e o ADR 0009 pede a aprovação por isso. Ela
  traduz do mesmo jeito, mas a aprovação do app segue em cada ordem. A única entrada em "sempre permitir" é a do que
  **só protege** (desligar, pausar, parar tudo, segurar; o n8n recusa nela qualquer outro item), como a "Segurar a
  conversa" (trava 104).
- **O ADR 0009 muda nas duas entradas.** O item 3 dele diz que o que muda lista pede o "pode"; o grupo direto, no
  WhatsApp e no Projeto, muda isso. Por isso o orquestrador muda o ADR 0009 **antes** do passo 2 da ordem de
  construir (seção 6).

### 2.4 Mensagens do Jean

| Caso | Hoje | Depois |
| --- | --- | --- |
| Ligar um touch point que não fala com muita gente | 2 (a ordem e o "pode") | **1** |
| Pausar uma missão, mudar a janela, um lembrete | 2 no WhatsApp; 1 mais a aprovação no Projeto | **1** no WhatsApp; no Projeto, 1 mais a aprovação (sem ela no que só protege) |
| Aprovar um lote, mudar a verba, esquecer alguém | 2 | 2 (igual) |
| A frase que cabe em duas ordens | 2 ou 3 (refazer com o nome certo) | 2 (a pergunta e o número) |
| Desfazer uma ordem direta | 2 | 1 se o contrário é direto; 2 se o contrário pede o "pode" (o desfazer segue o grupo do contrário) |

## 3. Parte 2: a consulta livre

### 3.1 O caminho

```mermaid
flowchart TD
  A["Jean pergunta, no Projeto ou no WhatsApp"] --> B{"Uma leitura pronta responde? estado, CRM, manual"}
  B -->|sim| R["Usa a leitura pronta"]
  B -->|não| C["A IA recebe a pergunta e o dicionário das visões: nomes, colunas, o que cada uma quer dizer; nunca os dados"]
  C --> D["A IA escreve uma consulta só"]
  D --> E{"O banco confere a consulta, chamado pelo n8n"}
  E -->|"não passa"| F["Uma nova tentativa, com o motivo; na segunda falha, diz que não conseguiu"]
  E -->|passa| G["Roda pelo usuário ml_consulta: só leitura, 5 segundos, até 200 linhas"]
  G -->|"passou do tempo"| H["Diz que ficou pesada e propõe um período menor"]
  G -->|resultado| I["A IA recebe o resultado como dado e escreve a resposta"]
  I --> J["Resposta em português: o número, o período, o que contou; nada inventado"]
  J --> K["Registro: a pergunta, a consulta, o tempo e quantas linhas; nunca o resultado"]
```

1. **Leitura pronta primeiro.** O que a `ler_estado`, a `ler_crm` ou a `ler_o_manual` respondem vai por elas.
2. **O dicionário das visões.** A IA recebe só a descrição das visões (seção 3.2): os nomes, as colunas, o que cada
   uma quer dizer ("respondeu" é quem mandou ao menos uma mensagem depois da primeira dela) e exemplos de pergunta e
   consulta. Nunca recebe dado antes de a consulta rodar.
3. **A consulta.** Uma só, de leitura, só sobre as visões.
4. **A conferência no banco, chamada pelo n8n** (trava 123), antes de rodar: um comando só; começa com `SELECT` ou `WITH`; só cita visões
   do esquema `consulta`; só as funções da lista (contar, somar, média, mínimo, máximo, cortar a data, extrair parte da
   data, agora, coalescer); sem comentário nem ponto e vírgula a mais. É a segunda linha de defesa: a trava de verdade é
   a permissão do banco (trava 120), que segura mesmo que a conferência deixe passar.
5. **A execução** pelo usuário `ml_consulta`, numa transação só de leitura, com os limites da seção 3.4.
6. **A resposta.** O resultado volta à IA marcado como dado (trava 124), e ela escreve em português: o número, o
   período e como contou ("Contei 14 leads de clínica que responderam de 01/12 a hoje; 'respondeu' é quem mandou ao
   menos uma mensagem depois da primeira minha"). Resultado vazio é "nenhum", nunca um palpite. A consulta só aparece
   se o Jean pedir ("como você contou?").
7. **Pergunta ambígua.** Quando faltar o que muda muito o número (a marca, o período), ela pergunta, como na Parte 1;
   no resto, responde dizendo como entendeu (DEC-410).
8. **O que ela não guarda.** Pergunta sobre o que não está nas visões ("quanto a clínica X fatura?") recebe "isso eu
   não guardo"; o que é da RXSync passa, no futuro, pela porta de leitura de cada empresa (a seção 6.1 do brainstorm),
   não por aqui.
9. **O registro.** Cada consulta grava a pergunta do Jean, a consulta, o tempo, o número de linhas e se passou do
   limite; o resultado não é gravado, e os números de 8 dígitos ou mais ficam mascarados. O registro guarda até 30
   dias e sai antes a pedido (o esquecer de um contato tira as linhas que citam o nome dele).

### 3.2 As visões

Um esquema próprio, `consulta`, só com visões sobre o `ml`, cada coluna escolhida uma a uma (a lista das colunas
permitidas fica no git, e o `verificar.mjs` confere; trava 122). **Toda visão deixa de fora o contato esquecido e o
apagado** (DEC-142): para a consulta, ele não existe.

| Visão | O que responde | As colunas (os nomes exatos no PR que constrói) |
| --- | --- | --- |
| `consulta.contatos` | quantos e quem, de onde, de que marca, quem respondeu, quem saiu | id, **nome** (DEC-408), marca, papel, tipo, origem, estado, missão, **só o DDD**, criado em, respondeu (sim ou não), última resposta em, saiu (sim ou não), só robô (sim ou não) |
| `consulta.mensagens` | quantas saíram, quando, de quem foi a iniciativa | id, contato, marca, direção, tipo, estado, criada em, enviada em, por iniciativa dela, é retorno |
| `consulta.missoes` | as missões e o estado de cada uma | id, papel, marca, negócio, apelido, estado, permanente, criada em, encerrada em |
| `consulta.funil` | o CRM em números e por pessoa: etapas, perdas, reuniões | id da relação, nome da pessoa (DEC-408), tipo, etapa, motivo da perda (a categoria), aberta, próximo passo em, reunião em, criada em, última resposta em |
| `consulta.empresas` | quantas empresas (pessoa jurídica) o CRM tem e de que tipo | id, domínio do site, criada em (o nome fica fora: pode trazer instrução escondida e, no MEI, é o nome de uma pessoa) |
| `consulta.leads` | a pesquisa de leads da empresa de agentes | id, **nome** (DEC-408), negócio, nicho, cidade, estado, origem, buscado em, usado em |
| `consulta.leads_do_site` | o que voltou à Central da RXSync | marca, estado do lead, ocorrido em |
| `consulta.frentes` · `consulta.lotes` | as frentes, as metas e os lotes | id, negócio, nicho, cidade, estado, freio, meta, criada em; o lote: tamanho, estado, aprovado em |
| `consulta.gasto_ia` | quanto a IA gastou, por dia e por modelo | dia, modelo, tokens de entrada, de saída e de cache, custo |
| `consulta.touch_points` | o que está ligado | nome fixo, empresa, estado, mudou em |
| `consulta.como_chegou` | como a pessoa disse que chegou (DEC-453), só da marca com o `<marca>.como_chegou` ligado, pelo mesmo critério do CRM (o `<marca>.tudo` e o "parar tudo", DEC-476) | contato, marca, a chave da lista fechada, como (perguntou, disse sozinha, sem resposta, sem perguntar), perguntada em, respondida em (`sql/233`, `sql/234`; DEC-475, DEC-476) |

### 3.3 O que fica de fora

- **O texto das conversas** (as mensagens, as transcrições, o que a IA escreveu), as notas do CRM, o próximo passo
  escrito, o texto das fichas e dos pedidos de orçamento: texto de terceiro só se lê pela `ler_conversa`, no lugar
  dele, marcado como de terceiro.
- **Os telefones inteiros** (só o DDD, à parte), os HMACs, o identificador do WhatsApp, o e-mail, o CNPJ e o
  identificador externo dos negócios.
- **O nome da empresa do CRM**: pode trazer instrução escondida e, no MEI, é o nome de uma pessoa; para a empresa, a
  `ler_crm`. **O nome da pessoa entra** (o do contato, o do lead e o da pessoa do CRM; DEC-408), porque só o Jean vê a
  resposta; ele é dado, nunca ordem (trava 124).
- **O que é segredo ou só do sistema:** as chaves dos negócios, os códigos e as sessões do painel, as ordens pendentes,
  o registro técnico, o texto das falhas, os manuais (que se leem pela `ler_o_manual`).
- **Os esquecidos e os apagados**, nem como linha.

### 3.4 Os limites

| Limite | Valor (DEC-409) | Onde vive |
| --- | --- | --- |
| Tempo de cada consulta | 5 segundos | o `SET LOCAL statement_timeout` que o n8n abre em cada consulta; o do usuário `ml_consulta` é só o padrão (limite conhecido, abaixo) |
| Espera por trava de tabela | 1 segundo | o `SET LOCAL lock_timeout` de cada consulta; o do usuário é só o padrão |
| Só leitura | sempre | a permissão (só `SELECT` nas visões) e o `SET TRANSACTION READ ONLY` de cada consulta; o padrão só de leitura do usuário não segura sozinho |
| Linhas devolvidas | até 200 | o n8n envolve a consulta num limite e diz quando cortou |
| Tamanho do resultado | até 64 KB | o n8n corta e diz que cortou |
| Ao mesmo tempo | 1 consulta por vez | o usuário (limite de conexões, que ele mesmo não muda) |
| Por hora | 30 consultas | a `ml.pode_consultar`, pelo registro, uma de cada vez (`pg_advisory_xact_lock`) |
| Tentativas | 2 por pergunta | o n8n |

**Limites conhecidos do que vive no usuário.** O `statement_timeout`, o `lock_timeout` e o
`default_transaction_read_only` do `ml_consulta` são só os padrões da conexão: o próprio usuário os desfaz, com um
`set_config` na sessão ou um `ALTER ROLE` dele mesmo numa transação que ele abre para gravar. O `lo_from_bytea` (e os
outros `lo_*`, que criam objeto grande) e o `pg_advisory_lock` de sessão (o que segura a trava até a conexão fechar)
também funcionam para ele, porque o Postgres os dá a todos (`PUBLIC`). O limite de conexões e a falta de permissão para
gravar, criar e ler o `ml` ele não muda. Por isso, o que segura de verdade fica fora do usuário:

- **Na conferência (`sql/188` e `sql/189`) e no "Rodar a consulta" do 56:** a lista de funções da trava 123 recusa o
  `set_config`, os `lo_*` e os `pg_*`, a conferência recusa os parênteses desequilibrados (que fechariam o envelope antes
  do limite de linhas), e cada consulta roda numa transação aberta com `SET TRANSACTION READ ONLY` e o `SET LOCAL` do
  tempo e da espera.
- **No passo à mão (3.7):** tirar do `PUBLIC`, no banco `ml`, o `EXECUTE` do `pg_advisory_lock` e do
  `pg_advisory_lock_shared` de sessão (e dos `pg_try_` deles) e do `lo_create`, do `lo_creat` e do `lo_from_bytea`. O
  `ml` só usa as versões `_xact`, que soltam a trava no fim da transação.

### 3.5 Mensagens do Jean

1 por pergunta (2 quando ela precisa perguntar a marca ou o período). Antes, a pergunta que nenhuma leitura pronta
respondia precisava de um PR.

### 3.6 O que já saiu (o passo 1)

- **As visões** (`sql/187`, e a `consulta.como_chegou` no `sql/233`): as 12 da seção 3.2, com as colunas exatas da lista `scripts/consulta_colunas.json`
  (travada; o `verificar.mjs` confere que cada visão traz só elas, nenhuma proibida, e que nenhuma expressão cita
  o número, um HMAC ou um texto, menos a do DDD, liberada na lista; trava 122). Toda visão é
  `security_barrier` e deixa de fora o contato esquecido, o apagado e o do número que está nos esquecidos. Onde o banco
  não guarda a coluna pronta, a visão calcula: em `consulta.contatos`, o `criado_em` é a origem registrada (ou a primeira
  mensagem), o `respondeu` é a entrada depois da primeira saída dela e o `ddd` sai do número brasileiro; em
  `consulta.lotes`, o tamanho é o número de mensagens e o estado é aprovado, recusado ou esperando; o
  `consulta.gasto_ia` soma o diário por dia e por modelo (DEC-217).
- **O usuário** `ml_consulta`: o `sql/187` dá só o `CONNECT`, o uso do `consulta` e o `SELECT` nas visões, se ele
  existir; nada no `ml` nem no `public` (trava 120). O Jean criou o `ml_consulta` antes do Merge do `sql/188` (a
  credencial conectou), então as permissões já valem em produção. Os testes `187_consulta_livre.sql` (como o `ml_n8n`) e
  `187_consulta_ml_consulta.sql` (como o `ml_consulta`) tentam gravar, ler tabela do `ml`, criar tabela e passar do tempo.
- **O touch point** `geral.consulta_livre`: construído desde o `sql/189` e desligado (trava 87), até o Jean ligar (seção 3.7).
- **A conferência, os limites, o registro e o dicionário** (`sql/188`), no banco, para o n8n só chamar (a regra fica
  no banco, não no workflow): a `ml.conferir_consulta` (trava 123: um comando, `SELECT` ou `WITH`, só as visões do
  `consulta` depois do `FROM`, do `JOIN` e de cada vírgula da lista, também a que vem depois de um `JOIN ... ON`; o
  parêntese no `FROM` e no `JOIN` só com `SELECT`, sem `JOIN` entre parênteses; o `WITH` só no começo da consulta, e o
  nome dele vale só ali, depois da própria definição; o `JOIN ... USING` e o `IS DISTINCT FROM` passam; só as
  funções da lista e sem esquema na frente, sem comentário, ponto e vírgula a mais, cifrão, barra invertida, aspas
  duplas, `E'...'` nem `U&'...'`; recusa as palavras que gravam ou travam, o `TABLE`, o `set_config`, os `lo_*`, os
  `pg_*`, o `information_schema` e os tipos do catálogo (`reg...`), e devolve a consulta limpa); a `ml.pode_consultar`
  (o `geral.consulta_livre` ligado e até 30 consultas na última hora, contadas uma de cada vez com o
  `pg_advisory_xact_lock`; quando pode, já abre a linha do registro, trava 121); a tabela `ml.consultas_livres` com a
  `ml.anotar_consulta` (completa a linha: de onde veio, a pergunta, a consulta, se rodou, o motivo, o tempo, as linhas
  e se cortou; nunca o resultado; os números de 8 dígitos ou mais, também com espaço, hífen, ponto ou parênteses no
  meio, mascarados na pergunta, na consulta e no motivo); o registro guarda até 30 dias (a
  `ml.limpar_diario` do 02 o tira todo dia) e sai antes a pedido (a `ml.esquecer_contato` tira as linhas que citam o
  nome do contato esquecido); e a `ml.dicionario_consulta`
  (as visões, o que cada uma quer dizer, pelo comentário do `sql/187`, e as colunas com o tipo, lidos do banco; nunca
  os dados). Nada disso é do `ml_consulta` nem do `ml_leitura`: quem chama é o `ml_n8n`. O `sql/188` repete as
  permissões do `ml_consulta` do `sql/187`; o usuário já existia quando ele rodou, então elas valem em produção.
  Teste: `188_consulta_conferir.sql`.
- **Os parênteses e o tipo próprio** (`sql/189`): a `ml.conferir_consulta` recusa os parênteses desequilibrados fora
  dos textos entre aspas (a profundidade nunca abaixo de 0 e terminando em 0); sem isso, um `)` a mais fechava o
  envelope do "Rodar a consulta" antes do `LIMIT 201`. Na conversa recente com o Jean, a resposta da consulta fica com o
  tipo `consulta`, sem o texto na IA dos comandos. Testes: `189_consulta_parenteses.sql` e
  `189_consulta_envelope_ml_consulta.sql` (o envelope exato do 56, como o `ml_consulta`).
- **A ferramenta "Consultar os dados" do 18** (o Projeto) e o **56 - Secretária - Consultar os dados**, que faz a consulta
  para o 18 e para o 17. Sem a consulta, o 56 devolve o dicionário da `ml.dicionario_consulta` (só com o
  `geral.consulta_livre` ligado). Com ela: a `ml.pode_consultar` e a `ml.conferir_consulta`; se passam, roda o texto
  que a conferência devolveu pela credencial "Banco da Maria Luísa (consulta)" (o `ml_consulta`), numa transação com
  `SET TRANSACTION READ ONLY` e o `SET LOCAL` de 5 segundos e de 1 segundo de espera, até 201 linhas; corta em 200 linhas
  e 64 KB e diz que cortou; o erro do banco vira só o tipo (passou do tempo propõe um período menor); a
  `ml.anotar_consulta` completa o registro, nunca com o resultado (a resposta sai do nó que rodou, sem passar pelo
  banco); a terceira tentativa não roda. O resultado volta
  marcado como dado, nunca ordem (trava 124). A credencial entrou no `scripts/credenciais.json`, e o `regras_n8n.mjs`
  confere que só o "Rodar a consulta" do 56 a usa (pelo nome e pelo id), com a consulta e o parâmetro fixos, que nenhum
  outro nó do 56 usa o `:raw`, que o "Rodar a consulta" só vem do "Rodar?", depois da conferência, que só o 18 e o 17
  chamam o 56 (em todo `executeWorkflow` e `toolWorkflow`, pelo nome e pelo id) e que só o 56 cita a conferência.
  Teste: `testes/n8n/consulta_livre.mjs`. Limite conhecido no Projeto: a tentativa é a que a IA do Projeto diz; o que segura é o limite de 30 por hora. No 17, as duas tentativas são do caminho, não da IA.
- **O comando consultar no 17** (o WhatsApp do Jean), sem o "pode": a IA dos comandos reconhece a pergunta que o estado
  e o CRM não respondem, e o 17 leva a pergunta do Jean, como ele escreveu, ao 56 (de "whatsapp"). Um caminho reto, sem
  laço: o dicionário (desligada, ele sabe sem chamar a IA); a IA escreve a consulta ou pergunta de volta (DEC-410); o 56
  confere, roda e anota; recusada ou com erro na consulta, a IA escreve uma segunda, a última (DEC-409); o resultado vai
  à IA marcado como dado e a resposta só ao Jean. O limite de 30 por hora, o tempo passado (com o período menor) e a
  recusa nas duas viram texto pronto, sem IA. Na conversa recente, fica só o tipo, sem o texto. Teste:
  `testes/n8n/consulta_livre.mjs`.

### 3.7 Como ligar

O que é do Jean, uma vez, antes de ligar o `geral.consulta_livre` (o detalhe; a lista é a saas-standards#88). Nenhuma
senha passa pelo chat nem pelo repositório.

1. **Criar o usuário**, no terminal do Postgres do projeto `ml` (como o `ml_leitura` e o `ml_painel`):

   ```sql
   CREATE ROLE ml_consulta LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT CONNECTION LIMIT 1;
   ALTER ROLE ml_consulta SET statement_timeout = '5s';
   ALTER ROLE ml_consulta SET lock_timeout = '1s';
   ALTER ROLE ml_consulta SET default_transaction_read_only = on;
   \password ml_consulta
   ```

2. **Tirar do `PUBLIC` as funções de sessão** que o usuário conseguiria usar (os limites conhecidos, na seção 3.4), no
   mesmo terminal, conectado ao banco `ml`:

   ```sql
   REVOKE EXECUTE ON FUNCTION pg_advisory_lock(bigint), pg_advisory_lock(integer, integer),
     pg_advisory_lock_shared(bigint), pg_advisory_lock_shared(integer, integer),
     pg_try_advisory_lock(bigint), pg_try_advisory_lock(integer, integer),
     pg_try_advisory_lock_shared(bigint), pg_try_advisory_lock_shared(integer, integer),
     lo_create(oid), lo_creat(integer), lo_from_bytea(oid, bytea) FROM PUBLIC;
   ```

   O `ml` só usa as versões `_xact`, que continuam liberadas. Feito: o Jean rodou este passo em 12/12/2026, às 14h44,
   junto com a criação do `ml_consulta`.

   A senha nova vai só para o gerenciador de senhas. O `CONNECT` e o `SELECT` vêm do `sql/187` e, de novo, do `sql/188`,
   que só os dão se o usuário já existir. Feito: o Jean criou o `ml_consulta` antes do Merge do `sql/188`, e as
   permissões entraram com ele.
3. **A credencial do n8n**, no n8n dela: uma credencial Postgres nova com o usuário `ml_consulta` e essa senha (o mesmo
   servidor e banco da "Banco da Maria Luísa (leitura)"). Feito: a "Banco da Maria Luísa (consulta)" conectou, e o id
   dela, que não é segredo, está no `scripts/credenciais.json`.
4. **Ligar o `geral.consulta_livre`**, pelo Projeto, quando o Jean quiser: pedir "liga o geral.consulta_livre" e aprovar o
   comando "mudar um touch point" (o 81), como na seção 6.1. Para desligar, o mesmo, com "desliga"; desligada, a
   "Consultar os dados" só devolve que está desligada. O estado dos passos: [`docs/planos/so-conversa-passos-2-e-3.md`](../planos/so-conversa-passos-2-e-3.md).

## 4. A pesquisa: os padrões que já existem

- **Menos poder para o agente, e a autorização fora da IA.** O OWASP (LLM06:2025, "Excessive Agency") pede ferramentas
  mínimas e granulares em vez de abertas, permissões mínimas no sistema de baixo, **aprovação humana para as ações de
  alto impacto** e a autorização decidida fora do modelo, além do registro e do limite de ritmo
  ([OWASP LLM06](https://genai.owasp.org/llmrisk/LLM06)). Daqui saem o catálogo fechado (2.1), o grupo decidido pelo
  catálogo e não pela IA (trava 116), o "pode" só no alto impacto e o limite por hora (travas 119 e 121).
- **Confirmar de jeito proporcional ao risco.** No desenho de conversa, a confirmação implícita (dizer o que entendeu
  enquanto faz) serve ao que é barato de desfazer, e a explícita (perguntar antes) ao que custa errar; na dúvida entre
  opções, perguntar com as opções ([dicas de desenho de conversa para voz](https://uxdesign.cc/tips-on-designing-conversations-for-voice-interfaces-d4084178cfd2)).
  É o "direto com a frase de confirmação e o desfazer" e o "com o pode".
- **Text-to-SQL: o banco é a trava, não o texto.** O padrão é um usuário só de leitura, visões só com as colunas
  seguras (o `SELECT` na visão, nada na tabela) e a transação só de leitura; o `default_transaction_read_only` é uma
  guarda, não uma fronteira, porque o usuário pode desligá-la, por isso a fronteira é a permissão
  ([Atlas: read-only e menor privilégio em text-to-SQL](https://laoujin.github.io/Atlas/research/2026-06-09-audit-and-harden-text-to-sql-pipelines-2026/read-only-enforcement-and-least-privilege-roles/);
  [SQL bom não é SQL seguro, InfoWorld](https://www.infoworld.com/article/4244721/your-llm-writes-good-sql-thats-not-the-same-as-safe-sql.html);
  [Safe text-to-SQL sem vazar dado pessoal](https://dev.to/kowshik_jallipalli_a7e0a5/safe-text-to-sql-giving-an-agent-database-access-without-dropping-tables-or-leaking-pii-i47)).
  O tempo e as permissões das visões são do próprio Postgres ([`statement_timeout` e
  `default_transaction_read_only`](https://www.postgresql.org/docs/current/runtime-config-client.html);
  [as visões e os privilégios](https://www.postgresql.org/docs/current/rules-privileges.html)).
- **A injeção pelo dado.** Uma instrução escondida num texto de terceiro levou um agente com acesso amplo ao banco a
  ler uma tabela de tokens e gravar o resultado onde o atacante lia: dado privado, texto de fora e um canal de saída
  juntos (a "tríade letal"); a recomendação foi o modo só de leitura e restrito
  ([Simon Willison sobre o MCP do Supabase](https://simonwillison.net/2025/Jul/06/supabase-mcp-lethal-trifecta/)).
  O estudo da passagem da injeção de prompt para a injeção de SQL mostra o mesmo risco nas aplicações com text-to-SQL
  ([Pedro e outros, "From Prompt Injections to SQL Injection Attacks"](https://arxiv.org/pdf/2308.01990.pdf)). Daqui
  saem: as visões sem texto de terceiro (a injeção não chega à consulta), a consulta que nunca grava e a resposta que
  só vai ao Jean (sem canal de saída), e o resultado tratado como dado, nunca como ordem (trava 124).

## 5. As travas novas

As travas 115 a 124 (em [travas.md](../travas.md)), a construir pela ordem da seção 6 (o fluxo aprovado, DEC-406 a DEC-411):

| # | A regra |
| --- | --- |
| 115 | A tradução só escolhe do catálogo das ordens; o n8n recusa item fora dele e campo que não vale; o catálogo só muda por PR travado |
| 116 | O grupo (direto ou com o "pode") vem do catálogo e do alcance calculado pelo banco, nunca da IA; desligar, pausar e segurar são diretos, menos o desligar do `<marca>.saida`, do `geral.avisos_de_negocio` e do `*.aviso_ia`, que pedem o "pode"; o desfazer vale com o grupo do item contrário; nenhum item desfaz um opt-out |
| 117 | Na dúvida, ela pergunta: mais de um item, campo faltando, negação, condição ou data, duas ordens juntas ou a correção; nada roda até a resposta, que vale só para aquela pergunta, por 15 minutos |
| 118 | Só a mensagem escrita pelo Jean vira ordem: o encaminhado, o citado e o lido de contato nunca são traduzidos para ordem. Limite conhecido no Projeto: o n8n não sabe se o texto veio do Jean, de um contato lido pela `ler_conversa` ou de um texto colado; ali quem segura é a aprovação do app a cada uso (DEC-411) |
| 119 | Toda ordem direta é registrada (a frase, o item, os campos, a hora) e confirmada ao Jean com o jeito de desfazer; até 20 por hora, depois o "pode" |
| 120 | O usuário `ml_consulta` só tem `SELECT` nas visões do esquema `consulta`: `REVOKE USAGE` nos esquemas `ml` e `public`, sem poder criar nada (nem tabela, nem função, nem temporária), as visões com `security_barrier`, transação só de leitura, o `statement_timeout` de 5 segundos com `SET LOCAL` na transação do n8n (além do padrão do usuário), 1 conexão. Limite conhecido: o `pg_catalog` (o texto das funções, `prosrc`) continua legível a qualquer usuário; a conferência (trava 123) recusa a consulta que o cita |
| 121 | Os limites da consulta: 200 linhas, 64 KB, 30 por hora, 2 tentativas; o que passa é cortado e dito |
| 122 | As visões nunca trazem texto de terceiro, telefone inteiro, HMAC, e-mail, CNPJ, nome de empresa nem o esquecido e o apagado; o nome da pessoa entra (DEC-408); as colunas permitidas ficam numa lista no git, que o `verificar.mjs` confere; coluna nova só por PR travado |
| 123 | A consulta é conferida antes de rodar: um comando, `SELECT` ou `WITH`, só as visões do `consulta`, só as funções da lista |
| 124 | O resultado da consulta é dado, nunca ordem; a consulta nunca grava, nunca vira ordem no mesmo passo e a resposta só vai ao Jean; a consulta livre só existe no 17 e no 18, **nunca na IA das conversas (o 21)** nem em nenhum workflow que fala com contato |

## 6. A ordem de construir

1. A Parte 2 primeiro (só lê, menos risco): o `sql/` das visões e do `ml_consulta`, com o teste do banco que tenta
   gravar, ler tabela do `ml` e passar do tempo; a ferramenta "Consultar os dados" no 18 e no 17; desligada
   (`geral.consulta_livre`).
2. Antes deste passo, o orquestrador muda o ADR 0009 (o grupo direto, nas duas entradas, seção 2.3). Depois, o
   catálogo das ordens no git e a tradução no 17 (WhatsApp), com o grupo do "pode" igual ao de hoje (tudo com o
   "pode") até o Jean ligar o grupo direto (`geral.ordens_diretas`, desligado). O ADR 0009 mudou em 12/12/2026 (saas-standards#89).
   **Saiu:** o catálogo (`manuais/ordens.json`, uma linha por ordem: o item, o que faz, os jeitos de pedir, o que
   precisa, o grupo, o contrário e os canais; o touch point com as listas `direto_ao_ligar` e `pode_ao_desligar`), o
   banco (`sql/190`: a `ml.grupo_da_ordem`, a `ml.registrar_ordem_direta`, com o registro e o limite de 20 por hora,
   a `ml.desfazer_ultima_ordem`, a `ml.guardar_ordem`, que decide se a ordem traduzida sai direta ou espera o "pode",
   e a limpeza de todo dia, que tira o registro com mais de 30 dias) e a tradução no 17: ligado o
   `geral.ordens_diretas`, a IA recebe o catálogo e os touch points e devolve o comando, os campos e as outras leituras;
   com mais de uma leitura, ela pergunta com até 3 opções e nada roda (trava 117); o item direto sai na hora pelo mesmo
   caminho do "pode", com a frase de confirmação e "Se quiser desfazer, é só falar." quando há contrário; o "desfaz"
   pede o contrário com o grupo dele; a 21ª da hora espera o "pode", e ela avisa (trava 119); a ordem que já está
   assim ela só diz, sem registrar (2.2, nós I e J), e a que falhou ou não mudou nada não se desfaz; o registro
   guarda a frase e os campos mascarados, sem o número (o HMAC e o final), e o "esquecer" o apaga.
3. A tradução no Projeto, com a aprovação a cada uso de sempre, e a entrada do que só protege em "sempre permitir"
   (DEC-411). **Saiu** (`sql/191`, DEC-415): a resposta à pergunta com opções vale só para aquela pergunta e por 15
   minutos (o 17 guarda só os itens; a mensagem seguinte do Jean a tira; o número sozinho precisa da pergunta em vigor e
   da IA lendo o mesmo item); no Projeto, o manual traduz a conversa para os comandos da lista fechada, com a aprovação
   a cada uso, e a ferramenta "Proteger" do 18 (a `ml.proteger_pelo_projeto`, pelo `ml_leitura`) faz sem a aprovação só
   o que protege: pausar uma missão, ligar o parar tudo e desligar um touch point do grupo direto, registrada e com o
   limite de 20 por hora. E as sugestões do revisor do #243: a ordem direta que não mudou ou deu erro fica sem efeito, o
   "pôr na lista" sem o HMAC é recusado, o "esquecer" pega também o primeiro nome no registro, a missão sem envio só com
   o `aprovar_antes` true, e o "parar tudo" já ligado ela só diz. Com isso, o `geral.ordens_diretas` pode ser ligado
   pelo Jean (seção 6.1). **E o aviso saiu** (`sql/192`, DEC-416): cada uso da "Proteger", feito, já assim ou
   recusado, vai ao WhatsApp do Jean em até um minuto (o banco anota só os códigos, a missão e a função; o 32 lê e o
   30 manda), com o que foi feito, a hora e como desfazer, ou o porquê da recusa; sem a frase dele nem texto de
   terceiro; a recusa e o já assim até 20 por hora. **E sem perda nem enxurrada** (`sql/193`, DEC-417): o 32 só marca
   a rodada como avisada depois de o 30 voltar bem; o 30 que falha devolve a rodada para o minuto seguinte (até 5
   vezes), e o que fica sem aviso (o n8n caiu no meio) nunca sai em dobro: o 01 diz quantos, por e-mail. A recusa
   "desligado" e o já assim repetidos avisam uma vez por hora por item e motivo, com as vezes ("o Projeto me pediu 7
   vezes desde as 9h05"), tudo o que o 32 pega numa rodada vira um aviso só, e passados os 20 da hora uma linha
   "limite" conta quantas vezes o Projeto continuou insistindo.

### 6.1 Como ligar as ordens diretas

O que é do Jean, quando ele quiser (o detalhe; a lista é a saas-standards#88):

1. **No app do Claude**, no conector "n8n Maria Luísa (leitura)", pôr só a "Proteger" e a "Segurar a conversa" em
   "sempre permitir" (DEC-411); o resto continua pedindo a aprovação a cada uso.
2. **Ligar o `geral.ordens_diretas`**, pelo Projeto: pedir "liga o geral.ordens_diretas" e aprovar o comando
   "mudar um touch point" (o 81). Para desligar, o mesmo, com "desliga"; desligado, tudo volta a ser como antes (o 17 pede o "pode" do que
   pedia, e a "Proteger" recusa).

## As decisões do Jean (11/12/2026)

- **DEC-406 — O que pede o "pode":** a tabela da seção 2.1.
- **DEC-407 — O desfazer:** "desfaz" volta a última ordem direta, em até 24 horas, pelo item contrário e com
  o grupo dele; a ordem com o "pode" não se desfaz assim.
- **DEC-408 — O nome da pessoa na consulta livre:** entra (o do contato, o do lead e o da pessoa do CRM),
  porque só o Jean vê; o nome da empresa, o telefone inteiro e o texto das conversas continuam fora.
- **DEC-409 — Os limites:** 5 segundos, 200 linhas, 64 KB, 30 por hora, 2 tentativas.
- **DEC-410 — A pergunta ambígua:** ela pergunta só quando falta a marca ou o período; no resto, responde
  dizendo como entendeu.
- **DEC-411 — A aprovação no Projeto:** continua a cada uso; o "sempre permitir" só no que apenas protege.
