# Fluxo: o painel de TV

O fluxo do painel de TV da Maria Luísa (DEC-219, DEC-220, DEC-268, DEC-281, DEC-286, DEC-288, DEC-296, DEC-447; travas 70 e 94): quem olha, o que precisa
saber, em que ordem, de onde vem cada número e como a TV entra. É o passo 1 do método do ADR 0004 do `saas-standards`
(o fluxo antes da pesquisa, do protótipo e do código). Sem visual: o desenho está na pesquisa
([`docs/design/painel/pesquisa.md`](../design/painel/pesquisa.md)) e no protótipo
([`docs/design/painel/LEIA-ME.md`](../design/painel/LEIA-ME.md)). Para quem constrói a leitura no n8n e a página no
`marialuisa-painel`, e para o revisor.

## 1. Quem olha e o que precisa

- **Quem:** o Jean, de longe, de passagem pela sala, numa TV ligada o dia inteiro a um notebook. Quem mais passar pela
  sala também vê: por isso, nada de texto de conversa, nome nem número de telefone (trava 70).
- **O que precisa, nesta ordem:**
  1. **Se alguma coisa espera por ele.** É a única coisa que pede ação; o resto é para saber.
  2. **O que está acontecendo agora**, em palavras: a etapa da empresa (a cerca, o plano, a pesquisa, o lote do dia, as
     abordagens) e o próximo passo, com a hora, para não precisar perguntar (DEC-447).
  3. **Se a empresa está trabalhando agora**, e como: os 6 papéis (a Diretora, a Supervisora, a Pesquisadora, a
     Maria, a Revisora e a Analista), o que cada um está fazendo agora e as passagens de um para o outro enquanto
     acontecem (de onde sai, para onde vai, a cadeia inteira), sem o conteúdo (DEC-286).
  4. **Como vai cada negócio** (a RXSync, a AVX): o dia de hoje, os 30 dias e o caminho de abordado a resultado.
  5. **Como vai cada frente contra a meta dela:** o nicho e a cidade, a meta de cada frente, quem a pôs e quando, e onde a frente está
     (DEC-288).
  6. **Se a verba está no prumo:** o gasto da IA no mês, da Maria e da empresa, contra o teto da IA do mês e do dia
     (DEC-343, DEC-431).
- **Onde é o lugar natural:** a TV só mostra. Agir é no Projeto ou no WhatsApp, como sempre (o painel nunca manda
  comando, não muda nada da Maria e não lê conversa, DEC-219).
- **Longe da TV:** os mesmos números, em resumo, chegam ao WhatsApp do Jean quando ele pergunta ("como tá o painel?"),
  da mesma porta e pela mesma lista fixa: [`painel-whatsapp.md`](painel-whatsapp.md) (DEC-495, o fluxo aprovado pelo Jean
  em 19/12/2026, a construir).

## 2. Toques

**Nenhum** no uso do dia a dia: a TV fica ligada, e o número e a cena mudam sozinhos. A única vez em que o Jean faz algo é para
**a TV entrar**, uma vez por aparelho (seção 4): 1 pedido do código e 1 código digitado no notebook. Depois, o aparelho
fica lembrado por até 90 dias, e a TV renova a entrada sozinha.

## 3. O que a TV mostra, e de onde vem

Tudo sai de uma leitura só, a cada 15 segundos, pela porta do painel no banco (a `ml.painel_pedido`, pelo 84,
DEC-282), que junta só números e tipos de uma lista fixa (seção 3.1, trava 70). A cena mostra as passagens desses 15
segundos na ordem e no ritmo em que aconteceram, com até 15 segundos de atraso (DEC-286). São cerca de 5.760 leituras
por dia: a leitura não grava nada, e o 84 não guarda as execuções que dão certo (só as que falham, sem o conteúdo, ADR
0009).

