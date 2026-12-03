# O CRM da Maria Luísa: etapas, próximo passo, retornos, pontuação, duplicados, histórico, reativação e limites legais

O que é / para quem: a pesquisa que embasa o fluxograma do CRM próprio da Maria Luísa (sem tela; ela sabe em que pé
está cada contato e quando voltar, e o Jean só conta o que aconteceu fora dela e pergunta). Para a sessão que escreve o
fluxo em `docs/fluxo/` e para o Jean.

Data da pesquisa: 03/12/2026. Pesquisa, não parecer jurídico.

Método: 34 buscas na web e 29 aberturas de página (2 voltaram "não encontrada" e 2 eram redirecionamentos, abertos em
seguida), mais a leitura do texto do guia da ANPD sobre legítimo interesse. Quando um número veio só do resumo de uma
busca, sem eu abrir a página, isso está escrito ao lado. Não repito o que já está em
[`whatsapp_frio.md`](whatsapp_frio.md), [`limites_legais.md`](limites_legais.md), [`base_vendas.md`](base_vendas.md) e
[`relatorio.md`](relatorio.md): cito esses arquivos.

Legenda: **[OFICIAL]** = lei, autoridade ou a própria Meta; **[PRODUTO]** = documentação de como um CRM funciona (fato
sobre o produto, não recomendação); **[FORNECEDOR]** = opinião ou número de quem vende software de vendas, sem método
aberto; **[DADO]** = número com amostra ou base declarada (mesmo que de fornecedor).

---

## 1. As etapas do funil B2B, antes e depois do lead

### Takeaway
Os CRMs grandes separam duas coisas: **a etapa da pessoa ou empresa** (quem ainda não respondeu, quem respondeu, quem
está qualificado) e **a etapa do negócio** (reunião, proposta, negociação, ganho, perdido). A passagem de uma para a
outra é a qualificação: no HubSpot, "qualificado" e "desqualificado" são sempre marcados por alguém, nunca
automaticamente; o resto anda sozinho pelos eventos (mandou mensagem, recebeu resposta). Ganho e perdido são finais, e
perdido leva **um motivo, de uma lista fechada e curta**. Não há lista universal de motivos; as mais usadas giram em
torno de fora do perfil, preço ou orçamento, concorrente, sem contato ou sem retorno, sem prioridade ou momento, e "sem
decisão".

