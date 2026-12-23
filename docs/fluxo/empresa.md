# Fluxo: a empresa de agentes

O fluxo da Maria Luísa como uma empresa de agentes (DEC-204 a DEC-220): quem faz o quê, o que cada papel lê e
entrega, o que o n8n confere, o que vai ao Jean e em que ordem tudo é construído. Sem visual: dados, conexões e
mensagens do Jean. Para quem mexe numa parte dela e para o revisor de cada PR.

**Estado em 14/12/2026:** tudo daqui está construído (a ordem da seção 11, do PR 2 ao 10, e a DEC-418), e a empresa
ainda não trabalhou, porque nenhuma cerca foi aprovada pelo Jean. Pela DEC-418, ela trabalha sozinha nos dias úteis, só
para a RXSync, com clínicas e consultórios: sem o teste de legítimo interesse, no máximo 15 abordagens novas por dia
(5 de manhã, 5 à tarde e 5 no fim da tarde) e cada nicho só com a abertura testada dele (seções 2, 3 e 8). Os workflows 70 a 86 estão no n8n e ativos, e cada parte da
empresa confere a cerca antes de agir: sem a cerca ligada, nada da empresa sai (trava 60). Enquanto isso, vale o de
sempre: o briefing por missão (DEC-004), o "aprova o lote" (DEC-003) e as missões de `prospeccao.md`, `secretaria.md`
e `orcamento.md`. Desde a DEC-461, a cerca aceita também a frente da AVX, só com o `avx.prospeccao` ligado (construído
e desligado; o Jean liga pelo "mudar um touch point"), com a parte da AVX na verba (30% ao nascer) e a Diretora sem
frente da AVX ([`prospeccao-avx.md`](prospeccao-avx.md), parte 1 da seção 13; travas 138 e 139). Até o Jean ligar, a
AVX fica só com o site, como desde a DEC-331.

O que existe, workflow por workflow:

| Workflow | O que faz | Quando roda | O que o segura hoje |
| --- | --- | --- | --- |
| 70 - Pesquisar leads | a busca da frente e a ficha do lead (seção 3; DEC-240, DEC-325) | chamado pelo 78 | só roda pela frente do plano, com a cerca ligada |
| 71 - Ler as pesquisas | lê o Batch da Pesquisadora e grava a ficha (DEC-240) | de 15 em 15 minutos | sem pesquisa pedida, nada a ler |
| 72 - Supervisionar | a Supervisora, nas exceções da conversa (seção 6; DEC-241) | chamado pelo 21 | vale só nas missões da empresa |
| 73 - Liberar contato | tira da pausa um contato escalado (seção 6; DEC-227, DEC-241) | pelo Projeto e pelo 17 | roda hoje: libera também as escaladas "pergunta" e "retida" fora da empresa (DEC-259, DEC-400) |
| 74 - Bora trabalhar | grava a cerca: ligar, pausar, retomar, retomar uma frente, mudar a verba e a meta (seção 2; DEC-242) | pelo Projeto, com a aprovação do Jean no app | nenhuma cerca aprovada até 14/12/2026 |
| 75 - Avisar os freios | avisa o Jean da frente freada (seção 7; DEC-242) | de minuto em minuto | sem frente, nada freia |
| 76 - Diretora | o plano da semana (seção 8; DEC-243, DEC-304, DEC-305) | de hora em hora | sem a cerca ligada, não pede plano (`cerca_nao_ligada`) |
| 77 - Decidir o plano | o "veta o plano N" (seção 8; DEC-305) | pelo Projeto | sem plano, nada a vetar |
| 78 - Trabalho do dia | a pesquisa (pelo 70), o lote do dia e o relatório de cada frente (seção 8; DEC-243) | de 15 em 15 minutos | sem a cerca ligada, nenhuma frente (`cerca_nao_ligada`) |
| 79 - Trocar modelo | anota a troca ou o "só testar" de um papel (seção 9; DEC-244, DEC-303) | pelo Projeto | não depende da cerca |
| 80 - Testar o modelo | roda o conjunto de testes do papel e muda a tabela de modelos só com todos os casos certos (seção 9; DEC-244) | de 5 em 5 minutos | só com uma troca pedida |
| 81 - Mudar touch point | liga, desliga e mostra os touch points (DEC-256) | pelo Projeto | não depende da cerca |
| 82 - Trocar o número | o número novo na instância de sempre (DEC-261, DEC-307) | pelo Projeto | o `geral.trocar_numero`, desligado até precisar |
| 83 - Analista | a conta da noite, a análise e a volta atrás (seção 9; DEC-280) | de hora em hora | sem a cerca ligada, não pede análise (a conta da noite roda e não manda nada) |
| 84 - Painel de TV | a leitura do painel, só totais ([`painel.md`](painel.md); DEC-282, DEC-298) | pela página do painel | o `geral.painel`, construído na DEC-298 e ligado pelo Jean em 06/12 |
| 85 - Melhorias | os pedidos de melhoria dela, só como Issue ou comentário (DEC-294, DEC-382) | todo dia, às 7h | o `geral.melhorias`, ligado pelo Jean em 11/12 (DEC-382) |
| 86 - Sondar o mercado | mede as cidades que a Diretora pediu, só os totais (seção 8; DEC-304) | de 30 em 30 minutos | sem a cerca ligada, nada a sondar |

## 1. As camadas e a regra de ouro

```mermaid
flowchart TB
  J["Conselho: o Jean<br/>verba, meta e veto"]
  P["Projeto: a única porta do Jean"]
  D["Direção: a Diretora (IA)<br/>o plano da semana"]
  G["Gerência: as regras do n8n<br/>e a Supervisora (IA), nas exceções"]
  subgraph O["Operação"]
    PE["Pesquisadora (IA)<br/>a ficha do lead"]
    M["Maria (IA)<br/>a única que fala com fora"]
    R["Revisora (código e IA)<br/>o veredito de cada mensagem"]
    A["Analista (IA)<br/>a causa e a mudança"]
  end
  F["Contatos no WhatsApp"]
  J <--> P
  P <--> M
  D -->|plano em JSON| G
  G -->|lote, ficha, veredito| M
  PE -->|ficha| G
  M -->|rascunho| R
  R -->|veredito| G
  G -->|só o que passou| F
  F --> G
  A -->|proposta| G
```

**A regra de ouro:** cada papel se define pelo que **não pode** fazer.