| Ordem | O que | De onde | Detalhe |
| --- | --- | --- | --- |
| 1 | Esperam você | a soma de: as conversas escaladas que esperam o Jean (`esperam_o_jean` da `ml.totais_do_painel()`), os lotes a aprovar, o plano da Diretora a decidir e as frentes freadas, que só ele retoma | um número só, com a conta por tipo embaixo; zero também aparece, para dizer que nada espera por ele |
| 2 | Os indicadores do alto | os passos da última hora e de cada 5 minutos dela (o diário de bordo), os abordados de hoje e os de ontem, os leads dos 30 dias e os dos 30 anteriores, as reuniões dos próximos 7 dias, o gasto da IA de hoje contra o teto do dia da IA (DEC-431) | cada um com a comparação, quando há |
| 2a | O que está acontecendo agora | o `andamento` da porta: a cerca e o "parar tudo", a janela da cerca, o último plano e o que vale, as sondagens pedidas, a pesquisa do dia e o lote dela no Batch, o lote do dia, as abordagens na fila e as que saíram hoje, o teto que segura agora e as falhas abertas (DEC-447) | só estados, horas e contagens; a página monta as frases pela lista fixa da seção 3.4 |
| 3 | A empresa agora | a cerca (sem cerca, ligada ou pausada) e as frentes ativas; por papel, os passos de hoje e o que está fazendo agora; as passagens dos últimos 15 segundos e o total de hoje de cada ligação | o que está fazendo é o tipo do último passo do papel nos últimos 2 minutos, pela lista fixa da seção 3.1; a passagem é só "de quem", "para quem", o tipo e há quantos segundos (seção 3.2) |
| 4 | Cada negócio | 4 números: os abordados hoje (`hoje.abordados`), os leads dos últimos 30 dias (`leads_30_dias`, somados), as reuniões dos próximos 7 dias (`reunioes_proximos_7_dias`) e, na RXSync, as clínicas em acompanhamento (`clinicas`, somadas), na AVX, os pedidos de orçamento dos 30 dias; os abordados de cada um dos 30 dias; o funil dos 30 dias (abordados, responderam (sem a mensagem automática da empresa, DEC-492), leads e o resultado do negócio, DEC-207) | só a RXSync e a AVX; a marca de teste e a do Jean ficam de fora |
| 5 | As frentes | por frente: o número, o negócio, o estado (ativa ou freada), a meta dela (a amostra mínima e os resultados, DEC-288), quem a pôs (o Jean, pelo "mudar verba e meta", ou a Diretora, no plano aprovado; nenhum dos dois, a meta de partida) e a data, os contatos medidos desde a meta (a conta da Analista, `ml.contatos_medidos`, `sql/091`) contra a amostra mínima e os resultados do negócio desses contatos (DEC-207) contra a meta | com o nicho e a cidade da cerca do Jean ("dentistas · Blumenau", DEC-447); até 6 frentes na TV, e acima disso a nota diz quantas ficaram de fora |
| 6 | Os passos por hora | os passos de cada papel em cada hora de hoje (o diário de bordo) | só a contagem |
| 7 | A verba | o gasto da IA de cada dia do mês, como o teto conta (`ml.verba_conta()`, pelo diário: a Maria e a empresa), contra o teto do mês da IA (`ml.verba`, DEC-343, DEC-431) | em reais, sem centavos; a projeção é a conta da página, no ritmo do mês até hoje |
| 8 | A hora | a hora da leitura | se a leitura falhar, fica o último número e a hora dele, e um aviso de que está sem dado novo; as passagens param |

### 3.1 A lista fixa do que cada papel faz agora

O tipo sai do papel e da `operacao` do último passo dele nos últimos 2 minutos que está nesta lista (`ml.diario`), e
de nada mais; as passagens (`pedir`, `entregar`, `avisar`, `decidir`) e o `revisar` não mudam o tipo. Com o teto
cortado (a `ml.verba`), todos ficam "parado no teto do dia" até ele voltar, por mais tempo que passe (DEC-289). A leitura nunca devolve o `apelido`, a `frente`, o `resumo` nem o `resultado` do diário (trava 70).

Na TV, a linha do que o papel está fazendo aparece enquanto ele trabalha e por 5 segundos depois; sem a linha, o papel
está esperando. O "parado no teto do dia" aparece sempre, enquanto o teto durar (DEC-295).

| Papel | Operação do último passo | O que a TV diz |
| --- | --- | --- |
| Diretora | `chat` ou `batch` | escrevendo o plano |
| Supervisora | `chat` | decidindo uma exceção |
| Pesquisadora | `busca` | buscando na internet |
| Pesquisadora | `chat` ou `batch` | montando uma ficha |
| Pesquisadora | `descartar` | descartando um contato |
| Maria | `receber` | lendo uma resposta |
| Maria | `chat` ou `batch` | escrevendo uma mensagem |
| Revisora | `chat` | conferindo uma mensagem |
| Revisora | `reter` | segurando uma mensagem |
| Analista | `chat` ou `batch` | medindo as frentes |
| todos | o teto cortado na verba (`ml.verba`), enquanto a conta ainda corta | parado no teto do dia |
| qualquer um | nenhum passo nos últimos 2 minutos | esperando |

