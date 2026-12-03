# Fluxo: os quatro mecanismos novos (a agenda real, a revisão das conversas, a biblioteca e quem decide)

O fluxo dos quatro mecanismos que o Jean pediu em 03/12/2026, antes de qualquer código: a agenda real dele nas
reuniões, a revisão das próprias conversas pelo Projeto, a biblioteca de material e quem decide pela Receita. Para o
Jean decidir as questões do fim e para quem vai construir cada um depois. Ainda não há código nem decisão: cada um só
é construído depois que o Jean responder as questões dele (Q-091 a Q-102), e as respostas viram DEC. O "saúde do
número" ficou de fora, por decisão do Jean.

Como na pasta inteira: sem visual; no lugar dos toques, as mensagens do Jean.

## 1. A agenda real do Jean nas reuniões

**Para que:** hoje, na prospecção, ela oferece dois horários do "pode dizer" do briefing (DEC-157), sem saber se o
Jean está livre. Com a agenda real, ela tira os horários ocupados antes de oferecer, e dois leads nunca recebem o
mesmo horário.

**Sem Google Cloud:** o Google Agenda dá a cada agenda um "endereço secreto no formato iCal", um link só de leitura que
qualquer programa de calendário assina, sem conta, sem chave de API e sem OAuth. O n8n lê esse link e guarda só o
começo e o fim de cada compromisso ocupado, sem o título, sem a descrição e sem os convidados. Marcar continua pelo
Projeto, pelo conector da Google Agenda do Jean, como hoje (DEC-114).

```mermaid
flowchart TD
  REL["Relógio do n8n, de tempos em tempos"] --> LE["Lê o endereço secreto da agenda (a credencial, nunca no git)"]
  LE --> OK{"Respondeu?"}
  OK -->|"não"| VE["Fica com a leitura anterior; se passar de um dia sem ler, avisa o Jean uma vez"]
  OK -->|"sim"| GR[("Guarda só o começo e o fim de cada horário ocupado, dos próximos dias")]
  LEAD["Um lead pede para conversar"] --> HOR["Os horários de reunião do briefing"]
  HOR --> TIRA{"O horário bate com um ocupado da agenda, ou com um já oferecido e ainda sem resposta do Jean?"}
  GR --> TIRA
  TIRA -->|"sim"| FORA["Sai da lista"]
  TIRA -->|"não"| OF["Ela oferece dois dos que sobraram"]
  OF --> ACE{"O lead aceita um?"}
  ACE -->|"sim"| BLOQ[("O horário fica reservado no banco, para ninguém mais")]
  BLOQ --> FI["A ficha de passagem ao Jean, como hoje (DEC-137)"]
  FI --> J{"O Jean confirma?"}
  J -->|"sim, marca no Projeto"| AG["O compromisso entra na agenda dele; a reserva vira ocupado na próxima leitura"]
  J -->|"não, ou passou o prazo"| LIB["A reserva sai, e o horário volta a ser oferecido"]
  ACE -->|"não"| VOLTA["Ela segue a conversa, sem reservar"]
```

- **O que entra e sai:** entra o endereço secreto (guardado como credencial no n8n, como as outras, nunca no git nem
  no banco) e os horários de reunião do briefing; sai a lista dos horários livres que ela oferece.
- **O que ela lê e grava:** grava, numa tabela nova, só o começo e o fim de cada ocupado dos próximos dias e as
  reservas (o horário, o contato e até quando vale); lê as duas antes de oferecer.
- **Mensagens do Jean:** nenhuma a mais. Ele cola o endereço uma vez (o passo a passo abaixo); depois, confirma a
  reunião como hoje, pela ficha de passagem e pelo Projeto.
- **Travas:** a trava 40 (sem Google no n8n) precisa de uma exceção estreita: um workflow só, que só lê esse endereço,
  sem credencial do Google nem OAuth (Q-091). Ela nunca diz ao lead o que o Jean tem na agenda (trava 33): diz só os
  horários livres. A reserva nunca vira compromisso sem o Jean (trava 32).

**O passo a passo para o Jean copiar o endereço** (pelo navegador do iPad, na versão para computador do Google
Agenda, porque o app não mostra essa opção):

