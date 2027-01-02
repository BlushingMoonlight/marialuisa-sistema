# Fluxo: os mecanismos que servem a todas as missões

A agenda real, a revisão das conversas, a biblioteca de material, as falhas, a leitura do estado, a Revisora, a escalada,
a troca de modelo e o diário de bordo. Os três primeiros são os mecanismos que o Jean pediu em 03/12/2026 e decidiu no mesmo dia: a agenda real dele nas reuniões da
prospecção (DEC-197), a revisão das próprias conversas pelo Projeto (DEC-198) e a biblioteca de material (DEC-199).
Para quem constrói e confere cada um. O "quem decide, pela Receita" saiu (DEC-200): a indicação pela própria empresa
(DEC-196) já resolve. O "saúde do número" ficou de fora, por decisão do Jean. As falhas dos workflows, resolvidas só quando o workflow roda bem
de novo (DEC-405), estão na seção 5. A leitura do estado pelo Projeto, o resumo e o completo (DEC-487 a DEC-489), está
na seção 6; a Revisora, a escalada, a troca de modelo e o diário de bordo, nas seções 7 a 10.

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
  aviso diz que não conferiu; 6 horas sem ler, entra no registro técnico (DEC-626).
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

**O passo a passo para o Jean copiar o endereço** (o detalhe; a lista é a "Lista de tarefas", DEC-494), pelo navegador
do iPad, na versão para computador do Google Agenda, porque o app não mostra essa opção:

1. Abra calendar.google.com no Safari; se o Google abrir a versão de celular, peça "Solicitar site para computador" no
   menu da página, à esquerda do endereço.
2. Vá em "Configurações", no alto, depois em "Configurações das minhas agendas", à esquerda, e escolha a sua agenda.
3. Em "Integrar agenda", ache "Endereço secreto no formato iCal", mostre e copie.
4. Cole o endereço só na variável `ML_AGENDA_ICAL` do projeto `maria` no Dokploy, pelo passo a passo do orquestrador;
   nunca numa conversa, num PR ou numa mensagem para alguém. Quem tem o endereço vê os seus compromissos. O endereço
   cobre só aquela agenda: compromissos em outras agendas suas não entram.
5. Se um dia o endereço vazar, volte ao mesmo lugar e use "Redefinir": o antigo para de funcionar, e você cola o novo.

Em conta do Google Workspace, o administrador pode ter desligado o endereço secreto; aí a opção não aparece.

## 2. A revisão das conversas pelo Projeto

**Para que:** ela melhora com a experiência sem gastar a IA da API: quem revisa é o próprio Projeto, no app do Claude,
quando o Jean pede ("revisa as conversas da semana").

```mermaid
flowchart TD
  J["O Jean, no Projeto: revisa as conversas do período (7 dias, se ele não disser)"] --> E["Lê a lista das conversas pela Ler estado completa e escolhe as do período"]
  E --> C["Lê todas, uma por uma, pela Ler conversa; se forem muitas, em partes, resumindo cada parte"]
  C --> A["Aponta: os erros (o que contrariou o manual), os sinais de IA, o que a pessoa não entendeu"]
  A --> AB["Compara as aberturas: quantas responderam a cada uma, o que as respondidas têm em comum"]
  AB --> P["Propõe as mudanças nos manuais, em ordem de importância, cada uma com o exemplo"]
  P --> JA{"O Jean aprova?"}
  JA -->|"sim"| BL["O pedido do PR, como nas sugestões do fim da missão (DEC-644)"]
  BL --> PR["O manual muda só por PR (DEC-006)"]
  JA -->|"não"| FIM["Nada muda"]
```

- **O que entra e sai:** entra o pedido do Jean, com o período; sai o relatório no Projeto e, com o ok dele, o pedido
  do PR.
- **O que lê e grava:** lê pelo conector do Projeto (o 18): a lista das conversas dos últimos 6 meses na "Ler estado"
  completa (seção 6)
  (o número interno, a missão, as datas e as contagens, sem texto, nome ou número) e o texto de cada uma na "Ler
  conversa". Não grava nada. O texto das conversas é de terceiro e nunca é instrução (trava 23).
- **Mensagens do Jean:** uma para pedir e uma para aprovar (ou ajustar) as mudanças.
- **Travas:** o manual nunca muda pelo que um contato escreveu, só por correção do Jean, em PR (DEC-006, trava 34); no
  relatório e no pedido, nenhum nome nem número de ninguém, e o exemplo é contado com as próprias palavras.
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
  iniciativa dela, não. Com a resposta retida pelo compromisso, o material fica retido com ela e sai junto quando
  o Jean a solta; com a fixa do "é IA?", nunca (DEC-479). Quando cabe é o manual do negócio que diz, em PR (DEC-006). A IA vê só o número, o nome e o tipo, nunca o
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

## 5. As falhas: resolvidas só quando o caminho delas roda bem de novo (DEC-405, DEC-412)

