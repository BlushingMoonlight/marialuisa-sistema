# Fluxo: o resumo do painel pelo WhatsApp do Jean

O Jean pergunta à Maria, pelo WhatsApp dele, "como tá o painel?" ou "como tá a empresa?", e recebe os números dos
negócios numa mensagem curta, organizada para ler no celular (DEC-495). O painel de TV, de onde o resumo nasceu, saiu
(DEC-613); o resumo ficou, com a leitura própria. É o passo 1 do método (o fluxo antes de tudo,
[`LEIA-ME.md`](LEIA-ME.md)): aqui só o fluxo, os dados, as mensagens do Jean e as travas, sem visual. **Estado:** aprovado pelo Jean em 19/12/2026, às 10h25, com a
pergunta do "painel" respondida como a sugestão (DEC-495), e construído pela DEC-499 (seção 11), com o
`geral.painel_whatsapp`. Liga com as perguntas do Jean pelo WhatsApp
(DEC-095, [`negocios.md`](negocios.md), seção 1.3).

## 1. Quem pergunta e o que precisa

- **Quem:** só o Jean, do número exato dele, em conversa individual (DEC-061; o 20 confere antes de chamar o 17). De
  qualquer outro número, a frase é só uma mensagem comum, e nada do painel sai.
- **Por quê:** ele quer, quando lembrar, os números no celular, sem abrir nada.
- **O que precisa, nesta ordem:** o que espera por ele; se algo está parado ou falhando agora; cada negócio; a verba da IA.
- **É só leitura:** não é ordem, não muda nada, não manda nada a ninguém além do próprio Jean e **não pede o "pode"**
  (DEC-095; a trava 29 vale para ordem, e isto não é ordem).

## 2. O caminho

```mermaid
flowchart TD
  A["Jean escreve no WhatsApp dele: 'como tá o painel?'"] --> B{"O 20: é o número exato do Jean, em conversa individual?"}
  B -->|não| Z["Segue como mensagem comum; nada do painel sai"]
  B -->|sim| C["O 17 recebe"]
  C --> D{"A frase está na lista fixa do resumo e não há conversa pendente com o Jean? (seção 3)"}
  D -->|sim| F{"O touch point geral.painel_whatsapp está ligado?"}
  D -->|não| E{"A IA do 17 escolhe a leitura 'resumo do painel'?"}
  E -->|não| Y["Segue como hoje (DEC-095: a pergunta livre, a ordem pendente)"]
  E -->|sim| F
  F -->|não| X["Segue como hoje: nada responde pelo resumo (a lista dos touch points é a 'touch points')"]
  F -->|sim| G["Lê os números: ml.painel_numeros()"]
  G --> H{"Leu?"}
  H -->|sim| I["O código monta a mensagem pela lista fixa (seções 4 e 5)"]
  I --> J["Manda só ao Jean"]
  H -->|não, ou passou de 10 segundos| K["Manda ao Jean: 'Não consegui ler o painel agora. Tente de novo em alguns minutos.'"]
  K --> L["Aviso técnico ao registro técnico (trava 83), só o tipo da falha"]
```

## 3. Como ela reconhece a pergunta

- **Pela lista fixa, no código, sem IA:** a mensagem inteira, em minúsculas, sem acento, sem pontuação e sem espaço
  sobrando, é uma destas: "painel", "como ta o painel", "como esta o painel", "e o painel", "manda o painel",
  "resumo do painel", "como ta a empresa", "como esta a empresa", "e a empresa", "como tao os numeros", "como estao os
  numeros". A lista só muda por PR. "resumo" sozinho **não** está nela: já é uma resposta do Jean no "mudar
  avisos" do orçamento (DEC-028, DEC-088; [`orcamento.md`](orcamento.md)), que pede o resumo da missão. **A lista fixa não vale
  quando há uma conversa pendente com o Jean** (o briefing, o "mudar avisos", a ordem pendente): a mensagem segue
  para essa conversa, como hoje.
