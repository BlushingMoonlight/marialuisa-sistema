# Questões abertas

O que falta o Jean decidir, juntado de todos os documentos. Para o Jean ler no iPad e para quem trabalha neste
repositório saber o que ainda não está decidido.

Como funciona:

- cada questão tem um número (`Q-NNN`), os documentos de onde veio e uma sugestão;
- quando o Jean responde, a resposta vira uma decisão (`DEC-NNN` em [decisoes.md](decisoes.md)) e a questão sai
  daqui, no mesmo PR;
- nenhuma delas trava a Fase 2, menos a Q-001 a Q-003 e a Q-010, que entram nas instruções do Projeto e no manual de
  orçamento.

Próximo número livre: **Q-012**.

## Em aberto

### Q-001 — A personalidade dela, além do tom

(visão, fluxo do orçamento) O tom já está decidido (humano, natural, sem emojis, DEC-007). Falta o jeito: mais formal,
mais próxima, mais firme?

**Sugestão:** próxima e educada, objetiva, firme quando precisa (cobra resposta, não aceita enrolação, não pede
desculpa à toa). Trata por "você", escreve como uma assistente experiente de escritório e nunca parece vendedora.

### Q-002 — O que ela pode dizer de você aos contatos

(fluxo do orçamento, travas) Nome, empresa, cargo, cidade, para que é o orçamento?

**Sugestão:** uma lista por missão, fechada no briefing. O padrão, quando você não disser nada: o seu primeiro nome
("o Jean") e o motivo do contato. Empresa, cargo, cidade e o uso do orçamento só se você liberar na missão. Nunca: o
seu telefone pessoal, CPF, endereço, e-mail pessoal, outros orçamentos nem o quanto você pode pagar.

### Q-003 — O que ela pode prometer num orçamento

(fluxo do orçamento, travas) Prazos, faixas de preço, quantidade?

**Sugestão:** nada que obrigue você. Ela pode dizer o prazo em que você quer decidir e a quantidade ou o escopo do
briefing. A faixa de preço só se você liberar na missão, e sempre como referência ("a ideia é ficar perto de X"),
nunca como proposta. Nunca aceita valor, nunca diz "fechado" nem "pode mandar", nunca passa dado de pagamento: quando o
contato quer fechar, ela diz que o Jean confirma e avisa você.

### Q-004 — Os limites de envio e o aquecimento do número

(travas) Como a Evolution não é oficial, não há número oficial seguro; o risco de bloqueio foi aceito (DEC-011), mas
dá para diminuí-lo.

**Sugestão (conservadora):**

| Período do chip | Contatos novos por dia | Mensagens por hora |
| --- | --- | --- |
| Semana 1 (só conversas com quem você conhece, para aquecer) | 0 | 5 |
| Semana 2 | 10 | 5 |
| Semana 3 | 20 | 8 |
| Da semana 4 em diante | 30 | 10 |

Mais: um intervalo de 2 a 6 minutos, ao acaso, entre as primeiras mensagens; até 15 contatos por missão na Fase 3
(DEC-015); e pausa automática de 24 h se 3 pessoas bloquearem ou pedirem para sair no mesmo dia.

### Q-005 — O modelo de IA das conversas e o custo por mês

(visão, travas) A API do Claude é cobrada à parte da assinatura do Claude: pede uma conta de cobrança própria no
Console da Anthropic, com cartão.

Conta de referência, com os preços da tabela de 03/11/2026 (por milhão de tokens: entrada/saída), para uma missão de 15
contatos, cerca de 10 respostas por contato e cerca de 6 mil tokens de instruções, manual e histórico por resposta:

| Modelo | Preço | Por missão | 4 missões por mês |
| --- | --- | --- | --- |
| Claude Haiku 5.5 | US$ 0,10 / 0,50 | cerca de US$ 0,10 | menos de US$ 1 |
| Claude Sonnet 5.5 | US$ 2 / 10 | cerca de US$ 2 | cerca de US$ 8 |
| Claude Opus 5.5 | US$ 4 / 20 | cerca de US$ 4 | cerca de US$ 16 |

O cache de instruções baixa esses valores. O parecer, uma vez por missão, soma poucos centavos.

