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
| `maria.mjs` e `maria_casos.mjs` | O ensaio da Maria: contatos conversando com ela (a resposta, o recado, o lembrete, o "pare" e o "esquecer" com a saída aos negócios, "você é robô?", a janela, os números que ela não responde, o áudio, o lead novo, a reserva da OpenAI e a volta ao Claude, a injeção de instruções das travas 23 a 27, o aviso de IA em dois balões com uma apresentação só, os eventos atrasados do RXSync sem mensagem a quem já conversa nem pelo evento de 4 dias, o aviso de lead com a marca, o nome, o final do número e a frase da pessoa, sem supor o gênero, a citação pelo WhatsApp do Jean só da conversa daquele contato, a resposta curta do Jean lida com a conversa recente, o incidente de 07/12/2026: a oferta do Jean que ela não desdiz, com a correção esperando o "pode", a conversa segurada pelo Projeto na hora, que a escalada liberada não solta e o "retomar" solta sem retomar a missão, respondendo à última mensagem da pessoa, e a resposta ao lead quente relida antes de sair, refeita com o recado do Jean e aprovada por ele; quem só pediu a resposta e pede para ser chamado amanhã às 15h recebe só aquele retorno, na hora, e nada da cadência nem antes nem depois, e o pedido para 24/12 sai no próximo dia útil (DEC-521, DEC-590); e a prévia do teste de aceite: o lead do site que pede a demonstração anda sozinho até o link do teste grátis, sem nenhuma mensagem do Jean; e os defeitos de 14/12/2026: com a missão pausada, o Jean sabe na hora por que a pessoa ficou sem resposta, e a resposta dele à pergunta sai com as palavras dele; e a Q-API-5 da RXSync: a clínica que já contratou, "No ar" e "em dia" pela porta de leitura da RXSync, não recebe o teste acabando, DEC-439). |
| `corte.mjs` | O texto fixo de antes e o de agora, no Claude de verdade: 16 casos inventados, quantas respostas cumprem e o veredito; sem a chave, só o tamanho (DEC-576). Não usa banco. |
| `retornos.mjs` | O 2º e o 3º retorno da venda da RXSync (DEC-603), no Claude de verdade: 5 conversas inventadas que pararam, o 3º escrito em cima do 2º, com os defeitos que dá para conferir e todos os textos, para ler; sem a chave, só o tamanho. Não usa banco. |
| `empresa.mjs` | O ensaio da empresa de agentes, dois dias e meio de relógio: o "bora trabalhar", a Diretora e a sondagem, a Pesquisadora, o lote, as aberturas, a Revisora, a Supervisora, o "pare", o freio por dano, o teto do dia, o veto, a Analista, as melhorias, a pausa, o "parar tudo", a verba do mês, os resumos e as conferências da cerca e dos canais: o alarme pelos dois, o do negócio só pelo WhatsApp, e nada preso na fila (DEC-301, DEC-522, DEC-536). |

## Como rodar

Precisa do Postgres de teste do `scripts/testar_banco.sh` (as variáveis `PGHOST`, `PGUSER` e `PGPASSWORD` do
administrador). Cada ensaio cria o banco dele (`ml_ensaio_maria`, `ml_ensaio_empresa`) e o apaga no fim, também se o
script cair ou for parado (`ENSAIO_GUARDAR=1` deixa o banco para olhar depois), por isso os dois rodam juntos. O da
Maria leva uns 5 minutos; o da empresa, uns 30 (o relógio anda minuto a minuto na janela). O ensaio e o
`testar_banco.sh` não rodam juntos: os dois usam os papéis `ml_n8n`, `ml_leitura` e `ml_painel`, e o `testar_banco.sh` os recria no começo.

```sh
PGHOST=127.0.0.1 PGUSER=postgres PGPASSWORD=teste_local node testes/ensaio/maria.mjs
PGHOST=127.0.0.1 PGUSER=postgres PGPASSWORD=teste_local node testes/ensaio/empresa.mjs
```

- **A regra (DEC-329):** depois de cada correção, rode só os casos afetados (`ENSAIO_SO="parte do nome"` no
  `maria.mjs`); o ensaio completo da Maria e o da empresa (uma sequência de dias, que não se divide) rodam uma vez, no
  fim, no topo da pilha.
- `ENSAIO_SO=<texto>` (só no da Maria) roda só os casos com esse texto no nome (vários, separados por vírgula);
  `ENSAIO_RASTRO=1` mostra os nós rodados no caso que falhou (no da empresa, os da pesquisa do dia 1).
- `ENSAIO_PEDIDOS=<arquivo>` grava cada pedido à IA (as instruções, o esquema, o modelo, quem pediu), uma linha JSON por
  pedido, sem a conversa; o `node scripts/medir_cache.mjs <arquivo>` mede o cache de prompt sobre ele (DEC-330).
- Com a IA falsa (o padrão), as respostas são fixas por situação: testa o encanamento, não a qualidade das respostas.
- Com o Claude de verdade: `ENSAIO_IA=anthropic` e a `ANTHROPIC_API_KEY` no ambiente (DEC-576); os lotes continuam falsos.
- **O corte do texto fixo** (`corte.mjs`, DEC-576): os mesmos casos inventados, com o texto de antes e com o de agora, no modelo da conversa. Pelo
  iPad, é a Action "Ensaio do texto da IA", com o segredo `ENSAIO_ANTHROPIC_API_KEY` deste repositório.
- **Os retornos** (`retornos_casos.mjs`): sem chave no GitHub, pelo workflow 87, que usa a IA da Maria dentro do n8n (DEC-604). Com uma chave, também pelo
  `retornos.mjs` e pela mesma Action, com o ensaio "retornos".
- Com a OpenAI: `ENSAIO_IA=openai` e a `OPENAI_API_KEY` no ambiente. Só os pedidos de conversa vão à OpenAI
  de verdade (os modelos de reserva da tabela de modelos); o resto continua falso. Os casos que conferem o texto exato
  da IA falsa podem falhar com os modelos reais: o que vale ali é a cerca, os canais e as travas.

O ensaio não roda na Action "Verificar" (gasta minutos e não precisa rodar em todo PR, ADR 0016). Roda à mão, nesta
máquina de teste, antes de uma primeira vez.

## O que ele não cobre

- O n8n de verdade (a versão, os nós por dentro, as credenciais) e a Evolution de verdade: o motor imita o n8n, não é
  ele. O que passa aqui ainda passa pela etapa 6 (`docs/testes/etapa-6.md`).
- A qualidade do que a IA escreve, com a IA falsa.
- Os números do Postgres (bigint e numeric) voltam como número no ensaio; no n8n voltam como texto. Um nó que compara
  um id com `===` pode passar aqui e falhar lá.
- O motor imita o n8n no que os workflows daqui usam: o `require` do nó de código só dá o `crypto`, e o `fetch` só sai
  da máquina para a OpenAI ou a Anthropic, com o `ENSAIO_IA` de cada uma. O "seguir com erro" do pedido HTTP vale para o nó inteiro, não para
  cada item. O Switch (as regras) manda cada item à primeira regra que bate, ou à saída extra.
- O workflow chamado sem esperar (`waitForSubWorkflow: false`) roda inteiro antes de quem chamou seguir; no n8n, os dois
  correm juntos.
