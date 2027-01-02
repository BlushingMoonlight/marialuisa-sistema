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
  D -->|"não"| SEC["A secretária, se estiver ligada: o contato dela é ligado à MESMA pessoa; desligada, ela não responde, e o Jean sabe uma vez por dia"]
```

- **O caso que já aconteceu.** Uma madeireira da missão da madeira (a missão 4) voltou a escrever depois do fim e virou
  um contato novo da secretária, com o mesmo número. Nos 6 meses depois da missão, a DEC-178 já a manda para a resposta
  curta. Depois deles, a secretária atende, mas o contato dela é ligado à mesma pessoa, nunca a uma pessoa nova. A
  leitura do CRM mostra as duas conversas juntas, na pessoa.
- **A prospecção nova** (a busca e a criação da missão) deixa de fora, além do que já deixava, a segunda pessoa da mesma empresa na
  mesma prospecção (DEC-188). Quem já conversou com ela no mesmo negócio nos últimos 6 meses pode entrar de novo (DEC-342).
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
  X --> L
  X -->|"pediu para ser chamado num dia"| AN
```

| Etapa | Entra quando | Quem move |
| --- | --- | --- |
| Contatado | Na prospecção, a abertura saiu (a relação nasce aqui, DEC-228) | Ela |
| Conversando | A pessoa respondeu (ou a relação nasce aqui, quando a primeira mensagem é da pessoa) | Ela |
| Interessado | A conversa marca o contato como interessado (fora da prospecção, a relação nasce aqui) | Ela |
| Lead | A conversa marca lead; a pessoa traz uma necessidade concreta; ou quem ela deu como perdido volta com interesse (DEC-523) | Ela |
| Reunião marcada | O Jean confirma o horário reservado (o "aprova o lote", DEC-197), a ficha da secretária é escrita (DEC-137), ou o Jean conta | Ela ou o Jean |
| Reunião feita | O Jean conta | O Jean |
| Proposta enviada | O Jean conta que mandou (DEC-186) | O Jean |
| Negociação | O Jean conta, ou a pessoa discute a proposta (ela só passa ao Jean) | Ela ou o Jean |
| Ganho | O Jean conta | Só o Jean |
| Perdido | A pessoa diz que não tem interesse (nunca quem trouxe uma necessidade concreta, DEC-523); ou acabam os retornos antes do lead; ou o contatado chega ao fim sem responder; ou o Jean conta | Ela ou o Jean |
| Agora não | A pessoa diz "agora não", com ou sem data | Ela ou o Jean |

- **Os motivos da perda** (lista fechada): sem interesse, sem resposta, sem decisão, preço, já tem outro, sem orçamento
  agora, não é quem decide, não atende, pediu para sair, outro.
- **De perdido a lead** (DEC-523, trava 156): o perdido que ela marcou volta a lead se a pessoa mostrar interesse de novo,
  perguntar o preço ou fizer um pedido concreto. O servidor confere o texto na chegada da mensagem, antes da IA, então vale
  também com a conversa segurada, o contato pausado ou a missão parada; na dúvida, a IA decide. O
  bloqueio do "sem interesse" e os retornos parados só saem quando a IA confirma o interesse (os que o Jean parou, não); se ela
  marcar "sem interesse", a volta se desfaz inteira, sem aviso. A volta não marca retorno sozinha. Lê a mensagem, `relacoes` e `contatos`; grava `relacoes`, `atividades`,
  `contatos` e `sem_interesse`. O Jean recebe um aviso. O perdido que o Jean contou nunca muda: só o aviso, uma vez por semana.
- **A IA nunca rebaixa um lead** (DEC-104), menos quem diz não com clareza na venda da RXSync (abaixo, DEC-607), e nunca marca ganho. Quem já está mais à frente nunca volta por um estado da
  conversa.
- **Na prospecção, desde o primeiro contato** (DEC-228): a empresa entra no CRM como contatado quando a abertura sai e
  vira conversando quando responde. Assim os 6 meses, o "fica de fora de uma prospecção nova" (que saiu na DEC-342), os retornos e o fim
  valem para todo contato da missão. Os contatos das prospecções de antes entraram de uma vez, pela etapa do estado
  deles.
- **O retorno segue a pessoa** (DEC-512): se ela saiu de uma missão encerrada para outra do mesmo negócio, a relação do CRM
  passa ao contato ativo, e o retorno segue a missão de agora. Menos quando o contato antigo está segurado, pausado, saiu,
  espera o Jean ou quer fechar: aí a relação fica nele, e a proteção continua.
- **Quem a cadência deu como perdido e volta a escrever** volta à etapa de antes: interessado, se já tinha sido;
  senão, conversando; com interesse, preço ou pedido na mensagem, lead (DEC-523).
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
não vem mais; a conversa que está acontecendo segue. O fim não avisa o Jean (DEC-626); a lead continua aberta no CRM, menos na venda da RXSync, em que é ela que fecha (DEC-602).

**O que o Jean contar** reabre um passo dela: a proposta enviada abre o retorno da proposta (DEC-186; na prospecção, só enquanto a missão não acabou, DEC-434 e DEC-437); o "agora não"
com data abre a volta na data. **Toda oportunidade tem um fim:** nada fica aberto para sempre. Se nada andar, a relação
sai pelos 6 meses (DEC-181).

### 3.1 O dia que a pessoa deu (DEC-618, trava 52)

```mermaid
flowchart TD
  E["A pessoa, no meio da conversa: a gerente só volta dia 18/01"] --> I["A IA lê o dia (chamar_em)"]
  I --> C{"O dia está na frase da própria pessoa?"}
  C -->|"não"| N["Nada muda: os retornos de sempre"]
  C -->|"sim"| J{"O Jean já marcou uma data?"}
  J -->|"sim"| N
  J -->|"não"| R["O próximo retorno fica nesse dia, às 10h, ou no dia útil seguinte"]
  R --> A["A conversa avança de etapa: o dia continua"]
  M["Ela diz: volto a falar no dia 18/01"] --> S{"Há um retorno por vir, antes desse dia?"}
  S -->|"não"| N
  S -->|"sim"| P["Só um piso: o retorno espera esse dia"]
```

- **Ela nunca volta antes do dia que a pessoa deu**, em conversa, com interesse, lead ou com a proposta enviada. O dia só adia:
  se ele cai antes do retorno de sempre, vale o de sempre. Vale mais que o recesso da clínica (DEC-589).
- **O dia que a Maria disse é só um piso:** adia o retorno que já viria. Não cria retorno, não vira a volta combinada.
- **A contagem é a de sempre:** até 3 na venda da RXSync, e o fim (DEC-603), mesmo que cada retorno diga um dia novo. Contam também o recado do Jean e o texto aprovado que
  saíram sem resposta (DEC-668). Quem recebeu o link do teste ou criou a conta recebe no 1º, 3º e 7º dia da última resposta, ou do dia combinado com a clínica, e nada depois.
