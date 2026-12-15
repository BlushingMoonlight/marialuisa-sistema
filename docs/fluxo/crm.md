# Fluxo: o CRM dela

O CRM da Maria Luísa, só dela, sem tela: como ela sabe quem é cada pessoa e cada empresa em todas as missões, em que
etapa está cada oportunidade, qual é o próximo passo e quando, quando ela escreve sozinha e quando para, o que vai ao
Jean e o que é apagado. Para quem constrói e revisa o CRM. Pedido do Jean de 03/12/2026 (DEC-180), com as respostas
dele às questões (DEC-181 a DEC-192). A pesquisa está em [../pesquisa/vendas/crm.md](../pesquisa/vendas/crm.md).

**O que não muda:** o CRM não tem tela. O Jean não abre nada: conta o que aconteceu fora dela e pergunta, por uma frase
no WhatsApp ou no Projeto. Todas as travas de hoje continuam valendo, e nenhuma fica mais fraca:
- o "pare" bloqueia o número para sempre (trava 1);
- o "não tenho interesse" vale 6 meses no negócio (DEC-103);
- a janela, o horário da empresa e o ritmo valem para o retorno, que é iniciativa dela (trava 2, trava 30); o "parar
  em" do ritmo só para as aberturas, porque o acompanhamento precisa chegar a um fim (trava 52, interpretação);
- fechar, preço, desconto e pagamento são do Jean (DEC-002, trava 32);
- a lista dos que ela não responde (trava 28), o teto de respostas (trava 41), o "parar tudo" (trava 13) e o
  "esquecer alguém" (DEC-142).

**O que as respostas mudaram:**
- a DEC-025, para o CRM: 6 meses da última conversa (DEC-181);
- a DEC-134 (a cadência é um padrão, DEC-182);
- a DEC-104 (um retorno a frio, se o Jean ligar, DEC-183);
- a DEC-178 e a trava 47, na prospecção: quem se interessou continua sendo acompanhado (DEC-184); desde a DEC-228,
  quem foi contatado ou conversou também, porque a relação nasce no primeiro contato;
- a trava 29 e a trava 15: o comando novo, o 60 (DEC-185).

## 1. Quem é a pessoa: uma só em todas as missões

- **A pessoa** é o número. O mesmo número embaralhado (`numero_hmac`) ou o mesmo identificador do WhatsApp (`lid_hmac`)
  é sempre a mesma pessoa, sem pergunta. Ela tem:
  - o nome e o tipo (empresa ou pessoa);
  - a origem e a base legal da primeira vez;
  - a empresa;
  - as datas da primeira e da última conversa.
- **Todo contato de missão é ligado à pessoa** quando entra, em qualquer caminho: a missão, a secretária, quem chega por
  indicação. O banco faz isso sozinho na entrada do contato (`ml.contatos.pessoa_id`), então nenhum caminho cria uma
  pessoa repetida. Os contatos que já existiam são ligados quando o CRM entra, sem apagar nada.
- **A empresa** junta as pessoas da mesma empresa só com certeza (DEC-188): o mesmo CNPJ (ou a mesma raiz, os 8
  primeiros caracteres, para matriz e filiais), o mesmo site, o mesmo endereço da busca, ou o Jean dizer. Nome parecido
  não basta.
- **O grupo** não é pessoa do CRM: fica como hoje.

### Quando chega pelo site (DEC-350)

A pessoa que chega por uma entrada do site (o chat, o formulário, o cadastro, o mini teste, de todos os negócios) entra
no CRM na hora: o contato com o número, a pessoa, e a relação na etapa "lead", com a resposta de agora, então ela fica
quente. Nada disso espera o Jean, e a conversa abre pela vez da entrada (`negocios.md`, seção 3.6). O ganho e o que o
Jean decidiu não mudam.

### Quando chega uma mensagem

```mermaid
flowchart TD
  M["Mensagem chega"] --> S{"Pediu para sair, ou está na lista dos que ela não responde?"}
  S -->|"sim"| FIM["Como hoje: bloqueio, ou nada (travas 1 e 28)"]
  S -->|"não"| A{"Está num contato de missão aberta?"}
  A -->|"sim"| MIS["A conversa da missão, como hoje; a pessoa e a relação se atualizam"]
  A -->|"não"| O{"Tem acompanhamento aberto (DEC-184)?"}
  O -->|"sim"| OP["A conversa continua no contato da missão, com o manual dela: conduz como na missão (na prospecção, desde o primeiro contato, DEC-228)"]
  O -->|"não"| D{"Conversou com ela numa missão nos últimos 6 meses?"}
  D -->|"sim"| DEP["Depois da missão (DEC-178): uma resposta curta; o novo vai ao Jean"]
  D -->|"não"| SEC["A secretária: o contato dela é ligado à MESMA pessoa"]
```