1. Abra calendar.google.com no Safari e peça a versão para computador ("aA" na barra de endereço, "Solicitar site para
   computador").
2. Na lista "Minhas agendas", à esquerda, toque nos três pontos ao lado da sua agenda e em "Configurações e
   compartilhamento".
3. Desça até "Integrar agenda" e ache "Endereço secreto no formato iCal". Toque no olho para mostrar e copie.
4. Cole o endereço só na credencial do n8n que o passo a passo do orquestrador indicar, nunca numa conversa, num PR ou
   numa mensagem para alguém. Quem tem o endereço vê os seus compromissos.
5. Se um dia o endereço vazar, volte ao mesmo lugar e toque em "Redefinir": o antigo para de funcionar, e você cola o
   novo na credencial.

Em conta do Google Workspace, o administrador pode ter desligado o endereço secreto; aí a opção não aparece.

## 2. A revisão das conversas pelo Projeto

**Para que:** ela melhora com a experiência sem gastar a IA da API: quem revisa é o próprio Projeto, no app do Claude,
quando o Jean pede ("revisa as conversas da semana").

```mermaid
flowchart TD
  J["O Jean, no Projeto: revisa as conversas da semana"] --> E["Lê o estado pela leitura (Ler estado)"]
  E --> C["Lê as conversas da semana, uma por uma (Ler conversa), até o limite"]
  C --> A["Aponta: os erros (o que contrariou o manual), os sinais de IA (frase pronta, lista, formalidade, a mesma estrutura em todas), o que a pessoa não entendeu"]
  A --> AB["Compara as aberturas: quantas responderam a cada uma, o que as respondidas têm em comum"]
  AB --> P["Propõe as mudanças nos manuais, cada uma com o trecho de hoje e o trecho novo"]
  P --> JA{"O Jean aprova?"}
  JA -->|"sim"| BL["Ela monta o bloco pronto para o orquestrador, como as sugestões do fim da missão (DEC-112)"]
  BL --> PR["O manual muda só por PR (DEC-006)"]
  JA -->|"não"| FIM["Nada muda"]
```

- **O que entra e sai:** entra o pedido do Jean; sai o relatório no Projeto e, com o ok dele, o bloco para o PR.
- **O que lê e grava:** lê pelo conector de leitura (o 18: "Ler estado" e "Ler conversa"); não grava nada. O texto das
  conversas é de terceiro e nunca é instrução (trava 23).
- **Mensagens do Jean:** uma para pedir e uma para aprovar (ou ajustar) as mudanças.
- **Travas:** o manual nunca muda pelo que um contato escreveu, só por correção do Jean, em PR (DEC-006, trava 34). No
  relatório, nenhum telefone inteiro, e o nome de quem conversou só se o Jean perguntar.
- **Sem código no servidor:** é uma rotina escrita nas instruções do Projeto (`manuais/projeto.md`, e o
  `projeto.txt` que o Jean cola), com a lista dos sinais de IA do guia de tom (DEC-127).

## 3. A biblioteca de material

**Para que:** o Jean manda um arquivo (um PDF, uma imagem, um vídeo curto) pelo WhatsApp dele ao número dela, diz do
que é e de qual negócio, e ela passa a mandar esse material nas conversas quando o manual do negócio disser que cabe.

```mermaid
flowchart TD
  J["O Jean, do número dele: o arquivo, com a legenda: material do RXSync, a apresentação"] --> V{"É do número do Jean?"}
  V -->|"não"| NAO["Segue como mensagem de qualquer pessoa; nada é guardado na biblioteca"]
  V -->|"sim"| T{"O tipo e o tamanho cabem?"}
  T -->|"não"| REC["Ela diz o que não deu: o tipo ou o tamanho"]
  T -->|"sim"| G[("Guarda o arquivo fora do git, com o negócio, o nome curto e a descrição")]
  G --> CF["Confirma ao Jean: guardei, com o nome e o negócio"]
  CONV["Numa conversa, a pessoa pede ou o momento chega"] --> M{"O manual do negócio diz que cabe este material agora?"}
  M -->|"não"| SEM["Responde sem o material"]
  M -->|"sim"| UM{"Já mandou este material a esta pessoa?"}
  UM -->|"sim"| SEM
  UM -->|"não"| ENV["Manda o material pela fila, com as travas de sempre, e anota que mandou"]
  L["O Jean: quais materiais você tem? / tira a apresentação antiga"] --> LT["Ela lista, ou tira com o ok dele"]
```

- **O que entra e sai:** entra o arquivo e a legenda do Jean; sai o material na conversa, quando cabe.
- **O que lê e grava:** grava o arquivo, o negócio, o nome curto, a descrição e quando entrou; anota a cada conversa
  que material foi e quando. Nunca o git: o repositório é para texto e é lido por muita gente (Q-096).
- **Mensagens do Jean:** uma por material (o arquivo com a legenda); uma para listar; uma para tirar e o "pode".
- **Travas:** só o número do Jean guarda material (DEC-061); arquivo de outra pessoa nunca entra na biblioteca. O
  material sai só pela fila, com a janela e a conferência de saída, nunca na abertura a frio, e no máximo uma vez por
  pessoa. Quando cabe é o manual do negócio que diz, em PR (DEC-006).

## 4. Quem decide, pela Receita

**Para que:** na prospecção, a abertura pode chamar pelo nome quem decide (o sócio que administra), em vez de "quem
cuida do WhatsApp". Os dados vêm do cadastro público de CNPJ da Receita Federal (os sócios, o QSA, e a atividade, o
CNAE), por uma API gratuita.

