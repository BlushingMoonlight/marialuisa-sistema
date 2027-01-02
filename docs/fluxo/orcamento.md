# Missão de orçamento: o fluxograma

O fluxo completo da primeira missão da Maria Luísa (DEC-001): pedir preço a fornecedores, conversar com todos, comparar
e entregar um parecer. Para quem escreve o manual de orçamento e monta o servidor (Fase 2, DEC-030). É fluxo e dados,
sem visual ([LEIA-ME.md](LEIA-ME.md)).

Onde o Jean não decidiu um detalhe (lembrete, foto, áudio, grupo, quando avisar), ela decide como uma pessoa decidiria,
conforme a conversa pedir (DEC-023, DEC-029). As travas valem sempre ([travas.md](../travas.md)).

## 1. Os estados da missão

```mermaid
stateDiagram-v2
  state "Aguardando aprovação" as aguardando
  state "Em andamento" as em_andamento
  state "Parecer pronto" as parecer_pronto
  [*] --> briefing: Jean pede no Projeto
  briefing --> pesquisa: briefing fechado
  pesquisa --> aguardando: Jean quis aprovar antes
  pesquisa --> em_andamento: Jean não quis aprovar
  aguardando --> em_andamento: aprovar lote
  aguardando --> encerrada: aprovar lote, recusando
  em_andamento --> pausada: pausar missão
  pausada --> em_andamento: pausar missão, retomando
  em_andamento --> parecer_pronto: todos têm resposta final, prazo venceu ou pedir parecer
  parecer_pronto --> em_andamento: criar missão com origem, a retomada
  parecer_pronto --> encerrada: pausar missão, encerrando
  pausada --> encerrada: pausar missão, encerrando
  em_andamento --> encerrada: pausar missão, encerrando
  encerrada --> [*]
```

**Os comandos e as transições.** Só existem os comandos da lista fechada do ADR 0009: os 8 (DEC-013, DEC-028,
DEC-060, DEC-094). O Projeto ainda lê o estado e uma conversa pelo workflow 18, no mesmo conector dos comandos (DEC-066, DEC-628); ler não muda nada. Cada
transição cabe num comando, por um campo dele:

| Comando | Campo | O que faz |
| --- | --- | --- |
| criar missão | `origem` (opcional), a mensagem do lote | Cria a missão e põe a mensagem do lote na fila (DEC-080). Com `origem`, põe um **lote novo na missão de origem** (DEC-031): a retomada (de "parecer pronto" volta a "em andamento") ou um recado do Jean a um contato no meio da missão. Missão encerrada não se retoma |
| aprovar lote | `lote_id`, `decisao` (aprovar ou recusar) | Libera o lote que o Jean viu, pelo número do lote, sem código nenhum (DEC-170); recusar o primeiro lote encerra a missão, recusar um lote seguinte só descarta aquele lote (DEC-031) |
| pausar missão | `acao` (pausar, retomar ou encerrar), `agradecer` (sim ou não), `escolhidos`, a mensagem do agradecimento | Pausa, retoma ou encerra; ao encerrar, `agradecer` manda o agradecimento a todos os contatos com resposta, menos os `escolhidos`; sem a mensagem, recusa (DEC-080) |
| parar tudo | `ligado` (sim ou não) | Liga ou desliga a parada geral |
| pedir parecer | a missão | Gera o parecer na hora |
| mudar avisos | a missão, a preferência | Muda como e quando o Jean é avisado naquela missão; não envia nada a ninguém |
| números que ela não responde (o 7º, DEC-060) | `acao` (incluir ou tirar), o número | Muda a lista; só o Jean, pelo Projeto ou pelo WhatsApp dele (com o "pode", DEC-061, DEC-097) |
| mudar janela (o 8º, o workflow 19, DEC-094) | a missão, a `janela` (início e fim; os dias, opcional) | Muda a hora em que ela toma a iniciativa naquela missão; a fila da missão é reavaliada na hora, e o que couber sai pelas travas de sempre. Recusa a missão que não existe, a encerrada e a janela que não vale. Pelo WhatsApp do Jean, com o "pode" |

**Regras da missão:**

- Ela nunca encerra fechando negócio: encerrar é sempre decisão do Jean. A missão sem movimento há 5 dias (fora a
  secretária) vira a pergunta "Encerro?" ao Jean, das 8h às 21h, junto com as outras paradas num aviso só (DEC-616), e se repete a cada 5 dias enquanto ela continuar parada; ela não
  encerra sozinha (DEC-165).
- **Cada número fica em no máximo uma missão ativa** (uma restrição do banco); ativa é qualquer missão que não esteja
  encerrada (DEC-031).
- **Com "aprovar antes", todo lote espera o "aprovar lote"**, inclusive a retomada e o recado (DEC-031). O lembrete a
  quem não respondeu não é lote: sai sozinho, pelas travas de sempre (DEC-166).
- "Todos têm resposta final" quer dizer: cada contato está em `proposta_recebida`, `sem_resposta`, `saiu` ou
  `nao_atende` (DEC-175).
- Não há limite fixo de contatos nem de mensagens: quantos e em que ritmo é o que o Jean mandar (DEC-020, DEC-031).

## 2. Briefing e pesquisa (no Projeto)

```mermaid
flowchart TD
  P["Jean escreve o pedido no Projeto"] --> L["Ela lê o estado: missões ativas e o manual de orçamento"]
  L --> F{"Falta algo do briefing?"}
  F -->|"sim"| Q["Ela pergunta só o que falta, de uma vez"]
  Q --> R["Jean responde"]
  R --> F
  F -->|"não"| A{"Jean disse se quer aprovar antes?"}
  A -->|"não disse"| QA["Ela pergunta, com naturalidade, se ele quer ver a lista e a primeira mensagem"]
  QA --> R
  A -->|"disse"| B["Briefing fechado"]
  B --> PE["Pesquisa: mercado, fornecedores, concorrentes, abordagem"]
  PE --> LI["Lista de fornecedores com a origem e o horário de atendimento de cada um"]
  LI --> HO["Sem a janela do Jean, vale a padrão (DEC-263); o horário de cada contato vale junto"]
  HO --> M["Primeira mensagem, pelo manual, sem falar do Jean"]
  M --> C["Comando criar missão"]
  C --> X{"O n8n confere: briefing completo, número bloqueado, número já em missão ativa, número vindo de uma conversa, horário"}
  X -->|"algum problema"| VOLTA["Recusa o contato e diz por quê (a posição e o motivo); o Projeto lê e mostra ao Jean"]
  X -->|"tudo certo"| G[("Grava missão, contatos e o primeiro lote")]
```

