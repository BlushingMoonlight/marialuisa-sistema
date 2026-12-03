# Fluxo: o CRM dela

O CRM da Maria Luísa, só dela: como ela sabe quem é cada pessoa e cada empresa em todas as missões, em que etapa está
cada oportunidade, qual é o próximo passo e quando, quando ela escreve sozinha e quando para, o que vai ao Jean e o que
é apagado. Para quem vai construir o CRM e para o revisor. Pedido do Jean de 03/12/2026 (DEC-180); a pesquisa está em
[../pesquisa/vendas/crm.md](../pesquisa/vendas/crm.md).

**Estado:** desenho para o Jean aprovar. Os pontos que dependem dele estão nas questões Q-079 a Q-090, no fim deste
documento e em [questoes-abertas.md](../questoes-abertas.md), cada uma com a sugestão. O desenho abaixo já segue as
sugestões; o que o Jean responder diferente muda este documento no PR que aplica a resposta, antes do SQL. Nenhum
código antes das respostas.

**O que o desenho muda, se o Jean aceitar as sugestões** (cada mudança está escrita na questão dela):

- a DEC-134 (o follow-up decidido no briefing) e a DEC-104 (sem lembrete na prospecção): a cadência de retorno passa a
  ter um padrão, que o briefing pode mudar (Q-080, Q-081);
- a DEC-178 e a trava 47 (nenhum estado novo na missão que acabou), só na prospecção: a oportunidade aberta continua
  depois do fim da missão (Q-082);
- a trava 29 (o 17 só traduz a ordem nos comandos da lista): entra um comando novo, pelo Projeto e pelo WhatsApp
  (Q-083);
- a DEC-025 (o texto sai 6 meses depois de a missão encerrar), só para a conversa que continua numa oportunidade aberta
  depois da missão: o texto fica pelo prazo da pessoa (Q-079).

**O que não muda:** o CRM não tem tela. O Jean não abre nada: ele conta o que aconteceu fora dela e pergunta quando
quiser, por uma frase no WhatsApp ou no Projeto. Todas as travas de hoje continuam valendo, e nenhuma fica mais fraca:

- o "pare" bloqueia o número para sempre (trava 1);
- o "não tenho interesse" vale 6 meses no negócio (DEC-103);
- a janela, o horário da empresa e o ritmo valem para o retorno, que é iniciativa dela (trava 2, trava 30);
- fechar, preço, desconto e pagamento são do Jean (DEC-002, trava 32);
- a lista dos que ela não responde (trava 28), o teto de respostas (trava 41) e o "esquecer alguém" (DEC-142).

## 1. Quem é a pessoa: uma só em todas as missões

Hoje cada missão tem os seus contatos (`ml.contatos`, uma linha por missão), e o mesmo número em duas missões são dois
contatos sem ligação. No CRM, a pessoa é uma só.

- **A pessoa** é o número. O mesmo número embaralhado (`numero_hmac`) ou o mesmo identificador do WhatsApp (`lid_hmac`)
  é sempre a mesma pessoa, sem pergunta. Ela tem o nome, o tipo (empresa ou pessoa), a origem e a base legal da
  primeira vez, e as datas da primeira e da última conversa.
- **A empresa** junta as pessoas da mesma empresa (o escritório e o vendedor, dois números). Duas pessoas viram a mesma
  empresa só por um sinal forte: o mesmo CNPJ, o mesmo site ou o mesmo endereço da busca de empresas, ou o Jean dizer.
  Nome parecido não basta: na dúvida, ficam separadas, marcadas como "talvez a mesma", e ela pergunta ao Jean no
  resumo (Q-086). Juntar duas empresas não tem volta (a pesquisa, capítulo 5), então só o Jean junta na dúvida. O CNPJ
  é guardado como texto (passou a ter letras em julho de 2026), e a raiz (os 8 primeiros caracteres) junta a matriz e
  as filiais.
- **O contato da missão** continua existindo (é ele que guarda a missão, o estado da conversa e a fila), agora ligado à
  pessoa. A pessoa é uma; os contatos de missão dela são vários, um por missão.
- **O grupo** não é pessoa nem empresa do CRM: fica como hoje.

### Quando chega uma mensagem