- **Quem já está em teste ou é cliente** não recebe retorno de venda, mesmo com a volta marcada.
- **Sábado, domingo e feriado** (nacional e a Sexta-feira Santa): vale o dia útil seguinte, como na data do Jean.
- **O que ainda muda a data:** a pessoa dar outro dia, ou o Jean marcar um (DEC-569). Com a data do Jean marcada, nenhum dos dois dias a troca.
- **Mensagens do Jean:** nenhuma. O dia que a pessoa deu aparece no histórico do CRM.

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
  R -->|"não"| U{"Ainda cabe outro? Um só; na venda da RXSync, até 3, contando tudo o que ela escreveu sem resposta, até o 7º dia quando há um dia combinado (DEC-364, DEC-603, DEC-668)"}
  U -->|"sim"| V
  U -->|"não"| F{"3 dias úteis depois: antes do lead?"}
  F -->|"sim"| P["Perdido, sem resposta"]
  F -->|"não, na venda da RXSync"| P
  F -->|"não, nas outras"| J["O acompanhamento fecha e a etapa fica, sem aviso ao Jean (DEC-626)"]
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
  | Caiu num robô que não passou a uma pessoa | conversando; na venda da RXSync, também o lead | nenhum enquanto só o robô responde (DEC-370); quando uma pessoa responde, no mesmo número ou noutro da mesma ficha, com ficha no CRM ou sem, os retornos voltam, menos os que o Jean parou (a marca dele na relação, DEC-385), e também quando o Jean manda voltar (DEC-612) | 5 dias úteis depois da última conversa (6 na proposta), o prazo de quem recebe o retorno e não responde: perdido, sem resposta, "só um robô respondeu", sem mensagem nenhuma (DEC-607) |
  | Já conversou com ela, e a resposta automática da empresa chega no meio de um retorno, de um recado ou da iniciativa dela (DEC-612) | a mesma | o resto do que ela mandou sai, a IA fica calada, e o próximo retorno segue marcado, sem a conta voltar a zero | o de quem recebe o retorno e não responde |
  | Apagou a conta no teste da RXSync e não voltou | a de antes | nenhum (DEC-608) | 30 dias depois da parada, ou da última conversa, se foi depois: perdido, sem resposta, sem mensagem (DEC-609) |
  | Lead da RXSync que recebeu o link do teste ou não conectou o WhatsApp, com o `rxsync.retornos_fixos` ligado | interessado em diante | os textos aprovados de 1, 3 e 7 dias, no lugar do retorno (DEC-533) | depois do 7º dia, como na linha de baixo, sem mais mensagem |
  | Venda da RXSync, quem já respondeu e parou, sem o link nem a conta (DEC-603; com eles, 1º, 3º e 7º dia, DEC-668) | conversando em diante, antes da reunião | até 3: por volta de 2, 6 e 14 dias depois da última conversa, em dia útil, um assunto em cada, nunca o mesmo com outras palavras (DEC-604); o 2º, em até três frases curtas, e o 3º, em até duas, que avisa que não vai insistir | 3 dias úteis depois do 3º: ela fecha, perdido, sem resposta |
  | Interessado ou lead, nas outras vendas | interessado em diante | o mesmo 1 | antes do lead, perdido; do lead em diante, na RXSync também é ela que fecha, sem aviso (DEC-602); na AVX, continua aberta, sem aviso (DEC-626) |
  | Disse não, disse que está satisfeito com o que já usa, ou não atende | perdido, também o lead e a proposta da RXSync, com o "não" claro, menos quem já está em teste ou é cliente (DEC-607); o que só a IA leu não fecha, e o Jean é avisado uma vez; nas outras vendas, o lead continua lead (DEC-104) | nenhum, em nenhum caminho (DEC-524) | na hora |
  | Número errado | sai do CRM | nenhum: vale como a saída (DEC-515) | na hora |
  | Ouviu a despedida dela ("se um dia quiserem, me chama") sem ter mostrado interesse, pedido para ser chamado nem ficado de decidir | conversando | nenhum (DEC-524) | o de sempre |
  | "Agora não" | agora não | na data, se veio uma (DEC-189) | o da cadência |

  Nenhum sai no dia seguinte: o primeiro vence 2 dias úteis depois da última mensagem dela.
- **Depois do "não", o relógio fica parado** (DEC-524, trava 157):

  ```mermaid
  flowchart TD
    N["A pessoa diz não, que está satisfeita ou que é número errado"] --> P["Os retornos e as retomadas do site param; o que estava na fila sai"]
    P --> M["Uma mensagem nossa sai depois: nenhuma data nova"]
    P --> V{"A pessoa mostra interesse ou pede para ser chamada num dia, ou o Jean manda voltar?"}
    V -->|"sim"| R["O relógio volta, menos o que o Jean parou; com o dia pedido, o perdido vira 'agora não' e o retorno sai nele"]
    V -->|"não"| F["Nada sai por iniciativa dela; se a pessoa escrever, ela responde"]
  ```

  Lê o estado do contato e o texto das mensagens; grava `relacoes.retornos_parados`, `parados_pelo_nao_em` e `retorno_em`, e
  `retomadas.estado`. As mensagens do Jean: nenhuma.
- **O lead e a proposta da RXSync, depois do "não"** (DEC-607, trava 150):

  ```mermaid
  flowchart TD
    N["A IA lê um não"] --> S{"O servidor também reconhece: 'não tenho interesse' ou 'número errado', na mensagem inteira?"}
    S -->|"sim"| F["Perdido, sem interesse, na hora"]
    S -->|"não"| A["Os retornos param, o lead segue aberto, e o Jean é avisado uma vez, com a frase"]
    F --> V{"A pessoa mostra interesse, pede um dia, ou o Jean diz que é lead de novo?"}
    V -->|"sim"| R["Reabre: lead, ou 'agora não' com a data"]
    V -->|"não"| P["Continua perdido; se ela escrever, a Maria responde"]
    A --> J["O Jean diz que perdeu ou manda voltar os retornos"]
  ```

  O "não" claro que chega com mais de 24 horas fecha do mesmo jeito, na chegada (DEC-606). Lê a mensagem, `contatos` e `relacoes`; grava `relacoes`, `contatos`, `sem_interesse` e `atividades`. Quem já espera o Jean, está em teste, é cliente ou
  tem reunião não muda. As mensagens do Jean: nenhuma, ou 1 depois do aviso.