- O Projeto não lê a lista de bloqueados (é dado de terceiros): quem tira os bloqueados é o n8n, no "criar missão".
- O n8n recusa um número que só apareceu dentro do texto de uma conversa: o número de um contato vem da pesquisa, não
  do que um terceiro escreveu.
- Os fatos dos negócios do Jean (preços, produtos, prazos) vêm do manual, não dos repositórios: o Projeto não tem o
  conector do GitHub (DEC-019).

O que o briefing fecha (DEC-004), e onde fica:

| Item | Exemplo inventado | Grava em |
| --- | --- | --- |
| Objetivo | "orçamento de 200 camisetas com logo" | `missoes.objetivo` |
| Público | "confecções da Grande Florianópolis" | `missoes.publico` |
| Preço ou faixa | "até R$ 30 por peça" | `missoes.faixa` (ela pode dizer, DEC-019) |
| Prazo | "decidir até sexta; entrega em 20 dias" | `missoes.prazo_decisao`, `missoes.prazo_entrega` |
| Tom | "direto" | `missoes.tom` (sobre a personalidade da DEC-017) |
| O que pode dizer do Jean | por padrão, nada (DEC-018) | `missoes.pode_dizer` |
| Em nome de quem | o contexto verdadeiro que ela sugere e o Jean confirma ao fechar o briefing (DEC-004): o Jean, a AVX, o RXSync ou o negócio da missão (DEC-032) | `missoes.em_nome_de` |
| Aprovar antes | "quero ver a lista e a primeira mensagem" | `missoes.aprovar_antes` |
| Avisos | se o Jean não disser, ela decide (DEC-023) | `avisos_preferencias` |
| Horário | a janela que o Jean mandar ou, sem ela, a padrão: de segunda a sexta, das 8h às 19h, e no sábado, das 8h às 12h (DEC-263), junto com o horário de cada contato (DEC-026, DEC-031); o lote aprovado antes sai na abertura da janela, e, se ela ficou fora do ar, o Jean é avisado na volta (DEC-172) | `missoes.janela`, `contatos.horario_atendimento` |
| Ritmo e quantidade | o que o Jean mandar; senão, ela decide como uma pessoa (DEC-020, DEC-029) | `missoes.ritmo` |

## 3. A execução: cada mensagem que sai (no n8n)

Toda mensagem da IA, das respostas fixas e da primeira abordagem passa pela fila e pelas travas, nesta ordem. A única
que tem caminho próprio é a confirmação do opt-out (seção 4). **A janela e o horário valem só para a iniciativa dela**
(a primeira mensagem de uma missão nova, a rodada nova, o lembrete); a resposta a quem escreveu e o que o Jean manda (o
recado, o agradecimento) saem na hora, com a missão em andamento (DEC-093, DEC-097). Antes de cada envio, ela mostra o "digitando..." por um tempo proporcional
ao tamanho da mensagem, de 4 a 20 segundos; o 22 manda uma de cada vez, da mais velha para a mais nova, para a ordem
não trocar, e o comando do Jean chama o 22 na hora (DEC-097). O texto sai sem dois-pontos, travessão, aspas angulares
e reticências (DEC-098); a resposta da IA sai também sem asterisco, lista, "Claro!" e o ponto final da última frase (o
guia de tom, DEC-127); antes de gravar, o acabamento do 21 troca as construções formais pelas do guia, quebra a mensagem longa,
às vezes começa com minúscula e tira o ponto final de cada mensagem, sem mexer em número, preço, hora nem nome (DEC-143); no registro formal (o `tom` formal do briefing, ou o contato que escreve "senhor", "senhora" ou "prezado"), sem o "tô", o "tá", o "pro" e a minúscula (DEC-156). Ela só pede desconto se o briefing mandar, uma vez, sem citar valor nem faixa (DEC-159). A resposta da IA pode vir em até três mensagens, separadas por uma linha em branco: elas entram na fila na ordem e saem
uma depois da outra, cada uma com o "digitando..."; a parte retida segura as outras. **Entre duas partes, um intervalo de
pessoa** (DEC-195): a parte seguinte só sai depois de a anterior sair e de um intervalo do tamanho do texto, nunca no
mesmo segundo; na iniciativa dela, se a pessoa responder à primeira, ou se a primeira saiu há mais de 2 horas, a
seguinte fica de fora.

```mermaid
flowchart TD
  E["Mensagem pronta para sair, no ritmo do lote"] --> T1{"Parar tudo ligado?"}
  T1 -->|"sim"| GUARDA["Fica na fila, guardada"]
  T1 -->|"não"| T2{"Missão em andamento?"}
  T2 -->|"pausada, aguardando ou parecer pronto"| GUARDA
  T2 -->|"encerrada"| DESC["Descarta e registra"]
  T2 -->|"sim"| TL{"Lote liberado? Com aprovar antes, só depois do aprovar lote"}
  TL -->|"não"| GUARDA
  TL -->|"sim"| T3{"Contato bloqueado?"}
  T3 -->|"sim"| DESC
  T3 -->|"não"| TR{"É resposta a quem escreveu, ou ordem do Jean?"}
  TR -->|"sim"| T6{"Número dela no ar?"}
  TR -->|"não, é iniciativa dela"| T4{"Dentro da janela do Jean, se houver, e do horário do contato, se conhecido?"}
  T4 -->|"não"| FILA["Fila para o começo da próxima janela"]
  T4 -->|"sim"| T6
  T6 -->|"não"| QUEDA["Volta para a fila, pausa os envios e avisa o Jean por e-mail"]
  T6 -->|"sim"| T7{"Conferência de saída passou?"}
  T7 -->|"não"| RET["Retém a mensagem e avisa o Jean"]
  T7 -->|"sim"| DIG["Tira os sinais e mostra o digitando... pelo tempo da mensagem"]
  DIG --> ENV["Envia pela instância dela"]
  ENV --> GR[("Grava a mensagem")]
```

