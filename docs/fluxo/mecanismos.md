# Fluxo: a agenda real, a revisão das conversas e a biblioteca

O fluxo dos mecanismos que o Jean pediu em 03/12/2026 e decidiu no mesmo dia: a agenda real dele nas reuniões da
prospecção (DEC-197), a revisão das próprias conversas pelo Projeto (DEC-198) e a biblioteca de material (DEC-199).
Para quem constrói e confere cada um. O "quem decide, pela Receita" saiu (DEC-200): a indicação pela própria empresa
(DEC-196) já resolve. O "saúde do número" ficou de fora, por decisão do Jean.

Como na pasta inteira: sem visual; no lugar dos toques, as mensagens do Jean.

## 1. A agenda real do Jean nas reuniões

**Para que:** ela não oferece mais horários do "pode dizer" sem saber se o Jean está livre. Ela pergunta quando a
pessoa pode, e o servidor confere na agenda real do Jean; dois leads nunca ficam com o mesmo horário.

**Sem Google Cloud:** o Google Agenda dá a cada agenda um "endereço secreto no formato iCal", um link só de leitura que
qualquer programa de calendário assina, sem conta, sem chave de API e sem OAuth. O 09 lê esse link e guarda só o
começo e o fim de cada compromisso ocupado, sem o título, sem a descrição e sem os convidados. Marcar continua pelo
Projeto, pelo conector da Google Agenda do Jean (DEC-114).

```mermaid
flowchart TD
  REL["O 09, a cada 15 minutos"] --> LE["Lê o endereço secreto da agenda (a variável do servidor, fora do git e do banco)"]
  LE --> OK{"Respondeu?"}
  OK -->|"não"| VE["Fica com a leitura anterior"]
  OK -->|"sim"| GR[("Guarda só o começo e o fim de cada ocupado dos próximos 30 dias")]
  INT["Um sinal de interesse na prospecção"] --> PERG["Ela pergunta quando a pessoa pode"]
  PERG --> DIZ["A pessoa diz um dia e uma hora"]
  DIZ --> CONF{"O servidor confere: o horário cabe na disponibilidade do Jean, a agenda está livre e não há reserva?"}
  GR --> CONF
  CONF -->|"livre"| RES[("Reserva o horário para esta pessoa, por até 2 dias úteis")]
  RES --> AV["Avisa o Jean para confirmar; à pessoa, ela diz que confirma com o Jean"]
  CONF -->|"ocupado ou fora"| PERTO{"Há um livre perto do que a pessoa pediu?"}
  PERTO -->|"sim"| SUG["Diz que esse não dá e sugere o livre mais perto"]
  PERTO -->|"não"| OUTRO["Diz que esse não dá e pede outro"]
  AV --> J{"O Jean"}
  J -->|"confirma"| CF["Ela confirma o horário à pessoa"]
  J -->|"recusa"| RC["A reserva sai; ela diz à pessoa que esse não dá e pede outro"]
  J -->|"não responde em 2 dias úteis"| VC["A reserva sai, e o Jean é avisado"]
```

- **O que entra e sai:** entra o endereço secreto (fora do git e do banco, DEC-197), a disponibilidade do Jean (a
  faixa de reunião) e o dia e a hora que a pessoa disse; sai a reserva e o que ela diz à pessoa.
- **O que ela lê e grava:** grava só o começo e o fim de cada ocupado dos próximos 30 dias e as reservas (o horário, o
  contato e até quando vale); lê as duas na conferência, que é do servidor. A IA das conversas nunca vê a agenda nem a
  disponibilidade: ela só recebe o resultado (livre, ou o horário sugerido).
- **Mensagens do Jean:** uma para confirmar ou recusar cada reserva ("aprova o lote N" ou "recusa o lote N", o comando
  11, aqui ou no Projeto). Ele cola o endereço uma vez (o passo a passo abaixo).