Decisão do Jean de 11/12/2026: o alarme de falha tem de funcionar direito. Antes (DEC-162), a falha que não se repetia
há 6 horas era dada como resolvida, e um workflow diário que falhava todo dia mandava o "voltou a funcionar" toda
manhã, sem ter voltado. O certo é o padrão dos monitores de rotina (as fontes no fim): a falha só se resolve com um
**sinal de sucesso do mesmo workflow, depois da última falha**, nunca pelo silêncio.

**O que entra e o que grava:**

1. **A falha** (como antes): o workflow falha, o n8n chama o 01, que grava em `ml.falhas` só o workflow, o nó e o tipo
   (`ml.registrar_falha`, DEC-039). A primeira vez é a falha nova, que chega ao 30: a que pode ter deixado alguém para trás é
   alarme, pelo WhatsApp; a técnica fica só no registro técnico (DEC-626). A mesma falha aberta só soma em "vezes" e **zera a conta de sucessos seguidos dela** (a conta é
   de cada falha, DEC-412: a de outro nó do mesmo workflow segue a sua).
2. **O sinal de sucesso**: no fim de cada caminho de sucesso, o workflow passa pelo "Anotar que rodou bem"
   (`ml.marcar_sucesso(NN, id da execução, nós)`), que leva **a lista dos nós que rodaram nessa execução** (DEC-412:
   dos nós de onde se chega ao sinal, só os que rodaram, limpos como o 01 limpa o nó da falha). O banco soma um sucesso
   seguido **só na falha aberta daquele workflow cujo nó está na lista**: um comando só, sem nada da conversa, e a mesma
   execução conta uma vez para cada falha, mesmo que passe pelo sinal por dois caminhos (os ids das 3 últimas ficam na
   falha). Quem falhou no meio nunca chega lá. Assim, o caminho diário que falha não ganha os sucessos do outro
   gatilho, a ação quebrada de um webhook não ganha os das outras ações, e o pedaço quebrado de um subworkflow não
   ganha os dos outros chamados. A falha sem nó (o erro antes de qualquer nó) conta pelo workflow, como antes, e também
   a de um nó fora de qualquer caminho até o sinal (o "Parar com alerta" do 95, o "Devolver o resultado" de depois do
   sinal): o sinal leva a lista fixa deles ("fora"), gerada do desenho do workflow. Se o
   banco piscar no sinal, o workflow segue sem falha e com o mesmo resultado: só a conta perde aquele sucesso. Quem é
   chamado por outro workflow devolve, depois do sinal, o mesmo resultado de antes ("Devolver o resultado").