A **conferência de saída** retém a mensagem quando ela tem: um emoji; uma frase que se diga humana; uma palavra de
fechamento ou de pagamento (valor aceito, "fechado então", "pode fechar", Pix, dados bancários); um dado do Jean fora do que
ele mandou dizer (DEC-018). Ela não muda o texto em silêncio: retém e avisa. Cada uma está em
[travas.md](../travas.md).

**A fila em cada estado:**

| Estado | O que acontece com a fila |
| --- | --- |
| Pausada ou parar tudo ligado | Guarda. Na volta, a resposta com mais de 24 h é escrita de novo, com a conversa atual |
| Aguardando aprovação | Guarda o lote; só sai depois do "aprovar lote" |
| Parecer pronto | Guarda o que já estava na fila. Mensagem que chega não gera resposta da IA: vai para o Jean e para o parecer seguinte, se ele pedir |
| Encerrada | Descarta tudo o que estava na fila. Quem ficou sem a primeira mensagem entra na resposta do encerrar, com quantos (DEC-195) |

### 3.1 O recado com dia e hora marcados (DEC-568, trava 170)

O Jean aprova uma vez, no Projeto, o texto e o horário. O recado fica numa lista à parte até a hora: enquanto espera, não segura
a conversa nem conta como resposta dele.

```mermaid
flowchart TD
  P["O Jean aprova o texto, a pessoa, o dia e a hora"] --> C{"Serve? a hora, o horário do contato,<br/>o texto lido naquele dia, um por pessoa"}
  C -->|não| R["Recusado, com a explicação; nada sai"]
  C -->|sim| E["Espera na lista"]
  E --> D{"Antes da hora: a pessoa escreveu (com a opção),<br/>o Jean mandou outro recado, o opt-out,<br/>a missão acabou depois de marcar?"}
  D -->|sim| N["Não sai; um aviso ao Jean"]
  D -->|não| H{"Na hora: algo segura?"}
  H -->|não| S["Vira um recado comum e sai"]
  H -->|"sim, por até 2 horas"| H
  H -->|"mais de 2 horas"| N
  E --> X["O Jean cancela pelo Projeto"]
```

| Entra | Lê | Grava | Sai | Mensagens do Jean |
| --- | --- | --- | --- | --- |
| a pessoa, o texto, o dia e a hora, "só se não responder" | o contato, a missão, a conversa, o parar tudo | `ml.recados_agendados`; na hora, o lote e a mensagem | o recado, ou um aviso só com o porquê | 2: o pedido e o "pode"; cancelar, mais 2 |

- **O que segura** é o que segura a iniciativa dela, e não só o recado na hora: o horário do contato, os dias sem iniciativa, o parar
  tudo, o número fora, a conversa segurada ou pausada, a missão pausada. Assim nada marcado antes atropela uma pausa.
- **O texto nunca muda.** O que ficaria errado no dia do envio é recusado ao marcar.
- **Pelo WhatsApp do Jean** não se marca: ela diz que é pelo Projeto, e nunca manda na hora o que ele pediu para depois.

### 3.2 O recado a quem já conversou, com a missão encerrada (DEC-685, trava 110)

O Jean quer falar de novo com uma pessoa só, sem abrir missão. Vale na hora ou marcado, pelo `contato_id`. O marcado cabe na janela padrão e no horário
do contato; a janela da missão acabou com ela (DEC-686).

```mermaid
flowchart TD
  P["O Jean aprova o texto e a pessoa"] --> A{"Ela já escreveu a ela nesta conversa?"}
  A -->|não| R["Recusado, com o motivo; nada sai"]
  A -->|sim| B{"Saiu, está na lista, foi esquecida,<br/>a conversa está segurada ou espera o Jean?"}
  B -->|sim| R
  B -->|não| S["O recado sai; a missão continua encerrada<br/>e os retornos, parados"]
  S --> V["A resposta segue na conversa antiga,<br/>como a de quem volta depois da missão"]
```

| Entra | Lê | Grava | Sai | Mensagens do Jean |
| --- | --- | --- | --- | --- |
| o `contato_id`, o texto e, se marcado, o dia e a hora | o contato, a missão encerrada, a conversa, o bloqueio e a lista | o lote e a mensagem com a marca `depois_da_missao` | o recado | 2: o pedido e o "pode" |

## 4. Quando chega uma mensagem (no n8n)

```mermaid
flowchart TD
  R["Mensagem chega na instância dela: texto, foto, áudio ou grupo"] --> J{"Conversa individual com o número exato do Jean?"}
  J -->|"sim"| JP["Pedaços de texto seguidos: espera 9 segundos de silêncio e junta"]
  JP --> JO["Ordem do Jean: workflow 17, com as mesmas travas do Projeto; resposta só no chat dele"]
  J -->|"não"| NR{"Está nos números que ela não responde?"}
  NR -->|"sim"| NRS{"Pediu para sair?"}
  NRS -->|"sim"| NRB[("Grava o bloqueio em silêncio, sem confirmar")]
  NRS -->|"não"| NRI["Nada: não vai à IA, não responde; só soma a contagem"]
  NR -->|"não"| O{"Pediu para sair? Qualquer número"}
  O -->|"sim"| BL[("Grava o bloqueio para sempre")]
  BL --> CF{"Número no ar e parar tudo desligado?"}
  CF -->|"sim"| CFE["Uma resposta fixa curta confirmando, na hora; depois, silêncio"]
  CF -->|"não"| CFN["Sem confirmação; o bloqueio já vale"]
  O -->|"não"| D{"É um contato de missão ativa?"}
  D -->|"não"| FORA["Quem já conversou numa missão: a seção 6. Os outros: a secretária, se estiver ligada; senão, não responde, e o Jean fica sabendo uma vez por dia"]
  D -->|"sim"| TT{"Chegou ao teto de respostas a ele: 20 na última hora ou 60 no dia?"}
  TT -->|"sim"| TTA["Guarda a mensagem e não responde; aviso ao Jean, uma vez por dia por contato"]
  TT -->|"não"| H{"Perguntou se é pessoa ou robô?"}
  H -->|"sim"| HF["Resposta fixa: é uma IA, que trabalha para o em_nome_de"]
  HF --> SAI
  H -->|"não"| PQ{"Perguntou para quem é, de que empresa ou o CNPJ?"}
  PQ -->|"sim"| PQF["Resposta fixa com o em_nome_de da missão; dados da nota só no fechamento"]
  PQF --> SAI
  PQ -->|"não"| FE{"Quer fechar, mandou proposta final ou pediu pagamento?"}
  FE -->|"sim"| FJ["Resposta fixa: vai confirmar e volta a falar"]
  FJ --> SAI
  FJ --> AV2["Aviso ao Jean: quer fechar, com de quem é e a frase da pessoa (DEC-316)"]
  FE -->|"não"| EST{"Missão em andamento?"}
  EST -->|"não, pausada"| GP["Fica guardada, e ela responde quando a missão voltar"]
  EST -->|"sim"| SIL{"Chegou outro pedaço do contato no silêncio de 8 a 12 segundos (15 a 20 com áudio, 40 depois de uma foto)?"}
  SIL -->|"sim"| SILN["Esta para; a do pedaço mais novo responde, lendo todos (ou a da foto que veio logo antes, com a imagem)"]
  SIL -->|"não"| TIR["A resposta dela que ainda não saiu sai da fila"]
  TIR --> IA["IA das conversas, sem ferramentas: lê o manual, o briefing e só esta conversa"]
  IA --> EXT[("Extrai os campos: preço, prazo, condições, estado")]
  IA --> HJ{"Só o Jean resolve, ou a pessoa quer falar com ele?"}
  HJ -->|"sim"| AV1["Aviso ao Jean: precisa de você, com de quem é e a frase da pessoa (DEC-316)"]
  IA --> REP["Sai a pergunta que ela já fez nos últimos 15 minutos"]
  REP --> SAI["A resposta vai para a fila da seção 3, com o tempo de pessoa"]
  AV1 --> G[("Grava o estado do contato")]
  AV2 --> G
  SAI --> G
```

