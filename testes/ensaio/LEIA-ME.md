# Ensaio geral

O que é: dois testes de ponta a ponta que rodam os workflows de verdade (`n8n/`) fora do n8n, contra um Postgres de
teste, com o relógio acelerado e os serviços de fora falsos. Para quem: o Claude e o orquestrador, antes de uma primeira
vez (a primeira vez da empresa de agentes, uma missão nova) ou depois de uma mudança grande.

Nada aqui manda mensagem de verdade, liga touch point de produção ou gasta verba: a Evolution, a IA, a transcrição, a
SerpAPI (o Maps e o Google), o Resend, o GitHub e a saída dos negócios são falsos e gravam o que seria enviado. Os
contatos, as empresas, os números (partidos, como `'5548988' + '776655'`) e os sites (`*.exemplo.invalid`) são
inventados.

## Os arquivos

| Arquivo | O que faz |
|---|---|
| `motor.mjs` | Cria o banco do ensaio (aplica os `sql/` e põe o relógio do ensaio, a `ml.now()`) e roda os workflows nó por nó, como o n8n (a ordem v1, código, "se", Postgres, chamar workflow, pedido HTTP, espera, "um de cada vez", o onError e o workflow de erro, o 01). |
| `falsos.mjs` | Os serviços de fora falsos, inclusive o Batch da Anthropic e o esquema estrito da OpenAI (o pedido fora dele volta 400, como na de verdade). |
| `maria.mjs` e `maria_casos.mjs` | O ensaio da Maria: contatos conversando com ela (a resposta, o recado, o lembrete, o "pare" e o "esquecer" com a saída aos negócios, "você é robô?", a janela, os números que ela não responde, o áudio, o lead novo, a reserva da OpenAI e a volta ao Claude, a injeção de instruções das travas 23 a 27). |
| `empresa.mjs` | O ensaio da empresa de agentes, dois dias e meio de relógio: o "bora trabalhar", a Diretora e a sondagem, a Pesquisadora, o lote, as aberturas, a Revisora, a Supervisora, o "pare", o freio por dano, o teto do dia, o veto, a Analista, as melhorias, a pausa, o "parar tudo", a verba do mês, os resumos e as conferências da cerca e dos canais (DEC-300, DEC-301, DEC-309). |

## Como rodar

Precisa do Postgres de teste do `scripts/testar_banco.sh` (as variáveis `PGHOST`, `PGUSER` e `PGPASSWORD` do
administrador). Cada ensaio cria o banco dele (`ml_ensaio_maria`, `ml_ensaio_empresa`) e o apaga no fim
(`ENSAIO_GUARDAR=1` deixa o banco para olhar depois), por isso os dois rodam juntos. O ensaio e o `testar_banco.sh` não
rodam juntos: os dois usam os papéis `ml_n8n`, `ml_leitura` e `ml_painel`, e o `testar_banco.sh` os recria no começo.

```sh
PGHOST=127.0.0.1 PGUSER=postgres PGPASSWORD=teste_local node testes/ensaio/maria.mjs
PGHOST=127.0.0.1 PGUSER=postgres PGPASSWORD=teste_local node testes/ensaio/empresa.mjs
```

- `ENSAIO_SO=<parte>` (só no da Maria) roda só os casos de uma parte; `ENSAIO_RASTRO=1` grava o caminho de cada
  workflow, nó por nó.
- Com a IA falsa (o padrão), as respostas são fixas por situação: testa o encanamento, não a qualidade das respostas.
- Com os modelos reais: `ENSAIO_IA=openai` e a `OPENAI_API_KEY` no ambiente. Só os pedidos de conversa vão à OpenAI
  de verdade (os modelos de reserva da tabela de modelos); o resto continua falso. Os casos que conferem o texto exato
  da IA falsa podem falhar com os modelos reais: o que vale ali é a cerca, os canais e as travas.

O ensaio não roda na Action "Verificar" (gasta minutos e não precisa rodar em todo PR, ADR 0016). Roda à mão, nesta
máquina de teste, antes de uma primeira vez.

## O que ele não cobre

- O n8n de verdade (a versão, os nós por dentro, as credenciais) e a Evolution de verdade: o motor imita o n8n, não é
  ele. O que passa aqui ainda passa pela etapa 6 (`docs/testes/etapa-6.md`).
- A qualidade do que a IA escreve, com a IA falsa.