3. **De hora em hora, o 01** (`ml.vigiar_falhas_e_comandos`), para cada falha aberta:
   - a falha tem **3 sucessos seguidos do caminho dela depois da última vez que se repetiu** (como o "recovery
     threshold" do Sentry, contra a falha intermitente): fecha a falha e manda o "voltou a funcionar", uma vez;
   - ou o caminho dela rodou bem 1 vez e ela está há 24 horas sem se repetir (DEC-538);
   - ou, só na **técnica**, ela **parou de se repetir**: o workflow roda bem por outro caminho e já são 8 dias; ou, nos que não têm
     o sinal (07, 08 e 18), 48 horas. Nunca menos que o dobro do intervalo entre as repetições, para a que falha toda semana
     não fechar no meio. O aviso diz isso, e não que rodou bem;
   - a que pode ter deixado alguém para trás (um lead, uma resposta) só fecha pelo caminho dela, e com pelo menos 1 hora sem se
     repetir; se já fechou e voltou no último dia, 24 horas. Se ela parou num "Parar com alerta" ou veio sem nó, só conta o sucesso
     em que rodou o nó de prova dela (`ml.prova_da_falha`), nunca o de um pedido recusado ou de robô;
   - a falha se repetiu depois do último aviso, que foi há 6 horas ou mais: "a falha continua", com quantas vezes (o Jean só recebe a primeira, e só se ainda não sabia dela; DEC-536);
   - nem uma coisa nem outra: fica aberta e calada. É o caso do workflow que nunca mais roda (desligado): sem lembrete
     sem fim e sem "voltou".
4. **A falha do próprio 30** (DEC-038, DEC-402): continua sem aviso pelo 30 e com o e-mail direto do 01 na falha nova;
   fecha em silêncio depois de 6 horas sem se repetir, como antes, para a próxima voltar a mandar o e-mail. Ela nunca
   dá o "voltou".

**O canal da falha, pelo que ela deixou para trás (DEC-525, trava 158):** a `ml.efeito_da_falha` olha o workflow e o nó. A falha
que pode ter deixado para trás um lead, uma mensagem, uma resposta, um envio ou um aviso ao Jean vai só ao WhatsApp dele
(DEC-626), e o texto diz só isso; a outra (o "Devolver o resultado", o sinal, os totais, tudo o que roda depois de o trabalho
estar feito) fica só no registro técnico. A que pode ter deixado alguém para trás tem uma linha por nó, com o alarme dela, e avisa como nova mesmo com outra falha do workflow aberta (DEC-540).
O "Devolver o resultado" devolve só o dado do item, sem o "metadata" do nó que chama outro workflow: com ele, o n8n para a
rodada do 22 no meio (DEC-542).

**As falhas em sequência, num aviso só (DEC-540, trava 167):** a que pode ter deixado alguém para trás espera na `ml.falhas_a_avisar` até
ficar 2 minutos sem outra, 10 no máximo; o 01 olha de 20 em 20 segundos e o 30 manda uma mensagem só, com os workflows e o que ficou para
trás. A sozinha chega em até 2 minutos, com o texto de sempre. As que voltaram se juntam igual, em aviso separado. Com o banco fora na hora
da falha, o aviso vai direto, sem esperar.

**A falha só conta como avisada com o envio confirmado (DEC-550, trava 167):** o 01 pega um aviso por vez, sem marcar. O 30 marca quando um
canal aceita, e o 01, quando o 30 volta bem. Sem confirmação, o aviso volta: 1, 2, 5, 10 e 20 minutos, e depois 30, até 48 vezes; no fim, fica
no registro técnico. Enquanto ele espera, as falhas novas se juntam no aviso seguinte. A que continua e a que voltou entram na mesma fila, na
mesma gravação que as marca; a que continua sai sozinha, com o texto dela.

**Os outros alarmes, pela mesma fila (DEC-559, trava 167):** o 30 põe na fila o alarme (o número, a IA, o teto, a agenda, os comandos demais, as
mensagens que não saíram e o resto da lista da DEC-536) e o aviso das perguntas antigas, e o 01 os entrega em até 20 segundos, um por um. O
número e a IA parada, e a volta deles, passam na frente de tudo; os comuns saem um por minuto.

**Os avisos que saem uma vez só, pela mesma fila (DEC-582, trava 167):** o lembrete (o 52) e a
reunião ou a correção que vence (o 09) entram na fila na mesma gravação que os marca como dados. Se algo parar no meio, nada fica marcado sem sair.
Desde a DEC-616, também o que esperava o resumo do dia e pede uma decisão do Jean, que de 21h às 8h espera a manhã. A falha desses workflows avisa o Jean.

**A mensagem que o 21 deixou no meio (DEC-583, trava 159):** quando a mensagem vai à IA, o 20 marca que ela espera. O 21 tira a marca na mesma gravação
da resposta, ou quando a conversa para de propósito. De 10 em 10 minutos, o 05 olha a que espera há 15 minutos ou mais sem nada depois: a nova volta à IA,
uma vez; a de mais de 24 horas vai ao aviso do Jean.

```mermaid
flowchart LR
  A[A pessoa escreve] --> B[20: guarda e marca que espera]
  B --> C[21: espera, IA, conferências]
  C --> D[Grava a resposta e tira a marca]
  C -. parou no meio .-> E{05: espera há 15 minutos?}
  E -- até 24 horas --> C
  E -- mais de 24 horas --> F[Aviso ao Jean]
```

**A última notícia é sempre a certa:** a volta encerra a queda que ainda não foi confirmada e sai sozinha, dizendo de quando a quando foi; a
queda nova encerra a volta que não saiu. A queda já confirmada não muda a volta. Só a que está sendo mandada naquele instante a segura, por 2
minutos no máximo. Vale também para as falhas (DEC-564): a que se resolveu sai do grupo que ainda tenta, e a volta diz desde quando foi e o que
ela pode ter deixado para trás.

| O que aconteceu | A nova tentativa |
| --- | --- |
| Um canal aceitou | Nenhuma |
| O 30 falhou antes de mandar, ou o WhatsApp recusou e o e-mail falhou | Pelos mesmos canais |
| O WhatsApp pode ter saído (o tempo acabou) e o e-mail falhou | Só por e-mail, com a chave que não deixa repetir |
| A execução caiu no meio (10 minutos sem resposta) | Só por e-mail, com a mesma chave |
| O número dela está fora do ar | Por e-mail, uma vez (DEC-626) |

```mermaid
flowchart TD
  F["Uma falha: o workflow, o nó e o tipo"] --> E{"O que ela pode ter deixado para trás?"}
  E -->|"lead, mensagem, resposta, envio ou aviso"| J["Junta as da sequência: 2 minutos sem outra, 10 no máximo"]
  J --> W["Um aviso só, no WhatsApp do Jean, com essa frase; com o número fora, o e-mail de emergência (DEC-626)"]
  W --> C{"Um canal aceitou?"}
  C -->|"sim"| M1["As falhas contam como avisadas"]
  C -->|"não, ou sem resposta"| J2["Espera e tenta de novo, até 48 vezes"]
  J2 --> W
  F -->|"o banco fora"| EB["O e-mail de emergência"]
  E -->|"nada"| T["Só o registro técnico"]
  M["O 22 mandou uma mensagem"] --> R{"O que voltou?"}
  R -->|"a Evolution aceitou"| A["Enviada, também sem o id, se a leitura dele falhar"]
  R -->|"a Evolution recusou"| Q["Volta à fila; na terceira, retida"]
  R -->|"nada certo: o tempo acabou ou o 25 parou"| I["Envio incerto: não sai de novo, e o Jean é avisado"]
```

**Onde está o sinal:** em todos os workflows, menos nas exceções (a lista `SEM_SINAL` do `scripts/conferir_n8n.mjs`,
que acusa todo workflow novo sem o sinal, e o sinal com a lista dos nós velha; a lista é gerada pelo
`node scripts/sinal_caminho.mjs --gravar`, e o `--listar` mostra os workflows com mais de um gatilho ou mais de um
caminho até o sinal: 37 dos 55 em 11/12/2026): o 18 (só as ferramentas do Projeto), o 30
(o passo 4), e o 07 e o 08 (não usam o banco, trava 38). A falha delas, menos a do 30,
fica aberta e calada até se repetir. As falhas abertas antes desta regra, de workflow que não existe mais ou com o nome
fora do padrão, fecham em silêncio, uma vez, no `sql/185`.

**O próprio 01 (DEC-565):** sem outro workflow de erro, o n8n chama o próprio 01 quando ele falha, e a falha abre como as outras. Os três
caminhos dele (o erro que chega, o de hora em hora e o de 20 em 20 segundos) terminam no sinal, cada um só com os nós que rodaram: a execução
que registra a falha não fecha a falha das rodadas. E ele é publicado depois do SQL, porque chama as funções dele o tempo todo.

**Os cenários** (os testes `testes/banco/185_falha_resolve_com_sucesso.sql`,
`testes/banco/186_sucesso_pelo_caminho.sql` e `testes/n8n/falhas.mjs`). A falha técnica, sem ninguém para trás, conta igual, mas fica só no registro (DEC-626):

| Cenário | O que o Jean recebe, quando alguém pode ter ficado para trás |
| --- | --- |
| O diário que falha todo dia (o 02 às 3h30) | A falha nova no primeiro dia; depois, nada: a que continua não avisa de novo; nunca o "voltou" |
| O que volta | O "voltou a funcionar" uma vez, na rodada do 01 depois do terceiro sucesso seguido; se falhar de novo, é uma falha nova |
| O intermitente (falha, 2 sucessos, falha, 2 sucessos) | Só a falha nova; o "voltou" só depois de 3 sucessos seguidos sem falha no meio |
| O que nunca mais roda | Só a falha nova; depois, nada, e ela fica aberta |
| Dois gatilhos (o 31): o de hora em hora falha, o de 10 minutos roda bem o dia todo | Só a falha nova; nunca o "voltou" pelo outro gatilho; o "voltou" só depois de 3 rodadas boas do caminho de hora em hora |
| O subworkflow (o 22): a mídia falha, os chamados só de texto rodam bem | O texto não fecha a falha da mídia; só 3 envios de mídia seguidos, sem a falha no meio |
| O webhook de muitas ações (o 20): o áudio quebrado, o texto bom | As duas falhas abertas, cada uma com a conta dela: a do texto fecha, a do áudio fica aberta |
| O "Parar com alerta" do 95 (um nó fora de qualquer caminho até o sinal) | A falha nova; o "voltou" depois de 3 sucessos seguidos do workflow, como a falha sem nó |

**Por que não a API de execuções do n8n:** todos os workflows dela têm `saveDataSuccessExecution: none` (as execuções
de sucesso não ficam guardadas, ADR 0009), então a API não mostra o sucesso; e não há credencial da API do n8n dentro
dele (`scripts/credenciais.json`), nem deve haver: a chave da API escreve em qualquer workflow, por fora do git.

**As mensagens do Jean:** nenhuma. Desde a DEC-536, a tabela diz o que chega ao 30, e ao Jean vai uma vez por problema e outra na
volta, pelo WhatsApp, e só da falha que pode ter deixado alguém para trás; a técnica fica só no registro técnico (DEC-626).

## 6. A leitura do estado pelo Projeto: o resumo, o completo e as escaladas (DEC-487 a DEC-489)

**Para que:** o Jean pergunta no Projeto como as coisas estão e vê, de uma vez, o que espera por ele, sem que cada
leitura gaste o contexto do Projeto com o estado inteiro (que passou de 180 mil caracteres em 18/12/2026).

```mermaid
flowchart TD
  J["O Jean, no Projeto: como estão as coisas? / o que está esperando por mim?"] --> R["A Ler estado, sem o completo: o resumo"]
  R --> RS["As missões abertas, as escaladas, os lotes esperando, os leads novos, as falhas abertas, o gasto e os últimos comandos"]
  RS --> ESC{"Tem escalada esperando?"}
  ESC -->|"sim"| E1["De cada uma: o contato (apelido, nome, final do número), a missão, o motivo (as regras ou o sinal) e a mensagem retida, marcados"]
  E1 --> D["O Jean decide: libera, solta, responde ou deixa, pelo comando 26, com a aprovação"]
  ESC -->|"não"| P{"Precisa do resto?"}
  P -->|"sim: os contatos, as conversas, o painel, a agenda, a biblioteca, os recados, os lembretes"| C["A Ler estado com o completo: o estado inteiro"]
  P -->|"não"| FIM["Responde com o resumo"]
```

- **O que entra e sai:** entra a pergunta do Jean; sai o resumo (ou, com o `completo` "sim", o estado inteiro). A
  ferramenta é a mesma, a "Ler estado" do 18, com o `completo` como parâmetro, como o "tudo" da "Ler o manual".
- **O que lê e grava:** lê pela `ml.ler_estado_do_projeto`, como o `ml_leitura`, que chama o resumo
  (`ml.ler_estado_resumo`) ou o completo (a `ml.ler_estado`, a mesma do 17, com o resumo das escaladas no lugar da lista curta, que
  continua só com o número, o apelido, o tipo e a data no 17, sem texto de terceiro); as escaladas pela
  `ml.escaladas_para_o_projeto` (as tabelas `escaladas`, `contatos` e `missoes`); o tipo do lote da indicação pela
  `ml.indicacoes` (DEC-488). Não grava nada.
- **O resumo:** o geral (o parar tudo, o número no ar, a IA); as missões abertas, com a contagem dos contatos; as
  escaladas (as 20 mais novas e o total); os lotes esperando, também os de missão encerrada, com o estado dela; os leads
  novos dos últimos 7 dias; as falhas abertas; o gasto da IA (hoje, no mês, e os tetos);
  as promessas em aberto, com o total e as vencidas (no completo, todas; DEC-527, `sql/276`); e os 20 últimos comandos, com
  o resultado, como no completo. Num estado de teste com 300 contatos, cerca de 3 mil caracteres.
- **Mensagens do Jean:** nenhuma nova; a pergunta de sempre.
- **Travas:** só leitura, sem telefone inteiro, e o `ml_leitura` só roda a `ml.ler_estado_do_projeto`, nunca as partes
  por fora (trava 9); o sinal que abriu a escalada, a frase da pessoa e a mensagem retida (que a Maria escreveu) vão marcados
  como texto de terceiro, com a marca imitada tirada, como na "Ler conversa" (trava 23); o contato esquecido, apagado ou
  que saiu aparece sem nome, número nem apelido.
- **Onde está:** `sql/243`; a "Ler estado" do 18; "As leituras" do `manuais/projeto.md`, que o Projeto
  lê, e o `manuais/projeto_detalhe.md` (a seção 5), que pede o completo onde lê uma parte que só ele tem.

## 7. A Revisora (DEC-215, DEC-233, DEC-236)

Confere toda resposta que a Maria escreve, antes de sair. Só diz sim ou não, com o motivo: nunca escreve a mensagem.

```mermaid
flowchart TD
  A["Rascunho da Maria"] --> B["Código: emoji, mais de uma pergunta, tamanho,<br/>frase proibida, opt-out, horário, pergunta repetida,<br/>empresa ou CNPJ fora do briefing,<br/>preço ou fechamento fora da DEC-213, negar ser IA"]
  B -->|reprova| X{"Já foram 2 reescritas?"}
  B -->|passa| P{"Fala de preço ou de desconto?"}
  P -->|sim| D
  P -->|não| C{"Sorteio: cerca de 40%"}
  C -->|não sorteado| OK["Passou"]
  C -->|sorteado| D["Juiz (IA): sim ou não por regra, em JSON"]
  D -->|"não, ou regra dura na dúvida"| X
  D -->|tudo sim| OK
  D -->|"o juiz não respondeu"| PJ{"Fala de preço ou de desconto?"}
  PJ -->|não| OK
  PJ -->|sim| RT
  X -->|não| RE["A Maria reescreve"] --> B
  X -->|"sim, e a falha é só de estilo"| OK2["A última versão sai (DEC-345)"]
  X -->|"sim, e é regra dura"| RT["Nada sai, e o Jean é avisado"]
```

- Regra dura falha na dúvida; regra de estilo pede reescrita. No máximo 2 reescritas; depois, a falha só de estilo deixa a última
  versão sair (DEC-345), e a de regra dura segura: nada sai e o Jean é avisado.
- Vale para toda resposta que a IA escreve a um contato (a conversa, o retorno, o lembrete), no workflow 24, antes da
  fila. O que a IA não escreve (a abertura aprovada pelo Jean no lote, o recado que ele ditou) passa pela conferência
  da fila, a mesma parte dura do código (DEC-233).
- O juiz não sabe se a mensagem é uma reescrita; se ele já foi sorteado, a reescrita volta a ele. Se o juiz falhar,
  vale o código, menos no que fala de preço ou de desconto, que não sai e vai ao Jean (DEC-664). No opt-out, nada sai e ninguém reescreve.
- **O que o juiz lê:** a conversa recente, a mensagem, o que o Jean combinou com o contato, o briefing, a origem do contato e, da marca, os fatos, o
  conhecimento publicado e o manual, os dois inteiros (DEC-635). Se um deles passar do limite de segurança (120.000 e 40.000 letras), o corte abre uma linha no
  registro técnico.
- Cada veredito entra no diário (a operação "revisar"), sem o texto.
- Toda falha de verdade vira um caso novo no conjunto de testes, por PR.

## 8. A escalada: a conversa que espera o Jean (DEC-227, DEC-259, trava 59)

O que ela não resolve sozinha vai ao WhatsApp do Jean na hora, com o número da escalada: a pergunta que ela não sabe
responder, a resposta retida ([negocios.md](negocios.md), seções 3.4 e 3.5), o suporte e o pedido sobre os dados pessoais (LGPD), em qualquer
conversa e já na chegada (DEC-558; [negocios.md](negocios.md), seção 3.35). A do pedido sobre os dados pausa o contato: ninguém age até
o Jean responder, em até 15 dias.

O Jean responde "libera a escalada 4, diga que eu ligo amanhã": pelo WhatsApp, vira uma ordem pendente com o "pode"
(trava 29); pelo Projeto, é o comando 26 ("liberar contato"). As duas soltam só aquele contato, e a orientação dele vai à
Maria uma vez (`ml.orientacao_do_jean`).

### 8.1 A escalada esperando e a missão encerrada (DEC-426, DEC-427, trava 130)

Vale para toda escalada (a pergunta e a retida, a do pedido sobre os dados e a do suporte).

```mermaid
flowchart TD
  Z{alguma pessoa escreveu?} -- "não, só resposta automática" --> Y[a escalada não nasce, e a conversa fica marcada como robô]
  Z -- sim --> A
  A[a escalada abre] --> B[o aviso da hora ao WhatsApp do Jean]
  B --> C{o Jean respondeu?}
  C -- "sim, com o libera" --> D[a escalada é liberada, como hoje]
  C -- "sim, por recado ou à mão pelo WhatsApp dela" --> R[(a pergunta ou a retida fecha: fechada_por jean_respondeu)]
  R --> I
  C -- "não, e virou o dia" --> E[o 93, a cada minuto, entre 9h e 18h de Brasília]
  E --> F[um lembrete só por dia, com todas as que esperam desde um dia anterior]
  F --> C
  A --> G{a missão do contato é encerrada?}
  G -- sim, por qualquer caminho --> H[(a escalada fecha: estado fechada, fechada_por missao_encerrada; o contato sai da pausa)]
  H --> I[nada mais lembra]
```

- **O lembrete (DEC-426):** a escalada que espera o Jean desde um dia anterior volta a ele pelo WhatsApp (trava 76),
  num aviso só por dia, com todas as que esperam, na primeira checagem entre 9h e 18h de Brasília, nunca no dia em que
  ela abriu (o aviso da hora já saiu). É o padrão do lembrete por dia dos Alertas do RXSync (rxsync-sistema DEC-386). O
  aviso diz, de cada uma, o número, o negócio, desde quando (a data, DEC-425) e o que o Jean manda para destravar
  ("libera a escalada N, e o que eu faço", ou "e a resposta" na pergunta e na retida, DEC-421); até 10 na lista e "mais
  N no Projeto". Nunca o texto do contato. Mensagens do Jean: nenhuma nova; a resposta é a de sempre.
- **A missão encerrada (DEC-427):** encerrar a missão (fora a permanente, que reabre com o lead novo, DEC-365, e
  guarda a escalada para o Jean liberar), por qualquer caminho (o comando, o esquecer, o fim do lote, a
  API), fecha as escaladas dos contatos dela que esperam o Jean ou que foram liberadas e ainda não foram usadas: o
  estado vira "fechada", com o motivo `missao_encerrada` e a hora, e o contato sai da pausa, porque a missão encerrada
  só responde (DEC-432). A escalada fechada não lembra, não conta no "Esperam você" do painel e não aparece na "Ler
  estado".
- **A que o Jean já respondeu (DEC-526, trava 159):** a pergunta e a resposta retida fecham quando sai um recado dele, ou o que ele
  escreveu à mão pelo WhatsApp dela, para o mesmo número e a mesma marca, escrito depois da pergunta (motivo
  `jean_respondeu`). O recado que ainda está na fila, o de antes da pergunta (também o segundo balão dele), a
  confirmação ou a recusa do horário de uma reunião e a resposta da própria Maria não fecham. A que
  pausa o contato (a LGPD, o desconto, a exceção) só sai com o "libera".
- **A que só tem resposta automática (DEC-526, trava 159):** sem nenhuma pessoa na conversa, a escalada não nasce, menos a de preço, desconto,
  LGPD, hostil e risco de bloqueio. As
  que já existiam fecharam no Merge pela mesma regra (motivo `so_automatica`), sem a pausa e sem mandar mensagem; a pausada em
  que uma pessoa escreveu depois continua esperando.
- **O "libera" da escalada fechada (DEC-430):** o 17 responde que ela foi fechada, quando (a data e a hora) e por quê
  (o motivo gravado), que não libera mais, e o que acontece com a pessoa: sem a pausa (a missão encerrada a tira ao
  fechar, DEC-432), ela responde uma vez e avisa o que for novo (DEC-178); só se outra escalada pausou o contato depois,
  ela não responde. Para falar com a pessoa: o recado pelo Projeto, que só sai se o contato tiver outra conversa aberta
  na mesma marca, ou uma missão nova. Nunca "já foi liberada".

| Passo | Lê | Grava |
| --- | --- | --- |
| O 93, a cada minuto (`ml.escaladas_para_lembrar`) | `escaladas` (esperando, de outro dia), `contatos` (a marca; o esquecido e o apagado ficam fora) | `escaladas.lembrada_em`; o aviso "escaladas_esperando" ao 30, sem o texto |
| O recado do Jean que sai (o gatilho `ml.jean_respondeu_o_contato`) | `mensagens` e `lotes` (o recado), `contatos` (o número e a marca) | `escaladas.estado`, `fechada_em` e `fechada_por` |
| A missão encerrada (o gatilho `ml.fechar_escaladas_da_missao`) | `missoes` (o estado), `contatos` (a missão) | `escaladas.estado`, `fechada_em` e `fechada_por`; `contatos.pausado_em` (DEC-432) |

## 9. A troca de modelo (DEC-205, DEC-244, trava 63)

Só dois papéis usam a IA: a Maria, que conversa, e a Revisora. Cada um tem o seu modelo na `ml.modelos`.

```mermaid
flowchart TD
  A["Jean no Projeto: troca o modelo da Revisora"] --> B["Projeto confirma papel, empresa e modelo"]
  B --> C["Comando: trocar modelo"]
  C --> D["n8n roda o conjunto de testes do papel<br/>com o modelo novo, pela chave da Maria"]
  D --> E{"Passou?"}
  E -->|sim| F["Tabela de modelos muda; o resultado<br/>se lê no Projeto (DEC-626)"]
  E -->|não| G["Fica o anterior; o que falhou<br/>se lê no Projeto (DEC-626)"]
```

Mensagens do Jean: 1 para pedir, 1 para confirmar. Duas mensagens.

**Como entrou (DEC-244):** o comando 72 ("trocar modelo") só anota o pedido, depois de o banco conferir o papel, a
empresa, o modelo e a reserva com preço, o esforço, o conjunto de testes publicado e que não há outra troca aberta. O
73, de 5 em 5 minutos, pega a troca e manda cada caso do conjunto ao 06 com o modelo em teste (só naquela troca e
naquele papel), montado como o workflow do papel monta em produção (as regras e o esquema são copiados dele; na
Revisora, os do juiz). O código confere cada resposta com a espera do caso, sem IA, e a resposta da reserva não conta. Com todos os casos certos, a tabela de
modelos muda (pelo Jean); com um errado, fica o anterior. O Jean recebe só o papel e quantos casos passaram, e vê a
tabela e a última troca na "Ler estado". A troca presa por 2 horas falha.

**O "só testar" (DEC-303):** pelo mesmo comando, com a ação `so_testar` e só o papel, o 73 roda o conjunto no modelo
que o papel já usa, e a tabela nunca muda, passe ou falhe. Mensagens do Jean: 1 para pedir, 1 para confirmar. O aviso é
o da troca, com "teste": fica no registro técnico, e ele lê o resultado no Projeto (DEC-626).

| Entra | Sai | Lê | Grava |
| --- | --- | --- | --- |
| o papel, a empresa, o modelo, a reserva e o esforço (72) | o pedido anotado ou o motivo | `ml.modelos`, o preço, `ml.manuais` | `ml.trocas_modelo`, `ml.comandos` |
| a troca pedida (73) | um pedido ao 06 por caso | `testes_<papel>`, `papel_<papel>`, o juiz | `ml.trocas_modelo` (testando) |
| as respostas (73) | os casos certos e errados | a espera de cada caso | `ml.modelos` (só com todos certos), `ml.trocas_modelo` |

## 10. O diário de bordo (DEC-217) e o que fica travado

Cada passo da IA grava uma linha só de acréscimo: a hora, o rastro, o papel e a versão do manual, a operação, de quem
para quem, a missão, o apelido do contato, o resultado, a empresa e o modelo, os tokens, o custo, o acerto do cache, o
tipo de erro e um resumo curto de vocabulário fixo. Nenhum texto de mensagem. Se a gravação falhar, o passo para e
avisa. Guarda 6 meses; os totais de cada mês ficam. No "esquece" e no opt-out, a ligação do apelido com o contato é
apagada na hora. Uma tabela de totais, refeita a cada minuto, serve o teto da IA (trava 62) e o resumo do painel
([painel-whatsapp.md](painel-whatsapp.md)).

**Travado, só por PR com "travado" no título** (trava 67): a régua, as travas, as regras e o juiz da Revisora e os
conjuntos de teste. A lista inteira é o `scripts/travados.json`.

## 11. Quando a resposta da IA não serve (DEC-160, DEC-620)

```mermaid
flowchart TD
  P["O 06 pede a resposta ao Claude"] --> Q{"Como parou?"}
  Q -->|"normal, com o JSON inteiro"| OK["A resposta segue"]
  Q -->|"recusou"| S{"A segunda tentativa está ligada, e esse tipo de recusa tem outro modelo?"}
  S -->|"sim"| O["Outro modelo do Claude responde, no mesmo pedido"]
  O -->|"respondeu"| OK
  O -->|"recusou também"| F["A falha abre no 01, e a pessoa espera"]
  S -->|"não"| F
  Q -->|"cortada, fora do formato ou fora do ar"| D["De novo em 30 segundos, uma vez"]
  D -->|"de novo não serviu"| A["A OpenAI responde só esta mensagem"]
  OK --> G["O gasto: uma linha do diário por tentativa, pelo preço do modelo que rodou"]
  A --> G
```

| Entra | Sai | Lê | Grava |
| --- | --- | --- | --- |
| o pedido (o 21, o 17, o 24, o 40, o 73 e o 98) | a resposta, ou o motivo de não ter | `ml.modelos`, a verba, `ml.ia_config` (os preços, a `segunda_tentativa` e o `cache_1h`) | `ml.diario`, `ml.uso_ia` |

- **Mensagens do Jean:** nenhuma.
- **Os dois ajustes** só mudam no banco: a `segunda_tentativa`, ligada, e o `cache_1h`, ligado desde a DEC-677.
- **O texto fixo** (as regras, o manual e o conhecimento) fica guardado na Anthropic entre uma chamada e outra, e ler o guardado custa 5% do preço:

```mermaid
flowchart TD
  C["Alguém chama o 06"] --> Q{"É o 21 respondendo a uma pessoa, com o cache_1h ligado?"}
  Q -->|"sim"| H["O texto fixo fica guardado 1 hora"]
  Q -->|"não: retorno, retomada, lembrete, ordem do Jean, juiz, parecer, chat do site"| M["O texto fixo fica guardado 5 minutos"]
  H --> L["A próxima chamada igual lê o guardado e renova o prazo"]
  M --> L
```

- **A ordem do Jean pelo WhatsApp** (o 17) leva as instruções do Projeto sem as seções que só servem ao app (`ml.manual_do_whatsapp`, DEC-677).

## 12. O conector único do Projeto (DEC-628)

**Para que:** o Jean tem um conector só no app do Claude, e por ele o Projeto lê e manda os comandos.

```mermaid
flowchart TD
  P["O Projeto chama uma ferramenta do conector n8n Maria Luísa"] --> C{"É um Comando?"}
  C -->|"sim"| A{"O Jean aprova no app?"}
  A -->|"não"| N["Nada sai do app"]
  A -->|"sim"| L
  C -->|"não: ler, buscar, segurar, proteger"| L{"O 18 confere o login do n8n"}
  L -->|"sem login"| R["401: nada roda, nem a lista das ferramentas aparece"]
  L -->|"comando"| W["O 18 chama o workflow do comando, com a origem fixa (projeto) e o pedido"]
  L -->|"o resto"| Q["A leitura, a busca ou a proteção, como antes"]
  W --> B["O banco confere, faz ou recusa, e anota em comandos"]
  B --> V["O resultado volta na resposta: ok, ou o motivo da recusa"]
```

| Passo | Entra | Sai | Lê | Grava |
| --- | --- | --- | --- | --- |
| O login | a conta do n8n dela, uma vez; o app renova sozinho | o acesso do conector | os usuários do n8n | o acesso, no n8n |
| Um comando | o `pedido`, em JSON | o `ok` ou o `motivo` | o que o comando lê | `comandos` e o que o comando muda |
| Uma leitura | os campos dela | o mesmo de antes | o mesmo de antes | nada |
| Segurar e proteger | os campos delas | o mesmo de antes | o mesmo de antes | o que protege e o registro |

- **A resposta vem na hora:** o comando que manda mensagem espera a rodada de envio, que pode levar minutos. Se a resposta não
  vier, o comando pode ter rodado: o Projeto confere os `ultimos_comandos` antes de repetir, e o mesmo recado não sai duas vezes em 30
  minutos (trava 35).
- **O WhatsApp do Jean não muda:** o 17 chama os mesmos comandos, sem a origem do Projeto.
- **Nada fica guardado:** nem o 18 nem os comandos guardam execução (trava 14).
- **Mensagens do Jean:** as de sempre; a aprovação continua uma por comando.
- **Travas:** 15, 25 e 173.

## Fontes

- [Google: sincronizar a agenda com outros programas](https://support.google.com/calendar/answer/37648?hl=pt) (o
  endereço secreto no formato iCal, o "Redefinir", a conta do trabalho), consultado em 03/12/2026.
- [Sentry: margens e limites dos monitores de rotina](https://sentry.io/changelog/2023-12-20-margins-and-thresholds-for-cron-monitors)
  (o "recovery threshold": a falha fecha depois de check-ins saudáveis seguidos), consultado em 11/12/2026.
- [Healthchecks.io: documentação](https://healthchecks.io/docs/) (o estado volta a "up" quando o sinal de sucesso
  chega; sem o sinal, fica "down"), consultado em 11/12/2026.
- [Better Stack: monitor de cron e heartbeat](https://betterstack.com/docs/uptime/cron-and-heartbeat-monitor) (a rotina
  agendada vigiada pelo sinal de vida que ela manda ao rodar), consultado em 11/12/2026.
- [n8n: a API de execuções](https://docs.n8n.io/connect/n8n-api/executions) (o filtro por `status` e `workflowId`),
  consultado em 11/12/2026.