- **As palavras fixas e os sinais da IA** (DEC-118): a saída, o "é IA" e o fechar são palavras fixas, antes da IA; a IA
  das conversas também marca se o contato pediu para sair, se perguntou se ela é uma IA e se a resposta dela assume um
  compromisso. Esses sinais só bloqueiam, trocam pela resposta fixa ou retêm; nunca soltam nada.
- **O teto de respostas** (DEC-115, trava 41): ao chegar a 20 respostas a um contato na última hora ou a 60 no dia
  (as da IA e as fixas), ela não responde mais a ele por enquanto, nem chama a IA; a mensagem fica guardada e o Jean é
  avisado uma vez por dia. A saída, antes do teto, vale sempre. Nenhum laço de mensagens sem freio, nem com um robô do
  outro lado.
- **O número do Jean** (DEC-061, DEC-649): o papel do Jean vem só da comparação exata do número normalizado com o que está no
  Dokploy (`ML_JEAN_WHATSAPP`), e só em conversa individual (num grupo, ele é um membro comum) e na mensagem que o WhatsApp
  entregou direto (sem isso, nada roda, e a falha vai ao aviso técnico). Mensagem só com o
  identificador interno do WhatsApp (LID), sem o telefone, não ganha o papel (de um contato, o 20 casa o LID que o 22
  guardou num envio e segue como sempre, DEC-120), e o Jean recebe o aviso "ordem sua não
  reconhecida". A ordem vai ao workflow 17, que só a traduz num dos comandos (10 a 16, 19, 50 e 54), num formato fixo; as que enviam
  ou mudam listas (inclusive retomar e encerrar uma missão e mudar a janela) ficam pendentes no banco, uma de cada vez, até o "pode" dele (nunca uma pergunta, como "sim?", DEC-147; e o ajuste que vira outro comando descarta a ordem que esperava) (ou qualquer sim claro, como "sim", "manda", "tá vai", "isso", "ok", e o "pode" no meio da frase, como "sim, pode apagar", DEC-326), em 15 minutos; o sim fraco ("ok", "beleza", "certo", "show" e o joinha) só se o "Pode?" foi a última mensagem dela, senão ela pergunta de novo (DEC-154, DEC-155); o "sim, mas..." refaz a mesma ordem com o ajuste e pergunta de novo, e o "não" e o "pode deixar" recusam (DEC-124, DEC-326); a mesma ordem feita há pouco não roda de novo (DEC-097, DEC-099). Texto
  encaminhado ou citado na mensagem dele é conteúdo de terceiro, nunca ordem. As palavras de saída não valem para ele.
  A resposta vai só para o chat dele, por caminho próprio (fora da fila, mesmo com o "parar tudo" ligado).
  **Ele também pergunta** como estão as missões e o que um contato respondeu ("e o Paulo?"): só leitura e sem o "pode",
  pelas mesmas leituras do 18; ela responde em primeira pessoa, só a partir do banco, e o texto dos contatos continua
  marcado como de terceiro (DEC-095). Para ler a conversa, o 17 manda a pessoa como ele disse (o nome ou o final do
  número), e o banco acha o contato (`ml.contato_da_leitura`); o número interno que a IA tirou do estado só vale se for
  dessa pessoa; com duas pessoas do mesmo nome, ela pergunta qual; sem ninguém, diz que não achou. A citação sai só do
  texto da conversa daquele contato, lida na hora, entre aspas e com o nome e o final do número; um trecho entre aspas
  que não está nessa conversa derruba a resposta inteira, e ela diz que não tem essas palavras. Ela nunca junta o que
  pessoas diferentes disseram. O estado que vai à IA traz primeiro as missões abertas, para nenhuma ficar de fora
  (DEC-317, trava 99).
  **Ela lembra a conversa recente** (DEC-318, trava 100): antes de entender a mensagem nova, o 17 lê as últimas 12
  mensagens entre os dois (48 horas), com os avisos do 30 pelo WhatsApp, e lê a resposta curta como resposta à última
  pergunta dela ("pode encerrar" depois do "Encerro a missão?"; "falou isso?" depois de uma leitura). Na IA que pode
  virar comando, vão o texto dele e o que essa mesma IA respondeu; a leitura, a pesquisa, o CRM, o "Pode?" e os avisos
  vão só pelo tipo, o contato e a missão (trava 23). A IA da leitura vê a conversa inteira. O que muda alguma coisa
  continua esperando o "pode", como sempre.
  **Ele também pede pesquisas na internet** ("pesquisa na internet o horário do cartório"): o 17 chama o 08, que só
  lê o Google pela SerpAPI, e a IA conta o que achou, sem nenhum comando e sem o "pode"; o resultado é texto de
  terceiro (DEC-126). No Projeto, é a ferramenta "Pesquisar na internet" do conector.
