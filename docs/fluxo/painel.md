# Fluxo: o painel de TV

O fluxo do painel de TV da Maria Luísa (DEC-219, DEC-220, DEC-268, DEC-281, DEC-286; travas 70 e 94): quem olha, o que precisa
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
  2. **Se a empresa está trabalhando agora**, e como: os 6 papéis (a Diretora, a Supervisora, a Pesquisadora, a
     Maria, a Revisora e a Analista), o que cada um está fazendo agora e as passagens de um para o outro enquanto
     acontecem (de onde sai, para onde vai, a cadeia inteira), sem o conteúdo (DEC-286).
  3. **Como vai cada negócio** (a RXSync, a AVX): o dia de hoje, os 30 dias e o caminho de abordado a resultado.
  4. **Como vai cada frente contra a meta:** a meta (uma só para a empresa, DEC-222), quem a pôs e quando, e onde
     cada frente está.
  5. **Se a verba está no prumo:** o gasto do mês contra a verba da cerca e o teto do dia.
- **Onde é o lugar natural:** a TV só mostra. Agir é no Projeto ou no WhatsApp, como sempre (o painel nunca manda
  comando, não muda nada da Maria e não lê conversa, DEC-219).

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
| 2 | Os indicadores do alto | os passos da última hora e de cada 5 minutos dela (o diário de bordo), os abordados de hoje e os de ontem, os leads dos 30 dias e os dos 30 anteriores, as reuniões dos próximos 7 dias, o gasto de hoje contra o teto do dia da cerca | cada um com a comparação, quando há |
| 3 | A empresa agora | a cerca (sem cerca, ligada ou pausada) e as frentes ativas; por papel, os passos de hoje e o que está fazendo agora; as passagens dos últimos 15 segundos e o total de hoje de cada ligação | o que está fazendo é o tipo do último passo do papel nos últimos 2 minutos, pela lista fixa da seção 3.1; a passagem é só "de quem", "para quem", o tipo e há quantos segundos (seção 3.2) |
| 4 | Cada negócio | 4 números: os abordados hoje (`hoje.abordados`), os leads dos últimos 30 dias (`leads_30_dias`, somados), as reuniões dos próximos 7 dias (`reunioes_proximos_7_dias`) e, na RXSync, as clínicas em acompanhamento (`clinicas`, somadas), na AVX, os pedidos de orçamento dos 30 dias; os abordados de cada um dos 30 dias; o funil dos 30 dias (abordados, responderam, leads e o resultado do negócio, DEC-207) | só a RXSync e a AVX; a marca de teste e a do Jean ficam de fora |
| 5 | As frentes | a meta, uma só para a empresa (`ml.cerca.amostra_minima` e `ml.cerca.resultados_meta`, DEC-222), quem a pôs (o Jean, pelo "mudar verba e meta", ou a Diretora, no plano aprovado, `sql/072`) e a data; por frente: o número, o negócio, o estado (ativa ou freada), os contatos medidos desde a meta (a conta da Analista, `ml.contatos_medidos`, `sql/091`) contra a amostra mínima e os resultados do negócio desses contatos (DEC-207) contra a meta | sem o nicho e sem a cidade; quem pôs a meta ainda não fica gravado (seção 3.3) |
| 6 | Os passos por hora | os passos de cada papel em cada hora de hoje (o diário de bordo) | só a contagem |
| 7 | A verba | o gasto de cada dia do mês (`ml.gasto_da_empresa()`) contra a verba do mês da cerca | em reais, sem centavos; a projeção é a conta da página, no ritmo do mês até hoje |
| 8 | A hora | a hora da leitura | se a leitura falhar, fica o último número e a hora dele, e um aviso de que está sem dado novo; as passagens param |

### 3.1 A lista fixa do que cada papel faz agora

O tipo sai do papel e da `operacao` do último passo dele nos últimos 2 minutos (`ml.diario`), por esta lista, e de
nada mais. A leitura nunca devolve o `apelido`, a `frente`, o `resumo` nem o `resultado` do diário (trava 70).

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
| qualquer um | `teto` | parado no teto do dia |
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