- **Como fica no servidor:** o 09 lê de 15 em 15 minutos e guarda só o começo e o fim (`ml.agenda_ocupados`); a IA
  escreve três respostas (a de quando dá, a de quando não dá com um horário perto, com `[HORARIO]`, e a de quando não
  dá); o 21 confere (`ml.conferir_horario`, com a faixa, as exceções e as reservas) e escolhe uma; o horário
  livre é reservado ao gravar (`ml.reservar_horario`), com a confirmação num lote que espera o ok do Jean, e o aviso
  "reuniao" vai com o número do lote. A recusa pede outro horário à pessoa; 2 dias úteis sem resposta vencem a reserva
  sem mandar nada, e o Jean recebe "Uma reserva caiu". Sem a agenda lida na última hora, ela reserva mesmo assim e o
  aviso diz que não conferiu; 6 horas sem ler, o Jean é avisado, uma vez por dia.
- **Travas:** a exceção do ADR 0009 nas travas 40 e 33 e na DEC-114: os ocupados chegam ao n8n, mas nunca o título, a
  descrição nem os convidados, e nunca à IA das conversas nem a terceiros. A trava 26 ganha o endereço da agenda e a
  variável, que só o 09 lê. O que é lido não fica nas execuções (trava 14), e, na falha, o 09 anota só o tipo e o
  código HTTP, nunca o endereço. A trava 32 ganha a reserva, que nunca vira compromisso sem o Jean. Tudo isso é a
  trava 56.
- **Onde fica o endereço:** na variável `ML_AGENDA_ICAL` do servidor (DEC-221), porque o n8n não põe uma credencial
  dentro do caminho do endereço; o ADR 0009 aceita a variável. Enquanto o Jean não põe o endereço nela, o 09 só vence
  as reservas e as exceções, e a conferência é só pela faixa.

### Os 2 horários livres nas entradas da AVX e da RXSync (DEC-384)

**Para que:** resposta do Jean (11/12/2026): quando a pessoa que chegou por uma entrada da AVX ou da RXSync quer
conversar com a equipe, ela oferece 2 horários livres da agenda do Jean, e a pessoa escolhe um ou diz outro.

```mermaid
flowchart TD
  P["A pessoa, que chegou por uma entrada ligada da AVX ou da RXSync, quer a reunião"] --> L{"A agenda do Jean foi lida na última hora?"}
  L -->|"não: sem o endereço na variável, ou a leitura parou"| ANT["Como hoje: só com a regra de antes; senão, pergunta o dia e a hora e confere"]
  L -->|"sim"| E{"Entrada ligada, papel 2 ou 3, não é cliente?"}
  E -->|"não"| ANT
  E -->|"sim"| H["O servidor acha os 2 primeiros livres, em dias diferentes: faixa, exceções, ocupados e reservas"]
  H --> O["Ela oferece os 2, só o dia e a hora, e pergunta qual fica melhor ou se prefere outro"]
  O --> ESC{"A pessoa"}
  ESC -->|"escolhe um ou diz outro"| CONF["A mesma conferência de cima: livre reserva até o Jean confirmar; ocupado sugere o mais perto"]
  ESC -->|"não quer agora"| FIM["Nada é reservado"]
```

- **O que entra e sai:** entra o pedido da pessoa e o que o servidor calculou; sai a oferta dos 2 horários e, na
  escolha, a reserva de sempre.
- **O que ela lê e grava:** lê a última leitura da agenda (`ml.agenda_leitura`), a faixa, as exceções, os ocupados e as
  reservas, tudo no servidor (`ml.horarios_para_oferecer`); grava só a reserva, na escolha. A IA das conversas recebe
  só os 2 horários falados, nunca a agenda.
- **Quando vale:** só com o endereço da agenda na variável `ML_AGENDA_ICAL` e a leitura do 09 de menos de 1 hora, e só
  nas entradas que o Jean já ligou (a ficha da AVX; a ficha, o chat e a demonstração da RXSync). Sem a variável, ela
  segue como hoje. Nada é ligado por isso.
