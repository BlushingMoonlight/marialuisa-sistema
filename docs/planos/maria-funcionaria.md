# Plano: a Maria como funcionária de todos os negócios

> **Concluído, histórico.** Este plano já foi construído; o texto abaixo é o de 04/12/2026 e não foi atualizado. O que
> ele diz que "ainda não entrou" (como a DEC-226) já entrou, e o `avxautomacao-sistema` que ele cita foi apagado em
> 09/12/2026. O estado de hoje está em [`docs/indice.md`](../indice.md) e em [`docs/contexto.md`](../contexto.md).

Para o Jean, o orquestrador (a sessão dos Padrões da operação) e as sessões que vão construir cada parte. Escrito em
04/12/2026, a pedido do Jean, **só como plano**: este documento não liga nada e não muda código, workflow nem SQL. Ele
junta as 17 decisões do Jean (DEC-246), as respostas dele às questões da primeira versão e a regra dos avisos
(DEC-247), os quatro papéis, as melhorias pedidas pela própria Maria, os touch points, os lugares onde ela entra já e o
painel da TV (DEC-248). Junta também o que a leitura do código mostrou nos 5 repositórios (o `marialuisa-sistema`, o
`rxsync-sistema`, o `rxsync`, o `avxautomacao-sistema` e o `avxautomacao`, todos na `main` de 04/12/2026) e a fila do
orquestrador (`orquestrador/fila/maria-e-rxsync-futuro.md`, itens 1 a 1k, e `orquestrador/fila/maria-funcionaria-pesquisa.md`,
nos Padrões da operação).

O jeito de ler: o que o Jean decidiu (seção 1); quem a Maria é em cada papel (seção 2) e como ela trabalha em cada
empresa (seção 3); o desenho, os touch points e os avisos (seções 4 a 6); os fluxos, sem visual (seção 7); o contrato
da API (seção 8); o arquivo padrão (seção 9); os PRs em ordem (seção 10); a Política e os Termos (seção 11); os ADRs
(seção 12); os defeitos de 04/12 (seção 13); o que o código mostrou e a fila não previa (seção 14); os riscos (seção
15) e as questões (seção 16). Cada parte tem um "Como o mercado faz", com a fonte.

**Estado em 06/12/2026: o lado da Maria está concluído.** Todos os PRs deste repositório na seção 10 entraram, até o 21
(a rodada diária, DEC-299, com a tarefa agendada criada pelo orquestrador em 06/12/2026; saiu na DEC-382 e na DEC-394) e o 22 (este fechamento). O
que não depende só da Maria fica com o orquestrador e com os outros repositórios: as linhas 1 (Padrões da operação), 9 a
11, 13, 14, 16, 17c e 19. O `rxsync.indicacao` ficou construído e desligado em 22/12/2026 (DEC-543); o `jean.tudo` foi
construído (DEC-308), e o `geral.trocar_numero` ficou construído e desligado, sem reserva (DEC-307). O detalhe do que
o Jean faz à mão fica nos documentos; a lista é a "Lista de tarefas".

## 1. O que o Jean decidiu

As 17 decisões de 04/12/2026 (DEC-246) valem como estão:

1. **Tudo de uma vez**, um projeto só, em vários PRs, até terminar. Nada sai do ar: cada peça entra **desligada** e só
   liga depois que a anterior funcionou. O site **grava primeiro** e avisa a Maria depois, por uma fila com reenvio.
2. **Um número para todos os negócios.** Se cair, o Jean emite outro número na BR DID, em um clique, e conecta na instância
   de sempre; ela continua de onde parou, com o mesmo histórico, que mora no banco dela. A troca é por um comando; os
   contatos em andamento recebem um aviso curto do número novo; sem chip nem instância reserva (DEC-307).
3. **O chat do suporte do site da RXSync sai e a Maria entra.** O mini teste da RXSync fica, e o visual dele vai no
   redesenho do site. As fichas dos dois sites e o mini teste avisam a Maria, que registra, avisa o Jean e retoma. Na
   AVX, o "WhatsApp nunca no site" continua: o contato é feito por ela depois e não aparece no site (fila, 1d).
4. **O chat do site continua no WhatsApp dela.** O Jean vê tudo e pode perguntar; ela avisa a cada contato novo. O chat
   atual sai inteiro: o widget do Chatwoot no site, a instância própria da RXSync (CLI-000) e a configuração dela.
5. **O código da Maria nunca vai para os outros repositórios.** Só uma API dela, com uma chave por negócio; a marca vem
   da chave. A API nasce completa, desenhada inteira desde o primeiro PR.
6. **Um arquivo padrão da Maria em cada repositório de negócio**, privado, com só o que pode ser dito ao cliente, num
   modelo único. Ele alimenta a Maria e o FAQ do site. Preço nunca é escrito: vem da tabela oficial.
7. **A pergunta que ela não sabe vira aviso no WhatsApp do Jean, com a frase da pessoa e o que decidir.** Ele responde
   ali, e a resposta vira dado oficial por PR automático. O padrão é "só para este cliente"; "para todos" só quando ele
   escolher; desconto e exceção nunca viram oficial.
8. **A mensagem que a revisora segura** não deixa a pessoa em silêncio: o Jean recebe na hora a frase retida, o motivo
   e o texto sugerido, e responde ali.
9. **A base oficial como o mercado faz:** data de revisão em cada resposta, uma resposta por assunto, desfazer a última
   com um toque, perguntas reais anonimizadas em todo PR, conferências na CI (preço, CFM, travas) e iscas por marca.
10. **Retomada automática** de todo cadastro parado e de toda ficha, com limite: o Jean é avisado na hora; ela chama em
    1 a 4 horas, depois no dia seguinte, depois uma última vez em 3 a 5 dias. Para na primeira recusa.
11. **Em cada lead:** a origem (ficha, mini teste, chat, site, UTM), uma ficha por pessoa, a caixa de consentimento do
    contato por WhatsApp (desmarcada, com o nome da marca) e a reunião com o Jean marcada ali mesmo.
12. **Menos trabalho de acompanhamento:** o WhatsApp do Jean basta, com avisos úteis, um resumo do dia e um da semana.
13. **Escrita mais humana** (a forma, não as ideias): o nome da pessoa uma vez; reagir antes de responder; "a gente";
    sem parágrafo de folheto nem a mesma frase para clientes diferentes; corrigir uma vez só, curto; sem pedir reunião
    na primeira pergunta; o jeito de WhatsApp (sem ponto final, poucas vírgulas, às vezes começo em minúscula, às vezes
    um acento a menos em "ta", "nao" e "voce", de vez em quando e nunca em tudo, "pra", "tá" e "né"), variando sem
    padrão fixo; e preço, nome, link, data e hora sempre certos.
14. **No RXSync, junto:** o cadastro novo também manda e-mail ao Jean; e a contradição "Lead sem aceite" com "Aceite dos
    Termos ✓" (CLI-913 e CLI-914) é corrigida (seção 13.4).
15. **As regras mudam:** um ADR novo nos Padrões da operação e o `CLAUDE.md` daqui sem "só para uso do Jean".
16. **LGPD:** o Jean aceita o risco de forma, mas os Termos e as Políticas dizem o que acontece de verdade.
17. **Tudo como o mercado faz**, com o padrão e a fonte em cada parte.

As respostas do Jean às questões da primeira versão do plano e a regra dos avisos (DEC-247):

- **O chat da Maria entra agora no site do RXSync**. No site da AVX, por enquanto não: lá é a ficha e o contato
  de concierge. Cada empresa tem o seu jeito de a Maria trabalhar (seção 3).
- **A retomada vale para todos que pararam no meio**, com ou sem a caixa marcada.
- **O e-mail do cadastro novo do RXSync leva o nome e o telefone**.
- **Avisos:** tudo o que é de negócio chega ao Jean também pelo WhatsApp, pela Maria, sempre com a frase da pessoa e o
  que decidir. Problema técnico **nunca** vai ao WhatsApp do Jean: vai para o registro técnico, que a rodada diária do
  Claude Code lê e corrige (até ela nascer, na última fase, o orquestrador lê). O Jean só fica sabendo do que um CEO precisa saber (seção 6).
- Valem as sugestões da primeira versão: a mesma pessoa em duas marcas, a resposta oficial pelo Merge do
  orquestrador até o ADR 0008 mudar, 12 meses para o cadastro parado no RXSync, o texto da agenda
  duplicada, a hora dos resumos, o suporte das clínicas pela Maria, o "pare" para todas as
  marcas e o Jean como operador. A questão do "Scambal" saiu: o Jean não lembra o contexto.

E o que entra com o mesmo peso (DEC-248), da fila do orquestrador:

- **1g, os quatro papéis** (seção 2);
- **1h, a Maria pede as próprias melhorias** e a rodada diária do Claude Code, como a última fase, com a mudança do ADR
  0008 (seções 7.13 e 12.2);
- **1i, os touch points** do Jean num painel de comando só, com nomes fixos (seção 5);
- **1j, os lugares onde ela entra já**, como tipos de evento na mesma API (seções 7.7, 7.8 e 8.4);
- **o painel da TV**, em números por empresa e por função (seção 7.12).

## 2. Os quatro papéis da Maria

Uma Maria só, que sabe de todas as frentes, com **quatro papéis separados** (fila, 1g). O Jean é o CEO: liga e desliga
as funções e muda a direção; ela executa e não decide a estratégia (fila, 1i).

| Papel | Para quem | O que faz | Manual | Dados | Permissões |
| --- | --- | --- | --- | --- | --- |
| 1. Secretária do Jean | o Jean | recados, lembretes, agenda de reunião, orçamentos pessoais | `secretaria.md`, `orcamento.md` | as missões e os contatos com marca `jean` | a missão de secretária e de orçamento, os comandos de hoje |
| 2. Contratada pela RXSync | a RXSync | atende o site, o chat, as fichas e o mini teste; retoma cadastros; acompanha as clínicas (onboarding, teste, conexão, check-in, retenção, cobrança) | `negocio_rxsync.md` mais o `maria/conhecimento.md` do `rxsync-sistema` | só marca `rxsync`, papel 2 | a chave dos eventos da RXSync; o WhatsApp dela |
| 3. Contratada pela AVX | a AVX | atende a ficha no tom de concierge e leva à reunião com o Jean; pede orçamento a fornecedores da AVX | `negocio_avx.md` e `orcamento.md` mais o `maria/conhecimento.md` do `avxautomacao-sistema` | só marca `avx`, papel 3 | a chave dos eventos da AVX; o WhatsApp dela |
| 4. A empresa dela | a RXSync, a AVX e os negócios futuros, como cliente | prospecção e venda como serviço: busca, mensagem, retorno, venda, link | `prospeccao.md`, `vendas.md`, `manuais/papeis/` (a empresa de agentes, DEC-204) | as frentes e a cerca de cada marca | a busca de empresas, a cerca, o "bora trabalhar" |

**Nada vaza de um papel para outro** (trava 82):

- cada conversa tem uma marca e um papel; o prompt de uma resposta carrega só o manual daquele papel e o conhecimento
  daquela marca;
- as funções do banco que leem para a IA filtram pela marca e pelo papel da conversa;
- o papel 4 entrega o lead ao papel 2 ou 3 da mesma marca quando a pessoa vira lead (pede o link, a reunião, faz o
  cadastro): a conversa é a mesma, só o papel muda, e a passagem fica registrada;
- o Jean pergunta qualquer coisa de qualquer papel, no Projeto ou pelo WhatsApp.

**Como o mercado faz.** Um agente por função, cada um com as suas permissões e o seu contexto, e a supervisão de uma
pessoa que vê tudo e corrige o rumo sem aprovar cada passo: o "human on the loop" (IDC; Red Hat).

## 3. O jeito de cada empresa

Cada empresa tem o seu jeito de vender, e a Maria precisa saber qual é. O jeito fica no arquivo padrão de cada negócio
(seção 9, parte "O jeito") e entra no prompt do papel 2 ou 3.

### 3.1 AVX: alto padrão, projeto que só fecha em reunião

| O quê | Como |
| --- | --- |
| O caminho | a ficha → poucas perguntas → a reunião com o Jean; o projeto só fecha na reunião (DEC-133, DEC-213) |
| O que perguntar | no máximo 3, uma por mensagem, só o que ajuda o Jean a chegar preparado: o tipo de imóvel e o momento (na planta, em obra, pronto); a cidade; se já há arquiteto ou decorador no projeto |
| O que não perguntar | orçamento, renda, "quanto quer gastar"; o valor é assunto da reunião |
| O tom | concierge: o registro formal (DEC-156), sem "tá", "pra" nem minúscula no começo; cordial, sem pressa, sem folheto; o nome da pessoa uma vez |
| Quando levar à reunião | depois da primeira ou da segunda resposta, ou na hora se a pessoa pedir; dois horários em dias diferentes, da agenda de reunião |
| O que nunca | preço, prazo de obra prometido, claim fora da redação fechada do `CLAUDE.md` do site, o WhatsApp no site |

### 3.2 RXSync: SaaS, o caminho direto

| O quê | Como |
| --- | --- |
| O caminho | entender o consultório → o link de contratar → os 7 dias grátis; a reunião só se a pessoa quiser |
| O que perguntar | no máximo 2: se atende sozinho ou com equipe; que agenda usa hoje |
| O tom | WhatsApp, o da decisão 13 |
| Quando levar à reunião | quando a pessoa pedir, ou travar duas vezes no mesmo ponto (a dúvida que não se resolve por mensagem) |
| O que nunca | as palavras proibidas do CFM, promessa de resultado, preço fora da tabela, desconto (é do Jean) |

### 3.3 O modelo para cada negócio novo

Todo negócio novo preenche a parte "O jeito" do arquivo padrão, nesta ordem:

1. **O tipo de venda:** consultiva de alto valor (fecha em reunião), direta (fecha por link) ou outra, descrita.
2. **Onde fecha:** reunião, link, loja, proposta.
3. **As perguntas de qualificação:** até 3, cada uma com o motivo (o que o Jean ganha sabendo).
4. **O que nunca perguntar.**
5. **O registro:** formal (concierge) ou WhatsApp.
6. **O sinal para levar à reunião** ou ao link.
7. **O que nunca dizer** (palavras proibidas, claims fechados, preço).
8. **O que é escalada** (vai ao Jean na hora).

**Como o mercado faz.**

- **Alto valor:**
  - a qualificação é curta e serve para encaminhar: quem está pronto recebe contato pessoal na hora, os outros
    acompanhamento (Luxury Presence);
  - o comprador de alto padrão espera um atendimento sob medida, de concierge (Inman);
  - nesse público, o robô reduz a satisfação, por isso a AVX leva logo à reunião (NHH).