| Papel | Entrega | Nunca |
| --- | --- | --- |
| Diretora | o plano da semana em JSON | manda mensagem, grava no CRM, lê conversa |
| Supervisora | uma de 3 saídas fixas: resolver, pausar, escalar | manda mensagem, muda a cerca |
| Pesquisadora | a ficha do lead | fala com o lead, busca fora das fontes da DEC-216 |
| Maria | o rascunho da mensagem e a conversa com o Jean | manda sem a Revisora, sai da cerca |
| Revisora | sim ou não por regra | escreve a mensagem final |
| Analista | uma mudança por vez, testada | mexe no manual, na régua ou nas travas |
| n8n | executa | executa o que a cerca não permite |

Só o Jean muda a régua (o que está travado, seção 10). Os limites fixos do `CLAUDE.md` valem para todos os papéis.

## 2. A cerca do "bora trabalhar" (DEC-210)

O que a cerca guarda, numa linha só do banco, aprovada pelo Jean:

| Campo | O que é |
| --- | --- |
| região, ou nichos e cidades | onde buscar: a região ("Brasil" ou um estado, DEC-304), em que a Diretora escolhe as cidades e os nichos, ou as frentes que o Jean der (o nicho da lista ou o de um roteiro aprovado da RXSync ou da AVX, sempre do negócio da frente; sem o teste de legítimo interesse desde a DEC-418); a frente da AVX só nas cidades que o Jean der e só com o `avx.prospeccao` ligado (DEC-461, trava 138) |
| verba do mês e teto do dia | dentro dos R$ 600 e dos R$ 40 por dia (DEC-343) |
| a parte da AVX na verba | a parte da AVX na verba do mês e no teto do dia (30% ao nascer; a RXSync com o resto, ou com tudo quando a cerca não tem a AVX); só o Jean muda, no "bora trabalhar" ou no "mudar verba e meta"; a frente cujo negócio gastou a parte dele para o trabalho novo, e o outro segue (DEC-461, trava 139) |
| janela | a hora de falar, junto com o horário do contato (DEC-026); sem a do Jean, a padrão (DEC-263) |
| aberturas | não vêm mais na cerca (DEC-418): cada nicho usa a abertura testada dele, a do roteiro que o Jean aprovou (seção 3) |
| freios | os da DEC-211 |
| o que a Analista pode mudar | a escolha entre a A e a B da abertura testada do nicho e a pausa do trabalho novo de uma frente (até 14 dias, DEC-280, DEC-418) |
| a cota de abordagens | fixa, não muda pela cerca: 15 abordagens novas por dia, 5 por horário, só de segunda a sexta (DEC-418, trava 126) |

Mensagens do Jean: 1 para pedir ("bora trabalhar"), 1 para aprovar a cerca que o Projeto montou. Duas mensagens. O
"bora trabalhar" começa pelo Projeto: o comando 74 só entra pelo Projeto, na lista fechada, com a aprovação a cada
uso (ADR 0009); o WhatsApp do Jean não grava a cerca.

```mermaid
flowchart TD
  A["Jean no Projeto: bora trabalhar"] --> B["Projeto monta a cerca<br/>e mostra ao Jean"]
  B --> C{"Jean aprova?"}
  C -->|não| B
  C -->|sim| D["Comando: gravar a cerca<br/>(lista fechada, ADR 0009)"]
  D --> E["Cerca ligada"]
  E --> F["Todo dia, na janela"]
  F --> G["1. responder quem escreveu fora do horário"]
  G --> H["2. os retornos vencidos"]
  H --> I["3. o lote novo: até 5 abordagens por horário"]
  I --> K["4. o relatório"]
  E --> L{"Jean pausa ou para tudo?"}
  L -->|"pausa a cerca"| M["Cerca pausada:<br/>nada novo sai,<br/>quem escreve é respondido"]
  L -->|"para tudo"| N["Nada sai,<br/>nem a resposta"]
```

Sem a cerca aprovada, nenhuma mensagem sai. Fora do "bora trabalhar", tudo fica como hoje (DEC-003, DEC-004).

Como entrou (DEC-242): a cerca é a `ml.cerca`, gravada só pelo comando 74 (ligar, pausar, retomar, retomar uma frente
e mudar a verba e a meta), com a aprovação do Jean no app. A missão da empresa só anda com a cerca ligada e a frente
dela ativa; senão, fica pausada (menos com a cerca pausada pelo Jean, em que ela só responde, DEC-518, abaixo). O
"parar tudo" pausa a cerca. A cerca, as frentes e os freios aparecem na "Ler
estado". Desde a DEC-331, a cerca recusava a frente da AVX (`avx_so_site`), as frentes da AVX ficaram "fora" e as
aberturas da AVX saíram dela. Desde a DEC-461 (`sql/222`), a recusa é a `avx_prospeccao_desligada`: a frente da AVX
entra com o `avx.prospeccao` ligado, e o nicho novo de um roteiro da AVX entra na lista com o negócio dele.

**A cerca pausada pelo Jean só responde (DEC-518, trava 153).** Pausar o "bora trabalhar" para o que é iniciativa dela, e
não o atendimento:

| Com a cerca pausada pelo Jean | O que acontece |
| --- | --- |
| O lote novo, a sondagem | não abre |
| A abertura que ainda não saiu | espera na fila; volta com o "retomar" |
| O retorno, o lembrete, a retomada, a mensagem pedida | não é escrito; o que já estava na fila espera e, na volta, é escrito de novo |
| A resposta a quem escreve (no WhatsApp ou no chat do site), a resposta fixa e o recado do Jean | saem na hora, com as conferências e o teto de verba de sempre |
| O contato segurado ou pausado, quem saiu | nada sai; se escrever, o Jean é avisado (quem saiu, não) |

Continuam parando também a resposta: o "parar tudo" (e a cerca que ele pausou, até o "retomar"), o número fora do ar, a
missão pausada à mão, a frente freada, a frente fora da cerca e o `avx.prospeccao` desligado. Quem escreve nesses casos
vira aviso ao Jean, pelo 93 e pelo 30, também na empresa. A missão fica `em_andamento` com `pausada_pela = 'cerca'`, e a
`ml.reservar_envio`, a última conferência antes de mandar, só deixa passar a resposta (a `ml.responde_a_quem_escreveu`) e
o recado. Na volta, nada sai em dobro: a abertura de quem já conversou com ela na pausa é descartada (`ja_em_conversa`), e
o contato segurado continua segurado.