- **O caso que já aconteceu.** Uma madeireira da missão da madeira (a missão 4) voltou a escrever depois do fim e virou
  um contato novo da secretária, com o mesmo número. Nos 6 meses depois da missão, a DEC-178 já a manda para a resposta
  curta. Depois deles, a secretária atende, mas o contato dela é ligado à mesma pessoa, nunca a uma pessoa nova. A
  leitura do CRM mostra as duas conversas juntas, na pessoa.
- **A prospecção nova** (a busca e a criação da missão) deixa de fora, além do que já deixava (DEC-181, DEC-188):
  - quem conversou com ela numa prospecção do mesmo negócio, ou chegou por indicação a esse negócio, nos últimos 6
    meses (mesmo quem só recebeu a abertura e nunca respondeu);
  - quem é da mesma empresa de alguém nessa situação;
  - a segunda pessoa da mesma empresa na mesma prospecção.
  O Projeto diz ao Jean quantos ficaram de fora e por quê, como hoje.
- **O orçamento não deixa ninguém de fora pelo CRM:** pedir preço de novo a um fornecedor é o uso normal (DEC-191).

## 2. Os tipos e as etapas

**O tipo** (DEC-191) diz o que vale para a relação da pessoa com aquele assunto. Os tipos são linhas no banco
(`ml.tipos_crm`), não regras no código:

| Tipo | De onde vem | Funil | Retornos | Fica de fora de uma prospecção nova por 6 meses (até a DEC-342; hoje, nenhum) |
| --- | --- | --- | --- | --- |
| Fornecedor | A missão de orçamento | Não: só o histórico do que cotou | Não | Não |
| Venda da AVX | A prospecção da AVX (e quem chega por indicação para a AVX) | Sim | Sim | Sim |
| Venda do RXSync | A prospecção do RXSync (e quem chega por indicação para o RXSync) | Sim | Sim | Sim |
| Venda de outro negócio | A prospecção de um negócio novo: o tipo nasce sozinho | Sim | Sim | Sim |

Um tipo novo que o Jean pedir no futuro é uma linha nova, com as chaves dele, sem mexer no desenho.

**A relação** é a pessoa num tipo, uma só por tipo. No fornecedor, ela guarda o que ele cotou. Num tipo de venda, ela é
a oportunidade, com a etapa:

```mermaid
flowchart LR
  CT["Contatado"] --> CV["Conversando"]
  CV --> I["Interessado"]
  CT --> X
  CV --> X
  CT --> AN
  CV --> AN
  I["Interessado"] --> L["Lead"]
  L --> RM["Reunião marcada"]
  RM --> RF["Reunião feita"]
  RF --> PR["Proposta enviada"]
  PR --> N["Negociação"]
  N --> G["Ganho"]
  I --> X["Perdido, com o motivo"]
  L --> X
  RF --> X
  PR --> X
  N --> X
  I --> AN["Agora não"]
  L --> AN
  PR --> AN
  AN --> I
  X --> I
```

| Etapa | Entra quando | Quem move |
| --- | --- | --- |
| Contatado | Na prospecção, a abertura saiu (a relação nasce aqui, DEC-228) | Ela |
| Conversando | A pessoa respondeu (ou a relação nasce aqui, quando a primeira mensagem é da pessoa) | Ela |
| Interessado | A conversa marca o contato como interessado (fora da prospecção, a relação nasce aqui) | Ela |
| Lead | A conversa marca lead | Ela |
| Reunião marcada | O Jean confirma o horário reservado (o "aprova o lote", DEC-197), a ficha da secretária é escrita (DEC-137), ou o Jean conta | Ela ou o Jean |
| Reunião feita | O Jean conta | O Jean |
| Proposta enviada | O Jean conta que mandou (DEC-186) | O Jean |
| Negociação | O Jean conta, ou a pessoa discute a proposta (ela só passa ao Jean) | Ela ou o Jean |
| Ganho | O Jean conta | Só o Jean |
| Perdido | A pessoa diz que não tem interesse; ou acabam os retornos antes do lead; ou o contatado chega ao fim sem responder; ou o Jean conta | Ela ou o Jean |
| Agora não | A pessoa diz "agora não", com ou sem data | Ela ou o Jean |