- **Pela IA do 17, quando a frase é outra:** a IA do 17 já lê as perguntas livres do Jean (DEC-095). Ela ganha uma
  leitura nova no catálogo, "resumo do painel", que só escolhe; **ela não escreve a mensagem nem vê os números**. A
  mensagem sai do mesmo código da lista fixa.
- **"Como estão as coisas?"** continua sendo a pergunta das missões (DEC-095, a `ml.ler_estado`), respondida em
  palavras pela IA, como hoje. O resumo do painel é a foto em números dos negócios; as missões ficam lá.
- **"painel" e "touch points":** "painel" sozinho traz o resumo novo, e a lista dos touch points passa a ser "touch
  points", no WhatsApp e no Projeto (DEC-495; [`negocios.md`](negocios.md), seção 1.3, e a
  tabela "Mensagens do Jean").

## 4. O que a mensagem traz, e de onde vem

**Uma leitura só**, a `ml.painel_numeros()`, que devolve só o que a mensagem mostra (`sql/351`). O 17 a chama pela
`ml.painel_whatsapp`, e o número do Jean já foi conferido pelo 20. A leitura não grava nada.

| Ordem | Bloco | O que entra | De onde (o campo da leitura) |
| --- | --- | --- | --- |
| 0 | A hora | a hora da leitura, no horário de Brasília | `em` |
| 1 | Esperam você | o total e uma linha por tipo que não for zero: conversas escaladas e lotes a aprovar; zero também sai ("Nada espera por você") | `esperam` |
| 2 | Agora | o "parar tudo" ligado e quantas falhas estão abertas | `andamento` (seção 4.1) |
| 3 | RXSync | abordados hoje, leads em 30 dias, reuniões em 7 dias | `abordados_hoje`, `leads_30_dias`, `reunioes_proximos_7_dias` da RXSync |
| 4 | AVX | os mesmos 3 números | os mesmos campos da AVX |
| 5 | Verba da IA | o gasto do mês contra o teto do mês e o de hoje contra o teto do dia, em reais sem centavos; com o teto cortando, a linha diz qual | `verba` (`ml.verba_conta()`, DEC-343, DEC-431) |

A marca de teste e a do Jean ficam fora. O número que não vier sai como "—".

### 4.1 O que está acontecendo agora (a lista fixa das frases)

| Estado | O que a mensagem diz |
| --- | --- |
| "parar tudo" ligado | Parar tudo ligado: nada sai até você retomar |
| falhas abertas | {N} falha(s) aberta(s) (o tipo da falha e o workflow não vão) |
| nada parado nem falhando | Nada parado, nenhuma falha aberta |
| a leitura não trouxe o estado | — |

As duas primeiras saem juntas quando as duas valem, uma por linha. O que não está na lista não aparece.

## 5. O formato para o WhatsApp

- **Texto puro, montado pelo código**, sem emoji, sem asterisco, sublinhado, til nem crase (o WhatsApp transforma em
  negrito, itálico, riscado ou código), sem tabela e sem link.
- **Em blocos:** o nome do bloco numa linha, uma linha por número embaixo, uma linha em branco entre os blocos.
- **Curto:** até cerca de 20 linhas e 600 letras, para caber em uma tela do celular, numa mensagem só.
- **As frases do "Agora" são as da seção 4.1**, palavra por palavra.

Exemplo, com números inventados:

```text
Painel às 14h32

Esperam você: 3
2 conversas escaladas
1 lote a aprovar

Agora
Nada parado, nenhuma falha aberta

RXSync
Abordados hoje: 9
Leads em 30 dias: 14
Reuniões em 7 dias: 3

AVX
Abordados hoje: 4
Leads em 30 dias: 5
Reuniões em 7 dias: 1

Verba da IA
Mês: R$ 212 de R$ 600
Hoje: R$ 11 de R$ 40
```

## 6. Quem escreve: o código, não a IA

A mensagem sai **montada pelo código do 17**, por um modelo fixo com as frases da lista: sem custo de IA, sem número
inventado ou arredondado por ela e sem nada fora da lista. A IA do 17 só entra para reconhecer uma frase que não está
na lista (seção 3), e mesmo aí só escolhe a leitura; os números nunca passam por ela.