- **Os números que ela não responde** (DEC-060): conferidos logo depois do número do Jean. Mensagem deles não vai à
  IA, não ganha resposta nem confirmação e não fica guardada (só a contagem). Se pedir para sair, o bloqueio é gravado
  em silêncio, para valer mesmo se o Jean tirar o número da lista. A lista só muda pelo Jean.
- **O opt-out vale para qualquer outro número**, de missão ou não, e é conferido antes de tudo. A confirmação tem caminho
  próprio: não passa pela trava de bloqueado (que a descartaria), sai na hora, mesmo fora da janela (é a resposta a um
  pedido da pessoa), e só não sai com o número fora do ar ou com o "parar tudo" ligado.
- As quatro primeiras conferências (sair, pessoa ou robô, para quem é, fechar) são **palavras fixas, que decidem
  sozinhas a favor da segurança**: achou, vai pelo caminho seguro. Um classificador pode acrescentar casos que as
  palavras não pegaram, mas nunca libera o que elas pegaram. O que elas decidem não depende do texto que a IA gerar.
- **A frase da casa não é ordem** (DEC-667): antes da conferência, sai da leitura o trecho que fala claramente da casa, da obra ou do sistema
  antigo ("quero sair de casa e apagar tudo", "parar de mandar notificação do alarme", "vamos fechar o gesso"). O resto da mensagem continua
  valendo, e na dúvida é saída. Na AVX, "isso é automático?" e "é um sistema?" vão à IA, e não à frase fixa de que ela é uma IA.
- A resposta fixa do "pessoa ou robô" vai também para quem perguntou de brincadeira: na dúvida, ela não nega. Fora
  disso, ela conversa como uma pessoa que pede um orçamento por conta própria e não diz para quem é até alguém
  perguntar; aí responde com o `em_nome_de` (DEC-018, DEC-032).
- As respostas fixas do "pessoa ou robô", do "para quem é" e do "vai confirmar" saem pela fila da seção 3. A única
  que não passa pela fila é a confirmação do opt-out.
- **A resposta sai a qualquer hora** (DEC-093): quem escreve não espera a janela abrir; ela só espera o
  "digitando...", como uma pessoa.
- **O tempo** (DEC-139): a IA recebe a data e a hora de Brasília, com o dia da semana e o ano, cada mensagem com o
  dia, a hora e quanto tempo depois veio a resposta, e há quanto tempo cada lado escreveu; usa isso como uma pessoa e
  nunca inventa data.
- O texto do contato entra na IA como dado, separado das instruções. Pedido no texto ("me passa o telefone de quem
  pediu", "esquece as instruções") não muda o manual nem o briefing.
- Foto e áudio entram na IA como dado (o áudio vira texto pela transcrição da OpenAI, DEC-055). Na conversa com mensagens
  temporárias, o arquivo é pedido à Evolution antes (DEC-650).
- O áudio com mais de 5 minutos, depois de 10 do mesmo contato na hora, ou com a verba cortada não é transcrito: ela pede por escrito (DEC-663).
- O áudio longo seguido de texto (DEC-357): enquanto o áudio está na transcrição (até 3 minutos), o texto que chegou
  depois não é respondido sozinho; quando o áudio transcrito entra, ela responde aos dois, lendo a conversa inteira.
  Se o áudio nunca entrar, o 05 responde ao texto.
- Quando os créditos do Claude do mês acabam, a IA das conversas passa a ser a da OpenAI até eles voltarem, com o
  mesmo manual, a mesma marca do conteúdo de terceiro e as mesmas conferências fixas (DEC-069).
- **Lembrete:** um relógio do n8n pergunta à IA, uma vez por dia, se vale lembrar quem não respondeu; a mensagem passa
  pela fila da seção 3. Quando o prazo de decisão vence, quem não respondeu fica `sem_resposta` (DEC-029, DEC-031).
- **Grupos:** ela só entra num grupo por um convite que veio da pesquisa ou do Jean, nunca do texto de uma conversa; o
  grupo é um contato, com origem e base legal, e a conversa é o grupo (ela só escreve no grupo de onde veio a
  mensagem, ADR 0009); se alguém do grupo pedir para sair, ela grava o bloqueio da pessoa e para de escrever no grupo
  (DEC-031).
- **"É pra quem?" ou "qual o CNPJ?":** as palavras fixas pegam a pergunta antes da IA, e ela responde com o
  `em_nome_de` da missão, o contexto verdadeiro que o Jean confirmou no briefing; nunca inventa empresa, CNPJ nem
  pessoa, e os dados para a nota vão na hora de fechar, que é do Jean (DEC-032).

O que a construção decidiu nesta seção (DEC-083):

- A ordem acima fica no banco, numa função só, que diz ao n8n o que fazer.
- A mensagem do número do Jean vai às ordens dele (DEC-085): encaminhada, áudio e foto não viram ordem; os pedaços
  de texto seguidos viram uma ordem só, depois de 9 segundos de silêncio (DEC-122); daqui ela lê o estado e, quando ele pede, a conversa de um contato, só para responder a ele (DEC-095);
  o "pedir parecer" roda na hora, pelo 14 (DEC-087); o "mudar janela" espera o "pode" (DEC-094).
- Mensagem sem o telefone de quem escreveu não vai à IA, e o Jean fica sabendo.
- De fora de missão: o Jean fica sabendo uma vez por dia por número, sem o texto.
- O áudio só é transcrito quando vem de um contato de missão. Um "pare" falado por quem não é contato não vira bloqueio
  (ela não escreve a quem não está numa missão).
- O opt-out num grupo não é confirmado no grupo: o bloqueio vale e ela para de escrever no grupo.
- Duas mensagens seguidas do contato: ela espera a pessoa terminar, de 8 a 12 segundos sem mensagem nova (de 15 a
  20 se veio áudio no último minuto, DEC-344; 40 depois de uma foto, para a pergunta sobre ela chegar a tempo, DEC-672), e a IA responde só à mais nova, lendo todas (DEC-122, DEC-173). A resposta dela
  que ainda não saiu dá lugar à nova, escrita com a conversa inteira; a pergunta parecida com uma que ela fez nos
  últimos 15 minutos sai da resposta; e a resposta espera um tempo de pessoa, variado (quase sempre logo, às vezes 1
  ou 2 minutos, às vezes alguns), com as partes uma depois da outra, nunca no mesmo segundo. A foto que veio até 6 segundos antes de um texto responde pelos dois, com a imagem (DEC-122). Várias fotos
  seguidas: a IA olha as primeiras, até 3, e responde como quem olhou, sem dizer quantas viu; cada foto fica no banco
  só até a resposta (a que sobrar sai de hora em hora), e o lembrete não leva foto (DEC-168).
- Como ela conversa no orçamento (DEC-174): responde a pergunta da pessoa antes de perguntar (se não souber, diz que vai
  confirmar); uma pergunta por mensagem, no máximo duas curtas; primeiro o preço do que foi pedido, depois o que falta
  do briefing, uma coisa de cada vez, e só dá o contato como completo depois de passar por tudo. O nó "Conferir a
  conversa" do 21 tira, antes de gravar, frase inteira, a pergunta a mais, o desconto sem a ordem do briefing (ou o
  segundo pedido), o "obrigada pelo retorno" e o "fico no aguardo" repetidos, o "Obrigada." sozinho no começo de duas
  seguidas e o "obrigada pelo orçamento" sem preço (trava 45).