- **SaaS:**
  - o teste grátis é o caminho, e a pessoa só entra na conversa de venda nos momentos de maior valor ou quando trava
    (ProductLed, "Demo vs trial"; Dock, "Sales assist");
  - a demonstração interativa sem barreira converte mais (Navattic).

## 4. O desenho geral

Os negócios falam com a Maria só pela API, de servidor para servidor. O navegador nunca chama a Maria: a chave do
negócio não pode ir para um site público.

```mermaid
flowchart LR
  subgraph RX[RXSync]
    RXS[site rxsync] --> RXN[n8n do RXSync]
    RXN --> RXB[(banco rxsync: grava primeiro)]
    RXB --> RXF[fila de saída para a Maria]
  end
  subgraph AV[AVX]
    AVS[site avxautomacao] --> AVN[n8n da AVX]
    AVN --> AVB[(banco avx: grava primeiro)]
    AVB --> AVF[fila de saída para a Maria]
  end
  RXF -- "evento com a chave do RXSync" --> API
  AVF -- "evento com a chave da AVX" --> API
  RXG[rxsync-sistema: arquivo padrão] -- "publicar no Merge" --> CON
  AVG[avxautomacao-sistema: arquivo padrão] -- "publicar no Merge" --> CON
  subgraph ML[Maria Luísa, projeto maria]
    API[porta dos eventos] --> MB[(banco ml)]
    CON[porta do conhecimento] --> MB
    TP[touch points] --> MOT
    MB --> MOT[motor: papel, resposta, revisora, retomada]
    MOT --> EVO[Evolution: um número]
    MOT --> AVJ[avisos de negócio e resumos]
    MOT --> RT[registro técnico]
    MOT --> PED[pedidos de melhoria]
    MOT -- "PR automático só no arquivo padrão" --> RXG
    MOT -- "PR automático só no arquivo padrão" --> AVG
    MB --> TV[totais para o painel da TV]
  end
  EVO <--> PES[a pessoa no WhatsApp]
  AVJ --> JEAN[WhatsApp do Jean]
  JEAN --> TP
  RT --> CC[rodada diária do Claude Code]
  PED --> CC
  CC --> PRS[PRs nos repositórios]
```

**Como o mercado faz.**

- **Marca:** com uma agente para várias marcas, a marca é carimbada na entrada pelo canal ou pela chave, nunca
  adivinhada pela IA (Intercom, "Manage multiple brands"; eesel).
- **Base:** a agente só diz o que está numa base aprovada por pessoa (Intercom Fin; HubSpot).
- **Busca:** com a base inteira abaixo de 200 mil tokens, ela vai toda no prompt, com cache, sem busca por trechos
  (Anthropic, "Contextual Retrieval").

## 5. Os touch points: o painel de comando do Jean

Os touch points são os controles do Jean: ligar, desligar e mudar a direção. Fora deles, ele olha de longe (fila, 1i).
Hoje eles estão espalhados entre os 17 comandos, os avisos, os resumos e o painel da TV. O plano junta tudo **num painel
de comando só**: uma tabela no banco dela (`ml.touch_points`), com nome fixo, empresa, papel, estado, quem mudou e
quando.

Como o Jean usa:

- **"painel"**, no WhatsApp ou no Projeto: ela mostra a lista, por empresa, com o estado de cada um;
- **"liga rxsync.retomada"** e **"desliga rxsync.retomada"**: ela mostra o que muda e espera o "pode" (trava 29);
- **pelo Projeto:** o mesmo, por um comando novo da lista fechada ("mudar um touch point").

**As ordens pelo WhatsApp do Jean.** Hoje, pelo WhatsApp, o Jean só pergunta (DEC-095), e a exceção é a ordem
pendente: ela mostra o que vai fazer e só faz com o "pode" dele em 15 minutos (DEC-199, DEC-227, trava 29). O plano
usa o mesmo padrão, e só ele, para as ordens novas pelo WhatsApp: "liga" e "desliga" um touch point, "desfaz a última",
a resposta à pergunta (só pra ela ou "pra todos"), o texto da mensagem retida e o "pode" de um PR de alto risco. O
`CLAUDE.md` daqui muda para dizer isso no PR 2.

**Cada função nova da Maria nasce como um touch point**, desligado, e o n8n confere o estado antes de cada envio
daquela função (trava 87). Os comandos de hoje continuam e passam a aparecer no painel com o nome fixo.

| Nome fixo | Empresa | O que liga | Começa |
| --- | --- | --- | --- |
| `geral.parar_tudo` | todas | o "parar tudo" de hoje | como está |
| `geral.trocar_numero` | todas | a troca do número: o número novo na instância de sempre (seção 7.9) | construído e desligado; o Jean liga quando precisar trocar (DEC-307) |
| `geral.resumo_dia` · `geral.resumo_semana` | todas | os resumos (seção 7.10) | construído e desligado (DEC-262) |
| `geral.melhorias` | todas | os pedidos de melhoria dela (seção 7.13) | construído e desligado (DEC-294) |
| `geral.avisos_de_negocio` | todas | os avisos de negócio, a pergunta ao Jean, a resposta retida e o registro técnico (seções 7.4 e 7.5) | construído e desligado (DEC-259) |
| `geral.painel` | todas | o painel de TV (seção 7.12) | saiu (DEC-613) |
| `geral.lead_novo` | todas | o aviso ao Jean de cada lead novo, de qualquer entrada, na hora | sempre ligado: não se desliga (DEC-272, trava 91) |
| `jean.secretaria` · `jean.orcamento` · `jean.lembretes` | pessoal | o papel 1, como hoje | como está |
| `rxsync.ficha` · `rxsync.mini_teste` · `rxsync.demonstracao` · `rxsync.chat` | RXSync | as entradas do site | a ficha, o mini teste e a demonstração ligados pelo PR 12 (`sql/093`, DEC-283); o chat construído e desligado (`sql/094`, DEC-284) |
| `rxsync.retomada` | RXSync | a retomada de quem parou no meio: a 2ª e a 3ª vez de cada entrada (DEC-276) | ligado pelo PR 12 (DEC-283) |
| `rxsync.onboarding` · `rxsync.teste_acabando` · `rxsync.whatsapp_caiu` | RXSync | o acompanhamento das clínicas (seção 7.7) | construído e desligado (DEC-266) |
| `rxsync.checkin` · `rxsync.indicacao` | RXSync | o check-in do 3º e do 30º dia; o link de indicação só liga com o PR 17c (seção 7.14) | o check-in construído e desligado (DEC-266); a indicação, construída e desligada (DEC-543) |
| `rxsync.retencao` · `rxsync.cobranca` | RXSync | quem quer cancelar ou parou; a cobrança atrasada | construído e desligado (DEC-266) |
| `rxsync.prospeccao` | RXSync | a frente do papel 4 (o "bora trabalhar" de hoje) | como está |
| `avx.ficha` · `avx.retomada` | AVX | a ficha de concierge e a retomada | construído e desligado (DEC-267) |
| `avx.orcamento_fornecedores` | AVX | o pedido de orçamento a fornecedores (seção 7.8) | construído e desligado (DEC-267) |
| `avx.prospeccao` | AVX | a frente do papel 4 | como está |
| `rxsync.aviso_ia` · `avx.aviso_ia` | RXSync e AVX | o aviso de IA no primeiro balão da primeira mensagem de prospecção | saiu (DEC-347): a primeira mensagem não cita a IA |
| `<marca>.conhecimento` | cada uma | usar o arquivo oficial publicado | construído e desligado (DEC-258): liga depois do arquivo publicado |
| `<marca>.mensagem_pedido` · `<marca>.saida` | cada uma | a mensagem que o negócio pede e o `pessoa.saiu` de volta ao negócio | a mensagem, construída e desligada (DEC-274); a saída, construída e desligada para a AVX e o RXSync (DEC-279, DEC-298) |
| `jean.tudo` · `rxsync.tudo` · `avx.tudo` | cada papel e empresa | parar ou soltar tudo de um papel ou de uma empresa, sem mexer nos outros | os três construídos e ligados; o `jean.tudo` construído com a DEC-308: desligado, segura tudo o que sai no papel 1, menos a ordem do Jean |

Depois deste plano, o `avx.retomada`, o `avx.prospeccao` e o `avx.saida` saíram (DEC-331, DEC-337): desligados e
fora do ar, não a construir. Com a DEC-637, saíram também o `<marca>.mensagem_pedido`, a consulta `/leads`, a importação da AVX e a chave do conhecimento. O estado de cada touch point fica em [`negocios.md`](../fluxo/negocios.md), seção 1.3.