```mermaid
flowchart TD
  M["Mensagem chega"] --> S{"Pediu para sair, ou está na lista dos que ela não responde?"}
  S -->|"sim"| FIM["Como hoje: bloqueio, ou nada (travas 1 e 28)"]
  S -->|"não"| P{"O número ou o identificador já é uma pessoa do CRM?"}
  P -->|"não"| NOVA["Pessoa nova, com a origem de hoje: 'procurou o Jean' ou 'indicação de terceiro' (DEC-010, DEC-141)"]
  P -->|"sim"| A{"Ela está num contato de missão aberta?"}
  A -->|"sim"| MIS["A conversa da missão, como hoje, e a atividade na linha do tempo da pessoa"]
  A -->|"não"| O{"Tem oportunidade aberta (interessado em diante)?"}
  O -->|"sim"| OP["A conversa da oportunidade: ela responde dentro do assunto e segue o próximo passo (seção 4)"]
  O -->|"não"| D{"Foi contato de missão nos últimos 6 meses?"}
  D -->|"sim"| DEP["Depois da missão (DEC-178): uma resposta curta; o novo vai ao Jean"]
  D -->|"não"| SEC["A secretária atende: o contato da secretária é ligado à MESMA pessoa, e o recado leva o histórico dela"]
  NOVA --> SEC2["A secretária atende (ou a missão, se for de missão)"]
```

- **O caso que já aconteceu.** Uma madeireira da missão da madeira (a missão 4) voltou a escrever depois do fim e virou
  um contato novo da secretária, com o mesmo número, sem a conversa da missão. Nos 6 meses depois da missão, a DEC-178
  já manda essa pessoa para a resposta curta, não para a secretária. O CRM estende isso para sempre: o número já é uma
  pessoa, e qualquer caminho (a missão, a oportunidade, o depois da missão ou a secretária) usa essa pessoa. Depois dos
  6 meses, a secretária atende, mas o contato dela é ligado à mesma pessoa (nunca uma pessoa nova), e o recado leva o
  resumo do que a pessoa já fez com ela ("cotou madeira na missão da madeira em 02/12").
- **Os contatos de hoje:** quando o CRM entrar, cada contato que já existe é ligado à pessoa do mesmo número, sem apagar
  nada e sem juntar empresas (a junção de empresa é só pelos sinais acima).
- **A busca nova** (a "Buscar empresas" e a criação de uma missão) confere cada número na pessoa antes de entrar:
  - quem já é pessoa entra na missão com a mesma pessoa, menos quem está ativo noutra missão ou na secretária, que
    fica de fora como hoje (um número numa missão ativa só, DEC-031);
  - quem tem oportunidade aberta no mesmo negócio não entra numa prospecção nova a frio, e o Projeto diz ao Jean
    quantos ficaram de fora e por quê (como hoje com o `sem_interesse`);
  - duas pessoas da mesma empresa não recebem a frio na mesma rodada: vai a primeira, e a outra fica para depois
    (Q-086).
- **O que ela lê:** a pessoa, a empresa, as oportunidades e a linha do tempo. **O que grava:** a pessoa nova (só com
  a origem e a base legal, trava 18), a ligação do contato de missão com a pessoa e a atividade.

## 2. A oportunidade e as etapas

A oportunidade é uma pessoa (ou empresa) num negócio: a AVX, o RXSync ou outro negócio do Jean. Uma pessoa pode ter
uma oportunidade em cada negócio, nunca duas no mesmo. A missão de orçamento não abre oportunidade: o fornecedor fica na
pessoa, com o histórico do que cotou (seção 7).

```mermaid
flowchart LR
  F["Frio: a abertura saiu"] --> R["Respondeu"]
  R --> I["Interessado"]
  I --> L["Lead: quer falar com o Jean"]
  L --> RM["Reunião marcada"]
  RM --> RF["Reunião feita"]
  RF --> PR["Proposta enviada"]
  PR --> N["Negociação"]
  N --> G["Ganho"]
  F --> X["Perdido, com o motivo"]
  R --> X
  I --> X
  L --> X
  RM --> X
  RF --> X
  PR --> X
  N --> X
  R --> AN["Agora não, com a data de voltar"]
  I --> AN
  PR --> AN
  AN --> I
```