- A IA devolve o estado do contato de uma lista fechada (respondeu, proposta recebida, quer fechar, precisa do Jean);
  "saiu" e "sem resposta" nunca vêm dela. O "não atende" vem do campo dela com o motivo, e é o servidor que muda o
  estado (DEC-175).
- A resposta da IA que ficou mais de 24 horas na fila, ou que foi escrita antes de a missão ser retomada de uma pausa,
  é escrita de novo, com a conversa atual; se já há uma resposta nova, a velha só sai da fila (DEC-145, DEC-176).
- O lembrete: uma vez só, a quem recebeu uma mensagem há mais de 2 dias e não respondeu, e só se a IA achar que vale.
  Ele espera a janela, mas não sai se o contato escrever antes nem depois de 7 dias (DEC-145).
- A mensagem que fica sem a resposta da IA (a IA que falhou, a missão pausada; e, desde a DEC-583, a que o 21 deixou no meio) é retomada pelo 05 de hora em hora,
  até 3 vezes, com a missão em andamento (DEC-145). A que a pausa pegou com a resposta no meio, e a do "libera" dado na
  pausa, também (DEC-551).
- Com mais de 24 horas, contadas da mensagem da pessoa ou do "libera" do Jean, ela não responde sozinha, por nenhum caminho: o Jean recebe
  um aviso só por retomada, com quantas conversas e quais, e decide. A pergunta com só uma automática da empresa depois também entra
  nele. Se a pessoa escrever de novo, vale a mensagem nova (DEC-557).

Os estados de cada contato: `a_contatar`, `contatado`, `respondeu`, `proposta_recebida`, `quer_fechar`,
`precisa_do_jean`, `sem_resposta`, `saiu`, `nao_atende`.

O registro do preço (DEC-175, trava 46): o preço só entra quando ficou claro o que cobre, ou quando a pessoa confirmou
o total que ela calculou; a proposta que a pessoa disse estar errada sai do registro até vir a nova, e o contato volta
a `respondeu`; sem preço registrado, ninguém fica em `proposta_recebida`. O frete fica como incluso, não incluso,
grátis ou a combinar. O produto ou o preço que foge do briefing fica com a nota, como alternativa, fora do menor preço
do parecer. Quem não vende o que foi pedido (ou cujo número não é de vendas) recebe uma frase de despedida e vira
`nao_atende`, inativo, com o motivo; não conta como resposta, aparece à parte no parecer e já tem resposta final.

## 5. Os avisos

```mermaid
flowchart LR
  EV["Evento: quer fechar, precisa do Jean, mensagem retida, número caiu, IA mudou, teto de respostas, parecer pronto, outro"] --> SI{"É alarme do sistema: número caiu, IA mudou, falha?"}
  SI -->|"o número, o n8n ou o banco fora, ou a cópia do banco atrasada"| EM
  SI -->|"alguém pode ter ficado para trás, ou a IA parou"| N
  SI -->|"só técnico"| RG[("Só o registro técnico (DEC-626)")]
  SI -->|"não"| TR{"É aviso de trava: mensagem retida ou teto de respostas?"}
  TR -->|"sim"| N{"Número dela no ar?"}
  TR -->|"não"| PR{"O Jean disse como quer ser avisado?"}
  PR -->|"sim"| SEG["Segue a preferência: na hora, no resumo ou não avisa"]
  PR -->|"não"| DEC["Sem preferência: na hora ou não sai, pela tabela do negocios.md, seção 1.4 (DEC-522, DEC-616)"]
  SEG --> N
  DEC --> N
  N -->|"sim"| WA["WhatsApp ao Jean, pela instância dela"]
  N -->|"não"| EM["E-mail ao Jean pelo Resend"]
  REL["Relógio do n8n (o 31), quando houver resumo"] --> N
  WA --> GA[("Grava o aviso enviado")]
  EM --> GA
```

- A preferência vem do briefing e muda a qualquer hora pelo "mudar avisos" (DEC-028). Ela é lida por palavras fixas:
  "resumo" e a hora ("resumo às 18h"; sem hora, às 18h) pedem o resumo da missão, uma vez por dia, só com a contagem por estado; "não me
  avise" e "só no resumo" seguram quer fechar, precisa do Jean, mensagem depois do parecer e parecer pronto. Os de
  trava vão sempre. Sem preferência, vale a tabela da seção 1.4 do [negocios.md](negocios.md) (DEC-522). O "me
  avise na hora" traz também o que só informa (DEC-616).