### 3.2 As passagens na cena

Os nós são os 6 papéis, o n8n no meio (as regras que conferem e executam: os papéis não falam direto um com o outro,
[`empresa.md`](empresa.md), seção 1) e 3 de fora: o Jean, a internet (a busca da Pesquisadora) e "os contatos", todos
juntos, sem distinguir um contato do outro. Cada passagem dos últimos 15 segundos vem como de quem, para quem, o tipo
(a `operacao`) e há quantos segundos foi. Uma passagem que o diário não registra não aparece: a cena mostra o que
aconteceu, não o que deveria acontecer.

A chamada de um papel à IA (`para_quem` igual a `anthropic` ou `openai`) não é passagem: ela só acende o papel (o tipo
da seção 3.1). O que o n8n grava como papel `n8n` (o teto, a liberação) vira passagem com o n8n como ponta, ou do Jean
à Maria, como está no diário.

| Passagem | No diário | Falta |
| --- | --- | --- |
| os contatos → Maria (a resposta) e n8n → os contatos (o envio) | sim (`sql/063`) | — |
| Maria → Revisora (o rascunho) | sim (`sql/064`, `sql/067`) | — |
| Supervisora → Maria (resolver) e Supervisora → Jean (escalar) | sim (`sql/070`) | — |
| Jean → Maria (a liberação) | sim (`sql/070`, `sql/076`) | — |
| n8n → Supervisora (a exceção) | sim (`sql/097`), quando o 06 grava a chamada dela | — |
| Revisora → n8n (o veredito) | sim (`sql/097`), logo depois do rascunho | — |
| n8n → Diretora (os totais) e Diretora → n8n (o plano) | sim (`sql/097`): o pedido e o plano entregue (a proposta ou, da 5ª semana em diante, o que já vale) ou recusado; o que falhou não | — |
| n8n → Jean (o plano a decidir) e Jean → n8n (o "pode" ou o veto) | sim (`sql/097`): o "pode" na proposta e o veto na proposta ou no que vale; o plano que vale sem o Jean (da 5ª semana em diante) não é decisão dele | — |
| n8n → Pesquisadora (o pedido da ficha) e Pesquisadora → n8n (a ficha) | sim (`sql/097`): o lote do Batch ou a chamada um por um, e cada ficha | — |
| Pesquisadora → internet e internet → Pesquisadora (a busca) | sim (`sql/097`): o 70 chama o 07, na busca da frente e no lugar de cada lead; o 08 é só do Projeto e não entra | — |
| n8n → Maria (o lote) | sim (`sql/097`), quando o lote do dia abre | — |
| n8n → Analista (os totais) e Analista → n8n (a proposta) | sim (`sql/097`); a que falhou não | — |

As linhas novas seguem a trava 65 (só acréscimo, sem texto de mensagem, 6 meses) e não levam o apelido quando não há
contato. São 4 operações só das passagens: `pedir` (o n8n a um papel), `entregar` (o papel ao n8n), `avisar` (o n8n ao
Jean) e `decidir` (o Jean ao n8n), DEC-289. A porta junta as passagens iguais do mesmo segundo, com a conta. O pedido à
Supervisora e o da ficha um por um aparecem junto da resposta, porque o 06 grava a chamada depois que a IA responde; o
teste de uma troca de modelo (o 80) não é passagem. As 4 operações só das passagens (`pedir`, `entregar`, `avisar` e `decidir`) não contam como passos, e a busca conta uma vez.

### 3.3 A leitura nova

A leitura nova está pronta e desligada (`sql/097`, teste 102, DEC-289); a página no `marialuisa-painel`, com o desenho
do protótipo 5 aprovado pelo Jean, lê cada número dela (DEC-296):

- **as passagens da seção 3.2**, todas no diário;
- **a meta de cada frente, com quem a pôs e quando** (DEC-288): a amostra mínima e os resultados de cada frente, o
  Jean ou a Diretora e a data. O "mudar verba e meta" muda a de uma frente (com a `frente`) ou, sem ela, a de partida
  (a da cerca) e a de todas; o "aprovar plano" põe a da Diretora em todas (uma por frente depois de 4 semanas de dados
  de verdade, num PR travado próprio, DEC-292); a frente nova começa com a da cerca. A Analista julga cada frente pela
  meta dela;