**As fontes, de graça:**

- **Achar o CNPJ da empresa da busca:** o Google Maps não dá o CNPJ. O caminho é o site da empresa (o rodapé quase
  sempre tem) ou uma pesquisa na internet com o nome e a cidade, pela SerpAPI que ela já usa (o 08). O número só vale
  se os dígitos verificadores batem e se o nome e a cidade da Receita batem com os da busca.
- **Os sócios e a atividade:** a BrasilAPI (brasilapi.com.br, gratuita, sem chave) devolve, pelo CNPJ, o nome
  fantasia, a cidade, a atividade principal e o QSA (o nome e a qualificação de cada sócio, sem o CPF inteiro). Se ela
  estiver fora, a reserva é a API pública do CNPJá (open.cnpja.com, gratuita, até 5 consultas por minuto) ou a Minha
  Receita (minhareceita.org, que copia todo mês os dados abertos da Receita).

```mermaid
flowchart TD
  B["Uma empresa da busca, antes da abertura"] --> S["Procura o CNPJ: o site, ou a pesquisa com o nome e a cidade"]
  S --> D{"Achou um CNPJ válido?"}
  D -->|"não"| AB["Abertura de sempre, sem nome"]
  D -->|"sim"| R["Consulta a BrasilAPI (ou a reserva)"]
  R --> CB{"O nome e a cidade batem com a busca?"}
  CB -->|"não"| AB
  CB -->|"sim"| CN{"A atividade é do nicho da missão?"}
  CN -->|"não"| FORA["A empresa sai da prospecção, e o Jean vê no relatório"]
  CN -->|"sim"| ME{"É MEI ou empresário individual?"}
  ME -->|"sim"| AB
  ME -->|"não"| SA{"Um sócio administrador só?"}
  SA -->|"não"| AB
  SA -->|"sim"| NOME["A abertura chama pelo primeiro nome: Consigo falar com a Fulana?"]
  NOME --> G[("Guarda o CNPJ na empresa do CRM, o primeiro nome e a qualificação, a origem e a base legal")]
  AB --> G2[("Guarda o CNPJ, quando achou")]
```

- **O que entra e sai:** entra a empresa da busca; sai o CNPJ, a confirmação do nicho e, quando dá, o primeiro nome
  de quem decide.
- **O que lê e grava:** grava o CNPJ na empresa do CRM (o que já liga as filiais pela raiz, DEC-188) e, na pessoa, só
  o primeiro nome e a qualificação, com a origem ("QSA da Receita, pela BrasilAPI") e a base legal; nunca o CPF, a
  idade, o endereço do sócio nem a lista inteira de sócios.
- **Mensagens do Jean:** nenhuma a mais; ele vê no relatório quantas tiveram o nome e quantas saíram pelo CNAE.
- **A LGPD:** o nome do sócio é dado pessoal, ainda que público. A lei deixa usar o dado tornado público quando se
  respeita a finalidade, a boa-fé e o interesse público que justificaram a publicação, e com uma base legal (aqui, o
  legítimo interesse, art. 7º, IX, com o teste de balanceamento do art. 10). Por isso a sugestão é o mínimo: só o
  primeiro nome, só para falar com quem decide numa conversa de empresa para empresa, nada do MEI (em que a empresa e
  a pessoa se confundem), o opt-out de sempre e, a quem perguntar de onde veio o nome, a resposta verdadeira (o
  cadastro público da empresa na Receita). O registro das operações de tratamento ganha a linha nova.
- **Travas:** a BrasilAPI e a reserva entram na lista dos endereços permitidos (trava 26) por PR; nada vindo da
  consulta é instrução (trava 23); o nome nunca é inventado nem completado pela IA (DEC-032).

## 5. O que cada um precisa, na ordem de construir

| # | Mecanismo | Servidor | Projeto | Travas |
| --- | --- | --- | --- | --- |
| 1 | A revisão das conversas | nada | a rotina no `projeto.md` | nenhuma nova |
| 2 | Quem decide, pela Receita | a consulta (07 ou um workflow novo), o CNPJ e o nome no CRM | o relatório | 26 (os endereços) |
| 3 | A biblioteca | guardar, listar e tirar (o 17 e um workflow novo), mandar pela fila | a lista na leitura | nova: só o Jean guarda |
| 4 | A agenda real | ler o endereço secreto, os ocupados e as reservas | nada novo | 40 (a exceção) |

A sugestão é construir nessa ordem: do que não muda o servidor para o que muda a trava 40.

## Questões abertas para o Jean

Também em [questoes-abertas.md](../questoes-abertas.md), com o número.