- **Os motivos da perda** (lista fechada): sem interesse, sem resposta, sem decisão, preço, já tem outro, sem orçamento
  agora, não é quem decide, não atende, pediu para sair, outro.
- **De perdido a interessado:** o perdido que ela marcou (sem interesse, não atende) volta a interessado se a pessoa
  mostrar interesse de novo; o perdido que o Jean contou, nunca.
- **A IA nunca rebaixa um lead** (DEC-104) e nunca marca ganho. Quem já está mais à frente nunca volta por um estado da
  conversa.
- **Na prospecção, desde o primeiro contato** (DEC-228): a empresa entra no CRM como contatado quando a abertura sai e
  vira conversando quando responde. Assim os 6 meses, o "fica de fora de uma prospecção nova" (que saiu na DEC-342), os retornos e o fim
  valem para todo contato da missão. Os contatos das prospecções de antes entraram de uma vez, pela etapa do estado
  deles.
- **Quem a cadência deu como perdido e volta a escrever** volta à etapa de antes: interessado, se já tinha sido;
  senão, conversando.
- **O cadastro do cliente no sistema do negócio** (o RXSync, a AVX) é do Jean, à mão: ela não toca em outro sistema.

## 3. O acompanhamento dela e o fim

O acompanhamento é o tempo em que ela cuida sozinha da oportunidade: conversa, faz os retornos e marca os passos. Ele
abre no primeiro contato da prospecção (DEC-228), ou no interessado fora dela, e fecha num destes fins (DEC-184):

- **fechou** (ganho, pelo Jean);
- **reunião marcada**: daí em diante o passo é do Jean;
- **sem interesse** (perdido);
- **o fim dos retornos** (DEC-182);
- o "pare", o "esquecer" ou os 6 meses sem conversa.

Continua depois do fim da prospecção: a conversa fica no mesmo contato da missão, com o manual da prospecção, e as
respostas saem com a missão encerrada. Os retornos, não: a missão de prospecção encerrada só responde, para tudo
(DEC-434, DEC-437), e a relação chega ao fim pela `ml.fim_dos_retornos` depois da janela de silêncio de sempre (5 dias
úteis no contatado, 3 na proposta, 2 nas outras etapas, desde a última mensagem), sem esperar a data de um retorno que
não vem mais; a conversa que está acontecendo segue. O fim leva o aviso ao Jean quando ela já era lead (o aviso diz que a missão acabou).

**O que o Jean contar** reabre um passo dela: a proposta enviada abre o retorno da proposta (DEC-186; na prospecção, só enquanto a missão não acabou, DEC-434 e DEC-437); o "agora não"
com data abre a volta na data. **Toda oportunidade tem um fim:** nada fica aberto para sempre. Se nada andar, a relação
sai pelos 6 meses (DEC-181).

## 4. Os retornos: quando ela escreve sozinha e quando para

```mermaid
flowchart TD
  V["Um retorno venceu"] --> T{"Bloqueado, na lista, sem interesse, fim, parado pelo Jean ou 'parar tudo'?"}
  T -->|"sim"| NADA["Não sai nada"]
  T -->|"não"| D{"Já saíram 10 retornos hoje?"}
  D -->|"sim"| AM["Fica para o dia útil seguinte, os mais quentes primeiro"]
  D -->|"não"| E["A IA escreve o retorno, curto, no assunto; sai pela fila, na janela da missão de origem e no horário da empresa"]
  E --> R{"A pessoa respondeu?"}
  R -->|"sim"| C["Os retornos zeram; a conversa segue"]
  R -->|"não, depois do primeiro"| V
  R -->|"não, depois do segundo"| F{"3 dias úteis depois: antes do lead?"}
  F -->|"sim"| P["Perdido, sem resposta"]
  F -->|"não"| J["Aviso ao Jean: o fim dos retornos de um lead; o acompanhamento fecha"]
```