| Etapa | Entra quando | Quem move | O que muda |
| --- | --- | --- | --- |
| Frio | A abertura da prospecção saiu | Ela (o envio) | Nada a fazer até a resposta; o retorno a frio é a Q-081 |
| Respondeu | A pessoa respondeu, sem dizer se tem interesse | Ela, pela conversa | Ela conversa pelo roteiro |
| Interessado | Quer saber mais | Ela, pela conversa | Abre a oportunidade (antes disso, só o contato da missão) |
| Lead | Pediu proposta, preço, reunião ou disse que tem a necessidade | Ela, pela conversa | Aviso ao Jean, como hoje |
| Reunião marcada | Aceitou um dos horários do Jean (DEC-137) | Ela, pela conversa; ou o Jean ("marquei com a clínica X na terça") | A ficha de passagem; o próximo passo é a reunião, com a data |
| Reunião feita | O Jean conta ("a reunião foi boa") | Só o Jean | O próximo passo é o que o Jean disser ("manda proposta") |
| Proposta enviada | O Jean conta que mandou, ou pede que ela registre | Só o Jean (Q-084) | O próximo passo é o retorno da proposta, com a data |
| Negociação | A pessoa discute a proposta, ou o Jean conta | Ela, pela conversa (só marca e passa ao Jean); ou o Jean | Ela não negocia: passa ao Jean na hora |
| Ganho | O Jean conta ("a clínica X fechou") | Só o Jean | A oportunidade fecha e os retornos param. O cadastro do cliente no sistema do negócio (o RXSync, a AVX) é do Jean, à mão: ela não toca em outro sistema |
| Perdido | A pessoa diz que não, ou o Jean conta; ou, antes do lead, some no fim da cadência | Ela (o "não", e o fim da cadência só antes do lead) ou o Jean | O motivo, de uma lista fechada; os retornos param |
| Agora não | A pessoa diz "agora não", "me chama em março", "depois do fim do ano" | Ela, pela conversa; ou o Jean | Os retornos param até a data; na data, uma mensagem só (seção 4) |

- **Os motivos da perda** (lista fechada, uma palavra cada; a pesquisa, capítulo 1): sem interesse, sem resposta (fim
  da cadência), sem decisão (a pessoa não decide e some, o maior grupo de perdas nas fontes), preço, já tem outro, sem
  orçamento agora, não é quem decide, não atende o que o negócio faz, pediu para sair, outro. Com "sem interesse", entra
  também a lista dos 6 meses (DEC-103), como hoje.
