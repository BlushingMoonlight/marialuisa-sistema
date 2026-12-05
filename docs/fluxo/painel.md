# Fluxo: o painel de TV

O fluxo do painel de TV da Maria Luísa (DEC-219, DEC-220, DEC-268, DEC-281; trava 70): quem olha, o que precisa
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
  2. **Se a empresa está trabalhando agora**, e quem: os 6 papéis (a Diretora, a Supervisora, a Pesquisadora, a
     Maria, a Revisora e a Analista) e o que cada um fez hoje.
  3. **Como vai cada negócio** (a RXSync, a AVX): o dia de hoje e os últimos 30 dias.
  4. **Se a verba está no prumo:** o gasto do mês contra a verba da cerca.
- **Onde é o lugar natural:** a TV só mostra. Agir é no Projeto ou no WhatsApp, como sempre (o painel nunca manda
  comando, não muda nada e não lê conversa, DEC-219).

## 2. Toques

**Nenhum** no uso do dia a dia: a TV fica ligada e o número muda sozinho. A única vez em que o Jean faz algo é para
**a TV entrar**, uma vez por aparelho (seção 4): 1 pedido do código e 1 código digitado no notebook. Depois, o aparelho
fica lembrado por até 90 dias, e a TV renova a entrada sozinha.

## 3. O que a TV mostra, e de onde vem

Tudo sai de uma leitura só, de minuto em minuto, pela função `ml.painel_ler()` (o PR 10), que junta só números.

| Ordem | O que | De onde | Detalhe |
| --- | --- | --- | --- |
| 1 | Esperam você | `ml.totais_do_painel()`, `esperam_o_jean` de cada marca, mais os lotes a aprovar e as propostas da Analista | um número só, somado; zero também aparece, para dizer "nada espera você" |
| 2 | A empresa agora | a cerca (ligada, pausada ou desligada), as frentes ativas e as freadas, e, por papel, `funcoes.<papel>.passos` e `contatos` do dia | um papel sem passo hoje aparece parado; com passo na última hora, trabalhando |
| 3 | Cada negócio, hoje | `marcas[].hoje`: `abordados`, `retomadas`, `reunioes` e `site_total` | só a RXSync e a AVX; a marca de teste e a do Jean ficam de fora |
| 4 | Cada negócio, 30 dias | `leads_30_dias` (somados), `reunioes_30_dias`, `reunioes_proximos_7_dias` e, na RXSync, `clinicas` | os totais; a origem dos leads, por evento, entra só se couber |
| 5 | A verba | o gasto do mês da empresa (`ml.gasto_da_empresa()`) contra a verba do mês da cerca | em reais, sem centavos |
| 6 | A hora | a hora da leitura | se a leitura falhar, fica o último número e a hora dele, e um aviso de que está sem dado novo |

Fora do painel, sempre: texto de mensagem, nome de pessoa ou de empresa, telefone, o apelido do contato, a causa da
Analista, a frase da Diretora e qualquer coisa que não seja contagem (trava 70).

## 4. A entrada da TV

O mesmo padrão da entrada do painel do RXSync (ADR 0009, item 6), adaptado a quem só tem um usuário, o Jean, e entra
pelo WhatsApp dele:

```mermaid
flowchart TD
  A["TV abre a página"] --> B{"Tem sessão ou aparelho lembrado?"}
  B -->|sessão valendo| L["Leitura de minuto em minuto"]
  B -->|aparelho lembrado| R["Renova a sessão; a lembrança muda a cada uso"]
  R --> L
  B -->|nenhum| P["Jean pede o código no notebook"]
  P --> C["n8n manda 6 dígitos ao WhatsApp do Jean, pelo 30"]
  C --> D["Jean digita o código no notebook"]
  D --> E{"Confere? 10 minutos, uma vez, até 5 erros"}
  E -->|sim| F["Sessão nova e aparelho lembrado; o aparelho de antes deixa de valer"]
  F --> L
  E -->|não| P
  L --> G{"A leitura respondeu?"}
  G -->|sim| H["Mostra os números e a hora"]
  G -->|sessão vencida| B
  G -->|sem rede| I["Fica o último número, com a hora dele"]
```

- **O código** vai só ao número do Jean (DEC-061), nunca a outro; 1 por minuto, 3 por hora e 10 por dia; 5 erros
  anulam o código. A página nunca diz se errou o código ou se ele venceu.
- **A sessão** é sorteada pelo banco, guardada só como SHA-256 e vai no cabeçalho do pedido, nunca no endereço; vale
  12 horas.
- **O aparelho lembrado** é uma lembrança que muda a cada uso, guardada só como SHA-256; vale 30 dias sem uso e 90 no
  máximo. Um aparelho por vez: entrar de novo, em qualquer aparelho, encerra o de antes. É assim que o Jean desliga a
  TV antiga, sem comando novo.
- **Sem o `geral.painel` ligado**, a leitura e o código respondem "desligado" e nada sai do banco (o touch point nasce
  "a construir" e liga pelo comando 81 depois do PR da página).

## 5. Entra, sai, lê e grava

| Passo | Entra | Sai | Lê | Grava |
| --- | --- | --- | --- | --- |
| pedir o código | o pedido da página | o código no WhatsApp do Jean (pelo 30) | o touch point, os limites | `ml.painel_codigos` (só o SHA-256) |
| entrar | o código | a sessão e a lembrança (só na resposta) | `ml.painel_codigos` | `ml.painel_sessoes`, `ml.painel_aparelhos` (só o SHA-256) |
| renovar | a lembrança | a sessão nova e a lembrança nova | `ml.painel_aparelhos` | `ml.painel_sessoes`, `ml.painel_aparelhos` |
| ler | a sessão | os números da seção 3 | `ml.totais_do_painel()`, a cerca, as frentes, o gasto | nada |

O usuário do banco do painel é o `ml_painel`, que só executa as funções do painel (trava 70); ele não lê tabela
nenhuma.

## 6. As travas

- **Trava 70:** só totais, por uma leitura própria só de leitura; o repositório público não guarda dado nenhum.
- **Trava 26:** a página do `marialuisa-painel` chama só o endereço do n8n dela.
- **DEC-061:** o código só vai ao número do Jean.

## Questões abertas para o Jean

- Q-133: o Jean aprova o protótipo do painel (`docs/design/painel/`)? Até a aprovação, a página não é construída
  (ADR 0004).