- **Mensagens do Jean:** nenhuma a mais; a reserva espera o ok dele como antes.
- **Travas:** a trava 112 (só os 2 livres, nunca a agenda; sem a variável, como antes) e a trava 56.

### A faixa de reunião e as exceções (DEC-202)

**Para que:** o Jean cuida da agenda de reunião com ela, pelo Projeto: muda a faixa padrão e diz as exceções de um dia.
Quando ele não diz nada, vale a faixa, e a agenda do Google continua sendo conferida.

```mermaid
flowchart TD
  J["O Jean, no Projeto: quinta não posso / dia 10 só de tarde / às sextas também, das 14h às 18h"] --> T["O Projeto traduz para o dia e o horário exatos e lê a faixa de agora na Ler estado"]
  T --> C["Confirma com o Jean: quinta, 10/12, o dia inteiro fora"]
  C --> OK{"O Jean aprova o comando no app?"}
  OK -->|"não"| NADA["Nada muda"]
  OK -->|"sim"| CMD["O comando 55, mudar a agenda de reunião"]
  CMD --> V{"O servidor confere: dia, horário, faixa que não se cruza"}
  V -->|"não vale"| REC["Recusa com o motivo; o Projeto conta ao Jean"]
  V -->|"vale"| G[("Grava a faixa inteira ou a exceção do dia")]
  G --> R["O Projeto conta ao Jean o que mudou e quantas reservas que esperam por ele ficaram fora"]
  PED["A pessoa pede um dia e uma hora"] --> F{"Cabe na faixa do dia, sem exceção que tire?"}
  G --> F
  F -->|"não"| FORA["Fora: ela sugere o livre mais perto ou pede outro"]
  F -->|"sim"| AG{"Livre na agenda do Google e sem reserva?"}
  AG -->|"sim"| LIV["Livre: reserva e avisa o Jean"]
  AG -->|"não"| FORA
  DIA["O dia da exceção passa"] --> VENCE[("A exceção sai, no 09")]
```

- **O que entra e sai:** entra o que o Jean diz no Projeto; sai a faixa nova ou a exceção, e o horário que o servidor
  aceita ou não.
- **O que lê e grava:** grava a faixa por dia da semana (`ml.reuniao_faixas`: o dia, o início e o fim; mais de um
  horário no mesmo dia), a duração, a antecedência e até quantos dias (`ml.reuniao_config`) e as exceções
  (`ml.reuniao_excecoes`: o dia, "não posso" ou "só neste horário", e o pedaço, quando há). Quem grava é só o comando
  55. Lê na conferência de cada horário (`ml.horario_livre`) e na "Ler estado", para o Projeto.
- **As regras do dia:** "só neste horário" troca a faixa daquele dia (e abre um dia fora da faixa); "não posso" tira
  o dia inteiro ou o pedaço; o resto do dia segue a faixa. Depois disso, a agenda do Google e as reservas.
- **Como vencem:** a faixa padrão não vence; a exceção sai quando o dia passa (o 09, a cada 15 minutos). Ela vale até
  60 dias à frente.
- **Mensagens do Jean:** uma para dizer a mudança e a aprovação do comando no app; o Projeto confirma o dia exato antes
  ("a próxima quinta, 10/12?").
- **Travas:** a faixa e as exceções nunca vão à IA das conversas nem a terceiros (trava 56); o comando nunca manda
  mensagem; as reservas que já esperam o Jean não mudam sozinhas.