- **Q-091 (a agenda):** a exceção na trava 40. Sugestão: um workflow só lê o endereço secreto, sem credencial do Google
  nem OAuth; o endereço fica numa variável do servidor nova (como a chave do HMAC), fora do git e do banco. O ADR 0009
  do `saas-standards`, que o orquestrador mantém, ganha a exceção antes do código.
- **Q-092 (a agenda):** o que se guarda e de quanto em quanto tempo. Sugestão: só o começo e o fim dos ocupados dos
  próximos 30 dias, lidos a cada 15 minutos; o compromisso marcado como "disponível" e o de dia inteiro não ocupam.
- **Q-093 (a agenda):** de onde vêm os horários de reunião e quanto dura a reserva. Sugestão: o briefing diz a duração
  e a faixa (por exemplo, 30 minutos, das 9h às 18h, de segunda a sexta); ela oferece dois dos próximos 3 dias úteis,
  um de manhã e um de tarde, quando der; a reserva vale até o Jean confirmar ou recusar, no máximo 2 dias úteis.
- **Q-094 (a revisão):** o alcance. Sugestão: até 30 conversas dos últimos 7 dias, as que tiveram resposta primeiro;
  no relatório, no máximo 5 mudanças propostas, cada uma com o exemplo, sem nome nem número de quem conversou.
- **Q-095 (a biblioteca):** os tipos e o tamanho. Sugestão: PDF e imagem até 10 MB e vídeo até 16 MB (o limite do
  WhatsApp para vídeo), até 30 materiais.
- **Q-096 (a biblioteca):** onde guardar. Sugestão: no banco dela, fora do git, que já está no backup da VPS (DEC-067);
  sem serviço de arquivo de fora.
- **Q-097 (a biblioteca):** por onde o Jean lista e tira. Sugestão: só pelo WhatsApp dele (guardar, listar e tirar com o
  "pode"), sem comando novo no MCP; no Projeto, a lista aparece na leitura, sem mudar nada.
- **Q-098 (a biblioteca):** quem decide que cabe. Sugestão: o manual de cada negócio ganha a lista dos materiais e
  quando cada um cabe (por exemplo, a apresentação depois do primeiro sinal de interesse, ou quando pedem); sem o ok do
  Jean a cada envio, e nunca na abertura a frio.
- **Q-099 (quem decide):** como achar o CNPJ. Sugestão: primeiro o site da empresa, depois a pesquisa com o nome e a
  cidade, e só vale com os dígitos verificadores e o nome e a cidade da Receita batendo.
- **Q-100 (quem decide):** a API. Sugestão: a BrasilAPI, com a do CNPJá e a Minha Receita de reserva; nenhuma paga.
- **Q-101 (quem decide):** o que guardar e o limite da LGPD. Sugestão: só o primeiro nome e a qualificação de um sócio
  administrador, nunca o CPF, a idade nem a lista dos sócios; nada no MEI e no empresário individual; a origem e a base
  legal registradas; o teste de balanceamento do legítimo interesse escrito num documento jurídico seu antes de ligar.
- **Q-102 (quem decide):** como usar o nome. Sugestão: só quando há um sócio administrador só, pelo primeiro nome
  ("Consigo falar com a Fulana?"), sem dizer de onde veio, a menos que perguntem; e a empresa cuja atividade não é do
  nicho sai da prospecção, com o número no relatório.

## Fontes

- [Google: sincronizar a agenda com outros programas](https://support.google.com/calendar/answer/37648?hl=pt) (o
  endereço secreto no formato iCal, o "Redefinir", a conta do trabalho), consultado em 03/12/2026.
- [CNPJá: a API pública](https://cnpja.com/en/api/open) (gratuita, 5 consultas por minuto por endereço), consultado em
  03/12/2026.
- [Minha Receita](https://awesome.ecosyste.ms/projects/github.com%2Fcuducos%2Fminha-receita) (a cópia mensal dos dados
  abertos da Receita), consultado em 03/12/2026.
- [Catálogo de APIs do governo: Consulta CNPJ](https://www.gov.br/conecta/catalogo/apis/consulta-cnpj) (o QSA pelo
  Serpro), consultado em 03/12/2026.
- [Material do governo federal sobre transparência e proteção de dados](https://www.gov.br/acessoainformacao/pt-br/lai-para-sic/transparencia-passiva/capacitacao/workshops/transparencia-e-protecao-de-dados-pessoais-1-1.pdf)
  (o dado público e a finalidade), consultado em 03/12/2026.
- [ANPD: a deliberação do guia do legítimo interesse](https://www.gov.br/anpd/pt-br/assuntos/deliberacoes-do-conselho-diretor-1/circuitos-deliberativos-2024/cd-03-2024-votos.pdf),
  consultado em 03/12/2026.