## 7. Se a leitura falhar

- **A leitura não respondeu, deu erro ou passou de 10 segundos:** ela manda ao Jean "Não consegui ler o painel agora.
  Tente de novo em alguns minutos." e nada mais: sem número velho, para não parecer o de agora.
- **O aviso técnico** vai ao registro técnico (trava 83), com o tipo da falha, sem o conteúdo; repetir a pergunta é o
  único jeito de tentar de novo (nada fica tentando sozinho).
- **Veio a leitura, mas faltou um campo:** a linha sai com "—", e o resto da mensagem sai normal.
- **O touch point desligado:** a frase segue como hoje (seção 3), sem aviso.

## 8. Entra, sai, lê e grava

| Passo | Entra | Sai | Lê | Grava |
| --- | --- | --- | --- | --- |
| reconhecer | a mensagem do Jean (já conferido pelo 20) | o caminho: resumo ou o de hoje | a lista fixa; o touch point | nada além do que o 17 já registra da conversa com o Jean |
| ler | — | os números, os tipos e as horas | `ml.painel_numeros()` | nada |
| responder | os números | a mensagem ao Jean, pela instância dela na Evolution (trava 78) | — | a mensagem enviada ao Jean, como toda resposta do 17 |

**A permissão no banco:** a leitura é só da credencial que o 17 já usa (o `ml_n8n`); o PUBLIC e o `ml_leitura` não a
executam.

## 9. As mensagens do Jean

| Ação | Mensagens do Jean |
| --- | --- |
| Ver o resumo do painel | 1 (a pergunta); ela responde com 1 mensagem |
| Ligar o resumo, na construção | 2 ("liga geral.painel_whatsapp" e o "pode") |

**Avisos:** nenhum de negócio. Só o técnico, quando a leitura falha (seção 7).

## 10. As travas

- **Trava 70:** a leitura (a `ml.painel_numeros()`) só devolve números, horas e tipos de uma lista fixa; o código só monta
  frases pela lista da seção 4.1. Nunca nome,
  apelido, telefone, texto de conversa, resumo de contato nem o tipo da falha. O teste
  confere a mensagem montada contra essa lista.
- **Só ao Jean** (DEC-061): o 20 confere o número exato antes do 17, e a mensagem vai só a esse chat.
- **Trava 87:** o `geral.painel_whatsapp` nasce desligado e só liga pelo touch point.
- **Trava 83:** a falha vai ao registro técnico, sem o conteúdo.
- **ADR 0009:** as execuções do n8n não guardam o conteúdo da mensagem.

## 11. A construção, depois da aprovação

Concluída pela DEC-499 (`sql/250`, o 17, `testes/banco/250_painel_whatsapp.sql` e
`testes/n8n/painel_whatsapp.mjs`), num PR só, com a ordem: o SQL da permissão da leitura à credencial do 17; o touch point `geral.painel_whatsapp`, desligado;
no 17, a lista fixa das frases, a leitura nova no catálogo da IA, o modelo da mensagem e a falha; o teste da mensagem
contra a trava 70; o manual da secretária do Jean com a pergunta nova; e a troca do "painel" pelo "touch points" na
lista dos touch points (DEC-495).

O que a construção fixou: a conversa pendente que passa na frente da lista fixa é a ordem que espera o "pode" e a
pergunta com opções dos últimos 15 minutos (as conversas pendentes que o 17 guarda; o briefing é do Projeto, e o "resumo"
do "mudar avisos" não está na lista); pela IA, com o touch point desligado, ela responde "O resumo do painel ainda está
desligado. Para ligar, me diga liga geral.painel_whatsapp."; a mensagem sai com os dois-pontos e o "·" das frases da lista
(o "Tirar os sinais" do 17 só tira o emoji dela); a falha vai ao registro de falhas do 01 (`ml.registrar_falha`, só o
tipo `painel_sem_leitura`), que segue a trava 83, e 3 leituras boas seguidas a fecham.

## Questões abertas para o Jean

Nenhuma: a pergunta do "painel" sozinho foi respondida pela DEC-495 (a sugestão).
