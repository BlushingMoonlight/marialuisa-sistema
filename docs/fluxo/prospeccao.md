# Fluxo: a missão de prospecção

A segunda missão da Maria Luísa (DEC-090): procurar clientes para um negócio do Jean, falar com eles a frio pelo
WhatsApp e entregar a ele quem tem interesse (o lead). Para o Jean e para quem constrói. Segue o método de
[LEIA-ME.md](LEIA-ME.md): só o fluxo, sem visual. O que for igual ao orçamento ([orcamento.md](orcamento.md)) é
reaproveitado e só citado aqui. O desenho foi aprovado com as respostas do Jean (DEC-100 a DEC-106); está construída e
no ar, com a busca de empresas (DEC-108) e os manuais de venda (DEC-128).

## 1. Os estados da missão e os comandos

Os mesmos do orçamento (seção 1 de [orcamento.md](orcamento.md)), com os mesmos comandos. O que muda:

- o "criar missão" leva o **papel** (`prospeccao`), o **negócio**, o **apelido**, o **ritmo** e o **roteiro do nicho**
  (DEC-104, DEC-105);
- o primeiro lote é o das **mensagens a frio**, que só saem dentro da janela e do ritmo que o Jean mandou (seção 5);
- **a prospecção não tem parecer:** o relatório é o Projeto lendo os números na "Ler estado" (seção 7); por isso, o
  estado "parecer pronto" não vem do prazo nem das respostas.

```mermaid
stateDiagram-v2
  [*] --> aguardando: criar missão, com aprovar antes
  [*] --> em_andamento: criar missão, sem aprovar antes
  aguardando --> em_andamento: aprovar lote
  em_andamento --> pausada: pausar missão
  pausada --> em_andamento: pausar missão, retomando
  em_andamento --> encerrada: pausar missão, encerrando
  pausada --> encerrada: pausar missão, encerrando
  encerrada --> [*]
```

Os estados de cada contato (DEC-104): **frio** (`a_contatar`, antes da mensagem, e `contatado`, depois dela, sem
resposta), `respondeu`, `interessado`, `lead`, `sem_interesse`, `precisa_do_jean` e `saiu`.

O `precisa_do_jean` é só o aviso: a conversa segue, e a marca sai (volta a `respondeu`) quando o Jean responde, pelo
recado, pela ordem no WhatsApp ou pela mensagem que ele manda do aparelho dela a esse contato, ou pelo comando 12
(`tirar_marca`). O briefing e o roteiro de uma missão em andamento mudam pelo comando 12 (`trocar_briefing`), sem
encerrar nem perder a conversa (DEC-345).

## 2. O pedido e o briefing (no Projeto; pelo WhatsApp, a seção 3)

```mermaid
flowchart TD
  P["O Jean pede: pesquisa a palavra X na cidade Y"] --> N["Ela faz a pesquisa profunda do nicho, sempre, sem ele pedir"]
  N --> R["O roteiro do nicho: as duas aberturas, as objeções, quando chamar o Jean, as fontes"]
  P --> B["A busca: Buscar empresas"]
  B --> L["Ela diz quantas achou e mostra a lista, com de onde veio cada uma"]
  R --> J["O Jean vê o roteiro e a lista"]
  L --> J
  J --> M["O Jean: pega as 30 primeiras e manda, com o ritmo"]
  M --> C["Ela mostra o que vai mandar e espera o pode"]
  C --> CM["Comando criar missão, com o roteiro e o ritmo"]
  CM --> X{"O n8n confere: o negócio, o nicho, o ritmo, bloqueado, na lista, em missão, sem interesse no negócio"}
  X -->|"algum problema"| REC["Recusa e diz por quê"]
  X -->|"tudo certo"| G[("Grava a missão, os contatos, o roteiro e o lote")]
```

| Item | Exemplo inventado | Grava em |
| --- | --- | --- |
| O negócio | "avx" (ou "rxsync", ou outro), sem acento | `missoes.negocio`; o `em_nome_de` é como ela se apresenta |
| O apelido | "a prospecção dos arquitetos" | `missoes.apelido` (DEC-106) |
| A oferta e o público | "automação para casas de alto padrão", "arquitetos de interiores" | `missoes.objetivo`, `missoes.publico` |
| O roteiro do nicho | as duas aberturas, as objeções, quando chamar o Jean, a pesquisa | `roteiros` (com versões, DEC-105) |
| O ritmo | "15 por dia, 10 minutos entre uma e outra, até dia 20" | `missoes.ritmo_prospeccao` (DEC-101) |
| Os dias e as horas | "dias úteis, das 9h às 17h"; sem eles, a janela padrão: de segunda a sexta, das 8h às 19h, e no sábado, das 8h às 12h (DEC-263) | `missoes.janela` |
| Avisos | o de lead, na hora, por padrão | `avisos_preferencias` |

- **Em nome de quem:** ela sempre diz para quem fala, na abertura: é o negócio do briefing (DEC-032). Ela não fala do
  Jean como pessoa, a não ser o que estiver no "pode dizer" (DEC-018).
- **O manual do negócio:** cada negócio tem os seus fatos no manual de prospecção (`manuais/prospeccao.md`), copiados
  do repositório do negócio por PR (DEC-019), e o manual de cada negócio (`manuais/negocio_<nome>.md`, DEC-128). Sem o
  manual do negócio, o Projeto não cria a missão e diz ao Jean que falta o manual, que entra por PR; se o pedido chegar
  assim mesmo, o "criar missão" recusa com `sem_manual` (DEC-164). Na AVX, as frases de redação fechada entram como estão, com a vírgula no lugar do travessão (DEC-107).
- **A AVX:** só empresas, só nos nichos da AVX da lista (`escritorios de arquitetura`, `escritorios de design de
  interiores`, `construtoras e incorporadoras`), nas cidades que o Jean der, e só com o `avx.prospeccao` ligado
  ([prospeccao-avx.md](prospeccao-avx.md); DEC-462, trava 140). O "criar missão" recusa a prospecção nova, a rodada
  nova e a indicação da AVX com ele desligado (`avx_prospeccao_desligada`), a da AVX fora dos nichos dela
  (`nicho_fora_da_avx`) e a de outro negócio num nicho da AVX (`negocio_do_nicho`); o recado do Jean passa.

## 3. A busca dos prospects (no Projeto e pelo WhatsApp do Jean)