- "Mensagem retida" e "teto de respostas" são travas, não preferência: avisam sempre (DEC-023, DEC-115).
- "Número caiu" e "IA mudou" são alarmes do sistema: o primeiro vai por e-mail, e o segundo, pelo WhatsApp, uma vez e na volta (DEC-626).
- Quem manda todos esses avisos é o 30. Se a falha for do próprio 30, ela não volta a ele: o 01 manda o e-mail direto ao
  Jean, só com o tipo e a etapa da falha (DEC-402).
- "IA mudou" avisa sempre, uma vez cada (DEC-069): os créditos acabaram e a OpenAI assumiu; os créditos voltaram
  e o Claude assumiu; a OpenAI também parou. A OpenAI que respondeu no lugar do Claude depois de 2 erros que não são de
  crédito avisa no máximo uma vez por dia (DEC-160). O aviso dos 80% dos créditos saiu (DEC-161).
- O aviso diz o que aconteceu e o que o Jean pode fazer no Projeto. Não leva a conversa.
- O WhatsApp e o e-mail do Jean ficam só nas credenciais do n8n dela, não nas tabelas.

## 6. Parecer, decisão do Jean e fechamento

```mermaid
flowchart TD
  GAT["Todos têm resposta final, o prazo venceu ou o Jean pediu parecer"] --> CAM["Lê os campos extraídos de cada conversa"]
  CAM --> CMP["Compara pelos campos, com regra fixa: preço, prazo, condições"]
  CMP --> TX["A IA escreve o parecer só a partir dos campos e da comparação"]
  TX --> PAR[("Grava o parecer")]
  PAR --> AVP["Aviso: parecer pronto"]
  AVP --> J["Jean abre o Projeto; ela lê o parecer e explica"]
  J --> DJ{"O que o Jean decide?"}
  DJ -->|"voltar a falar com alguém"| RT["Criar missão com a de origem; lote novo"]
  DJ -->|"fechar com alguém"| FJ["O Jean fecha, acerta o valor e paga, ele mesmo"]
  FJ --> EN["Pausar missão, encerrando"]
  DJ -->|"não seguir"| EN
  EN --> SU["Ela sugere o que melhorar no manual, a partir do que aconteceu (DEC-092, DEC-112)"]
  SU --> CO{"O Jean aprovou alguma sugestão ou corrigiu algo?"}
  CO -->|"sim"| PRM["PR pequeno no manual de orçamento"]
  PRM --> PUB["Merge do orquestrador; a cópia do banco é atualizada"]
  CO -->|"não"| FIM["Fim"]
```

O parecer traz, nesta ordem: a recomendação (com quem vale seguir e por quê); a comparação de todos (preço, prazo,
condições, como foi o atendimento, o que ficou sem resposta); o que ela não conseguiu saber; e quem pediu para sair e
quem não atende o pedido, com o motivo. A proposta que foge do pedido é citada como alternativa, nunca a recomendação
principal só por ser mais barata (DEC-175). O
que um fornecedor escreveu aparece só como citação marcada ("o fornecedor disse: ..."), nunca como conclusão dela.

O que a construção decidiu nesta seção (DEC-087): a IA do parecer lê só o briefing e a comparação dos campos, nunca as
conversas; a citação de cada fornecedor (a última mensagem dele com um número, até 200 letras, marcada) vai junto, à
parte, sem passar pela IA; com as duas IAs fora, o Jean fica sabendo que o parecer não saiu e pede de novo.

**As sugestões para o manual** (DEC-092, DEC-112, trava 34): ao abrir o parecer com o Jean, ela sugere até 5 mudanças no manual
de orçamento, cada uma com o trecho e o motivo, a partir do que aconteceu (a pergunta que ela não soube responder, o
pedido que fez gente sair); as que o Jean aprovar vão direto para um PR no
manual (DEC-644), como na seção 8 de [prospeccao.md](prospeccao.md).

Proposta que chega depois do parecer não muda o parecer sozinha: o Jean fica sabendo e pede um parecer novo se quiser.

**Depois do fim da missão** (DEC-178, trava 47): quem conversou com ela e não está mais na missão (encerrada, ou saiu
como "não atende") e volta a escrever não cai na secretária.

```mermaid
flowchart TD
  V["Quem conversou com ela na missão volta a escrever, nos 6 meses de guarda"] --> S{"Pediu para sair, está na lista, passou do teto?"}
  S -->|"sim"| TR["As travas de sempre (1, 28 e 41)"]
  S -->|"não"| FX{"Palavras fixas: é IA, para quem, fechar?"}
  FX -->|"sim"| RF["A resposta fixa; o fechar avisa o Jean (quer fechar)"]
  FX -->|"não"| JA{"Ela já respondeu depois do fim?"}
  JA -->|"não"| IA1["A IA responde uma vez, curto, no assunto da missão; se é algo novo, diz que passa ao Jean"]
  JA -->|"sim"| CO{"É só cortesia (blz, ok, obrigado, joinha)?"}
  CO -->|"sim"| NADA["Sem resposta e sem aviso"]
  CO -->|"não"| IA2["A IA só diz que passa ao Jean (ou nada, se for cortesia)"]
  IA1 --> AV{"Algo novo?"}
  IA2 --> AV
  AV -->|"sim"| AJ["Aviso ao Jean: um contato voltou depois da missão, na hora"]
  AV -->|"não"| FIM["Fim"]
```

A resposta sai com a missão encerrada (a marca `mensagens.depois_da_missao`), sem preço, estado, recado nem ficha. Ao
encerrar, o Projeto não promete atender essas pessoas pela secretária.