| Passo | Lê | Grava |
| --- | --- | --- |
| Pausar ou retomar (o 74, a `ml.ajustar_missoes_da_empresa`) | `cerca`, `frentes`, `estado_geral`, `touch_points` | `missoes.estado`, `pausada_pela` e `retomada_em` |
| A fila e a saída (o 22) | `missoes.pausada_pela`, `cerca`, `mensagens` | nada na que espera (`cerca_pausada`); `ja_em_conversa` na abertura de quem já conversa |

Como mudou (DEC-418): a cerca não pede mais o teste de legítimo interesse do nicho nem as aberturas. O nicho de uma
frente é o da lista dos nichos (a `ml.testes_li`, com o teste opcional) ou, novo, o de um roteiro da RXSync que o Jean
aprovou (`ml.roteiros`, pela chave do nicho: "Psicólogas" vira `psicologas`); sem nenhum dos dois, a cerca recusa
(`nicho_sem_abertura`, com os nichos recusados, como o Jean escreveu, em `nichos`, para o Projeto dizer quais, DEC-445), e a cerca inteira não liga. O nicho novo entra na lista ligado ao roteiro dele. O nicho da lista pode
apontar para um roteiro de outro nome (`roteiro_nicho`): "dentistas" usa o roteiro "clínicas odontológicas" e
"psicólogas", o "profissionais de saúde que atendem sozinhos", os das prospecções de 14/12/2026 (DEC-442, `sql/206`). A resposta do "ligar" traz os nichos da
cerca ainda sem abertura testada, para o Projeto mostrar ao Jean: esses não recebem abordagem até a abertura sair numa
prospecção. Continuam como estavam: o opt-out na hora e para sempre, o registro da origem de cada contato, o teto de
gasto e as outras travas.

**A cota de abordagens novas (DEC-418, trava 126).** A abordagem é a primeira mensagem da empresa a um contato novo.

| Horário (Brasília, de segunda a sexta) | Abordagens |
| --- | --- |
| de manhã, das 8h às 12h | até 5 |
| à tarde, das 12h às 16h | até 5 |
| no fim da tarde, das 16h às 19h | até 5 |

- Os horários partem em 3 a janela da empresa: sem a janela do Jean, a cerca grava a padrão (DEC-263) só nos dias
  úteis, das 8h às 19h, sem o sábado (a menor mudança: as faixas da janela já existiam). No sábado e no domingo,
  nenhuma abordagem nova; a janela do Jean mais curta corta junto (vale a mais estreita). O feriado nacional não é
  dia útil (DEC-501): os fixos (1º/1, 21/4, 1º/5, 7/9, 12/10, 2/11, 15/11, 20/11 e 25/12) e a Sexta-feira da Paixão,
  calculada pela Páscoa (`ml.feriado_nacional`); nele, nenhuma abordagem nova sai, nenhuma cabe no dia e nenhuma frente
  pesquisa nem abre o lote. A segunda e a terça de Carnaval e o Corpus Christi, ponto facultativo, contam como feriado
  também, pela mesma conta da Páscoa (a resposta do Jean de 21/12/2026, DEC-505); a quarta-feira de Cinzas é dia útil.
- O banco confere antes de cada primeira mensagem: a `ml.liberar_envio` segura a que não tem cota no horário
  (`cota_do_horario`, e ela vai ao fim da fila sem prender as outras), e a `ml.reservar_envio` conta na hora de sair
  (`ml.contar_abordagem`, com uma trava para dois envios ao mesmo tempo); a mesma mensagem conta uma vez. A primeira
  mensagem fora da cota sai no próximo horário com cota; a sobra de um horário não passa para o seguinte.
- As 5 do horário vão por vez entre as frentes que têm primeira mensagem esperando (DEC-423): uma frente só pega mais
  uma quando nenhuma outra que espera tem menos do que ela no horário (`ml.vez_da_frente`, nas duas conferências acima).
  Com duas frentes, 3 e 2; com uma só, as 5.
- A frente da vez que não consegue mandar perde a vez no mesmo horário (DEC-429, trava 131): a mensagem que a fila
  tentou neste horário e que parou por outro motivo (o horário de atendimento do contato, a janela da missão) não conta
  como esperando; conta a que a fila ainda não tentou no horário e a que parou só na cota ou na vez (a marca
  `cota_esperou_em`). A outra frente usa o horário; o limite de 5 e 15 não muda. Também não contam como esperando as
  duas esperas curtas (DEC-431): a que espera o ritmo da prospecção (o intervalo ou o limite do dia da missão, que a
  fila não marca) e a que a fila não leu numa rodada anterior do mesmo horário (a rodada acabou antes dela). Na mesma
  rodada, a que ainda não foi lida conta, como antes.
- A frente cujo nicho não tem abertura testada não é pesquisada nem abre lote (`ml.frentes_do_dia`): nada se gasta nem
  se grava à toa.
- O lote do dia não põe na fila mais do que ainda cabe no dia (15 menos as que saíram, menos as que já esperam).
- As respostas, os retornos e os recados não entram na conta: as conversas com quem já recebeu seguem normais.

| Entra | Sai | Lê | Grava |
| --- | --- | --- | --- |
| a primeira mensagem da empresa, na hora de sair (22) | sai ou espera | `ml.abordagens` (as do horário) | `ml.abordagens` (a mensagem, o dia e o horário; sem texto nem contato) |
| o lote do dia (78) | até o que cabe hoje | `ml.abordagens`, a fila | a fila |

## 3. O lead: da busca à primeira mensagem

```mermaid
flowchart TD
  A["Frente do plano: nicho e cidade"] --> B["Busca no Google Maps (07)"]
  B --> C{"Código confere:<br/>já no CRM?<br/>número comercial?"}
  C -->|não passa| X["Descartado, sem pesquisa"]
  C -->|passa| D["Pesquisadora (Batch):<br/>até 3 buscas, cache por nicho e cidade"]
  D --> E["Ficha: até 10 fatos,<br/>cada um com link, trecho e data"]
  E --> F["Registro do art. 37:<br/>origem, data e base legal"]
  F --> G0{"O nicho tem abertura testada?"}
  G0 -->|não| Z["Nenhuma abordagem"]
  G0 -->|sim| G["A abertura do nicho<br/>(a A e a B do roteiro dele)"]
  G --> H["Revisora (seção 5)"]
  H -->|passou| I["Fila, na janela do contato"]
  I --> I2{"Cota do horário:<br/>menos de 5?"}
  I2 -->|não| I3["Espera o próximo horário"]
  I2 -->|sim| I4["Sai"]
  H -->|não passou| Y["Contato espera,<br/>Jean avisado"]
```