```mermaid
flowchart TD
  PJ["No Projeto: pesquisa X em Y"] --> T["Ferramenta Buscar empresas, no conector do Projeto (o 18)"]
  WA["Pelo WhatsApp do Jean: pesquisa X em Y"] --> O17["O 17 entende: buscar_empresas"]
  T --> B7["O 07 busca no Google Maps pela SerpAPI, de 20 em 20, até 60"]
  O17 --> B7
  B7 --> W["Confere na Evolution quais telefones têm WhatsApp"]
  W --> L["A lista: o nome, o bairro, o endereço, a nota, as avaliações, o telefone público, o lugar, se tem WhatsApp"]
  L -->|"Projeto"| PL["Ela diz quantas achou e mostra a lista; nada é gravado"]
  L -->|"WhatsApp"| G[("O 17 guarda a busca por 7 dias e conta ao Jean")]
  G --> P30["O Jean: pega as 30 primeiras e manda, com o negócio, os dias e as horas e o intervalo"]
  P30 --> R{"O nicho já tem roteiro aprovado?"}
  R -->|"não"| NP["Ela diz que a primeira prospecção do nicho é no Projeto, com a pesquisa do nicho"]
  R -->|"sim"| M["Monta a prospecção: as primeiras com WhatsApp, a última versão do roteiro, o ritmo dele"]
  M --> PD["Ela mostra tudo e espera o pode"]
  PD --> CM["Comando criar missão (o 10)"]
```

- **A fonte** (DEC-100, DEC-108): a **SerpAPI**, no Google Maps, pelo workflow 07 (o 08, a pesquisa geral na internet, é o outro que a chama, DEC-126). No Projeto, é
  a ferramenta só de leitura "Buscar empresas", no conector do Projeto (o 18), que só chama o 07 e não grava nada.
  Pelo WhatsApp, o 17 chama o mesmo 07 (DEC-109).
- **O que a lista traz:** o nome, o bairro, o endereço (DEC-311), a nota, as avaliações, o telefone público, o identificador do lugar, o site
  e se o telefone tem WhatsApp (conferido pela instância dela na Evolution, só consulta). Só entra na missão quem tem
  WhatsApp, ou quem a busca não conseguiu conferir.
- **Pelo WhatsApp, a busca fica 7 dias** (`ml.buscas`), para a ordem seguinte ("pega as 30 primeiras") achar a lista;
  "pega as primeiras" usa a busca das últimas 24 horas: as N primeiras posições da lista que o Jean viu, das quais
  entram as que têm WhatsApp, sem número repetido e sem quem já está numa missão aberta. Quem não pode entrar (o
  bloqueado, o da lista, o que disse não ao negócio) fica de fora, sem derrubar a prospecção, e ela conta ao Jean
  quantas ficaram de fora. A busca vazia não é guardada. A prospecção pelo WhatsApp só sai com um roteiro do nicho que
  o Jean já aprovou (a última versão); a primeira de um nicho nasce no Projeto, com a pesquisa do nicho (DEC-105).
- **"As próximas" começam de onde a busca parou** (DEC-167): a busca lembra a última posição que entrou numa prospecção
  aberta (`ml.buscas.ate_onde`), e "manda as próximas 30" pega as 30 posições seguintes da última busca (de até 7
  dias); o "pode" diz quais ("com as empresas de 31 a 60 da pesquisa de..."). Uma janela sem ninguém com WhatsApp não
  trava: ela segue até achar alguém ou até o fim. A busca só anda com o "pode", quando a prospecção abre ou quando
  todas as empresas oferecidas foram recusadas (já numa missão, recusaram antes); o "não" do Jean não a move. Quando a
  lista acaba, ela diz que já foi até a última e sugere uma pesquisa nova.
- **Só quem anuncia o serviço publicamente** (DEC-103): a empresa, ou o profissional liberal que publicou o telefone
  para ser procurado pelo trabalho. Nunca o celular pessoal achado fora disso.