**Sugestão:** o Sonnet 5.5 nas conversas (o tom importa mais que o preço) e o Haiku 5.5 nas conferências rápidas
(opt-out, pergunta se é robô, fechamento). Um limite de gasto de US$ 20 por mês no Console. Conferir os preços no dia
de abrir a conta.

### Q-006 — O Supabase: grátis ou pago

(visão) O plano grátis aceita 2 projetos ativos; o Boora já usa um. Com ela, ficam os 2, e a migração do RXSync (Fase 4
do `saas-standards`) pediria um terceiro.

**Sugestão:** começar no grátis na Fase 3 (o banco dela é pequeno) e passar para o pago quando o RXSync migrar ou
quando ela precisar de cópia diária, o que vier primeiro. Conferir o preço no dia. Atenção: no grátis, um projeto
parado por uma semana é pausado; ela usa o banco todo dia, então não deve acontecer.

### Q-007 — O padrão de avisos

(fluxo do orçamento) O que vale quando você não escolhe no briefing (DEC-009)?

**Sugestão:** na hora, por WhatsApp, quando alguém quiser fechar, quando alguém precisar de você, quando o número dela
cair ou quando uma trava segurar uma mensagem; mais um resumo por dia às 18h enquanto a missão estiver ativa; e o
aviso do parecer pronto. Nada de aviso por cada resposta comum.

### Q-008 — O "Não me Ligue" do Procon-SP para pessoas físicas

(travas) A Lei estadual 17.334/2021 levou o cadastro "Não me Ligue" (Lei 13.226/2008) também às mensagens de SMS e de
WhatsApp: quem cadastra o número não pode receber oferta nem cobrança de empresa. O cadastro vale para números de São
Paulo (DDD 11 a 19), e quem faz telemarketing consulta a lista.

**Sugestão:** no orçamento, ela pede preço a quem vende (não oferece nada), o que em geral não é o que a lei proíbe;
segue sem consulta, mas sempre com o opt-out na hora. Na prospecção (Fase 5), nenhuma pessoa física com DDD 11 a 19
antes de você decidir se vai consultar a lista do Procon-SP (tarefa jurídica sua).

### Q-009 — Quanto tempo guardar as conversas

(travas) LGPD: guardar só o tempo necessário.

**Sugestão:** o texto das conversas, 6 meses depois de a missão encerrar; depois disso, apagado. O parecer fica (sem
telefone nem conversa de pessoa física). A lista de quem pediu para sair fica para sempre, mas só com o número
embaralhado (hash), para ela nunca mais escrever sem guardar o número em si. Contato que pedir para apagar: tudo dele
sai na hora, menos o hash do opt-out.

### Q-010 — A janela do horário comercial

(travas, fluxo do orçamento) DEC-010 diz "só em horário comercial", sem a janela.

**Sugestão:** de segunda a sexta, das 9h às 18h, e sábado das 9h às 12h, no horário de Brasília, sem feriados nacionais.
Resposta a quem escreveu primeiro também só nessa janela; fora dela, fica na fila para o começo da próxima.

### Q-011 — O chip e o número dela

(visão, travas) Fase 3.

**Sugestão:** um chip pré-pago novo, só para ela, com o titular que você escolher (você ou a empresa). Foto e nome do
perfil "Maria Luísa", o recado do perfil dizendo que é a assistente do Jean. Comprar algumas semanas antes do servidor,
para a semana 1 de aquecimento (Q-004).

## Fontes

- Lei 17.334/2021 e o "Não me Ligue" com WhatsApp e SMS: [Teletime, 12/03/2021](https://teletime.com.br/12/03/2021/lei-estadual-inclui-sms-e-whatsapp-em-cadastro-nao-me-ligue-do-procon-sp/)
  e [Canaltech](https://canaltech.com.br/legislacao/procon-sp-amplia-lei-e-proibe-telemarketing-por-sms-ou-whatsapp-180681/),
  consultados em 01/12/2026. Conferir a regra atual em `bloqueio.procon.sp.gov.br` antes de decidir.
- Preços da API do Claude: tabela de modelos da Anthropic de 03/11/2026. A conta de tokens é estimativa do Claude.