### Cited Findings
- **[PRODUTO]** HubSpot, etapas da pessoa (lifecycle stage), por padrão: Subscriber, Lead, MQL ("qualificado pelo
  marketing como pronto para vendas"), SQL ("qualificado pelo time de vendas como cliente em potencial"), Opportunity
  ("associado a um negócio"), Customer ("com pelo menos um negócio fechado"), Evangelist e Other. As mudanças
  automáticas só andam para a frente; voltar exige apagar o valor e marcar de novo. — [HubSpot, Use lifecycle stages,
  atualizado em 20/10/2026](https://knowledge.hubspot.com/records/use-lifecycle-stages)
- **[PRODUTO]** HubSpot, objeto "Lead" (a etapa de prospecção antes do negócio): New → Attempting (quando o dono manda
  e-mail, liga, registra atividade, marca reunião ou cria tarefa) → Connected (quando o lead responde ou a ligação é
  registrada como "conectada") → Qualified ou Disqualified, que "precisam ser atualizados manualmente". — [HubSpot, View
  a lead record, atualizado em 30/09/2026](https://knowledge.hubspot.com/records/view-a-lead-record)
- **[PRODUTO]** O HubSpot abre a criação do negócio quando o lead vira Qualified e pede um motivo quando vira
  Disqualified (anúncio na comunidade; visto só no resumo da busca, sem data conferida). —
  [HubSpot Community](https://community.hubspot.com/t5/Releases-and-Updates/Live-Lead-Management-in-Prospecting-Workspace/bc-p/1045528)
- **[PRODUTO]** Pipedrive: por padrão, o motivo de perda é texto livre; o administrador pode criar uma lista fechada (até
  100 motivos) e manter ou não o texto livre ao lado; ao marcar como perdido, o sistema pede o motivo. —
  [Pipedrive, Lost reasons, sem data](https://support.pipedrive.com/en/article/lost-reasons)
- **[FORNECEDOR]** RD Station (e-book sobre motivos de perda): um motivo por negócio perdido; lista padronizada no CRM,
  criada pelo gestor, revista de tempos em tempos; motivos "um pouco genéricos", divididos só quando a diferença importa
  para a análise. Exemplos: "Oportunidade fora do perfil", "Concorrência de preço / de produto / de suporte", "Preço",
  "Falta de orçamento", "Não consegui contato", "Não compareceu à reunião", "Cliente não deu retorno sobre a proposta",
  "Cliente não viu valor na oferta", "Empresa sem estrutura para receber a solução", "Não considera o investimento uma
  prioridade". — [RD Station, e-book Motivos de perda, revisão out/2024](https://www.rdstation.com/blog/materiais-educativos/ebooks/ebook-motivos-de-perda-crm/)
- **[FORNECEDOR]** Exact Sales lista como razões para tirar o lead da cadência: não respondeu a nenhuma etapa, disse que
  não tem interesse ou pediu para não ser contatado, contato inválido, fora do perfil ideal. —
  [Exact Sales, Fluxo de cadência, 23/04/2025](https://www.exactsales.com.br/fluxo-de-cadencia)
- **[FORNECEDOR]** "Sem decisão" costuma ser o maior grupo de perdas: 40% a 60% segundo a Challenger e uma análise da
  DCM Insights; numa pesquisa antiga da Forrester com 180 vendedores de TI, 43% das perdas foram "perdeu a verba ou sem
  decisão". O relatório da Winsight diz que o motivo que o vendedor registra difere do motivo real do comprador em 50% a
  70% dos casos. Tudo visto só nos resumos das buscas; a página da Forrester voltou "não encontrada". —
  [Corporate Visions / Winsight, 2025](https://corporatevisions.com/wp-content/uploads/2025/07/Stalled-Deals-Winsight.pdf),
  [RAIN Group](https://www.rainsalestraining.com/blog/no-decision-still-blocks-revenue)

### Inferências
- Para a Maria Luísa, duas trilhas bastam, como no HubSpot: **a do contato** (frio → tentando → respondeu → qualificado
  ou desqualificado) e, quando qualificado, **a do negócio** (reunião marcada → proposta → negociação → ganho ou
  perdido). MQL e SQL não fazem sentido aqui: não há time de marketing separado do de vendas. "Interessado" ocupa o
  lugar dos dois.
- Entrada e saída propostas (raciocínio meu, para o fluxograma):
  - **Frio**: entra quando o contato é criado com a origem registrada (DEC-010). Sai na 1ª mensagem enviada.
  - **Tentando**: entra na 1ª mensagem. Sai na 1ª resposta, num pedido de parar ou no fim da cadência sem resposta
    (vai para perdido, motivo "sem resposta").
  - **Respondeu**: qualquer resposta que não seja recusa. Sai quando ela sabe se há interesse e se o contato está no
    perfil.
  - **Interessado** (qualificado): há uma dor que o produto resolve e a pessoa aceita dar o próximo passo. Como no
    HubSpot, a qualificação é uma decisão explícita, registrada com o porquê, e não um efeito colateral.
  - **Reunião marcada**: há data e hora confirmadas pelo contato. Sai quando a reunião acontece (o Jean conta) ou cai.
  - **Proposta**: o Jean disse que a proposta foi ou deve ir. Sai na resposta à proposta.
  - **Negociação**: há conversa sobre valor, prazo ou condição (sempre do Jean, DEC-002).
  - **Ganho** e **perdido**: finais; só o Jean marca ganho (fechamento é dele); perdido exige motivo.
- Uma lista de motivos de perda curta, que cabe para a AVX e para o RXSync: fora do perfil; sem resposta; pediu para
  não ser contatado; agora não (momento); preço ou orçamento; escolheu outro fornecedor; já tem solução e não quer
  trocar; não viu valor; sem decisão (sumiu depois da proposta); contato inválido. "Pediu para não ser contatado" é
  diferente dos outros: tira a pessoa de toda campanha futura (capítulo 8).
- Como o motivo registrado pelo vendedor erra muito (Winsight), vale guardar junto do motivo a frase do contato que o
  justifica (como dado de terceiro, não instrução).
- Na missão de orçamento (ela é a compradora), as etapas são outras: pedido enviado → respondeu → orçamento recebido →
  escolhido ou descartado. A mesma estrutura serve, com outra lista de etapas.

### Gaps
- Não achei uma lista padrão de fábrica de motivos de perda do RD Station CRM nem do HubSpot.
- Não abri a página da Forrester (voltou 404) nem o estudo da Challenger; os percentuais de "sem decisão" ficam como
  indicação, não como dado.
- Não achei fonte brasileira com a distribuição dos motivos de perda em vendas para clínicas ou arquitetos.

---

## 2. Sempre um próximo passo com data, e a higiene do pipeline

### Takeaway
A regra "nenhum negócio sem a próxima atividade" é o centro do Pipedrive (venda baseada em atividade): ao concluir uma
atividade, ele pede a próxima. Ela não é uma trava do produto, e sim um hábito que o produto empurra. Para o negócio
parado, os CRMs não dão um número: cada etapa tem o seu limite em dias, que a empresa escolhe. Os exemplos publicados
ficam entre 15 e 45 dias por etapa (Salesforce) e o "apodrecimento" do Pipedrive conta dias sem nenhuma atualização.

### Cited Findings
- **[PRODUTO]** Pipedrive: "you'll always be prompted to add the next activity as you complete those already
  scheduled"; "An activity is anything that moves your deals towards closing"; "You can't control the outcome of deals.
  You can only control the actions that push deals to close." —
  [Pipedrive, Activities & goals, sem data](https://www.pipedrive.com/en/features/activities-goals)
- **[PRODUTO]** Pipedrive, "Rotting": em cada etapa, a empresa escolhe em quantos dias sem atualização o negócio fica
  "podre" (marcado em vermelho). Concluir atividade, anotar, anexar e trocar e-mail zeram a contagem; marcar uma
  atividade nova ou mudar valor, data prevista ou campos devolve o negócio ao normal. A data da próxima atividade **não**
  conta: um negócio com atividade marcada para muito longe pode apodrecer. A página não dá um valor padrão. —
  [Pipedrive, The Rotting feature, sem data](https://support.pipedrive.com/en/article/the-rotting-feature.md)
- **[PRODUTO]** Salesforce (Trailhead): a oportunidade parada é a que passou do limite de dias na etapa atual (campo
  "Stage Duration"), com limites escolhidos pela liderança. Exemplo: 30 dias em Qualificação, 45 em Descoberta, 15 em
  Proposta e 30 em Negociação. A página diz que oportunidades estagnadas são "cerca de 10 a 15 por cento" do pipeline
  médio, sem fonte. — [Trailhead, Identify Stuck Sales Deals, sem data](https://trailhead.salesforce.com/content/learn/modules/sales-deal-acceleration/identify-stuck-sales-deals)
- **[PRODUTO]** O Trailhead recomenda que o gestor reveja os negócios parados nas conversas individuais e rode o
  relatório a cada trimestre para comparar com uma linha de base (visto no resumo da busca). —
  [Trailhead, Get Deals Back on Track](https://trailhead.salesforce.com/content/learn/modules/sales-deal-acceleration/get-deals-back-on-track)
- **[FORNECEDOR]** No Salesforce, o campo "Next Step" costuma ser obrigatório por regra de validação para passar da
  etapa de prospecção (exemplos com no mínimo 10 ou 20 letras); praticantes alertam que o campo obrigatório vira "follow
  up next week" se não houver um padrão de qualidade (visto só nos resumos da busca). —
  [Salesforce Ben](https://www.salesforceben.com/salesforce-opportunity-best-practices/)

### Inferências
- Para uma IA, a regra pode ser uma trava de verdade, não só um hábito: **todo contato ou negócio aberto tem sempre um
  próximo passo com data**, e o que fechar sem próximo passo tem de estar em ganho, perdido ou "agora não, voltar em
  [data]". O vigia diário procura os abertos sem próximo passo.
- O próximo passo tem dono: ela (mandar o 2º retorno no dia X) ou o Jean (fazer a reunião, mandar a proposta). O que é
  do Jean e passou da data vira uma pergunta curta a ele, não uma mensagem ao contato.
- O "próximo passo" tem de ser concreto (ação + data + dono), justamente pelo alerta do "follow up next week".
- Prazo de "parado" por etapa (ponto de partida para testar, sem fonte própria): na prospecção, a cadência já decide
  (capítulo 3); depois da resposta, 7 dias sem movimento em "respondeu" ou "interessado"; 14 dias em "proposta" ou
  "negociação". O ciclo de venda da AVX é mais longo que o do RXSync, então os prazos podem ser por produto.
- A pergunta do Jean "como estão os leads?" se responde quase toda com estes dados: quantos em cada etapa, quais estão
  parados e quais próximos passos são dele.

### Gaps
- Não achei documento oficial do Pipedrive, do HubSpot ou do Salesforce que fixe um número de dias para "parado".
- Não achei dado brasileiro sobre o tempo médio em cada etapa para SaaS de clínica nem para automação residencial.

---

## 3. Cadências de retorno no WhatsApp e no e-mail B2B

### Takeaway
Os dados de e-mail e de sequência multicanal (fora do Brasil) dizem: a maior parte das respostas vem nos primeiros toques
(metade nos dois primeiros, na base da Outreach), a primeira resposta exige em média 4,8 toques em 2026, e os
fornecedores recomendam de 6 a 12 toques em até 21 dias. **Isso não vale para o WhatsApp frio de um número comum**: lá
cada mensagem sem resposta pesa no risco de bloqueio e no limite mensal que a Meta testa. A recomendação já fechada em
[`relatorio.md`](relatorio.md) (1 mensagem + no máximo 2 retornos, até o dia 7 a 10; "agora não" volta uma vez depois de
30 dias) continua a mais prudente. O que esta pesquisa acrescenta: separar três situações (nunca respondeu, respondeu e
sumiu, pediu para voltar numa data) e a mensagem de encerramento.

### Cited Findings
- **[DADO, FORNECEDOR]** Outreach (relatório "Icebox", dados anonimizados da plataforma, sem tamanho de amostra
  declarado): 4,8 toques até a primeira resposta em 2026 (3,2 em 2022); 7,4 toques até marcar reunião; metade das
  respostas vem nos dois primeiros toques; 3% de resposta no 1º toque, caindo a cada toque; sequências de 4 a 6 passos
  tiveram o melhor resultado, as de 1 a 3, de 2% a 4%; 33% das respostas em 24 horas e 62% na primeira semana;
  multicanal 7% contra 5% só de e-mail. — [Outreach, The Icebox, 29/05/2026, modificado em 21/07/2026](https://www.outreach.ai/resources/blog/the-icebox-the-inside-scoop-on-cold-calling-and-emailing)
- **[FORNECEDOR]** Gong: cadência de "cerca de seis a 12 pontos de contato", em pelo menos dois canais; o exemplo B2B
  tem 9 passos e termina com um e-mail de encerramento ("break-up"); depois dele, voltar em seis meses ou um ano se a
  venda ainda parecer possível. — [Gong, Sales cadence, 25/04/2023, modificado em 04/03/2026](https://www.gong.io/blog/sales-cadence)
- **[DADO, FORNECEDOR]** Gong, análise de "milhões" de e-mails frios: o retorno do tipo "não tive resposta" aumenta a
  taxa de resposta, mas reduz em 14% as reuniões marcadas. — [Gong, Cold email stats, 20/10/2021, modificado em
  04/03/2026](https://www.gong.io/blog/cold-email-stats)
- **[FORNECEDOR]** HubSpot defende o e-mail de encerramento: curto, para reviver o negócio ou liberar o vendedor; o time
  de um gerente da HubSpot vê 33% de resposta a ele (relato de um time, não estudo). —
  [HubSpot, Leslie Ye, atualizado em 24/06/2024](https://blog.hubspot.com/sales/dont-send-breakup-emails)
- **[FORNECEDOR, Brasil]** Exact Sales: a cadência não deve passar de 21 dias desde o primeiro contato; de 6 a 12
  tentativas em 10 a 15 dias, conforme o perfil; o exemplo B2B tem 7 ações em 12 dias; quem não respondeu a nenhuma
  etapa vai para nutrição com conteúdo mais leve, em vez de ser apagado. —
  [Exact Sales, 23/04/2025](https://www.exactsales.com.br/fluxo-de-cadencia)
- **[FORNECEDOR, Brasil]** RD Station (blog) fala em primeiro contato em menos de 30 minutos e resposta que costuma vir
  "na 8ª a 10ª abordagem" (visto só no resumo da busca; não é dado do Panorama). —
  [RD Station, Panorama 2026](https://www.rdstation.com/pesquisas/panoramas-rd-station/edicao-2026/introducao/)
- **[FORNECEDOR, WhatsApp]** Os fornecedores de WhatsApp sugerem menos toques que os de e-mail: SocialHub, D+1, D+3 e
  D+7, no máximo 3 a 4 retornos por lead; Mercately, parar depois de 2 ou 3 tentativas sem reação e nunca mandar mais de
  uma mensagem por intervalo sem resposta (vistos só nos resumos da busca). —
  [SocialHub](https://www.socialhub.pro/blog/frequencia-mensagens-whatsapp-business-quantas-vezes-semana/),
  [Mercately](https://blog.mercately.com/en/whatsapp-customer-follow-up)
- Já citados em outros arquivos, sem repetir aqui: Belkins (e-mail, os passos 2 a 6 trouxeram 58,6% das respostas, faixa
  útil de 3 a 5 passos) em [`base_vendas.md`](base_vendas.md), cap. 6; Agendor (3 tentativas, 2 a 3 dias) e SocialHub
  (10 toques em 21 dias) em [`whatsapp_frio.md`](whatsapp_frio.md), cap. 3; o limite mensal de mensagens sem resposta
  testado pela Meta desde out/2025 (TechCrunch) no mesmo capítulo.

### Inferências
- **Nunca respondeu**: a cadência do [`relatorio.md`](relatorio.md): mensagem 1 (dia 0), retorno 1 (por volta do dia 3,
  outro ângulo), retorno 2 de encerramento (dia 7 a 10). O encerramento é curto, deixa a porta aberta e não cobra
  ("volto só uma vez"); o dado da Gong sugere evitar o "não tive resposta". Depois, perdido com motivo "sem resposta" e
  uma reativação possível só muito depois (capítulo 7). Os 6 a 12 toques dos fornecedores de e-mail **não** se aplicam:
  são multicanal e não sofrem o risco de bloqueio do número.
- **Respondeu e sumiu**: a conversa já existe, então o retorno é menos arriscado (a pessoa já falou com ela). Proposta:
  retomar no dia 2 ou 3 úteis, com uma pergunta fácil ligada ao que a pessoa disse; um segundo retorno no dia 7; depois,
  pausa e um último em 30 dias. Se a pessoa sumiu depois da proposta, o retorno é do Jean decidir (valor e condição são
  dele).
- **Pediu "me chama em março"**: não é sumiço, é um compromisso. Ela registra a data pedida como o próximo passo,
  confirma em uma frase ("combinado, te procuro no começo de março") e não manda nada antes. Na data, uma mensagem que
  cita o pedido. Sem resposta, um retorno só, e encerra.
- O que muda da 1ª à última: a 1ª se apresenta e pergunta; a do meio traz um ângulo novo (um fato real do contato ou um
  benefício diferente), nunca "só passando"; a última avisa que é a última e oferece a saída.
- Sempre em horário comercial do contato (DEC-026) e parando na primeira recusa (DEC-010).
- A Maria Luísa vai gerar o primeiro número sério: a resposta por toque (1º, 2º, 3º) separada por nicho. O CRM precisa
  guardar o número do toque em cada mensagem para isso.

### Gaps
- Não achei os números da Meetime (o "estudo de 70 milhões de atividades" e o "benchmark de 8 a 9 tentativas" aparecem
  só citados por terceiros, sem o documento original) nem da Ramper. Não achei dado da Salesloft que eu tenha aberto (só
  guias de 2021 e uma reportagem de 2026 sobre ligar junto com o e-mail).
- Não há dado público de resposta por toque no WhatsApp frio B2B no Brasil (já dito em
  [`whatsapp_frio.md`](whatsapp_frio.md)).
- Não achei dado sobre o melhor intervalo de retorno para quem respondeu e sumiu, nem para o "me chama em [data]".

---

## 4. Pontuação ou temperatura do lead

### Takeaway
O conselho que se repete (HubSpot no produto, RD Station no blog) é **separar dois eixos**: o perfil (quem é: o
"fit") e o interesse ou engajamento (o que fez). Uma nota só mistura os dois e esconde o porquê. Para quem não tem dados,
a RD Station recomenda poucos critérios (2 a 4), pesos iguais e ajuste mensal. O BANT (orçamento, autoridade,
necessidade, prazo) ainda serve como roteiro de perguntas, mas é criticado como interrogatório e como filtro que descarta
cedo demais.

### Cited Findings
- **[PRODUTO]** HubSpot: nota de perfil ("fit", pelos campos: região, porte, setor), nota de engajamento (pelos eventos:
  cliques, reuniões, formulários) e nota combinada. Faixas: perfil de A (alto) a C (baixo) e engajamento de 1 (alto) a 3
  (baixo), por exemplo "C1" para pouco perfil e muito engajamento. O engajamento pode perder uma porcentagem com o tempo
  ("decay"). — [HubSpot, Build lead scores, atualizado em 16/11/2026](https://knowledge.hubspot.com/scoring/build-lead-scores)
- **[FORNECEDOR, Brasil]** RD Station: "Recomendamos que os aspectos observados sejam 'perfil' e 'interesse'"; a nota
  única "acaba misturando características do Lead com a interação dele com sua empresa". Sem dados de clientes:
  definir o perfil ideal, fazer "algo mais qualitativo, como uma entrevista com o time de Vendas e com alguns clientes",
  começar com 2 a 4 critérios e pesos iguais, rever todo mês. No exemplo, o perfil D não vai para vendas e fica em
  nutrição. — [RD Station, Lead Scoring, atualizado em 05/11/2026](https://www.rdstation.com/blog/marketing/o-que-e-lead-scoring/)
- **[FORNECEDOR]** Pipedrive sobre o BANT: criado pela IBM nos anos 1950; críticas: assume um só decisor, trata
  orçamento como barreira, e vira interrogatório quando usado como lista. Alternativas: CHAMP (desafios, autoridade,
  dinheiro, prioridade), ANUM, FAINT, MEDDIC (para vendas complexas), GCPT. —
  [Pipedrive, BANT, 31/01/2026, modificado em 09/09/2026](https://www.pipedrive.com/en/blog/bant)
- **[FORNECEDOR]** Bitrix24 alerta que cinco ou seis faixas de nota parecem organizadas, mas confundem na prática (visto
  só no resumo da busca). — [Bitrix24](https://www.bitrix24.com/articles/lead-scoring-without-guesswork-build-rules-trust.php)

### Inferências
- Sem volume para um modelo estatístico, uma nota em pontos é falsa precisão. O razoável é uma **temperatura por regra**,
  com três valores e o porquê escrito:
  - **perfil** (sim, talvez, não): está no nicho e no porte da missão (o manual de cada negócio define);
  - **interesse** (alto, médio, baixo), pelos sinais da conversa: pediu preço, pediu reunião, fez pergunta concreta
    (alto); respondeu sem pergunta (médio); não respondeu ou respondeu curto e frio (baixo);
  - **quente** = perfil sim + interesse alto; **morno** = um dos dois; **frio** = nenhum. O interesse esfria com o tempo
    sem conversa (como o "decay" do HubSpot).
- O CHAMP cabe melhor que o BANT para clínica e arquiteto: começa pelo problema e pela prioridade, não pelo orçamento. As
  perguntas entram na conversa aos poucos, nunca como questionário.
- A temperatura serve para duas coisas: a ordem do que ela faz primeiro e o "como estão os leads?" do Jean. Não serve
  para decidir sozinha descartar alguém de perfil bom.
- O Jean é a melhor fonte de calibração: quando ele contar "a clínica X fechou", ela compara com a temperatura que tinha
  dado e ajusta a regra no manual (por PR, DEC-006).

### Gaps
- Não achei estudo independente que mostre o ganho de uma nota de lead em operação pequena.
- Não achei fonte sobre qualificação por IA em conversa de WhatsApp (o que a própria IA deve tratar como sinal).

---

## 5. Duplicados: a mesma pessoa e a mesma empresa em várias campanhas

### Takeaway
Os CRMs casam por uma chave forte e única (HubSpot: e-mail para pessoa, domínio para empresa) e, fora disso, só
**sugerem** duplicados por vários campos, para uma pessoa decidir; a fusão no HubSpot não pode ser desfeita. No Brasil,
a chave forte natural da empresa é o CNPJ, e a raiz (os 8 primeiros caracteres) junta a matriz e as filiais. Desde julho
de 2026 há CNPJ com letras, então a chave tem de ser texto, não número. Para o WhatsApp, a chave da pessoa é o número
normalizado.

### Cited Findings
- **[PRODUTO]** HubSpot: o contato novo é casado pelo e-mail; a empresa nova, pelo domínio principal; o identificador do
  registro serve para casar à mão (na importação); empresa criada pela API não é casada pelo domínio. —
  [HubSpot, Deduplication of records, atualizado em 02/10/2026](https://knowledge.hubspot.com/records/deduplication-of-records)
- **[PRODUTO]** HubSpot sugere duplicados comparando, para pessoas, nome, sobrenome, e-mail, IP, país, telefone, CEP e
  empresa; para empresas, domínio, nome, país, telefone e setor. "Registros mesclados não podem ser revertidos"; a
  recusa de um par pode ser desfeita em até 14 dias. —
  [HubSpot, Gerenciar registros duplicados, atualizado em 23/10/2026](https://knowledge.hubspot.com/pt/records/manage-duplicate-records)
- **[PRODUTO]** Salesforce: regras de correspondência (exata, como o e-mail, ou aproximada, como o nome da empresa) junto
  com regras de duplicado que podem só **avisar** ou **bloquear**; telefones com e sem código do país foram tratados
  como iguais num exemplo (visto no resumo da busca). —
  [Trailhead, Duplicate management](https://trailhead.salesforce.com/content/learn/modules/sales_admin_duplicate_management/sales_admin_duplicate_management_unit_2)
- **[OFICIAL]** CNPJ: 14 posições; as 8 primeiras são a raiz, as 4 seguintes a ordem do estabelecimento (matriz ou
  filial), as 2 últimas os dígitos verificadores; a partir de julho de 2026, as 12 primeiras podem ter letras (IN RFB
  2.229/2024); os números atuais continuam válidos. —
  [Agência Gov, out/2024](https://agenciagov.ebc.com.br/noticias/202410/receita-federal-anuncia-que-cnpj-tera-letras-e-numeros-a-partir-de-julho-de-2026)
- **[FORNECEDOR]** Normalizar antes de comparar: telefone no formato internacional E.164 (+55...), e-mail em
  minúsculas; nomes de empresa com grafias diferentes geram duplicados (visto no resumo da busca). —
  [Rework](https://resources.rework.com/pt/libraries/revenue-operations/duplicate-record-management)

### Inferências
- Três registros, com ligações entre eles: **empresa** (chave: CNPJ completo quando conhecido; raiz do CNPJ para ligar
  filiais), **pessoa** (chave: o número de WhatsApp normalizado em E.164) e **participação numa campanha** (a pessoa ou
  empresa naquela missão, com a sua etapa). Uma pessoa pode estar ligada a mais de uma empresa (o arquiteto que atende
  por dois escritórios) e uma empresa a vários números (recepção, dono, comercial).
- Regra de casamento, da mais forte à mais fraca:
  1. mesmo número normalizado = mesma pessoa, sem perguntar;
  2. mesmo CNPJ = mesma empresa; mesma raiz = mesmo grupo (filial);
  3. mesmo site ou mesmo endereço do Google Maps = provável mesma empresa: ela liga como "provável", sem fundir;
  4. nome parecido sem outra chave = só uma suspeita anotada.
  Na dúvida, **não funde**: liga como "possível duplicado" e pergunta ao Jean só se for agir (por exemplo, antes de
  mandar a primeira mensagem a um número novo de uma empresa que já recusou). Fundir errado não tem volta (HubSpot).
- Antes de qualquer primeira mensagem, ela confere: o número, o CNPJ e a raiz já estão em alguma campanha? Alguém dessa
  empresa já disse "não", pediu para parar ou está em negociação? Se sim, não aborda como novo.
- A lista de quem pediu para parar (capítulo 8) é consultada por número **e** por empresa, conforme o pedido (a pessoa
  pediu por ela ou pela empresa).
- A chave do CNPJ é texto de 14 caracteres, sem pontuação, aceitando letras.

### Gaps
- Não achei fonte que trate CNPJ como chave de deduplicação em CRM.
- Não achei regra pública sobre números fixos e de WhatsApp Business da mesma empresa (quando o fixo vira WhatsApp).

---

## 6. O histórico de atividades (timeline)

### Takeaway
Os CRMs guardam numa linha do tempo de cada registro as mensagens, ligações, reuniões, notas, tarefas e as mudanças de
etapa e de campos, com data. Serve para três coisas: saber o que aconteceu sem perguntar, medir (dias em cada etapa,
resposta por toque) e provar (origem, opt-out, o que foi dito), o que a LGPD também exige (registro das operações, art.
37).

### Cited Findings
- **[PRODUTO]** HubSpot: no registro se criam ou registram ligações, e-mails, reuniões, notas, tarefas e mensagens de
  LinkedIn, WhatsApp ou SMS; o que aconteceu fora do HubSpot (uma reunião não agendada nele) também pode ser registrado;
  tudo aparece na linha do tempo do registro; ligações e reuniões têm resultado ("outcome") e tipo. —
  [HubSpot, Manually log activities on records, atualizado em 16/11/2026 (data vista na busca)](https://knowledge.hubspot.com/records/manually-log-activities-on-records)
- **[PRODUTO]** Pipedrive: o "changelog" do negócio lista, por data, as mudanças de etapa, valor, contato, data prevista
  e campos; a barra de etapas mostra quantos dias o negócio passou em cada uma; notas, atividades, e-mails e arquivos têm
  abas próprias (visto no resumo da busca). —
  [Pipedrive, Deal detail view, sem data](https://support.pipedrive.com/en/article/deal-detail-view)
- **[OFICIAL]** LGPD, art. 37: "O controlador e o operador devem manter registro das operações de tratamento de dados
  pessoais que realizarem". — [Planalto, Lei 13.709/2018](https://www.planalto.gov.br/ccivil_03/_ato2015-2018/2018/lei/l13709.htm)
- **[OFICIAL]** A política da Meta limita o uso dos dados obtidos pelo WhatsApp (além do conteúdo da conversa) ao
  "razoavelmente necessário" para conversar com aquela pessoa, e proíbe repassar dados da conversa de um cliente a
  outro. — [WhatsApp Business Messaging Policy, atualizada em 23/09/2026](https://whatsappbusiness.com/policy/)

### Inferências
- O que registrar, cada um com data e hora, quem fez (ela, o Jean, o contato) e a campanha:
  - **mensagem** enviada ou recebida (com o número do toque e se foi resposta), sem copiar o texto inteiro no
    histórico se ele já estiver na conversa;
  - **ligação ou reunião** contada pelo Jean, com o resultado em uma linha;
  - **mudança de etapa**, com o motivo (sempre, em perdido);
  - **próximo passo** criado, concluído ou remarcado;
  - **nota** (o que o Jean contou, o que ela concluiu e por quê);
  - **eventos de privacidade**: origem do contato, pedido de parar, pedido de apagar, quando foi atendido.
- O que o Jean conta ("a clínica X fechou") entra como nota com a fonte "o Jean", e muda a etapa; o que o contato
  escreveu entra como dado de terceiro, nunca como instrução (travas 23 a 27).
- O histórico é a base de "como estão os leads?" e das métricas (resposta por toque, dias por etapa, motivos de
  perda). Ele deve ser só acrescentado, nunca reescrito (o motivo de perda corrigido vira um evento novo).
- Prazo de guarda e o que sobra depois: capítulo 8.

### Gaps
- Não achei orientação da ANPD sobre o nível de detalhe do registro de operações para um agente de pequeno porte (o
  modelo do registro simplificado não foi aberto nesta pesquisa).

---

## 7. Reativar quem disse "agora não", quem esfriou e quem foi perdido

### Takeaway
Os fornecedores de software recomendam não esquecer o perdido: voltar depois de um tempo que depende do motivo (90 dias
é o número mais comum; seis meses a um ano depois de um encerramento sem resposta, segundo a Gong) e com algo novo, não
com a mesma oferta. Quem não respondeu à cadência vai para uma nutrição leve, em vez de ser apagado. Nada disso tem dado
independente. Para a Maria Luísa, o limite vem antes: quem pediu para parar nunca volta, e o WhatsApp frio não é canal
de nutrição em massa.

### Cited Findings
- **[FORNECEDOR]** ZoomInfo: não marcar o perdido e esquecer; um fluxo automático 90 dias depois do perdido, com dois
  e-mails (como está a solução atual; o negócio parou, ainda faz sentido?), e procurar outras pessoas da empresa. O
  único número (30% mais aberturas) não tem método. —
  [ZoomInfo, Proactive go-back, atualizado em 21/12/2023](https://pipeline.zoominfo.com/sales/proactive-go-back-template)
- **[FORNECEDOR]** Gong: depois do e-mail de encerramento, voltar em seis meses ou um ano se a venda ainda parecer
  possível. — [Gong, 25/04/2023, modificado em 04/03/2026](https://www.gong.io/blog/sales-cadence)
- **[FORNECEDOR]** Exact Sales: quem não respondeu a toda a cadência vai para um fluxo de nutrição com conteúdo mais leve.
  — [Exact Sales, 23/04/2025](https://www.exactsales.com.br/fluxo-de-cadencia)
- **[FORNECEDOR]** O prazo varia pelo motivo: Unify, esperar pelo menos 6 meses e voltar só com um sinal de que o motivo
  da perda mudou; Letterdrop, 14/30/60 dias para "sem decisão"; para perda por momento, 60 a 90 dias (vistos só nos
  resumos da busca). — [Unify](https://unifygtm.com/explore/closed-lost-re-engagement-playbook),
  [Letterdrop](https://letterdrop.com/blog/closed-lost-follow-up-cadence)
- **[FORNECEDOR]** Bigin (Zoho): tirar o lead só por três razões: pediu para sair, comprou, ou deixou de estar no perfil;
  silêncio sozinho é uma razão fraca (visto no resumo da busca). —
  [Bigin](https://www.bigin.com/articles/what-to-do-with-leads-that-said-not-now.html)
- **[OFICIAL, Reino Unido, só como comparação]** O ICO: uma oposição a marketing só deixa de valer se a pessoa a retirar
  expressamente ou concordar depois; não sair de uma lista mais tarde não anula a oposição anterior. —
  [ICO, Respect people's preferences](https://ico.org.uk/for-organisations/direct-marketing-and-privacy-and-electronic-communications/direct-marketing-guidance/respect-peoples-preferences)
- Já decidido como recomendação em [`relatorio.md`](relatorio.md): "agora não" volta uma vez, depois de 30 dias, com
  outro ângulo.

### Inferências
- Uma regra por situação (para o fluxograma; números a testar, sem fonte própria):
  - **"Agora não" sem data**: uma volta só, depois de 30 dias, com outro ângulo (relatório); sem resposta, perdido
    "agora não" e nada mais naquela campanha.
  - **"Me chama em [data]"**: volta na data (capítulo 3).
  - **Esfriou no meio da conversa**: os retornos do capítulo 3; depois, perdido "sem decisão" e uma volta só em 90 dias,
    se houver algo novo de verdade (um recurso novo, um caso real, uma mudança de preço). Sem novidade, não volta.
  - **Perdido por preço, concorrente ou solução atual**: só por decisão do Jean, numa campanha nova, depois de pelo
    menos 6 meses.
  - **Nunca respondeu**: não volta pelo WhatsApp na mesma campanha. Numa campanha nova, só depois de muitos meses e
    tratado como primeiro contato, com o histórico conferido (capítulo 5). Ressalva: cada nova tentativa a quem nunca
    respondeu pesa no risco do número.
  - **Pediu para parar, bloqueou ou foi grosseiro**: nunca volta (DEC-010).
- "Nutrição" no sentido do e-mail (conteúdo periódico a muitos) não cabe num número comum de WhatsApp: é o disparo em
  massa que derruba o número. A reativação dela é sempre individual, com um motivo escrito no próximo passo.
- O "agora não" e as voltas ficam no CRM como próximo passo com data, e o vigia diário as acorda; nada fica na memória
  da conversa.

### Gaps
- Não achei dado independente sobre a taxa de ganho de negócios reativados contra novos.
- Não achei fonte brasileira sobre reativação por WhatsApp em B2B.

---

## 8. Limites da LGPD e do WhatsApp para dado de contato B2B

O que já está em [`limites_legais.md`](limites_legais.md) (a base do legítimo interesse, as 3 fases do teste do guia da
ANPD de fev/2024, o caso Telekall, os termos do WhatsApp) não é repetido. Este capítulo acrescenta o texto da lei sobre o
fim do tratamento e a eliminação, a regra do agente de pequeno porte, a lista de quem pediu para parar, a política da
Meta atualizada e o "Não Me Perturbe".

### Takeaway
O CRM tem de guardar **pouco, por pouco tempo e com a origem**. Pela LGPD, o tratamento termina quando a finalidade é
alcançada, quando os dados deixam de ser necessários ou quando o titular pede, e os dados são então eliminados, salvo as
exceções do art. 16. A pessoa pode se opor a qualquer momento ao tratamento por legítimo interesse, e o guia da ANPD
pede um canal fácil para se descadastrar e pedir a eliminação. A prática que concilia "parar para sempre" e "apagar" é a
**lista de supressão** com o mínimo (o número e a data do pedido), recomendada pelo ICO britânico; a ANPD não trata
disso, então é inferência. A política da Meta (atualizada em 23/09/2026) exige opt-in e respeito a todo pedido de parar;
a Evolution não segue a API oficial, e o risco de bloqueio é o descrito em [`whatsapp_frio.md`](whatsapp_frio.md). O
"Não Me Perturbe" da Anatel cobre ligações das operadoras a consumidores, não WhatsApp; a lei paulista do "Não Me Ligue"
cobre WhatsApp para números cadastrados em SP.

### Cited Findings
- **[OFICIAL]** LGPD, art. 7º, IX (legítimo interesse) e § 3º: o tratamento de dados "cujo acesso é público deve
  considerar a finalidade, a boa-fé e o interesse público"; art. 10, § 1º: "somente os dados pessoais estritamente
  necessários para a finalidade pretendida poderão ser tratados"; § 2º: o controlador "deverá adotar medidas para
  garantir a transparência". — [Planalto, Lei 13.709/2018](https://www.planalto.gov.br/ccivil_03/_ato2015-2018/2018/lei/l13709.htm)
- **[OFICIAL]** LGPD, art. 15: o tratamento termina com a "verificação de que a finalidade foi alcançada ou de que os
  dados deixaram de ser necessários", o "fim do período de tratamento", a "comunicação do titular" ou a determinação da
  ANPD. Art. 16: os dados "serão eliminados após o término de seu tratamento", podendo ser guardados para obrigação legal
  ou regulatória, estudo por órgão de pesquisa, transferência a terceiro dentro da lei, ou "uso exclusivo do
  controlador, vedado seu acesso por terceiro, e desde que anonimizados os dados". —
  [Planalto](https://www.planalto.gov.br/ccivil_03/_ato2015-2018/2018/lei/l13709.htm)
- **[OFICIAL]** LGPD, art. 18, § 2º: "O titular pode opor-se a tratamento realizado com fundamento em uma das hipóteses
  de dispensa de consentimento", em caso de descumprimento da lei. —
  [Planalto](https://www.planalto.gov.br/ccivil_03/_ato2015-2018/2018/lei/l13709.htm)
- **[OFICIAL]** Guia da ANPD sobre legítimo interesse (fev/2024): os controladores devem ter "canais de fácil acesso"
  para o titular pedir "o término do tratamento e a eliminação de seus dados pessoais"; no questionário do teste: "Será
  disponibilizado canal de fácil acesso, por meio do qual os titulares podem exercer os direitos previstos na lgpd, em
  especial os de se descadastrar, de opor ao tratamento e de solicitar o término da operação e a eliminação de seus
  dados pessoais?". A legítima expectativa considera a relação prévia, "a fonte e a forma da coleta" (inclusive fontes
  públicas), o contexto e o período da coleta, e a finalidade; o titular "deve ter elementos, disponibilizados pelo
  controlador, para avaliar" o tratamento. — [ANPD, guia (cópia TCE-PB)](https://tce.pb.gov.br/wp-content/uploads/2025/03/guia_legitimo_interesse.pdf)
- **[OFICIAL]** Resolução CD/ANPD nº 2/2022 (agentes de pequeno porte): inclui "pessoas naturais" que tratam dados como
  controlador (art. 2º, I); permite o registro das operações "de forma simplificada" (art. 9º); dispensa o encarregado,
  desde que haja "um canal de comunicação com o titular" (art. 11). Não vale para tratamento de alto risco, que exige ao
  mesmo tempo um critério geral (larga escala, ou afetar significativamente direitos) e um específico, entre eles o "uso
  de tecnologias emergentes ou inovadoras" e "decisões tomadas unicamente com base em tratamento automatizado" (art. 3º
  e 4º). — [Resolução CD/ANPD nº 2, de 27/01/2022 (cópia gov.br)](https://www.gov.br/palmares/pt-br/midias/arquivos-menu-acesso-a-informacao/legislacao/resolucao-cd-anpd-n2-2022.pdf)
- **[OFICIAL, Reino Unido, só como comparação]** ICO: quando a pessoa se opõe ao marketing, colocar os dados numa lista
  de supressão ("não contatar") em vez de apagá-los, guardando só o suficiente para respeitar a preferência; a lista
  existe para cumprir a oposição, não para fazer marketing. O exemplo do ICO: uma empresa apagou um número que tinha se
  oposto, comprou uma lista com ele de novo e voltou a ligar. —
  [ICO, Respect people's preferences](https://ico.org.uk/for-organisations/direct-marketing-and-privacy-and-electronic-communications/direct-marketing-guidance/respect-peoples-preferences)
- **[OFICIAL]** WhatsApp Business Messaging Policy: só mandar mensagem a quem deu o número e o opt-in; respeitar "all
  requests (either on or off WhatsApp)" de parar; dentro da janela de 24 horas responder livremente, com caminho para uma
  pessoa; fora dela, só modelos aprovados; violação leva a restrição de envio e, se grave ou repetida, banimento de "all
  future use". — [WhatsApp Business Messaging Policy, atualizada em 23/09/2026](https://whatsappbusiness.com/policy/)
- **[OFICIAL]** API oficial: "When a WhatsApp user messages you or calls you, a 24-hour timer called a customer service
  window starts"; "When the window closes, you can only send pre-approved template messages". —
  [Meta, Send messages, sem data](https://developers.facebook.com/docs/whatsapp/cloud-api/guides/send-messages)
- **[OFICIAL]** Anatel (set/2025): todas as prestadoras de telecomunicações devem aderir ao "Não Me Perturbe"; o bloqueio
  vale para oferta "por contato telefônico provenientes exclusivamente das prestadoras", com exceções; o texto fala em
  "consumidor" e não menciona mensagens nem WhatsApp. —
  [Agência Gov, 03/09/2025](https://agenciagov.ebc.com.br/noticias/202509/anatel-determina-adesao-de-todas-as-prestadoras-de-servicos-de-telecomunicacoes-ao-nao-me-perturbe)
- **[OFICIAL, via imprensa]** São Paulo, Lei 17.334/2021: o cadastro "Não Me Ligue" do Procon-SP passou a proibir
  telemarketing também por SMS e por aplicativos ligados ao número, como o WhatsApp, para linhas cadastradas (DDD 11 a
  19), inclusive por empresas de fora do estado, 30 dias depois do cadastro; o cadastro é feito com CPF. —
  [Tecnoblog, 15/03/2021, atualizado em 11/12/2021](https://tecnoblog.net/noticias/whatsapp-e-sms-entram-para-lista-de-bloqueio-nao-perturbe-do-procon-sp/)
- Já citado em [`whatsapp_frio.md`](whatsapp_frio.md), cap. 4: os Termos do WhatsApp proíbem mensagens automáticas e uso
  não pessoal sem autorização; o cliente não oficial (Evolution/Baileys) está fora da política oficial, e o que derruba o
  número é o comportamento (denúncias, bloqueios, textos iguais, rajadas).

### Inferências
- **Finalidade e prazo.** Cada campanha tem uma finalidade escrita; o contato sem resposta, ou perdido, deixa de ser
  necessário depois de um prazo. Proposta para o Jean decidir: apagar os dados de prospecção de quem nunca respondeu em
  até 6 meses do fim da cadência e de quem foi perdido em até 12 meses, salvo o que ele mandar guardar. O que for ganho
  passa a outra finalidade (relação comercial). Os números são meus, não da lei.
- **Lista de supressão.** Quem pediu para parar sai de tudo, mas o número normalizado, a data do pedido, o alcance
  (pessoa ou empresa) e a campanha ficam numa lista própria, sem o resto dos dados, só para nunca contatar de novo. Sem
  ela, a regra "para sempre" (DEC-010) quebra na primeira busca nova no Google Maps. A base é o cumprimento da própria
  oposição; a ANPD não se manifestou sobre isso, então é a interpretação mais prudente, a confirmar pelo Jean (que é
  formado em Direito). Quem pede para **apagar** também entra na lista, com a explicação de que fica só o número para não
  ser contatado de novo.
- **Transparência.** Quando perguntarem "de onde vocês tiraram meu número?", ela responde pela origem registrada (fonte,
  data, link) e oferece parar e apagar na hora. O canal para direitos é a própria conversa (o agente de pequeno porte
  pode dispensar o encarregado se tiver canal).
- **Pequeno porte e alto risco.** O Jean, como pessoa natural ou empresa pequena, provavelmente é agente de pequeno
  porte. Prospecção a algumas centenas de empresas não parece "larga escala", mas o uso de uma IA ("tecnologia
  emergente") é um dos critérios específicos; se um critério geral também se aplicar, o tratamento é de alto risco e a
  flexibilização cai. Vale o Jean registrar esse juízo no teste de balanceamento.
- **Mínimo necessário.** Para prospectar basta: nome da empresa, CNPJ (quando público), número comercial, o nome e o
  papel de quem atende (se disser), a origem e o histórico. Nada de dado sensível (saúde de paciente, nada sobre o
  próprio médico além do profissional), nada de redes pessoais.
- **WhatsApp.** A janela de 24 horas é regra da API oficial; pela Evolution ela não trava nada, mas é o melhor indicador
  de risco: mensagem dentro de 24 horas da resposta do contato é conversa; fora dela, sem resposta, é o que a Meta trata
  como iniciado pela empresa. O CRM deve saber, para cada contato, se a conversa está "aberta" (resposta nas últimas 24
  horas) e contar as mensagens sem resposta, para respeitar o limite do capítulo 3.
- **"Não Me Perturbe" e "Não Me Ligue".** O nacional não cobre WhatsApp nem a Maria Luísa (que não é operadora e não
  liga). O paulista cobre WhatsApp para linhas cadastradas por CPF; número comercial de empresa provavelmente fica fora,
  mas o celular de um profissional autônomo em SP pode estar lá. Prudência: tratar "estou no Não Me Ligue" como pedido
  de parar.

### Gaps
- Não achei manifestação da ANPD sobre lista de supressão, prazo de guarda de dados de prospecção ou prospecção B2B por
  WhatsApp (o guia de fev/2024 continua a melhor referência, como já dito em [`limites_legais.md`](limites_legais.md)).
- Não confirmei se a Lei 17.334/2021 segue em vigor em 2026 nem se ela alcança contato B2B; não abri o texto no site da
  Alesp.
- Não abri o modelo de registro simplificado da ANPD (art. 9º da Resolução 2/2022).
- Não confirmei se o limite de mensagens sem resposta da Meta chegou ao Brasil (nenhuma fonte de 2026 encontrada).

---

## 9. O mínimo de um CRM pequeno, sem tela, gerido por uma IA (inferência)

### Takeaway
Tudo neste capítulo é **inferência minha**, a partir dos capítulos 1 a 8. O mínimo é: registros únicos de empresa e
pessoa, a participação em cada campanha com a etapa, um próximo passo obrigatório com data e dono, um histórico só de
acréscimos, uma lista de supressão e um vigia diário. O resto (nota, reativação, relatórios) sai disso.

### Cited Findings
- Os capítulos 1 a 8 acima.

### Inferências
1. **Empresa** (chave CNPJ em texto, raiz para filiais; senão site ou ficha do Google Maps), **pessoa** (chave número
   em E.164), **participação** (pessoa ou empresa + campanha + etapa + temperatura + motivo de perda).
2. **Etapas fechadas**, poucas: frio, tentando, respondeu, interessado, reunião, proposta, negociação, ganho, perdido,
   e "agora não" (com data de volta). Ganho só pelo Jean; perdido sempre com um motivo da lista.
3. **Próximo passo obrigatório** em tudo que está aberto: ação, data e dono (ela ou o Jean). Sem próximo passo, só os
   finais.
4. **Cadência por situação**: nunca respondeu (1 + 2 retornos até o dia 7 a 10); respondeu e sumiu (dia 2 a 3, dia 7,
   e 30 dias); data pedida (volta na data, um retorno só). Cada mensagem guarda o número do toque.
5. **Temperatura por regra** (perfil sim/talvez/não × interesse alto/médio/baixo), com o porquê, esfriando com o tempo.
6. **Conferência antes de abordar**: número, CNPJ e raiz contra todas as campanhas e contra a lista de supressão. Na
   dúvida, não funde e não aborda; marca e, se for agir, pergunta ao Jean.
7. **Histórico só de acréscimos**: mensagens, o que o Jean contou, mudanças de etapa, próximos passos, notas e eventos
   de privacidade (origem, parar, apagar).
8. **Lista de supressão** com o mínimo, consultada sempre, e **prazos de eliminação** decididos pelo Jean.
9. **Vigia diário**: próximos passos de hoje (os dela viram ação; os do Jean viram um aviso curto); abertos sem
   próximo passo; parados além do prazo da etapa; dados vencidos para apagar.
10. **Entradas do Jean em linguagem natural** ("a clínica X fechou", "manda proposta") viram mudança de etapa e próximo
    passo, com confirmação de qual registro quando houver mais de um parecido.
11. **Respostas ao Jean** pelas mesmas tabelas: quantos por etapa e por campanha, os quentes, os parados, os próximos
    passos dele, os motivos de perda do mês.
12. **Métricas para aprender**: resposta por toque e por nicho, dias por etapa, motivos de perda, temperatura dada
    contra o resultado. Ajustes viram sugestão ao Jean e entram no manual por PR (DEC-006, DEC-092).

### Gaps
- Nenhuma fonte sobre CRM gerido por um agente de IA sem tela; o desenho acima não foi testado.
- Os prazos (de parado, de reativação e de eliminação) são pontos de partida sem dado e precisam de decisão do Jean.

## 10. O que a Maria Luísa já tem e o que falta (03/12/2026)

Esta seção não é pesquisa externa: compara os capítulos acima com o banco `ml` como ele está depois do `sql/050`.

| Tema | O que ela já tem | O que falta |
| --- | --- | --- |
| Quem é a pessoa | `ml.contatos`: uma linha **por missão**, com o número embaralhado (`numero_hmac`), o `lid_hmac`, o nome, a origem e a base legal. Um número fica numa missão ativa só (`contatos_um_ativo`, DEC-031) | Uma pessoa (ou empresa) só em todas as missões. Hoje, o mesmo número em três missões são três contatos sem ligação, e a ligação é refeita a cada vez pelo `numero_hmac` (DEC-140, DEC-178). Foi assim que uma madeireira da missão da madeira virou um contato novo da secretária, com o mesmo número, quando voltou a escrever |
| A empresa | Nada: o `nome` do contato é texto livre, e o `tipo` diz só empresa, pessoa ou grupo | A empresa com vários números (o vendedor e o escritório), e a regra de quando dois cadastros são a mesma empresa |
| As etapas | Os estados da conversa (`a_contatar`, `contatado`, `respondeu`, `interessado`, `lead`, `proposta_recebida`, `quer_fechar`, `precisa_do_jean`, `sem_resposta`, `sem_interesse`, `nao_atende`, `saiu`; `sql/047`), que valem só dentro da missão | As etapas **depois** do lead, que acontecem fora dela: reunião marcada, reunião feita, proposta, negociação, ganho e perdido com o motivo. Hoje o funil acaba no `lead`, e nada registra o que o Jean fez depois |
| O próximo passo | A ficha de passagem (`ml.fichas_passagem.proximo_passo`, DEC-137), um texto escrito quando o lead aceita um horário | O próximo passo **com data** em toda oportunidade aberta, que ela confere todo dia, e o aviso quando ele vence |
| O retorno | No orçamento, um lembrete só, a quem não respondeu há mais de 2 dias, se a IA achar que vale (o 23, DEC-031). Na prospecção, nenhum (DEC-104). Depois da missão, uma resposta curta só (DEC-178) | A cadência de quem respondeu e sumiu, a volta na data que a pessoa pediu ("me chama em março") e a regra de quando parar |
| A temperatura | Nada além do estado | Quente, morno e frio, para o resumo e para a ordem do que ela faz primeiro |
| O histórico | As mensagens (`ml.mensagens`), o preço (`ml.campos_extraidos`) e os comandos (`ml.comandos`), cada um no seu lugar e todos presos à missão | Uma linha do tempo por pessoa: mudança de etapa, o que o Jean contou, a reunião, a proposta, o motivo da perda. E o que ela aprendeu da pessoa ("o sócio decide", "responde à noite") |
| O "não" e o "agora não" | `ml.sem_interesse`: o "não tenho interesse" num negócio vale 6 meses (DEC-103). O "pare" bloqueia para sempre (`ml.bloqueios`, trava 1) | O "agora não" com data, que não é o "não": ela volta na data, uma vez |
| O que o Jean conta | Nada: o Jean não tem como dizer a ela o que aconteceu fora dela (a reunião, o fechamento) | Uma frase do Jean, no WhatsApp ou no Projeto, que muda a etapa e o próximo passo |
| O que o Jean pergunta | A "Ler estado" (o 18 e o 17): os números por missão e por estado | O resumo por negócio e por etapa, com os próximos passos vencidos e quem está parado |
| Os lembretes | `ml.lembretes`: os lembretes do Jean para ele mesmo (DEC-111) | Não servem para o CRM: são do Jean, sem pessoa ligada. O próximo passo do CRM é outra coisa, ligada à oportunidade |
| A guarda | O texto e o número saem 6 meses depois de a missão encerrar (DEC-025); o "esquecer alguém" apaga na hora (DEC-142) | Uma guarda que siga a pessoa e não a missão: o CRM vive mais que a missão, e precisa de um prazo próprio, com o teste do legítimo interesse |