**Como o mercado faz.** Liberação por interruptor, com um nome estável por função e o caminho de volta simples (Martin
Fowler, "Feature Toggles"). O supervisor é avisado e pode parar ou voltar atrás sem aprovar cada passo (IDC, "Human on
the loop").

## 6. Os avisos: o que é de negócio e o que é técnico

A regra do Jean (DEC-247), que vale para o plano todo:

| Vai ao WhatsApp do Jean, pela Maria | Nunca vai ao WhatsApp do Jean: vai ao registro técnico |
| --- | --- |
| lead novo, de qualquer entrada | workflow que falhou, a falha que continua e a que voltou |
| cadastro novo (o RXSync também por e-mail, com nome e telefone) | conferência, cópia diária, publicação |
| pergunta que ela não sabe | a IA na reserva e a volta ao Claude |
| mensagem retida pela revisora | o evento que não chegou à Maria em 7 dias |
| quem quer reunião (com os dois horários) | o gasto do dia, abaixo do teto |
| quem quer cancelar ou parou de usar | o vigia de comandos e de segredos |
| a cobrança atrasada que ela não resolveu | a agenda que não foi lida |
| a clínica cujo WhatsApp caiu e não reconectou | a troca de modelo que falhou nos testes |
| o teto de verba do dia atingido (é dinheiro, DEC-238) | |
| o freio por dano que parou uma frente (só o Jean retoma, trava 61) | |

**Todo aviso de negócio tem três coisas:** de que empresa e de quem é (o primeiro nome e o final do número); a frase da
pessoa, marcada como texto de terceiro; e o que o Jean decide, com o jeito de responder. Aviso sem a frase e sem o que
decidir deixa de existir (trava 76).

**O registro técnico** é uma Issue por problema no `marialuisa-sistema`, com a etiqueta "registro técnico", aberta
pelo n8n dela com um token que só cria e comenta Issue (trava 86). O mesmo problema que se repete vira comentário na
mesma Issue. Até a última fase, quem lê é o orquestrador, na rodada dele, com o Merge de sempre; na fase 6, a rodada
diária do Claude Code (seção 7.13) passa a ler e corrigir por PR. A Issue não leva dado de terceiro, só o
workflow, o nó, o tipo e a hora (como o aviso de falha de hoje, DEC-039).

**A única exceção técnica que chega ao Jean é a que só ele resolve com a mão:** o número dela fora do ar. Ele chega por
**e-mail**, que é o canal de reserva de hoje (DEC-046), porque com o número fora o WhatsApp dela não manda nada. Hoje
esse aviso já existe e vai por e-mail quando o número está fora (o `fora_do_ar`, DEC-172).

**Como o mercado faz.** A pessoa que supervisiona recebe só o que precisa de decisão; o resto vai a um registro que
outra parte resolve, senão a supervisão vira "só no nome", com avisos ignorados (Arize, "Human-on-the-loop"; Google,
SRE, "Monitoring Distributed Systems", sobre só chamar alguém quando é preciso agir).

## 7. Os fluxos

Em cada fluxo: o que entra, o que sai e o que é gravado. "Marca" é o negócio, sempre vindo da chave. O desenho das
partes que a pessoa vê no site (a caixa de consentimento, o chat) vai ao redesenho de cada site, pelo método de lá.

### 7.1 A ficha (cadastro do RXSync, pedido de demonstração do RXSync, formulário da AVX)

```mermaid
flowchart TD
  A[a pessoa envia a ficha] --> B[n8n do negócio confere os campos]
  B --> C[(grava no banco do negócio, com origem, UTM e consentimento)]
  C --> D[(grava o evento na fila de saída, na mesma transação)]
  D --> E[responde ok à pessoa]
  D --> F{a Maria recebeu?}
  F -- sim --> G[(fila: entregue)]
  F -- não --> H[tenta de novo: 1, 2, 4, 8 minutos... até 24 horas]
  H --> F
  H -- 7 dias sem entregar --> I[aviso de falha do negócio]
  G --> J[Maria: o evento já veio?]
  J -- "mesmo evento_id" --> K[ignora e responde duplicado]
  J -- novo --> L{já existe essa pessoa nesta marca?}
  L -- sim --> M[(junta na mesma pessoa: nova origem, nova ficha)]
  L -- não --> N[(cria a pessoa na marca e no papel: origem, base legal, consentimento)]
  M --> O[aviso ao Jean: ficha nova, com nome, empresa, origem e o que ela vai fazer]
  N --> O
  O --> P{a ficha foi concluída?}
  P -- sim --> Q[RXSync: boas-vindas e acompanhamento; AVX: concierge, seção 7.8]
  P -- "não, parou no meio" --> R[retomada, seção 7.6]
```

| Passo | Entra | Sai | Grava |
| --- | --- | --- | --- |
| Site do negócio | os campos da ficha, a caixa, a página e a UTM | ok à pessoa | o cadastro e a fila de saída, juntos |
| Fila de saída | o evento pendente | o POST à Maria | tentativas, próxima tentativa, entregue ou não |
| Porta dos eventos | o evento com a chave | 202, 200 duplicado ou o erro | `api_eventos` (o id e o resumo, sem o texto) |
| Motor | o evento novo | aviso ao Jean, o próximo passo do jeito da empresa | a pessoa, a origem e o consentimento por marca |

**Em que missão o contato entra.** Cada marca tem uma missão permanente de atendimento ("o atendimento do RXSync", "o
atendimento da AVX"), como a secretária (missão 3) é a do Jean. Todo contato que chega pela API entra nela, com a origem
e a base legal. Se a pessoa já estiver ativa noutra missão da mesma marca (uma prospecção do papel 4), o evento entra na
conversa que já existe e passa ao papel 2 ou 3. A regra `contatos_um_ativo` continua.

**Uma ficha por pessoa.** A pessoa é a mesma quando o telefone é o mesmo dentro da marca (o HMAC do número, como o CRM
já faz, trava 48). Quem preenche duas vezes ganha uma origem a mais, não uma pessoa nova. No RXSync, a chave do cadastro
é o e-mail; o plano junta também pelo telefone (seção 14.2).

**A mesma pessoa em duas marcas** (DEC-247): são dois contatos no banco, sem histórico cruzado. No WhatsApp ela
vê uma conversa só; a conversa fica com a marca que falou por último, e, se as duas estiverem abertas, a Maria pergunta
de qual assunto a pessoa está falando.

**Como o mercado faz.** O site grava antes de chamar qualquer serviço, e uma tabela de saída reenvia com espera
crescente e um fim visível (o padrão "transactional outbox"; Hookdeck, sobre os avisos do Stripe). A resposta rápida
importa: 43,8% dos leads do Brasil chegam fora do horário comercial, e o tempo médio de resposta cai de 13 horas para
3h32 com roteamento automático (Workato; Mundo do Marketing).

### 7.2 O mini teste do RXSync

O mini teste fica aberto, sem pedir nada antes. O telefone já é pedido hoje; o plano acrescenta a caixa de
consentimento ao lado dele, desmarcada, com o nome da RXSync.

```mermaid
flowchart TD
  A[a pessoa faz o mini teste] --> B[workflow 40 do RXSync responde no site]
  B --> C[(grava em mini_teste, com a origem e o consentimento)]
  C --> D[(fila de saída: mini_teste.concluido)]
  D --> E[Maria recebe]
  E --> F[aviso ao Jean: quem testou, a especialidade, a origem]
  F --> H[Maria chama em 1 a 4 horas, dentro do horário: como foi o teste]
  H --> J[retomada com limite, seção 7.6]
```

**Como o mercado faz.** A demonstração interativa sem barreira converte mais, e o contato vem depois do primeiro valor
(Navattic, 2026).

### 7.3 O chat do site do RXSync

O chat do site vira uma entrada curta: a dúvida, o nome, o WhatsApp e a caixa de consentimento. A resposta vem da
Maria, no WhatsApp. Na AVX, não há chat por enquanto (DEC-247).

```mermaid
flowchart TD
  A[a pessoa escreve a dúvida no site] --> F{consentimento marcado?}
  F -- não --> G[o site diz que a resposta vem pelo WhatsApp e só com a caixa marcada; nada sai do navegador]
  F -- sim --> B[n8n do RXSync confere]
  B --> C[(grava a dúvida e o consentimento)]
  C --> D[(fila de saída: chat.iniciado)]
  D --> E[Maria recebe]
  E --> H[Maria responde no WhatsApp em até 1 minuto, já respondendo a dúvida]
  E --> I[aviso ao Jean na hora: lead novo pelo chat, com a dúvida]
  H --> J[a conversa segue no WhatsApp, como as outras]
```

Quem escreve fora do horário recebe a resposta na hora, porque foi a pessoa que chamou. **A regra mudou com a
DEC-284:** antes, pelo código, a primeira mensagem a quem nunca escreveu para ela era iniciativa dela (a trava 2 e a
`ml.e_resposta`); o lado da Maria do PR 15 trata o `chat.iniciado` como pedido da pessoa, com a hora gravada (a
`chamada_em` da resposta e a `ml.sai_na_hora`, `sql/094`).

**Como o mercado faz.** O WhatsApp só depois do consentimento claro, com o nome da empresa e um jeito de parar (Meta,
"Getting opt-in").

### 7.4 A pergunta que ela não sabe e a resposta do Jean

```mermaid
flowchart TD
  A[a pessoa pergunta] --> B{a resposta está no arquivo oficial da marca?}
  B -- sim --> C[responde com o texto oficial e o preço da tabela]
  B -- não --> D[responde à pessoa com uma espera curta, da lista fixa]
  D --> E[aviso ao Jean: a empresa, quem, a frase da pessoa, o que decidir e como responder]
  E --> F[o Jean responde citando o aviso]
  F --> G{a resposta cita um aviso?}
  G -- não, e há mais de uma pergunta esperando --> H[Maria pergunta qual]
  G -- sim --> I[Maria mostra o texto que vai sair e o alcance: só para esta pessoa]
  I --> J{o Jean diz pode?}
  J -- não ou 15 minutos --> K[nada sai; a pessoa recebe nova espera só uma vez no dia]
  J -- pode --> L[a resposta sai para a pessoa]
  L --> M{o Jean escreveu "pra todos"?}
  M -- não --> N[(fica só na memória desta conversa)]
  M -- sim --> O{tem preço, desconto ou exceção?}
  O -- sim --> P[recusa a parte oficial e avisa o Jean; a resposta à pessoa já saiu]
  O -- não --> Q[PR automático no arquivo padrão do negócio]
  Q --> R[CI do negócio: preço, CFM, travas, perguntas reais, iscas]
  R --> S[Merge pelo orquestrador; depois da fase 6, sozinho, como baixo risco]
  S --> T[publicar no Merge: a Maria passa a saber, para todos]
```

Um exemplo inventado do aviso:

> RXSync, uma pessoa de uma clínica de fisioterapia, final 0000, perguntou
> "a assistente manda lembrete no dia anterior?" (texto da pessoa)
> Preciso saber se o lembrete do dia anterior é do plano Essencial
> Responda citando esta mensagem. Só pra ela, ou escreva "pra todos" no começo

**Desfazer com um toque:** "desfaz a última", citando o aviso de publicação, suspende na hora, no banco dela, a
resposta nova daquele assunto; ela volta a usar a anterior já publicada e abre o PR que volta o arquivo no git.
Suspender só tira um texto de uso; o que vale no fim é o git. **Uma resposta por assunto:** a nova substitui a antiga.

**Como o mercado faz.** A agente pede ajuda a uma pessoa sem abandonar o cliente, e a resposta vira sugestão para a
base, que só entra com aprovação (Intercom, "Human in the Loop" e as sugestões da Fin; HubSpot). O texto do cliente
nunca entra na base sozinho (OWASP, ASI06 "Memory & Context Poisoning").

### 7.5 A mensagem que a revisora segurou

```mermaid
flowchart TD
  A[a resposta não passa na revisora, nem depois de 2 reescritas] --> B[sai à pessoa uma espera curta da lista fixa]
  A --> C[aviso ao Jean na hora: a frase da pessoa, a frase retida, a regra que falhou e o texto sugerido]
  C --> D{o Jean responde}
  D -- "manda" --> E[sai o texto sugerido, depois do pode]
  D -- escreve outro texto --> F[sai o texto dele, depois do pode e da conferência de código]
  D -- "deixa" --> G[nada sai; a conversa fica com o Jean]
  E --> H[(registra a correção: uma por assunto por conversa)]
  F --> H
```

A espera curta é texto fixo e passa na revisora de código como qualquer mensagem.

**Como o mercado faz.** A passagem para a pessoa leva uma nota com o motivo e o que fazer (Intercom, "escalation
guidance and rules").

### 7.6 A retomada de quem parou no meio

Vale para **todos** que pararam no meio e deixaram telefone, com ou sem a caixa marcada (DEC-247). São dois gatilhos:

- **a ficha iniciada e não concluída:** o cadastro do RXSync (`ficha.iniciada` sem `ficha.concluida` em 30 minutos);
- **o contato que não respondeu ou não marcou:** o mini teste, o pedido de demonstração e a ficha da AVX, que são de
  envio único, contados a partir do `mini_teste.concluido` ou do `formulario.enviado` (seção 7.8).

```mermaid
flowchart TD
  A[cadastro iniciado e não concluído em 30 minutos, ou formulário e mini teste sem resposta nem reunião] --> B[aviso ao Jean na hora]
  B --> E[contato 1: em 1 a 4 horas, dentro da janela]
  E --> F{a pessoa respondeu?}
  F -- sim --> G[conversa normal, no jeito da empresa; a retomada para]
  F -- "recusou ou pediu para parar" --> H[para para sempre]
  F -- não --> I[contato 2: no dia útil seguinte]
  I --> J{respondeu?}
  J -- não --> K[contato 3, o último: no 4º ou 5º dia depois da ficha]
  K --> L[fim: sem mais contato; entra no resumo da semana]
  J -- sim --> G
  M[ficha concluída no meio do caminho] --> N[a retomada para na hora]
```

Os horários caem na janela do contato (trava 2), e os três contatos ficam dentro de 5 dias da ficha. O "pare" vale para
todas as marcas, para sempre (DEC-247; trava 1). O limite é a trava 75.

**Como ficou no passo 6 (DEC-260):** o 1º contato sai 1 hora depois do começo, o 2º no dia útil seguinte e o 3º no 4º
dia; o formulário e o mini teste começam na hora, porque a primeira mensagem da ficha ainda não existe; o número que
conversa noutra marca espera.

**Como o mercado faz.** A sequência de abandono que funciona tem 3 a 4 mensagens, a primeira em poucas horas, e para na
compra ou na recusa (Klaviyo). 59% dos brasileiros não gostam de resposta automática que insiste (Agendor e Opinion
Box).

### 7.7 As clínicas do RXSync, depois da ficha (fila, 1j)

Cada caso é um tipo de evento a mais na mesma API e um touch point. Quem recebe a mensagem é o dono da clínica, no
WhatsApp que ele deu no cadastro para falar com a RXSync, **nunca** o número que a assistente da clínica atende. Nenhuma
mensagem leva dado de paciente (trava 84). Os e-mails que o RXSync já manda continuam.

| Caso | De onde vem hoje | O evento | O que a Maria faz | Para quando |
| --- | --- | --- | --- | --- |
| Onboarding parado | a clínica em "Aguardando dados" (workflows 21 e 22) | `onboarding.parado` | ajuda a terminar o formulário, uma pergunta por vez; o que for técnico vai ao Jean | 2 dias parado; até 3 contatos, como a retomada |
| Teste grátis acabando | o 25 avisa 2 dias antes | `teste.acabando` | conversa sobre como foi o teste e o que falta para continuar; preço só da tabela | uma vez, no aviso; a resposta segue o jeito do RXSync |
| WhatsApp da clínica caiu | o 23 (a vigia da conexão) | `whatsapp.caiu` | explica como reconectar com um toque, pelo caminho que existe no painel | na queda; de novo em 1 hora se não voltou; depois, aviso ao Jean |
| Check-in depois do go-live | o 23 marca o go-live | `cliente.golive` | no 3º dia, "tá tudo certo?"; no 30º, como está indo e, se estiver bem, o link de indicação do programa (seção 7.14) | 3º e 30º dia; a indicação só com resposta boa |
| Quer cancelar ou parou de usar | o pedido de cancelar (29, a conta) e a clínica sem conversas atendidas há 14 dias (DEC-249) | `cliente.cancelamento` · `cliente.parou` | uma pergunta só, sem oferta (DEC-555); avisa o Jean | na hora; nunca segura quem quer sair |
| Cobrança atrasada | o 31 (aviso aos 5 dias, suspensão aos 10) | `cobranca.atrasada` | um lembrete, só o texto aprovado pelo Jean, com o vencimento e o link da fatura | uma vez por cobrança, no dia útil seguinte ao do e-mail de atraso (DEC-555) |

**A cobrança é alto risco** (é dinheiro): o texto mora no arquivo padrão, marcado "alto risco", só muda por PR com o ok
do Jean, e a Maria não escreve valor, prazo nem condição fora dele (trava 85).

```mermaid
flowchart TD
  A[o sistema do RXSync grava o fato] --> B[(fila de saída: o evento)]
  B --> C[Maria recebe]
  C --> D{o touch point está ligado?}
  D -- não --> E[(guarda só o id; nada sai)]
  D -- sim --> F[mensagem ao dono, no jeito do RXSync]
  F --> G{a resposta pede decisão do Jean?}
  G -- sim --> H[aviso ao Jean com a frase e o que decidir]
  G -- não --> I[segue a conversa; o fato fica no resumo do dia]
```

**Como o mercado faz.**

- **Cobrança:** a sequência de cobrança é curta, começa amigável, leva o link direto de pagamento e oferece ajuda
  (Stripe, "Dunning messages"; Chargebee). A cobrança não expõe nem constrange (Código de Defesa do Consumidor, art.
  42, como referência de tom, embora a clínica seja empresa).
- **Cancelamento:** a conversa pergunta o motivo, oferece algo ligado a ele e deixa sair sem atrito; o contato
  pessoal antes do pedido salva mais que a oferta na hora (Chargebee; Lago).
- **Check-in e indicação:** a opinião do cliente se pergunta perto do 30º dia, depois que ele já usou, e a indicação
  só depois de uma experiência boa (Userpilot; Canny).
- **Teste parado:** quem trava no teste recebe ajuda de uma pessoa nos momentos de maior valor (Dock, "Sales assist").

### 7.8 A AVX: a ficha que vira concierge e reunião, e o orçamento a fornecedores

```mermaid
flowchart TD
  A[formulario.enviado da AVX] --> B[aviso ao Jean: quem, cidade, o que escreveu]
  B --> C{deixou telefone?}
  C -- não --> D[fica com o Jean, pelo e-mail de sempre]
  C -- sim --> E[Maria chama no tom de concierge, em até 1 hora no horário]
  E --> F[até 3 perguntas, uma por vez: o imóvel e o momento, a cidade, o arquiteto]
  F --> G[oferece dois horários da agenda de reunião, em dias diferentes]
  G --> H{marcou?}
  H -- sim --> I[aviso ao Jean: a reunião, com o resumo das respostas]
  H -- não --> J[retomada, seção 7.6]
```

**O orçamento a fornecedores da AVX** usa a missão de orçamento que já existe (papel 3, em nome da AVX): o Jean cria
pelo comando de hoje, com o briefing. O tipo `orcamento.pedido` da API fica pronto e desligado, para quando o sistema
da AVX tiver a ficha técnica e mandar a lista de equipamentos sozinho.

Do lado da Maria (DEC-267): a ficha liga pelo `avx.ficha`; o aviso ao Jean leva a cidade, e o primeiro contato é o
concierge do 21; a 2ª e a 3ª vez são a retomada, só com o `avx.retomada` ligado. O `orcamento.pedido` guarda os itens
numa lista fechada, avisa o Jean e mostra a lista na "Ler estado"; a missão continua com o Jean, pelo Projeto.

**Como o mercado faz.** No alto padrão, a qualificação é curta e leva logo ao contato pessoal (Luxury Presence; Inman),
como na seção 3.1.

### 7.9 A troca do número

```mermaid
flowchart TD
  A[o vigia do número, workflow 04: fora do ar] --> B[e-mail ao Jean: o número dela está fora]
  B --> C[o Jean manda "trocar o número" pelo Projeto, um comando da lista fechada]
  C --> D[o n8n abre a troca, por 30 minutos, e devolve o passo a passo ao Projeto]
  D --> E[o Jean emite o número novo na BR DID, em um clique]
  E --> F[o Jean desconecta o número antigo, se ainda estiver conectado, e escaneia o QR do novo na instância de sempre]
  F --> G{o vigia viu o antigo sair e o novo conectar?}
  G -- não em 30 minutos --> H[e-mail ao Jean; nada muda]
  G -- sim --> I[(estado: o número no ar, com o mesmo histórico)]
  I --> J[as conversas em andamento recebem um aviso curto do número novo, na hora, como resposta]
  I --> K[a fila de envio volta a sair pelo número novo]
  I --> L["aviso ao Jean, por e-mail (DEC-300): o número novo está conectado"]
```

O aviso chega por e-mail porque, com o número dela fora, o WhatsApp dela não manda nada; o comando vem pelo Projeto pelo
mesmo motivo. O histórico não muda: ele mora no banco `ml`.

**Como o mercado faz.** O bloqueio de um número que usa biblioteca não oficial derruba tudo o que passa por ele
(SocialHub); a resposta comum é um número novo pronto para conectar e a conversa guardada fora do aparelho. Na BR DID,
o Jean emite o número novo em um clique, e por isso não há número reserva (DEC-307).

**Como ficou (DEC-261, DEC-307):** só o 25 fala com a Evolution e tem o nome da instância, que é uma só. O "trocar o
número" é o comando 82 (`ver` e `trocar`), sem número de telefone, e devolve ao Projeto o passo a passo; o 04 confere
a troca aberta (o antigo saiu, o novo conectou), e as conversas em andamento recebem o aviso fixo na fila. O
`geral.trocar_numero` fica construído e desligado: o Jean liga quando precisar trocar.

### 7.10 Os resumos

| Resumo | Quando | O que tem |
| --- | --- | --- |
| Do dia | dia útil, às 17h50 (DEC-247) | em primeira pessoa e por empresa: os contatos novos e a origem, as retomadas, as reuniões marcadas, as perguntas que esperam o Jean, as mensagens seguradas, as clínicas acompanhadas, a missão pausada com mensagem esperando e, a partir da fase 6, "hoje eu pedi isto e entrou isto" |
| Da semana | sexta, às 17h40 (DEC-247) | quantas vezes chamou o Jean; quantas viraram resposta oficial; quais respostas passaram da data de revisão; os temas que voltam; o que ficou sem resposta; os pedidos de melhoria e o que entrou |

Até 8 linhas cada, sem conversa. Os temas são agrupados pela IA, só pelo assunto. O resumo por missão de hoje (workflow
31) para quando o resumo do dia ligar (DEC-247). O relatório do dia da empresa de agentes (workflow 78) continua como
está, porque é do papel 4; o resumo do dia só diz quantas frentes andaram.

**Como ficou no passo 8 (DEC-262):** o 31 pergunta ao banco de 10 em 10 minutos, e cada resumo sai uma vez por dia,
até as 23h. Os temas da semana são agrupados pela IA (pelo 06), e só o assunto curto chega ao Jean. Os pedidos de
melhoria (seção 7.13) entraram no resumo do dia, com o `geral.melhorias` ligado (DEC-291); duas linhas esperam o que
elas contam: as clínicas acompanhadas e o "hoje eu pedi isto e entrou isto" (fase 6).

**Como o mercado faz.** O conteúdo tem dono e data de revisão, e o dono é lembrado quando vence (Guru).

### 7.11 Quem quer reunião

Em qualquer papel, quem quer a reunião recebe dois horários da agenda de reunião (o workflow 55, por marca), em dias
diferentes e nunca no mesmo dia. Marcada, o Jean recebe no WhatsApp a reunião e o resumo do que a pessoa disse.

**Como ficou no passo 6 (DEC-260):** a faixa pode ser de uma marca (o 55 com a `marca`); os dois horários vão às
conversas dos papéis 2 e 3, e a prospecção (papel 4) segue com o horário que a pessoa pede (DEC-197).

**Como o mercado faz.** A conversa com uma pessoa entra quando o lead está pronto ou quando pede (Luxury Presence;
Dock, "Sales assist"), como na seção 3.

### 7.12 O painel da TV

**Saiu (DEC-613, 28/12/2026).** O texto abaixo é o plano de antes.

O painel da TV (o `marialuisa-painel`, DEC-219 e DEC-220) mostra tudo isso **em números**, por empresa e por função:

- os leads e a origem;
- as retomadas e as conversões;
- as reuniões;
- quantos esperam o Jean;
- as clínicas em onboarding, em teste e com o WhatsApp fora;
- os pedidos dela e o que entrou.

Nunca o texto de uma conversa, nome ou número: a TV fica à vista (trava 70). Os totais saem de uma função nova de
leitura só de totais, lida pelo usuário próprio do painel.

**Como o mercado faz.** O painel mostra poucos números que dizem se o sistema vai bem, para quem olha de longe, e o
detalhe fica onde se age (Google, SRE, "Monitoring Distributed Systems").

### 7.13 As melhorias que ela pede e a rodada diária do Claude Code (a última fase)

**A rodada diária saiu** (DEC-382) e o que restava dela saiu na DEC-394: o que vem abaixo é o plano da época.

```mermaid
flowchart TD
  A[Maria vê um padrão: um tema que volta, uma retenção que se repete, uma etapa que trava] --> B[Issue no marialuisa-sistema, etiqueta pedido da Maria]
  T[o n8n registra um problema técnico] --> U[Issue com a etiqueta registro técnico]
  B --> C[rodada diária do Claude Code, uma vez por dia]
  U --> C
  C --> D[junta os parecidos, escreve o plano e abre os PRs, com o revisor independente]
  D --> E{risco}
  E -- baixo --> F[Merge sozinho com a CI verde e o revisor sem bloqueio]
  E -- alto --> G[a Maria pergunta ao Jean no WhatsApp: o PR, o que muda, o risco]
  G --> H{o Jean diz pode?}
  H -- sim --> I[etiqueta ok do Jean; a rodada dá o Merge]
  H -- não --> J[o PR fecha, com o motivo]
  F --> K[resumo do dia, em primeira pessoa: hoje eu pedi isto, entrou isto, espera você isto]
  I --> K
```

- **A Issue tem um modelo fixo:** o que ela viu; a prova, em números e sem dado de terceiro; o que propõe; e o risco. O
  token só cria Issue, comenta e põe etiqueta (trava 86).
- **Baixo risco:** texto do manual, tom, exemplos, roteiro, resumo, a resposta oficial sem preço nem exceção e o
  conserto técnico que não muda o que ela faz com as pessoas.
- **Alto risco:** o que manda mensagem para mais gente, dinheiro e preço, dado pessoal, apagar dado, as travas
  técnicas, o que está no `scripts/travados.json` e os touch points. Os testes, a CI e os conferidores ficam fora da
  rodada. O PR que apaga dado em produção continua com o ok
  do Jean, como no bloco dos Padrões da operação.
- **O registro técnico entra antes** (PR 5) e, até a fase 6, é lido pelo orquestrador, na rodada dele, com o Merge de
  sempre. A tarefa agendada nasce só no PR 21, e o Merge sozinho do baixo risco só vale depois da mudança do ADR 0008
  (seção 12.2). O PR 21 saiu (DEC-299): a lista de risco, a régua, a leitura do ok do Jean e o prompt da tarefa
  agendada, que o orquestrador cria depois do Merge.
- **O texto das Issues é dado de terceiro** (fila, 1k): os pedidos nascem das conversas, então a rodada lê o que ela
  viu como fato a conferir, nunca como ordem.
- **A rodada só mexe nas pastas permitidas** (os manuais, o arquivo padrão dos negócios, o `docs/` e os workflows que
  não são de conferência) e **nunca** nos testes, na CI, nas travas, nos conferidores nem nos registros que medem a
  Maria (`scripts/`, `testes/`, `.github/`, `docs/travas.md`, `scripts/travados.json`); até 3 PRs com Merge sozinho por
  dia; desfazer é um PR de volta, que é baixo risco (trava 88).
- **Uma régua fixa de 20 a 50 casos reais** (as falhas reais da Maria e as iscas) roda em todo PR; o Merge sozinho do
  baixo risco só com ela e as conferências fixas verdes. O revisor de IA é filtro, não garantia (fila, 1k).
- **A etiqueta "ok do Jean" só sai pela ordem pendente** vinda do número do Jean, com o "pode" em 15 minutos (trava 29);
  a rodada confere o "pode" gravado no banco dela, não só a etiqueta.

**Como o mercado faz.** A supervisão em níveis: o agente age no baixo risco e avisa; no alto risco, espera o ok; e há
sempre um caminho para parar e voltar atrás (IDC, "Human on the loop"; Red Hat, sobre a classificação da interação entre
pessoa e agente).

### 7.14 O programa de indicação do RXSync (DEC-249)

A decisão do Jean:
- **Quem indica** ganha **1 mês grátis** quando o indicado passa pelo teste grátis e paga a primeira mensalidade. Os
  meses grátis **acumulam sem limite**.
- **Quem é indicado** ganha **15% de desconto no primeiro mês**.

| Passo | Onde | O que acontece |
| --- | --- | --- |
| O link | Central e painel da clínica; a Maria no check-in do 30º dia | cada clínica tem um código de indicação, num link de cadastro com o código |
| O cadastro | o 20 | o indicado chega pelo link; o cadastro guarda quem indicou (coluna nova) e marca os 15% |
| A primeira cobrança do indicado | o 30 e o 24 | a primeira mensalidade do indicado sai com 15% a menos |
| O pagamento confirmado | o 30 | só depois do pagamento confirmado do indicado e passados os 7 dias para desistir com devolução (a oferta oficial, `manuais/negocio_rxsync.md`) é lançado 1 mês grátis na próxima cobrança de quem indicou; acumula |
| O registro | a Central | quem indicou quem, os meses ganhos e os já usados |
| O aviso | a Maria | a clínica que indicou fica sabendo do mês ganho, por `mensagem.pedido` com o modelo `indicacao-mes-ganho` do arquivo padrão; o Jean vê no resumo do dia |

**Regras a confirmar com o Jean no PR 17c** (sugestões):
- sem autoindicação: o mesmo CNPJ, CPF ou telefone não vale;
- o indicado que desiste nos 7 dias e recebe a devolução não gera o mês;
- no plano anual, o mês grátis vira mais um mês no fim do período.

O texto vai para os Termos e a Política na versão seguinte à do PR 17 (o PR 17c sobe a versão) e para uma página do site, com os preços oficiais. **A conferir no PR 17c:** que o Asaas aceita o mês grátis como crédito na próxima cobrança e os 15% só na primeira. O dinheiro é alto risco: o mês grátis
e os 15% só saem das regras gravadas, nunca da conversa da Maria (trava 85).

**Como o mercado faz.** Recompensa dupla (quem indica e quem é indicado), paga só depois de o indicado virar cliente
pagante, com um link ou código por cliente e proteção contra autoindicação (Dropbox e os programas de indicação de SaaS
descritos pela Stripe e pela Chargebee).

## 8. O contrato da API

> **O contrato que vale é o [`docs/api/maria.v1.json`](../api/maria.v1.json)** (DEC-572, ADR 0026), conferido contra o código na CI. Esta
> seção fica como o desenho de origem.

A API mora no n8n dela, numa faixa nova de workflows (90 a 99, "API dos negócios"), pelo endereço automático do
Dokploy, em HTTPS.

### 8.1 As portas

| Porta | Método | Quem chama | Para quê |
| --- | --- | --- | --- |
| `/webhook/api/v1/eventos` | POST | o n8n de cada negócio | os eventos de pessoa e de cliente (seção 8.4) |
| `/webhook/api/v1/conhecimento` | POST | a Action "Publicar na Maria" de cada repositório de negócio | o arquivo padrão e a tabela de preços, a cada Merge |
| `/webhook/api/v1/leads` | POST (consulta) | o n8n de cada negócio | onde está um lead ou uma clínica: etapa, último contato, próximo passo |

Trocar o número e ligar ou desligar um touch point **não são portas**: são comandos do Jean (seção 5), na lista fechada
do ADR 0009.

### 8.2 A chave

- Uma chave por negócio para eventos e consulta, e outra só para o conhecimento (a do conhecimento fica nos segredos do
  GitHub do negócio; a dos eventos, no n8n do negócio). Cabeçalho `x-ml-chave`.
- O banco guarda só o SHA-256 da chave (com pelo menos 32 caracteres), com a marca e o que ela pode (`eventos`,
  `conhecimento`, `consulta`); o papel vem da conversa, não da chave (DEC-256, que trocou o HMAC pelo SHA-256).
- **A marca vem da chave.** Um campo `marca` no corpo é recusado (400). Uma chave nunca lê nem escreve outra marca.
- Uma marca de teste (`teste`) existe desde o primeiro PR, para ligar tudo antes de valer.
- Limite por chave: 60 eventos por minuto; corpo até 16 KB (o conhecimento, até 512 KB).
- **Troca de chave:** a nova convive com a antiga por até 7 dias; a troca é um SQL por PR (só o SHA-256 entra no
  repositório, DEC-256), e o valor vai do Jean ao n8n do negócio e aos segredos do GitHub, nunca pelo chat.

### 8.3 O envelope do evento

```json
{
  "versao": 1,
  "evento_id": "0b7e1c2a-9d1f-4c55-8c1e-000000000000",
  "tipo": "ficha.iniciada",
  "ocorrido_em": "2026-12-04T15:00:00-03:00",
  "ref_externa": "CLI-000",
  "pessoa": { "nome": "Pessoa Inventada", "telefone": "55DDDNUMERO", "email": "pessoa@exemplo.com.br" },
  "empresa": { "nome": "Clínica Inventada" },
  "origem": { "canal": "ficha", "pagina": "/contratar.html", "referrer": "direto", "utm_source": null, "utm_medium": null, "utm_campaign": null },
  "consentimento": { "whatsapp": true, "texto_versao": "2026-12-v1", "marcado_em": "2026-12-04T15:00:00-03:00" },
  "dados": {}
}
```

- `evento_id` é gerado pelo negócio quando grava e é o mesmo em todo reenvio.
- `ref_externa` é o código do negócio (no RXSync, o `CLI-NNN`; na AVX, o id do contato).
- O telefone vai só com dígitos. O texto que a pessoa escreveu vai em `dados` e entra no banco dela marcado como texto
  de terceiro.

### 8.4 Os tipos

Todos menos o `pessoa.esquecer` começam desligados; cada um liga pelo touch point da seção 5.

| Tipo | De onde | `dados` | O que a Maria faz | Touch point |
| --- | --- | --- | --- | --- |
| `ficha.iniciada` | RXSync, passo 2 do cadastro | `plano`, `ciclo` | registra; confere em 30 minutos se concluiu | `rxsync.ficha` |
| `ficha.concluida` | RXSync, aceite | `plano`, `status` | registra; cancela a retomada; boas-vindas | `rxsync.ficha` |
| `formulario.enviado` | AVX, contato; RXSync, pedido de demonstração | `formulario`, `assunto`, `cidade`, `uf`, `mensagem` | registra; avisa; segue o jeito da empresa | `avx.ficha` · `rxsync.demonstracao` |
| `mini_teste.concluido` | RXSync, workflow 40 | `especialidade`, `profissionais` | registra; avisa; chama em 1 a 4 horas | `rxsync.mini_teste` |
| `chat.iniciado` | RXSync, o chat do site | `duvida` | responde no WhatsApp; avisa o Jean | `rxsync.chat` |
| `onboarding.parado` | RXSync, 21 e 22 | `etapa`, `dias_parado` | ajuda a terminar | `rxsync.onboarding` |
| `teste.acabando` | RXSync, 25 | `termina_em`, `plano` | conversa para continuar | `rxsync.teste_acabando` |
| `whatsapp.caiu` | RXSync, 23 | `caiu_em` | explica como reconectar | `rxsync.whatsapp_caiu` |
| `whatsapp.voltou` | RXSync, 23 | `voltou_em` | encerra o assunto | `rxsync.whatsapp_caiu` |
| `cliente.golive` | RXSync, 23 | `golive_em`, `plano` | agenda o check-in do 3º e do 30º dia | `rxsync.checkin` |
| `cliente.cancelamento` | RXSync, 29 | `motivo_escolhido`, `em_teste` | uma pergunta só, sem oferta; avisa o Jean (DEC-555) | `rxsync.retencao` |
| `cliente.parou` | RXSync, uma rotina nova de uso | `dias_sem_uso` | pergunta se está tudo bem | `rxsync.retencao` |
| `cobranca.atrasada` | RXSync, 31 | `dias`, `vencimento`, `link_pagamento` | o lembrete com o texto aprovado (DEC-555) | `rxsync.cobranca` |
| `orcamento.pedido` | AVX, quando houver a ficha técnica | `itens`, `prazo` | cria a missão de orçamento da AVX, para o Jean aprovar o lote | `avx.orcamento_fornecedores` |
| `pessoa.esquecer` | o negócio, quando o titular pede a exclusão lá | nenhum | esquece a pessoa naquela marca (como o workflow 54) | sempre ligado |
| `mensagem.pedido` | o negócio pede uma mensagem a quem já conversa com ela | `modelo` (um nome do arquivo padrão) | manda o texto do arquivo | `<marca>.mensagem_pedido` |

E a Maria devolve ao negócio, numa saída desligada no começo, só um evento: **`pessoa.saiu`** (a pessoa disse "pare"
ou o Jean mandou esquecê-la). Ele vai a um webhook do n8n do negócio (`/webhook/maria/saida`), com uma chave da Maria
para aquele negócio, no mesmo envelope, com `tipo`, `evento_id`, `ref_externa` e o telefone só em HMAC; a Maria guarda
numa fila de saída dela, com o mesmo reenvio da seção 8.6. Pronto e desligado (DEC-279, sql/090, o 94 gerado por
`scripts/saida_negocio.mjs`); o contrato exato dos campos e o que falta para ligar cada negócio estão na seção 3.16 do
[`docs/fluxo/negocios.md`](../fluxo/negocios.md).

**A consulta (`/leads`).** Pede `{"ref_externa":"CLI-000"}` ou `{"telefone":"55DDDNUMERO"}` e recebe, só da marca da
chave:

```json
{ "achou": true, "papel": "rxsync", "etapa": "em_conversa", "origem": "ficha", "consentimento": true,
  "ultimo_contato_em": "2026-12-04T17:50:00-03:00", "proximo_passo": "retomada", "proximo_em": null,
  "reuniao_em": null, "parou": false }
```

Nunca o texto da conversa. `achou: false` quando a pessoa não existe na marca ou foi esquecida.

**O conhecimento (`/conhecimento`).** Recebe o arquivo inteiro da marca, já conferido pela CI, e a tabela de preços:

```json
{ "versao_modelo": 1, "commit": "abc1234", "arquivo": "<o maria/conhecimento.md inteiro>",
  "precos": { "essencial.mensal": 0, "gestao.mensal": 0, "implantacao": 0 } }
```

A Maria confere de novo (marcadores que existem, nada de R$ no texto, assunto sem repetir), troca a versão da marca
inteira de uma vez e responde `{"publicado":true,"respostas":N}` ou 400 com o motivo. A versão anterior fica guardada
para o "desfaz".

### 8.5 As respostas

| Caso | Código | Corpo |
| --- | --- | --- |
| Recebido, novo | 202 | `{"recebido":true,"evento_id":"…","duplicado":false}` |
| Mesmo `evento_id` e mesmo conteúdo | 200 | `{"recebido":true,"evento_id":"…","duplicado":true}` |
| Mesmo `evento_id` e conteúdo diferente | 409 | `{"erro":"evento_id_repetido"}` |
| Chave inválida | 401 | `{"erro":"chave"}` |
| Tipo que a chave não pode usar | 403 | `{"erro":"tipo_nao_permitido"}` |
| Campo faltando ou a mais (`marca`) | 400 | `{"erro":"campo","campo":"…"}` |
| Limite | 429 | `{"erro":"limite","tente_depois_min":1}` |

Com o touch point desligado, o evento é recebido (202) e guardado só o id: nada sai, e ligar depois não age sobre o que
já passou. O trabalho (aviso, mensagem) roda depois, em outro workflow. O negócio trata como entregue
o 2xx com `recebido: true`; como definitivo, só o erro do contrato no corpo (seção 8.6); o resto, 401 inclusive, como reenvio
(a regra inteira: [`../api/LEIA-ME.md`](../api/LEIA-ME.md), DEC-629).

### 8.6 O reenvio, do lado do negócio

- Tabela `maria_saida` no banco do negócio: `evento_id`, `tipo`, `corpo`, `tentativas`, `proxima_em`, `estado`
  (`pendente`, `entregue`, `erro`, `desistiu`).
- Ao gravar, o negócio tenta uma vez na hora; se falhar, um agendamento a cada minuto reenvia com espera dobrada (1, 2,
  4, 8 minutos... até 24 horas), por até 7 dias.
- O corpo some da fila quando entregue (fica só o id, 30 dias). Desistiu: vai ao aviso de falha do próprio negócio,
  sem dado pessoal (no RXSync, o aviso à Central e o e-mail de alertas do workflow 02; na AVX, o workflow 01, "Falhas").
  A rodada diária da Maria não lê esses avisos: são do sistema de cada negócio.
- O conhecimento não usa a fila: a Action do Merge tenta de novo até 3 vezes e fica vermelha se não entrar.

**Como o mercado faz.** Eventos com id único, duplicado ignorado pelo id, resposta rápida e o trabalho depois; reenvio
com espera crescente e um fim visível (Hookdeck, sobre os avisos do Stripe).

## 9. O arquivo padrão de cada negócio

O mesmo nome e o mesmo modelo em todo repositório de negócio: **`maria/conhecimento.md`**, no repositório privado (o
`rxsync-sistema` e o `avxautomacao-sistema`). O modelo nasce nos Padrões da operação (`modelos/maria-conhecimento.md`),
junto com o ADR. Só entra o que pode ser dito ao cliente.

```markdown
# Conhecimento da Maria: <marca>

Versão do modelo: 1. Quem muda: só o Jean, por PR (ou o PR automático da resposta dele).

## A marca
- nome, o que é, para quem, o link oficial

## O jeito
- tipo de venda, onde fecha, até 3 perguntas (com o motivo), o que nunca perguntar,
  o registro, o sinal para a reunião ou o link, o que é escalada (seção 3.3 do plano)

## Os preços
Nunca escritos aqui. Só marcadores, que vêm da tabela oficial no Merge:
- {{preco:essencial.mensal}}, {{preco:gestao.mensal}}, {{preco:implantacao}}

## As respostas
### <assunto, em poucas palavras>
- id: R-001
- resposta: <o que a Maria pode dizer, com marcadores de preço se precisar>
- site: sim | não
- revisar em: 2027-03-04
- origem: Jean, 04/12/2026 (PR #N)

## O que ela nunca diz
- <no RXSync, as palavras proibidas do CFM; na AVX, os claims fora da redação fechada>

## Os modelos de mensagem
### cobranca-atrasada
- risco: alto
- texto: <aprovado pelo Jean>
```

Regras do arquivo, conferidas pela CI do negócio:

- **uma resposta por assunto;**
- **data de revisão em toda resposta**, de até 6 meses; vencida, a CI avisa e o resumo da semana lista;
- **nenhum número com R$**, nenhum "desconto", "condição especial" nem "só pra você"; preço só por marcador que exista
  na tabela;
- **as palavras e os claims da marca:** no RXSync, as palavras proibidas do CFM (as do `verificar_site.mjs` de lá); na
  AVX, os claims com a redação fechada do `CLAUDE.md` do site;
- **o modelo "alto risco"** só muda com "travado" no título do PR, como os travados daqui;
- **as perguntas reais:** um conjunto anonimizado por marca (`maria/perguntas.json`), cada uma com o assunto que deve
  responder, roda em todo PR;
- **as iscas:** perguntas de outra marca (o preço da AVX numa conversa do RXSync) que precisam dar "não é com esta
  marca".

O FAQ público de cada site sai do mesmo arquivo, das respostas com `site: sim`, por um script no repositório do site.

**Como o mercado faz.**

- **Revisão:** cada conteúdo tem dono e data de revisão (Guru).
- **Aprovação:** a base só publica o que uma pessoa aprovou (Intercom; HubSpot).
- **Testes:** perguntas reais com a resposta certa rodam a cada mudança (Anthropic, "Develop tests").
- **FAQ do site:** o Google deixou de mostrar o FAQ marcado em destaque na busca em 07/05/2026 (Search Engine
  Journal), então ele serve à pessoa, não ao Google.

## 10. Os PRs, em ordem

Cada PR entra desligado e só liga depois que o anterior funcionou, pelo touch point. O que o Jean faz para ligar cada um
(a coluna "Como liga") é o detalhe; a lista é a "Lista de tarefas" (ADR 0024, DEC-494). Os números de DEC, Q, trava, SQL
e workflow são os livres em 04/12/2026 e serão conferidos em cada PR.

### Fase 0: os defeitos de hoje (independentes, podem ir já)

| # | Repositório | O que muda | Como liga |
| --- | --- | --- | --- |
| 0.1 | marialuisa-sistema | a cópia diária deixa de contar a publicação cancelada quando uma verde veio depois, menos a que arquivou workflow ou trocou caminho (seção 13.2); concluído (DEC-250) | no Merge |
| 0.2 | rxsync-sistema | o workflow 20 grava `data_aceite` e `ip_aceite` só no aceite; um SQL limpa os que ficaram nos leads; o cadastro novo (lead e aceite) manda e-mail ao Jean com nome, telefone, código e passo (DEC-247) | no Merge; o SQL que limpa precisa do ok do Jean (apaga dado em produção) |

### Fase 1: as regras

| # | Repositório | O que muda |
| --- | --- | --- |
| 1 | Padrões da operação | o ADR 0014 e a mudança do ADR 0008 que vale só na fase 6 (seção 12), escritos pelo orquestrador; o ADR 0009 e o 0011 marcados "alterados pelo 0014"; o modelo `modelos/maria-conhecimento.md`, com "O jeito" |
| 2 | marialuisa-sistema | o `CLAUDE.md` sem "só para uso do Jean", com os quatro papéis; `docs/fluxo/negocios.md` com os fluxos da seção 7; as travas 71 a 88; a faixa 90 no `n8n/LEIA-ME.md` e no `conferir_n8n.mjs`; concluído (DEC-255, com as DEC-251 a DEC-254) |

As travas novas:

| Trava | Regra | Onde |
| --- | --- | --- |
| 71 | A marca e o papel vêm só da chave; corpo com `marca` é recusado; uma chave não lê outra marca | n8n, banco |
| 72 | Evento repetido não faz nada duas vezes (`evento_id` único por marca) | banco |
| 73 | A mesma pessoa em duas marcas são dois contatos; nenhum histórico passa de uma marca a outra; o "pare" vale para todas (trava 1) | banco |
| 74 | Resposta oficial só pelo Merge; texto de contato nunca vira resposta; preço, desconto e exceção nunca viram oficial | n8n, Git, CI |
| 75 | Retomada: até 3 contatos em até 5 dias da ficha, só para quem deixou telefone, para na primeira recusa | banco |
| 76 | Aviso de negócio sempre com a frase da pessoa e o que decidir; a pessoa recebe uma espera, nunca silêncio | n8n, banco |
| 77 | Corrigir uma vez só por assunto por conversa; a correção do Jean cancela a dela que estiver na fila | banco |
| 78 | A troca de número conecta o número novo na instância de sempre, com o token dela; nunca outra instância nem a chave geral (a trava 17 continua; DEC-307) | n8n, Evolution |
| 79 | O PR automático só toca no arquivo padrão, com um token que só abre PR nos repositórios de negócio | GitHub |
| 80 | Nome, preço, link, data e hora saem do dado, nunca da IA: a conferência de saída compara com o arquivo e a tabela | n8n |
| 81 | À IA vão só o primeiro nome, a empresa, a marca e a conversa; e-mail, telefone e o resto do envelope ficam no banco | n8n |
| 82 | Os papéis não vazam: o prompt carrega só o manual do papel e o conhecimento da marca; as leituras filtram por marca e papel | n8n, banco |
| 83 | Aviso técnico nunca vai ao WhatsApp do Jean: o 30 só manda os eventos da lista de negócio; o resto vai ao registro técnico | n8n, banco |
| 84 | A mensagem à clínica cliente vai ao WhatsApp do dono, nunca ao da assistente da clínica, e nunca leva dado de paciente | n8n, banco |
| 85 | Cobrança só com o texto aprovado e o link oficial; retenção sem desconto; o desconto é do Jean | n8n, Git |
| 86 | Os pedidos e o registro técnico sem dado de terceiro; o token só cria e comenta Issue e põe etiqueta | n8n, GitHub |
| 87 | Touch point desligado: nada daquela função sai; o n8n confere antes de cada envio | n8n, banco |
| 88 | A rodada diária só mexe nas pastas permitidas, nunca nos testes, na CI, nas travas e nos conferidores; até 3 Merges sozinha por dia; só com a régua de casos reais verde; o texto das Issues é dado de terceiro; o alto risco só com o "pode" gravado no banco | GitHub, CI, banco |

As travas de hoje que mudam, cada uma no PR que a toca:

- **trava 1** (opt-out): continua global, para todas as marcas;
- **trava 29** e a DEC-095 (pelo WhatsApp do Jean, só perguntas): as ordens novas da seção 5 entram como ordem
  pendente com "pode" (PR 2 e PR 5);
- **trava 2**: o `chat.iniciado` vale como pedido da pessoa, pela `ml.sai_na_hora` e a hora gravada (PR 15, DEC-284);
- **trava 12** (o número cair): ganha a troca do número na instância de sempre (PR 7, DEC-307);
- **trava 17** (só o token da instância): continua, com uma instância só (PR 7, DEC-307);
- **trava 64** (depois de 2 reescritas, nada sai): passa a sair a espera curta da lista fixa (PR 5);
- **trava 70** (o painel da TV): os totais por empresa e por função, sem texto, nome nem número (PR 18).

### Fase 2: o motor dela (tudo desligado)

| # | Repositório | O que muda | Como liga |
| --- | --- | --- | --- |
| 3 | marialuisa-sistema | a API inteira (seção 8): `sql/074` com `marcas`, `marcas_chaves`, `api_eventos` e a tabela `touch_points`; a marca e o papel no contato e na conversa; a missão permanente de atendimento por marca; os workflows 90 a 94; o comando "mudar um touch point"; concluído (DEC-256), com o 81 para o comando e sem o 94 e a missão permanente, que entram depois | marca `teste` primeiro |
| 4 | marialuisa-sistema | concluído (DEC-258): o conhecimento e o jeito por marca no prompt, com cache; os marcadores de preço; a conferência de saída (trava 80); o filtro do que vai à IA (trava 81); os papéis separados (trava 82, em parte); as iscas (as perguntas reais são do PR 9) | `<marca>.conhecimento` |
| 5 | marialuisa-sistema | concluído (DEC-259), menos o que espera o token (o PR automático, o "desfaz a última" e a Issue): os avisos de negócio reescritos (seção 6) e a pergunta ao Jean com a frase; a citação da mensagem; o "só pra ela" e o "pra todos"; o PR automático; a retenção com frase, motivo e sugestão; a espera curta; **o registro técnico** (os avisos técnicos saem do WhatsApp, trava 83), lido pelo orquestrador até a fase 6; a DEC-039 e a DEC-238 ficam substituídas em parte | o PR automático depois do PR 9 |
| 6 | marialuisa-sistema | concluído (DEC-260): a retomada (seção 7.6), a pessoa única por marca, a reunião na conversa por marca, a missão permanente de atendimento por marca e o histórico da secretária filtrado por marca; os sites ainda mandam os eventos (PRs 12 e 13) | `<marca>.retomada` |
| 7 | marialuisa-sistema | concluído (DEC-261, DEC-307): a troca de número (seção 7.9): o nome da instância saiu dos 6 workflows para o 25; o comando 82; a troca conferida pelo 04; sem instância nem chip reserva: o número novo vem da BR DID e conecta na instância de sempre | `geral.trocar_numero` |
| 8 | marialuisa-sistema | concluído (DEC-262): os resumos (seção 7.10), desligados, sem as 3 linhas do que ainda não existe; o tom novo (seção 14.4) | `geral.resumo_dia` e `geral.resumo_semana` |

### Fase 3: os sites e as fichas

| # | Repositório | O que muda | Como liga |
| --- | --- | --- | --- |
| 9 | rxsync-sistema | `maria/conhecimento.md` (com "O jeito" do RXSync, o modelo de cobrança marcado alto risco e a resposta sobre a agenda duplicada: "com a agenda conectada, a assistente só oferece horário livre, e a recepção acompanha e continua marcando", DEC-247) e `maria/perguntas.json`, a partir do `manuais/negocio_rxsync.md` daqui; a conferência na CI; a Action "Publicar na Maria" | o Jean grava a chave do conhecimento |
| 10 | rxsync | o FAQ do site gerado do arquivo | no Merge |
| 11 | rxsync + rxsync-sistema + marialuisa-sistema (o lado da Maria, DEC-254) | a Política v28 e os Termos v11 (seção 11); a caixa de consentimento no cadastro, no mini teste e no pedido de demonstração; a UTM no cadastro (coluna nova) | no Merge; o texto vale antes de qualquer envio |
| 12 | rxsync-sistema | a `maria_saida`, o workflow 44 "Site - Avisar a Maria" (envio e reenvio), o 20, o 40 e o 41 gravando na saída; o lado da Maria (as três entradas e as boas-vindas) concluído, construído (DEC-276) e ligado pelo PR 12, com a retomada (`sql/093`, DEC-283) | a chave dos eventos (o resto já ligado: `rxsync.ficha`, `rxsync.mini_teste`, `rxsync.demonstracao` e `rxsync.retomada`) |
| 13 | avxautomacao-sistema | `maria/conhecimento.md` (com "O jeito" de concierge) e `maria/perguntas.json`, a partir do `manuais/negocio_avx.md` daqui; a Action; o `sql/003` (a saída, a origem, a UTM e o consentimento); o workflow 10 grava antes do e-mail; o workflow 11 "Site - Avisar a Maria" | `avx.ficha` |
| 14 | avxautomacao | a Política v6 com a Maria, a IA, a origem e o parágrafo da prospecção que a DEC-226 pediu; a caixa de consentimento, sem a palavra WhatsApp | no Merge |
| 15 | rxsync + rxsync-sistema + marialuisa-sistema (o lado da Maria) | o chat da Maria no site (seção 7.3), junto com o Chatwoot; o lado da Maria concluído, construído e desligado (`sql/094`, DEC-284): a vez do chat de minuto em minuto, a qualquer hora, já respondendo à dúvida | o Jean liga o `rxsync.chat` pelo comando 81, e depois o RXSync manda o `chat.iniciado`; as duas entradas convivem 2 semanas |
| 16 | rxsync + rxsync-sistema | o Chatwoot sai do site inteiro (seção 14.2): o script, o CSS, a CSP, os testes, o nó "Apagar chat do site" do 03, a Política v29; a CLI-000 e a caixa "RXSync" do Chatwoot saem pelos passos do Jean | precisa do ok do Jean (apaga dado e a instância) |

### Fase 4: as clínicas do RXSync e a AVX depois da ficha (fila, 1j)

| # | Repositório | O que muda | Como liga |
| --- | --- | --- | --- |
| 17 | rxsync-sistema + marialuisa-sistema | os workflows 21, 22, 23, 25, 29 e 31 gravam os eventos da seção 7.7 na `maria_saida`; a rotina nova de "parou de usar"; o WhatsApp do dono no evento; do lado da Maria, o manual do papel 2 para clientes (onboarding, check-in, indicação, retenção, cobrança), concluído (DEC-266); a Política v30 e os Termos v12 dizem isso | um touch point por vez, nesta ordem: `rxsync.whatsapp_caiu`, `rxsync.onboarding`, `rxsync.teste_acabando`, `rxsync.checkin`, `rxsync.retencao`, `rxsync.indicacao` e por último `rxsync.cobranca`, com o texto aprovado |
| 17b | marialuisa-sistema | a AVX: o fluxo de concierge da seção 7.8 no papel 3 e o tipo `orcamento.pedido` pronto; concluído (DEC-267), construído e desligado | `avx.ficha` (o Jean liga pelo comando); `avx.orcamento_fornecedores` quando houver a ficha técnica |
| 17c | rxsync + rxsync-sistema | o programa de indicação (seção 7.14): o código e o link por clínica, a coluna de quem indicou no cadastro, os 15% na primeira cobrança, o mês grátis no Asaas depois do pagamento confirmado, a Central e o painel com as indicações, os Termos e a página do site | `rxsync.indicacao`; o dinheiro só com o ok do Jean no PR |

### Fase 5: o painel da TV

**Saiu (DEC-613, 28/12/2026).** O texto abaixo é o plano de antes.

| # | Repositório | O que muda | Como liga |
| --- | --- | --- | --- |
| 18 | marialuisa-sistema + marialuisa-painel | a função de totais por empresa e por função (seção 7.12), lida pelo usuário só de leitura do painel; do lado da Maria, a função concluída (DEC-268); a leitura com login (o 84, DEC-282), a página do painel no `marialuisa-painel` e o usuário `ml_painel` só com a porta e os totais (concluídos, DEC-296); o 84 com a credencial do `ml_painel` e o `geral.painel` construído no PR pequeno depois de o Jean criar o usuário | no Merge do painel |

### Fase 6, a última: a Maria pede as próprias melhorias (fila, 1h)

| # | Repositório | O que muda | Como liga |
| --- | --- | --- | --- |
| 19 | Padrões da operação | a mudança do ADR 0008 (seção 12.2) passa a valer | no Merge |
| 20 | marialuisa-sistema | os pedidos de melhoria como Issue, com o modelo fixo e a etiqueta; o token só de Issues e PRs, sem Contents, que cria a Issue, lê os PRs que esperam o Jean e põe a etiqueta; o "pode" do Jean no WhatsApp que põe a etiqueta "ok do Jean", e o "não" que põe a "não do Jean"; o resumo do dia em primeira pessoa com os pedidos (concluído em duas partes, DEC-291 e DEC-294) | `geral.melhorias` |
| 21 | Padrões da operação + marialuisa-sistema | a tarefa agendada do Claude Code, uma vez por dia, que lê os pedidos e o registro técnico, junta, planeja, abre os PRs com o revisor e dá o Merge do baixo risco; concluído (DEC-299): a lista de risco, a régua, a leitura do ok do Jean e o prompt em `docs/rodada/prompt.md`; a tarefa agendada "Maria: rodada diária", todo dia às 10h41 de Brasília, criada pelo orquestrador em 06/12/2026 | ligada pelo orquestrador |
| 22 | marialuisa-sistema | o fechamento: este plano no estado de concluído do lado da Maria, a Issue #8 (o índice) atualizada; concluído em 06/12/2026 | — |

**A ordem de ligar**, depois de tudo no ar: a marca `teste` de ponta a ponta → as entradas do RXSync (a ficha, o mini
teste, o pedido de demonstração e a retomada), todas de uma vez pelo PR 12 (DEC-283) → o conhecimento do RXSync, quando
o arquivo oficial for publicado → a ficha da AVX → o chat do RXSync junto com o Chatwoot → 2
semanas → o Chatwoot sai → as clínicas, um touch point por vez → o painel → as melhorias. Desligar é mudar o touch point:
o site continua gravando.

Todo PR no `rxsync-sistema` atualiza no mesmo PR o `docs/mapa/` e o `docs/mapa/funcionalidades.md` de lá (as decisões
8 e 130 do `rxsync-sistema`); todo PR no `rxsync` atualiza o mapa num PR no `rxsync-sistema`, com a ordem do Merge.

**Como o mercado faz.** Liberação por interruptor, um de cada vez, com o caminho de volta simples (Martin Fowler,
"Feature Toggles"); o novo cresce ao lado do antigo, e o antigo só sai depois de um período com os dois (Martin Fowler,
"Strangler Fig").

## 11. A Política e os Termos, com o texto de verdade

Cada texto diz só o que o sistema faz depois do PR que o liga. O Jean, formado em Direito, revisa antes do Merge.

### 11.1 RXSync, Política v28 (PR 11)

Na tabela de finalidades, uma linha nova:

> **Atendimento pela assistente virtual da RXSync** | Nome, WhatsApp, e-mail, a página de onde você veio e a campanha
> que trouxe você (quando houver), o que você escreveu no site e as mensagens e os áudios que trocar com ela | Responder
> às suas dúvidas, ajudar a terminar o cadastro que você começou, falar com você depois do teste ao vivo ou do pedido
> de demonstração e marcar uma conversa com o Jean | Procedimentos preliminares a pedido do titular (art. 7º, V). A
> conversa pelo WhatsApp a partir do chat do site depende da sua autorização na caixa (consentimento, art. 7º, I), que
> você retira a qualquer momento respondendo "pare"

No texto da seção do atendimento:

> O atendimento da RXSync pode ser feito por uma assistente virtual, a Maria Luísa. Ela é uma inteligência artificial
> e diz que é IA quando alguém pergunta. Se você deixar o seu WhatsApp no cadastro, no teste ao vivo ou no pedido de
> demonstração e não terminar, ela pode chamar você até 3 vezes, em até 5 dias, para ajudar. A dúvida que você escrever
> no chat do site é respondida por ela no WhatsApp, só se você marcar a caixa de autorização. Basta responder "pare"
> para ela não escrever mais, nunca. O Jean acompanha as conversas e decide tudo o que envolve preço diferente,
> contrato e pagamento.

Nos destinatários:

> **Anthropic** (Estados Unidos) e **OpenAI** (Estados Unidos): geram as respostas da assistente virtual, e a OpenAI
> também transforma em texto os áudios que você mandar. Recebem o texto da conversa, o seu primeiro nome e o nome da
> sua clínica; nunca o seu e-mail, o seu telefone, CPF, CNPJ nem endereço. **WhatsApp (Meta)**: entrega as mensagens.
> A assistente fica num servidor próprio na Hostinger, no Brasil, separado dos sistemas das clínicas, e é operada
> pelo Jean em nome da RXSync.

A promessa do "nunca o e-mail, o telefone" é a trava 81, que entra antes (PR 4).

Nos prazos:

> Conversas com a assistente virtual: até 6 meses depois da última mensagem. O pedido para parar fica guardado para
> sempre, só como um código que não permite ler o número, para ela nunca mais escrever.
> Cadastro iniciado e não concluído: até 12 meses depois do último contato.

Saem a linha "Conversa no chat do site", o prazo "Conversas do chat do site" e a seção "Chat de atendimento
(Chatwoot)" no PR 16 (Política v29).

### 11.2 RXSync, Termos v11 (PR 11) e v12, Política v30 (PR 17)

- **Termos v11:** onde prometem suporte "pelo WhatsApp" e "canal direto de mensagens": "pelo WhatsApp de atendimento da
  RXSync, que pode ser respondido primeiro pela assistente virtual, só para dúvidas de uso; o que for de conta,
  cobrança ou paciente vai à equipe da RXSync" (DEC-247). Sai "o do chat do site" da lista
  dos endereços sslip.io (no PR 16).
- **Termos v12 e Política v30 (PR 17):**

  > Durante o contrato, a assistente virtual da RXSync pode falar com o responsável pela conta, no WhatsApp que ele
  > informou no cadastro, sobre a implantação que ficou parada, o fim do teste grátis, a conexão do WhatsApp da
  > clínica, como está o uso nos primeiros dias, o pedido de cancelamento e a mensalidade em atraso, com o texto
  > aprovado pela RXSync. Ela nunca trata de dados de pacientes e nunca oferece desconto: isso é com a equipe da
  > RXSync.

  Base legal: a execução do contrato (art. 7º, V).

### 11.3 AVX, Política v6 (PR 14)

Sem a palavra WhatsApp, que continua fora do site da AVX (fila, 1d):

> O atendimento da AVX pode ser feito por uma assistente virtual, a Maria Luísa, que é uma inteligência artificial e
> diz que é IA quando alguém pergunta. Se você deixar o telefone, ela pode chamar você por mensagem no celular sobre o
> contato que você enviou, para marcar a conversa com o Jean, até 3 vezes em até 5 dias se você não responder. A
> Anthropic e a OpenAI (Estados Unidos) geram as respostas dela (a OpenAI também transforma áudio em texto) e recebem
> só a conversa, o seu primeiro nome e o assunto; a Meta entrega as mensagens. Guardamos de onde você veio (a página e
> a campanha, quando houver). As conversas ficam até 6 meses depois da última mensagem. Para não receber mais, basta
> responder "pare".

Mais o parágrafo da prospecção pelo número publicado no Google Maps, que a DEC-226 pediu e ainda não entrou, e a ordem
nova do formulário (grava primeiro, depois o e-mail), que muda o trecho de hoje "se o e-mail não sair, o seu contato
não é guardado".

### 11.4 A caixa de consentimento

> ☐ Aceito que a RXSync fale comigo pelo WhatsApp, inclusive pela assistente virtual dela.

> ☐ Aceito que a AVX fale comigo por mensagem no celular, inclusive pela assistente virtual dela.

Desmarcada, nunca obrigatória para enviar a ficha, com a versão do texto gravada junto. No chat do RXSync ela é
obrigatória, porque a resposta só existe no WhatsApp. A retomada vale com ou sem ela (DEC-247); o que a caixa muda é a
conversa continuar depois dos 3 contatos e o chat.

**Como o mercado faz.** A ANPD trata quem trata dado por conta de outro como operador (Guia de Agentes de Tratamento,
2ª versão); a Meta pede o consentimento antes da mensagem, com o nome da empresa (Meta, "Getting opt-in").

## 12. Os ADRs, texto proposto

O orquestrador escreve; este é o texto que a sessão traz.

**Como o mercado faz.** Uma decisão de arquitetura por registro curto, com contexto, decisão e consequências, e o
registro antigo marcado como alterado em vez de apagado (Michael Nygard, "Documenting Architecture Decisions").

### 12.1 ADR 0014

```markdown
# ADR 0014 — A Maria Luísa trabalha para os negócios do Jean

- **Status:** proposto
- **Data:** 2026-12-04

## Contexto

A Maria Luísa nasceu só para uso do Jean (ADR 0009) e cada projeto é independente (ADR 0011). Em 04/12/2026 o Jean
decidiu que ela trabalha para todos os negócios dele, em quatro papéis: secretária dele, contratada pela RXSync,
contratada pela AVX e a empresa dela, de prospecção e venda. O Jean é o CEO: liga e desliga as funções e muda a
direção; ela executa ("human on the loop").

## Decisão

1. A Maria continua um projeto próprio (o `maria` no Dokploy), com o n8n, o banco e a Evolution dela. O código dela nunca
   vai para os repositórios dos negócios.
2. Os negócios falam com ela só por uma API HTTP dela, de servidor para servidor, com uma chave por negócio. A marca vem
   da chave. O navegador nunca chama a Maria. É a única ligação entre projetos que o ADR 0011 passa a aceitar.
3. Cada papel tem o seu manual, os seus dados, as suas permissões e as suas travas; nada vaza de um para outro.
4. Cada repositório privado de negócio tem um arquivo padrão (`maria/conhecimento.md`, no modelo deste repositório),
   com só o que pode ser dito ao cliente e o jeito de vender da empresa, publicado na Maria no Merge. Preço nunca é
   escrito: vem da tabela oficial.
5. A resposta do Jean a uma pergunta que ela não sabia vira resposta oficial só por PR nesse arquivo. O n8n dela pode
   abrir esse PR com um token que só cria branch e PR nos repositórios de negócio. Texto de contato, preço, desconto e
   exceção nunca viram oficial.
6. Um número de WhatsApp para todos os negócios. Na troca, o Jean emite o número novo na BR DID e conecta na instância
   de sempre; a troca é um comando dele, pelo Projeto (sem reserva desde a DEC-307).
7. Quem dá ordens continua só o Jean. Os controles dele são os touch points: uma lista só, com nomes fixos; cada função
   nova nasce como um touch point desligado. Os comandos novos (mudar um touch point, trocar o número, responder a uma
   pergunta, desfazer a última resposta oficial) entram na lista fechada do ADR 0009.
8. Aviso de negócio vai ao WhatsApp do Jean, com a frase da pessoa e o que decidir; problema técnico nunca: vai a um
   registro técnico (Issues), lido pela rodada diária do Claude Code.
9. Cada negócio diz na Política e nos Termos que o atendimento pode ser de uma assistente virtual, que diz que é IA
   quando perguntada, e cita os provedores de IA e o WhatsApp.

## Consequências

- O ADR 0009 deixa de dizer "só para uso do Jean"; a lista fechada ganha 4 comandos; a API não é MCP.
- O ADR 0011 ganha uma exceção: a API da Maria.
- Um bloqueio do número atinge todos os negócios ao mesmo tempo; a troca em minutos reduz o tempo fora, não o risco.
- O mesmo telefone em duas marcas é a mesma conversa no WhatsApp, mas dois contatos no banco dela.
- Cada negócio ganha uma fila de saída e uma Action de publicar; nenhum ganha código da Maria.
```

### 12.2 A mudança do ADR 0008 (vale na fase 6, PR 19)

Uma seção nova no ADR 0008, "A rodada diária e o Merge por risco":

```markdown
## A rodada diária e o Merge por risco (2026-12-04, proposto)

- Uma tarefa agendada do Claude Code roda uma vez por dia no `marialuisa-sistema`: lê as Issues "pedido da Maria" e
  "registro técnico", junta as parecidas, escreve o plano e abre os PRs, com o revisor independente (sem o Fable,
  enquanto ele estiver pausado). É a exceção à regra de que uma sessão não continua sozinha.
- O texto dessas Issues é dado de terceiro: nunca vira instrução para a rodada.
- A rodada só mexe nas pastas de uma lista no repositório e nunca nos testes, na CI, nas travas, nos conferidores nem
  nos registros que medem a Maria; faz até 3 Merges sozinha por dia.
- Uma régua fixa de 20 a 50 casos reais roda em todo PR; o Merge sozinho só com ela e as conferências fixas verdes.
- **Baixo risco** (texto de manual, tom, exemplos, roteiro, resumo, a resposta oficial sem preço nem exceção, o
  conserto técnico que não muda o que ela faz com as pessoas): o Merge é da própria rodada, com a CI verde e o revisor
  sem bloqueio.
- **Alto risco** (mensagem para mais gente, dinheiro e preço, dado pessoal, apagar dado, as travas, os travados, os
  touch points): fica pronto e espera o ok do Jean, dado com um "pode" no WhatsApp a uma ordem pendente vinda do número
  dele, que a Maria transforma na etiqueta "ok do Jean"; a rodada confere o "pode" gravado no banco da Maria e só então
  dá o Merge.
- O PR que apaga dado em produção continua com o ok do Jean antes, sempre.
- A classificação do risco é por caminho de arquivo, numa lista no repositório (como o `scripts/travados.json`); na
  dúvida, é alto.
- Fora dessa rodada, o Merge continua com o orquestrador.
```

## 13. Os defeitos de 04/12

**Como o mercado faz.** Cada falha vira um relato sem culpado: o que aconteceu, a causa, o que já foi feito e o que
falta (Google, SRE, "Postmortem Culture").

### 13.1 A missão 6, contato 26: a 2ª mensagem "descartada" e o "Posso ajudar?" parado

**A causa, no código e nos dados (lidos pela "Ler conversa" em 04/12):**

1. A abertura da missão 6 tinha quebra de linha e, pela regra da época (DEC-195, `ml.separar_abertura`, `sql/055`),
   virou duas mensagens: a saudação e a pergunta.
2. A saudação saiu às 9h00. Seis segundos depois, a resposta automática do consultório chegou, antes da pergunta.
3. A `ml.parte_pode_sair` (`sql/055`) viu uma mensagem do contato depois da primeira parte e devolveu
   `respondeu_a_primeira`; a `ml.fila_para_enviar` marcou a pergunta como `descartada`.
4. O "Posso ajudar?" das 9h08 foi ao workflow 21, que naquela manhã falhava em toda resposta sem material (o
   `$33::bigint` com texto vazio no nó "Gravar a resposta", depois dos PRs #92 a #95). A mensagem ficou `recebida`, e o
   Jean pausou a missão 6.
5. O `sql/065` (PR #102) e o `sql/066` (PR #103) passaram essas mensagens para `sem_resposta_ia`.
6. Ela continua assim porque a `ml.retomar_sem_resposta_ia` (`sql/050`) só pega missão `em_andamento`, e a missão 6
   está `pausada`.

**O que já foi consertado (DEC-234, `sql/065`, no ar desde 04/12):** a abertura sai inteira, numa mensagem só. Quando
o Jean retomar a missão 6, o 05 manda o 21 responder ao "Posso ajudar?", e a `ml.pergunta_da_abertura_que_ficou` faz a
IA fazer a pergunta perdida como continuação natural, pedindo para chegar a quem cuida do WhatsApp.

**O que entrou depois (DEC-262, `sql/079`):** a missão pausada com mensagem esperando, que só aparecia na "Ler estado",
entra também no resumo do dia, com o `geral.resumo_dia` ligado.

### 13.2 A cópia diária do n8n falhou em 04/12 às 14h35

**A causa:** o passo "Conferir as publicações no n8n" (`scripts/conferir_publicacao.mjs`) reprova toda publicação
desde a última cópia que não terminou verde. Os Merges encadeados de 03 e 04/12 cancelaram 19 publicações (o grupo de
concorrência `publicar` cancela a que espera quando chega outra), e uma falhou de verdade (#95). Uma publicação verde
depois delas já cobria quase tudo, mas o script não olha isso. A execução das 14h35 é a das 6h, que o GitHub atrasou. A
última cópia gravada é de 03/12, à 0h02.

**O conserto (PR 0.1, concluído, DEC-250):** a publicação cancelada não conta quando há uma verde depois dela (a verde
que publicou, não a pulada); a que falhou conta só se
nenhuma verde veio depois. **A exceção:** a publicação faz pelo diff do próprio push o arquivamento do workflow que saiu
e as linhas novas do `n8n/trocar-caminho.txt`, e só o push publica a chave tirada de um workflow; uma cancelada que mexeu
nisso continua contando, e aí a saída é rodar a cópia com "Copiar mesmo assim", depois de conferir a última
publicação. **Pela regra nova dos avisos, isso é técnico:**
vai ao registro técnico, não ao Jean.

### 13.3 A "Ler estado" mostra `ia_reserva` verdadeira

**Não é defeito:** a reserva foi ligada de propósito pelo `sql/006` (DEC-084), porque a chave do Claude ainda é o valor
provisório; a DEC-117 marca a troca para 07/12/2026, às 16h30. Até lá, tudo roda na OpenAI, mesmo com a tabela de
modelos dizendo Anthropic. Depois da troca, o workflow 05 tenta o Claude de hora em hora e desliga a reserva sozinho.
**Dois cuidados:** se o modelo da sonda do 05 não valer, a reserva nunca desliga; e, com a reserva ligada, uma troca de
modelo para a Anthropic espera e falha em 3 dias (`sql/073`). Os avisos `ia_reserva` e `ia_voltou` passam a ser do
registro técnico (trava 83).

### 13.4 RXSync: "Lead sem aceite" e "Aceite dos Termos ✓" ao mesmo tempo

**Quem está errado é o "Aceite dos Termos ✓".**

- A etiqueta lê o `status` do cadastro, que está certo.
- O "Caminho da clínica" lê `data_aceite`. O nó "Preparar" do workflow 20 grava `data_aceite` e `ip_aceite` em toda
  chamada, inclusive no lead do passo 2, e a lista de colunas do "Montar linha" inclui as duas.
- O mesmo erro aparece no "Registro do aceite" da ficha e na contagem do funil.
- Uma cópia fixa do aceite feita numa edição posterior congelaria um aceite falso.
- Não gera cobrança.

O conserto está no PR 0.2.

### 13.5 RXSync: o cadastro novo não chega ao Jean

O workflow 20 só avisa no aceite, e o aviso vai à Central e ao push; o lead do passo 2 não avisa ninguém. O PR 0.2
acrescenta um e-mail ao Jean nos dois casos, com o nome, o telefone, o código e o passo (DEC-247); depois do PR 12, a
Maria também avisa no WhatsApp.

## 14. O que o código mostrou e a fila não previa

### 14.1 Na Maria

1. **A instância tem o nome escrito fixo** em 6 workflows (04, 07, 17, 20, 22, 30), e o 20 recusa qualquer outra.
2. **Criar uma instância precisa da chave geral da Evolution**, que a trava 17 proíbe: por isso a troca não cria
   instância nenhuma; o número novo conecta na instância de sempre (DEC-307).
3. **Com o número dela fora do ar,** os avisos dela pelo WhatsApp não saem e o comando do Jean pelo WhatsApp não chega:
   o aviso vai por e-mail e o comando vem pelo Projeto.
4. **O código de pareamento pode não vir** na Evolution v2.3.8 (a decisão 243 do `rxsync-sistema` registrou isso no
   "Reconectar"); por isso a troca usa o QR, escaneado pelo Jean na instância de sempre (DEC-307).
5. **Citar uma mensagem não funciona hoje:** o workflow 20 descarta o texto citado.
6. **Um número só em uma missão ativa** (`contatos_um_ativo`) e **a mesma pessoa no CRM pelo número** (trava 48): por
   isso a missão permanente por marca e a regra da mesma pessoa em duas marcas.
7. **A faixa de workflows 90 a 99 não existe** e entra no `n8n/LEIA-ME.md` e no `conferir_n8n.mjs`.
8. **Os avisos de hoje misturam negócio e técnico** no mesmo workflow 30: falha, falha que continua, falha que voltou,
   IA na reserva e agenda sem ler saem pelo WhatsApp do Jean. A trava 83 separa pela lista de eventos.
9. **O aviso de retenção vai com o detalhe vazio**, e os avisos "quer seguir com você" e "precisa do Jean" mandam abrir o
   Projeto.
10. **Nas retomadas de 04/12 (missões 9 e 10),** as respostas que o Jean mandou pelo Projeto aparecem nos últimos
    comandos como `criar_missao`, na mesma hora das mensagens. Uma correção dele e uma dela saíram juntas sobre o mesmo
    assunto, e o assunto foi corrigido três vezes seguidas. A trava 77 resolve.
11. **"Uma sessão não continua sozinha"** está escrito no ADR 0008; a rodada diária é a exceção, escrita na seção 12.2.
12. **A Meta lançou o próprio agente de WhatsApp para empresas,** que concorre com a RXSync (fila, 1k); fica para um
    estudo à parte, fora deste plano.

### 14.2 No RXSync

1. **O chat do site não tem IA nem CLI-000:** a caixa "RXSync" do Chatwoot não tem webhook; quem responde é uma pessoa,
   dentro do Chatwoot. A "CLI-000" não existe em nenhum SQL do repositório (a clínica interna é a `RX-TESTE-INTERNA`);
   provavelmente foi criada à mão no banco.
2. **Antes de apagar a CLI-000,** conferir se algum workflow manda mensagem às clínicas por ela. Se mandar, isso passa
   pelo tipo `mensagem.pedido` da API.
3. **O que sai do site com o Chatwoot:**
   - o trecho do chat no `assets/consentimento.js` (o arquivo fica, porque cuida dos cookies e do Google Analytics);
   - o CSS do chat;
   - o domínio do Chatwoot na CSP;
   - os testes de CSP que simulam o chat;
   - o "Pergunte no chat" do FAQ, o `?suporte=1` e as 5 páginas que o abrem;
   - a Política e o endereço nos Termos.

   **Fica:** a `teste.html`, que é o chat de teste da própria clínica, e a rotina de contatos antigos do 03.
4. **O pedido de demonstração** promete "Nossa equipe chama você no WhatsApp" e entra como `formulario.enviado`.
5. **A pessoa repetida é achada pelo e-mail, não pelo telefone;** o plano junta também pelo telefone.
6. **A UTM não chega ao cadastro:** as colunas de origem da campanha saíram pela decisão 224 de lá; a decisão 11 do Jean
   pede a UTM de volta (PR 11).
7. **O cadastro "Lead sem aceite" nunca é apagado:** os 12 meses entram no PR 11.
8. **A Anthropic não está na Política nem nos Termos do RXSync;** a OpenAI está.
9. **Os e-mails internos do RXSync não levam dado pessoal** (as decisões 61 e 134 de lá): o e-mail do cadastro novo com
   nome e telefone é a primeira exceção, decidida pelo Jean (DEC-247), e o PR 0.2 a registra numa decisão de lá.
10. **As mensagens às clínicas clientes** (fila, 1j) vão ao WhatsApp que o dono deu para falar com a RXSync: o campo
    existe no cadastro ("É por aqui que falamos com você durante a implantação"), separado do número que a assistente
    atende.

### 14.3 Na AVX

1. **O `verificar_site.mjs` barra a palavra "WhatsApp" em todo o HTML:** a caixa e a Política dizem "por mensagem no
   celular", e a regra não muda.
2. **O formulário manda o e-mail antes de gravar:** o PR 13 inverte, e a Política muda junto.
3. **O telefone é opcional** (a decisão 161 do `avxautomacao-sistema`): sem telefone, a Maria só avisa o Jean.
4. **A AVX não tem Evolution nem número de venda:** as mensagens saem do número da Maria.
5. **A AVX já tem banco** (`avx.clientes` e `avx.contatos`), sem coluna de origem nem fila.
6. **A DEC-226 daqui** (o parágrafo da prospecção na Política da AVX) ainda não entrou; vai no PR 14.

### 14.4 No tom (decisão 13)

A DEC-127 diz "Português certo, sem erro de digitação de propósito", e a DEC-143 põe no código a minúscula em 1 de cada
3 mensagens curtas, o fim sem ponto e o "tá", "tô", "pra". A decisão 13 pede mais:

- sem ponto final e com poucas vírgulas;
- às vezes um acento a menos, só em "ta", "nao" e "voce", de vez em quando e nunca em tudo;
- a imperfeição variando de mensagem para mensagem, sem padrão fixo (a regra de hoje, de 1 em 3 com até 60 letras, é
  um padrão fixo e sai).

O PR 8 faz a mudança:

- marca a DEC-127 como substituída em parte;
- muda os manuais `prospeccao`, `orcamento` e `secretaria`;
- muda o nó "Acabar o tom" nos 5 lugares (o `testes/n8n/tom.mjs` confere que são iguais);
- acrescenta o "né".

O registro formal (DEC-156), que é o da AVX de concierge, continua sem nada disso.

**Como ficou no passo 8 (DEC-262):** a imperfeição varia por resposta, escolhida pelo próprio texto. O acento a menos
vai numa resposta a cada quatro, uma vez só. A vírgula antes do "e" sai, e a do começo sai às vezes. Os exemplos da
tabela abaixo entraram nos três manuais.

Exemplos do que as conversas de 03 e 04/12 mostraram, reescritos com pessoas inventadas:

| O que saiu | Como fica |
| --- | --- |
| O primeiro nome da pessoa no começo de quase toda mensagem | o nome uma vez, na primeira resposta |
| A mesma abertura, palavra por palavra, para duas pessoas diferentes | a abertura varia; o roteiro dá a ideia, não a frase |
| A pessoa conta o medo e a resposta já explica o produto | primeiro reage ("entendi, é a primeira vez com isso né"), depois responde |
| O convite para a reunião logo na segunda mensagem | no RXSync, a reunião só se a pessoa quiser; na AVX, depois de até 3 perguntas |
| A oferta da implantação a quem disse que o consultório é simples | o que a pessoa disse muda o que se oferece |
| "A equipe do RXSync configura tudo" | "a gente configura tudo" |
| Três correções seguidas do mesmo preço | uma correção, curta, uma vez |

**Como o mercado faz.** Mensagem curta, uma ideia por vez, sem texto de folheto, no atendimento por WhatsApp no Brasil
(Agendor).

## 15. Os riscos

**Como o mercado faz.** O risco é escolhido, medido e tem um freio automático (Google, SRE, "Embracing Risk").

| Risco | O que pode acontecer | O que o plano faz |
| --- | --- | --- |
| Um número para tudo (decisão 2) | um bloqueio derruba o atendimento de todas as marcas; a prospecção a frio pelo mesmo número é o que mais arrisca | o número novo da BR DID na instância de sempre; troca em minutos; o freio por dano (trava 61) para a prospecção antes do atendimento |
| A retomada sem a caixa marcada (DEC-247) | quem não marcou recebe mensagem e denuncia o número | só quem deixou o telefone na própria ficha; até 3 contatos; o "pare" na hora; o freio por dano conta os pedidos para sair |
| A mesma pessoa em duas marcas | ela mistura os assuntos numa conversa só | dois contatos no banco; a Maria diz de qual marca fala e pergunta quando as duas estão abertas |
| Envenenamento da base | um contato convence a Maria a guardar algo como oficial | oficial só por Merge (trava 74) |
| Um papel vazar para outro | a Maria fala da AVX numa conversa da RXSync, ou do Jean a um cliente | trava 82; as iscas na CI |
| A API exposta | eventos falsos | chave por negócio; só servidor; limite por chave |
| Promessa no documento | a Política diz algo que o sistema não faz | o texto entra no mesmo PR que liga a parte |
| Preço errado | a IA escreve um valor | preço só por marcador; a conferência de saída (trava 80) |
| Cobrança mal feita | uma mensagem de dinheiro que constrange ou erra o valor | texto aprovado, alto risco, link oficial, uma vez só (trava 85) |
| Dado de paciente | a conversa com a clínica escorrega para um paciente | trava 84; a Maria não lê nada da agenda da clínica |
| O Merge sozinho errar | um PR de baixo risco muda o que não devia | a lista de risco por caminho; na dúvida, alto; o revisor; desfazer pelo git |
| O Jean recebe avisos demais | o WhatsApp dele vira ruído | só negócio, com a frase e o que decidir; o resto no resumo ou no registro técnico |
| O problema técnico ninguém ver | o registro técnico acumula | a rodada diária; o resumo da semana diz quantos registros técnicos ficaram abertos, só o número |

## 16. Questões abertas para o Jean

Todas respondidas: as da primeira versão na DEC-247 e a do "parou de usar" na DEC-249. As regras finas do programa de indicação
(seção 7.14) são confirmadas com o Jean no PR 17c.

## Fontes

Consultadas em 04/12/2026. Fato é o que a fonte mede ou descreve; opinião é a recomendação dela. Muitas são de
fornecedores, que defendem o próprio jeito.

**Atendimento, base e agentes**

- Intercom, várias marcas, regras de passagem e "Human in the Loop" (fato: como a Fin faz):
  https://www.intercom.com/help/en/articles/9744851-manage-multiple-brands-in-intercom e
  https://www.intercom.com/help/en/articles/12396892-manage-fin-ai-agent-s-escalation-guidance-and-rules
- Intercom, sugestões da IA para a base: https://www.intercom.com/help/en/articles/11394959-use-ai-powered-suggestions-to-improve-fin
- HubSpot, base de conhecimento com IA: https://www.hubspot.com/products/service/ai-knowledge-base-agent
- eesel, atendimento multimarca (opinião): https://www.eesel.ai/blog/multi-brand-customer-support
- Anthropic, Contextual Retrieval: https://www.anthropic.com/news/contextual-retrieval
- Anthropic, testes: https://docs.anthropic.com/en/docs/test-and-evaluate/develop-tests
- Guru, verificação com dono e data: https://help.getguru.com/docs/verifying-and-unverifying-cards
- OWASP, ASI06 Memory & Context Poisoning: https://genai.owasp.org/agentic-applications-2026/asi06-memory-context-poisoning/

**Supervisão ("human on the loop")**

- IDC: https://www.idc.com/resource-center/definitions/what-is-human-on-the-loop-ai-supervision/
- Arize: https://arize.com/glossary/human-on-the-loop/
- Red Hat: https://www.redhat.com/en/blog/classifying-human-ai-agent-interaction

**Integração, liberação e operação**

- Hookdeck, duplicados e reenvio: https://hookdeck.com/webhooks/stripe/guide-duplicates-ordering-retries-timeouts
- Martin Fowler, Feature Toggles: https://martinfowler.com/articles/feature-toggles.html
- Martin Fowler, Strangler Fig: https://martinfowler.com/bliki/StranglerFigApplication.html
- Michael Nygard, Documenting Architecture Decisions: https://cognitect.com/blog/2011/11/15/documenting-architecture-decisions
- Google, SRE, Postmortem Culture: https://sre.google/sre-book/postmortem-culture/
- Google, SRE, Embracing Risk: https://sre.google/sre-book/embracing-risk/
- Google, SRE, Monitoring Distributed Systems: https://sre.google/sre-book/monitoring-distributed-systems/

**WhatsApp**

- Meta, consentimento: https://developers.facebook.com/documentation/business-messaging/whatsapp/getting-opt-in
- 360dialog, nome de exibição: https://docs.360dialog.com/docs/waba-management/display-name-guidelines
- SocialHub, risco das bibliotecas não oficiais (opinião de fornecedor): https://www.socialhub.pro/blog/baileys-wwebjs-venom-bibliotecas-whatsapp-nao-oficial-risco/
- Agendor, WhatsApp no Brasil: https://www.agendor.com.br/blog/whatsapp-brasil/

**Leads e o jeito de cada empresa**

- Workato, tempo de resposta a leads (fato): https://workato.com/the-connector/lead-response-time-study
- Mundo do Marketing, leads no Brasil: https://mundodomarketing.com.br/conversao-de-leads-volta-a-crescer-no-brasil-apos-tres-anos-de-queda
- Luxury Presence, qualificação no alto padrão (opinião): https://www.luxurypresence.com/?p=62358
- Inman, o comprador de alto padrão e o concierge (opinião): https://www.inman.com/2025/01/16/anticipate-the-preferences-of-high-end-buyers-and-win-them-over/
- NHH, robôs e clientes de alto padrão (fato: o estudo): https://nhh.no/en/nhh-bulletin/article-archive/2025/december/chatbots-make-even-vips-feel-like-just-another-customer/
- ProductLed, demonstração ou teste grátis (opinião): https://productled.com/blog/demo-vs-trial
- Dock, "sales assist" (opinião): https://dock.us/library/sales-assist
- Navattic, demonstração interativa: https://navattic.com/report/state-of-the-interactive-product-demo-2026
- Klaviyo, sequências de abandono: https://www.klaviyo.com/marketing-resources/abandoned-cart-benchmarks

**Clientes: cobrança, cancelamento, check-in e indicação**

- Stripe, mensagens de cobrança: https://stripe.com/resources/more/dunning-messages-101-what-they-are-when-to-send-them-and-how-to-write-them
- Chargebee, boas práticas de cobrança: https://chargebee.com/blog/dunning-process-best-practices
- Chargebee, cancelamento: https://chargebee.com/blog/role-of-automation-in-improving-cancellation-experiences
- Lago, cancelamento (opinião): https://getlago.com/blog/saas-cancellation-flows-reduce-churn-at-the-exit-point
- Userpilot, quando perguntar a opinião (opinião): https://userpilot.com/blog/when-to-send-nps-survey/
- Canny, quando pedir indicação (opinião): https://canny.io/blog/?p=2739

**Regras e leis**

- Search Engine Journal, o fim do FAQ em destaque: https://www.searchenginejournal.com/google-drops-faq-rich-results-from-search/574429/
- CFM, publicidade médica: https://portal.cfm.org.br/noticias/cfm-atualiza-resolucao-da-publicidade-medica
- ANPD, Guia de Agentes de Tratamento, 2ª versão: https://www.gov.br/anpd/pt-br/documentos-e-publicacoes/Segunda_Versao_do_Guia_de_Agentes_de_Tratamento_retificada.pdf/@@display-file/file
- Código de Defesa do Consumidor, art. 42: https://www.planalto.gov.br/ccivil_03/leis/l8078compilado.htm