- **os resultados do negócio por frente** (DEC-207), contados sobre os contatos medidos desde a meta: a TV conta os
  contatos da frente a partir do `meta_em`, e a meta nova começa a conta do zero;
- **a porta** devolvendo tudo o que as linhas 1 a 8 da tabela acima pedem: os passos da última hora e de cada 5
  minutos dela; os abordados de hoje e de ontem; os leads dos 30 dias e dos 30 anteriores; por papel, o tipo da seção
  3.1 e os passos de cada hora de hoje; as passagens dos últimos 15 segundos (de quem, para quem, o tipo, há quantos
  segundos e quantas) e o total de hoje de cada ligação; por negócio, os abordados de cada um dos 30 dias e o funil dos
  30 dias; o gasto de hoje, o de cada dia do mês e o teto do dia; cada frente com o número, o negócio, o nicho e a
  cidade (DEC-447), o estado, a meta, quem a pôs, a data, os contatos medidos e os resultados; e o andamento da seção
  3.4. E mais nada (trava 70).

Fora do painel, sempre: texto de mensagem, nome de pessoa ou de empresa contatada, telefone, o apelido do contato, a
causa da Analista, a frase da Diretora, a recusa do plano, o tipo da falha e qualquer coisa que não seja número, hora ou
um tipo da lista fixa (trava 70). A exceção é o nicho e a cidade de cada frente, que são da cerca do Jean, não de
terceiro (DEC-447). As
propostas da Analista ao Jean não entram no "esperam você": viram PR, não pedem resposta na hora. As mensagens retidas
e as perguntas que ela não sabia chegam ao WhatsApp do Jean na hora, como hoje.

### 3.4 O que está acontecendo agora (a lista fixa das etapas)

A faixa "O que está acontecendo agora" diz, em até 3 linhas curtas, a etapa da empresa e o próximo passo, com a hora
(DEC-447). A porta devolve só os estados que o banco já tem, as horas (no horário de Brasília) e as contagens (o
`andamento` da `ml.painel_numeros`, `sql/208`); a página monta cada frase por esta lista, e o estado que não está nela
não aparece. Os números entre chaves são da porta; "HHhMM" é a hora dela, e o dia entra quando não é hoje.

**Linha 1, a cerca** (a `ml.cerca` e o "parar tudo" da `ml.estado_geral`):

| Estado | O que a TV diz |
| --- | --- |
| "parar tudo" ligado | Parar tudo ligado: nada sai até você retomar |
| `sem_cerca` | Sem cerca: a empresa não trabalha. Para começar, mande "bora trabalhar" |
| `pausada`, pelo Jean | Cerca pausada por você às HHhMM |
| `pausada`, pelo "parar tudo" | Cerca pausada pelo "parar tudo" às HHhMM |
| `ligada` | Cerca ligada às HHhMM · {N} ativa(s) |

**Linha 2, o plano da Diretora** (o último da `ml.planos`, só com a cerca ligada), e as sondagens (a `ml.sondagens`):

| Estado | O que a TV diz |
| --- | --- |
| nenhum plano | Plano: a Diretora recebe o pedido na próxima rodada (de hora em hora) |
| `pedido`, pelo Batch | Plano {N} pedido à Diretora às HHhMM · no lote da Anthropic (de minutos a 1 h) |
| `pedido`, um por um | Plano {N} pedido à Diretora às HHhMM: ela está escrevendo |
| `proposta` | Plano {N} pronto às HHhMM, espera seu "pode" ou veto |
| `valendo` | Plano {N} valendo desde HHhMM |
| `vetado` | Plano {N} vetado às HHhMM: a Diretora refaz na próxima rodada |
| `recusado` | Plano {N} recusado às HHhMM (fora da cerca): a Diretora refaz na próxima rodada |
| `falhou` | Plano {N} sem resposta boa: a Diretora tenta de novo mais tarde |
| `substituido` | Plano {N} substituído |
| sondagens pedidas | e mais, na mesma linha: {N} sondagem(ns) pedida(s) às HHhMM |

**Linha 3, o trabalho do dia** (só com a cerca ligada e um plano valendo; o primeiro que vale, nesta ordem):