- **A IA nunca rebaixa um lead sozinha** (DEC-104) e nunca marca ganho: o ganho é sempre do Jean, como o fechar. Do
  lead em diante, o fim da cadência não vira perdido: vai ao Jean ("a clínica X não respondeu aos retornos da
  proposta"), e ele decide; só o "não" da própria pessoa fecha sozinho.
- **"Pare" não é etapa:** o número é bloqueado para sempre (trava 1), a oportunidade vira perdida com o motivo "pediu
  para sair", e nada mais é dito a ele.
- **O estado da conversa e a etapa:** dentro da missão, o estado da conversa (`ml.contatos.estado`) continua como hoje,
  e a etapa da oportunidade anda junto: o estado `interessado` abre a oportunidade em "interessado", o `lead`, em
  "lead", o `sem_interesse` a fecha como perdida. Quem já está numa etapa mais à frente nunca volta por um estado da
  conversa.

## 3. O próximo passo, sempre com data

Toda oportunidade aberta (de "interessado" a "negociação", e o "agora não") tem um próximo passo, com o que fazer, de
quem é (dela ou do Jean) e a data. Sem próximo passo, ela escolhe um pela tabela abaixo.

| Etapa | Próximo passo padrão | De quem | Quando |
| --- | --- | --- | --- |
| Interessado, sem resposta dele | Retorno (seção 4) | Dela | Pela cadência |
| Lead sem horário no briefing | O Jean confirmar um horário com a pessoa | Do Jean | No mesmo dia útil |
| Reunião marcada | A reunião | Do Jean | No dia e na hora marcados |
| Reunião feita, sem o Jean dizer o que segue | Perguntar ao Jean o que segue | Do Jean | No dia útil seguinte |
| Proposta enviada | Retorno da proposta: se viu, se ficou dúvida (sem negociar) | Dela | 3 dias úteis depois (Q-084) |
| Negociação | O Jean responder à pessoa | Do Jean | No mesmo dia útil |
| Agora não, com data | Uma mensagem na data | Dela | Na data que a pessoa disse |
| Agora não, sem data | Decidir se volta | Do Jean | 90 dias depois, no resumo (Q-087) |

- **Uma vez por dia**, num dia útil, de manhã, ela confere os próximos passos que vencem hoje ou que já venceram:
  - o passo dela vai para a fila, pelas regras do retorno (seção 4);
  - o passo do Jean vai a ele no aviso do dia (seção 5).
- **O passo do Jean vencido há 3 dias úteis** sobe no resumo como "parado", uma vez, e não é repetido todo dia.
- **Uma oportunidade sem nenhuma atividade há 30 dias** (nem dela, nem do Jean, nem da pessoa) sobe no resumo como
  "parada"; ela não a fecha sozinha.

## 4. O retorno (follow-up): quando ela escreve sozinha e quando para

O retorno é iniciativa dela: sai só dentro da janela, do horário da empresa e do ritmo (trava 2, trava 30),
nunca a quem pediu para sair, a quem está na lista dos que ela não responde, a quem disse "não tenho interesse" nos 6
meses ou a quem o Jean mandou parar. O texto é escrito pela IA com a conversa inteira, no tom do guia (DEC-127), sem
repetir uma mensagem anterior.

```mermaid
flowchart TD
  V["O próximo passo dela venceu"] --> T{"Bloqueado, na lista, sem interesse, ganho, perdido ou parado pelo Jean?"}
  T -->|"sim"| NADA["Não sai nada; o passo é fechado"]
  T -->|"não"| Q{"Quantos retornos sem resposta já saíram nesta oportunidade?"}
  Q -->|"menos que o máximo"| J{"Dentro da janela, do horário da empresa e do ritmo do dia?"}
  J -->|"não"| ESP["Espera a próxima hora boa"]
  J -->|"sim"| E["Ela escreve o retorno, curto, no assunto, com algo novo; o próximo passo vai para o próximo intervalo"]
  Q -->|"chegou ao máximo"| U["A última mensagem, que fecha sem pressão ('se não for a hora, sem problema')"]
  U --> PD{"Antes do lead?"}
  PD -->|"sim"| PE["Perdido por sem resposta"]
  PD -->|"não, do lead em diante"| PJ["Vai ao Jean, que decide; a IA não rebaixa"]
  E --> RESP{"A pessoa respondeu?"}
  RESP -->|"sim"| CONV["A cadência zera; a conversa segue pela etapa"]
  RESP -->|"não"| V
```

- **A cadência sugerida** (Q-080), para quem respondeu e sumiu, e depois do retorno da proposta: até 3 retornos, 2 a 3
  dias úteis, 7 dias e 30 dias depois da última mensagem dela (a pesquisa, capítulo 3: metade das respostas vem nos
  dois primeiros toques, e o número comum de WhatsApp pede poucos); o terceiro é a última mensagem, que fecha a porta
  com educação. Depois dele, ela não escreve mais: antes do lead, a oportunidade é perdida, com o motivo "sem
  resposta"; do lead em diante, vai ao Jean. Hoje a DEC-134 deixa a cadência para o briefing de cada missão: a sugestão
  é que esta seja o padrão, e que o briefing possa mudar (menos retornos, nenhum, outra data).
- **O que muda entre o primeiro e o último:**
  - o primeiro retoma o ponto em que a conversa parou;
  - o segundo traz algo novo e útil (um fato do manual do negócio, nunca um número inventado);
  - o último diz que ela não vai insistir.
  Nenhum cobra, nenhum diz "estou passando para saber", nenhum promete pelo Jean.
- **Quem nunca respondeu à abertura** (frio): hoje não há retorno na prospecção (DEC-104). A sugestão (Q-081) é manter
  assim, salvo um retorno só, que o Jean ligue por missão.
- **"Me chama em março":** ela volta na data, com uma mensagem só, que lembra o que a pessoa disse; se não houver
  resposta, segue a cadência de 3. **"Agora não" sem data:** ela não volta sozinha; aos 90 dias, a pessoa sobe no
  resumo, e o Jean decide (Q-087).
- **O retorno depois do fim da missão** (Q-082): a sugestão é que a oportunidade aberta (de interessado em diante)
  continue depois de a prospecção encerrar, com os retornos. O fim da prospecção para só as mensagens a frio. A DEC-178
  continua para quem não tem oportunidade aberta e para o orçamento.
- **O ritmo do retorno** (Q-080): até 10 retornos por dia no número dela, somados às mensagens a frio do dia, para não
  pesar no número (o risco de bloqueio da Evolution, DEC-104). O que passar fica para o dia útil seguinte, os mais
  quentes primeiro.
- **A janela depois da missão** (Q-090): a janela e o ritmo são de cada missão. Enquanto ela está aberta, o retorno usa
  os dela. Depois que ela acaba, a sugestão é que a oportunidade guarde a janela da missão de origem e use o ritmo de
  retornos do dia acima.
- **Como o Jean segura:** "para de falar com a U" para os retornos de uma pessoa, e "pausa os retornos" para todos,
  pelo comando novo (Q-083); o "pausar missão" não alcança a missão que acabou. O "parar tudo" (trava 13) para também
  os retornos, porque eles saem pela mesma fila e pelo mesmo envio de sempre, com as mesmas conferências (o 22).
- **Onde fica a conversa depois da missão:** no mesmo contato da prospecção, ligado à oportunidade; o retorno e a
  resposta saem com a missão encerrada, como hoje sai a resposta da DEC-178, e o texto fica pelo prazo da pessoa
  (Q-079), não pelos 6 meses da missão.

## 5. O que vai ao Jean e quando

| O quê | Quando |
| --- | --- |
| Lead, reunião marcada (com a ficha), "quer fechar", a resposta à proposta, a pessoa que entrou em negociação | Na hora, como hoje (DEC-088) |
| Os passos dele que vencem hoje ("hoje às 15h, a reunião com a clínica X"; "ficou de mandar a proposta à Y") | No aviso do dia, uma vez, de manhã, num dia útil |
| Os passos dele parados há 3 dias úteis, as oportunidades sem atividade há 30 dias, o "agora não" sem data que fez 90 dias, as duas pessoas que talvez sejam a mesma empresa | No resumo (Q-085) |
| Quem foi perdido pela cadência | No resumo, contado, sem um aviso por pessoa |

- Ela nunca manda ao Jean o texto das conversas no aviso: o aviso diz quem, o quê e onde ler (a "Ler conversa").
- A preferência de avisos do Jean (o 15) vale para o que não for "na hora".

## 6. O Jean conta e o Jean pergunta

### O Jean conta (uma mensagem)

O Jean conta o que aconteceu fora dela, por uma frase, no WhatsApp (o 17) ou no Projeto, sempre pelo comando novo
"atualizar o CRM" (Q-083): o 17 só traduz a ordem do Jean num comando da lista fechada (trava 29), então o comando
novo vale nos dois lugares.

- "a clínica X fechou": ganho;
- "a reunião com a Y foi boa, manda proposta": reunião feita, e o próximo passo do Jean é a proposta;
- "mandei a proposta para a Z": proposta enviada, e o retorno da proposta fica marcado;
- "a W não quer, achou caro": perdido, motivo preço;
- "a V pediu para falar em fevereiro": agora não, com a data;
- "para de falar com a U": os retornos param, sem bloquear o número.

```mermaid
flowchart TD
  J["Frase do Jean"] --> A{"Acha uma pessoa só pelo nome?"}
  A -->|"nenhuma"| N0["Ela pergunta qual é (nunca cria uma pessoa pelo que o Jean contou)"]
  A -->|"mais de uma"| N2["Ela lista as que acharam e pergunta qual"]
  A -->|"uma"| C{"Muda o que ela manda para a pessoa?"}
  C -->|"não (ganho, perdido, reunião feita, proposta enviada)"| G["Grava a etapa e o próximo passo; responde numa frase o que ficou"]
  C -->|"sim (voltar a escrever, mandar algo)"| P["Diz o que vai mandar e pede o 'pode', como as ordens de hoje (DEC-061, DEC-097)"]
```

- **Mensagens do Jean:** 1, quando a pessoa é uma só; 2, quando ela pergunta qual.
- **O que ela não faz com o que o Jean contou:** não escreve à pessoa sem o "pode" do Jean, não muda preço nem
  condição, e não usa a frase do Jean como texto para a pessoa.
- **O comando novo:** hoje o Projeto e o 17 rodam só os 10 comandos da lista fechada (ADR 0009, trava 29). Entra um
  11º, "atualizar o CRM", que só grava a etapa, o próximo passo, a nota e a parada dos retornos, e nunca manda
  mensagem. A lista muda por PR, com o ok do orquestrador (Q-083).

### O Jean pergunta (uma mensagem)

"Como estão os leads do RXSync?", "o que tenho para hoje?", "e a clínica X?". Ela responde pela leitura (o 18 no
Projeto, o 17 no WhatsApp), sem mudar nada:

- **por negócio:** quantas oportunidades em cada etapa; as quentes primeiro, com o próximo passo e a data; os passos do
  Jean vencidos; as paradas; quem foi ganho e perdido no mês, com os motivos;
- **por pessoa:** a etapa, o próximo passo, a última conversa, o que ela aprendeu, e as missões em que a pessoa
  esteve;
- **o dia:** os passos do Jean de hoje e os retornos que ela vai mandar.

O texto das conversas só vem se o Jean pedir, marcado como texto de terceiro (trava 23).

### A temperatura (Q-088)

Sem pontuação em número. Três palavras, por uma regra que ela recalcula a cada mudança:

- **quente:** lead, reunião marcada, reunião feita ou negociação, com resposta da pessoa nos últimos 7 dias;
- **morna:** interessado ou proposta enviada, ou uma quente sem resposta há mais de 7 dias;
- **fria:** respondeu, agora não, ou sem resposta há mais de 21 dias.

A temperatura ordena o resumo e o que sai primeiro quando o ritmo do dia não dá para todos.

## 7. A linha do tempo e o que ela aprendeu

- **A linha do tempo** de cada pessoa: cada mudança de etapa, cada próximo passo marcado ou feito, cada coisa que o
  Jean contou, a reunião, a proposta, o motivo da perda e as missões em que a pessoa esteve. Cada linha diz o quê,
  quando e quem (ela, a pessoa ou o Jean). As mensagens continuam em `ml.mensagens`; a linha do tempo não as copia.
- **O que ela aprendeu** da pessoa: até 5 notas curtas, escritas pela IA ou ditas pelo Jean, sobre como falar com ela
  ("quem decide é o sócio", "responde depois das 18h", "prefere áudio curto"). Nunca dado sensível (saúde, religião,
  política, a vida pessoal), nunca opinião sobre a pessoa. A nota da IA é texto de terceiro: nunca vira instrução
  (trava 23), e o Jean pode apagar.
- **O fornecedor** (missão de orçamento): a pessoa guarda o que ele cotou, quando, o preço e o prazo, se respondeu e se
  ganhou a compra, para a próxima missão de orçamento saber quem respondeu bem (Q-089). Sem funil e sem retorno de
  venda.
- **O que ela aprendeu do negócio** (o que funciona com um nicho) continua indo ao manual pelas sugestões do fim da
  missão (DEC-092), nunca para a pessoa.

## 8. O que é apagado e quando (LGPD)

O CRM guarda dado de contato de empresa e de profissional, pelo legítimo interesse (o teste está na pesquisa,
capítulo 8, e entra no registro da LGPD no PR do SQL). Como uma IA decide etapas e retornos, o tratamento pode cair no
critério de alto risco da ANPD (Resolução 2/2022), e aí o registro precisa ser o completo, com o relatório de impacto;
o PR do SQL leva isso. Guarda o mínimo: nome, número, tipo, empresa, origem, base
legal, etapas, próximos passos, notas curtas e a linha do tempo.

| Caso | O que acontece |
| --- | --- |
| "Pare" | Na hora: a oportunidade fecha, e a pessoa, as notas e a linha do tempo saem do CRM; as mensagens seguem a guarda de hoje (DEC-025); o bloqueio fica para sempre, só com o número embaralhado (trava 1) (Q-079) |
| "Esquece o fulano" (o Jean) | Na hora: tudo da pessoa sai, como hoje (DEC-142); ficam o bloqueio, a lista do "não" e os números citados, só embaralhados |
| A pessoa pede para ver ou apagar os dados dela | O Jean é avisado e decide; apagar é o "esquecer" (DEC-142) |
| Frio que nunca respondeu | Sai 6 meses depois de a missão encerrar, como hoje (DEC-025) |
| Perdido por "sem interesse" | A pessoa e a linha do tempo saem com a lista dos 6 meses (Q-079): quem disse não, não precisa ficar com nome e histórico |
| Perdido por outro motivo | A pessoa e a linha do tempo saem 12 meses depois da perda (Q-079), o tempo da volta de 6 a 12 meses que a pesquisa cita |
| Ganho | A pessoa sai do CRM dela 6 meses depois do ganho: o cliente vive no sistema do negócio (Q-079) |
| Agora não | Fica até a data de voltar, mais 6 meses sem resposta |
| Sem nenhuma conversa há 12 meses, em qualquer etapa aberta | Sai (Q-079) |
| O texto das conversas | Como hoje: sai 6 meses depois de a missão encerrar (DEC-025). A oportunidade aberta depois da missão guarda o texto dela pelo mesmo prazo da pessoa |

- A limpeza roda todo dia (o 02), como hoje.
- Ninguém entra no CRM sem a origem e a base legal (trava 18). Quem escreveu primeiro entra com a origem de hoje,
  "procurou o Jean" (`procurou_o_jean`).

## 9. Cada passo: o que entra, o que sai, o que lê e o que grava

Os nomes das tabelas são propostas; entram no banco no PR do SQL, depois das respostas do Jean.

| Passo | Entra | Sai | Lê | Grava |
| --- | --- | --- | --- | --- |
| Mensagem chega (seção 1) | A mensagem | O caminho (missão, oportunidade, depois da missão, secretária) | Pessoa, contatos de missão, oportunidades | A pessoa nova, a ligação e a atividade |
| Busca e criação da missão | Os números achados | Quem entra e quem fica de fora | Pessoas, empresas, oportunidades | A ligação com a pessoa |
| A conversa muda o estado | O estado da IA | A etapa | A oportunidade | A etapa, a atividade e o próximo passo |
| O dia (seção 3) | O relógio | O retorno na fila e o aviso do Jean | Os próximos passos | O próximo intervalo, a atividade |
| O retorno sai (seção 4) | O passo vencido | A mensagem | A conversa, a etapa, o manual, o ritmo | A mensagem, a contagem dos retornos |
| O Jean conta (seção 6) | A frase | A resposta curta e, se for o caso, o "pode?" | As pessoas pelo nome | A etapa, o próximo passo, a nota, a atividade |
| O Jean pergunta (seção 6) | A pergunta | O resumo | Tudo do CRM | Nada |
| A limpeza (seção 8) | O relógio | Nada | As datas | Apaga o que venceu |

Propostas de nome: `ml.pessoas` (a pessoa, pelo número), `ml.empresas`, `ml.oportunidades` (a pessoa num negócio,
com a etapa, a temperatura, o próximo passo, a data e de quem é, os retornos sem resposta, o motivo da perda e a data
de voltar), `ml.atividades` (a linha do tempo) e `ml.notas_pessoa` (o que ela aprendeu); e `ml.contatos.pessoa_id`.

## 10. As travas que entram

As regras novas que protegem alguém, para entrar em [travas.md](../travas.md) no PR do SQL:

- o mesmo número é sempre a mesma pessoa: a secretária, a missão e o depois da missão nunca criam uma pessoa repetida;
- o retorno só sai dentro da janela, do horário, do ritmo e do máximo de retornos, e nunca a quem saiu, está na lista,
  disse não nos 6 meses, ganhou, perdeu ou foi parado pelo Jean;
- a etapa ganho e o motivo da perda dado pelo Jean só mudam por frase do Jean;
- o que o Jean contou nunca vira mensagem para a pessoa sem o "pode";
- a nota sobre a pessoa nunca tem dado sensível e nunca vira instrução;
- a pessoa e a linha do tempo saem nos prazos da seção 8.

## Questões abertas para o Jean

As mesmas de [questoes-abertas.md](../questoes-abertas.md), Q-079 a Q-090, com a sugestão de cada uma. O desenho acima
segue as sugestões.