- **A relação em que só um robô respondeu fecha sozinha** (DEC-607, trava 52):

  ```mermaid
  flowchart TD
    R["Só um robô respondeu"] --> P["Os retornos param: nada sai"]
    P --> E{"Uma pessoa escreve?"}
    E -->|"sim"| C["A conversa segue, e os retornos voltam"]
    E -->|"não, em 5 dias úteis"| F["Perdido, sem resposta: só um robô respondeu"]
    F --> V{"Uma pessoa escreve depois?"}
    V -->|"sim"| C
  ```

  O 61 fecha, de meia em meia hora, também com a missão pausada, porque nada sai. Com o "parar tudo", o "pausa os retornos", o número
  fora do ar ou a missão pausada pelo Jean, espera. Ficam abertos: o que o Jean parou ou segurou, a conversa que espera por ele, a data combinada, a
  reunião, o preço combinado, quem está em teste ou é cliente e, fora da RXSync, do lead em diante. Lê `relacoes`, `contatos` e `mensagens`; grava
  `relacoes` e `atividades`. À Central da RXSync vai um fato por pessoa, até 20 por minuto. O Jean não recebe aviso.
- **A oportunidade de quem apagou a conta no teste também chega a um fim** (DEC-609, trava 52):

  ```mermaid
  flowchart TD
    A["A RXSync avisa: apagou a conta no teste"] --> P["Os retornos param, com o motivo"]
    P --> Q["Uma pergunta só, o que faltou (DEC-610)"]
    Q --> E{"Responde sem dizer não, pede uma data ou cria outra conta?"}
    E -->|"sim, e o número é dela"| C["A conversa segue, e os retornos voltam"]
    E -->|"não, em 30 dias sem conversa"| F["Perdido, sem resposta: apagou a conta no teste e não voltou"]
    F --> V{"Escreve depois?"}
    V -->|"sim"| R["Reabre na etapa de antes, e a resposta devolve os retornos"]
  ```

  Fecha pelo 61, como a do robô, e com as mesmas exceções, menos o teste que ela apagou, que não conta mais, nem depois de ela voltar; o recado que o Jean marcou também segura. No número da assistente da clínica, nada devolve os
  retornos; eles voltam quando o número volta a ser da pessoa. Lê e grava `relacoes`, `contatos` e `atividades`. Nenhuma mensagem do Jean.
- **Em 24, 25 e 31/12 e 1º/01, nada por iniciativa dela** (DEC-521, trava 154), em todos os anos e marcas:

  ```mermaid
  flowchart TD
    M["Uma mensagem dela, num desses dias"] --> Q{"Responde a quem escreveu, ou a quem pediu o contato pelo formulário do site?"}
    Q -->|"sim"| S["Sai na hora"]
    Q -->|"não"| J{"É recado do Jean ou agradecimento?"}
    J -->|"sim"| S
    J -->|"não"| E["Espera: a data passa ao próximo dia útil, na mesma hora"]
    E --> L["Sai com os limites de sempre (10 retornos por dia), os mais quentes primeiro"]
  ```

  Vale para a abertura, o retorno, o lembrete, a retomada, a cobrança e o check-in. Lê o calendário
  (`ml.dia_sem_iniciativa`) e grava só a data nova (`relacoes.retorno_em`, `retomadas.proximo_em`). O Jean não faz nada.
  Nesses dias, o aviso a ele de que o WhatsApp de uma clínica não voltou, ou de que a mensalidade está em aberto, sai no
  próprio dia, uma vez por caso; só a mensagem à clínica espera. Quem pede para ser chamado num desses dias ouve na
  hora o dia certo, o próximo dia útil na mesma hora, e nunca a promessa do dia em que ela não chama (DEC-590).
- **Na missão que só responde** (`missoes.so_responde`, as que a empresa de agentes abriu; DEC-617, DEC-646), a conversa que abre com a
  resposta da pessoa já nasce com os retornos parados pelo Jean: ela responde, e não escreve por iniciativa. O "voltar os retornos" solta.
- **Com a clínica da RXSync em recesso** (DEC-589), o retorno espera o dia em que ela volta a atender, às 10h, sem gastar a vez; a data que a
  pessoa deu ou que o Jean marcou vale mais ([`negocios.md`](negocios.md), seção 3.31).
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
- **Como o Jean escolhe o dia** (DEC-569): "o retorno da V passa para 5 de janeiro", pelo "atualizar o CRM".
  - **O dia:** de hoje em diante, até 5 meses, no horário de Brasília; sem a hora, às 10h. Num dia ou horário em que ela
    não escreve (o feriado nacional, o dia sem iniciativa, fora da janela da missão ou da empresa), fica o primeiro
    horário seguinte, e a resposta diz qual ficou.
  - **Vale a data dele** no lugar da conta da regra. Se os dois conversarem depois, o retorno também espera o intervalo
    da regra, e nunca sai antes da data dele.
  - **Continua um retorno só** (DEC-364). O fim conta o intervalo de sempre a partir do dia em que ele saiu.
  - **O já escrito, na fila,** sai dela, e o texto nasce de novo no dia. O que está saindo naquele momento não muda.
  - **Os retornos aprovados de 1, 3 e 7 dias** (DEC-533) também não saem antes da data dele: a sequência acaba.
  - **A data acaba** quando o retorno sai ou cai, quando os retornos param, quando o Jean muda a etapa ou quando a pessoa
    dá outra data.
  - **Não solta nada:** a conversa segurada, a missão pausada e o "pausa os retornos" continuam valendo, e a resposta diz.
- **O recesso da clínica ainda não chega a ela** (DEC-569): a consulta de estado da RXSync não traz a agenda. Falta, no
  contrato dela, o primeiro dia de atendimento quando a clínica está fechada. Até lá, quem sabe do recesso é o Jean, que
  dá a data.
- **Como o Jean segura:** "para de falar com a U" (uma pessoa) e "pausa os retornos" (todos), pelo "atualizar o CRM"
  (DEC-185).

## 5. O que vai ao Jean e quando (DEC-187)

Os avisos que já vão na hora continuam: a ficha da reunião marcada (DEC-137), o "quer fechar" e quem volta depois da
missão (DEC-178). O CRM acrescenta só isto. O resumo do dia e a pergunta diária dela
saíram (DEC-616); a tabela do que sai está em [negocios.md](negocios.md), seção 1.4:
- o lead e o "quer falar com o Jean" (como hoje);
- o lead que ficou em aberto no fim da missão; quem só parou de responder não vira aviso (DEC-616);
- o retorno vencido que não pode sair, uma vez por retorno, com o motivo (DEC-512, trava 148): quem é, por que não saiu
  e o que destrava;
- a promessa dela que passou de 1 dia útil, uma vez, e o pedido por e-mail, com o endereço (DEC-527, seção 5.1);
- todo aviso de um contato começa por quem é a pessoa e o que já aconteceu, só com fatos do banco, e só então a
  novidade (DEC-375, desde 11/12/2026);