- **A origem e a base legal de cada contato** (trava 18, DEC-010): a origem é `pesquisa`, com o detalhe ("Google Maps
  pela SerpAPI", o identificador do lugar, a busca e a data); a base legal é o **legítimo interesse** (LGPD, art. 7º, IX), para uma oferta ligada à atividade da
  própria empresa; quem pede para sair sai para sempre (trava 1). A primeira mensagem não precisa dizer como sair
  (DEC-177).
- **O número que o Jean passou** (DEC-501; trava 18). O Jean soube de um número por outro meio, não pelo Google (uma
  feira, um conhecido), e quer que ele entre na prospecção. O fluxo:

  ```mermaid
  flowchart TD
    J["O Jean, no Projeto: 'põe este número na prospecção', com o nome e, se quiser, de onde ele soube"] --> P["O Projeto monta o contato com a origem indicacao_jean e a primeira mensagem pelo roteiro"]
    P --> V{"A primeira mensagem (a A e a B) cita o Jean ou o Google?"}
    V -->|sim| R["Recusa: abertura_cita_o_jean ou abertura_cita_google; o Projeto reescreve"]
    V -->|não| S["O servidor grava a origem 'o Jean passou' (a data e o detalhe dele) e a base legal da indicação do Jean"]
    S --> T["As travas de sempre: o bloqueado, a lista do 'não responde', a missão aberta, o 'sem interesse' de 6 meses, o CRM de 6 meses, a mesma empresa"]
    T --> F["A primeira mensagem sai na janela e no ritmo, como na prospecção"]
    F --> C{"Perguntaram de onde veio o número?"}
    C -->|sim| I["'Chegou por indicação', sem dizer de quem; nunca 'do Google'"]
  ```

  | Passo | O que entra | O que lê | O que grava |
  |---|---|---|---|
  | o "criar missão" (o 10) | o contato com `origem` `indicacao_jean` e o detalhe do Jean; a primeira mensagem | as travas de sempre | o contato com `origem_detalhe` "o Jean passou, por outro meio (não veio do Google), em DD/MM/AAAA: (o detalhe)" e a `base_legal` do legítimo interesse (LGPD, art. 7º, IX), gravadas pelo servidor |
  | a conversa (o 21) | a mensagem da pessoa | `ml.numero_que_o_jean_passou` | nada a mais: a IA só sabe que o número veio de uma indicação |

  As mensagens do Jean são as de sempre do "criar missão" (o texto e o número, e o "pode" dele). A primeira mensagem
  continua sem citar o Jean, e sem dizer que achou no Google, porque não achou. Como na pessoa que o Jean nomeia
  (DEC-342), o número dele não para no "a frio, uma vez só", na outra marca nem no número que só apareceu numa conversa.
  Quem pede para sair sai para sempre, e o número é apagado a pedido, como todo contato.
- **Não volta quem já disse não:** quem disse "sem interesse" para aquele negócio não entra numa prospecção do mesmo
  negócio por 6 meses (DEC-103); quem pediu para sair, nunca mais (trava 1).
- **O "Não me Ligue":** ela não consulta (DEC-024, DEC-103); o risco é maior na prospecção.

## 4. A pesquisa do nicho e o roteiro (DEC-105)

Antes de toda prospecção, sempre, sem o Jean pedir, o Projeto pesquisa o nicho a fundo na web: as dores, o que compram
e de quem, as objeções, como abordar a frio, o que funciona em venda pelo WhatsApp para esse público, com as fontes e
as datas. Disso nasce o **roteiro do nicho**:

- **a abertura A** (a mensagem do comando) e **a abertura B**, com um ângulo diferente, para comparar: cada uma com o
  nome dela e o negócio, por que escolheu aquela empresa e uma pergunta aberta sobre o caso dela, curta, como uma pessoa, sem emoji,
  sem link encurtado e sem os sinais da trava 36 (DEC-103); sem a obrigação de dizer como sair (DEC-177); na prospecção
  fria da RXSync, a oferta direta no lugar da pergunta (DEC-516, seção 6.4);
- **as objeções** do nicho, com a resposta a cada uma;
- **quando chamar o Jean**: o que, naquele nicho, conta como lead;
- **o resumo da pesquisa**, com as fontes, e **o motivo** da versão.

Ela não se anuncia como IA na abertura, e nunca nega ser IA: a quem perguntar, a resposta fixa diz que é uma
assistente virtual, uma IA, que fala em nome do negócio (DEC-033, DEC-104).

## 5. O ritmo (trava 30, DEC-101)

O ritmo é o que o Jean manda no briefing. O número é um só para tudo (DEC-101): mensagem a frio é o que mais faz o
WhatsApp bloquear.

```mermaid
flowchart TD
  F["Mensagem a frio na fila"] --> H{"Dentro dos dias e das horas da missão e do horário da empresa?"}
  H -->|"não"| ESP["Espera"]
  H -->|"sim"| P{"Passou da data de parar, ou já tem os leads de parar?"}
  P -->|"sim"| PA["Para de mandar a frio"]
  P -->|"não"| D{"Já saíram as do dia?"}
  D -->|"sim"| AM["Fica para amanhã"]
  D -->|"não"| I{"Já passou o intervalo desde a última?"}
  I -->|"não"| ESP
  I -->|"sim"| T["As travas de sempre (seção 3 do orçamento)"]
  T --> E["Sai, uma por rodada do envio"]
```

- O que o ritmo segura (`ml.ritmo_segura`): quantas por dia, o intervalo entre duas, a data de parar e o número de
  leads de parar. Só as mensagens a frio contam; as respostas a quem escreveu e o recado do Jean saem na hora
  (DEC-093, DEC-097).
- Sai uma mensagem a frio de cada prospecção por rodada do envio (de 20 em 20 segundos, DEC-344). O que dá o ritmo é o
  intervalo: o Projeto sempre pergunta o intervalo ao Jean, e ele vale os minutos que o Jean deu, de 1 a 1440 (o 0 é
  recusado, e a missão sem o intervalo, ou que guardou o 0, segura 1 minuto: nunca mais de uma a frio por minuto,
  DEC-355); a mensagem que ele segura é conferida de novo a cada rodada (DEC-229). A que está saindo conta no
  intervalo e no limite do dia por 5 minutos, para a abertura numa rodada lenta não deixar outra passar (DEC-355).
- **Só um robô respondeu** (DEC-370): quando a resposta do contato é automática (mensagem de ausência, menu de
  atendimento, robô de outra empresa), o 21 marca o sinal e o banco grava a data no contato; dali em diante, nada mais a
  frio para ele por iniciativa dela: os retornos dela param e o retorno que estava na fila sai. A missão que o Jean
  criar e o recado dele seguem valendo (DEC-342). A escolha dos retornos confere a marca pela pessoa (o mesmo número ou a mesma ficha do CRM).
- **Quem já conversou com ela** (DEC-612) não vira "só um robô" por uma resposta automática: os balões do retorno saem inteiros,
  e o próximo retorno continua marcado. A pessoa que escreve no meio continua tirando o resto da fila.
- **Quando uma pessoa responde depois** (DEC-372), a marca sai de toda a pessoa e os retornos que o robô parou voltam,
  com data nova; o que o Jean parou continua parado. **O robô seguido** (DEC-373): na conversa já aberta, ela responde
  à primeira mensagem automática e, da segunda seguida em diante, a resposta não sai (o recado do Jean sai), até uma
  pessoa responder. **O "não incomodar"** (DEC-374) também deixa de fora quem só respondeu robô, na iniciativa dela;
  a missão do Jean fica fora (DEC-342).
- **A frio, uma vez só** (DEC-391): a mensagem dela que sai numa prospecção a frio (o contato de uma lista, da busca ou
  de uma indicação) marca o número no CRM dela (`ml.crm_frio`, só o hash e a data). Quem está lá nunca recebe outra a
  frio, em nenhuma missão nem negócio: a lista nova recusa o número (ou o deixa de fora, `ja_recebeu_a_frio`), e a
  indicação e o lote da empresa também. A missão em que o Jean nomeia a pessoa segue livre (DEC-342), e quem escreveu
  pelo site não conta.
- Na prospecção não há lembrete (o segundo toque a frio): se o Jean quiser, é uma rodada nova, que nunca vai a quem
  disse não (DEC-104).
- **A abertura em balões** (DEC-271, no lugar da abertura inteira da DEC-234): cada linha não vazia da primeira
  mensagem, do recado e da rodada nova sai numa mensagem, na ordem, com o "digitando..." e um intervalo de pessoa
  entre elas; a linha de lista fica junto da linha de cima. Se a pessoa (ou o robô dela) responde no meio, os balões
  que faltam saem mesmo assim (na DEC-234, a pergunta ficava de fora), a IA não responde no meio e, depois do último,
  a fila chama a IA uma vez, que lê a conversa inteira (também o que a pessoa escreveu pouco antes do primeiro balão;
  só a fila responde, nunca duas respostas). No recado do Jean, com um balão ou vários, o que ele já tinha visto (até a
  hora da ordem no WhatsApp; até 2 minutos antes do recado no Projeto) está respondido, e a IA, com o recado lido, só responde ao que
  veio depois; se o recado não saiu, saiu só em parte ou ficou preso 2 horas, a mensagem volta à IA
  (a tabela de casos está na DEC-544). Os balões saem a cerca de 1 por minuto. O opt-out no meio para os que faltam; o lote recusado nunca se
  separa. Quem ficou com a abertura cortada antes da DEC-234 recebe a pergunta na primeira resposta dela, uma vez.
- **A primeira mensagem não cita a IA** (DEC-347, que tirou o aviso de IA da DEC-273, DEC-306 e DEC-314): ela sai como
  a abertura aprovada, com um nome só, a Maria, e a marca no feminino (a RXSync, a AVX). A quem perguntar a sério,
  ela diz que é uma assistente virtual, uma IA (DEC-033). O "Maria Luísa" é o nome interno e nunca sai numa abertura
  (DEC-484, trava 144): o roteiro que entra com ele já é guardado só com "Maria", sem mudar o resto do texto.
- **O que não sai na janela** fica na fila e sai no começo da próxima janela. Se a missão acaba com alguém sem a
  primeira mensagem (o Jean encerrou, ou o ritmo parou pela data ou pelos leads), o Jean fica sabendo: no encerrar, na
  resposta; no ritmo que parou, pelo aviso "Alguém ficou sem a primeira mensagem", uma vez por missão (DEC-195). Ela
  não manda nada a essas empresas sozinha. Se a janela do dia acaba com aberturas na fila antes do limite do dia, o
  Jean recebe "Aberturas para a próxima janela", com quantas saem no começo da próxima (até o limite do dia), uma vez
  por dia (DEC-229), sem ele fazer nada; o resto segue nos dias seguintes, no mesmo ritmo.
- **A única pausa automática é a do número caído** (o aviso de bloqueio chega como o número fora do ar, trava 12).
- **O risco, com clareza:** as regras do WhatsApp proíbem mensagem em massa e automática, e a Evolution não é um
  cliente oficial; um bloqueio, que pode ser definitivo, leva junto o orçamento e a secretária.

### 5.1 A volta de uma pausa (DEC-560)

O que ficou na fila durante a pausa não sai com o texto velho, nem tudo de uma vez.

```mermaid
flowchart TD
  A["A missão retomada<br/>ou a conversa solta"] --> B{"O texto tem mais<br/>de 24 horas?"}
  B -->|não| C["Sai como sempre, no ritmo"]
  B -->|sim| D["Vai a um lote sem aprovação:<br/>nada sai"]
  D --> E["Um aviso só ao Jean:<br/>quantos são e de quais missões"]
  E -->|"pode"| F["A cada 10 minutos, até 15 por dia,<br/>o próximo, com a data de hoje"]
  E -->|não| G["Saem da fila, e a missão continua"]
  E -->|sem resposta| D
  F --> H{"Dá para acertar<br/>a data?"}
  H -->|sim| C
  H -->|não| I["Fica retido"]
```

| Entra | Sai | Lê | Grava |
|---|---|---|---|
| a volta da missão ou da conversa | o aviso com quantos são e de quais missões; com o "pode", um texto por vez | `mensagens`, `lotes`, `missoes`, `contatos` | o lote novo (`lotes.velho_em`, `velho_grupo`), a data acertada (`mensagens.texto`, `texto_do_dia`) e a hora de sair |

- Mensagens do Jean: 1, o "pode" (ou "aprova o lote N", aqui ou no Projeto); nenhuma, e nada sai.
- O retorno velho não sai: com o "pode", o 61 escreve outro, com a conversa de hoje.
- **Sem pausa** (a campanha de vários dias, o número fora do ar, o "parar tudo"), a abertura e a rodada escritas noutro dia têm a data
  acertada na hora de sair, sem outro "pode"; a que não dá para acertar fica retida com as do mesmo lote, num aviso só (DEC-563).

## 6. A conversa (no n8n)

Igual à seção 4 do orçamento (as palavras fixas antes da IA, a fila, as travas, o teto de respostas e os sinais da IA,
que só bloqueiam, retêm ou põem a resposta fixa, DEC-115, DEC-118), com o manual de prospecção e o roteiro do nicho no
lugar do manual de orçamento.

```mermaid
flowchart TD
  R["Resposta do prospect"] --> S{"Pediu para sair ou é número errado?"}
  S -->|"sim"| BL[("Bloqueio para sempre, confirmação, fim")]
  S -->|"não"| TT{"Chegou ao teto de respostas a ele?"}
  TT -->|"sim"| TTA["Guarda e não responde; aviso ao Jean, uma vez por dia"]
  TT -->|"não"| P{"As palavras fixas: pessoa ou robô, para quem é"}
  P -->|"robô ou para quem"| FX["Resposta fixa, com o negócio"]
  P -->|"nada disso"| IA["IA das conversas, com o manual e o roteiro do nicho"]
  IA --> Q{"Em que pé ele está?"}
  Q -->|"não tem interesse"| SI["Agradece, sem insistir; sem_interesse, 6 meses sem voltar"]
  Q -->|"quer saber mais"| IN["Responde com o roteiro e os fatos do negócio; interessado"]
  Q -->|"o que o roteiro diz em quando chamar o Jean"| LE["Lead: pergunta que dia e horário ficam bons (depois do sinal de interesse, nunca a quem só pediu o link, DEC-157); o servidor confere na agenda e reserva o livre (DEC-197, docs/fluxo/mecanismos.md)"]
  LE --> AC{"Disse o dia e a hora?"}
  AC -->|"sim"| FI[("A ficha de passagem: a dor, o orçamento, quem decide, as objeções, o próximo passo")]
  LE --> AV["Aviso ao Jean: lead, pelo nome da missão"]
  FI --> AF["Um aviso só ao Jean, sempre na hora: o lead, a ficha e a reserva (DEC-575); ele confirma"]
  AC -->|"não"| AV
  IN --> Q
```

- **A condução** (DEC-104, DEC-128): ela segue o manual de vendas e o do negócio, que a IA lê junto com o de
  prospecção: ouve antes de propor, com no máximo 2 ou 3 perguntas na conversa toda, cada uma nascida do que a pessoa
  disse (DEC-270); o link e o preço só quando a pessoa pergunta ou topa o próximo passo, o preço só o oficial da tabela, e termina num próximo passo com dia e hora, oferecendo dois dos horários que o Jean
  deixou no briefing, só depois de um sinal de interesse e nunca a quem só pediu o link (DEC-157). Quem confirma a reunião é ele, com a ficha de passagem (DEC-137, trava 32). Na AVX, quem pede para receber por e-mail vira lead, e o e-mail vai na ficha, no próximo passo; ela não manda e-mail, quem manda é a equipe, e isso vira pendência ([crm.md](crm.md), seção 5.1; DEC-527) (DEC-158). A conferência de
  venda retém o preço fora da tabela, o desconto e o valor da AVX (trava 42). A IA nunca rebaixa um lead.
- **O aviso do lead** vai ao Jean pelo nome da missão (DEC-106) e diz de quem é: a marca, o nome do contato marcado como
  texto de terceiro, o final do número e a última frase da pessoa, com o artigo só pelo primeiro nome claramente de um gênero ("a Larissa", "o Carlos"; o nome dos
  dois gêneros e a falta de nome no neutro, DEC-316, DEC-379, trava 98); o
  mesmo no "precisa de você" e no "quer fechar". Segue a preferência de aviso da missão (DEC-088). O resto da conversa
  fica na "Ler conversa", marcado como texto de terceiro (trava 23).
- **O CRM desde o primeiro contato** (DEC-228): quando a abertura sai, a empresa entra no CRM como contatado; quando
  responde, vira conversando, e daí segue o funil. Os retornos de cada caso estão no [crm.md](crm.md), seção 4.
- **Os primeiros passos da conversa** (DEC-230, `manuais/prospeccao.md`): a quem só cumprimentou, ela cumprimenta e
  refaz a pergunta da abertura com outras palavras, sem explicar o produto ainda; a quem diz que não é com ela, pede
  numa pergunta só o nome de quem cuida disso e o melhor horário (com o número, segue a indicação abaixo); a quem já
  usa uma concorrente, pergunta uma vez qual é e o que gostaria que fosse diferente, antes de encerrar. Na prospecção fria da
  RXSync, não: vale a seção 6.4.
- **"Número errado" e "é engano"** (DEC-515, trava 150) valem como a saída: a confirmação fixa, o bloqueio e nenhum retorno.
- **O pedido concreto** (DEC-523, trava 156): quem pede uma tarefa, um período ou um volume é lead, mesmo que o pedido não
  caiba e mesmo com "se não tiverem, podemos encerrar". Ela diz a verdade, oferece o mais próximo ou leva ao Jean, resumido.
- **"Não tenho interesse"** (DEC-103) não é a palavra de saída: ela agradece e para, sem outra pergunta (DEC-515); o número não volta numa
  prospecção do mesmo negócio por 6 meses.
- **Quem decide, indicado pela empresa** (DEC-196, trava 55): quando a empresa (quase sempre a recepção) diz que quem
  decide é outra pessoa e passa o número dela, ela agradece em uma frase, diz que vai falar com ela e não insiste com
  quem respondeu. Na mesma hora, o servidor anota a indicação no CRM (a pessoa indicada, ligada à mesma empresa, e uma
  linha na linha do tempo das duas), põe a pessoa indicada na mesma missão com a primeira mensagem, que cita quem
  indicou, num lote que espera o ok do Jean, e avisa o Jean com o nome, o papel, o final do número e a mensagem. Ele
  responde "aprova o lote" ou "recusa o lote", com o número, pelo WhatsApp ou pelo Projeto (o comando 11, uma
  mensagem); recusado, a pessoa sai da missão.

  ```mermaid
  flowchart TD
    E["A empresa indica quem decide, com o número"] --> RE["Ela agradece em uma frase, sem insistir"]
    E --> N{"O número está na mensagem da empresa, nesta conversa?"}
    N -->|"não, ou sem número"| AS["Aviso ao Jean: indicaram, mas não dá para chamar, com o porquê"]
    N -->|"sim"| PO{"Pode receber? Sem bloqueio, fora da lista, sem missão aberta, sem o não e sem mensagem a frio antes (DEC-391)"}
    PO -->|"não"| AS
    PO -->|"sim"| CRM[("CRM: a pessoa indicada na mesma empresa e a linha do tempo das duas")]
    CRM --> LO[("Na mesma missão, com a primeira mensagem num lote que espera o ok")]
    LO --> AV["Aviso ao Jean, na hora: quem indicou, o nome, o papel, o final do número e a mensagem"]
    AV --> J{"O Jean aprova o lote?"}
    J -->|"aprova"| SAI["Sai na janela e no ritmo da missão, um balão por linha"]
    J -->|"recusa"| FORA["A pessoa sai da missão; nada sai"]
  ```

  Uma indicação por contato que indicou (a que veio sem número ganha nova chance quando o número vem). A trava da mesma empresa e a do número que só apareceu numa conversa não valem aqui,
  porque quem decide é o Jean, pelo lote; o resto das travas vale igual.

  **Pela ordem do Jean** (DEC-465): quando a indicação ficou na conversa e o caminho acima não rodou (a conversa é de
  antes da DEC-196, ou a IA não marcou), o Jean manda, pelo WhatsApp dele ou pelo Projeto, uma mensagem só:
  "Indicação na prospecção: a (empresa) passou a (nome), (papel), (número com DDD)". Ela escreve a primeira mensagem
  pelo roteiro (a mesma da indicação automática, que cita quem indicou), mostra o texto e o número e espera o "pode"; com
  ele, roda o "criar missão" com o tipo `indicacao`, e o servidor faz o mesmo caminho de cima. Depois, o Jean aprova o
  lote, como sempre. São duas mensagens dele, mais o "aprova o lote".

  ```mermaid
  flowchart TD
    J["O Jean: indicação na prospecção, a empresa, o nome, o papel e o número"] --> T["Ela escreve a primeira mensagem pelo roteiro e mostra o texto e o número"]
    T --> P{"O Jean diz pode?"}
    P -->|"não"| NADA["Nada acontece"]
    P -->|"pode"| MI{"A missão é uma prospecção em andamento?"}
    MI -->|"não"| REC["Ela conta ao Jean por que não deu"]
    MI -->|"sim"| CO{"A empresa escreveu esse número numa conversa da missão, em qualquer data?"}
    CO -->|"não"| REC
    CO -->|"sim"| UMA{"Esse contato já indicou alguém?"}
    UMA -->|"sim"| REC
    UMA -->|"não"| MESMO["O mesmo caminho de cima: pode receber, o CRM, a mesma missão e o lote que espera o ok"]
    MESMO -->|"não pode receber"| REC
    MESMO --> AV["Aviso ao Jean: o lote para aprovar"]
    AV --> J2{"O Jean aprova o lote?"}
    J2 -->|"aprova"| SAI["Sai na janela e no ritmo da missão; quem responder segue a prospecção, com o roteiro"]
    J2 -->|"recusa"| FORA["A pessoa sai da missão; nada sai"]
  ```

  A origem do contato fica "indicada por (quem indicou) na conversa da missão, informada pelo Jean". O número que o
  Jean soube por outro meio (não está na conversa da empresa) não entra por aqui: continua o recado avulso (DEC-125).
- **Preço, prazo, contrato:** só o que estiver nos fatos do negócio; o resto, o Jean responde. Fechar é sempre do Jean
  (DEC-002). Quem quer fechar recebe a resposta fixa "Que bom! Vou passar para o responsável, que fala com você.", e o
  Jean é avisado.

**Depois do fim da missão** (DEC-178, trava 47): quem conversou com ela na prospecção e volta a escrever depois de a
missão acabar segue a mesma regra do orçamento ([orcamento.md](orcamento.md), seção 6): uma resposta curta no assunto
da conversa, sem insistir; depois, a cortesia fica sem resposta; o que é novo (quer saber mais, pediu preço ou uma
conversa) vai ao Jean. Não cai na secretária.

### 6.1 A resposta que a Revisora reteve duas vezes (DEC-469, DEC-470, trava 142)

**Estado em 17/12/2026: aprovado pelo Jean (às 14h35, com a mudança dele no responder) e construído** (`sql/227`, o
17, o 21, o 24, o 30, o 26 e o 93; DEC-470). Depois de duas reescritas reprovadas (DEC-236), o 24 retém e devolve a
última resposta; o 21 chama a `ml.registrar_retida` com as duas, e, com o `geral.avisos_de_negocio` ligado, a escalada
"retida" guarda a pergunta da pessoa, as duas respostas (a primeira em `texto_retido_antes`, a última em
`texto_retido`) e as regras que falharam.

```mermaid
flowchart TD
  A[a 2ª reprovação da Revisora numa conversa de prospecção] --> A2{a escalada abre?}
  A2 -- não: outra já espera, ou retorno e lembrete --> Z[nada sai; o aviso ao Jean é o curto, sem as duas respostas]
  A2 -- sim --> B[(a escalada retida: a pergunta, as duas respostas e as regras; nenhuma espera na hora)]
  B --> C[aviso ao Jean no WhatsApp dele: a empresa, o final do número, a pergunta, as duas respostas e as regras, e os três jeitos de responder]
  C --> D{o Jean responde}
  D -- "responde a retida da escalada N: o que ele sabe" --> E[a Maria escreve do jeito dela, com a informação como fato; passa de novo pela Revisora e pelo 22]
  E -- a Revisora segura de novo --> C
  D -- "solta a retida da escalada N" --> F[sai a última retida como ela escreveu, depois do pode e da conferência de saída do 22]
  D -- "libera a escalada N, e o que dizer" --> E
  D -- nada até o dia seguinte --> H[o 93: a escalada entra no lembrete do dia, com as outras; à pessoa, nada; ela continua esperando]
```

| Passo | Lê | Grava | Sai |
| --- | --- | --- | --- |
| A 2ª reprovação (o 24, o 21) | a pergunta da pessoa, as duas respostas, as regras que falharam | a escalada "retida" (`texto_retido_antes`, `texto_retido`, `motivo_retida`, `retida_em`), o diário | o aviso ao Jean (o 30), sem espera na hora |
| "responde a retida da escalada N: ..." ou o "libera a escalada N, ..." (o 17, com o "pode"; o 26) | a escalada, a última mensagem da pessoa | a escalada `pela_maria` e a orientação (sem e-mail nem telefone, trava 81) | a resposta que a Maria escreve pelo 21, que passa pela Revisora e pelo 22; segurada de novo, nova escalada e novo aviso |
| "solta a retida da escalada N" (o 17, com o "pode"; o 26) | a escalada e a última retida | a escalada usada; a fila (`ml.soltar_resposta_retida`) | a última retida, se passa na conferência de saída do 22 |
| No dia seguinte, ainda sem o Jean (o 93, das 9h às 18h, `ml.escaladas_para_lembrar`) | as escaladas esperando | a `lembrada_em` | o lembrete do dia, com todas as que esperam; nada à pessoa (DEC-626) |

- **Nunca as palavras literais na retida da prospecção:** o Jean dá a informação, e a Maria fala do jeito dela (17/12,
  14h35). Por isso o "libera a escalada N, ..." numa retida da prospecção também vai à Maria como informação (a
  `ml.resposta_do_jean_literal` diz não), e o aviso só oferece o "responde" e o "solta". Fora da retida da prospecção,
  o "libera" continua literal (trava 127, DEC-421).
- **Os comandos, sem confusão:** os dois da retida pedem a palavra "retida" e o número da escalada; o 17 os lê antes
  do "libera a escalada N" e da `soltar_mensagem` (DEC-346, trava 29, a
  mensagem que o 22 segurou na fila, sem número). Na escalada que não é retida, o 17 recusa os dois e diz para usar o
  "libera". Sem a informação depois dos dois-pontos, o responder é recusado.
- **Sem lembrete no mesmo dia** (DEC-626, muda em parte a DEC-517): a espera curta não sai mais à pessoa horas depois da pergunta, e o
  aviso não vai de novo ao Jean 2 horas depois; a que ainda espera entra no lembrete do dia seguinte. Nas outras conversas de negócio, a espera curta
  continua saindo na hora (DEC-259), menos à pergunta simples
  (a seção 6.3).
- **Nunca sai:** texto novo da IA sem passar pela Revisora; nada no opt-out, a quem saiu, foi esquecido, está bloqueado
  ou com a conversa segurada.
- **Mensagens do Jean:** 2 (a resposta e o "pode"); para deixar, nenhuma.
- **Quando a escalada não abre** (outra já espera, ou retorno e lembrete): nada sai, e o aviso é o curto `revisora_reteve`, sem as duas respostas.

### 6.2 A frase do roteiro quando a Revisora segura duas vezes (DEC-478, trava 143)

**Estado em 18/12/2026: o fluxo e os momentos e as frases do roteiro aprovados pelo Jean às 16h30 (DEC-478) e construídos**
(`sql/244` e o aviso do 30; DEC-491). As frases entram no roteiro numa versão nova aprovada pelo Jean (as
`frases_por_momento`, pelo `trocar_briefing` do comando 12); sem elas num roteiro, nada muda e vale a seção
6.1 inteira. O marcador da frase (`{{fato:teste_curto}}`) vira o que o negócio publicou na hora de sair, sem a IA; sem o fato, ela não sai, e
vale a seção 6.1 (DEC-636, `sql/380`). Pedido do Jean na fila de 18/12/2026: depois da segunda reprovação da Revisora na prospecção, nada saía e a
conversa ficava parada até ele responder ou até a espera curta das 2 horas (hoje, o lembrete do dia, DEC-626).

**A ideia:** depois da segunda reprovação, em vez de deixar a conversa parada, sai **uma frase já aprovada do roteiro da
missão**, se houver uma que caiba no momento da conversa, e o Jean é avisado do que saiu. Nunca sai texto novo nem
texto que a IA escreveu ou adaptou: só a frase como o Jean a aprovou no roteiro. Sem frase que caiba, fica como a seção
6.1.

```mermaid
flowchart TD
  A[a 2ª reprovação da Revisora numa conversa de prospecção] --> B{pode sair algo a este contato? fora da lista não responde, sem opt-out, não saiu, não esquecido, sem bloqueio, conversa não segurada, sem o parar tudo}
  B -- não --> Z[como a seção 6.1: nada sai]
  B -- sim --> C{o código reconhece o momento pela última mensagem da pessoa, sem a IA? lista fechada de momentos}
  C -- não reconhece --> Z2[como a seção 6.1: a escalada retida e o aviso ao Jean]
  C -- reconhece --> D{a versão atual do roteiro aprovado da missão, da marca desta conversa, tem a frase desse momento?}
  D -- não tem --> Z2
  D -- tem --> E{essa frase já saiu a este contato? ou já saiu uma frase do roteiro nesta conversa hoje?}
  E -- já saiu --> Z2
  E -- não --> F{na janela da missão e no horário do contato?}
  F -- não --> Z2
  F -- sim --> G[a frase vai à fila como está no roteiro; a escalada fica respondida pela frase]
  G --> H[aviso ao Jean: a pergunta da pessoa, as duas retidas, as regras e a frase posta na fila]
  H --> J{o 22 confere a saída de sempre}
  J -- sai --> I[(a escalada fica respondida pela frase do roteiro; o lembrete do dia não a leva)]
  J -- segura ou descarta --> K[(a escalada volta a esperar o Jean, e entra no lembrete do dia, como na seção 6.1)]
```

| Passo | Lê | Grava | Sai |
| --- | --- | --- | --- |
| A 2ª reprovação (o 24, o 21) | a última mensagem da pessoa, a missão, o roteiro do contato (a versão e a marca), as frases que já saíram a ele | o diário (o momento reconhecido e qual frase, sem o texto da pessoa) | nada ainda |
| A frase cabe (o banco, sem a IA) | a lista fechada de momentos (as palavras fixas), as frases por momento do roteiro aprovado | a fila (a frase como está no roteiro), a marca de que a frase saiu a este contato | a frase, pelo 22, com a conferência de saída de sempre |
| O aviso (o 30) | a escalada retida, a frase posta na fila | a escalada como respondida pela frase do roteiro | o aviso ao Jean, uma vez por retenção: "pus na fila a frase..." |
| O 22 segura ou descarta a frase | a marca da frase que saiu (a mensagem) | a escalada de volta a `esperando`, sem a `frase_roteiro_em` | nada; o lembrete do dia da seção 6.1 vale de novo |

- **Só frase aprovada:** a frase vem do roteiro que o Jean aprovou (DEC-105), na versão atual do roteiro da missão (a
  que o `trocar_briefing` pôs nela), e da marca
  da conversa (trava 82). Ela sai como está escrita, sem a IA trocar uma palavra; o roteiro nunca muda pelo que o contato
  escreveu (trava 37).
- **Os momentos e as frases (DEC-491):** `cumprimento` (só "oi", "boa tarde", "pois não", "como posso lhe
  ajudar", "em que posso ajudar"), `nao_e_comigo` ("não sou eu que vejo isso", "isso é com o dono", sem o número de quem
  decide, contado sem os separadores, sem o nome de alguém nem um e-mail, como "é com a Ana do financeiro" ou "manda
  e-mail para ...", e sem a recusa junto, como "não temos interesse", "sai da minha lista", "me esquece", "sai fora" ou o
  "para" no fim) e `robo` (o menu, como "digite 1", ou o formulário, como "nome completo" e "data de nascimento"). Os textos já
  testados estão no manual de prospecção: a pergunta da abertura do próprio roteiro, "Com quem eu falo sobre isso, e qual
  o melhor horário?" e a frase do robô da marca (DEC-194, DEC-230). O Jean os aprova na versão do roteiro.
- **Só quando cabe, e quem decide é o código:** o momento é reconhecido por palavras fixas, de uma lista fechada (a
  aprovada pelo Jean, DEC-478), nunca pela IA. Na dúvida, não reconhece, e fica como a seção 6.1.
- **Uma vez:** a mesma frase nunca sai duas vezes ao mesmo contato, e sai no máximo uma frase do roteiro por conversa por
  dia por esse caminho.
- **O resto continua:** a conferência de saída do 22, a janela, o horário do contato, o opt-out, a conversa segurada, o
  "parar tudo" e a trava da apresentação repetida valem como sempre; o 22 segurou ou descartou, nada sai, e a escalada
  volta a esperar o Jean como a seção 6.1 (o lembrete do dia vale; a mesma frase não é tentada de novo).
- **O robô (DEC-194, DEC-373, DEC-481):** a frase do robô vai só ao primeiro menu ou formulário. À resposta automática
  de ausência ou de saudação e ao segundo robô seguido, nada sai (o 21 descartaria a frase na mesma execução, depois do
  aviso): fica a seção 6.1. Se o 22 segurar a frase do robô, a escalada volta a esperar o Jean, mas a espera curta das 2
  horas não sai, porque ela nunca vai ao contato marcado como robô (trava 129): só o Jean responde. É o desenho
  aprovado: a espera curta é uma frase para pessoa, e o robô só recebe a frase do robô.
- **A fila do 21:** a resposta nova do 21 tira da fila o que dela ainda não saiu (DEC-346), menos a frase do roteiro
  desta retida, que fica até sair; se a pessoa escrever de novo antes, a conversa andou, a frase sai da fila e a
  escalada volta a esperar o Jean.
- **O Jean sempre sabe:** o aviso diz o que a pessoa escreveu (marcado como texto de terceiro), as duas respostas retidas,
  as regras e a frase do roteiro posta na fila, e que, se o 22 a segurar, a escalada volta a esperar.
- **Mensagens do Jean:** nenhuma para a frase sair; o aviso só informa. Se ele quiser dizer mais, o recado avulso (DEC-125).
- **Fora daqui:** as outras conversas de negócio (o orçamento, os clientes, a secretária) continuam com a seção 6.1 e a
  DEC-259.

### 6.3 A pergunta simples e a apresentação (DEC-517, trava 152)

Vale em toda conversa da RXSync e da AVX, não só na prospecção.

```mermaid
flowchart TD
  A[a resposta que a Maria escreveu] --> B{ela se apresenta, pelo nome, como assistente virtual, IA ou robô, sem a pessoa perguntar? na dúvida, perguntou}
  B -- sim, e dá para consertar --> C[o servidor conserta e segue]
  B -- sim, e não dá --> D[a Maria escreve de novo]
  B -- não --> E[a Revisora, com os fatos da marca, o manual do negócio e a origem do banco]
  C --> E
  E -- passa --> F[sai]
  E -- retida depois das reescritas --> G{a mensagem inteira da pessoa é uma pergunta simples?}
  G -- sim, e o fato está publicado --> H[sai na hora o fato da marca, conferido na saída; o Jean só é informado]
  G -- não --> I[a seção 6.1: a escalada e o aviso ao Jean na hora, com a frase da pessoa]
```

- **As perguntas simples** (palavras fixas, a mensagem inteira; na dúvida, nada): qual site, quem é, de onde veio o número, o que
  é, quanto custa e se o teste é grátis. As respostas são os fatos que a marca publicou (`ml.fatos_da_marca`, DEC-631); de onde veio o
  número, pela origem que o banco tem. Sem o fato publicado, a resposta pronta não sai, e a pergunta vai ao Jean (a seção 6.1).
- **A verdade nunca é trocada** (DEC-033): "sou uma assistente virtual, uma IA" o servidor não reescreve; sem a pergunta, pede outra
  versão e, se ela insistir, sai.
- **O comando 10** passa pela mesma conferência: a apresentação simples sai consertada, e o resultado diz.
- **Mensagens do Jean:** nenhuma.

### 6.4 A oferta direta: a prospecção fria da RXSync (DEC-516, trava 151)

Só nas conversas da RXSync em que ela escreveu primeiro a quem não pediu contato. A AVX e quem chega pelo site seguem as seções
de cima.

```mermaid
flowchart TD
  A["Abertura aprovada, num balão só: o que é, 7 dias grátis, Quer testar?<br/>metade A, metade B (com o preço)"] --> R{"A pessoa respondeu o quê?"}
  R -- "parar, ou número errado" --> S[bloqueio e confirmação, como sempre]
  R -- "não tenho interesse" --> N["agradece e para, sem pergunta"]
  R -- "resposta automática ou robô" --> B["não explica o produto; espera a pessoa"]
  B --> R
  R -- "oi, quem é?, como assim?" --> E["diz o que é, o que resolve e oferece o teste"]
  R -- "pergunta (preço, site, agenda)" --> P["responde a pergunta primeiro e oferece o teste"]
  R -- "objeção" --> O["um fato do manual e, se couber, o próximo passo"]
  E --> T{"Topou ou pediu o link?"}
  P --> T
  O --> T
  T -- sim --> L["o link oficial e a ajuda para configurar"]
  T -- "outra dúvida" --> R
```

- **O que lê:** a conversa, o roteiro da missão (a versão aprovada) e se a conversa é da prospecção fria da RXSync
  (`ml.oferta_direta_da_conversa`). **O que grava:** o de sempre.
- **No máximo uma pergunta por resposta,** e só a que leva ao próximo passo. Nenhuma pergunta de diagnóstico.
- **As mensagens do Jean:** nenhuma a mais.

## 7. O relatório e a melhora a cada rodada (DEC-105)

```mermaid
flowchart TD
  J["O Jean pergunta como está a prospecção"] --> L["Ela lê a Ler estado: os números por versão da abertura"]
  L --> RE["Conta em poucas linhas: quantos receberam, responderam, se interessaram, viraram lead, disseram não, saíram"]
  RE --> FIM{"Fim da rodada?"}
  FIM -->|"não"| X["Segue"]
  FIM -->|"sim"| AN["Ela lê as conversas: as objeções, o que levou a lead, o que fez sumir"]
  AN --> PR["Propõe a próxima versão do roteiro, com o motivo e os números"]
  PR --> D{"O Jean diz pode?"}
  D -->|"não"| X
  D -->|"sim"| NV[("A versão nova entra na próxima prospecção; a anterior fica guardada")]
```

- **Os números são sinal, não prova:** com dezenas de mensagens por versão, a diferença entre as aberturas não é
  conclusiva; abaixo de umas 100 por versão, ela não declara vencedora e se apoia na análise das conversas (DEC-136).
- **O roteiro nunca muda pelo que um contato escreveu** (trava 37): o que um contato pede para mudar é injeção, e ela
  conta ao Jean (trava 24).
- **O manual e as travas continuam mudando só por PR** (DEC-006). As sugestões para o manual, no fim da missão, seguem
  a seção 8.

## 8. No fim da missão: as sugestões para o manual (trava 34)

Igual nas três missões (DEC-092, DEC-103, DEC-112). O bloco pronto (o repositório, o arquivo, a seção e o que ela diz hoje, o
texto novo e o motivo, sem dado de terceiro) está na seção 12 do detalhe das instruções do Projeto (`manuais/projeto_detalhe.md`, DEC-334).

```mermaid
flowchart TD
  P["Relatório lido com o Jean"] --> S["Ela sugere o que melhorar no manual: até 5 sugestões, cada uma com o trecho e o motivo"]
  S --> D{"O Jean aprova alguma?"}
  D -->|"não"| FIM["Fim"]
  D -->|"sim"| T["O Projeto escreve o texto pronto, e o Jean o manda ao orquestrador"]
  T --> PR["PR no manual, revisor independente e o Merge do orquestrador"]
  PR --> PUB["O 03 publica a cópia no banco; o Jean cola as instruções novas no Projeto, se mudaram"]
```

## 9. Cada passo: o que entra, o que sai, o que lê e o que grava

| Passo | Lê | Grava |
| --- | --- | --- |
| Pesquisa do nicho e busca (Projeto) | a web, a "Buscar empresas", o estado | nada |
| Busca e "pega as primeiras" (WhatsApp) | a SerpAPI (o 07), `buscas`, `roteiros` | `buscas` (7 dias) |
| A ficha de passagem (21) | a resposta da IA (os campos da ficha) | `fichas_passagem` (6 meses) e o aviso ao Jean (30) |
| Pesquisa na internet (Projeto e WhatsApp) | a SerpAPI (o 08); o termo da pesquisa sai para a SerpAPI e o Google | nada (DEC-126) |
| Criar missão | `bloqueios`, `nao_responder`, `contatos` (missão ativa), `sem_interesse`, `numeros_citados`, `roteiros` | `missoes` (o papel, o negócio, o apelido, o ritmo, o roteiro), `roteiros` (a versão nova), `contatos` (a versão da abertura), `lotes`, `mensagens` |
| Envio a frio | a janela, o ritmo, as travas de sempre | `mensagens`, `relacoes` e `atividades` (o contatado, DEC-228), o aviso da abertura adiada (`missoes.adiada_avisada_em`, o 30, DEC-229) |
| Resposta | o manual de prospecção, o roteiro do contato, a missão, só esta conversa | `mensagens`, `contatos` (o estado), `sem_interesse`, `relacoes` (o conversando e a etapa, DEC-228) |
| Lead | o roteiro (quando chamar o Jean) | o aviso ao Jean |
| Relatório e melhora (Projeto) | a "Ler estado" (os números por versão), a "Ler conversa" | nada; a versão nova entra no próximo "criar missão" |

As mensagens do Jean, do pedido ao fim (no Projeto ou, com o nicho já com roteiro, pelo WhatsApp): o pedido
("pesquisa X em Y"), o "pega as 30 primeiras e manda" com o negócio, os dias e as horas e o intervalo, o "pode", e, no
fim de cada rodada, a leitura do relatório e o "pode" da versão nova do roteiro (no Projeto).

## Questões abertas para o Jean

Nenhuma. A frase das 2 horas foi respondida pelo Jean (DEC-470); os momentos e as frases do roteiro da seção 6.2,
também: a sugestão aprovada em 18/12/2026, às 16h30 (DEC-478).