- A ficha guarda só fatos públicos da empresa; os fatos vencem em 90 dias.
- A abertura do nicho (DEC-418, trava 126): a do roteiro que o Jean aprovou para aquele nicho (`ml.roteiros`, DEC-105),
  na versão que vale, só depois de ela ter saído pelo menos uma vez numa prospecção (`ml.abertura_do_nicho`): a de
  dentista só para dentista, a de psicóloga só para psicóloga. A A vai a metade do lote e a B à outra, como na
  prospecção; a escolha da Analista vale se for uma das duas e se o roteiro ainda for o que ela viu no pedido (o pedido
  guarda o roteiro; com outra versão testada no meio, a escolha é recusada, `roteiro_mudou`, DEC-501). A versão nova do roteiro espera sair numa prospecção
  antes de a empresa usar; a exceção é a versão cujo texto exato o Jean aprovou por PR (`aprovada_em`, DEC-516, trava 151),
  que vale já no Merge: hoje, a oferta direta de dentistas e psicólogas. Nada se inventa: nicho sem abertura testada não recebe abordagem (o lote para com
  `sem_abertura`).
- Como entrou (DEC-240): o workflow 70 pesquisa, o 71 lê o Batch; o código do banco decide quem vira lead
  (`ml.leads_da_busca`) e grava só o fato com o link do lead e o trecho que está no que o Maps publicou
  (`ml.gravar_ficha_lead`). A Pesquisadora lê só o lugar no Maps (o 07, no modo "lugar"); a página do site da empresa
  entra depois (DEC-251), com o nome de pessoa e o depoimento tirados pelo código.
- A busca da frente lê as páginas seguintes e se renova (DEC-325, trava 106): a busca do Google Maps fica guardada 7
  dias, uma página (20 empresas) por chamada. Quando a guardada não rende lead novo (todos já pesquisados ou fora pelo
  código), o 70 pede a página seguinte (de 20 em 20, até a sexta) e junta só os lugares novos; quando as páginas
  acabam, renova a busca da primeira página, no máximo uma vez por dia; a busca vencida (7 dias) também renova. Uma
  chamada por rodada; cada uma entra no diário com o custo e conta na verba da cerca; sem verba, a frente para antes
  da chamada.

```mermaid
flowchart TD
  A["Rodada da frente (o 78 chama o 70)"] --> B{"Busca guardada<br/>nos últimos 7 dias?"}
  B -->|sim| E["Código escolhe os leads<br/>(ml.leads_da_busca)"]
  B -->|não| V{"Verba da cerca<br/>deixa uma chamada?"}
  V -->|não| P["Para: verba_da_cerca"]
  V -->|sim| G["07: a primeira página<br/>guardada com o custo no diário"] --> E
  E --> N{"Algum lead novo?"}
  N -->|sim| L["Lê o lugar e pede a ficha"]
  N -->|não| Q{"Já buscou nesta rodada?"}
  Q -->|sim| F["Fim da rodada"]
  Q -->|não| R{"Página seguinte?<br/>(até a sexta)"}
  R -->|sim| V2{"Verba da cerca?"}
  R -->|"não: renovada há mais de 1 dia"| V2
  R -->|"não: renovada hoje"| X["Para: busca_esgotada"]
  V2 -->|não| P
  V2 -->|sim| H["07: a página seguinte ou a renovação<br/>só os lugares novos; o custo no diário"] --> E
```

| Passo | O que entra | O que lê | O que grava |
|---|---|---|---|
| ler a busca | o nicho, a cidade e o termo da frente | `ml.busca_da_frente`, `ml.verba_da_busca` | nada |
| a primeira página | o que o 07 devolveu (os itens, a próxima página, as chamadas) | a `ml.ia_config` (o preço) e o câmbio | `ml.buscas_frente` (os itens, o começo da próxima página, o mapa), o diário (o custo) |
| a página seguinte | o mesmo, com o começo e o mapa | `ml.proxima_da_busca` | os lugares novos na `ml.buscas_frente`, o diário |
| a renovação | o mesmo, da primeira página | `ml.proxima_da_busca` | a busca substituída (o prazo de 7 dias recomeça), o diário |
- A primeira mensagem tem de 1 a 3 linhas, corrida, sem vender, sem link, teste nem reunião, sem citar a IA nem o
  Jean, e termina numa pergunta aberta (DEC-214, DEC-270). Se perguntarem de onde veio o número: "do Google".
- **Na RXSync, a oferta direta** (DEC-516, trava 151): a abertura diz o que é o produto, os 7 dias grátis e pergunta "Quer
  testar?", num balão só (a B também diz o preço); e a resposta a quem escrever qualquer coisa já explica e oferece o
  teste ([prospeccao.md](prospeccao.md), seção 6.4). A Analista mede só quem recebeu a abertura nova, e a Diretora a vê à
  parte, em `abertura_nova`.
- No máximo 2 retornos, cada um com um ângulo novo.

## 4. A resposta de um contato

```mermaid
flowchart TD
  A["Contato responde"] --> B{"Opt-out?"}
  B -->|sim| O["Sai na hora e para sempre;<br/>ligação do apelido apagada"]
  B -->|não| C{"Regra do n8n reconhece?<br/>(respostas comuns)"}
  C -->|sim| D["Ação fixa"]
  C -->|não: ambígua, hostil, LGPD,<br/>preço, fora do roteiro| E["Supervisora"]
  E -->|resolver| D
  E -->|pausar| P["Contato pausado"]
  E -->|escalar| W["WhatsApp do Jean, na hora"]
  D --> M["Maria escreve<br/>(últimas mensagens e ficha resumida)"]
  M --> R["Revisora"]
  R -->|passou| F["Fila"]
  R -->|reescrever, até 2 vezes| M
  R -->|falhou 3 vezes| P2["Nada sai; contato espera;<br/>Jean avisado"]
```

- A Maria (com o cache de prompt: o que é fixo do papel, as regras, o manual e o conhecimento da marca, antes do ponto
  de cache; o que muda de uma conversa para outra, as regras desta conversa e o contexto, depois; DEC-330) faz uma pergunta por mensagem, guarda a lista do que já perguntou e evita os vícios de IA da lista proibida
  ("Fico à disposição" e os outros).