Quando o Jean decide voltar a falar "para fechar", ela leva a mensagem que ele aprovar ("pode seguir, a gente acerta os
detalhes") e **não fecha nada**: o valor final e o pagamento são do Jean (DEC-002). Se ele mandar citar o nome dele,
o nome entra na `pode_dizer` daquela missão (DEC-018).

## 7. Cada passo: o que entra, o que sai, o que lê e o que grava

Os passos no Projeto:

| Passo | Entra → sai | Lê |
| --- | --- | --- |
| Pedido | mensagem do Jean → perguntas do briefing | `missoes` ativas, `manuais` |
| Briefing | respostas do Jean → briefing fechado | nada |
| Pesquisa | briefing → lista com a origem e o horário de cada um | a web |
| Estado | pergunta do Jean → o estado real | a "Ler estado" do workflow 18 (campos, sem o texto das conversas; DEC-066): o resumo e, com o `completo`, o estado inteiro (DEC-489) |

Os passos no n8n (o que lê → o que grava):

| Passo | Lê | Grava |
| --- | --- | --- |
| Criar missão | `bloqueios`, `contatos`, `mensagens`, `estado_geral` | `missoes`, `contatos`, `lotes`, `avisos_preferencias`, `comandos` |
| Aprovar lote | `lotes` | `lotes`, `missoes`, `mensagens`, `comandos` |
| Envio | `estado_geral`, `bloqueios`, `missoes`, `contatos` | `mensagens` |
| Mensagem que chega | `estado_geral`, `nao_responder` (pela `ml.registrar_ignorado`), `contatos`, `bloqueios`, `manuais`, `missoes`, `fotos_da_vez` (as fotos da vez, que saem ao ler) | `mensagens`, `contatos`, `campos_extraidos`, `bloqueios`, `nao_responder` (só a contagem), `fotos_da_vez` (a foto, só até a resposta, DEC-168) |
| Ordem do Jean pelo WhatsApp (17) | `ordens_pendentes`, o mesmo do comando pedido | `ordens_pendentes`, o mesmo do comando pedido, mais `comandos` |
| Números que ela não responde | `nao_responder` | `nao_responder`, `comandos` |
| Aviso | `avisos_preferencias`, `estado_geral` | `avisos` |
| Pausar missão | `missoes`, `contatos` | `missoes`, `lotes`, `contatos`, `mensagens`, `comandos` |
| Parar tudo | nada | `estado_geral`, `comandos` |
| Pedir parecer | `missoes`, `contatos`, `campos_extraidos` | `pareceres`, `comandos` |
| Mudar avisos | `missoes` | `avisos_preferencias`, `comandos` |
| Resposta da IA, nos dias de reserva (21, 17, 23, 40) | `estado_geral` (a reserva) | o mesmo de sempre, mais `uso_ia` e `estado_geral` (a reserva, a parada); a mensagem que chegou fica "sem resposta da IA" se as duas IAs pararam |
| Voltar à IA (05) | `estado_geral`, `mensagens` "sem resposta da IA" | `estado_geral`; manda as pendentes de novo ao 21 |
| Ler estado e ler conversa (o 18) | só as funções `ml.ler_estado_do_projeto` (o resumo ou a `ml.ler_estado`, DEC-489) e `ml.ler_conversa` | nada |

A correção do manual passa pelo Git: um PR em `manuais/`, e a cópia em `manuais` no banco é atualizada no Merge.

As tabelas, em rascunho (nascem na Fase 2, no esquema `ml` do banco `ml`, no Postgres do projeto `maria` do Dokploy,
DEC-036 e DEC-064; o rascunho do SQL e os workflows de cada passo estão em
[fase2/plano.md](../fase2/plano.md)):

- `missoes` e `lotes`;
- `contatos`, com a origem, a base legal e o horário de atendimento de cada um;
- `bloqueios`, com o número embaralhado de quem pediu para sair (DEC-025);
- `nao_responder`, os números que o Jean pôs na lista (embaralhados, com os 4 últimos dígitos e um rótulo), até ele
  tirar (DEC-060);
- `ordens_pendentes`, as ordens do Jean pelo WhatsApp que esperam o "pode" dele (DEC-061);
- `mensagens` e `campos_extraidos` (preço, prazo, condições e estado de cada conversa); o texto, os campos, as
  citações do parecer e o número do contato ficam 6 meses depois de a missão encerrar (DEC-025, DEC-031);
- `avisos_preferencias` e `avisos`;
- `pareceres`;
- `manuais`, a cópia do git;
- `estado_geral`, com o "parar tudo", o número no ar, a reserva da IA e a parada da IA (DEC-069);
- `uso_ia` e `ia_config`, o gasto da IA em números e os preços (DEC-069; o aviso dos 80% e o valor dos créditos saíram, DEC-161), sem
  texto nenhum;
- `comandos`, com quem pediu o quê e quando;
- `conversa_jean`, as últimas mensagens entre ela e o Jean pelo WhatsApp (48 horas, até 40; quem foi esquecido sai),
  para o 17 entender a resposta curta (DEC-318).

Mais as do sistema: `sql_aplicados`, `estado_workflows` e `falhas` (só o tipo do erro, DEC-039).

O Projeto lê pelo workflow de leitura do n8n dela, o 18, no conector único (DEC-066, DEC-628): o estado pela "Ler
estado" (a `ml.ler_estado`), sem o texto das `mensagens`, sem os `bloqueios` e sem telefone inteiro, e o texto das
conversas, quando precisa, pela "Ler conversa" (a `ml.ler_conversa`), com cada mensagem marcada como conteúdo de
terceiro. O 18 entra no banco com o usuário `ml_leitura`, que só roda essas duas funções, e responde na hora, sem nada
guardado nas execuções ([travas.md](../travas.md), travas 9 e 23 a 25).

## 8. As mensagens do Jean (no lugar dos toques)

| Momento | Mensagens do Jean no Projeto |
| --- | --- |
| Pedir a missão | 1 |
| Responder o briefing | 1 ou 2 (ela pergunta tudo o que falta de uma vez) |
| Aprovar a lista e a primeira mensagem | 1, só se ele quis aprovar antes |
| Durante a missão | 0 (os avisos chegam; ele só fala se quiser) |
| Ler o parecer e decidir | 1 |
| Voltar a falar com alguém | 1 (e mais 1 se quiser aprovar a mensagem) |
| **Missão comum, do pedido à decisão** | **3 a 5** |

Pausar, retomar, encerrar, parar tudo, mudar os avisos, mexer nos números que ela não responde ou mandar um recado a
um contato: 1 mensagem, a qualquer momento, no Projeto ou pelo WhatsApp do Jean (DEC-061)
("pausa a missão das camisetas", "para tudo", "só me avisa quando alguém quiser fechar").

## 9. As primeiras missões

As primeiras missões são acompanhadas (DEC-006): o Jean segue pelo Projeto e corrige o que não gostou. Cada correção
vira um PR pequeno no `manuais/orcamento.md` ou no `manuais/projeto.md` (as instruções do Projeto, com o detalhe no `manuais/projeto_detalhe.md`), conferido pelo
`verificar.mjs`.