| Estado | O que a TV diz |
| --- | --- |
| o teto da IA do dia (`ia_dia`) | Teto da IA do dia atingido: tudo parado até a meia-noite |
| o teto da IA do mês (`ia_mes`) | Teto da IA do mês atingido: tudo parado até o mês virar ou o teto mudar |
| o teto do dia da empresa (`cerca_dia`) | Teto do dia da empresa atingido: o trabalho volta amanhã |
| a verba do mês da empresa (`cerca_mes`) | Verba do mês da empresa no fim: o trabalho para até o mês virar ou a verba mudar |
| fora da janela, com volta hoje | Fora do horário da cerca: volta às HHhMM |
| fora da janela, sem volta hoje | Fora do horário da cerca: volta no próximo dia dela |
| abordagens na fila ou que saíram hoje | Abordagens: {N} saíram hoje (a última às HHhMM), {N} na fila, até as HHhMM |
| o lote do dia montado | Lote do dia montado às HHhMM, com {N} mensagens (com lote a aprovar: · esperando a sua aprovação) |
| a pesquisa no lote da Anthropic | Pesquisa das empresas no lote da Anthropic desde HHhMM · esperando as fichas |
| a pesquisa lida hoje | Fichas lidas às HHhMM · o lote do dia sai na próxima rodada (a cada 15 min) |
| a pesquisa pedida hoje | Pesquisa das empresas pedida às HHhMM |
| nada ainda hoje | Próximo: a pesquisa (a cada 15 min) e o 1º lote de abordagens, até as HHhMM |

Com a cerca ligada e sem plano valendo, a linha 3 diz o que vem depois: "Depois: a pesquisa (a cada 15 min) e o 1º lote
de abordagens, até as HHhMM" (o fim da janela de hoje, quando há).

**O que pede atenção** vai no fim da linha 1, só quando há: "{N} freada(s), só você retoma" e "{N} falha(s) aberta(s)" (o
tipo da falha e o workflow não vão à TV). São no máximo 3 linhas, cada uma curta para caber numa linha da faixa.

**Onde fica:** numa faixa própria, larga, entre a fileira de cima e a do meio, em cima dos dois negócios (que ficaram
mais compactos, sem perder nada do que mostram); a cena fica ao lado, na altura de antes, com os rótulos completos.

## 4. A entrada da TV

O mesmo padrão da entrada do painel do RXSync (ADR 0009, item 6), adaptado a quem só tem um usuário, o Jean, e entra
pelo WhatsApp dele:

```mermaid
flowchart TD
  A["TV abre a página"] --> B{"Tem sessão ou aparelho lembrado?"}
  B -->|sessão valendo| L["Leitura a cada 15 segundos"]
  B -->|aparelho lembrado| R["Renova a sessão; a lembrança muda a cada uso"]
  R --> L
  B -->|nenhum| P["Jean pede o código no notebook"]
  P --> C["n8n manda 6 dígitos ao WhatsApp do Jean"]
  C --> D["Jean digita o código no notebook"]
  D --> E{"Confere?"}
  E -->|sim| F["Sessão nova e aparelho lembrado; o aparelho de antes deixa de valer"]
  F --> L
  E -->|não, e ainda vale| D
  E -->|"5 erros ou passou de 10 minutos"| P
  L --> G{"A leitura respondeu?"}
  G -->|sim| H["Mostra os números e a hora"]
  G -->|sessão vencida| B
  G -->|sem rede| I["Fica o último número, com a hora dele"]
```

- **O código** vai só ao número do Jean (DEC-061), pelo 25, sem passar por nenhum outro número; as execuções do n8n
  não guardam o conteúdo (ADR 0009). 1 código por minuto, 3 por hora e 10 por dia; um código novo anula o de antes; 5
  erros anulam o código. A página nunca diz se errou o código ou se ele venceu. O pior que alguém de fora consegue,
  achando o endereço, é gastar os códigos do dia; a TV já lembrada não precisa de código.
- **A sessão** é sorteada pelo banco, guardada só como SHA-256 e vai no corpo do pedido, nunca no endereço; vale 12
  horas.
- **O aparelho lembrado** é uma lembrança que muda a cada uso, guardada só como SHA-256; vale 30 dias sem uso e 90 no
  máximo. Se a resposta da renovação se perder, a lembrança de antes vale mais 2 minutos; usada depois disso, ela
  encerra o aparelho. Um aparelho por vez: entrar de novo, em qualquer aparelho, encerra o de antes. É assim que o
  Jean desliga a TV antiga, sem comando novo.