- **A cadência** (DEC-182), a quem respondeu e sumiu:
  - o primeiro retorno, de 2 a 3 dias úteis depois da última mensagem dela;
  - o segundo, 7 dias depois da mesma mensagem (e nunca menos de 5 dias depois do primeiro), fecha sem pressão ("se não
    for a hora, sem problema");
  - 3 dias úteis depois do segundo, sem resposta, é o fim.
  O briefing da prospecção pode pedir menos retornos ou nenhum (DEC-182, interpretação).
- **O retorno da proposta** (DEC-186): o primeiro sai 3 dias úteis depois de o Jean contar; o segundo, 7 dias depois.
- **O "agora não" com data** (até 5 meses, para caber nos 6 meses da DEC-181): o primeiro retorno sai na data; daí
  segue a cadência. Sem data, ela não volta: aos 90 dias,
  a pessoa aparece no resumo que o Jean pedir (DEC-189).
- **Quem nunca respondeu à abertura** (contatado) não recebe retorno (DEC-104), salvo um só, de 3 a 5 dias úteis
  depois, quando o Jean liga a missão "com um retorno" (DEC-183). É o lembrete de hoje (o 23), agora também na
  prospecção. 5 dias úteis depois da última mensagem dela, sem resposta, a relação acaba: perdida, sem resposta à
  abertura (DEC-228).
- **Quando sai cada retorno, caso a caso** (DEC-228; o que a missão 5 não mostrou, porque a relação não existia):

  | Caso | Etapa | Retornos | O fim |
  | --- | --- | --- | --- |
  | Não respondeu à abertura | contatado | nenhum (o lembrete do 23, só se o Jean ligar) | 5 dias úteis depois da última mensagem dela: perdido, sem resposta |
  | Só cumprimentou, ou respondeu e sumiu | conversando | 1 (DEC-364; eram 2): 2 dias úteis depois da última mensagem dela | 3 dias úteis depois dele: perdido, sem resposta |
  | "Não é comigo", sem o número de quem decide | conversando | nenhum: o pedido de encaminhamento foi o único (DEC-364); o sinal `nao_e_comigo` da IA grava a indicação sem número (DEC-386), e o número que vier depois ainda vale | o mesmo |
  | "Não é comigo", com o número de quem decide | conversando | nenhum: o pedido de encaminhamento foi o único (DEC-364); a pessoa indicada vai pelo lote da DEC-196, menos quem já é lead, terminou o cadastro ou conversou com ela nas últimas 2 semanas | o mesmo |
  | Caiu num robô que não passou a uma pessoa | conversando | nenhum enquanto só o robô responde (DEC-370); quando uma pessoa responde, no mesmo número ou noutro da mesma ficha, com ficha no CRM ou sem, os retornos voltam, menos os que o Jean parou (a marca dele na relação, DEC-385) | o mesmo |
  | Interessado ou lead | interessado em diante | o mesmo 1 | antes do lead, perdido; do lead em diante, aviso ao Jean |
  | Disse não, ou não atende | perdido | nenhum | na hora |
  | "Agora não" | agora não | na data, se veio uma (DEC-189) | o da cadência |

  Nenhum sai no dia seguinte: o primeiro vence 2 dias úteis depois da última mensagem dela.
- **O que o retorno diz:** a IA escreve com a conversa inteira, no tom do guia (DEC-127), sem repetir uma mensagem
  anterior, sem cobrar, sem prometer pelo Jean.
- **As travas:** sai pela mesma fila e pelo mesmo envio de sempre (o 22), com as mesmas conferências. Por isso valem:
  - o "parar tudo", o bloqueio, a lista e o teto de respostas;
  - a janela da missão de origem e o horário da empresa (DEC-192);
  - o máximo de 10 retornos por dia (DEC-182);
  - quem espera o Jean (precisa do Jean, quer fechar) não recebe retorno: o silêncio é dele (interpretação); a marca
    "precisa do Jean" sai quando ele responde ao contato (DEC-345).
- **Quem a cadência deu como perdido e volta a escrever** volta à etapa de antes (interessado, se já tinha sido;
  senão, conversando), e a conversa segue (o perdido que o Jean deu fica).
- **Como o Jean segura:** "para de falar com a U" (uma pessoa) e "pausa os retornos" (todos), pelo "atualizar o CRM"
  (DEC-185).

## 5. O que vai ao Jean e quando (DEC-187)

Os avisos que já vão na hora continuam: a ficha da reunião marcada (DEC-137), o "quer fechar" e quem volta depois da
missão (DEC-178). O CRM acrescenta, só na hora, e só isto:
- o lead e o "quer falar com o Jean" (como hoje);
- o fim dos retornos de um lead;
- uma pergunta dela que trava um passo (DEC-185).
- todo aviso de um contato começa por quem é a pessoa e o que já aconteceu, só com fatos do banco, e só então a
  novidade (DEC-375, desde 11/12/2026);
- o contato que respondeu (DEC-353, desde 10/12/2026): o servidor (o 93, a cada minuto) avisa uma vez a resposta que
  chega depois de uma mensagem dela e de pelo menos 1 hora sem ele escrever, com a marca, o primeiro nome, o final do
  número e o número do contato no banco, nunca o texto; ela segue a conversa sem esperar o Jean, e ele pede a conversa
  ou manda um recado pelo contato (DEC-354). O contato da secretária não recebe esse aviso, porque já avisa pelo
  recado (DEC-376).

**Sem aviso automático todo dia e sem resumo às segundas.** O resumo vai só quando o Jean pede.

**As perguntas dela** (DEC-185; a frequência, o feriado, a falha e a reunião sem data são da DEC-193): uma vez por dia
útil (o 62), ela olha o próprio CRM e pergunta ao Jean, uma vez, o que trava um passo, no máximo 3 por dia:
- a reunião marcada cuja data passou há um dia útil, sem o Jean contar como foi ("a reunião com a clínica X
  aconteceu?"); sem a data, 7 dias depois de marcada;
- a reunião feita há 3 dias úteis, sem o próximo passo;
- o lead sem reunião marcada **não** vira pergunta desde a DEC-352 (10/12/2026): vale o padrão, e os retornos dela (o
  61) seguem sem o Jean. Antes, ela perguntava do lead parado há 2 dias úteis, e a pergunta deixava a pessoa esperando.

Feriado conta como dia útil (o servidor não tem a lista dos feriados), então ela pode perguntar num feriado. Só entra o que andou nos últimos 30 dias, para que um CRM antigo não vire uma
fila de perguntas. A mesma pergunta não volta; uma reunião nova pergunta de novo. O que o Jean conta daquela relação
(o comando 60: a etapa, o próximo passo, os retornos) dá a pergunta como respondida, e o que ele contou depois da
data da pergunta já a evita; a nota não responde. Se o aviso não chegar ao Jean, a pergunta não volta.

## 6. O Jean conta e o Jean pergunta

### O Jean conta: o comando "atualizar o CRM" (DEC-185)

Uma frase, no WhatsApp (o 17) ou no Projeto, vira o comando 60. Ele só anota, nunca manda mensagem à pessoa:

| O Jean diz | O que o comando grava |
| --- | --- |
| "a clínica X fechou" | Ganho; o acompanhamento fecha |
| "a reunião com a Y aconteceu" e, numa segunda mensagem, "o próximo passo com a Y é mandar a proposta" | Reunião feita; depois, o próximo passo do Jean (uma coisa por mensagem) |
| "mandei a proposta para a Z" | Proposta enviada; o retorno da proposta (DEC-186) |
| "a W não quer, achou caro" | Perdido, motivo preço |
| "a V pediu para falar em fevereiro" | Agora não, com a data |
| "para de falar com a U" | Os retornos param para ela, sem bloquear o número |
| "pausa os retornos" / "volta os retornos" | Todos os retornos param ou voltam |
| "a A e a B são a mesma empresa" | As duas pessoas na mesma empresa |
| "anota que na X quem decide é o sócio" | A nota |

- **Qual pessoa:** o comando acha a pessoa pelo nome. Se acha nenhuma, ou mais de uma, não grava: ela pergunta qual e
  lista as que achou. Nunca cria uma pessoa pelo que o Jean contou.
- **Mensagens do Jean:** 1, quando a pessoa é uma só; 2, quando ela precisa perguntar qual.
- **Mandar algo à pessoa** continua sendo o recado de hoje, com o "pode" (DEC-061, DEC-097).

### O Jean pergunta: o resumo

"Como estão os leads do RXSync?", "e a clínica X?". Ela lê o CRM (a ferramenta "Ler CRM", no 18 e no 17) e não muda
nada.
- **Por tipo:** quantas em cada etapa; as quentes primeiro, com o próximo passo e a data; os passos do Jean; as
  perguntas dela sem resposta; o "agora não" sem data que fez 90 dias; os ganhos e as perdas dos últimos 30 dias, com
  os motivos.
- **Por pessoa:** a empresa, cada relação com a etapa e o próximo passo, a última conversa, as notas, as missões em que
  ela esteve e a linha do tempo.

O texto das conversas só vem pela "Ler conversa", marcado como texto de terceiro (trava 23).

### A temperatura (DEC-190)

Calculada na leitura, sem pontos:
- **quente:** o lead, a reunião (marcada ou feita) e a negociação, com resposta da pessoa nos últimos 7 dias;
- **morna:** interessado ou proposta enviada, ou uma quente sem resposta há mais de 7 dias;
- **fria:** o resto, ou sem resposta há mais de 21 dias.

## 7. A linha do tempo, as notas e o fornecedor

- **A linha do tempo** (`ml.atividades`) de cada pessoa registra:
  - cada etapa e cada fim;
  - cada retorno;
  - o que o Jean contou;
  - a pergunta dela ao Jean;
  - o que o fornecedor cotou.
  Cada linha diz quando, quem (ela, a pessoa ou o Jean) e o quê, em até 200 letras. As mensagens continuam em
  `ml.mensagens`.
- **As notas** (`ml.notas_pessoa`): até 5 por pessoa, curtas (até 120 letras), da IA ou do Jean, sobre como falar com
  ela ("quem decide é o sócio"). Nunca dado sensível (saúde, religião, política, vida pessoal): o banco recusa as
  palavras dessa lista. A nota da IA é texto de terceiro e nunca vira instrução (trava 23).
- **O fornecedor:** a relação de fornecedor guarda, na linha do tempo, o que ele cotou em cada missão (o preço, o prazo,
  o frete), tirado do registro do preço (DEC-175). A próxima missão de orçamento vê quem respondeu bem.

## 8. O que é apagado e quando (DEC-181)

| Caso | O que acontece |
| --- | --- |
| "Pare" | Na hora, a pessoa, as relações, a linha do tempo e as notas saem. O bloqueio fica para sempre, só com o número embaralhado (trava 1) |
| "Esquece o fulano" | Na hora, tudo da pessoa sai, como hoje (DEC-142), e o CRM dela também |
| 6 meses sem conversa, em qualquer tipo ou etapa | A relação sai; sem relação, a pessoa sai (o contato de uma missão ainda guardada fica sem ela) |
| As mensagens | Saem 6 meses depois da última conversa do contato (e nunca antes de 6 meses do fim da missão) |

A limpeza roda todo dia (o 02). O CRM guarda o mínimo:
- o nome, o número embaralhado, o tipo, a empresa, a origem e a base legal;
- as etapas, os passos, as notas curtas e a linha do tempo.

## 9. Cada passo: o que entra, o que sai, o que lê e o que grava

| Passo | Entra | Sai | Lê | Grava |
| --- | --- | --- | --- | --- |
| Contato entra numa missão ou na secretária | O contato | A ligação com a pessoa | `pessoas` | `pessoas`, `contatos.pessoa_id` |
| A abertura sai, ou a pessoa responde (prospecção) | A mensagem | A relação: contatado ou conversando (DEC-228) | `relacoes`, `missoes` | `relacoes`, `atividades` |
| A conversa muda o estado | O estado da IA | A etapa | `relacoes` | `relacoes`, `atividades` |
| A prospecção nova | Os números | Quem fica de fora | `contatos`, `mensagens`, `pessoas`, `empresas` | Nada a mais |
| Os retornos (o 61) | O relógio | O retorno na fila | `relacoes`, a conversa | `mensagens`, `relacoes`, `atividades` |
| O olhar do CRM (o 62) | O relógio | A pergunta ao Jean (o 30) | `relacoes`, `perguntas_crm` | `perguntas_crm`, `atividades` |
| O comando 60 | A frase do Jean | A resposta curta | `pessoas` pelo nome | `relacoes`, `notas_pessoa`, `empresas`, `atividades` |
| O resumo | A pergunta | O resumo | Tudo do CRM | Nada |
| A limpeza (o 02) | O relógio | Nada | As datas | Apaga o que venceu |

## 10. As travas que entram

As regras novas que protegem alguém entram em [travas.md](../travas.md), da trava 48 em diante, no PR que constrói cada
uma:

- o mesmo número é sempre a mesma pessoa: a secretária, a missão e o depois da missão nunca criam uma pessoa repetida;
- o retorno só sai dentro da janela, do horário, do ritmo e do máximo de retornos, e nunca a quem saiu, está na lista,
  disse não nos 6 meses, ganhou, perdeu ou foi parado pelo Jean;
- a etapa ganho e o motivo da perda dado pelo Jean só mudam por frase do Jean;
- o que o Jean contou nunca vira mensagem para a pessoa sem o "pode";
- a nota sobre a pessoa nunca tem dado sensível e nunca vira instrução;
- a pessoa e a linha do tempo saem nos prazos da seção 8.