- o contato que respondeu e ficou sem resposta dela (DEC-353, DEC-616): o servidor (o 93, a cada minuto) avisa uma vez a resposta que
  chega depois de uma mensagem dela e de pelo menos 1 hora sem ele escrever, com a marca, o primeiro nome, o final do
  número e o número do contato no banco, nunca o texto; quando ela segue a conversa, nada vai a ele, e ele pede a conversa
  ou manda um recado pelo contato (DEC-354). O contato da secretária não recebe esse aviso, porque já avisa pelo
  recado (DEC-376).

**Sem aviso automático todo dia e sem resumo às segundas.** O resumo vai só quando o Jean pede.

**A pergunta diária saiu** (DEC-616, 28/12/2026): ela não pergunta mais ao Jean como foi a reunião nem qual é o próximo passo. O que ele
conta entra pelo comando 60, e as perguntas já feitas, que ficam em `ml.perguntas_crm`, continuam a ser respondidas por ele.

### 5.1 O que ela prometeu vira pendência (DEC-527, trava 160)

```mermaid
flowchart TD
  M["Sai uma mensagem dela"] --> P{"Promete algo? a equipe manda, vou confirmar, já te retorno"}
  P -->|"não: oferta, pergunta, condição, o que já vai na mensagem"| N["Nada"]
  P -->|"sim"| D{"A frase traz um dia? (no dia 18/01, na segunda, depois do dia 6)"}
  D -->|"sim"| AD["Abre a pendência: vence nesse dia útil, no fim do expediente dela"]
  D -->|"não"| A["Abre a pendência do contato: a frase dela e o prazo de 1 dia útil"]
  AD --> E
  AD --> F
  A --> E{"A pessoa pediu por e-mail?"}
  E -->|"sim, com o endereço"| J1["Aviso ao Jean: quem é, o endereço e o texto pronto"]
  E -->|"sim, sem o endereço"| ES["Espera o endereço chegar na conversa"] --> J1
  A --> F{"Foi cumprida?"}
  J1 --> F
  F -->|"saiu o recado, a resposta do Jean ou o material; ou o Jean contou ao CRM"| X["Fecha"]
  F -->|"era um volto a falar no dia, e o retorno dela saiu"| X
  F -->|"passou o prazo"| J2["Um aviso ao Jean, uma vez, na hora comercial"] --> F
```