| Passagem | No diário hoje | A gravar no PR da leitura nova |
| --- | --- | --- |
| os contatos → Maria (a resposta) e n8n → os contatos (o envio) | sim (`sql/063`) | — |
| Maria → Revisora (o rascunho) | sim (`sql/064`, `sql/067`) | — |
| Supervisora → Maria (resolver) e Supervisora → Jean (escalar) | sim (`sql/070`) | — |
| Jean → Maria (a liberação) | sim (`sql/070`, `sql/076`) | — |
| n8n → Supervisora (a exceção) | não | sim, quando o n8n chama a Supervisora |
| Revisora → n8n (o veredito) | não | sim, com o veredito da Revisora |
| n8n → Diretora (os totais) e Diretora → n8n (o plano) | não | sim, no 76 |
| n8n → Jean (o plano a decidir) e Jean → n8n (o "pode" ou o veto) | não | sim, no 77 |
| n8n → Pesquisadora (o pedido da ficha) e Pesquisadora → n8n (a ficha) | não | sim, na Pesquisadora |
| Pesquisadora → internet e internet → Pesquisadora (a busca) | não (a `operacao = 'busca'` existe e ninguém grava) | sim, no 07 e no 08 |
| n8n → Maria (o lote) | não | sim, no lote do dia |
| n8n → Analista (os totais) e Analista → n8n (a proposta) | não | sim, na conta da noite |

As linhas novas seguem a trava 65 (só acréscimo, sem texto de mensagem, 6 meses) e não levam o apelido quando não há
contato.

### 3.3 O que a leitura nova precisa e ainda não existe

A leitura nova, as linhas da seção 3.2 e a página vêm juntas, depois de o Jean aprovar o protótipo 2 (Q-134):

- **as passagens da seção 3.2** que o diário ainda não grava;
- **quem pôs a meta e quando:** uma coluna na `ml.cerca` (o Jean ou a Diretora), gravada pelo "mudar verba e meta" e
  pelo "aprovar plano" (hoje os dois só mudam o `mudou_em`);
- **os resultados do negócio por frente** (DEC-207), contados sobre os contatos medidos;
- **a porta** devolvendo os tipos da seção 3.1 e as passagens, e mais nada (trava 70).

Fora do painel, sempre: texto de mensagem, nome de pessoa ou de empresa, telefone, o apelido do contato, o nicho e a
cidade da frente, a causa da Analista, a frase da Diretora e qualquer coisa que não seja número ou um tipo da lista fixa
(trava 70). As
propostas da Analista ao Jean não entram no "esperam você": viram PR, não pedem resposta na hora. As mensagens retidas
e as perguntas que ela não sabia chegam ao WhatsApp do Jean na hora, como hoje.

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
  guardado (DEC-071); a origem que o n8n aceita (só o endereço do `marialuisa-painel`) entra no PR da página, com o
  endereço certo.
- **O "parar tudo"** não apaga a TV: ela só mostra, e mostra a empresa parada. Se a rede cair por mais de 2 minutos
  bem na renovação, a TV pede código de novo (o preço de a lembrança copiada não valer).
- **Sem o `geral.painel` ligado**, tudo responde "desligado" e nada sai do banco (o touch point nasce "a construir" e
  liga pelo comando 81 depois do PR da página).

## 5. Entra, sai, lê e grava

| Passo | Entra | Sai | Lê | Grava |
| --- | --- | --- | --- | --- |
| pedir o código | o pedido da página | o código no WhatsApp do Jean (pelo 25); a página recebe só "ok" | o touch point, os limites | `ml.painel_codigos` (só o SHA-256) |
| entrar | o código | a sessão e a lembrança (só na resposta) | `ml.painel_codigos` | `ml.painel_sessoes`, `ml.painel_aparelhos` (só o SHA-256) |
| renovar | a lembrança | a sessão nova e a lembrança nova | `ml.painel_aparelhos` | `ml.painel_sessoes`, `ml.painel_aparelhos` |
| ler (a cada 15 segundos) | a sessão | os números, os tipos e as passagens da seção 3 | `ml.totais_do_painel()`, a cerca, as frentes, os lotes, os planos, o diário, o gasto | nada (a limpeza do que venceu fica nos outros passos) |

O usuário do banco do painel é o `ml_painel`, que só executa a porta do painel e a função dos totais (trava 70); ele não
lê tabela nenhuma, e a entrada grava só nas 3 tabelas do painel (trava 94).

## 6. As travas

- **Trava 70:** só números e tipos de uma lista fixa, por uma porta própria; o repositório público não guarda dado
  nenhum.
- **Trava 94:** a entrada da TV (o código só ao Jean, os limites, só o SHA-256, um aparelho por vez).
- **DEC-061:** o código só vai ao número do Jean.

## Questões abertas para o Jean

- Q-134: o Jean aprova o protótipo 2 do painel (`docs/design/painel/`)? Até a aprovação, a página não é construída
  (ADR 0004).
- Q-135: o Jean quer uma meta por frente? Hoje a meta é uma só para a empresa (DEC-222), e o protótipo mostra cada
  frente contra ela. Sugestão: manter uma só por enquanto; meta por frente é decisão nova, com a cerca e a Diretora
  mudando juntas.