- **No navegador**, a sessão e a lembrança ficam no armazenamento da própria página do notebook. O caminho do 84 fica
  guardado (DEC-071): o Jean cola o endereço completo uma vez no notebook da TV, e a página confere que é `https`, um
  host do `sslip.io` e o caminho `/webhook/` com o segmento longo. O 84 aceita pedidos só da origem da página,
  `https://blushingmoonlight.github.io` (DEC-296).
- **Na tela**, o que a página mostra em cada caso: sem endereço, pede o endereço; sem sessão, "Pedir o código" e as 6
  casas do código (o erro diz só "não deu para entrar com esse código", nunca se errou ou venceu); com sessão, os
  números de 15 em 15 segundos; sem rede, os últimos números com a hora deles e "sem dado novo"; desligado, como ligar
  ("liga geral.painel") e uma nova tentativa a cada minuto; o número que não veio, um "—". O movimento reduzido para o
  deslizar do quadro e o giro da cena.
- **O "parar tudo"** não apaga a TV: ela só mostra, e mostra a empresa parada. Se a rede cair por mais de 2 minutos
  bem na renovação, a TV pede código de novo (o preço de a lembrança copiada não valer).
- **Sem o `geral.painel` ligado**, tudo responde "desligado" e nada sai do banco (o touch point está construído e
  desligado desde a DEC-298, e liga pelo comando, com o "pode"; seção 7).

## 5. Entra, sai, lê e grava

| Passo | Entra | Sai | Lê | Grava |
| --- | --- | --- | --- | --- |
| pedir o código | o pedido da página | o código no WhatsApp do Jean (pelo 25); a página recebe só "ok" | o touch point, os limites | `ml.painel_codigos` (só o SHA-256) |
| entrar | o código | a sessão e a lembrança (só na resposta) | `ml.painel_codigos` | `ml.painel_sessoes`, `ml.painel_aparelhos` (só o SHA-256) |
| renovar | a lembrança | a sessão nova e a lembrança nova | `ml.painel_aparelhos` | `ml.painel_sessoes`, `ml.painel_aparelhos` |
| ler (a cada 15 segundos) | a sessão | os números, os tipos, as passagens e o andamento da seção 3 | `ml.totais_do_painel()`, a cerca, o "parar tudo", as frentes, os lotes, os planos, as sondagens, o trabalho do dia, os lotes da pesquisa, as mensagens da empresa (só a contagem), as falhas (só a contagem), o diário, o gasto | nada (a limpeza do que venceu fica nos outros passos) |

O usuário do banco do painel é o `ml_painel`, que só executa a porta do painel e a função dos totais (trava 70; o
`sql/101` e o teste 106, DEC-296); ele não lê tabela nenhuma, e a entrada grava só nas 3 tabelas do painel (trava 94).

## 6. As travas

- **Trava 70:** só números e tipos de uma lista fixa, por uma porta própria; o repositório público não guarda dado
  nenhum.
- **Trava 94:** a entrada da TV (o código só ao Jean, os limites, só o SHA-256, um aparelho por vez).
- **DEC-061:** o código só vai ao número do Jean.

## 7. Como ligar

O usuário `ml_painel` e a credencial "Banco da Maria Luísa (painel)" existem, e o 84 entra no banco por ela (DEC-298;
o `regras_n8n.mjs` recusa o 84 com outra credencial e essa credencial fora do 84). O que falta é do Jean, na ordem
(o detalhe; a lista é a saas-standards#88). Nenhuma senha passa pelo chat nem pelo repositório.

1. **Ligar:** mande "liga geral.painel" e responda "pode". O que conferir, e o que fazer se não aparecer, está na seção
   3.16 de [`negocios.md`](negocios.md), passo 1.
2. **No notebook ligado à TV:** abra o endereço do GitHub Pages do `marialuisa-painel` em tela cheia; cole uma vez o
   endereço completo do 84 (o do gerenciador de senhas, DEC-071); toque em "Pedir o código" e digite o código que chegou
   no WhatsApp. Deixe o notebook sem dormir (a tela e o computador), para a TV ficar sempre ligada.
3. **Se a senha do `ml_painel` precisar mudar:** no terminal do Postgres do projeto `ml`, `\password ml_painel` com a
   senha nova do gerenciador de senhas, e a mesma senha na credencial "Banco da Maria Luísa (painel)".

## Questões abertas para o Jean

Nenhuma. A DEC-296 aprovou o protótipo 5.