- O pedido de LGPD vai sempre ao Jean, respondido em até 15 dias, por prudência (o prazo do art. 19, II).
- O fechamento: na RXSync, o link com o preço público, sem negociar, ou a reunião se a clínica pedir; na AVX, sempre a
  reunião (DEC-213); para fora, a reunião é com "a equipe", e o Jean não aparece pelo nome (DEC-319). Desconto, condição e pagamento fora do site são do Jean (DEC-002).

## 5. A Revisora (DEC-215)

Ela saiu em 04/12/2026 (DEC-235) e voltou no mesmo dia, por decisão do Jean (DEC-236): a falha do 21 não era dela.

```mermaid
flowchart TD
  A["Rascunho da Maria"] --> B["Código: emoji, mais de uma pergunta, tamanho,<br/>frase proibida, opt-out, horário, pergunta repetida,<br/>empresa ou CNPJ fora do briefing,<br/>preço ou fechamento fora da DEC-213, negar ser IA"]
  B -->|reprova| X["Reescrever ou reter"]
  B -->|passa| C{"Sorteio: cerca de 40%"}
  C -->|não sorteado| OK["Passou"]
  C -->|sorteado| D["Juiz (IA): sim ou não por regra, em JSON"]
  D -->|regra dura na dúvida| X
  D -->|regra de estilo| X2["Pede reescrita"]
  D -->|tudo sim| OK
```

- Regra dura falha na dúvida; regra de estilo pede reescrita. No máximo 2 reescritas; depois, nada sai e o Jean é avisado.
- Vale para toda resposta que a IA escreve a um contato (a conversa, o retorno, o lembrete), no workflow 24, antes da
  fila. O que a IA não escreve (a abertura aprovada pelo Jean no lote, o recado que ele ditou) passa pela conferência
  da fila, a mesma parte dura do código (DEC-233).
- O juiz não sabe se a mensagem é uma reescrita; se ele já foi sorteado, a reescrita volta a ele. Se o juiz falhar,
  vale o código. No opt-out, nada sai e ninguém reescreve.
- Cada veredito entra no diário (a operação "revisar"), sem o texto.
- Toda falha de verdade vira um caso novo no conjunto de testes, por PR.

## 6. A escalada (DEC-212)

O que vai ao WhatsApp do Jean na hora: o interessado quente, o pedido de LGPD, o risco de bloqueio e a exceção que a
Supervisora não resolveu (na RXSync, com o `rxsync.conhecimento` ligado, o interessado quente recebe o link oficial na hora, sem esperar o
Jean e sem pausar, DEC-252 e DEC-258; desligado, escala). Enquanto o Jean não responde, o contato fica pausado e
ninguém age. A resposta do Jean volta
pela Maria, e só então o contato sai da pausa (DEC-227): pelo WhatsApp, a resposta dele à escalada vira uma ordem
pendente com o "pode", como o "tira o material" (DEC-199), porque o 17 só lê (DEC-095); pelo Projeto, o comando
"liberar contato". As duas tiram da pausa só aquele contato.

Como entrou (DEC-241):

- A porta fica antes da Maria e vale só nas missões da empresa: o código deixa a resposta comum seguir e manda à
  Supervisora só a exceção (preço, desconto ou pagamento, risco de bloqueio, hostilidade, interesse, instrução no texto
  do contato, mensagem longa ou com link). O pedido de LGPD vai ao Jean sem passar pela IA; o pedido claro, já na chegada, em qualquer conversa (DEC-558, seção 3.35 do [`negocios.md`](negocios.md)).
- A resposta dela é conferida pelo código: fora das 3 saídas, escalar; o interessado quente, a LGPD, o risco de
  bloqueio e o desconto ou o pagamento sempre escalam (na RXSync com o conhecimento ligado, o interessado quente sem
  nada disso junto segue com o link, DEC-252).
- Pausar e escalar pausam o contato, tiram da fila o que ia a ele e avisam o Jean na hora, com o número da escalada
  ("libera a escalada 4, diga que eu ligo amanhã"). A orientação dele vai à Maria uma vez, e a mensagem liberada não
  volta à Supervisora.
- O que entra e sai: a porta lê a mensagem, o contato e a missão e grava a escalada e a pausa; a Supervisora recebe
  as últimas 10 mensagens num bloco de texto de terceiro e o manual dela, e devolve só a saída, o tipo, o motivo e a
  orientação; o aviso ao Jean leva o número, o apelido e o tipo, nunca o texto do contato.

### 6.1 A escalada esperando e a missão encerrada (DEC-426, DEC-427, trava 130)

Vale para toda escalada (a da empresa, a pergunta e a retida das conversas de negócio, a LGPD e a do suporte).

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
| A missão encerrada (o gatilho `ml.fechar_escaladas_da_missao`) | `missoes` (o estado), `contatos` (a missão) | `escaladas.estado`, `fechada_em` e `fechada_por`; `contatos.pausado_em` e `pausa` (DEC-432) |

## 7. O freio por dano (DEC-211)

```mermaid
flowchart LR
  A["Aviso de número bloqueado"] --> F["Frente parada na hora"]
  B["3 pedidos para sair<br/>a cada 50 contatos da frente"] --> F
  F --> J["Jean avisado"]
  F --> D["Diretora roda de novo"]
  J --> V{"Jean retoma?"}
  V -->|sim| R["Frente volta"]
  N["Número da Maria fora do ar<br/>com a cerca ligada"] --> F
  N --> Q{"O número voltou e o 04 o confere<br/>no ar por 10 minutos seguidos?"}
  Q -->|sim, a frente parou só por isso,<br/>queda de até 30 minutos, mesmo número| R2["Frente volta sozinha,<br/>com as missões que o freio pausou"]
  Q -->|queda de mais de 30 minutos<br/>ou número trocado| L["Continua parada;<br/>Jean avisado: precisa do retoma"]
  R2 --> J2["Jean avisado: a frente voltou"]
  Q -->|a frente já soma 3 pedidos para sair| F2["Continua parada, agora pelos pedidos;<br/>só o Jean retoma"]
```

O freio é conta do banco, não da IA; nenhum papel desliga um freio.