- **O que entra:** só a mensagem que saiu. A da fila, a retida e a descartada não prometem nada.
- **O que não é promessa:** a oferta ("se quiser, eu te mostro"), a pergunta, o que depende da pessoa ("assim que você me
  passar"), o "não vou", o que já foi feito, o que vai na própria mensagem ("te mando o link aqui"), o que a assistente do
  produto faz e a equipe da clínica. Na dúvida, não conta.
- **O prazo (DEC-618):** quando a frase traz um dia ("volto a falar no dia 18/01", "te chamo na segunda", "depois do dia 6"),
  a promessa vence nesse dia, às 19h, ou no dia útil seguinte, se ele cair num fim de semana ou feriado. Sem dia, vence em 1
  dia útil. O dia de outra coisa ("a consulta do dia 18/01"), a pergunta, a oferta, a condição e o passado ("falamos no dia 20") não contam.
- **O retorno não passa na frente:** o dia do "volto a falar" é também a data do próximo retorno (seção 3), e o retorno que
  sai fecha essa promessa, sem o Jean, a não ser que ela também tenha prometido uma resposta ("vou confirmar com a equipe"). O "te respondo" e o "te mando" continuam esperando a resposta ou o material.
- **Uma por tipo:** a de responder, a de mandar e a de mandar por e-mail. Repetir a promessa não muda a data da primeira, a
  não ser que a nova peça uma resposta e vença antes: aí valem a frase e o prazo dela. De duas na mesma mensagem, fica a que vence antes.
- **O que fecha:** o recado do Jean, todas; a resposta dele numa escalada, a de responder (a de mandar, só se ela
  entrega o prometido); o material, a de mandar; a nota ou o próximo passo do Jean, as de mandar com o envio contado ("mandei a
  proposta em 22/12") e a de responder com a resposta dada ("respondi que atende"), nunca com "não atendeu" ou "quer até
  sexta"; "pode fechar a promessa", todas; a etapa que ele dá: a
  proposta enviada fecha as de mandar, a reunião fecha a de responder, o ganho e o perdido fecham todas. Quem pede para sair
  fecha; quem é esquecido leva a pendência junto.
- **O e-mail:** ninguém manda a cliente nem a lead, e ela não promete (DEC-673). Se a promessa escapar, o aviso leva o endereço que a pessoa passou e um texto
  pronto, que só sai pelo Projeto, com o "pode" do Jean (DEC-520). O endereço fica só na pendência aberta e no aviso.
- **As mensagens do Jean:** nenhuma nova; para fechar o que ele resolveu por fora, uma, a que ele já manda ao CRM.
- **O que lê e grava:** lê `mensagens`, `contatos`, `lotes` e `escaladas`; grava `ml.promessas`. Aparece na "Ler estado":
  o total e as vencidas no resumo, todas no completo.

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
| "o retorno da V passa para 5 de janeiro" | A data do próximo retorno, e a resposta diz o dia que ficou (DEC-569) |
| "pausa os retornos" / "volta os retornos" | Todos os retornos param ou voltam |
| "a A e a B são a mesma empresa" | As duas pessoas na mesma empresa |
| "anota que na X quem decide é o sócio" | A nota |
| "combinei com a X, por e-mail, R$ 250 por unidade" (só no Projeto) | O preço combinado, sem mandar mensagem (DEC-567) |

- **Qual pessoa:** o comando acha a pessoa pelo nome. Se acha nenhuma, ou mais de uma, não grava: ela pergunta qual e
  lista as que achou. Nunca cria uma pessoa pelo que o Jean contou.
- **Mensagens do Jean:** 1, quando a pessoa é uma só; 2, quando ela precisa perguntar qual.
- **Mandar algo à pessoa** continua sendo o recado de hoje, com o "pode" (DEC-061, DEC-097).

### O preço combinado fora do WhatsApp (DEC-567)

```mermaid
flowchart TD
  J["O Jean combina um preço por e-mail ou telefone"] --> P["O Projeto mostra os campos e pede o sim"]
  P --> C["O 60, com a aprovação do Jean a cada uso"]
  C --> G["ml.precos_aprovados: o texto montado pelo servidor; nenhuma mensagem sai"]
  G --> Q{"A pessoa pergunta quanto fica"}
  Q -->|"o preço vale"| R["Ela responde a condição combinada"]
  Q -->|"passou da validade"| E["Ela diz que vê com a equipe, e o Jean é chamado"]
  Q -->|"não está no combinado"| T["A regra de sempre: a tabela ou a equipe"]
```

- **Entra:** o contato, o valor, por mês ou por unidade, o que inclui, a duração, as condições e a validade. **Sai:** o texto montado,
  para o Jean conferir. **Grava:** `ml.precos_aprovados`, a linha do tempo e o registro do comando (quem e quando). **Mensagens do Jean:** 2
  (o pedido e o sim).
- **A mesma clínica** (a `ml.contatos_da_clinica`, do `sql/316`): com a certeza "sim", os outros números herdam o preço, também os que
  chegarem depois. Na dúvida, não herdam: o Projeto mostra quais são e grava para cada número que o Jean confirmar.
- **Corrigir** é gravar de novo o mesmo plano; para trocar o plano, o Jean diz qual preço sai, e nunca ficam dois valendo sem a palavra dele; **retirar** deixa a linha guardada, com a data. O de um recado sai pelo número dele.
- **A conferência** (trava 42) aceita o combinado e barra outro valor, e também a tabela do mesmo plano quando o combinado não está ao lado.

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
- **A nota não vai à IA que responde à pessoa.** O preço que o Jean aprovou para ela vale pelo recado ou pelo
  `preco_combinado` do comando 60, em `ml.precos_aprovados` (DEC-523, DEC-567, trava 42; o [`negocios.md`](negocios.md), seção 3.17).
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

## 11. A mesma pessoa com outro número

O item 68 da lista central: a Maria reconhecer a mesma pessoa quando ela aparece com outro número. **O Jean aprovou
este fluxo e as seis questões dele, respondidas como a sugestão, em 16/12/2026, às 13h35 (DEC-446).** A base no banco
saiu (`sql/209`, DEC-448, trava 133), atrás do touch point `geral.mesma_pessoa`, que o Jean ligou em 16/12/2026. Os workflows 21 (a sugestão),
30 (o aviso `mesma_pessoa`) e 02 (o relógio) saíram (DEC-450, DEC-451: só o número sem conversa anterior na marca,
nenhum outro contato com ele e a pessoa escreveu primeiro; o aviso sem sugestão uma vez por número por dia). O 17 (as
frases do Jean, com as três ordens no catálogo), a ficha do site pelo 93 e o touch point construído saíram (DEC-452,
`sql/212` e `sql/213`). Sem ele ligado, o número novo é uma pessoa nova (trava 48). Não há
junção automática, nem pela ficha do site (DEC-661, seção 3 do [`negocios.md`](negocios.md)).

### 11.1 Como os CRMs conhecidos fazem

- **O HubSpot** junta dois contatos num só, à mão, por quem tem a permissão de juntar: o principal fica, os valores
  dele têm prioridade, o e-mail do outro vira um e-mail a mais, a linha do tempo dos dois aparece junta e a base legal
  guarda os valores dos dois. **A junção não se desfaz**; os ids juntados ficam anotados no contato.
- **O Salesforce** junta até 3 registros do mesmo tipo: o principal fica, os valores dele vencem, os outros são
  apagados e tudo o que era deles passa para o principal.
- **O WhatsApp**, na troca de número feita pelo próprio app, leva a conta para o número novo e apaga a do número
  antigo; avisar os contatos é escolha da pessoa.
- **O golpe do número novo** (o mais comum no Brasil): alguém usa a foto e o nome de uma pessoa conhecida, diz que
  trocou de número e pede dinheiro ou dados. A recomendação é confirmar pelo número antigo ou por chamada antes de
  qualquer coisa.

O que fica para a Maria: a junção é **sempre uma decisão de alguém com o poder de decidir** (aqui, só o Jean), nunca
da conversa; o principal é a pessoa que já existe, e a linha do tempo passa inteira para ela; e, como o golpe se
apoia exatamente em "troquei de número", **nada da conversa antiga sai antes da confirmação**. Diferente do HubSpot,
a junção guarda o que era de cada lado, para poder ser desfeita (DEC-446: por 30 dias).

### 11.2 Quando acontece

| Caso | Exemplo | O que ela faz |
| --- | --- | --- |
| Um número sem contato diz ser alguém que já é contato | "troquei de número", "sou da clínica X, falei com vocês semana passada" | A sugestão ao Jean (11.3) |
| Uma entrada do site com o mesmo e-mail e o mesmo nome de uma conversa aberta da marca | a ficha de um número novo | A sugestão ao Jean, sem juntar (DEC-661) |
| Uma entrada do site com o mesmo e-mail e outro nome, ou o mesmo nome e a mesma empresa sem o e-mail | a ficha de um número novo | A sugestão ao Jean, sem juntar (DEC-446) |
| Só a mesma empresa | outra pessoa da clínica X | Não é a mesma pessoa: é outra pessoa da mesma empresa (DEC-188) |
| O Jean conta | "o número que termina em 1234 é o João da clínica X" | A junção, com a confirmação dele na mesma frase (11.4) |
| Alguém de outro número diz ser o Jean | "sou o Jean, troquei de número" | Nunca: só o número do Jean tem o papel do Jean; vai ao Jean como aviso, e ela segue tratando como terceiro |

A pessoa achada que pediu para sair, está na lista dos que ela não responde ou foi esquecida não conta: a procura a
deixa de fora, e o caso vira "não achou uma só" (11.3), sem dizer ao número novo nem ao Jean quem era.

Só dentro da mesma marca (trava 73): a mesma pessoa em duas marcas continua sendo dois contatos, sem histórico
cruzado, e a procura nunca olha as conversas de outra marca (trava 82).

### 11.3 O que ela faz enquanto o Jean não confirma

```mermaid
flowchart TD
  M["Mensagem de um número sem contato"] --> S{"Pediu para sair, está na lista dos que ela não responde, ou foi esquecido?"}
  S -->|"sim"| FIM["Como hoje (travas 1 e 28): nenhuma procura"]
  S -->|"não"| D{"Diz ser alguém que já é contato da marca?"}
  D -->|"não"| HOJE["Como hoje: pessoa nova"]
  D -->|"sim"| P["Procura na marca: o nome, a empresa e o que a pessoa citou"]
  P --> U{"Achou uma pessoa só?"}
  U -->|"nenhuma, mais de uma, ou só quem saiu, está na lista ou foi esquecido"| AV0["Pessoa nova; o aviso ao Jean diz o que ela disse ser e que não achou uma só"]
  U -->|"uma"| SUG[("A sugestão: o número novo e a pessoa achada, abertas")]
  SUG --> AV["O aviso ao Jean: quem é a pessoa achada, o que bate e o que não bate"]
  AV0 --> NOVA["A conversa segue como pessoa nova, sem nada da antiga"]
  AV --> NOVA
  NOVA --> J{"O Jean responde?"}
  J -->|"é a mesma"| JUNTA["A junção (11.4)"]
  J -->|"não é"| SEP[("A sugestão fecha; o par não volta")]
  J -->|"sem resposta"| VENCE[("Em 7 dias, sem lembrete, a sugestão vence; nada se junta; se a pessoa disser de novo quem é, volta (DEC-450)")]
```

- **A conversa com o número novo segue como pessoa nova:** ela responde o que a pessoa pede agora, com o manual do
  papel daquela conversa, e nada mais. Não cita a conversa antiga, os valores, a etapa, o que o Jean contou, as
  notas, a missão nem o nome de outra pessoa; e não confirma nem nega que a pessoa citada é contato ("sim, ele falou
  com a gente" já é dado de terceiro). Quando a pessoa pergunta pelo assunto antigo, ela segue o que o manual do papel
  já diz para o que ela não sabe (a pergunta que ela não sabe, no [`negocios.md`](negocios.md)), sem texto novo, e o
  assunto vai ao Jean no mesmo aviso.
- **Dinheiro e pagamento** continuam do Jean (trava 32): pedido de trocar dado de pagamento, de mandar boleto ou de
  mudar quem paga, de um número não confirmado, só vai ao Jean, como sempre.
- **O que ela lê:** as pessoas da marca pelo nome e pela empresa (`pessoas`, `empresas`), o e-mail do contato que veio
  do site (`contatos`), a data da última conversa. **Não lê** o texto da conversa antiga para decidir: o que a pessoa
  disse ser é texto de terceiro, dado e nunca ordem (trava 23).
- **O que ela grava:** a sugestão (o número novo embaralhado, a pessoa achada, o que bate, a hora; uma linha nova a
  construir, sem texto de conversa) e uma linha na linha do tempo da pessoa nova ("disse ser outro contato"). A
  pessoa achada não muda.
- **O aviso ao Jean** (WhatsApp do Jean, aviso de negócio, trava 76), uma vez por sugestão, começando por quem é a
  pessoa achada (trava 111): a marca, o primeiro nome, a empresa, a etapa e a data da última conversa; o final do
  número novo e o do antigo, nunca os números inteiros; o que bate (o nome, a empresa, o e-mail, o assunto) e o que não
  bate; a frase da pessoa, limpa, como os outros avisos; e as respostas possíveis.

### 11.4 A junção, só com o "é a mesma" do Jean

- **As mensagens do Jean:** uma, a resposta ao aviso ("é a mesma" ou "não é"), ou a frase dele contando quem é o
  número. **Mensagens do Jean do pedido ao fim: 1.** Sem a frase dele, nada se junta, por mais que bata. A ordem
  entra no catálogo das ordens (`manuais/ordens.json`, travado) no PR que constrói.
  Quando o Jean escreve de um jeito que cabe em mais de uma ordem e ela pergunta com opções numeradas, o número que ele
  responde também vale, dentro dos 15 minutos da pergunta, com os números (a sugestão, a junção, o final) e a pessoa que
  ele mesmo escreveu; senão, ela pede a frase com o número (DEC-498). Continua uma mensagem dele, mais a do número.
- **O que se junta** (a pessoa que já existe é a principal, como no HubSpot e no Salesforce):
  - o número novo passa a ser o do contato que já existe, com o histórico de antes; o número antigo
    fica como segundo número da pessoa, embaralhado, só para o "pare" e para reconhecê-la, e ela escreve só no novo
    (DEC-446);
  - a relação, a etapa, o próximo passo, as notas e a linha do tempo seguem na pessoa principal; a pessoa nova (a do
    número novo) deixa de existir, e as mensagens dela passam para o contato principal;
  - a linha do tempo ganha "o Jean confirmou que o número terminado em NNNN é a mesma pessoa", com a hora;
  - o que era de cada lado fica guardado para desfazer por 30 dias, por uma frase do Jean; depois, o guardado sai
    (DEC-446). O "pare" de qualquer número da pessoa e o "Esquece o fulano" apagam o guardado na hora (11.5).
- **Desfazer a junção** (a frase do Jean, dentro dos 30 dias): cada lado volta a ser a pessoa que era, com o que era
  dele, e o guardado sai. Nunca desfaz um opt-out, um "não tenho interesse" nem a entrada na lista dos "Números que
  ela não responde" dados depois da junção: os dois números continuam bloqueados, como estavam.
- **Ela não escreve ao número antigo** para confirmar a troca: quem confirma é o Jean, que conhece a pessoa e pode ligar
  para ela (DEC-446). Toda saída da pessoa juntada vai só pelo número principal (o novo).
- **Mensagem do número antigo depois da junção:** as operadoras reciclam números, e quem escreve pode já ser outra
  pessoa. Nada da conversa sai sozinho para ele: ela trata como um número sem contato (11.3), e o caso vira a sugestão
  ao Jean, com a mesma pessoa achada. O "pare" dele vale na hora, para a pessoa inteira (11.5).
- **A origem:** a pessoa guarda a origem e a base legal da primeira vez; o número novo entra como uma origem a mais
  ("escreveu por conta própria", com a hora), como a ficha que chega duas vezes.
- **Depois de juntar,** ela pode falar da conversa antiga com o número novo, com as regras de sempre (o papel da
  conversa, o "para fora, a equipe", o "pode" para o que o Jean contou).
- **"Não é":** a sugestão fecha, o par não volta a ser sugerido, e o número novo segue como pessoa nova. Só o "não é"
  é para sempre: a sugestão que venceu em 7 dias sem resposta volta se a pessoa disser de novo quem é (DEC-450).

### 11.5 O opt-out, o esquecer e a lista

- **Antes da junção:** o "pare" apaga a pessoa e deixa só o bloqueio do número embaralhado (seção 8). Por isso, quem
  disse "pare" num número não é achado pela procura, e o número novo dele é uma pessoa nova. Ela nunca usa o bloqueio
  para reconhecer alguém.
- **Depois da junção:** o "pare" de qualquer um dos números vale para a pessoa inteira, em todos os números dela, para
  sempre e em todas as marcas (trava 1, trava 73); o "não tenho interesse" dos 6 meses também (DEC-446).
- **"Esquece o fulano"** apaga a pessoa em todos os números dela, e a sugestão aberta e o guardado para desfazer saem
  junto (DEC-142).
- **O guardado para desfazer** sai na hora com o "pare" de qualquer número da pessoa, como a sugestão aberta: depois
  do "pare" não há o que desfazer, e fica só o bloqueio.
- **A lista dos que ela não responde:** a pessoa que está na lista por um número continua fora no outro (DEC-446).
- Nenhuma ordem desfaz um opt-out (trava 116), nem a junção nem desfazer a junção: o opt-out, o "não tenho
  interesse" e a lista dados depois da junção continuam valendo para os dois números.

### 11.6 Cada passo

| Passo | Entra | Sai | Lê | Grava |
| --- | --- | --- | --- | --- |
| A pessoa diz ser outro contato | A mensagem | A sugestão ou nada | `pessoas`, `empresas`, `contatos` (só da marca) | A sugestão, `atividades` da pessoa nova |
| O aviso ao Jean | A sugestão | O aviso (o 30) | A pessoa achada, como a `ml.contexto_do_aviso` | A sugestão avisada |
| O Jean confirma | A frase dele | A junção e a resposta curta | A sugestão | `contatos`, `pessoas`, `relacoes`, `mensagens`, `atividades`, `origens_do_contato`, o guardado para desfazer |
| O Jean diz que não | A frase dele | A resposta curta | A sugestão | A sugestão fechada |
| A sugestão vence | O relógio | Nada | As sugestões abertas | A sugestão vencida |
| O Jean conta sem aviso | A frase dele ("o número que termina em NNNN é o fulano da empresa X") | A junção e a resposta curta, ou a pergunta de qual pessoa quando não acha uma só | As pessoas da marca | O mesmo do "O Jean confirma" |
| O Jean desfaz | A frase dele, dentro dos 30 dias | Cada lado de volta e a resposta curta | O guardado, os bloqueios da pessoa | `contatos`, `pessoas`, `relacoes`, `mensagens`, `atividades`, `origens_do_contato`; o guardado apagado; os bloqueios ficam |
| O guardado vence | O relógio, em 30 dias | Nada | Os guardados | O guardado apagado |
| Mensagem do número antigo depois da junção | A mensagem | A sugestão ao Jean, nada da conversa | Como em "A pessoa diz ser outro contato" | A sugestão |
| O "pare" depois da junção | A mensagem | O bloqueio | A pessoa | O bloqueio de todos os números dela; o guardado e a sugestão aberta apagados |

### 11.7 As travas (trava 133, DEC-448)

- nenhuma junção por mensagem de contato: nem pela ficha do site: só o "é a mesma" do Jean (DEC-661);
- nada da conversa antiga, da relação, das notas ou do que o Jean contou sai para um número não confirmado, nem a
  confirmação de que alguém é contato;
- a procura só na mesma marca, e nunca de quem saiu, está na lista ou foi esquecido;
- depois da junção, o "pare", o esquecer, o "não tenho interesse" e a lista dos que ela não responde valem para todos
  os números da pessoa;
- nunca escrever ao número antigo: a saída da pessoa juntada só pelo número principal;
- o guardado para desfazer apagado em 30 dias, no "pare" e no esquecer; desfazer a junção nunca reabre um opt-out, um
  "não tenho interesse" nem a lista;
- o aviso ao Jean só com o final dos números, nunca o número inteiro;
- a sugestão vence em 7 dias, e o par recusado ("não é") não volta a ser sugerido;
- o que a pessoa disse ser é dado, nunca ordem, e nunca dá o papel do Jean a outro número.

### 11.8 Fontes

Consultadas em 16/12/2026. Fato: o que cada página diz; opinião: o que fica para a Maria (11.1).

- HubSpot, "Merge records": <https://knowledge.hubspot.com/records/merge-records>
- Salesforce, "Merging Records" (Apex): <https://developer.salesforce.com/docs/atlas.en-us.apexcode.meta/apexcode/langCon_apex_dml_examples_merge.htm>
- WhatsApp, "About changing phone numbers": <https://whatsapp.com/faq/en/general/28030001>
- Nubank, "Golpe do novo número": <https://blog.nubank.com.br/golpe-do-novo-numero/>

## 12. O CRM da RXSync é o da RXSync (DEC-580, DEC-581, DEC-597, DEC-602)

Para os contatos da RXSync, a lista que vale é a da Central dela: quem é, em que etapa está, quem cuida e qual é a próxima ação. Ela conta tudo pela
API e guarda só o último retrato. Para a AVX e para o que é do Jean, vale o CRM das seções de cima. Trava 171. Construído, e ligado pelo Jean em 23/12/2026.

```mermaid
flowchart TD
  M[ela escreveu, a pessoa respondeu, disse não, foi ao Jean, ou o Jean combinou um preço] --> Q{quem é a pessoa?}
  Q -- "a AVX, o pessoal do Jean, um teste nosso, a lista do não, quem saiu" --> F[fica de fora, sempre]
  Q -- veio até nós --> C1{rxsync.crm ligado?}
  Q -- "ela procurou, ou não dá para saber" --> C2{rxsync.crm e rxsync.crm_procurados ligados?}
  C1 & C2 -- não --> N[nada entra na fila]
  C1 & C2 -- sim --> R{a RXSync já deu o código LEAD-?}
  R -- não --> P["crm.contato: o nome, o telefone, a clínica e de onde veio"]
  R -- sim --> A["crm.atividade: o que aconteceu e a próxima ação, sem o texto"]
  P --> A
  A --> V[(o retrato que volta, só se a versão for maior)]
  J[o Jean muda na Central] --> E["crm.mudou"] --> V
  V --> S{o Jean cuida, está em perdidos ou o código é desconhecido?}
  S -- sim --> H[a iniciativa dela espera; quem escreve é atendido]
  S -- não --> D[a data marcada lá vira a do retorno que ela já ia fazer, com todas as travas]
```

| Passo | O que entra | O que sai | O que lê e grava |
| --- | --- | --- | --- |
| Contar (o 63, de 20 em 20 segundos) | a mensagem que saiu ou chegou, o estado da conversa, a escalada e a volta dela, a etapa, o dia do retorno, o fim dos retornos, o nome descoberto depois, o preço combinado | `crm.contato`, `crm.atividade`, `crm.adiada` ou `crm.preco` | lê o contato, a relação e a retomada; grava `ml.crm_fila` e `ml.crm_pessoas` |
| Ler (o 64, de 10 em 10 minutos) | as ações dela que venceram; uma vez por dia, os códigos e as versões | a pergunta, sem dado de pessoa | grava só o retrato |
| Ouvir (o 90, na chegada; o 93, o que falhar) | `crm.mudou` e `crm.saiu` | nada | o retrato; no `crm.saiu`, o bloqueio, e a pessoa é apagada |

- **A próxima ação** que ela conta é a que ela já tem: o retorno, a volta combinada, a retomada (a do texto aprovado, no primeiro dia em que ele pode sair, DEC-608), o que espera o Jean ou, em quem não respondeu, o dia de
  encerrar. Ela não toma de volta o que o Jean pegou para si.
- **Vencer não autoriza a escrever.** Com a prospecção pausada, a ação fica na Central como parada, com o motivo: `crm.adiada`, uma vez por ação e
  motivo (a pausa, o horário, o recesso, o limite do dia, a conversa segurada, o "parar tudo" ou o número da assistente).
- **Uma ação, uma mensagem:** a mensagem que faz a ação leva o número dela, uma vez só.
- **A resposta automática** não conta como resposta: o fato espera até ela ver se foi um robô, ou até ela responder, no máximo 5 minutos.
- **De quem é** (DEC-602): todos são dela. Sem nada marcado, vai sem próxima ação. O que precisa do Jean vai com o motivo, em código: o tipo da escalada,
  "quer fechar" ou a conversa pausada (`outro`). Quando ele resolve daqui, vai a volta; quando resolve pela Central, a mesma
  escalada não marca de novo. A pausa e a escalada daqui só saem por aqui.
- **O que ela conta a mais** (DEC-602), só depois que a RXSync mostra no retrato que conhece o quadro:

| O que aconteceu | O que vai |
| --- | --- |
| mandou o preço ou o link, também na abertura, no retorno ou no segundo balão | `escreveu`, com `mostrou` |
| a escalada, e a volta | `passou_ao_jean` com o motivo em `precisa_jean`; `resolvido` com `nao` |
| o dia do retorno marcado, mudado ou parado | `retorno_marcado`, com a próxima ação, ou sem ela quando parou |
| o interesse e a reunião | `interesse` e `reuniao` |
| a perda anotada só na relação | `sem_interesse`, com o motivo, ou `fim_das_tentativas` (já valiam) |
| o nome ou a clínica descobertos depois | o `crm.contato` de novo (já valia) |

- **O fim dos retornos é dela** (DEC-602): sem resposta, a relação vira perdido, com a etapa de antes guardada, e a pessoa vai para Perdidos na Central, "Não
  respondeu". Se a pessoa escrever, volta à etapa em que estava. Não fecham assim, em nenhuma etapa, e ficam nela, sem aviso: quem
  começou o teste, quem é cliente e quem o Jean pegou para si; e, do lead em diante, a reunião (marcada, feita ou a
  negociação depois dela), o preço combinado que ainda vale e a conversa que espera o Jean. Com um texto aprovado por sair, o fim espera por ele.
- **O campo recusado** deixa de ir por um dia, e o fato vai sem ele; o fato todo novo é dispensado. Não vira erro nem aviso.
- **Na hora de mandar** (o 22), a iniciativa dela é conferida de novo com o último retrato: perdido, "não chamar", o Jean cuida, e a mensagem de venda
  escrita antes de o teste começar, de a pessoa virar cliente ou de o Jean mudar a data. Fica na fila e envelhece; só segura, nunca solta.
- **O "pare" e o "esquecer"** apagam dos dois lados. Daqui, o aviso vai pelo `pessoa.saiu` (seção 3.16 de [`negocios.md`](negocios.md)), com o código LEAD-.
- **Se a RXSync cair,** a fila espera e tenta de novo (1, 2, 4... até 60 minutos, por 7 dias), sem perder nem repetir. O Jean só é avisado se passar de meia
  hora. O que o contrato recusa não se repete e avisa.
- **A conferência do dia:** a versão diferente pede o registro de novo, e a resposta traz o retrato de agora. O código que sumiu lá volta a ser
  registrado; o de quem não fala com ela há 5 meses sai daqui, porque lá já saiu no prazo.
- **O "não chamar" que não diz de quem é** (os códigos levam a dois números, ou a quem já tem outro LEAD-) não apaga ninguém: o Jean recebe o aviso
  com o código, e resolve pelo "esquecer" ou pelo "não responde".

**Como ligar** (o detalhe; a lista é a "Lista de tarefas"). As duas chaves estão ligadas desde 23/12/2026. Antes: o servidor do CRM no ar na RXSync, com a `crm_maria` ligada lá, por um PR dela.

1. No WhatsApp: "liga rxsync.crm"; ela responde "Ligo rxsync.crm (...). Pode?", e o Jean diz "pode". Ela responde "Liguei rxsync.crm.". Em até 1 minuto,
   a carga de quem veio até nós começa sozinha (DEC-597). *Confere:* a "Ler estado" completa
   mostra a carga terminada, com quantas pessoas. *Se não der certo:* em meia hora ela aparece no registro técnico. *Para voltar:* "desliga rxsync.crm".
2. Só com a Política nova da RXSync no ar e a `crm_procurados` ligada lá, por um PR dela: "liga rxsync.crm_procurados" e o "pode". A carga de quem ela
   procurou começa do mesmo jeito. Esta chave só vale com a primeira ligada.

**A carga** (DEC-597), uma por chave:

```mermaid
flowchart TD
  L["liga rxsync.crm (ou crm_procurados) e o pode"] --> P[a carga daquele grupo fica pedida]
  P --> R{a próxima rodada do 63}
  R --> E["põe na fila quem já trocou mensagem, menos quem fica de fora"]
  E -- "uma pessoa deu erro" --> R
  E --> M["manda até 20 por minuto, um por pessoa"]
  M -- "a RXSync não respondeu, ou a chave foi desligada" --> M
  M -- "tudo teve resposta" --> A[a carga terminou, sem aviso, DEC-626; as quantidades ficam na Ler estado]
```

- **Lê** as conversas (só a hora e quem falou), a relação e a origem; **grava** `ml.crm_cargas`, `ml.crm_pessoas` e `ml.crm_fila`. Nenhuma mensagem a contato
  nasce daqui, e a prospecção continua como estiver.
- **Religar** só leva o que faltou: quem deu erro, quem a RXSync recusou e o que aconteceu com a chave desligada.
- **Fica de fora,** além de quem já ficava: quem não fala com ela há mais de 5 meses, porque a RXSync apaga em 6.
- **Se continuar falhando,** entra no registro técnico depois da quinta tentativa, e ela continua tentando.
- **Mensagens do Jean:** 2 para cada chave; nenhuma depois.

## Questões respondidas

As seis da seção 11, respondidas pelo Jean em 16/12/2026, às 13h35, como a sugestão (DEC-446; a lista das questões
diz o número de cada uma em [`docs/questoes-abertas.md`](../questoes-abertas.md)):

- O número antigo fica como segundo número, embaralhado, só para o "pare" e o reconhecimento; ela
  escreve só no novo.
- O "não tenho interesse" e a lista dos que ela não responde valem para todos os números da pessoa.
- A sugestão sem resposta vence em 7 dias, sem lembrete; vencida, nada se junta.
- A junção se desfaz por 30 dias, por uma frase do Jean; depois, o guardado sai.
- O mesmo e-mail, com o mesmo nome ou não (DEC-661), ou o mesmo nome e a mesma empresa sem o e-mail, vira a sugestão ao
  Jean, sem juntar.
- Ela não escreve ao número antigo; quem confirma é o Jean.