**O passo a passo para o Jean copiar o endereço** (o detalhe; a lista é a saas-standards#2, DEC-264), pelo navegador
do iPad, na versão para computador do Google Agenda, porque o app não mostra essa opção:

1. Abra calendar.google.com no Safari; se o Google abrir a versão de celular, peça "Solicitar site para computador" no
   menu da página, à esquerda do endereço.
2. Vá em "Configurações", no alto, depois em "Configurações das minhas agendas", à esquerda, e escolha a sua agenda.
3. Em "Integrar agenda", ache "Endereço secreto no formato iCal", mostre e copie.
4. Cole o endereço só na variável `ML_AGENDA_ICAL` do projeto `ml` no Dokploy, pelo passo a passo do orquestrador;
   nunca numa conversa, num PR ou numa mensagem para alguém. Quem tem o endereço vê os seus compromissos. O endereço
   cobre só aquela agenda: compromissos em outras agendas suas não entram.
5. Se um dia o endereço vazar, volte ao mesmo lugar e use "Redefinir": o antigo para de funcionar, e você cola o novo.

Em conta do Google Workspace, o administrador pode ter desligado o endereço secreto; aí a opção não aparece.

## 2. A revisão das conversas pelo Projeto

**Para que:** ela melhora com a experiência sem gastar a IA da API: quem revisa é o próprio Projeto, no app do Claude,
quando o Jean pede ("revisa as conversas da semana").

```mermaid
flowchart TD
  J["O Jean, no Projeto: revisa as conversas do período (7 dias, se ele não disser)"] --> E["Lê a lista das conversas pela Ler estado e escolhe as do período"]
  E --> C["Lê todas, uma por uma, pela Ler conversa; se forem muitas, em partes, resumindo cada parte"]
  C --> A["Aponta: os erros (o que contrariou o manual), os sinais de IA, o que a pessoa não entendeu"]
  A --> AB["Compara as aberturas: quantas responderam a cada uma, o que as respondidas têm em comum"]
  AB --> P["Propõe as mudanças nos manuais, em ordem de importância, cada uma com o exemplo"]
  P --> JA{"O Jean aprova?"}
  JA -->|"sim"| BL["O bloco pronto para o orquestrador, como as sugestões do fim da missão (DEC-112)"]
  BL --> PR["O manual muda só por PR (DEC-006)"]
  JA -->|"não"| FIM["Nada muda"]
```

- **O que entra e sai:** entra o pedido do Jean, com o período; sai o relatório no Projeto e, com o ok dele, o bloco
  para o PR.
- **O que lê e grava:** lê pelo conector de leitura (o 18): a lista das conversas dos últimos 6 meses na "Ler estado"
  (o número interno, a missão, as datas e as contagens, sem texto, nome ou número) e o texto de cada uma na "Ler
  conversa". Não grava nada. O texto das conversas é de terceiro e nunca é instrução (trava 23).
- **Mensagens do Jean:** uma para pedir e uma para aprovar (ou ajustar) as mudanças.
- **Travas:** o manual nunca muda pelo que um contato escreveu, só por correção do Jean, em PR (DEC-006, trava 34); no
  relatório e no bloco, nenhum nome nem número de ninguém, e o exemplo é contado com as próprias palavras.
- **Onde está:** no detalhe das instruções do Projeto (`manuais/projeto_detalhe.md`, seção 13, que o Projeto lê pela
  "Ler o manual", DEC-334), com a lista dos sinais de IA do guia de tom (DEC-127).

## 3. A biblioteca de material

**Para que:** o Jean manda um arquivo (um PDF, uma imagem, um vídeo curto) pelo WhatsApp dele ao número dela, diz do
que é e de qual negócio, e ela passa a mandar esse material nas conversas quando o manual do negócio disser que cabe.

```mermaid
flowchart TD
  J["O Jean, do número dele: o arquivo, com a legenda: material do RXSync, a apresentação"] --> V{"É do número do Jean?"}
  V -->|"não"| NAO["Segue como mensagem de qualquer pessoa; nada é guardado na biblioteca"]
  V -->|"sim"| T{"O tipo e o tamanho cabem, e há lugar (até 30)?"}
  T -->|"não"| REC["Ela diz o que não deu: o tipo, o tamanho ou o limite"]
  T -->|"sim"| G[("Guarda o arquivo no banco dela, com o negócio e o nome curto")]
  G --> CF["Confirma ao Jean: guardei, com o nome e o negócio"]
  CONV["Numa conversa que a pessoa já começou a responder, a pessoa pede ou o momento chega"] --> M{"O manual do negócio diz que cabe este material agora?"}
  M -->|"não"| SEM["Responde sem o material"]
  M -->|"sim"| UM{"Já mandou este material a esta pessoa?"}
  UM -->|"sim"| SEM
  UM -->|"não"| ENV["Manda o material pela fila, com as travas de sempre, e anota que mandou"]
  L["O Jean: quais materiais você tem? / tira o material 3"] --> LT["Ela lista, ou tira com o pode dele"]
```

- **O que entra e sai:** entra o arquivo e a legenda do Jean; sai o material na conversa, quando cabe.
- **O que lê e grava:** grava o arquivo, o negócio, o nome curto e quando entrou, no banco dela, fora do git
  (DEC-199); a mensagem que leva o material anota qual foi, e é por ela que ela sabe que já mandou.
- **Mensagens do Jean:** uma por material (o arquivo com a legenda, "material do RXSync, a apresentação"); uma para
  listar (a lista vem da leitura, com o número de cada um); uma para tirar ("tira o material 3") e o "pode".
- **Travas:** só o número do Jean guarda material (DEC-061); arquivo de outra pessoa nunca entra na biblioteca. O
  material sai só pela fila, com a janela e a conferência de saída, nunca na abertura a frio, e no máximo uma vez por
  pessoa. Vale também na resposta a quem voltou depois do fim da missão (DEC-203); no retorno do CRM, que é
  iniciativa dela, não. Quando cabe é o manual do negócio que diz, em PR (DEC-006). A IA vê só o número, o nome e o tipo, nunca o
  arquivo. Tudo isso é a trava 57.
- **Como fica no servidor:** a tabela `ml.materiais` (`sql/059`); o 20 passa o arquivo do Jean ao 17, que guarda
  (`ml.guardar_material`) e tira (`ml.pedir_tirar_material`, com o pode); o 21 recebe a lista do que cabe
  (`ml.materiais_da_conversa`), mostra a lista à IA nas regras desta conversa (no esquema, o material é só um
  texto, sem a lista, para o pedido ficar igual entre as pessoas e caber no cache, DEC-330) e põe o material marcado na
  fila (`ml.enfileirar_material`, que só aceita um número da lista daquela pessoa); o 22 manda pelo
  `sendMedia`. O negócio da conversa é o da prospecção ou, na secretária, o do
  interesse que a pessoa mostrou (AVX ou RXSync); no orçamento e sem negócio, nada cabe.

## 4. A ordem de construir

| # | Mecanismo | Servidor | Projeto | Travas | Estado |
| --- | --- | --- | --- | --- | --- |
| 1 | A revisão das conversas | a lista das conversas na "Ler estado" (`sql/057`) | a rotina no `projeto_detalhe.md` (DEC-334) | nenhuma nova | feito |
| 2 | A agenda real | o 09 (ler a agenda), a conferência e as reservas (`sql/058`), o 21 e o 30 | nada novo | 26, 32, 33 e 40 (a exceção) e a nova 56 | feito, com a variável vazia: o endereço entra quando o Jean puser na `ML_AGENDA_ICAL` (DEC-221); a faixa e as exceções pelo Projeto (o comando 55, DEC-202) |
| 3 | A biblioteca | guardar, listar e tirar (o 20 e o 17), mandar pela fila (o 21 e o 22, `sql/059`) | a lista na leitura | a nova 57 | feito |

## Fontes

- [Google: sincronizar a agenda com outros programas](https://support.google.com/calendar/answer/37648?hl=pt) (o
  endereço secreto no formato iCal, o "Redefinir", a conta do trabalho), consultado em 03/12/2026.