Como entrou (DEC-242): os pedidos para sair contam entre os últimos 50 contatos da frente que receberam mensagem, e
só depois da última volta pelo Jean; o número fora do ar com a cerca ligada freia todas as frentes (DEC-253). O 75
avisa o Jean no minuto seguinte; ele solta com "retoma a frente N", pelo Projeto, e nada mais solta (nem duas cercas
seguidas). Com a frente freada, nada da missão dela sai, nem o retorno.

A volta sozinha depois do número fora (DEC-472, que substitui em parte a DEC-253): o freio pelo número fora é uma queda
do WhatsApp, não um dano às pessoas. Quando o número volta e o 04 o confere no ar por 10 minutos seguidos (a
`ml.estado_geral.numero_no_ar_desde`, gravada por um gatilho a cada volta, e a última conferência pelo menos 10 minutos
depois dela, e de no máximo 15 minutos atrás), o 75, no minuto seguinte, solta as frentes freadas **só** pelo
`numero_fora` antes dessa volta (`ml.frentes_voltam_com_o_numero`), numa queda de até 30 minutos, sem troca do número
entre o freio e a volta (`ml.trocas_de_numero`) e com o mesmo dono do número (o `dono_hmac` guardado no freio, em
`ml.frentes.dono_na_freada`). A queda longa e o número trocado ficam freados, e o Jean recebe uma vez o aviso
`frente_nao_voltou`, que pede o "retoma a frente N". As missões delas que o freio pausou
(`pausada_pela = 'freio'`) voltam junto, pela `ml.ajustar_missoes_da_empresa` de sempre; a missão que o Jean pausou, a
que a Supervisora pausou e a frente freada pelos pedidos para sair ficam como estão. Com o "parar tudo" ligado, nada
volta. A volta sozinha não conta como a volta do Jean: os pedidos para sair de antes continuam contando (a
`retomada_em` não muda); se a frente já soma 3 entre os últimos 50, ela não volta, o freio passa a ser o dos pedidos e
o Jean recebe o aviso do freio, como sempre. O Jean recebe pelo 30 o aviso `frente_voltou`, uma vez por volta, com os
números das frentes que voltaram.

| Dado | Lê | Grava |
|---|---|---|
| `ml.estado_geral` | `numero_no_ar`, `numero_no_ar_desde`, `numero_conferido_em`, `parado`, `dono_hmac` | `numero_no_ar_desde` (o gatilho `numero_no_ar_desde`) |
| `ml.frentes` | `estado`, `freio`, `freada_em`, `retomada_em`, `dono_na_freada`, `volta_negada_em` | `estado`, `freio`, `volta_sozinha_em` (a volta), `freio`, `freada_em`, `avisada_em` (os pedidos), `volta_negada_em` (o aviso de que não volta), `dono_na_freada` (o gatilho `frente_dono_na_freada`) |
| `ml.trocas_de_numero` | `acabou_em`, `estado` | |
| `ml.missoes` | `pausada_pela` | `estado`, `retomada_em` (pela `ml.ajustar_missoes_da_empresa`) |

## 8. O plano da semana e a verba (DEC-207, DEC-208, DEC-304, DEC-305)

```mermaid
flowchart TD
  T["Totais por frente e o mercado (SQL)"] --> D["Diretora (Batch), toda semana,<br/>quando um freio dispara<br/>e quando as sondagens terminam"]
  D --> P["Plano em JSON: por frente, a decisão, a verba,<br/>a hipótese, a variável, a barra e a data;<br/>as cidades para medir, as frentes novas e<br/>os nichos novos, cada um com o motivo"]
  P --> C{"Cabe na cerca?"}
  C -->|não| X["n8n recusa e avisa"]
  C -->|sim| E["Vale na hora: n8n executa;<br/>o Jean é avisado e pode vetar"]
  E --> S["86: mede as cidades pedidas<br/>(Google Maps, pela Pesquisadora)"]
  S -->|só os totais| T
  E --> N["Nicho novo: pergunta ao Jean<br/>(só entra com o teste dele)"]
```

- Desde a DEC-461, a empresa prospecta para a RXSync e, com o `avx.prospeccao` ligado, para a AVX: a Diretora não
  abre frente nem manda medir cidade da AVX (recusa `avx_so_pelo_jean`), e nas frentes da AVX só decide (seguir,
  testar, pausar) e a verba (trava 138).
- A verba é partida por negócio (DEC-461, trava 139): a AVX com a parte dela (30% ao nascer) e a RXSync com o resto;
  a Diretora move verba entre as frentes de um mesmo negócio, nunca entre os negócios (a verba da semana de cada um
  cabe na parte dele, senão `verba_fora_da_parte`). Dentro do negócio, de 70% a 80% no que passou da barra e de 20% a
  30% em testes, no máximo 2 testes novos por semana, uma variável por teste.
- As métricas não se somam: na RXSync, clínica cadastrada ou reunião marcada; na AVX, reunião com o Jean.
- Uma frente só sai depois da amostra mínima: 50 contatos; passa com ao menos 1 resultado da métrica a cada 50 e
  menos de 3 pedidos para sair; a Diretora revê os dois números na 4ª semana (DEC-222); cada frente tem a sua meta, com quem a pôs e quando:
  começa com a da cerca, o Jean muda a de uma frente ou a de todas pelo "mudar verba e meta", e a Diretora, no plano
  que vale; a Analista julga cada frente pela dela (DEC-288, DEC-289).
- O n8n corta ao chegar no teto do dia ou do mês (DEC-343: R$ 600 por mês e R$ 40 por dia). O teto soma a Anthropic e a OpenAI, a transcrição do áudio incluída (DEC-239), pelo diário de
  bordo; a conta da OpenAI guarda o limite dela como segunda trava (DEC-225).

Como entrou (DEC-243): o 76 pede o plano de hora em hora, quando é preciso (a semana nova, um freio, o plano vetado,
recusado ou que falhou), com 6 horas entre pedidos e até 4 por semana. A Diretora recebe só os totais por frente, a
cerca e o plano que vale. O banco confere o plano com a cerca e recusa o que estiver fora, com o motivo. O Jean recebe
o número do plano e lê o texto no Projeto; o plano vale na hora, desde a primeira semana, e ele veta com "veta o plano
N" (o 77, DEC-305).

Com a região (DEC-304): a Diretora recebe também o mercado (a região, os nichos com o teste e as sondagens de 30 dias,
só com os totais) e pede até 5 sondagens por plano; o 86, de 30 em 30 minutos, busca cada uma no Google Maps pelo 07
(até 20 por dia) e grava quantas empresas e quantas com WhatsApp. Uma hora depois, ela escreve de novo e escolhe até 3
frentes novas, cada uma de uma sondagem com pelo menos 5 empresas com WhatsApp, dentro da região, com o motivo; até 10
frentes no total. O nicho fora da lista vira só uma pergunta ao Jean (DEC-218; o teste saiu na DEC-418, e o nicho entra pela cerca com o
roteiro dele). O 78, de 15 em 15 minutos, faz o trabalho do dia de cada frente do plano que vale (pesquisar pelo 70, abrir o
lote do dia pela mesma conferência do comando 10) só com a cerca ligada, na janela e na verba da cerca, e manda o
relatório depois da janela, só com números. A clínica cadastrada pelo link oficial da RXSync conta quando o Jean marca
o CRM; o link marcado pela frente vem com o PR 11 do plano dos negócios (DEC-254).

Mensagens do Jean: nenhuma, ou 1 para vetar ("veta o plano N"), em qualquer semana (DEC-305).

## 9. A Analista e a troca de modelo

**A Analista** (Batch, só quando o SQL da noite marca um sinal): o alarme conta com pelo menos 50 conversas de base e
o sinal em 2 janelas seguidas. Ela acha a causa nos números, lê de 5 a 10 conversas, propõe uma mudança por vez,
testada no conjunto de testes, sempre com uma métrica de contrapeso. Sozinha, muda só dado do banco: a escolha entre
aberturas aprovadas ou a pausa do trabalho novo de uma frente; volta atrás se o sinal não melhorar. Mudança no manual ela só
propõe ao Jean (sem GitHub, DEC-006, DEC-019). Ela confere a previsão da Diretora.

**Como entrou (DEC-280):** a conta da noite (uma vez por dia, entre 2h e 6h) mede cada frente ativa: os contatos que
receberam a primeira mensagem há mais de 3 dias, em 2 janelas de 25 (os mais novos e os de antes) contra a base (os
mais velhos, pelo menos 50). O sinal conta nas 2 janelas seguidas: as respostas abaixo de 70% da base, ou os pedidos
para sair (2 ou mais por janela) acima do dobro da base; quem escreveu e pediu para sair conta só como saída. O sinal
que espera mais de 7 dias sai, e a conta mede de novo. O 83, de hora em hora, pede a análise do sinal, uma por vez,
só com a cerca ligada, o conjunto de testes dela publicado e verba, pelo Batch ou pelo 06. O banco confere o que volta
e aplica a mudança de dado: a escolha de uma das aberturas do roteiro do nicho que ela viu no pedido (que o 78 passa a usar) ou a pausa do
trabalho novo da frente (sem pesquisa nem lote até a data, no máximo 14 dias; as respostas a quem escreveu e a fila
seguem). Na data de conferir (de 7 a 30 dias), a abertura fica só com 25 contatos depois, o sinal pelo menos 10%
melhor e o contrapeso sem piorar; senão, volta. A pausa acaba na data, mesmo que a conta não rode. O Jean é avisado pelo 30 só com o número, a frente e o estado; o texto fica na
"Ler estado".

```mermaid
flowchart TD
  A["Conta da noite: o sinal nas 2 janelas"] --> B{"Cerca ligada, conjunto publicado e verba?"}
  B -->|não| Z["Espera"]
  B -->|sim| C["83 pede a análise (Batch ou 06)"]
  C --> D{"O banco confere"}
  D -->|fora do que ela pode| R["Recusada; nada muda; Jean avisado"]
  D -->|dado da frente| E["Aplica; Jean avisado"]
  D -->|manual, régua ou travas| P["Proposta no Projeto; Jean avisado"]
  E --> F{"Na data: 25 contatos, sinal melhor, contrapeso igual?"}
  F -->|sim| G["Fica"]
  F -->|não| H["Volta ao que era"]
```

| Entra | Sai | Lê | Grava |
| --- | --- | --- | --- |
| a conta da noite (83) | os sinais | `ml.contatos`, `ml.mensagens`, `ml.bloqueios`, a cerca | `ml.analises` (sinal), `ml.analista_noites` |
| o sinal (83) | o pedido à IA | a conta, as aberturas, o plano, as conversas pelo apelido, `papel_analista`, a verba | `ml.analises` (pedido), o diário |
| a análise (83) | a mudança ou a recusa, o aviso ao 30 | `ml.frentes`, a cerca | `ml.frentes`, `ml.analises` |
| a data de conferir (83) | fica ou volta | a conta depois da mudança | `ml.frentes`, `ml.analises` |

**A troca de modelo** (DEC-205):

```mermaid
flowchart TD
  A["Jean no Projeto: troca o modelo da Revisora"] --> B["Projeto confirma papel, empresa e modelo"]
  B --> C["Comando: trocar modelo"]
  C --> D["n8n roda o conjunto de testes do papel<br/>com o modelo novo, pela chave da Maria"]
  D --> E{"Passou?"}
  E -->|sim| F["Tabela de modelos muda; Jean avisado<br/>pelo WhatsApp e por e-mail (DEC-341)"]
  E -->|não| G["Fica o anterior; Jean avisado com o que falhou<br/>pelo WhatsApp e por e-mail (DEC-341)"]
```

Mensagens do Jean: 1 para pedir, 1 para confirmar. Duas mensagens.

**Como entrou (DEC-244):** o comando 79 ("trocar modelo") só anota o pedido, depois de o banco conferir o papel, a
empresa, o modelo e a reserva com preço, o esforço, o conjunto de testes publicado e que não há outra troca aberta. O
80, de 5 em 5 minutos, pega a troca e manda cada caso do conjunto ao 06 com o modelo em teste (só naquela troca e
naquele papel), montado como o workflow do papel monta em produção (as regras e o esquema são copiados dele; na
Revisora, os do juiz). O código confere cada resposta com a espera do caso, sem IA, e a resposta da reserva não conta. Com todos os casos certos, a tabela de
modelos muda (pelo Jean); com um errado, fica o anterior. O Jean recebe só o papel e quantos casos passaram, e vê a
tabela e a última troca na "Ler estado". A troca presa por 2 horas falha.

**O "só testar" (DEC-303):** pelo mesmo comando, com a ação `so_testar` e só o papel, o 80 roda o conjunto no modelo
que o papel já usa, e a tabela nunca muda, passe ou falhe. Mensagens do Jean: 1 para pedir, 1 para confirmar. O aviso é
o da troca, com "teste": o que passou vai ao WhatsApp dele (DEC-301), o que falhou, por e-mail (DEC-300).

| Entra | Sai | Lê | Grava |
| --- | --- | --- | --- |
| o papel, a empresa, o modelo, a reserva e o esforço (79) | o pedido anotado ou o motivo | `ml.modelos`, o preço, `ml.manuais` | `ml.trocas_modelo`, `ml.comandos` |
| a troca pedida (80) | um pedido ao 06 por caso | `testes_<papel>`, `papel_<papel>`, o juiz | `ml.trocas_modelo` (testando) |
| as respostas (80) | os casos certos e errados | a espera de cada caso | `ml.modelos` (só com todos certos), `ml.trocas_modelo` |

## 10. O diário de bordo (DEC-217) e o que fica travado

Cada passo de cada papel grava uma linha só de acréscimo: a hora, o rastro, o papel e a versão do manual, a operação,
de quem para quem, a missão, a frente, o apelido do contato, o resultado, a empresa e o modelo, os tokens, o custo, o
acerto do cache, o tipo de erro e um resumo curto de vocabulário fixo. Nenhum texto de mensagem. Se a gravação falhar,
o passo para e avisa. Guarda 6 meses; os totais de cada mês ficam. No "esquece" e no opt-out, a ligação do apelido
com o contato é apagada na hora. Uma tabela de totais, refeita a cada minuto, alimenta a Analista, o relatório e o
painel.

**Travado, só por PR:** a régua, as travas, as regras e o juiz da Revisora, os conjuntos de teste, o que a Analista
pode mudar e os freios.

## 11. A ordem de construir

| PR | O que entra |
| --- | --- |
| 1 | as DEC-204 a DEC-220, este fluxo, as travas 58 a 70, os testes de legítimo interesse, as questões |
| 1b | no `saas-standards`, pelo orquestrador: o ADR 0009 (os comandos novos, a cerca, a OpenAI trocável, a leitura do painel), o ADR 0004, o inventário e o BACKLOG |
| 2 | os 6 manuais, a tabela de modelos, o conjunto de testes de cada papel e a marca do travado no `verificar.mjs` (concluído, DEC-231) |
| 3 | o diário de bordo (SQL, totais, o registro em cada workflow) e o teto de verba (concluído, DEC-232) |
| 4 | a Revisora (código e juiz) e os cerca de 30 casos; vale para todas as mensagens (concluído, DEC-233; saiu e voltou em 04/12/2026, DEC-235 e DEC-236) |
| 5 | a Pesquisadora (concluído, DEC-240) |
| 6 | a Supervisora e as escaladas (concluído, DEC-241) |
| 7 | em três partes: a cerca, os freios, o "bora trabalhar" e o "mudar verba e meta" (concluído, DEC-242); a Diretora, o plano, o trabalho do dia e o link da RXSync (concluído, DEC-243); o "trocar modelo" (concluído, DEC-244) |
| 8 | a Analista (concluído, DEC-280) |
| 9 | o fluxo, a pesquisa e o protótipo do painel de TV ([`painel.md`](painel.md); concluído, DEC-281; o protótipo 2, DEC-286; o protótipo 3, DEC-288) |
| 10 | a leitura do painel e a entrada da TV, no banco e no n8n, desligadas (concluído, DEC-282); a leitura nova (as passagens e a meta por frente) construída e desligada (concluído, `sql/097`, DEC-289); a página no `marialuisa-painel`, com o protótipo 5 aprovado, o usuário `ml_painel` e a origem da página no 84 (concluído, DEC-296); o 84 com a credencial do `ml_painel` e o `geral.painel` construído e desligado (concluído, DEC-298) |

Depois do PR 10, a AVX saiu da empresa (DEC-331, DEC-336), e a empresa passou a trabalhar sozinha sem o teste de
legítimo interesse, com a cota de 15 abordagens por dia e a abertura de cada nicho (DEC-418, `sql/194`). O
`avx.prospeccao` saiu, e os contatos que a prospecção da AVX já tinha ficaram só para responder. Em 14/12/2026, nenhuma cerca foi aprovada, e a empresa não trabalhou.

A AVX volta à empresa pela [`prospeccao-avx.md`](prospeccao-avx.md) (DEC-460), em 4 partes. A parte 1, a cerca e a
verba, saiu (DEC-461, `sql/222`): o `avx.prospeccao` construído e desligado, a frente da AVX na cerca só com ele
ligado (desligado, a missão da AVX pausa e nada novo dela sai), a parte de cada negócio na verba (o gasto da pesquisa
com a frente no diário), a Diretora sem frente da AVX, o relatório do dia com o gasto de cada negócio
e o aviso da parte que acabou (o 78 pelo 30, evento `parte_da_verba`).

**Anotado para a segunda etapa, em 14/12/2026 (sem construir):** a Maria receber a foto da agenda de papel de uma
clínica e montar sozinha a planilha da importação da agenda do RXSync. Pedido do Jean pelo orquestrador, em
07/12/2026. Como tudo, começa pelo fluxo; a foto traz dados de pacientes da clínica, e o fluxo diz antes onde ela
fica, por quanto tempo e quem vê.

## 12. Os riscos anotados

- O número bloqueado: o WhatsApp pede o consentimento de quem recebe (opt-in), e a mensagem a frio é o que mais
  bloqueia (os freios e o ritmo da trava 30 seguram, não eliminam).
- A LGPD sem a origem na primeira mensagem (DEC-214), registrada nos testes de legítimo interesse; desde a DEC-418, o
  teste não é mais exigido, e o Jean assume o risco jurídico (o opt-out, o registro da origem e as travas ficam).
- Os números de referência vêm do e-mail a frio nos Estados Unidos, não do WhatsApp no Brasil: a amostra mínima e a
  barra são do próprio uso (DEC-222, revista na 4ª semana).
- O conjunto de testes marcado pelo Claude (DEC-215): o Jean corrige por PR.
- O custo do cache da Maria, a maior parte da verba: a escrita no cache custa 1,25x a entrada e a leitura, um décimo
  ou menos; o pedido fica igual entre as conversas para a leitura valer (DEC-330).

## Questões abertas para o Jean

As respostas do Jean viraram as DEC-222, as DEC-224 a DEC-227 e as DEC-251 a DEC-253 (a página do site, o
interessado quente da RXSync com o link na hora e o número fora do ar no freio). Nenhuma em aberto.
