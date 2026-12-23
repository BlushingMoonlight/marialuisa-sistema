# Fluxo: a Maria nos negócios do Jean

O que a Maria faz para os negócios do Jean (a RXSync, a AVX e os que vierem), sem visual: os quatro papéis, o jeito de
cada empresa, os touch points do Jean, os avisos e cada fluxo, com o que entra, o que sai e o que é gravado. Para quem
constrói cada parte e para o revisor. A decisão é a DEC-246 a DEC-249 e o ADR 0014 do `saas-standards`; o plano, com
o "como o mercado faz" e as fontes de cada parte, é o [`docs/planos/maria-funcionaria.md`](../planos/maria-funcionaria.md)
(seções 2 a 7). As travas são as 71 a 88, a 91 e a 92 de [`travas.md`](../travas.md).

**O estado:** os fluxos daqui estão construídos, uma parte por PR, e cada um só age com o touch point dele ligado pelo Jean (seção 1.3). O que está ligado
agora sai da tabela de touch points (a "Ler estado" ou o "ver" do 81), e não deste texto (DEC-588). A coluna "Entra no PR" de cada parte diz onde ela
foi construída.

## 1. O desenho

### 1.1 Os quatro papéis

Uma Maria só, com quatro papéis separados. O Jean é o CEO: liga e desliga as funções e muda a direção; ela executa e
não decide a estratégia.

| Papel | Para quem | O que faz | Manual | Dados | Permissões |
| --- | --- | --- | --- | --- | --- |
| 1. Secretária do Jean | o Jean | recados, lembretes, agenda de reunião, orçamentos pessoais | `secretaria.md`, `orcamento.md` | as missões e os contatos com marca `jean` | a missão de secretária e de orçamento, os comandos de hoje |
| 2. Contratada pela RXSync | a RXSync | atende o site, o chat, as fichas e o mini teste; retoma cadastros; acompanha as clínicas (onboarding, teste, conexão, check-in, retenção, cobrança) | `negocio_rxsync.md` mais o `maria/conhecimento.md` do `rxsync-sistema` | só marca `rxsync`, papel 2 | a chave dos eventos da RXSync; o WhatsApp dela |
| 3. Contratada pela AVX | a AVX | responde, uma vez, a quem mandou uma entrada pelo site, no tom de concierge, escuta e conversa primeiro, e leva à reunião quando fizer sentido (com a equipe, para fora; DEC-392); pede orçamento a fornecedores da AVX; não prospecta para a AVX (DEC-331) | `negocio_avx.md` e `orcamento.md` mais o `maria/conhecimento.md` do `avxautomacao` (o `avxautomacao-sistema` foi apagado) | só marca `avx`, papel 3 | toda entrada do site direto pelo 95 e os contatos antigos do banco da AVX pelo 90, só no CRM (DEC-331); o WhatsApp dela |
| 4. A empresa dela | a RXSync e os negócios futuros, como cliente (a AVX saiu, DEC-331) | prospecção e venda como serviço: busca, mensagem, retorno, venda, link | `prospeccao.md`, `vendas.md`, `manuais/papeis/` (a empresa de agentes, DEC-204) | as frentes e a cerca de cada marca | a busca de empresas, a cerca, o "bora trabalhar" |

**Nada vaza de um papel para outro** (trava 82):

- cada conversa tem uma marca e um papel; o prompt de uma resposta carrega só o manual daquele papel e o conhecimento
  daquela marca;
- as funções do banco que leem para a IA filtram pela marca e pelo papel da conversa;
- o papel 4 entrega o lead ao papel 2 ou 3 da mesma marca quando a pessoa vira lead (pede o link, a reunião, faz o
  cadastro): a conversa é a mesma, só o papel muda, e a passagem fica registrada;
- o Jean pergunta qualquer coisa de qualquer papel, no Projeto ou pelo WhatsApp.

**Para fora, a equipe** (DEC-319, trava 101): nos papéis 2, 3 e 4, e na secretária com quem chegou por indicação para
uma marca ou diz ser cliente ou lead de uma delas (DEC-333), o Jean não aparece pelo nome para o contato. O que entra e o que sai:

| Passo | O contato lê | O Jean recebe |
| --- | --- | --- |
| A pessoa pede para falar com o dono ou com quem vai atender | "a equipe da RXSync" (ou "da AVX"), e a pergunta do dia e da hora | nada ainda |
| A pessoa diz o dia e a hora | "confirmo o horário e já te aviso" | a ficha de passagem e o aviso da reunião, com o lote |
| O Jean aprova ou recusa o lote | "a conversa com a equipe ficou confirmada para..." ou "esse horário não vai dar..." | nada |
| Uma resposta da IA cita o Jean | nada: a mensagem fica retida, e a Revisora reescreve com "a equipe" | o aviso da retenção, se nada sai |

No papel 1 (o orçamento e a secretária comum) nada muda: lá ela fala em nome do Jean (DEC-032, DEC-320).

### 1.2 O jeito de cada empresa

O jeito fica no arquivo padrão de cada negócio (`maria/conhecimento.md`, parte "O jeito", no modelo
`templates/maria-conhecimento.md` do `saas-standards`) e entra no pedido do papel 2 ou 3.

**AVX: alto padrão, o projeto só fecha em reunião.**

| O quê | Como |
| --- | --- |
| O caminho | a ficha → a conversa: ela escuta e mostra que entende, só com o conhecimento da AVX, sem inventar nada → a reunião quando fizer sentido, a pessoa pedir ou a conversa chegar ao orçamento, ao projeto, à visita ou ao valor (para fora, com a equipe da AVX; quem conduz é o Jean); o projeto só fecha na reunião (DEC-133, DEC-213, DEC-319, DEC-392) |
| O que perguntar | no máximo 3, uma por mensagem, só o que ajuda o Jean a chegar preparado: o tipo de imóvel e o momento (na planta, em obra, pronto); a cidade; se já há arquiteto ou decorador no projeto |
| O que não perguntar | orçamento, renda, "quanto quer gastar"; o valor é assunto da reunião |
| O tom | leve e cordial, sem pressa, sem folheto (DEC-598); quem diz é o manual da AVX, seção "O tom"; o nome da pessoa uma vez |
| Quando levar à reunião | depois da primeira ou da segunda resposta, ou na hora se a pessoa pedir; dois horários em dias diferentes, da agenda de reunião |
| O que nunca | preço, prazo de obra prometido, claim fora da redação fechada do `CLAUDE.md` do site, o WhatsApp no site |

**RXSync: SaaS, o caminho direto.** O interessado quente recebe o link oficial na hora, e a reunião só se a pessoa
quiser (DEC-252, que vale também no papel 4).

| O quê | Como |
| --- | --- |
| O caminho | entender o consultório → o link de contratar → os 7 dias grátis; a reunião só se a pessoa quiser |
| O que perguntar | no máximo 2: se atende sozinho ou com equipe; que agenda usa hoje |
| O tom | WhatsApp, o da decisão 13 do plano (DEC-246) |
| Quando levar à reunião | quando a pessoa pedir, ou travar duas vezes no mesmo ponto (a dúvida que não se resolve por mensagem) |
| O que nunca | as palavras proibidas do CFM, promessa de resultado, preço fora da tabela, desconto (é do Jean) |

### 1.3 Os touch points do Jean

Os controles do Jean: ligar, desligar e mudar a direção. Uma tabela só no banco dela (`ml.touch_points`), com nome
fixo, empresa, papel, estado, quem mudou e quando. **Cada função nova nasce como um touch point desligado**, e o n8n
confere o estado antes de cada envio daquela função (trava 87).

<!-- funcoes: gerado por scripts/funcoes.mjs -->
Lido em produção em 23/12/2026. O estado de agora é o que ela responde a "touch points" no WhatsApp ou no Projeto.

| Nome fixo | Empresa | O que liga | Estado | Notas |
| --- | --- | --- | --- | --- |
| `geral.parar_tudo` | todas | o "parar tudo" | pelo comando próprio | "para tudo" |
| `geral.lead_novo` | todas | o aviso de cada lead novo, de qualquer entrada, na hora (seção 1.4) | **ligada** desde 05/12 | sempre ligado, não se desliga (DEC-272, trava 91) |
| `geral.avisos_de_negocio` | todas | os avisos de negócio, a pergunta ao Jean, a resposta retida e o registro técnico (seções 3.4 e 3.5) | **ligada** desde 06/12 | DEC-259, DEC-309 |
| `geral.resumo_dia` | todas | o resumo do dia (seção 3.10) | **ligada** desde 13/12 | DEC-262, DEC-522 |
| `geral.resumo_semana` | todas | o resumo da semana, na sexta (seção 3.10) | desligada | DEC-262 |
| `geral.melhorias` | todas | os pedidos de melhoria dela, só como Issue ou comentário (seção 3.13) | **ligada** desde 11/12 | DEC-294, DEC-382 |
| `geral.painel` | todas | o painel de TV (seção 3.12, [`painel.md`](painel.md)) | **ligada** desde 06/12 | DEC-298 |
| `geral.painel_whatsapp` | todas | o resumo do painel pelo WhatsApp do Jean ("painel", "como tá a empresa"), em números, só a ele ([`painel-whatsapp.md`](painel-whatsapp.md)) | **ligada** desde 19/12 | DEC-499 |
| `geral.consulta_livre` | todas | a pergunta livre sobre os dados dela, só leitura ([`conversa.md`](conversa.md)) | **ligada** desde 16/12 | DEC-404 |
| `geral.mesma_pessoa` | todas | a sugestão ao Jean quando a mesma pessoa escreve de outro número ([`crm.md`](crm.md), seção 11) | **ligada** desde 16/12 | DEC-448, DEC-450 |
| `geral.ordens_diretas` | todas | as ordens que saem sem o "pode" ([`conversa.md`](conversa.md)) | desligada | o Jean decidiu não ligar (DEC-411, DEC-415) |
| `geral.trocar_numero` | todas | a troca do número: o número novo na instância de sempre (seção 3.9) | desligada | liga só quando precisar trocar (DEC-307) |
| `geral.respostas_oficiais` | RXSync e AVX | o PR automático das respostas "pra todos" no arquivo oficial do negócio (seção 3.4) | não construída | não construído: o 99 espera o token (DEC-507, trava 79) |
| `jean.secretaria` | pessoal | a secretária | pelo comando próprio | "liga a secretária" |
| `jean.orcamento` | pessoal | os orçamentos | pelo comando próprio | cada missão de orçamento |
| `jean.lembretes` | pessoal | os lembretes | pelo comando próprio | "me lembra..." |
| `jean.tudo` | pessoal | parar ou soltar tudo do papel 1, sem mexer nos outros | **ligada** desde 04/12 | desligado, segura tudo o que sai no papel 1, menos a ordem do Jean (DEC-308) |
| `rxsync.tudo` | RXSync | parar ou soltar tudo da RXSync, sem mexer no resto | **ligada** desde 04/12 | DEC-256 |
| `rxsync.ficha` | RXSync | a entrada de quem começa o cadastro no site | **ligada** desde 05/12 | DEC-283 |
| `rxsync.mini_teste` | RXSync | a entrada de quem faz o mini teste | **ligada** desde 05/12 | DEC-283 |
| `rxsync.demonstracao` | RXSync | a entrada de quem pede a demonstração | **ligada** desde 05/12 | DEC-283 |
| `rxsync.chat` | RXSync | o chat do site | **ligada** desde 06/12 | DEC-284 |
| `rxsync.retomada` | RXSync | a 2ª e a 3ª vez de quem parou no meio | **ligada** desde 05/12 | DEC-276, DEC-283 |
| `rxsync.textos_fixos` | RXSync | os textos aprovados pelo Jean no mini teste, no cadastro parado, na conta sem o WhatsApp e no fim do teste, sem a IA (seção 3.30) | **ligada** desde 22/12 | DEC-531 |
| `rxsync.teste_abertura` | RXSync | pedir a quem acabou de conectar que teste a assistente, com o texto aprovado (seção 3.32) | **ligada** desde 22/12 | DEC-532 |
| `rxsync.retornos_fixos` | RXSync | os retornos aprovados pelo Jean, em 1, 3 e 7 dias, a quem recebeu o link do teste ou não conectou o WhatsApp (seção 3.33) | **ligada** desde 22/12 | DEC-533 |
| `rxsync.onboarding` | RXSync | o acompanhamento de quem parou na configuração (seção 3.7) | **ligada** desde 11/12 | DEC-266 |
| `rxsync.teste_acabando` | RXSync | a mensagem de quando o teste está acabando (seção 3.7) | **ligada** desde 11/12 | DEC-266 |
| `rxsync.whatsapp_caiu` | RXSync | a ajuda a quem ficou com o WhatsApp da clínica fora do ar (seção 3.7) | **ligada** desde 11/12 | DEC-266 |
| `rxsync.checkin` | RXSync | o check-in do 3º e do 30º dia (seção 3.7) | **ligada** desde 11/12 | DEC-266 |
| `rxsync.indicacao` | RXSync | o lembrete do programa de indicação, na resposta ao check-in do 30º dia (seção 3.14) | **ligada** desde 22/12 | DEC-503, DEC-543 |
| `rxsync.retencao` | RXSync | a pergunta a quem quer cancelar ou parou de usar | **ligada** desde 23/12 | DEC-266, DEC-555 |
| `rxsync.cobranca` | RXSync | o lembrete da mensalidade em atraso, com o texto aprovado | **ligada** desde 23/12 | precisa também do `rxsync.estado` (DEC-266, DEC-555) |
| `rxsync.lead` | RXSync | o que ela fez com cada lead do site, de volta à Central da RXSync (seção 3.21) | **ligada** desde 11/12 | DEC-396 |
| `rxsync.crm` | RXSync | contar à Central da RXSync cada pessoa que veio até nós e seguir o que o Jean marca lá ([`crm.md`](crm.md), seção 12) | desligada | precisa do servidor do CRM ligado na RXSync (DEC-580) |
| `rxsync.crm_procurados` | RXSync | o mesmo com quem ela procurou ([`crm.md`](crm.md), seção 12) | desligada | só com o `rxsync.crm` ligado e a Política nova da RXSync no ar (DEC-580) |
| `rxsync.estado` | RXSync | perguntar à RXSync o estado da clínica antes de toda iniciativa (seções 3.22 e 3.31) | **ligada** desde 16/12 | DEC-439, DEC-530 |
| `rxsync.funil` | RXSync | contar ao Jean, na sexta, até onde foram os leads do site, em números (seção 3.10) | **ligada** desde 22/12 | DEC-534 |
| `rxsync.como_chegou` | RXSync | perguntar como a pessoa chegou e gravar só a chave (seção 3.23) | **ligada** desde 18/12 | DEC-453, DEC-475 |
| `rxsync.conhecimento` | RXSync | usar o arquivo oficial publicado | **ligada** desde 13/12 | DEC-258 |
| `rxsync.mensagem_pedido` | RXSync | a mensagem que o negócio pede, só com o texto de um modelo do arquivo oficial (seção 3.15) | desligada | DEC-274 |
| `rxsync.saida` | RXSync | avisar a RXSync de que a pessoa saiu, no "pare" e no "esquecer" (seção 3.16) | **ligada** desde 06/12 | DEC-279, DEC-298 |
| `rxsync.prospeccao` | RXSync | a frente do papel 4 | pelo comando próprio | "bora trabalhar" |
| `rxsync.aviso_ia` | RXSync | o aviso de IA na primeira mensagem de prospecção | saiu, não liga | DEC-347 |
| `avx.tudo` | AVX | parar ou soltar tudo da AVX, sem mexer no resto | **ligada** desde 04/12 | DEC-256 |
| `avx.site` | AVX | a porta de toda entrada do site direto à Maria (o workflow 95, seção 3.8) | **ligada** desde 09/12 | DEC-331 |
| `avx.ficha` | AVX | a resposta à ficha do site, no tom de concierge, uma vez, com os dois horários de reunião | **ligada** desde 06/12 | DEC-267, DEC-331 |
| `avx.chat_site` | AVX | a Maria conversando no site da AVX ([`chat-site-avx.md`](chat-site-avx.md)) | desligada | liga depois do `avx.conhecimento` e do endereço no site (DEC-541) |
| `avx.mordomo_demo` | AVX | o mordomo da demonstração do app no site ([`chat-site-avx.md`](chat-site-avx.md)) | desligada | liga depois do `avx.conhecimento` e do endereço no site (DEC-541) |
| `avx.conhecimento` | AVX | usar o arquivo oficial publicado | desligada | DEC-258 |
| `avx.como_chegou` | AVX | perguntar como a pessoa chegou e gravar só a chave (seção 3.23) | **ligada** desde 18/12 | DEC-453, DEC-475 |
| `avx.prospeccao` | AVX | a prospecção da AVX: só empresas, só nos nichos dela e nas cidades do Jean ([`prospeccao-avx.md`](prospeccao-avx.md)) | **ligada** desde 17/12 | sem ele, o "criar missão" e o "bora trabalhar" recusam a AVX (DEC-462, trava 140) |
| `avx.email` | AVX | o aviso ao Jean do e-mail que chega nas caixas da AVX (o workflow 33, seção 3.28) | desligada | falta vaga de webhook no Resend; enquanto isso, o aviso chega na Central da RXSync (DEC-529) |
| `avx.orcamento_fornecedores` | AVX | o pedido de orçamento a fornecedores (seção 3.8) | desligada | DEC-267 |
| `avx.mensagem_pedido` | AVX | a mensagem que o negócio pede, só com o texto de um modelo do arquivo oficial (seção 3.15) | desligada | DEC-274 |
| `avx.retomada` | AVX | a 2ª e a 3ª vez da ficha | saiu, não liga | DEC-331 |
| `avx.saida` | AVX | avisar a AVX de que a pessoa saiu | saiu, não liga | DEC-331, DEC-337 |
| `avx.aviso_ia` | AVX | o aviso de IA na primeira mensagem de prospecção | saiu, não liga | DEC-347 |
<!-- funcoes: fim -->

O `avx.retomada`, o `avx.saida`, o `rxsync.aviso_ia` e o `avx.aviso_ia` saíram de vez (DEC-331, DEC-337, DEC-347): não ligam (o 81 recusa) e, desde a
DEC-586, não aparecem na lista do 81 nem na "Ler estado". A linha de cada um fica no banco, por causa do registro.

**O `jean.tudo` (DEC-308).** É o "parar tudo" só da parte pessoal (o papel 1: a secretária, os orçamentos e os
lembretes aos contatos). Desligado, nada do papel 1 sai aos contatos: a resposta, o lote, o lembrete e o retorno ficam
na fila, e o que envelhece na espera segue a regra de sempre (a resposta velha é reescrita, o lembrete velho sai da
fila). A ordem do Jean (o recado e o agradecimento) continua saindo, como na pausa, e o lembrete ao próprio Jean também.
Os papéis 2, 3 e 4 (a RXSync, a AVX e a empresa de agentes) não mudam. Ligado de novo, como na volta de uma pausa: a
fila anda, e a resposta escrita antes volta ao 21 para ser reescrita.

```mermaid
flowchart TD
  A["Jean: desliga jean.tudo"] --> B["Ela mostra o que muda e espera o pode"]
  B --> C["jean.tudo desligado"]
  C --> D{"Mensagem na fila é do papel 1?"}
  D -->|não| E["Sai como sempre"]
  D -->|sim, ordem do Jean| E
  D -->|sim, o resto| F["Fica na fila: jean_parado"]
  G["Jean: liga jean.tudo"] --> H["A fila do papel 1 anda; a resposta de antes é reescrita"]
```

Como o Jean usa (mensagens do Jean: 1 para pedir e 1 para o "pode"):

- **"touch points"**, no WhatsApp ou no Projeto: ela mostra a lista, por empresa, com o estado de cada um (o "painel"
  traz o resumo do painel, construído pela DEC-499, [`painel-whatsapp.md`](painel-whatsapp.md));
- **"liga rxsync.retomada"** e **"desliga rxsync.retomada"**: ela mostra o que muda e espera o "pode" (trava 29);
- **pelo Projeto:** o mesmo, pelo comando "mudar um touch point" da lista fechada (ADR 0009, alterado pelo ADR 0014).

**As ordens pelo WhatsApp do Jean.** Pelo WhatsApp, o Jean pergunta (DEC-095), e a ordem passa só pela ordem
pendente: ela mostra o que vai fazer e só faz com o "pode" dele em 15 minutos (DEC-199, DEC-227, trava 29). As ordens
novas dos negócios usam o mesmo padrão, e só ele: "liga" e "desliga" um touch point, "desfaz a última", a resposta à
pergunta (só para ela ou "pra todos"), o texto da mensagem retida e o "pode" de um PR de alto risco.

### 1.4 Os avisos: o que é de negócio e o que é técnico

| Aviso de negócio: vai ao WhatsApp do Jean, pela Maria | Coisa técnica: o alarme vai por e-mail e WhatsApp, uma vez e na volta (DEC-536); a falha isolada que se resolve sozinha fica só no registro técnico |
| --- | --- |
| lead novo, de qualquer entrada | workflow que falhou, a falha que continua e a que voltou |
| cadastro novo (o RXSync também por e-mail, com nome e telefone) | conferência, cópia diária, publicação |
| pergunta que ela não sabe | a IA na reserva e a volta ao Claude |
| mensagem retida pela revisora | o evento que não chegou à Maria em 7 dias |
| quem quer reunião (com os dois horários) | o gasto do dia, abaixo do teto |
| quem quer cancelar ou parou de usar | o vigia de comandos e de segredos |
| a cobrança atrasada que ela não resolveu | a agenda que não foi lida |
| a clínica cujo WhatsApp caiu e não reconectou | a troca de modelo que falhou nos testes (também pelo WhatsApp, DEC-341), o plano e a análise que falharam ou saíram da cerca |
| o freio por dano que parou uma frente (só o Jean retoma, trava 61) | o teto de verba do dia e do mês atingido (DEC-300, substitui a DEC-238 nisso) |
| | o número dela que caiu, voltou ou foi trocado (seção 3.9) |
| | o freio pelo número dela que caiu |

#### Na hora ou no resumo do dia

Decisão do Jean em 22/12/2026 (DEC-522, trava 155), com o `geral.resumo_dia` ligado. O banco decide num lugar só
(`ml.aviso_para_o_resumo`); o que ele não reconhece ou não consegue ler vai na hora. O aviso que espera não some: fica em
`ml.avisos_do_resumo`, sem texto de conversa, e sai no próximo resumo do dia (dia útil, 17h50), agrupado por tipo, com o
total. O que chega à noite, no sábado ou no domingo sai no resumo do próximo dia útil.

| Aviso | Evento no 30 | Vai |
| --- | --- | --- |
| Lead novo | `lead_novo` | na hora |
| Quem pediu contato no chat do site da AVX, e o e-mail que chega nas caixas da AVX (seção 3.28) | `chat_site_pedido`, `email_avx` | na hora; os e-mails com cara de golpe, propaganda ou automático, juntos, uma vez por dia |
| Quem disse sim, quer fechar ou quer reunião | `lead`, `quer_fechar`, `reuniao`, `ficha_de_passagem`, `ficha_secretaria`, `orcamento_pedido` | na hora; o lead, a ficha e a reserva da mesma resposta, num aviso só (DEC-575) |
| Pergunta de pessoa real sem resposta | `pergunta_ao_jean`, `precisa_do_jean`, `revisora_reteve`, `saida_retida`, `mensagem_depois_do_parecer`, `voltou_a_escrever`, `mensagem_de_fora`, `depois_da_missao`, `teto_de_respostas`, `recado`, `recado_urgente` | na hora |
| Resposta retida | `resposta_retida` | na hora; no resumo quando o texto pronto ou a frase do roteiro já saiu no lugar, ou quando só um robô escreveu |
| Preço ou exceção, dados pessoais, resposta hostil, risco de bloqueio | `escalada`, `contato_pausado` | na hora; no resumo a exceção que nasceu só de resposta automática |
| Lembrete das escaladas que esperam | `escaladas_esperando` | na hora as de gente; no resumo as que nasceram só de resposta automática (dois lembretes separados) |
| O contato respondeu | `contato_respondeu` | no resumo quando ela segue a conversa; na hora quando a pessoa ficou sem resposta |
| Cliente com problema (cancelar, parou de usar, cobrança, WhatsApp caído, teste acabando, configuração parada) | `retomada` | na hora |
| Alguém em teste ou configurando a RXSync pediu ajuda ou travou (seção 3.7, DEC-535) | `ajuda_no_teste` | na hora, um por pessoa por dia; um segundo só se piorar |
| A conversa que começou com um lead do site já avisado | `retomada` | no resumo; na hora com o `geral.lead_novo` desligado, porque seria o único aviso |
| A promessa a uma pessoa que passou do prazo, e quem pediu algo por e-mail (DEC-527) | `promessa_vencida`, `promessa_email` | na hora, uma vez cada |
| O que espera o "pode" do Jean | `lote_para_aprovar`, `indicacao`, `correcao`, `conferir_resposta`, `mensagem_retida`, `mesma_pessoa`, o `plano` proposto | na hora |
| O que caiu sem resposta à pessoa | `correcao_vencida`, `reuniao_vencida` | na hora |
| Uma frente parou ou não voltou | `freio`, `frente_nao_voltou` | na hora |
| A "Proteger" do Projeto | `protecao` | na hora (trava 116) |
| O lembrete que o Jean pediu | `lembrete` | na hora marcada |
| A carga do CRM da RXSync que terminou, ou que não consegue começar inteira (DEC-597) | `carga_do_crm` | na hora, uma vez por carga, só com as quantidades |
| Fim dos retornos (menos na venda da RXSync, DEC-602) e retorno que não pôde sair | `fim_dos_retornos` | no resumo; o retorno que caiu 3 vezes pela situação na RXSync, na hora (DEC-533) |
| Missão parada | `missao_parada` | no resumo |
| Empresas sem a primeira mensagem ou para a próxima janela | `sem_receber`, `abertura_adiada` | no resumo |
| Parecer pronto | `parecer_pronto` | no resumo |
| Pergunta sobre o CRM | `pergunta_crm` | no resumo, com a pergunta |
| O plano que já vale, a análise da Analista, a parte da verba que acabou, a frente que voltou | `plano`, `analise`, `parte_da_verba`, `frente_voltou` | no resumo |
| O "esqueci" | `esquecido` | no resumo |
| A troca de modelo que o Jean pediu | `troca_modelo` | na hora, e por e-mail (DEC-341) |
| O alarme do sistema e a volta dele | a tabela de baixo | na hora, por e-mail e WhatsApp, uma vez, e outra quando volta (DEC-536) |
| A falha técnica que se resolve sozinha | `falha`, `falha_voltou`, `ia_claude_falhou`, o `plano` e a `analise` que falharam ou saíram da cerca | só no registro técnico |
| Os próprios resumos | `resumo`, `resumo_dia`, `resumo_semana`, `relatorio_empresa` | na hora deles |

**Os alarmes** (DEC-536, trava 167; decisão do Jean em 22/12/2026). Alarme é o que pede a atenção do Jean ou para o serviço. Vai
por e-mail **e** pelo WhatsApp, na hora, uma vez, e outra quando volta. Com o número dela fora do ar, o e-mail vai na hora e o
WhatsApp vai junto do "o número voltou", que diz quando ele caiu e o que tocou nesse tempo.

| Alarme | Evento no 30 | Quem manda | A volta |
| --- | --- | --- | --- |
| O número dela fora do ar | `numero_caiu`, a cada queda | 04 | `numero_voltou` |
| O número trocado, ou a troca que não aconteceu | `numero_trocado`, `troca_falhou` | 04 | uma vez só |
| O n8n fora do ar | `fora_do_ar` | 22, quando volta | ele mesmo; enquanto está fora, só o e-mail do GitHub (o `no-ar`) |
| O banco fora do ar | `falha`, com "o banco não respondeu" | 01, e o 30 sem o banco | `banco_voltou`, do 01, de hora em hora |
| A IA parada | `ia_parada` | 06 | `ia_destravou`, do 05 |
| Os créditos do Claude que acabaram | `ia_reserva` | 06 | `ia_voltou`, do 05 |
| O teto de verba da IA | `teto_do_dia`, `teto_do_mes` | 06 ou 01 | `teto_voltou`, do 01, das 7h às 21h |
| O teto do chat do site da AVX | `chat_site_teto` | 98 | uma vez por dia; o aviso já diz que volta amanhã |
| Uma mensagem que não saiu, ou pode não ter saído | `falha_no_envio`, `envio_incerto` | 22 | uma vez; as que param em sequência (2 minutos sem outra, no máximo 10) vão num aviso só, com a quantidade |
| Alguém que pode ter ficado sem resposta | `audio_sem_arquivo`, `mensagem_sem_numero` | 20 | uma vez cada |
| As fotos da agenda ou um arquivo que chegou | `arquivos_recebidos` | 01 | na hora, um por leva, com quantas e de que tipo (DEC-596, seção 3.36) |
| A falha que pode ter perdido um lead ou deixado alguém sem resposta | `falha`, sempre, mesmo com outro alarme do workflow aberto | 01 | `falha_voltou` |
| A falha técnica que não se resolveu sozinha em 6 horas | `falha_continua` | 01 | `falha_voltou` |
| A falha do próprio 30 | direto do 01 | 01, sem o 30 | não tem |
| A agenda que ela não lê há 6 horas | `agenda_sem_ler` | 09 | `agenda_voltou`, do 01, das 7h às 21h |
| O texto aprovado que falta no que a RXSync publicou, com a função dele ligada (DEC-579) | `textos_faltando`, com a quantidade | 01, de hora em hora | `textos_voltaram`, com os 12 lá |
| O parecer que não saiu | `parecer_nao_saiu` | 40 | uma vez só |
| Comandos demais numa hora, avisos da "Proteger" sem chegar | `comandos_demais`, `protecao_sem_aviso` | 01 | uma vez cada |
| A frente que parou porque o número caiu | `freio` | 75 | o resumo do dia diz quando ela voltou |
| A cópia do n8n, a publicação, o vigia ou a conferência do ar que falhou e não voltou em 45 minutos (o vigia e a conferência, com 2 falhas seguidas; a publicação, sem outra verde, na fila ou rodando depois) | `acao_falhou` | 34 (o GitHub manda o e-mail dele também) | `acao_voltou` |
| A mesma rotina que só não conseguiu se conectar ao n8n, em 4 máquinas do GitHub, por 2 horas (a cópia, por 26); antes disso, nada, porque o n8n está no ar e não há o que o Jean fazer (DEC-556) | `acao_falhou`, com "conexao" | 34 | `acao_voltou` |

Fora da lista, no GitHub: os testes do dia e as conferências de PR não param serviço nenhum e continuam só no e-mail do GitHub.

**Só resposta automática** quer dizer que tudo o que chegou daquele contato é texto pronto, cada mensagem pelo próprio texto: a
já marcada, a que só tem o aviso de ausência ou a fórmula de empresa que chega em segundos. O que a Supervisora escreveu
sobre a conversa nunca basta. Uma pergunta, um áudio ou qualquer dúvida conta como pessoa e vai na hora. Se uma pessoa
escreve depois e fica sem resposta, o aviso é na hora.

**O resumo diz como a conversa está quando ele sai.** Quem está pausado, segurado ou esperando o Jean aparece como conversa
parada, nunca como "eu sigo as conversas"; a automática em que uma pessoa escreveu depois deixa de dizer que ninguém escreveu; a
resposta segurada só diz que outra saiu no lugar se saiu. Cada conversa entra uma vez, e a de quem o Jean já soube na hora, até um
dia antes ou depois, não entra de novo (`ml.avisos_na_hora`). O fim dos retornos é outra notícia, e entra.

**A preferência da missão manda** ("mudar avisos"): "só no resumo" leva ao resumo do dia também o quer fechar, o precisa de
você, o lead, o recado comum, a mensagem depois do parecer e o parecer pronto; "não me avise" segura esses e não os põe em
resumo nenhum, como antes; "me avise na hora" deixa na hora também o que iria ao resumo.

```mermaid
flowchart TD
  A[um evento chega ao 30] --> S{"é alarme do sistema ou falha que perde lead?"}
  S -- sim --> S1[e-mail e WhatsApp, uma vez e na volta; a falha isolada, só no registro]
  S -- não --> R{"geral.resumo_dia ligado?"}
  R -- não --> H[na hora]
  R -- sim --> P{"a preferência da missão decide?"}
  P -- "não me avise" --> N[segura, sem resumo]
  P -- "me avise na hora" --> H
  P -- "só no resumo" --> G
  P -- sem preferência --> T{"está na lista do resumo?"}
  T -- não, ou não deu para ler --> H
  T -- sim --> G[(ml.avisos_do_resumo, só o tipo e os números)]
  G --> D[o resumo do dia às 17h50: um por tipo, com o total]
  D -- saiu --> F[(marcado como dito)]
  D -- não saiu --> G
```

#### O que cada aviso diz

**Todo aviso de negócio tem três coisas:** de que empresa e de quem é (o primeiro nome e o final do número); a frase da
pessoa, marcada como texto de terceiro; e o que o Jean decide, com o jeito de responder. Aviso sem a frase e sem o que
decidir deixa de existir (trava 76).

**O lead novo, sempre ligado (DEC-272, trava 91).** É o primeiro da lista e não se desliga: de qualquer entrada (o
cadastro, o pedido de demonstração, o mini teste, o chat do site, o formulário da AVX, quem escreve para o número dela
sobre a AVX ou o RXSync e a indicação), o aviso chega ao Jean na hora, uma vez por pessoa e marca a cada 24 horas, com
a marca, o primeiro nome e o final do número, a empresa (com o artigo certo, ou "da clínica"/"da empresa" no neutro), a
frase da pessoa (texto de terceiro; o que ela só escolheu, como a especialidade do mini teste, vai como escolha, nunca
como "Escreveu"), a entrada e a origem em palavras (sem repetir a entrada, nunca o nome interno, DEC-443), e o que ela faz (se a entrada está ligada, ela já fala com a pessoa; se não, o Jean liga a entrada ou fala ele). O
comando de parar que o aviso ensina é um touch point que existe: o "desliga a retomada" da marca só vai no aviso com a
retomada dela existindo e ligada; a da AVX saiu do ar (DEC-331), e o aviso dela não traz a frase (DEC-445). O
"parar tudo" não o para, porque ele não fala com a pessoa. Os dados da pessoa saem da fila só depois de o aviso sair;
se o envio falhar, o lead volta em 10 minutos.

**O teto e um aviso por pessoa (DEC-285).** Até 10 leads de uma marca numa hora (contada da chegada) avisam um por um;
do 11º em diante, eles vão num resumo só da marca ("mais N leads da RXSync nesta hora", por entrada, e quantos ela
chama), no máximo um por hora, para um robô no formulário não encher o WhatsApp do Jean. Todo lead fica registrado e
entra num aviso, sozinho ou no resumo. Quando a vez da entrada já está aberta para a mesma pessoa e marca (a ficha, o
pedido de demonstração, o mini teste, a ficha da AVX), o aviso do lead diz também quando e quantas vezes ela vai
escrever, e o aviso do começo da vez não sai: o Jean recebe um aviso por pessoa. A vez que abre depois do aviso do lead
avisa como antes, e também a vez de quem foi no resumo. O "esquecer" tira a pessoa da fila do aviso.

```mermaid
flowchart TD
  A[o evento de lead chega ao 90] --> B[(ml.leads_novos, com a entrada ligada ou não)]
  W[quem escreve ao número dela fala da AVX ou do RXSync, com ou sem indicação, e começou nas últimas 24 horas] --> B
  B --> C{já houve aviso dessa pessoa nessa marca em 24 horas?}
  C -- sim --> D[nada]
  C -- não --> E[o 93, de minuto em minuto, depois dos outros eventos, reserva por 10 minutos]
  E --> T{já são 10 leads da marca na hora?}
  T -- não --> V[o aviso dela, com a vez da entrada já aberta para a mesma pessoa, se houver, ou dizendo que já está em conversa e nada novo sai]
  T -- sim --> R[o resumo da marca, um por hora]
  V --> F[o 30 manda ao WhatsApp do Jean]
  R --> F
  F -- avisou --> G[(os dados da pessoa saem da fila)]
  F -- falhou --> E
```

**O registro técnico** é uma Issue por problema no `marialuisa-sistema`, com a etiqueta "registro técnico", aberta
pelo n8n dela com um token que só cria e comenta Issue (trava 86). O mesmo problema que se repete vira comentário na
mesma Issue. Até a última fase, quem lê é o orquestrador, na rodada dele, com o Merge de sempre; na fase 6, a rodada
diária do Claude Code (seção 3.13) passa a ler e corrigir por PR. A Issue não leva dado de terceiro, só o
workflow, o nó, o tipo e a hora (como o aviso de falha de hoje, DEC-039).

**O número dela fora do ar** chega na hora por **e-mail**, que é o canal de reserva (DEC-046), porque sem o número o WhatsApp
dela não manda nada; quando ele volta, o WhatsApp diz quando caiu e o que tocou nesse tempo (DEC-536).

**Como ficou no passo 5 (DEC-259), com o `geral.avisos_de_negocio` ligado:** o 30 desvia ao `ml.registro_tecnico` a
falha (a nova, a que continua e a que voltou), a IA na reserva e a volta dela, o erro do Claude, a agenda sem ler, o
vigia dos comandos e o áudio sem o arquivo; o mesmo problema aberto (o workflow e o tipo de falha; na que pode ter deixado alguém para trás, também o nó, DEC-540) soma numa linha, e a
volta resolve (o que não tem volta, em 7 dias sem repetir). O alarme sai também por e-mail e WhatsApp; o que não é alarme
fica só aqui (DEC-536). Até o token da Issue (trava 86), o orquestrador lê o registro pela
"Ler estado".

```mermaid
flowchart TD
  A[um evento chega ao 30] --> B{"geral.avisos_de_negocio ligado e o evento é técnico?"}
  B -- não --> C[o aviso de sempre: WhatsApp do Jean ou e-mail]
  B -- sim --> D{é uma volta?}
  D -- sim --> E[(resolve a linha aberta do mesmo problema)]
  D -- não --> F[(soma na linha aberta do problema, ou abre uma)]
  E --> G{"é alarme, e ainda não foi avisado, ou é a volta de um que foi?"}
  F --> G
  G -- não --> H[fica só no registro]
  G -- sim --> I[o e-mail e o WhatsApp do Jean; com o número fora, o e-mail agora e o WhatsApp na volta]
```

### 1.5 A API

Os negócios falam com a Maria só pela API dela, de servidor para servidor, com uma chave por negócio; a marca vem da
chave (trava 71). O navegador nunca chama a Maria. O site do negócio grava primeiro e avisa a Maria depois, por uma
fila de saída com reenvio. O contrato (as portas, a chave, o envelope, os tipos e as respostas) é a seção 8 do plano,
e os workflows ficam na faixa 90 a 99, "API" ([`n8n/LEIA-ME.md`](../../n8n/LEIA-ME.md)).

### 1.6 O conhecimento numa resposta (DEC-258)

Com o `<marca>.conhecimento` ligado, cada resposta a uma conversa da marca segue estes passos. Desligado, a resposta
segue como antes, sem nenhum deles.

```mermaid
flowchart TD
  A[a mensagem da pessoa] --> B[(lê a marca e o papel do contato)]
  B --> C{o conhecimento da marca está ligado e publicado?}
  C -- não --> D[o pedido de antes]
  C -- sim --> E[(lê o arquivo da marca: os preços da tabela no lugar dos marcadores, sem os modelos de mensagem)]
  E --> F[o pedido: o manual do papel, o arquivo da marca, a conversa como texto de terceiro]
  D --> G[a IA escreve]
  F --> G
  G --> H[a Revisora]
  H --> I{a conferência de saída: preço, link, marcador, outra marca, nome e data}
  I -- passou --> J[(a fila)]
  I -- segurou --> K[nada sai; o aviso ao Jean com o motivo]
```

- **O que vai à IA:** o manual do papel (nos papéis 2 e 3, o do negócio e o de vendas), o arquivo da marca, a
  conversa e, da pessoa, só o primeiro nome, o tipo e o estado (trava 81). Nunca o arquivo de outra marca (trava 82).
- **O fato que está nos dois (DEC-595):** vai uma vez só. Com o arquivo da marca no pedido, o trecho do manual marcado como
  `semconhecimento` não vai; sem o arquivo (desligado, ou a secretária com quem chegou por indicação), ele vai.
- **O nome e a data (DEC-290):** o nome com que ela chama a pessoa ("Oi, Ana!") tem de ser o do contato no banco, o de
  quem ele é no CRM ou uma palavra da conversa (o do Jean, o da Maria e o da marca também passam). A data, o dia e o dia
  da semana têm de estar na conversa (o que a pessoa escreveu e o que já saiu a ela), nos dois horários que o servidor
  oferece, na conferência do horário que a pessoa pediu (o livre ou o mais perto, DEC-197) ou na reserva que ainda
  vale; a hora, também no arquivo da marca ou nos manuais do negócio e de vendas. A quantidade e a duração ("até 3",
  "leva 1h"), "hoje" e "amanhã" não são conferidos. A quem acabou de pedir para ser chamado, ou de citar um dia, valem
  também o dia em que ela chama quando o pedido cai num dia sem iniciativa, e os quatro dias em que ela não chama (DEC-590, seção 3.19). O que não bate segura a resposta, como o preço fora da tabela, e o
  aviso ao Jean diz o motivo.
- **O que é gravado:** a resposta, como antes; quando o lead do papel 4 aceita, a passagem ao papel 2 ou 3
  (`ml.passagens_de_papel`); o que a conferência segurou vai ao Jean pelo aviso, sem o texto.
- **Na RXSync, o interessado quente** recebe o link oficial na hora e não pausa (DEC-252); com desconto, pagamento,
  risco de bloqueio ou LGPD junto, continua indo ao Jean.
- **Mensagens do Jean:** nenhuma; ele só liga o touch point ("liga rxsync.conhecimento") depois que o negócio publicar
  o arquivo.

## 2. Onde cada parte entra

| Parte | Entra no PR (seção 10 do plano) | Touch point |
| --- | --- | --- |
| A API, as marcas, as chaves, os eventos e os touch points | 3, concluído (DEC-256; o 94 entra no par com o negócio) | marca `teste` primeiro |
| O conhecimento e o jeito por marca, os preços por marcador, a conferência de saída, os papéis separados | 4, concluído (DEC-258; a missão permanente por marca vai no 6) | `<marca>.conhecimento` |
| Os avisos de negócio, a pergunta ao Jean, a mensagem retida, o registro técnico | 5, concluído (DEC-259) | `geral.avisos_de_negocio` |
| A retomada, a pessoa única por marca, a reunião por marca | 6, concluído (DEC-260; os sites mandam os eventos nos PRs 12 e 13) | `<marca>.retomada` |
| A troca do número | 7, concluído (DEC-261; sem reserva desde a DEC-307) | `geral.trocar_numero` |
| Os resumos | 8, concluído (DEC-262) | `geral.resumo_dia`, `geral.resumo_semana` |
| As fichas, o mini teste, o chat e o Chatwoot que sai (do lado dos sites) | 9 a 16 | `rxsync.*`, `avx.ficha` |
| As clínicas do RXSync e a AVX depois da ficha | 17 e 17b | um por vez |
| O programa de indicação do RXSync: dela, só o lembrete no check-in do 30º dia (DEC-397) | construído (DEC-503, DEC-543) | `rxsync.indicacao` |
| O que ela fez com cada lead, de volta à Central da RXSync (seção 3.21) | concluído (DEC-396, `sql/180`, o 96) | `rxsync.lead` |
| O CRM dos leads na Central da RXSync ([`crm.md`](crm.md), seção 12) | concluído (DEC-580, DEC-581, `sql/324`, `sql/325`, o 63 e o 64) | `rxsync.crm` e `rxsync.crm_procurados` |
| O painel da TV | 18 (o fluxo e o protótipo, DEC-281, DEC-286 e DEC-288) | `geral.painel` |
| As melhorias que ela pede (a rodada diária saiu, DEC-382 e DEC-394) | 19 a 21 | `geral.melhorias` |

## 3. Os fluxos

Em cada fluxo: o que entra, o que sai e o que é gravado. "Marca" é o negócio, sempre vindo da chave. O que a pessoa vê
no site (a caixa de consentimento, o chat) é desenhado no redesenho de cada site, pelo método de lá.

### 3.1 A ficha (cadastro do RXSync, pedido de demonstração do RXSync, formulário da AVX)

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
  P -- sim --> Q[RXSync: boas-vindas e acompanhamento; AVX: concierge, seção 3.8]
  P -- "não, parou no meio" --> R[retomada, seção 3.6]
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
conversa que já existe e passa ao papel 2 ou 3, sem vez nova: a conversa da missão do Jean continua (DEC-315). A regra `contatos_um_ativo` continua.

**A mesma pessoa com outro número** (DEC-356): sem o contato pelo número (e sem conversa dos últimos 7 dias), o 93
procura numa conversa aberta da marca o mesmo e-mail com o mesmo nome (sem diferença de maiúscula, acento e
pontuação); achou uma pessoa só, o número novo passa a ser o do contato que
já existe (o LID antigo sai, e a pessoa do CRM segue o número novo), sem contato novo, e a conversa segue com o
histórico de antes. O e-mail sozinho, o nome de uma palavra só, o nome com a empresa sem o
e-mail (decisão do Jean: o nome e a empresa podem ser públicos), quem saiu, quem está nos "Números que ela não responde" e quem foi esquecido nunca juntam.
O e-mail e o nome da empresa ficam no contato nas duas marcas, e saem no esquecer e no apagar.

```mermaid
flowchart TD
  A[o evento do site com um número novo] --> B{o contato pelo número, ou conversa nos últimos 7 dias?}
  B -- sim --> C[como antes]
  B -- não --> D{"o mesmo e-mail e o mesmo nome (duas palavras ou mais), numa conversa aberta da marca, uma pessoa só?"}
  D -- sim --> E[(o número novo entra no contato que existe: mesmo histórico)]
  D -- não --> F[(contato novo, como antes)]
  E --> G[segue: a origem, a vez, a resposta com a conversa inteira]
  F --> G
```

**Uma ficha por pessoa.** A pessoa é a mesma quando o telefone é o mesmo dentro da marca (o HMAC do número, como o CRM
já faz, trava 48). Quem preenche duas vezes ganha uma origem a mais, não uma pessoa nova. No RXSync, a chave do cadastro
é o e-mail; o plano junta também pelo telefone (seção 14.2 do plano).

**Como ficou no passo 6 (DEC-260), com o `<marca>.retomada` ligado:** a missão permanente nasce no primeiro evento da
marca; quem é novo entra nela com a origem `site` e a base legal (a caixa marcada, o legítimo interesse ou, no chat,
o pedido do titular, DEC-312); cada vez
que a pessoa deixa o telefone fica em `ml.origens_do_contato`; o mesmo número numa conversa ativa de outra marca ganha
o contato desta marca, que espera a outra acabar.
A permanente nunca fica encerrada para um lead: o "esquecer" do último contato não a encerra mais (DEC-387), e a que
ficou encerrada antes disso reabre com o lead que chega, e a vez dele sai (DEC-365); a pausada pelo Jean continua
pausada.

**O evento atrasado e o de quem já conversa (DEC-315, trava 97):** o 93 olha primeiro quando o evento aconteceu (o
mais antigo entre o `ocorrido_em` e o recebimento) e se a pessoa já conversa com ela na marca.

```mermaid
flowchart TD
  A[o 93 pega o evento do site da marca] --> B[acha a pessoa: o contato numa missão aberta da marca, a do Jean também, mesmo pausada]
  B --> C[(junta a origem ao contato; contato novo só se não achou)]
  C --> D{"o evento tem mais de 72 horas?"}
  D -- sim --> E[fica só no contato e na origem: nenhuma vez, nenhuma mensagem, nenhum aviso do lead]
  D -- não --> F{"a pessoa já conversa com ela na marca?"}
  F -- "sim: missão do Jean aberta ou mensagem nos últimos 7 dias" --> G[fica só na origem; o aviso do lead conta ao Jean]
  F -- não --> H[abre a vez da entrada, como antes]
  F -- "é o chat, a resposta a um pedido" --> I{"chegou com mais de 1 hora de atraso, ou ela já escreveu depois do chat?"}
  I -- sim --> G
  I -- não --> H
```

- **O chat e a implantação parada que chegam atrasados (DEC-513):** não abrem a vez de quem já conversa na marca, se o
  evento tem mais de 1 hora, nem de quem já teve uma mensagem (na fila, enviada ou recebida) ou uma missão do Jean
  depois do evento, mesmo que a missão já esteja encerrada. A dúvida do chat fica no contato, como nota ("Perguntou no
  chat do site: “...”", com "…" quando foi cortada, DEC-528), e vai ao Jean no aviso do lead. Na regra de mais de 1 hora, a conversa por outro número do mesmo cadastro (o mesmo código ou o mesmo
  e-mail) também conta.
- **O aviso do lead de quem já está em conversa (DEC-513)** diz "Já estou em conversa com essa pessoa; não mando outra
  abertura", no lugar do "Já vou falar com a pessoa"; no resumo de muitos leads, eles contam à parte dos que ela chama.
- **Quem já concluiu o cadastro por outro número (DEC-513):** com o mesmo código ou o mesmo e-mail, o cadastro parado
  do outro número não escreve, chegue ele antes ou depois do concluído.

- **Na mesma marca** quer dizer: a marca do contato, o negócio da missão do Jean (a prospecção do RXSync) ou o negócio
  da indicação (`negocio_interesse`, a pessoa que o Jean indicou na secretária). A pessoa que está numa missão do Jean
  pausada continua nela: o evento não cria a missão permanente nem um contato novo.
- **Já conversa** quer dizer: um contato do número numa missão do Jean que não acabou (aguardando, em andamento,
  pausada ou com o parecer pronto), ou uma mensagem dela ou da pessoa nos últimos 7 dias em qualquer contato do número
  na marca. A missão permanente, sozinha, não conta: lá, só a mensagem.
- Vale para a ficha iniciada, a ficha concluída (as boas-vindas), o formulário e o mini teste. O chat do site segue,
  porque é a resposta a um pedido, mas também não abre com mais de 72 horas (o prazo dele já era de 1 dia).
- O evento de mais de 72 horas também não vai ao aviso do lead (o 90): entra no CRM e na origem, e é só.

**Como ficou nas entradas do RXSync (DEC-276), com o touch point de cada uma ligado** (os horários mudaram na DEC-350
e na DEC-351: o pedido de demonstração e o mini teste escrevem na hora; o cadastro parado, meia hora depois e, sem resposta, mais uma 24 horas depois, DEC-433): cada entrada abre a vez dela,
como a ficha da AVX (seção 3.8). A ficha iniciada liga pelo `rxsync.ficha` e espera 30 minutos pela concluída; o pedido
de demonstração liga pelo `rxsync.demonstracao` e começa na hora, porque o site promete "Nossa equipe chama você no
WhatsApp". O aviso ao Jean sai no começo e diz quantas vezes ela vai escrever. O primeiro contato sai 1 hora depois, na
janela, escrito pelo 21 pelo que a pessoa fez, com o manual de vendas e o do negócio, sem o de prospecção. A 2ª e a 3ª
vez são a retomada da seção 3.6, só com o `rxsync.retomada` também ligado.

A ficha concluída para a retomada, também com só o `rxsync.retomada` ligado. Com o `rxsync.ficha` ligado, ela abre as
boas-vindas:

- uma mensagem só, 10 minutos depois, na janela;
- sem aviso ao Jean (o lead novo já avisou, DEC-272);
- pelo manual de clientes e o do negócio, sem venda nem preço;
- param se a pessoa escrever antes, e acabam em 2 dias;
- uma vez por contato: outra ficha concluída da mesma pessoa não abre outras.

**A mesma pessoa em duas marcas** (DEC-247): são dois contatos no banco, sem histórico cruzado. No WhatsApp ela
vê uma conversa só; a conversa fica com a marca que falou por último, e, se as duas estiverem abertas, a Maria pergunta
de qual assunto a pessoa está falando.

### 3.2 O mini teste do RXSync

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
  H --> J[retomada com limite, seção 3.6]
```

**Como ficou (DEC-276):** o mini teste liga pelo `rxsync.mini_teste`. O aviso ao Jean sai na hora; o contato, cerca de 1
hora depois, dentro da janela, pergunta como foi o teste. A 2ª e a 3ª vez são a retomada, só com o `rxsync.retomada`
ligado.

### 3.3 O chat do site do RXSync

O chat do site vira uma entrada curta: a dúvida, o nome e o WhatsApp. Não há caixa de consentimento: quem escreve pede
a resposta, e a base legal é o pedido do titular (LGPD, art. 7º, V; DEC-312). A resposta vem da Maria, no WhatsApp. Na
AVX, não há chat por enquanto (DEC-247); o chat da Maria dentro do site da AVX é o fluxo de
[`chat-site-avx.md`](chat-site-avx.md), aprovado em 17/12/2026 (DEC-456) e construído.

```mermaid
flowchart TD
  A[a pessoa escreve a dúvida e o WhatsApp no site; o site diz que a resposta vem pelo WhatsApp] --> B[n8n do RXSync confere]
  B --> C[(grava a dúvida e o pedido: a base legal e a versão do texto)]
  C --> D[(fila de saída: chat.iniciado)]
  D --> E[Maria recebe: o 93 guarda a pessoa e abre a vez do chat]
  E --> I[aviso ao Jean na hora: lead novo pelo chat, com a dúvida]
  E --> P[(o contato fica só para responder: nada por iniciativa dela)]
  E --> K{ela sabe a resposta?}
  K -- sim --> H[Maria responde no WhatsApp em até 1 minuto, já respondendo a dúvida]
  K -- não --> L[Maria se apresenta e diz que vai confirmar; a resposta fica com o Jean]
  H --> J[a conversa segue no WhatsApp, como as outras]
  L --> J
```

**O chat do suporte (DEC-399):** o "Fale com o suporte" da página de teste da clínica cliente abre o mesmo chat (o
`?suporte=1`), e o RXSync manda o `chat.iniciado` com a `origem.canal` `suporte`. É uma clínica cliente pedindo suporte:
o mesmo caminho acima, no papel 2, mas a vez do chat e a conversa que segue usam o manual de clientes, não o de vendas
(nada do jeito de venda). O que ela não sabe pelo conhecimento vai ao Jean antes de qualquer resposta (DEC-400): ela
não diz nada à clínica sobre não saber (nem "não faz", nem "vou confirmar", nem "passo à equipe"), a pergunta ao Jean
nasce na hora, já na primeira resposta (sem mensagem da pessoa, com a dúvida do chat), e, quando o Jean responde
("libera a escalada N, e a resposta"), ela responde à clínica como quem sabe, pela vez do chat ou pela última mensagem
da pessoa. Os avisos dizem "suporte": a chegada ("Suporte da RXSync") e a pergunta ("Uma dúvida de suporte que eu não
sei").

Quem escreve fora do horário recebe a resposta na hora, porque foi a pessoa que chamou: o `chat.iniciado` vale como
pedido da pessoa, com a hora gravada (a `chamada_em` da resposta), e a trava 2 tem essa exceção (DEC-284). Do lado da
Maria (`sql/094`, com o `rxsync.chat`):

- o pedido do titular (DEC-312, trava 95, `sql/111`): o `chat.iniciado` traz `base_legal: "pedido_do_titular"` e a
  versão do texto; a origem e o contato novo guardam "pedido do titular (art. 7º, V)", sem contar como consentimento. O
  contato fica só para responder: ela responde ao pedido e à conversa que a pessoa continuar, mas nada sai a esse número
  na marca por iniciativa dela (a prospecção, a mensagem pedida, a retomada, o retorno), e a entrada seguinte do site
  não abre a vez dela. A iniciativa volta quando a própria pessoa marca a caixa do WhatsApp num formulário do site,
  conclui o cadastro ou vira cliente; o pedido feito na conversa para ser chamado depois solta só aquele retorno (DEC-327,
  seção 3.19). O evento antigo, sem a base legal,
  segue como antes;

- o 93 abre a vez do chat já ativa, uma vez só, até 1 dia depois da pergunta, com a dúvida guardada só nela; a outra
  vez aberta do site da mesma pessoa para;
- a vez sai pela `ml.chats_a_fazer`, que o 93 chama a cada minuto, a qualquer hora; o 21 responde já à dúvida, pelo
  conhecimento e pelo manual, e pede desculpa pela demora quando a resposta sai mais de 10 minutos depois;
- o aviso ao Jean é o do lead novo, quando o evento chega, com a dúvida (DEC-272); a vez do chat não manda outro;
- se ela não sabe, sai uma apresentação fixa ("Oi, aqui é a Maria, da RXSync, sobre a sua dúvida no chat do site.") com
  a espera curta da lista fixa (ou uma espera fixa, se já saiu uma no dia), nunca nada; a resposta à dúvida depende do
  Jean, que já tem a frase pelo aviso do lead novo;
- quando ela respondeu, a dúvida sai da vez, e fica só o que a Maria respondeu na conversa. Quando ela não sabia, a
  dúvida fica até 7 dias (`sql/096`, DEC-287). Se a pessoa responde no WhatsApp, o 21 recebe a dúvida no modo de
  sempre, para entender do que ela fala: se a conversa ainda não trouxe a resposta, responde pelo conhecimento ou segue
  a pergunta que ela não sabe. A dúvida sai antes dos 7 dias sem nada saído no prazo (a apresentação descartada conta como
  nada), com a vez parada ou quando a pessoa sai, é esquecida, apagada, bloqueada ou entra na lista do não;
- o "parar tudo", o número fora, o bloqueio, a lista do não, as pausas, a resposta da pessoa no WhatsApp, algo dela na
  fila e o touch point desligado seguram tudo;
- se o 21 falhar, a falha do 93 avisa o Jean, e a vez volta 10 minutos depois, até 2 vezes, no mesmo 1 dia, pedindo
  desculpa pela demora (DEC-287). Ela volta só com as conferências da saída, e não volta com a resposta da pessoa, com
  outra vez do site aberta, com um chat mais novo dela, com algo já saído ou com o touch point desligado; a resposta
  entra uma vez só, mesmo com um 21 atrasado.

### 3.4 A pergunta que ela não sabe e a resposta do Jean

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

**Como ficou no passo 5 (DEC-259):** o "precisa do Jean" que a IA marca numa conversa de negócio vira a escalada
"pergunta", sem pausar o contato (o aviso diz o texto que a Maria pôs na fila para a pessoa, ou que nada saiu, DEC-525). O aviso leva a empresa, o primeiro nome e o
final do número, a frase da pessoa marcada, o que decidir e como responder: "libera a escalada N, e a resposta". O 17
diz o alcance (só essa pessoa, ou "pra todos") e espera o "pode"; a resposta dele tira da fila a dela que ainda não
saiu e vai à fila do contato como ele escreveu, sem a IA nem a conferência das respostas dela (DEC-421, trava 127; antes
ia à Maria como orientação, que a reescrevia e acrescentava fatos); o e-mail, o telefone e qualquer número que o Jean
escreveu passam como ele escreveu (DEC-473; a orientação que vai à IA e o "pra todos" continuam sem eles, trava 81), e
o corte do tamanho nunca quebra uma palavra (DEC-457);
a `ml.conferir_saida` do 22 vale, como no recado. O "pra
todos" (com a vírgula depois) fica em `ml.respostas_oficiais`, e o PR automático a leva ao arquivo do negócio (abaixo,
DEC-507); número, preço, desconto e exceção ficam recusados. A escalada que pausa (a LGPD, a Supervisora) tira
a pergunta que espera. O esquecer leva a frase da pessoa, e a limpeza tira os textos em 6 meses.

| Passo | Lê | Grava |
| --- | --- | --- |
| A IA marca "precisa do Jean" | a última frase da pessoa, a marca, o contato | a escalada "pergunta" (`ml.escaladas`), o diário |
| O Jean responde pelo número | a escalada | a ordem que espera o "pode" (`ml.ordens_pendentes`) |
| O "pode" | a ordem | a orientação, a fila sem a resposta dela, o "pra todos" (`ml.respostas_oficiais`) |

**O PR automático, o "publica" e o "tira a resposta oficial N" (DEC-507, travas 74, 79 e 87).** Construídos e
desligados: o `geral.respostas_oficiais` nasce desligado e não construído, e o workflow 99, desligado e sem o token, até
o Jean criar a credencial (trava 79). O arquivo e o ramo do PR são públicos: nada sai do banco sem o "pode" do Jean ao
texto exato.

```mermaid
flowchart TD
  A[a resposta pra todos foi guardada] --> B{o banco confere: tem o Jean, um repositório interno, e-mail, telefone, o nome do contato, preço?}
  B -- sim --> C[a Maria diz ao Jean o motivo, sem repetir o dado, e pede outro texto]
  B -- não --> D[a Maria diz: para levar ao arquivo de todos, me diz publica a resposta oficial N]
  C --> E[o Jean: publica a resposta oficial N, o texto novo]
  D --> F[o Jean: publica a resposta oficial N]
  E --> B2{o banco confere de novo}
  F --> B2
  B2 -- não passa --> C
  B2 -- passa --> G[a Maria mostra o texto exato que vai a público e pergunta: pode?]
  G -- pode --> H[(aprovada, com o texto que ele leu)]
  G -- não, ou 15 minutos --> I[(fica no banco, sem sair)]
  G -- outra mensagem no meio, e depois o pode --> G2[a ordem cai: a Maria pede para mostrar de novo]
  G2 --> F
  G -- publica a resposta oficial N, com outro texto --> B2
  G -- qualquer outra mensagem --> G4[o texto não vai mais a público, e a mensagem inteira segue o caminho dela, na dúvida a IA]
  H -- qualquer outra mensagem antes de o 99 começar, menos uma pergunta clara --> G4
  G4 --> G5[a primeira frase, do código, diz o que houve com o texto; depois vem a resposta da ordem]
  H --> J{o 99, de meia em meia hora: ligado, construído, sem o parar tudo, e passa na conferência?}
  J -- sim --> K{já existe um PR do ramo desta resposta?}
  K -- sim --> N
  K -- não --> L[lê a main e o arquivo, põe a entrada, usa o ramo maria/resposta-oficial-N-incluir e abre o PR]
  L --> N[(o número do PR na resposta; se o banco não guardou, erro)]
  N --> O[o orquestrador escreve o assunto e a pergunta, mantém a origem, confere e dá o Merge]
  O --> P[a Action Publicar na Maria manda o arquivo: vale para todos]
```

```mermaid
flowchart TD
  S[o Jean: tira a resposta oficial N] --> T[a Maria diz qual, onde ela está e o que acontece, e pergunta: pode?]
  T -- pode --> U{o 99 já tentou abrir o PR dela?}
  U -- nunca --> V[(sai do banco)]
  U -- sim --> W[(fica, com o pedido de tirar)]
  W --> X{como está o PR que a inclui?}
  X -- aberto --> Y[(espera, sem segurar a fila)]
  Y --> X
  X -- fechado sem o Merge, ou nunca aberto --> Z[(não há o que tirar)]
  X -- entrou --> A1{a linha de origem desta resposta está no arquivo?}
  A1 -- não --> A2[(não achada: o orquestrador vê)]
  A1 -- sim --> A3[o PR que tira só essa entrada, no ramo maria/resposta-oficial-N-tirar]
```

| Passo | Lê | Grava |
| --- | --- | --- |
| A entrada (`ml.conferir_resposta_oficial`) e o aviso pelo 73 (`ml.resposta_oficial_da_escalada`) | o texto, o nome do contato da escalada | o motivo de segurar, só o tipo |
| "publica a resposta oficial N" (`ml.pedir_publicar_resposta_oficial`) | a resposta, ou o texto novo | a ordem pendente, com o texto exato |
| O "pode" (`ml.publicar_resposta_oficial`) | a ordem, e se o texto foi a última mensagem dela | o texto e a hora da aprovação; ou a ordem descartada |
| Qualquer outra mensagem (`ml.mudar_resposta_oficial`; DEC-510) | a ordem que espera, as aprovadas que o 99 não levou, e se é uma pergunta clara | a ordem descartada e as aprovações tiradas; a mensagem segue o caminho dela |
| O 99 pega a próxima (`ml.resposta_oficial_a_abrir`) | o touch point, o "parar tudo", a resposta, o maior `R-NNN` já dado | a tentativa; ou o motivo de segurar, e volta ao Jean |
| O 99 no GitHub | os PRs do ramo, a `main`, o `maria/conhecimento.md` | o nome do ramo no banco, antes de criá-lo; o ramo, o arquivo no ramo, o PR (nunca a `main`) |
| O que o 99 fez (`ml.resposta_oficial_aberta`) | o PR, o `R-NNN` | o estado, o PR, ou como ficou o tirar |
| "respostas oficiais" (`ml.respostas_oficiais_do_jean`) | as 10 mais novas, sem a frase da pessoa, e o ramo público que pode ter sobrado sem PR | nada |
| "tira a resposta oficial N" e o "pode" | a resposta | a ordem pendente; depois, apaga a nunca tentada ou marca o pedido |

O que vai a público é exatamente o último texto mostrado ao Jean e aprovado por ele: todo pedido de mudança mata a
aprovação anterior, se o 99 ainda não tentou. Só passa o texto que ele vê igual no WhatsApp (sem emoji, invisível nem
formatação). O nome de um terceiro que não está no cadastro o código não reconhece: é por isso que o Jean lê o texto inteiro antes do
"pode". O assunto em forma geral e a pergunta de teste são do orquestrador, antes do Merge. A resposta vale para todos só
depois do Merge (trava 74).

### 3.5 A mensagem que a revisora segurou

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

**Como ficou no passo 5 (DEC-259):** quando a Revisora ou a conferência de saída seguram a resposta numa conversa de
negócio, a escalada "retida" guarda a frase da pessoa, o texto que ia sair e as regras que falharam, e o aviso mostra os
três. No lugar da resposta sai a espera curta da lista fixa (leve; na AVX, a formal só a quem trata a Maria por "senhora" ou "senhor", DEC-598), uma vez por dia por contato, sem reservar
horário nem mandar material; no retorno e no lembrete, e no pedido para sair, fica o aviso de antes. O Jean
responde como na pergunta ("libera a escalada N, e o que dizer"); para deixar, não responde. O texto dele sai como ele
escreveu (DEC-421, trava 127), sem a IA: a conferência de datas (trava 80) não segura o que o Jean mandou. Na empresa e
no chat do suporte, a resposta dele continua indo à Maria. Como no recado, o 22 tira os sinais de sempre (dois-pontos,
travessão) e passa a conferência de saída e a de venda (o nome do Jean para fora, trava 101).

**Quem escreve e fica sem resposta (DEC-419, DEC-420, trava 127):** a mensagem "sem resposta da IA" (a IA que falhou,
a missão pausada) e a do contato pausado ou da conversa segurada viram, em até um minuto, o aviso "Uma mensagem ficou
sem resposta", pelo 93 e pelo 30, com o porquê e o que o Jean manda para destravar ("e a resposta" quando ela sai
literal, "e o que eu faço" quando vai à IA), uma vez por contato a cada hora e sem repetir o aviso da escalada. Na
empresa de agentes (DEC-518), o aviso sai quando a conversa, o contato, a missão ou a frente está parada; o erro da IA e
a mensagem automática, não. O
aviso "Um contato respondeu" diz que ela não responde, e por quê, quando a conversa está parada.

| Passo | Lê | Grava |
| --- | --- | --- |
| O 93, a cada minuto | `mensagens` (sem resposta), `contatos` (pausado, segurado), `missoes` (pausada), `escaladas` (esperando) | `contatos.resposta_avisada_em` e `sem_resposta_avisada_em`; o aviso ao 30, sem o texto |
| "libera a escalada N, e a resposta" (o 73) | `escaladas`, `contatos`, `missoes` (da empresa?) | a resposta na fila com `palavras_do_jean`; a escalada usada |

A pergunta e a retida que esperam o Jean desde um dia anterior voltam a ele num lembrete por dia, e a missão encerrada
fecha as escaladas dela ([empresa.md](empresa.md), seção 6.1; DEC-426, DEC-427, trava 130).

### 3.6 A retomada de quem parou no meio

Vale para **todos** que pararam no meio e deixaram telefone, com ou sem a caixa marcada (DEC-247). São dois gatilhos:

- **a ficha iniciada e não concluída:** o cadastro do RXSync (`ficha.iniciada` sem `ficha.concluida` em meia hora):
  a primeira mensagem meia hora depois e, sem resposta, uma segunda 24 horas depois da primeira; depois, nada mais
  (DEC-433, que substituiu a DEC-351);
- **o contato que não respondeu ou não marcou:** o mini teste, o pedido de demonstração e a ficha da AVX, que são de
  envio único, contados a partir do `mini_teste.concluido` ou do `formulario.enviado` (seção 3.8).

```mermaid
flowchart TD
  A0[cadastro iniciado e não concluído em meia hora] --> B0[a vez já foi no aviso do lead novo, na hora]
  B0 --> E0[contato 1: meia hora depois, dentro da janela]
  E0 --> F0{a pessoa respondeu?}
  F0 -- sim --> G
  F0 -- não --> E1[contato 2: 24 horas depois do 1, dentro da janela]
  E1 --> F1{respondeu?}
  F1 -- sim --> G
  F1 -- não --> L0[fim: nada mais]
  A[formulário e mini teste] --> B[a vez vai no aviso do lead novo, na hora: um aviso só]
  B --> E[contato 1: na hora, dentro da janela]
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

Os horários caem na janela do contato (trava 2), e os três contatos ficam dentro de 5 dias da ficha. A vez só abre
para o evento de até 72 horas e para quem ainda não conversa com ela na marca (DEC-315, trava 97, seção 3.1). O "pare" vale para
todas as marcas, para sempre (DEC-247; trava 1). O limite é a trava 75.

**Como ficou desde a DEC-350 e a DEC-351 (10/12/2026):** a vez do pedido de demonstração, do mini teste e da ficha da
AVX começa na hora, e o 1º contato sai na mesma rodada, na janela; o cadastro parado espera meia hora e escreve até 2
vezes, a segunda 24 horas depois da primeira (DEC-433, que substituiu a DEC-351 em 15/12/2026). A pessoa entra no CRM na hora, como lead quente. O Jean recebe um aviso só, o do lead novo, que leva a vez; o aviso
do começo só sai quando o do lead não a levou (o lead que desistiu, o resumo do teto). O texto abaixo é o histórico.

**Como ficou no passo 6 (DEC-260):** o 61 confere de meia em meia hora; o aviso ao Jean sai no começo (30 minutos
depois da ficha iniciada; na hora, no formulário e no mini teste, porque a primeira mensagem da ficha ainda não
existe); o 1º contato sai 1 hora depois, o 2º no dia útil seguinte e o 3º no 4º dia, na janela, escritos pelo 21 no
modo "retomada"; a vez conta mesmo quando a IA acha melhor não escrever.

**Um aviso por pessoa (DEC-285):** quando o lead novo da mesma pessoa e marca já levou a vez (o 93 abre a vez antes de
ler os leads, no mesmo minuto), o aviso do começo não sai; quando e quantas vezes ela escreve foram no aviso do lead. A
mesma pessoa em dois contatos da marca é uma só: a vez aberta num vale para o outro, as boas-vindas são uma vez por
pessoa, e nada sai a ela enquanto houver mensagem dela na fila em qualquer contato da marca.

**Depois da DEC-276:** no RXSync, a 1ª vez é da entrada (o `rxsync.ficha`, o `rxsync.demonstracao` ou o
`rxsync.mini_teste`), e o `rxsync.retomada` faz só a 2ª e a 3ª, como a ficha da AVX (DEC-267). Sozinho, ele não abre
nada; só para a retomada quando chega a ficha concluída. Desligado depois da 1ª vez, a vez acaba ali.

### 3.7 As clínicas do RXSync, depois da ficha (fila, 1j)

Cada caso é um tipo de evento a mais na mesma API e um touch point. Quem recebe a mensagem é o dono da clínica, no
WhatsApp que ele deu no cadastro para falar com a RXSync, **nunca** o número que a assistente da clínica atende. Nenhuma
mensagem leva dado de paciente (trava 84). Os e-mails que o RXSync já manda continuam.

| Caso | De onde vem hoje | O evento | O que a Maria faz | Para quando |
| --- | --- | --- | --- | --- |
| Onboarding parado | a clínica em "Aguardando dados" (workflows 21 e 22) | `onboarding.parado` | ajuda a terminar o formulário, uma pergunta por vez; o que for técnico vai ao Jean | 2 dias parado; até 3 contatos, como a retomada |
| Teste grátis acabando | o 25 avisa 2 dias antes | `teste.acabando` | conversa sobre como foi o teste e o que falta para continuar; preço só da tabela | uma vez, no aviso; a resposta segue o jeito do RXSync |
| WhatsApp da clínica caiu | o 23 (a vigia da conexão) | `whatsapp.caiu` | explica como reconectar com um toque, pelo caminho que existe no painel | na queda; de novo em 1 hora se não voltou; depois, aviso ao Jean |
| Check-in depois do go-live | o 23 marca o go-live | `cliente.golive` | no 3º dia, "tá tudo certo?"; no 30º, como está indo; o programa de indicação, só na resposta dela (seção 3.14). O que cai no sábado à tarde, no domingo, no feriado ou no recesso sai no primeiro horário útil, uma vez só; com o WhatsApp da clínica fora do ar, espera a volta, no máximo até o 40º dia; também o que já estava na fila; e o do 3º dia que não saiu até o 10º é pulado (DEC-545, DEC-546) | 3º e 30º dia; a indicação só com resposta boa |
| Quer cancelar ou parou de usar | o cancelamento confirmado no painel e a clínica contratada que chega a 14 dias sem mensagens (DEC-249) | `cliente.cancelamento` · `cliente.parou` | uma pergunta só, sem oferta e sem pedir para ficar; avisa o Jean no começo e quando ela responde (DEC-555) | na hora, dentro da janela; uma vez em 30 dias; nunca segura quem quer sair |
| Cobrança atrasada | o 31 (aviso aos 5 dias, suspensão aos 10) | `cobranca.atrasada` | um lembrete, só o texto aprovado pelo Jean, com o vencimento e o link da fatura; nada fora do texto | uma vez por cobrança, no dia útil seguinte ao do e-mail de atraso (DEC-555) |

**A cobrança é alto risco** (é dinheiro): o texto mora no arquivo padrão, marcado "alto risco", só muda por PR com o ok
do Jean, e a Maria não escreve valor, prazo nem condição fora dele (trava 85). A cobrança de mais de 24 horas na fila
sai sem ser enviada nem reescrita, e o Jean é avisado (DEC-277).

**O pós-venda: a cobrança e a retenção (DEC-555, trava 85; construído e desligado)**

```mermaid
flowchart TD
  A[o 31 da RXSync, às 8h10, aos 5 dias de atraso] --> M[o e-mail de atraso à clínica]
  A --> E[cobranca.atrasada: o vencimento e o link da fatura]
  E --> D[espera o dia útil seguinte, 8h]
  C[a clínica confirma o cancelamento no painel, ou chega a 14 dias sem mensagens] --> T{apagou a conta no teste grátis?}
  T -- sim --> N[nada]
  T -- não --> J[aviso ao Jean]
  J --> H
  D --> R{a RXSync confirma agora o atraso?}
  R -- paga, ou por fora do Asaas --> N
  R -- sem resposta --> D2[espera; no fim do prazo, aviso ao Jean]
  R -- sim --> H{o Jean está na conversa, a clínica escreveu depois ou pediu para parar?}
  H -- sim --> S[nada sai à clínica; o aviso diz por quê]
  H -- não --> F[na fila: o texto aprovado da cobrança, ou uma pergunta da IA]
  F --> V{na hora de sair, tudo continua igual?}
  V -- não --> S
  V -- sim --> O[sai, uma vez]
```

| Quem | Recebe | Quando |
| --- | --- | --- |
| A clínica com a mensalidade em aberto | o e-mail da RXSync; o WhatsApp da Maria; o e-mail da suspensão | o e-mail aos 5 dias de atraso; o WhatsApp no dia útil seguinte, só em dia útil e no máximo até o 4º dia depois do e-mail; a suspensão, do 5º dia dele em diante |
| A que pagou, a que paga por fora do Asaas, a suspensa e a de saída | nada da Maria | |
| A que confirmou o cancelamento | uma pergunta sobre o motivo | na janela, até 2 dias depois do pedido |
| A que chegou a 14 dias sem mensagens | uma pergunta, se está tudo bem | na janela, até 2 dias depois do aviso |
| A que apagou a conta no teste grátis | nada | |
| A que está com o Jean (a conversa segurada, o "precisa do Jean", a pergunta que espera por ele, o recado dele das últimas 24 horas) | nada da Maria; o aviso vai só ao Jean | |
| A clínica cujo único WhatsApp é o da assistente | nada: não há número da pessoa (trava 84) | |

- **O que lê e grava:** lê o evento, o conhecimento da RXSync, a conversa e a situação da seção 3.31; grava o caso (o vencimento, os dias, o
  link e o código da clínica) e a mensagem na fila. Desligado, ficam só o id e o tipo do evento.
- **O que não sai no prazo não sai depois.** No recesso do fim do ano, o 4º dia pode passar sem dia útil: o Jean é avisado.
- **Para ligar:** a ordem está na DEC-555. **Mensagens do Jean:** 2 para cada um ("liga rxsync.cobranca" e o "pode").

Do lado da Maria (DEC-266, DEC-297): cada caso entra pela API com o canal `cliente` (ou `contato: "dono"`), com a etapa e
o plano pela lista fixa, e vira um caso na tabela da retomada; o 61
manda o aviso ao 30 e o contato ao 21, que lê o `manuais/clientes_rxsync.md`; a cobrança sai do texto do arquivo
oficial, sem a IA. Cada caso só sai com o touch point dele e o `rxsync.conhecimento` ligados.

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

#### De prontidão: quem pede ajuda no teste ou na configuração (DEC-535, trava 166)

Pedido do Jean em 22/12/2026. Quem já começou a RXSync (o cadastro do site, o teste, a configuração, a clínica cliente ou quem
diz na conversa que começou) e pede ajuda, ou trava, vira um aviso ao Jean na hora. A Maria segue ajudando no passo a passo:
o aviso não pausa a conversa, não abre escalada e nada é dito à pessoa sobre ele.

| Conta | Não conta |
| --- | --- |
| pediu ajuda num passo, ou que façam por ela | a dúvida comum de quem ainda não começou (preço, integração, como funciona) |
| travou: não consegue, deu erro, a assistente não respondeu, não entendeu o passo duas vezes | o mini teste do site e o pedido de demonstração, sozinhos |
| pediu para falar com uma pessoa | a resposta automática, a AVX e os grupos |

- **O que o Jean lê:** quem é, em que passo está (o cadastro, a conta, o formulário, o WhatsApp, a agenda, o teste, o painel ou o
  pagamento), a frase curta da pessoa e que a Maria já está ajudando.
- **Quem percebe:** a IA marca na mesma resposta, sem chamada a mais, e o servidor confere pelo texto; para quem já começou,
  o texto sozinho basta, se a IA não marcar. Para quem não começou, nem a marca da IA avisa.
- **Quem já começou:** pelo banco (o cadastro do site, a clínica cliente, um caso de clínica) ou pelo que a pessoa diz. O cadastro
  noutro lugar e o teste de outro sistema não contam.
- **O teto, por pessoa:** um aviso por dia, de qualquer assunto, e um segundo só se piorar: pediu uma pessoa, ou travou depois de a
  Maria responder. Nunca um terceiro no dia. Num dia novo, quem trava ou pede uma pessoa avisa, mesmo com o assunto já avisado;
  só o pedido de ajuda no mesmo passo não volta por 7 dias.
- **Se ela não souber responder,** vale a pergunta ao Jean ou a resposta retida, que já vão na hora: um aviso só por mensagem.

| Entra | Lê | Grava | Mensagens do Jean |
| --- | --- | --- | --- |
| a mensagem da pessoa, depois de a resposta ser gravada (o 21) | a conversa, a origem no site e os casos da clínica | `ml.ajudas_avisadas` (o contato, o passo, o sinal e quantos avisos; nunca o texto) | 0 |

```mermaid
flowchart TD
  A[a pessoa escreve, e o 21 responde] --> B{"é da RXSync e já começou?"}
  B -- não --> Z[nada; a conversa segue]
  B -- sim --> C{"pediu ajuda, travou ou quer uma pessoa?"}
  C -- não --> Z
  C -- sim --> D{"já avisei hoje, ou deste assunto?"}
  D -- não --> E{"a pergunta ao Jean ou a retida desta mensagem já vai?"}
  D -- "sim, e piorou" --> E
  D -- "sim, sem piorar, ou já foram dois" --> Z
  E -- sim --> F[(só marca o assunto)]
  E -- não --> G[o aviso ao Jean, na hora]
```

### 3.8 A AVX: toda entrada do site direto à Maria, a resposta uma vez, os contatos antigos e o orçamento a fornecedores

A AVX ficou só com o site (DEC-331): o n8n da AVX sai do Dokploy, e toda entrada do site da AVX (a ficha de contato e
qualquer outro formulário de lá) chega direto à Maria, por um webhook público só dela, o workflow 95. A Maria é a dona
desses contatos, no CRM dela. Ela responde a quem pediu, uma vez, e não prospecta mais para a AVX.

```mermaid
flowchart TD
  A[a pessoa envia uma entrada no site da AVX] --> B[workflow 95: o cabeçalho de origem confere?]
  B -- não --> X[400, nada grava]
  B -- sim --> C{a armadilha contra robô veio preenchida?}
  C -- sim --> Y[200 de mentira, nada grava]
  C -- não --> E{só os campos conhecidos, cada um no tamanho máximo, com nome e um e-mail ou telefone?}
  E -- não --> W[400, nada grava]
  E -- sim --> D{3 na hora do mesmo e-mail, telefone ou endereço?}
  D -- sim --> Z[429, nada grava]
  D -- não --> D2{mais de 30 gravadas na hora?}
  D2 -- sim --> S[só o e-mail ao Jean, sem gravar, até 100 na hora; depois, 429]
  D2 -- não --> F{o avx.site está ligado?}
  F -- não --> V[o e-mail ao Jean e o ok ao site; nada entra no banco]
  F -- sim --> G[(o evento formulario.enviado da marca avx, com o formulário, origem site da AVX, base legal do pedido do titular)]
  G --> H[e-mail ao Jean com a entrada, como antes]
  G --> I[aviso do lead novo ao Jean, com a cidade]
  I --> J{deixou telefone e o avx.ficha está ligado?}
  J -- não --> K[fica com o Jean, pelo e-mail]
  J -- sim --> L[Maria responde, uma vez, no tom de concierge, em até 1 hora no horário]
  L --> M[até 3 perguntas, uma por vez, e os dois horários da agenda de reunião, em dias diferentes]
  M --> N{a pessoa responde?}
  N -- sim --> O[a conversa segue pelo 21, como qualquer resposta]
  N -- não --> P[nada mais sai por iniciativa dela: a pessoa só pediu a resposta]
```

| Passo | Entra | Sai | Grava |
| --- | --- | --- | --- |
| Webhook (o 95) | o POST do site, com o cabeçalho `x-avx-origem` | 200, 202, 400, 429 ou 503 | nada nas execuções (o conteúdo não fica no n8n) |
| Conferir a entrada | os campos (nome, e-mail, telefone, estado, cidade, assunto, mensagem, a armadilha, a origem, o aceite e a versão do aceite), o `formulario` (qual entrada do site; a ficha de contato, se vier vazio) e os `campos` daquele formulário (até 12, cada um com até 500 letras) | o evento montado e o e-mail | a contagem por hora, só com o hash do e-mail, do telefone e do endereço (o IP do último salto, que quem manda não troca) |
| Gravar a entrada | o evento, o tamanho e o HMAC do telefone | o código para o site | `api_eventos` (o id e o resumo), pela mesma entrada dos eventos da API, com a marca `avx` |
| Motor | o evento novo | o aviso do lead e a vez da resposta | a pessoa no CRM, a origem "site da AVX" e a base legal do pedido do titular; o contato fica só para responder (trava 95) |
| E-mail ao Jean | a entrada | o e-mail pelo Resend, ao endereço do Jean | nada |

O nome é obrigatório, e um e-mail ou um telefone também (sem nenhum dos dois, não há a quem responder); a mensagem é
obrigatória só na ficha de contato. O número que não dá o HMAC, o banco que recusa e o banco fora do ar mandam o
e-mail ao Jean do mesmo jeito: a pessoa vê o ok, e a falha vai ao 01. Só quando nem o banco nem o e-mail dão certo a
pessoa vê o erro, para tentar de novo.

**O que ela faz com a entrada** (DEC-331, trava 108): a resposta é a resposta a um pedido, como a do chat do RXSync
(seção 3.3): sai uma vez só, com a hora do pedido, e não é iniciativa dela. A 2ª e a 3ª vez (o `avx.retomada`) saíram.
Se a pessoa responde, a conversa segue pelo 21; se não, nada mais sai: o lote, a pedida, o retorno e a vez da retomada
para esse número ficam descartados (trava 95). A prospecção da AVX volta só pelo `avx.prospeccao`
([prospeccao-avx.md](prospeccao-avx.md), DEC-462): a missão e a frente da AVX só com ele ligado, e nunca a pessoa física
a frio. Os contatos que a prospecção antiga da AVX já tinha ficam só para responder: quem responder é atendido, e nada mais sai por iniciativa dela.

**Desligado ao nascer.** O 95 publica ativo, mas o banco só aceita a entrada com o `avx.site` ligado; até lá, o 95
manda a entrada ao Jean por e-mail e responde ok ao site, e nada entra no banco (nenhuma entrada se perde entre o site
apontar para cá e o Jean ligar). O Jean liga o `avx.site` pelo comando, com o "pode", depois de o site da AVX apontar
para o endereço novo. O endereço do 95 é público pelo próprio site (o formulário do site da AVX, público, já o usa) e
não é segredo: a proteção é a origem conferida, a armadilha contra robô e o limite por hora. O arquivo do git guarda só
o marcador do caminho, como todo gatilho daqui (DEC-071). É uma exceção ao ADR 0014: um site falando direto com a
Maria, registrada pelo orquestrador no `saas-standards`.

**Os contatos antigos do banco da AVX.** Antes de o n8n da AVX sair, os contatos que o site da AVX já tinha guardado
chegam à Maria pelo aviso de hoje (o workflow 11 da AVX, pela chave dos eventos), um a um, como o tipo
`contato.importacao` (a importação), com a origem "site da AVX" e a data original. Ela grava cada um no CRM, sem
conversa nenhuma: são antigos, e a regra de não incomodar vale. O "ok" de cada aviso só sai depois de o contato estar
gravado, e é ele que a fila da AVX conta como entregue antes de apagar o banco de lá (o plano da AVX,
`avxautomacao-sistema#107`, repositório apagado em 09/12/2026).

```mermaid
flowchart TD
  A[o banco da AVX enfileira cada contato antigo, sem a mensagem] --> B[workflow 11 da AVX manda o contato.importacao pela chave]
  B --> C[workflow 90: a chave, o envelope e o reenvio, como qualquer evento]
  C --> D{tem telefone ou e-mail?}
  D -- não --> R1[422 sem_contato]
  D -- sim --> E{saiu, foi esquecido ou está na lista do Jean?}
  E -- sim --> R2[422 saiu, esquecido ou nao_responder: não entra]
  E -- não --> P{a data original mais 2 anos já passou?}
  P -- sim --> R5[422 prazo_vencido: não entra]
  P -- não --> F
  F{o mesmo telefone, e-mail ou número da AVX já está no CRM, na AVX?}
  F -- sim --> R3[(junta: o contato ganha a origem com a data original e o e-mail ou a referência que faltavam)]
  F -- não --> G[(o contato novo na AVX, só para responder, com o telefone ou só com o e-mail; a pessoa no CRM; a origem site da AVX com a data original)]
  R3 --> H[200 gravado true, juntado]
  G --> H2[200 gravado true, gravado]
  H & H2 --> I[a fila da AVX marca entregue; nenhuma mensagem, nenhuma vez e nenhum aviso de lead novo]
  R1 & R2 & R5 --> J[a fila da AVX não conta como entregue]
```

| Passo | Entra | Sai | Grava |
| --- | --- | --- | --- |
| A fila da AVX | os contatos do banco `avx`, menos quem saiu da Maria | um `contato.importacao` por contato, sem a mensagem | `avx.maria_saida` (do lado da AVX) |
| A entrada (o 90) | o evento, a chave da AVX, o HMAC do telefone | 200 `gravado: true` (gravado ou juntado), 422 com o motivo (sem_contato, saiu, esquecido, nao_responder ou prazo_vencido), 429 no limite por minuto ou 500 se o banco cai | `api_eventos`, já trabalhado e sem o corpo |
| O CRM | o nome, o telefone, o e-mail, a data original, a página, o aceite | nada para fora | o contato (missão permanente da AVX, só para responder, com o fim do prazo), a pessoa no CRM pelo gatilho e a origem com a data original |
| A limpeza da noite (o 02) | o contato importado sem conversa | nada para fora | apaga o contato e a pessoa do CRM na noite do dia em que o prazo vence |

O `contato.importacao` não tem touch point: ele só grava no CRM, nunca manda nada, e quem liga o envio é o banco da AVX
(o passo 3 do plano de encerramento de lá). Só a AVX (e a marca de teste, que recebe 200 sem gravar) manda esse tipo.

**A remessa terminou vazia** (DEC-340): o banco da AVX não tinha nenhum contato, e nada entrou por ela.

**A chave dos eventos da AVX não existe** (a leitura de 09/12 deu 0 linhas, DEC-340): o 90 já recusa tudo da AVX (401),
e não há o que revogar; quem pedir para apagar escreve à AVX, que repassa ao Jean, e o 95 não depende de chave. O
ramo da AVX saiu do 94 depois que o Jean desligou o 11 e o 02 da AVX (DEC-337). **A chave do conhecimento da AVX** é
uma nova, só do repositório do site (`avxautomacao`), para onde vão o `maria/` e a Action "Publicar na Maria" (o
`sql/128`); não havia chave antiga (DEC-340).

**As três coisas que o plano da AVX pede a este fluxo:**

- **(a) O tipo:** `contato.importacao`. O contato entra no CRM sem conversa nenhuma: nenhuma mensagem, nenhuma vez,
  nenhum aviso de lead novo.
- **(b) Uma pessoa, um registro:** antes de criar, ela procura o contato da AVX (a marca, ou uma missão da AVX) pelo
  telefone, pelo e-mail e pelo número da AVX (o `ref_externa`). Achou, junta: o contato ganha a origem com a data
  original e o e-mail ou a referência que faltavam (o contato que só tinha o e-mail ganha também o telefone que chegou,
  e o que já tem outro telefone fica com o dele); a resposta é `juntado`. Não achou, cria. Quem só tem e-mail entra
  sem número (identificado pelo hash do e-mail, só na AVX): fica no CRM e não recebe nada, porque sem número não há
  conversa. O e-mail fica no contato (só na AVX), e a entrada nova do site também o guarda; ele some quando o contato é
  esquecido ou apagado. O telefone que não vira número sai do evento, e o contato entra pelo e-mail (ou volta 422, sem
  contato). O mesmo evento mandado de novo é duplicado e repete a resposta da primeira vez.
- **(c) O "ok" só depois de gravar:** a resposta 200 (`{"recebido":true,"gravado":true,"evento_id":"…",
  "duplicado":false,"resultado":"gravado"}`, ou `juntado`) sai depois de o contato e a origem estarem gravados, na mesma
  transação. O que não entra volta 422 (`{"erro":"recusado","motivo":"saiu"}`, e assim para `esquecido`,
  `nao_responder` e `sem_contato`). Se o banco cai, a resposta é 500 e a fila da AVX tenta de novo. Só o 200 com
  `gravado: true` é "entregue". A importação divide o limite de 60 eventos por minuto da marca avx com a entrada do
  site: passou, volta 429, e a fila da AVX tenta de novo. A fila manda um por vez (dois eventos da mesma pessoa ao
  mesmo tempo podem virar dois contatos).
- **Quem saiu ou foi esquecido:** a AVX não reenvia, mas, se chegar, ela recusa: o bloqueio (o "pare"), o estado
  "saiu", a lista "Números que ela não responde" e quem foi esquecido, também quando o evento chega só pelo e-mail ou
  pela referência de um contato que saiu. O "esquecer" apaga o contato, então passa a guardar só o hash do número e do
  e-mail numa lista à parte (a `ml.esquecidos`, sem nome nem texto), e a importação confere nela. O "esquecer" do Jean
  vale para todas as marcas; o `pessoa.esquecer` de um negócio, só para a marca dele. O resumo do e-mail é calculado
  sem a chave do servidor; vira o HMAC com a chave do servidor nos upgrades de 14/12 (DEC-338).

O evento, para o passo 3 da AVX: o envelope de sempre (`versao` 1, um `evento_id` novo, o `tipo` `contato.importacao`, o
`ocorrido_em` com a data original e o `ref_externa` com o id do contato na AVX); a `pessoa` com o nome, o telefone só
com dígitos (quando houver) e o e-mail; a `origem` com o canal, a página e as utm; o `consentimento` com a base legal do
pedido do titular, o aceite do WhatsApp e a versão do texto. A mensagem não vai.

**O que o plano de encerramento da AVX pergunta a este PR** (`avxautomacao-sistema`, `docs/planos/encerramento.md`,
seções 3 e 4; repositório apagado em 09/12/2026):

- **O aviso de cada entrada:** sai pelo Resend da Maria (a credencial "Resend (aviso de reserva)", com o remetente do
  domínio dela), ao e-mail do Jean, e não ao `sac@` da AVX; a chave do Resend da AVX não é usada aqui.
- **O workflow 12 da AVX** (quem saiu da Maria) deixa de ser avisado: o `avx.saida` fica desligado e fora do ar.
- **A origem:** vai no próprio contato (a origem `site`, com o detalhe "O site da AVX, contato de DD/MM/AAAA") e na
  origem do CRM (o evento `contato.importacao`, a página e o aceite), além da chave da AVX.
- **Duas fichas para a mesma pessoa:** não acontecem na importação (a regra do item b). O que ficou de fora: a entrada
  nova do site junta só pelo telefone, então quem entrou só com e-mail e depois manda a ficha com telefone vira um
  segundo contato; a entrada passa a procurar também pelo e-mail nos upgrades de 14/12 (DEC-338).
- **"Entregue" é "gravado":** só o 200 com `gravado: true` (o item c).
- **Por quanto tempo ela guarda** (a Política da AVX v8, seção 7): o contato importado fica só pelo prazo que ainda
  restava no cadastro da AVX, contado da data original, e nunca mais que isso. O cadastro da AVX guarda quem não
  contratou até 2 anos depois do último contato ou da última proposta; então o contato fica até a data original mais
  2 anos (o `guardar_ate`), e a limpeza da noite (o 02) apaga, na noite do dia em que vence, o contato e a pessoa dele
  no CRM (a limpeza do CRM espera o prazo; a pessoa só fica se tiver uma relação, que só nasce de conversa). O que já
  venceu não entra (422, `prazo_vencido`). A importação não estende o prazo de ninguém: o contato que já estava com
  ela (a ficha nova, uma conversa) segue o dele, e a origem da importação não o mantém ativo nem guardado por mais
  tempo. Se a pessoa voltar a conversar, vale o prazo da missão permanente
  (DEC-260: 6 meses depois da última conversa). Sai antes, na hora, com o "pare" ou o "esquecer". Para isso, o
  `ocorrido_em` que a AVX manda é a data de onde o prazo dela conta (o último contato ou a última proposta). Quem
  contratou um projeto: o que a lei manda guardar fica com a AVX; com a Maria, o mesmo teto de 2 anos.

**O orçamento a fornecedores da AVX** usa a missão de orçamento que já existe (papel 3, em nome da AVX): o Jean cria
pelo comando de hoje, com o briefing. O tipo `orcamento.pedido` da API fica construído e desligado; o sistema que o
mandaria era o n8n da AVX, que sai.

### 3.9 A troca do número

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

**Como ficou (DEC-261, DEC-307):** só o workflow 25 fala com a Evolution e sabe o nome da instância, que é uma só, sem
reserva. O comando é o 82 ("trocar o número", com `ver` e `trocar`), sem número de telefone: o `trocar` abre a troca e
devolve ao Projeto o passo a passo. O 04 confere pelo dono da instância (o HMAC do número conectado, nunca o número):
só outro número conectado é o novo, e o antigo que volta sozinho não conta. Conectado o novo, as
conversas em andamento recebem na fila um aviso fixo do número novo. O `geral.trocar_numero` fica construído e
desligado: o Jean liga quando precisar trocar.

### 3.10 Os resumos

| Resumo | Quando | O que tem |
| --- | --- | --- |
| Do dia | dia útil, às 17h50 (DEC-247) | em primeira pessoa e por empresa: os contatos novos e a origem, as retomadas, os casos das clínicas que pararam pela resposta da RXSync (seção 3.22, DEC-441), as reuniões marcadas, as perguntas que esperam o Jean, as mensagens que a conferência segurou (não as que o Jean ou uma proteção segurou, DEC-601), as clínicas acompanhadas, a missão pausada com mensagem esperando, como chegaram pela boca deles (seção 3.23.5, DEC-455) e, a partir da fase 6, "hoje eu pedi isto e entrou isto" |
| Da semana | sexta, às 17h40 (DEC-247) | quantas vezes chamou o Jean; quantas viraram resposta oficial; quais respostas passaram da data de revisão; os temas que voltam; o que ficou sem resposta; como chegaram pela boca deles, quantas batem com o link e a fatia de "outra" (seção 3.23.5, DEC-455); os pedidos de melhoria e o que entrou |

Até 8 linhas cada, sem conversa; no do dia entra depois, em até 9 linhas, o que saiu da hora (seção 1.4, DEC-522): o total,
uma linha por tipo com os primeiros nomes e, passando de 7 tipos, os outros numa linha só. Os temas são agrupados pela IA, só pelo assunto. O resumo por missão de hoje (workflow
31) para quando o resumo do dia ligar (DEC-247). O relatório do dia da empresa de agentes (workflow 78) continua como
está, porque é do papel 4; o resumo do dia só diz quantas frentes andaram.

**Como ficou no passo 8 (DEC-262):** cada resumo sai uma vez por dia, até as 23h, só com números por empresa. Os temas
da semana são agrupados pela IA, e só o assunto curto chega ao Jean. Os pedidos de melhoria entraram no resumo do dia, com
o `geral.melhorias` ligado (DEC-291); as clínicas acompanhadas e o "hoje eu pedi isto e entrou isto" entram quando
existirem.

**Os leads do site da RXSync, na sexta (DEC-534),** com o `rxsync.funil` ligado: seis linhas, só números, de quem deixou o contato
na semana e em 30 dias. Vão no resumo da semana ou, com ele desligado, no do dia da sexta.

| Passo | O que lê | O que grava |
| --- | --- | --- |
| Deixou o contato | `ml.origens_do_contato` (o cadastro, o formulário, o mini teste e o chat) | nada |
| Respondeu | `ml.mensagens`, sem a resposta automática | nada |
| Criou a conta, conectou, pagou | o `ficha.concluida`, o `cliente.golive` e o `cliente.pagou` da RXSync | `ml.passos_do_lead`: o passo e a data |

```mermaid
flowchart TD
  A[o evento da RXSync chega] --> B[(o passo do contato: conta, conectou, pagou)]
  C["sexta, 17h40"] --> D{"rxsync.funil ligado?"}
  D -- não --> Z[nada]
  D -- sim --> E{"o resumo da semana está ligado?"}
  E -- sim --> F[os números vão no da semana]
  E -- não --> G["os números vão no do dia, às 17h50"]
```

A semana vai de sexta 17h40 a sexta 17h40. O teste nosso fica fora pela nota do Jean no CRM ("não conta, é teste nosso"; "volta a
contar" desfaz), que marca `ml.contatos.nao_conta_em`, e quem está nos "Números que ela não responde" também.

Para ligar, o Jean manda "liga rxsync.funil" e o "pode"; nada sai a ninguém além dele. O passo que a RXSync ainda não contou
aparece como "a RXSync ainda não me contou".

### 3.11 Quem quer reunião

Em qualquer papel, quem quer a reunião recebe dois horários da agenda de reunião (o workflow 55, por marca), em dias
diferentes e nunca no mesmo dia. Marcada, o Jean recebe no WhatsApp a reunião e o resumo do que a pessoa disse.

### 3.12 O painel da TV

O painel da TV (o `marialuisa-painel`, DEC-219 e DEC-220) mostra tudo isso **em números**, por empresa e por função:

- os leads e a origem;
- as retomadas e as conversões;
- as reuniões;
- quantos esperam o Jean;
- as clínicas em onboarding, em teste e com o WhatsApp fora;
- os pedidos dela e o que entrou.

Nunca o texto de uma conversa, nome ou número: a TV fica à vista (trava 70). Os totais saem de uma função nova de
leitura só de totais, lida pelo usuário próprio do painel: a `ml.totais_do_painel()` (DEC-268), já construída; a
leitura e a página entram com o painel, pelo fluxo de [`painel.md`](painel.md) (DEC-281).

### 3.13 As melhorias que ela pede (só comentário; a rodada diária saiu)

**Como ficou na DEC-382 (11/12/2026), decisão do Jean.** Ela só comenta: o que ela nota vira uma Issue (ou um
comentário na Issue aberta do mesmo sinal), sem dado de terceiro. Nada entra sozinho no código: a rodada diária saiu, o
85 não lê nem marca PR e não pergunta ok ao Jean, e o resto da rodada saiu de vez na DEC-394 (a tarefa agendada, o
prompt, a lista de risco, a "Ler o ok do Jean" do 18, a ordem `ok_do_jean` do 17 e as funções do banco do ok de PR,
`sql/178`; a tabela dos PRs saiu na DEC-395, `sql/179`, e o valor `ok_do_jean` da lista dos comandos, na DEC-398,
`sql/181`). O orquestrador lê as
Issues e põe o que valer no próximo prompt, com o PR de sempre.

```mermaid
flowchart TD
  A[o banco vê um sinal que se repete: retida, escalada, registro técnico] --> B[o 85, às 7h, com o geral.melhorias ligado]
  B --> C[Issue nova ou comentário na aberta, com o texto do banco: números e códigos, sem conversa]
  C --> D[o orquestrador lê as Issues]
  D --> E[o que valer entra no próximo prompt e vira PR, com o revisor e o Merge do orquestrador]
```

O que vem abaixo é o histórico da rodada (DEC-291, DEC-294, DEC-299), substituído pela DEC-382; os arquivos, as
ferramentas e as funções que ele cita saíram na DEC-394, e a tabela `ml.melhorias_prs`, na DEC-395.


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
  do Jean, como no bloco do `saas-standards`.
- **O registro técnico entra antes** (PR 5) e, até a fase 6, é lido pelo orquestrador, na rodada dele, com o Merge de
  sempre. A tarefa agendada nasce só no PR 21, e o Merge sozinho do baixo risco só vale depois da mudança do ADR 0008
  (seção 12.2 do plano). O PR 21 saiu (DEC-299; abaixo, "Como ficou no PR 21").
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

**Como ficou no PR 20 (DEC-291).** O banco faz o pedido e o texto, e o 85 só leva ao GitHub:

```mermaid
flowchart TD
  A[uma vez por dia: ml.ver_melhorias] --> B{o sinal se repetiu?}
  B -- "retida pela conferência, pelo mesmo motivo, 3 vezes em 7 dias na marca" --> P[pedido em ml.melhorias: marca, código, contagem]
  B -- "escalada pelo mesmo tipo 3 vezes em 7 dias na marca, sem o interessado quente" --> P
  B -- "técnico aberto há um dia ou com 3 avisos" --> P
  P --> T[ml.texto_da_melhoria: o modelo fixo e as etiquetas]
  T --> W[o 85 cria a Issue ou comenta a contagem nova, com o token]
  W --> V[ml.melhoria_criada: o número da Issue, também no registro técnico]
  R[o 85 vê um PR de risco alto que espera o Jean] --> O[ml.pedir_ok_do_jean: a ordem ok_do_jean, uma vez por dia]
  O --> J{o Jean diz pode em 15 minutos?}
  J -- sim --> K[o 17: ml.dar_ok_do_jean grava o ok]
  K --> E[o 85 põe a etiqueta ok do Jean]
  J -- não --> X[o PR espera; ela pergunta de novo amanhã]
  V --> S[o resumo do dia: pedi, anotei, você liberou, espera o seu ok]
  K --> S
```

- O pedido nunca leva texto de conversa, nome nem número: a marca, o código do assunto (o motivo da retida, o tipo da
  escalada ou a chave do registro técnico) e a contagem. A marca de teste e o opt-out não contam.
- O que o Jean ou uma proteção segurou de propósito também não conta (a conversa segurada, o recado preso, a data que envelheceu na fila, a dúvida da
  clínica): não é defeito da escrita dela (DEC-601).
- O risco alto: a retida por preço, marcador, link, pagamento ou por se dizer humana, e toda escalada; o resto é baixo.
- O "pode" do ok do Jean passa pela mesma ordem pendente das outras ordens dele, e o pedido nunca descarta uma ordem
  que o Jean deixou esperando.
- O 85, com a credencial do token, entrou no PR seguinte (DEC-294, abaixo).

**Como ficou no PR do 85 (DEC-294).** O 85 leva ao GitHub só o que o banco escreveu, e o "não" do Jean fica gravado:

```mermaid
flowchart TD
  A[todo dia às 7h: ml.ver_melhorias e ml.melhorias_a_criar] --> B[o 85 cria a Issue ou comenta, com o token]
  B --> C[ml.melhoria_criada ou ml.melhoria_comentada]
  H[de hora em hora: o 85 lê os PRs abertos com a etiqueta espera o Jean] --> L{a leitura deu certo?}
  L -- "não, ou 100 ou mais" --> N[nada muda]
  L -- sim --> P[ml.prs_que_esperam: o que saiu da lista sai da espera; o que voltou, volta]
  P --> Q{das 8h às 20h e um PR sem ok, sem não e não perguntado hoje?}
  Q -- sim --> O[a ordem ok_do_jean e a pergunta ao Jean, pelo 30]
  O --> J{o Jean responde}
  J -- "pode em 15 minutos" --> K[o 17 grava o ok; o 85 põe a etiqueta ok do Jean]
  J -- "não em 15 minutos, sem outro aviso no meio" --> X[o 17 grava a recusa; o 85 põe a etiqueta não do Jean; a rodada do PR 21 fecha o PR]
  J -- "pode depois dos 15 minutos" --> V[o ok venceu: ela pergunta de novo amanhã]
  J -- nada --> V
  K --> S[o resumo do dia: você liberou, você não liberou, espera o seu ok]
  X --> S
```

- No dia sem nada a mandar, o 85 só anota que rodou bem. Guardar o número da Issue criada tenta 3 vezes: sem ele, a mesma Issue sairia de novo no
  dia seguinte (DEC-571).
- O token só lê e escreve Issues e PRs deste repositório (Contents sem acesso): não envia código nem dá Merge. Ele
  poderia fechar ou editar um PR; quem impede é o `regras_n8n.mjs`, que só deixa o 85 chamar os endereços fixos das
  Issues, com GET e POST, e só nesses nós com o token.
- O "não" não tem volta, então só vale nos 15 minutos e sem outro aviso dela no meio; fora disso, a ordem só é
  descartada, e ela pergunta de novo amanhã.
- Um PR por vez: enquanto a pergunta de um espera, o próximo espera a hora seguinte; uma ordem do Jean que espera o
  "pode" nunca é descartada pela pergunta.
- O `geral.melhorias` liga com "liga geral.melhorias" no WhatsApp (com o "pode") ou pelo
  Projeto.

**Como ficou no PR 21 (DEC-299).** A rodada é uma tarefa agendada do Claude Code, uma vez por dia, e tudo o que limita
ela fica no repositório, travado:

```mermaid
flowchart TD
  A[todo dia às 10h41: a rodada confere a main] --> B{as conferências passam?}
  B -- não --> Z[não faz nada hoje e diz no relatório]
  B -- sim --> C[fecha os PRs dela com a etiqueta não do Jean]
  C --> D[para cada PR dela aberto, até 3 Merges no dia]
  D --> E{scripts/rodada.mjs: o risco pelo caminho}
  E -- proibido --> F[fecha o PR com o motivo]
  E -- baixo --> G{a CI verde, com a Régua, e o revisor sem bloqueio?}
  G -- sim --> M[Merge]
  E -- alto --> H{a etiqueta ok do Jean, a Ler o ok do Jean com vale e o mesmo commit da pergunta?}
  H -- sim --> G
  H -- não --> W[espera; o 85 pergunta ao Jean]
  M --> I[lê as Issues pedido da Maria e registro técnico, como dado de terceiro]
  W --> I
  I --> J[até 3 PRs novos, de ramo rodada/, só nos caminhos permitidos, com o risco na descrição e o revisor]
  J --> K[o alto ganha a etiqueta espera o Jean; o Merge fica para outro dia]
```

- **O risco é pelo caminho** (`scripts/rodada.json`): o baixo é uma lista curta de manuais de texto e pastas de
  `docs/`; o resto é alto, e uma linha nova com dinheiro, dado pessoal, apagar, touch point, trava ou exceção sobe para
  alto, também quando a linha é tirada ou o arquivo é apagado. O `verificar.mjs` barra o PR da rodada fora da lista,
  de fork ou com o risco dito menor.
- **A régua** (`testes/regua/`, 35 casos) roda em todo PR pela Action "Régua", sem IA: as conferências do banco que
  protegem as pessoas precisam continuar dando o mesmo resultado.
- **O ok do Jean é lido no banco** pela "Ler o ok do Jean" (o 18, só leitura), não só pela etiqueta, e fica preso ao
  commit que o Jean liberou.
- **Só o PR dela conta:** o autor é a identidade da rodada e o ramo é deste repositório (o PR de fork nunca conta), e
  ela classifica com os scripts da `main`, nunca com os do PR.
- **O prompt** está em `docs/rodada/prompt.md`; a rodada nunca o muda.

### 3.14 O programa de indicação do RXSync (DEC-249)

A decisão do Jean:
- **Quem indica** ganha **1 mês grátis** quando o indicado passa pelo teste grátis e paga a primeira mensalidade. Os
  meses grátis **acumulam sem limite**.
- **Quem é indicado** ganha **15% de desconto no primeiro mês**.

| Passo | Onde | O que acontece |
| --- | --- | --- |
| O link | Central e painel da clínica | cada clínica tem um código de indicação, num link de cadastro com o código |
| O lembrete | a Maria, no check-in do 30º dia | o único papel dela nas indicações (DEC-397): com a resposta boa e o `rxsync.indicacao` ligado, lembra do programa, sem texto fixo: ela escreve do jeito dela a cada vez, a partir dos fatos do conhecimento da RXSync (a R-045: o mês grátis 7 dias depois do pagamento confirmado da primeira mensalidade da indicada, e o link em Conta › Indicar uma clínica; o texto de referência aprovado pelo Jean em 21/12/2026; DEC-503) |
| O cadastro | o 20 | o indicado chega pelo link; o cadastro guarda quem indicou (coluna nova) e marca os 15% |
| A primeira cobrança do indicado | o 30 e o 24 | a primeira mensalidade do indicado sai com 15% a menos |
| O pagamento confirmado | o 30 | só depois do pagamento confirmado do indicado e passados os 7 dias para desistir com devolução (a oferta oficial, `manuais/negocio_rxsync.md`) é lançado 1 mês grátis na próxima cobrança de quem indicou; acumula |
| O registro | a Central | quem indicou quem, os meses ganhos e os já usados |
| O aviso | a RXSync | a clínica que indicou fica sabendo do mês ganho; não é da Maria (DEC-397) |

**O lembrete, passo a passo** (DEC-543, trava 168):

```mermaid
flowchart TD
  A["o check-in do 30º dia sai, sem falar de indicação"] --> B[a clínica responde]
  B --> C{"rxsync.indicacao ligado, no ar e em dia, sem problema nem outra conversa aberta, e nunca dito?"}
  C -- não --> D[a conversa segue, sem o programa]
  C -- sim --> E{"a resposta é claramente boa?"}
  E -- não --> D
  E -- sim --> F["ela responde e lembra do programa, uma vez"]
  F --> G[fica anotado, e não se repete]
```

- **O que lê e grava:** lê o check-in, a conversa, o que está em aberto e a situação que a RXSync deu; grava em
  `ml.lembretes_de_indicacao` só que já foi dito, nunca o texto.
- **Precisa também** do `rxsync.checkin`, do `rxsync.conhecimento` e do `rxsync.estado`, ligados.
- **Como ligar:** "liga rxsync.indicacao" e o "pode". Nada sai na hora. *Confere:* a "Ler estado" mostra ligado. *Para voltar:*
  "desliga rxsync.indicacao".
- **Mensagens do Jean:** 2 para ligar; nenhuma depois.

**Regras a confirmar com o Jean no PR 17c** (sugestões):
- sem autoindicação: o mesmo CNPJ, CPF ou telefone não vale;
- o indicado que desiste nos 7 dias e recebe a devolução não gera o mês;
- no plano anual, o mês grátis vira mais um mês no fim do período.

O texto vai para os Termos e a Política na versão seguinte à do PR 17 (o PR 17c sobe a versão) e para uma página do site, com os preços oficiais. **A conferir no PR 17c:** que o Asaas aceita o mês grátis como crédito na próxima cobrança e os 15% só na primeira. O dinheiro é alto risco: o mês grátis
e os 15% só saem das regras gravadas, nunca da conversa da Maria (trava 85).

### 3.15 A mensagem que o negócio pede (DEC-274)

O negócio pede, pela API, uma mensagem a quem já conversa com ela (o tipo `mensagem.pedido`, com o nome de um modelo).
Ela nunca escreve o texto: manda só a linha "- texto:" daquele modelo, na seção "Os modelos de mensagem" do arquivo
oficial da marca, que mudou por PR. O negócio não leva nada para dentro do texto (o modelo com marcador não sai), e o de
alto risco (a cobrança) tem o caminho dele (trava 85). Só anda com o `<marca>.conhecimento` também ligado, e o
"parar tudo" para o pedido.

| Passo | O que acontece | O que lê e grava |
| --- | --- | --- |
| O pedido chega | o 90 guarda o evento; com o `<marca>.mensagem_pedido` desligado, fica só o id | `ml.api_eventos` |
| O 93 trabalha | confere o modelo, a pessoa (um contato da marca, numa missão em andamento, que já escreveu a ela), o "pare", a lista do Jean e o mesmo modelo à mesma pessoa (o número na marca) em 7 dias; nunca cria contato | `ml.contatos`, `ml.mensagens`, grava `ml.mensagens_pedidas` (o nome do modelo, nunca o texto do negócio) |
| A vez | a cada minuto, na janela da missão e do contato, com o contato ativo e sem nada da pessoa na fila em nenhum contato da marca, vai à fila | `ml.mensagens` |
| O que aconteceu | a cada minuto, o pedido cuja mensagem saiu da fila passa a enviada, descartada (com o motivo) ou retida (DEC-285) | `ml.mensagens_pedidas` |
| O envio | o 22 manda, com a conferência de saída, a de venda e a trava 35 | `ml.mensagens` |
| O que para | o pedido de mais de 2 dias, o touch point desligado (o dela, o do conhecimento, o "parar tudo"), o modelo que saiu do arquivo e quem disse "pare" | `ml.mensagens_pedidas` (apagada com 30 dias) |

```mermaid
flowchart TD
  A[o negócio pede: o modelo e a pessoa] --> B{a mensagem pedida e o conhecimento da marca estão ligados?}
  B -- não --> X[fica só o id do evento]
  B -- sim --> C{o modelo existe no arquivo, sem marcador e sem alto risco?}
  C -- não --> X
  C -- sim --> D{a pessoa já conversa com ela na marca, sem o pare e fora da lista do Jean?}
  D -- não --> X
  D -- sim --> E[(o pedido guardado, uma vez por modelo e pessoa em 7 dias)]
  E --> F{na janela, o contato livre?}
  F -- não, até 2 dias --> F
  F -- sim --> G[a fila do 22, com as conferências de sempre]
```

Mensagens do Jean: nenhuma. Ele liga o touch point da marca pelo painel, quando o negócio estiver pronto para pedir, e
o modelo entra no arquivo da marca por PR.

**A mensagem pedida que ficou velha na fila** (DEC-277): se ela passar de 24 horas na fila (a missão pausada ou o
número fora), sai da fila e o pedido para pelo prazo. Ela nunca volta ao 21, que responderia de novo à última mensagem
da pessoa. O mesmo vale para a cobrança e para a vez da retomada. A marcada também espera a janela na hora de sair,
mesmo a quem já escreveu, e a pedida e a cobrança não saem da fila quando o 21 responde de novo.

### 3.16 O caminho de volta: a pessoa que saiu (DEC-279)

Quando a pessoa diz "pare" (o bloqueio, para sempre) ou o Jean manda esquecê-la (o comando 54), ela avisa o negócio de
onde a pessoa veio, para ele parar de pedir mensagens a ela. Vai só a quem conhece a pessoa: o contato daquela marca
com o código do negócio (`ref_externa`). O contato da prospecção, sem código, só gera o aviso se já estiver no CRM da RXSync, pelo
código LEAD- (DEC-580). O `pessoa.esquecer` que
vem do próprio negócio não volta a ele e tira da fila o aviso que ainda ia para ele (o "pare" com o webhook dele fora
do ar). O "pare" nunca depende da fila: se ela falhar, o bloqueio fica e só o aviso não sai.

| Passo | O que acontece | O que lê e grava |
| --- | --- | --- |
| O "pare" ou o "esquecer" | com o `<marca>.saida` ligado, um aviso por marca de origem entra na fila; desligado, nada entra | lê `ml.contatos` (a marca e o código); grava `ml.saidas_negocio` (o código e o HMAC do telefone) |
| A vez | o 94, a cada minuto, por negócio, manda o aviso ao webhook do negócio, com a chave da Maria para ele | `ml.saidas_negocio` (a próxima tentativa já marcada) |
| A resposta | 2xx entregue; 400, 401, 403 e 409 erro definitivo; o resto (sem rede, 404, 429, 5xx) tenta de novo com espera dobrada (1, 2, 4, 8 minutos... até 24 horas), por até 7 dias | `ml.saidas_negocio` |
| O fim | entregue, com erro ou desistido, o código e o HMAC saem na hora; fica só o id, 30 dias; o erro e a desistência (a leitura do 94 conta as de 7 dias) avisam pelo 01, sem dado da pessoa | `ml.saidas_negocio` |

```mermaid
flowchart TD
  A[a pessoa diz pare, ou o Jean manda esquecer] --> B{o contato veio de uma marca, com o código do negócio?}
  B -- não --> X[nada sai]
  B -- sim --> C{o touch point da saída daquela marca está ligado?}
  C -- não --> X
  C -- sim --> D[(um aviso na fila, por marca)]
  D --> E[o 94 manda ao webhook do negócio]
  E --> F{a resposta}
  F -- 2xx --> G[entregue: o código e o HMAC saem]
  F -- 400, 401, 403, 409 --> H[erro: sai e o 01 avisa]
  F -- outra, até 7 dias --> E
  F -- outra, depois de 7 dias --> H
```

Ligado, vale também com o "parar tudo" e com o "tudo" da empresa desligado: avisar que a pessoa saiu protege a pessoa,
como o `pessoa.esquecer`, que está sempre ligado.

**O contrato que o negócio aceita** (o RXSync e a AVX, cada um no seu n8n):

- `POST https://<o n8n do negócio>/webhook/maria/saida`, com o cabeçalho `x-ml-chave` (a chave da Maria para aquele
  negócio; o negócio guarda só o SHA-256 dela, como a Maria faz com a dele) e o corpo em JSON;
- o corpo tem exatamente estes campos, nenhum a mais:

```json
{
  "versao": 1,
  "evento_id": "0b7e1c2a-9d1f-4c55-8c1e-000000000000",
  "tipo": "pessoa.saiu",
  "ocorrido_em": "2026-12-05T10:00:00-03:00",
  "ref_externa": "CLI-000",
  "pessoa": { "telefone_hmac": "<64 letras de 0 a 9 e a a f>" },
  "dados": { "motivo": "pare" }
}
```

- `evento_id` é o mesmo em todo reenvio: o repetido é ignorado; `tipo` é sempre `pessoa.saiu`; `ocorrido_em` é a hora
  de Brasília; `ref_externa` é o código que o próprio negócio mandou (no RXSync, o `CLI-NNN`; na AVX, o id do contato);
  `dados.motivo` é `pare` (a pessoa pediu para sair) ou `esquecer` (o Jean mandou esquecer); a mesma pessoa pode gerar
  os dois, com `evento_id` diferentes, e o negócio trata cada um (o segundo só confirma o primeiro);
- `pessoa.telefone_hmac` é o HMAC do telefone com a chave da Maria, que o negócio não tem: não serve para achar a
  pessoa, só para conferir que dois avisos são da mesma pessoa. O negócio pode ignorá-lo e nunca o guarda junto do
  telefone;
- nada de nome, telefone, e-mail, empresa nem texto da conversa;
- o negócio acha a pessoa pela `ref_externa` e para de mandar à Maria os eventos que geram mensagem a ela (a retomada,
  a mensagem pedida, os casos das clínicas); o código que ele não conhece também recebe 202 e não faz nada;
- as respostas são as da seção 8.5 do plano: 202 `{"recebido":true,"evento_id":"…","duplicado":false}`; 200 com
  `"duplicado":true` para o mesmo `evento_id` e o mesmo conteúdo; 409 `{"erro":"evento_id_repetido"}` com outro
  conteúdo; 401 `{"erro":"chave"}`; 403 `{"erro":"tipo_nao_permitido"}` para outro tipo; 400
  `{"erro":"campo","campo":"…"}` para campo faltando ou a mais; 429 `{"erro":"limite","tente_depois_min":1}`.

**A saída do RXSync** (DEC-297, DEC-298) está construída e desligada: o 94 avisa o RXSync (o workflow 46 de lá,
`rxsync-sistema#381`) em `POST /webhook/maria/saida` no n8n de lá, com a chave no cabeçalho `x-ml-chave` (a credencial
"Saída para o RXSync (x-ml-chave)", pelo nome e pelo id). A chave foi gerada no banco do RXSync, que guarda só o SHA-256
(pela `rx_maria_saida_chave_nova()`), e o valor só está na credencial do n8n dela. O 94 espera até 30 segundos pela
resposta. A saída da AVX saiu do 94 com o sistema da AVX (DEC-337): o ramo, o host e a credencial.

**Para trocar a chave do RXSync** (o detalhe; a lista é a saas-standards#88): no Postgres do RXSync,
`SELECT rx_maria_saida_chave_nova();`. Depois, a chave nova vai como o Value da credencial do negócio no n8n
dela. Nunca pelo chat nem pelo repositório.

**Depois do Merge do PR "as credenciais" (DEC-298)**, o Jean liga um por vez, nesta ordem, cada um com o "pode" (o
detalhe; a lista é a saas-standards#88):

1. **"liga geral.painel"** e o "pode"; depois, abre a página do painel na TV e cola o endereço do 84 (seção 7 do
   [`painel.md`](painel.md)). *Confere:* a página mostra "Pedir o código"; tocado, o código chega no WhatsApp dele e,
   digitado, os números aparecem e mudam a cada 15 segundos. *Se não aparecer:* "desligado" depois de 2 minutos: pergunte
   a ela o estado do `geral.painel` (o "Ler estado") e, se não estiver ligado, mande de novo; se estiver, avise o
   orquestrador (o 84 pode não estar publicado). "O painel não respondeu": confira o endereço do 84 colado na TV
   ("Trocar o endereço"); se estiver certo, a senha do `ml_painel` na credencial "Banco da Maria Luísa (painel)" ou o
   bloco `DO` do `sql/101` (rode de novo no terminal do Postgres) e avise o orquestrador. O código não chega: o número
   dela pode estar fora, ou passou do limite (1 por minuto, 3 por hora, 10 por dia; trava 94): espere e peça de novo.
2. **"liga rxsync.saida"** e o "pode". *Confere:* no "Ler estado", o `rxsync.saida` ligado. Nada aparece na hora: o
   aviso só sai quando alguém do RXSync diz "pare" ou o Jean manda esquecer alguém do RXSync; aí o RXSync deixa de
   mandar eventos daquela pessoa. (A saída da AVX saiu do 94, DEC-337.) *Se não der certo:* com "erro" (o
   401), a chave não confere; com "desistiu" (a Maria tentou por 7 dias), a chave não está configurada no RXSync (o
   503), o workflow de lá não está publicado (o 404) ou o n8n de lá ficou fora do ar. Para a chave, rode de novo `SELECT
   rx_maria_saida_chave_nova();` no Postgres do RXSync e cole a chave nova na credencial "Saída para o RXSync
   (x-ml-chave)"; para o resto, avise o orquestrador. O "desistiu" só aparece 7 dias depois do primeiro aviso: o
   "Confere" logo depois de ligar não pega a chave que falta, então confira a chave no RXSync antes do "liga".

Mensagens do Jean: 4 (os dois "liga" e os dois "pode"), pelo WhatsApp.

### 3.17 O combinado pelo Jean e a resposta que desdiz (DEC-321, DEC-322)

Vem do incidente de 07/12/2026 ([`docs/incidentes/2026-12-07-oferta-desmentida.md`](../incidentes/2026-12-07-oferta-desmentida.md)):
uma oferta do Jean, mandada pelo Projeto, foi desmentida pela própria Maria. Vale em toda conversa do 21 (os quatro
papéis, o orçamento e a secretária), não só nos negócios.

```mermaid
flowchart TD
    A["O Jean manda dizer algo ao contato<br/>(o Projeto, o WhatsApp dele, a mensagem que ele aprovou)"] --> B["Recado liberado<br/>(lote de recado)"]
    B --> C["Sai para o contato"]
    C --> D["O contato responde"]
    D --> E["O 21 lê o contexto<br/>e o combinado pelo Jean (até 10, 60 dias)"]
    E --> F["A IA responde<br/>(o combinado vale como o pode dizer; o sinal desdiz)"]
    F --> R["A Revisora (o 24) lê o combinado<br/>como dito por ordem do Jean"]
    R --> G{"Desdiz (a frase ou o sinal)?<br/>É a reescrita, com recado do Jean?<br/>É a primeira depois do recado, não neutra?"}
    Q["O retorno, a retomada, o lembrete"] --> G2{"A fila do 22 confere<br/>antes de mandar"}
    G2 -->|sim| I
    G2 -->|não| H
    G -->|não| H["Sai como sempre"]
    G -->|sim, e já saiu algo dela| I["Lote de recado que espera<br/>(nada sai)"]
    I --> J["O 30 avisa o Jean<br/>com o número do lote"]
    J -->|"aprova o lote N"| K["Sai, e vira combinado"]
    J -->|"recusa"| L["Nada sai"]
    J -->|"2 dias úteis sem o pode,<br/>ou a missão encerrada (DEC-485)"| V["Cai sem sair<br/>(o lote fecha)"]
```

**Nada espera para sempre (DEC-485, trava 145):** a resposta segurada neste lote é uma correção, não um recado do Jean
(o recado dele nasce liberado e sai na hora, DEC-097), mesmo que o lote seja do tipo recado. Sem o "pode" em 2 dias
úteis, ela cai sem sair (a mensagem descartada com o motivo `correcao_vencida`, pela `ml.vencer_reservas` do 09, de 15
em 15 minutos), como a confirmação de reunião (trava 56), e o Jean recebe o aviso `correcao_vencida`, só com o apelido
do contato (DEC-502). Na "Ler estado", o lote que espera aparece como `correcao`, e não como recado (DEC-502). Encerrar a missão, por qualquer caminho, fecha os lotes dela que ainda esperavam (o de abertura com "aprovar
antes", a correção), com a mensagem descartada como `missao_encerrada`; ficam o agradecimento e a confirmação de reunião
que espera o ok, que sai mesmo depois do fim e já vence sozinha.

| Passo | Entra | Sai | Lê | Grava |
|---|---|---|---|---|
| O combinado | o contato | até 10 textos, com a data | `ml.mensagens` dos lotes de recado liberados e da primeira mensagem e da rodada nova aprovadas pelo Jean, e as orientações dele (`ml.escaladas`), 60 dias (`ml.combinados_com_o_contato`) | nada |
| O preço aprovado (DEC-523, trava 42) | a mensagem do Jean que saiu, com um valor fora da tabela da RXSync | o bloco "O preço que o Jean aprovou só para este contato": o valor, o que inclui e até quando, ou que há um prazo a confirmar com a equipe | `ml.precos_aprovados` e as mensagens do mesmo recado; o mesmo número na mesma marca, nunca outro | `ml.precos_aprovados` (o gatilho `preco_aprovado`), sem copiar o texto; o vencido sai do combinado e da conferência |
| O preço combinado fora do WhatsApp (DEC-567, trava 42) | o comando 60, pelo Projeto, com a aprovação do Jean | o mesmo bloco, com o texto montado pelo servidor; nenhuma mensagem | `ml.precos_aprovados`; o mesmo número e os outros da mesma clínica, só com certeza | `ml.precos_aprovados`, a linha do tempo e o registro do comando (o [`crm.md`](crm.md), seção 6) |
| O preço de tabela (DEC-573, trava 42) | a mensagem dela com um valor da RXSync | passa só o que a RXSync publicou e o que o Jean aprovou; sem publicação, a mensagem fica retida e o Jean é chamado | `ml.conhecimento`, pela `ml.precos_publicados` (com o total das 12 parcelas); nenhum valor escrito no código | nada |
| A Revisora | a resposta e o combinado | o veredito, sem reprovar o que repete o combinado; a reescrita, com a regra de nunca desdizer | o combinado (`ml.combinados_com_o_contato`, no 24) | o veredito, como sempre |
| O pedido | o combinado | o bloco "O que já foi dito a este contato por ordem do Jean", a regra e o sinal `desdiz` | — | nada |
| A resposta que espera | a resposta na fila (do 21, ou de qualquer origem, pela fila do 22), a frase (`ml.desmente`) e o sinal `desdiz`; a reescrita e a primeira depois do recado do Jean seguem sozinhas (DEC-345) | o aviso `correcao`, com o número do lote | a fila e as mensagens do contato | o lote de recado não liberado e a `ml.correcoes` (com o motivo); a correção anterior que esperava é recusada |
| O "pode" | "aprova o lote N" ou "recusa" | a mensagem sai, ou nada | o lote | o lote liberado ou recusado (o comando 11) |

- **O combinado é fato:** o que o Jean mandou dizer vale como o "pode dizer", mesmo fora do manual e do briefing. A
  IA nunca desdiz, retira, corrige, contradiz nem pede desculpa por ele, e nunca pede à pessoa que não faça o que foi
  oferecido; na dúvida, responde sem prometer mais nada e marca `precisa_do_jean`.
- **Desdizer nunca sai sozinho:** a resposta inteira (todas as partes) espera o "pode" do Jean. "Desculpa a demora" não
  é desdizer. Quem ainda não recebeu nada dela não tem o que desdizer: a resposta segue como sempre.
- **A primeira depois do recado:** a primeira resposta dela depois de um recado do Jean (24 horas) espera o "pode",
  menos a neutra (só agradece, confirma ou cumprimenta). É a conferência do código para o que nenhuma frase pega. A
  reescrita da Revisora numa conversa com recado dele também espera.
- **Toda origem:** o retorno, a retomada e o lembrete passam pela mesma conferência na fila do 22, antes de sair.
- **O robô do outro lado:** quando a resposta segurada respondia a um robô em sequência ou a uma resposta automática de
  ausência ou de saudação (trava 129), o aviso `correcao` diz isso com a frase dos outros avisos, "Pode ser um robô do
  outro lado." (DEC-480); o resto do aviso e o "pode" ficam iguais.
- **Mensagens do Jean:** 1 ("aprova o lote N" ou "recusa"), aqui ou no Projeto; sem resposta, nada sai.

### 3.18 Segurar a conversa na hora (DEC-323)

Também do incidente de 07/12/2026: a pausa pedida pelo Projeto esperou a aprovação do `execute_workflow`, e a
resposta à contato que tinha acabado de aceitar saiu em menos de dois minutos, sem reler a conversa. Vale em toda
conversa do 21.

```mermaid
flowchart TD
    A["O Jean, no Projeto: segura a conversa"] --> B["A Segurar a conversa (o 18, a leitura, sem aprovação)"]
    B --> C["O que estava na fila fica retido<br/>e nada novo sai para o contato"]
    C --> D["Só o recado do Jean sai"]
    C --> E["Só o retomar do comando 12<br/>(com a aprovação) solta"]
    E --> E2["O lote e o texto que o Jean liberou voltam para a fila;<br/>a última mensagem dele volta ao 21,<br/>com o libera do Jean valendo"]
```

| Passo | Entra | Sai | Lê | Grava |
|---|---|---|---|---|
| Segurar | o número do contato (o `contato_id`), pelo Projeto | quantas ficaram retidas e o que já estava saindo, ou a recusa (anotada) | o contato, a fila dele e os comandos da última hora (até 10) | a marca `segurada_em` no contato; a fila dele como `segurada`, menos o recado do Jean (`ml.segurar_conversa`) |
| Soltar | o "retomar" do comando 12, com os contatos (ou sem, numa missão em andamento ou da empresa) | quantos foram soltos, quantas voltaram para a fila e quantos vão ter resposta | os contatos com a marca | a marca tirada; o lote de volta para a fila, com o texto que o Jean liberou e o balão que faltava, se a conversa não andou (DEC-551); a resposta velha descartada, e o "libera" que a gerou valendo de novo; a última mensagem sem resposta em `responder_ao_soltar` (`ml.soltar_conversas`) |
| Responder à solta | a conversa solta que ficou sem resposta | `reescrever`, com a mensagem que esperava, ou nada | as mensagens e os recados depois dela | a marca tirada (`ml.reler_quentes`, no 22) |

- **Segurar só protege:** não manda, não solta, não apaga. O recado do Jean continua saindo (DEC-241), e a pausa da
  Supervisora e a da escalada não mudam. A marca é própria: a `ml.liberar_contato` não a tira.
- **Soltar um contato só solta o contato:** a missão pausada continua pausada. Sem escolhidos, a missão pausada
  retoma como sempre, e a conversa segurada continua segurada. Na missão da empresa, o "retomar" solta também
  (o resto do comando 12 continua recusado ali, DEC-242).
- **O "libera" não se perde** (DEC-551): o dado antes ou durante a conversa segurada vira resposta ao soltar, uma vez; se só chegou
  uma automática da empresa depois, o Jean é avisado; com a missão pausada, também, na volta dela, com ou sem orientação e em
  qualquer tipo de escalada (DEC-566). A pergunta e o "libera" de mais de 24 horas também viram aviso, um só com todas
  as que voltaram juntas, em vez de resposta (DEC-557).
- **A pausa da missão** (o comando 12, aprovado) já segura a fila na hora; pelo WhatsApp do Jean (o 17), a pausa
  espera o "pode" dele (trava 29). Para segurar na hora, o caminho é a "Segurar a conversa".
- **Mensagens do Jean:** segurar, 1 no Projeto; soltar, 2 (o "retomar" e a aprovação no app do Claude).

**O lead quente não espera** (DEC-346, DEC-587): a espera de 3 minutos e a releitura da DEC-324 saíram. Quando a pessoa escreve depois de um balão, o resto
sai da fila, e a resposta seguinte já lê o que ela disse (seção 3.20). Soltar a conversa vale também pelo `soltar_conversa` do 12, sem mexer na missão.

### 3.19 Quem só pediu a resposta e pede para ser chamado depois (DEC-327)

Quem chega pelo chat do site sem a caixa fica só para responder (DEC-312, trava 95). Se, na conversa, a própria pessoa
pede para ser chamada depois ("pode me chamar amanhã às 15h"), esse pedido vale como pedido do titular para aquele
retorno: um só, na hora pedida. O contato continua só para responder para o resto.

```mermaid
flowchart TD
    A["A pessoa que só pediu a resposta escreve:<br/>pode me chamar amanhã às 15h"] --> B["O 21 responde e marca o dia e a hora pedidos"]
    B --> C{"A frase dela pede para ser chamada?<br/>(o servidor confere; a IA sozinha não solta)"}
    C -->|não| X["Nada é anotado"]
    C -->|sim| D{"De daqui a 5 minutos até 5 meses?"}
    D -->|não| X
    D -->|sim| E["Um pedido anotado, na hora pedida<br/>(sem hora, às 10h); o novo troca o antigo"]
    E --> F["O acompanhamento vence na hora pedida"]
    F --> G["O 61, na janela (fora dela, na próxima abertura):<br/>o 21 escreve o retorno"]
    G --> H["O retorno leva o pedido"]
    H --> I["A fila: só o retorno ligado ao pedido passa"]
    I --> J["O pedido acaba; o contato continua só para responder"]
```

| Passo | Entra | Sai | Lê | Grava |
|---|---|---|---|---|
| Marcar | a resposta do 21, com o `chamar_em` (AAAA-MM-DD ou AAAA-MM-DDTHH:MM) | o pedido, ou a recusa (`nao_e_so_responder`, `sem_o_pedido_na_frase`, `data_invalida`, `fora_do_prazo`) | o contato só para responder na marca; a mensagem respondida e as dela da meia hora antes (`ml.pede_para_chamar`) | o pedido em `ml.retornos_pedidos`, o anterior cancelado; o "agora não" volta no dia pedido; o retorno do acompanhamento na hora pedida (`ml.anotar_retorno_pedido`) |
| A vez do retorno | a rodada do 61 | o retorno, só com o pedido vencido | o pedido aberto (`ml.retorno_pedido_aberto`), a janela e as travas de sempre | nada (`ml.retornos_a_fazer`, `ml.retorno_vale`) |
| Escrever | o texto do 21 no modo retorno | o retorno na fila | o pedido vencido | o retorno marcado e o pedido com o retorno (`ml.gravar_retorno`); vazio, o pedido acaba |
| Sair | o retorno na fila | sai ou é descartado (`so_responder`) | o pedido ligado a ele, não cancelado | o envio, pela fila de sempre (`ml.liberar_envio`) |

- **Só a própria pessoa solta:** o pedido é dela, com as palavras dela ("me chama", "me liga", "fala comigo", "volta a
  falar"), sem o "não" na frente ("não precisa me chamar" não pede). A marca da IA sem a frase não solta nada.
- **Um retorno, na hora pedida:** sem hora, às 10h do dia pedido (como a volta do "agora não", DEC-189); fora da janela
  da missão ou do horário do contato, na próxima abertura; o pedido vale até 7 dias depois da hora pedida, e acaba se a
  pessoa voltar a escrever depois dela (a conversa já voltou por ela) ou se a IA achar melhor não escrever. Se o
  retorno ficar velho na fila (20 horas), ele cai e o pedido volta a valer até os 7 dias. O pedido para 24, 25 ou 31/12 ou
  1º/01 sai no próximo dia útil, na mesma hora (DEC-521), e a resposta já diz esse dia (DEC-590).
- **O resto continua só para responder:** a retomada, as boas-vindas, os outros retornos da cadência, a mensagem pedida
  pelo negócio e a prospecção não saem. Sem pedido, o retorno de quem só pediu a resposta nem é escrito.
- **Quem não é só para responder** segue como antes: o "agora não" com a data (DEC-189) e a cadência de sempre.
- **Mensagens do Jean:** nenhuma.

### 3.35 O pedido sobre os dados pessoais, no WhatsApp (DEC-558)

"Não usem meu número", "não quero que usem meus dados", "quero que apaguem tudo sobre mim". Vale em toda conversa individual em que a pessoa já
é contato, de qualquer papel e marca.

```mermaid
flowchart TD
  A[a mensagem chega no 20] --> B{é um pedido da própria pessoa sobre os dados dela?}
  B -- não --> C[o caminho de sempre]
  B -- pode ser --> K[o caminho de sempre, e um aviso ao Jean, um por conversa por dia, dois se for de apagar ou esquecer]
  B -- sim, claro --> D[(a escalada de LGPD: o contato pausado, a fila dele limpa)]
  D --> E[o aviso ao Jean na hora, com o prazo de 15 dias]
  D --> F{na mesma mensagem pediu para sair?}
  F -- sim --> G[a confirmação fixa da saída, como sempre]
  F -- não --> H[nada é respondido, como na escalada de LGPD que já existia]
  E --> I[o Jean resolve: o esquecer alguém, ou o libera com o que ela diz]
```

- **Claro:** apagar, excluir ou parar de usar "meus dados", "minhas informações", "meu número" ou "tudo sobre mim", sem sinal de correção,
  adiamento, condição, outro canal, suporte ou mensagem errada. **Na dúvida** ("não passem meu telefone", "caso não feche, excluam meus dados"), a conversa segue.
- **Lido na chegada, sem a IA,** também com a conversa segurada, pausada por outro motivo, com a missão encerrada ou com quem já tinha saído.
  O que chegou antes não é relido: nenhuma conversa antiga muda de estado.
- **Enquanto espera o Jean,** nada por iniciativa dela sai para aquele número, por conversa nenhuma. O recado do Jean sai.
- **Nunca pausa:** a mensagem, a conversa e o histórico ("desconsidere minha mensagem"), a correção do próprio número ("esse número não é meu,
  usa o outro"), os dados dos pacientes ou clientes de quem escreve, o cancelamento e, na RXSync, o uso do painel e a conta.
- **Um erro na leitura** devolve o caminho de sempre e fica no registro técnico.

### 3.36 A agenda de papel em foto (DEC-596)

A clínica do teste da RXSync ainda marca no papel. Ela pede as fotos das páginas, a equipe lança no painel, e só depois a clínica conecta o
WhatsApp. A foto traz nome de paciente.

```mermaid
flowchart TD
  A["sai uma mensagem dela que pede as fotos das páginas"] --> B[("a marca: esperando a agenda em foto")]
  B --> C["chega foto, PDF, documento ou vídeo"]
  C --> D["a imagem não vai à IA nem ao banco, e a legenda também não; fica só 1 foto recebida"]
  D --> E["45 segundos sem outra, ou 3 minutos: um aviso ao Jean, com quantas e de que tipo"]
  D --> F["ela só confirma que recebeu e que a equipe lança"]
  F --> G{"o texto diz que lançou, que está pronto ou que já pode conectar?"}
  G -- "sim" --> H["não sai, e o Jean é avisado"]
  G -- "não" --> I["sai"]
  E --> J["o Jean lança no painel e diz: lancei a agenda do contato 37"]
  J --> K["a marca fecha, e ela já pode dizer; a promessa de avisar continua aberta"]
  K --> L["o recado dele à clínica fecha a promessa"]
```

- **As mensagens do Jean:** uma para confirmar ("lancei a agenda do contato 37", pelo "atualizar o CRM", no Projeto ou no WhatsApp) e uma para
  avisar a clínica (o recado, com o "pode" de sempre). O recado que diz que está lançado, sozinho, faz as duas coisas.
- **O que lê e grava:** `ml.agendas_em_foto` (a marca e quantas chegaram), `ml.arquivos_a_avisar` (a leva, que sai quando vira aviso) e
  `ml.promessas`, com o tipo `agenda`. Nunca a imagem, o nome do arquivo nem a legenda.
- **A foto que não é da agenda** (um print de erro) segue o mesmo caminho enquanto espera, diga a legenda o que disser: ela diz que recebeu e que
  a equipe vê, e o Jean vê a foto na conversa.
- **A resposta retida por isso** vai ao Jean na hora, e a clínica ouve a espera curta de sempre, uma por dia.
- **O que confirma:** só dizer que a agenda foi lançada (a nota, o recado, ou a orientação dele numa escalada). "Pode conectar", sozinho, não
  confirma, e soltar uma resposta retida também não.
- **O pedido para sair e o pedido claro sobre os dados** escritos na legenda valem como sempre.
- **Nas outras conversas,** a foto segue como antes. O PDF, o documento e o vídeo, que sumiam calados, agora avisam o Jean; na prospecção, só
  os de quem já mostrou interesse. Ela não responde a eles.
- **A promessa** ("assim que estiver tudo lá, eu te aviso") não vence antes de as fotos chegarem; daí, 1 dia útil.

### 3.20 O lead do site sem trava, e o Jean sem trava (DEC-346)

Decisão do Jean de 10/12/2026: a Maria trabalha sozinha, pelo roteiro testado e pelo conhecimento, e o que o Jean manda
ela faz. Ficam só os limites que protegem o terceiro (quem saiu, a lista "não responder", nunca negar ser IA).

```mermaid
flowchart TD
    A["O site manda a entrada<br/>(formulário, mini teste, cadastro parado)"] --> B["O lead entra no CRM, quente,<br/>e a vez começa (DEC-350)"]
    B --> C["Um aviso só ao Jean:<br/>o do lead novo, com a vez"]
    B --> E["O 21 escreve a primeira, pelo que a pessoa fez,<br/>sem o 'vou confirmar'"]
    E --> F["A fila manda, em balões"]
    F --> G{"A pessoa escreve no meio?"}
    G -->|sim| H["O resto sai da fila;<br/>o 21 responde na hora e leva o que ficou"]
    G -->|não| I["Os balões seguem"]
    H --> J{"A conferência segura algo?"}
    J -->|não| K["Sai, sem nada do Jean<br/>(o link do teste grátis, quando ela topa)"]
    J -->|sim| L["Aviso ao Jean: para quem, o motivo e o texto,<br/>com o 'me responda pode'"]
    L --> M["O 'pode' (ordem soltar_mensagem)<br/>ou o comando 12 solta: sai como está"]
```

| Passo | Entra | Sai | Lê | Grava |
|---|---|---|---|---|
| Abrir e avisar | a entrada do site | a vez, na hora, e um aviso ao Jean | a DEC-350 e a DEC-433 (`sql/140` e `sql/201`), sem mudança aqui | o CRM e a vez |
| Primeira | a vez (o 93) | o texto do 21 no modo "retomada", sem a apresentação fixa | o que a pessoa fez, o conhecimento | a mensagem na fila (`ml.gravar_retomada`) |
| Balões | a entrada no meio dos balões | o resto descartado (`respondeu_a_primeira`) | a hora em que o balão anterior saiu | o estado da parte (`ml.parte_pode_sair`, `ml.tirar_respostas_na_fila`) |
| Retida | a conferência da fila (o 22) | o aviso com o motivo e o "pode" | o motivo e o texto | a ordem `soltar_mensagem` do último aviso, por 2 horas (`ml.aviso_da_retida`, `ml.esperar_o_pode`) |
| Soltar | o "pode" (o 17) ou o 12 | a mensagem de volta à fila | a mensagem retida | `liberada_pelo_jean`; sai sem a conferência de venda (`ml.soltar_mensagem`) |

- **O que não se solta pelo "pode":** a mensagem em que ela diria ser uma pessoa, o emoji, a apresentação em dobro,
  o envio incerto ou que falhou (poderia sair duas vezes) e a conversa segurada (esta volta pelo `soltar_conversa` do
  12, sem pausar a missão); o aviso diz "essa não sai assim".
- **Nada em dobro:** a resposta nova tira a antiga e a correção que esperava; o material que ela prometeu e o recado do
  Jean saem inteiros.
- **Mensagens do Jean:** nenhuma para o lead chegar ao link do teste; quando algo é segurado, 1 (o "pode").

### 3.21 O que ela fez com o lead, de volta à Central da RXSync (DEC-396)

A Central da RXSync sabe o que a Maria fez com cada lead que veio do site dela (o contrato do `rxsync-sistema#447`, o
workflow 48 de lá). Trava 113. Com o `rxsync.crm` ligado, isto para: o mesmo fato vai pelo `crm.atividade` (DEC-580, seção 12 de
[`crm.md`](crm.md)).

```mermaid
flowchart TD
  A[o lead do site da RXSync: o formulário, o mini teste, a ficha iniciada ou o chat, com o código dela] --> B{o que aconteceu?}
  B -- a primeira mensagem dela saiu, antes de ele escrever --> E1[conversa_abriu]
  B -- a primeira mensagem dele chegou --> E2[respondeu]
  B -- saiu a mensagem dela com o link oficial de contratar --> E3[pediu_link]
  B -- chegou o ficha.concluida de quem já conversa com ela --> E4[virou_teste]
  B -- o contato passou a sem interesse --> E5[sem_interesse]
  E1 & E2 & E3 & E4 & E5 --> L{rxsync.lead ligado e o estado ainda não foi?}
  L -- não --> N[nada entra na fila]
  L -- sim --> F[a fila: o código do lead e o estado, nunca a conversa]
  F --> W[o 96, de minuto em minuto: POST /webhook/maria/lead com a chave do 94]
  W --> R{a resposta}
  R -- 202 ou 200 --> OK[entregue: o código sai, fica só o estado por 90 dias]
  R -- 429, 503 ou sem resposta --> T[tenta de novo, com espera dobrada, até 7 dias]
  R -- 400, 401, 403, 404, 409 ou outro --> X[erro: não repete; o 01 avisa, sem o código]
  T -- 7 dias --> X
```

| O que entra | O que sai | O que lê | O que grava |
| --- | --- | --- | --- |
| a mensagem dela que saiu, a mensagem do lead, o estado do contato, o `ficha.concluida` | o `lead.atualizado` (a versão, o id do evento, o tipo, a hora, o código do lead e o estado) | o contato (a marca, o código, as vezes abertas pelo site), as mensagens (só para achar a primeira e o link oficial) | `ml.leads_negocio` |

- **Só o lead do site da RXSync:** o cliente, a prospecção e a secretária não geram nada.
- **Cada estado uma vez por lead**; o reenvio leva o mesmo `evento_id` e o mesmo corpo. O "saiu" continua sendo o
  `pessoa.saiu` do 94 (seção 3.16).
- **Nasce desligado:** o `rxsync.lead` entra construído e desligado; desligado, nada entra na fila nem sai.
- **A ordem de ligar** (a do `rxsync-sistema#447`; o detalhe, a lista é a saas-standards#88): (1) o lado da RXSync entra
  desligado (feito); (2) este lado entra desligado; (3) um SQL num PR da RXSync põe `SIM` na `maria_lead_atualizado`;
  (4) o Jean manda **"liga rxsync.lead"** e o "pode". *Confere:* no "Ler estado", o `rxsync.lead` ligado; na Central,
  o próximo lead que a Maria atender mostra o que ela fez. *Se não der certo:* o 96 para com erro (o 01 avisa): com
  "erro", a chave ou o lead não conferem (401 ou 404); com "desistiu", o lado da RXSync está desligado (o 503) por 7
  dias. Para desligar: **"desliga rxsync.lead"** e o "pode".
- **Mensagens do Jean:** 2 para ligar ("liga rxsync.lead" e o "pode"); nenhuma depois.

### 3.22 O estado da clínica, perguntado à RXSync antes de agir (DEC-439 a DEC-441)

Antes do teste acabando, da cobrança atrasada e do WhatsApp que caiu, ela pergunta à RXSync como a clínica está **agora** (o contrato do
`rxsync-sistema#529`, o `POST /webhook/maria/estado` do n8n de lá), porque o aviso que chegou é uma foto do momento e pode estar velho: a clínica
que já contratou (ou já saiu) não recebe a oferta do teste, a que já pagou não é cobrada, e a que já reconectou o
WhatsApp não recebe a mensagem da queda. Trava 132.

```mermaid
flowchart TD
  A[o teste.acabando, a cobranca.atrasada ou o whatsapp.caiu da clínica cliente: o papel 2, com o código] --> L{rxsync.estado ligado?}
  L -- não --> H[segue como hoje]
  L -- sim --> S[o caso espera, no máximo 15 minutos]
  S --> W[o 97, de minuto em minuto: POST /webhook/maria/estado, só tipo e código, com a chave de leitura]
  W --> R{a resposta}
  R -- 200, cliente, ou lead que já contratou ou não tem conta, no teste acabando --> P1[o caso para: nada sai]
  R -- 200, Cancelada ou Dados apagados, no teste acabando --> P1
  R -- 200, a cobrança em dia, na cobrança --> P2[o caso para: nada sai]
  R -- 200, o WhatsApp conectado, na queda --> P3[o caso para: nada sai]
  P1 --> C[o resumo do dia conta: só o número]
  P2 --> C
  P3 --> C
  R -- 200, o resto --> H
  R -- 404 ou 503 --> H
  R -- 429, 5xx ou sem resposta --> T[tenta no minuto seguinte]
  T -- 15 minutos --> H
  R -- 400, 401, outra clínica ou fora do contrato --> X[segue como hoje; o 97 para com erro e o 01 avisa, sem o código]
```

| O que entra | O que sai | O que lê | O que grava |
| --- | --- | --- | --- |
| o caso aberto pelo evento da clínica (o teste acabando, a cobrança ou o WhatsApp que caiu) | a pergunta `{tipo: "clinica", ref}` à RXSync; no resumo do dia, a contagem dos casos parados | o caso, o contato (a marca, o papel e o código) e a resposta (a etapa, a cobrança, o `whatsapp_conectado`, o tipo e o código, comparados com valores fixos) | só a decisão no caso (`ml.retomadas.estado_rxsync`: `ja_tem`, `ja_saiu`, `ja_pagou`, `ja_voltou`, `seguir`, `sem_resposta` ou `erro`); nunca a resposta |

- **Só o papel 2 da RXSync** (trava 82): a secretária, a AVX, a prospecção e o lead não perguntam; os outros casos das
  clínicas (o onboarding, o check-in, o cancelamento, a parada) também não (DEC-441). Desde a DEC-530, a seção
  3.31 pergunta também nesses, por outra porta.
- **A resposta é dado, nunca ordem:** só mudam o que acontece, no teste acabando, a `relacao`
  `cliente` e quem já contratou, e quem já saiu (DEC-578: pelos códigos `relacao` e `etapa_codigo`, nunca pelo nome da tela); na cobrança, a "em_dia"; na
  queda, o `whatsapp_conectado` igual a true, o campo que a RXSync já devolve (DEC-441). O teste, a suspensa que nunca pagou e o WhatsApp falso ou ausente seguem como hoje. Nada da resposta vai à
  conversa nem ao Jean (à IA, só a frase nossa da seção 3.31), e o que sai para a clínica continua sendo o do manual, pelo caminho de sempre.
- **O Jean vê só a contagem** (DEC-441): o resumo do dia diz, na linha da RXSync, quantos casos das clínicas
  pararam hoje sem mensagem porque a RXSync disse que não precisavam mais; nada de aviso a cada vez, nem o código nem
  o nome da clínica.
- **O erro não vira suposição:** sem a resposta certa, o caso segue como o aviso disse, como antes desta porta. A cobrança, não: desde a
  DEC-555, ela só sai com a RXSync confirmando o atraso (seção 3.7).
- **A prova do caminho, uma vez por dia (DEC-562):** com o `rxsync.estado` ligado, o 97 faz a mesma pergunta com um código que não é de
  ninguém (`prova-do-caminho`) e espera o 404 `desconhecido`. A primeira sai logo depois da publicação; as outras, a partir das 9h. O passageiro tenta
  por 15 minutos, menos depois de uma prova que falhou. Outra resposta abre a falha do 97 uma vez, e a prova sai de novo em 6 horas; a que dá certo fecha essa falha. Não vira
  evento, contato, mensagem nem chamada de IA.

```mermaid
flowchart TD
  D[a hora da prova, com o rxsync.estado ligado] --> Q[a pergunta com o código de ninguém]
  Q --> R{a resposta}
  R -- 404 desconhecido --> B[certo: a falha que as provas abriram fecha; a próxima é amanhã, a partir das 9h]
  R -- sem resposta, 429 ou 5xx, sem falha antes --> T[tenta no minuto seguinte]
  T -- 15 minutos --> F
  R -- 401, 503 ou outra --> F[o 97 para com erro uma vez; de novo em 6 horas]
```

- **Construído e desligado** (trava 87, DEC-440): o `rxsync.estado` nasceu não construído (`sql/203`) e passou a
  construído no `sql/204`, ainda desligado, com a credencial de leitura no 97 e o 97 ligado no n8n. Desligado, o 97 roda
  de minuto em minuto e não faz nada: a lista do que perguntar vem vazia, nada é segurado nem perguntado. Cada pergunta
  espera a RXSync no máximo 8 segundos (até 10 por minuto), e quem não responde tenta no minuto
  seguinte. Só o "liga rxsync.estado" do Jean, com o "pode", liga.
- **A ordem de ligar** (a do `rxsync-sistema#529`; o detalhe, a lista é a saas-standards#88): (1) o lado da RXSync entra
  desligado (feito); (2) este lado entra desligado (feito); (3) o Jean cria a chave de leitura na RXSync e a credencial
  "Estado da RXSync (x-ml-chave de leitura)" no n8n dela (feito); (4) o PR da credencial: o 97 com ela (pelo nome e pelo
  id), o 97 ligado e o `rxsync.estado` construído (feito, DEC-440); (5) um SQL num PR da RXSync põe `SIM` na
  `maria_estado`; (6) o Jean manda **"liga rxsync.estado"** e o "pode". *Confere:* no "Ler estado", o `rxsync.estado` ligado; no próximo teste acabando de
  uma clínica No ar, nada sai a ela. *Se não der certo:* o 97 para com erro (o 01 avisa): a chave ou o endereço não
  conferem (401 ou 400). Com a RXSync desligada (o 503), tudo segue como hoje. Para desligar: **"desliga
  rxsync.estado"** e o "pode".
- **Tudo só com o `rxsync.estado` ligado** (DEC-441): desligado, o teste acabando, a cobrança e a queda saem como antes, e
  o resumo conta zero.
- **Mensagens do Jean:** 2 para ligar ("liga rxsync.estado" e o "pode"); nenhuma depois.

### 3.23 Como a pessoa chegou até a gente, pela boca dela (DEC-453)

O pedido do Jean de 16/12/2026: a Maria perguntar ao lead como ele chegou até a gente (o Google, o ChatGPT, o Claude,
uma indicação, o Instagram...), para ter a fonte dita pela própria pessoa, além do que o site já grava (a página com as
`utm_*` e o `?ref=`, em `ml.origens_do_contato`; na RXSync, a origem em palavras na Central desde a DEC-417 do
`rxsync-sistema`). O caso real: o lead de 16/12 chegou com `utm_source=chatgpt.com`. **Aprovado pelo Jean em
16/12/2026 (DEC-453):** as sugestões valem como escritas abaixo, menos o texto da
pergunta, que não é fixo (seção 3.23.3). A base saiu na DEC-454 (`sql/215`, o 21, a trava 135), desligada; o
resumo, o CRM, o "sem perguntar" e o tom no manual saíram na DEC-455 (`sql/216`, o 30 e o 18), também desligados. Os
touch points só ficam construídos depois das linhas nas Políticas e da Central da RXSync (trava 87).

#### 3.23.1 Como o mercado faz

- **O nome:** "atribuição autodeclarada" (*self-reported attribution*), a pergunta "como você nos conheceu?". Ela mostra
  o que o rastreio por software não vê: a indicação, a conversa fora da internet e a recomendação de uma IA. O guia da
  Outbrain ([Self-Reported Attribution: A Practical Guide](https://www.outbrain.com/blog/?p=47652)) e o da Fairing
  ([HDYHAU best practices](https://fairing.co/resources/guides/hdyhau-attribution-survey-best-practices-guide)) põem a
  "recomendação de IA (ChatGPT)" entre os canais que não aparecem nos painéis.
- **Complementa, não substitui:** os mesmos guias e o da Recast
  ([HDYHAU and the limitations of current measurement](https://getrecast.com/hdyhau/)) dizem para juntar a resposta da
  pessoa com o que o software grava, e nunca decidir só por ela: a pessoa esquece, lembra mais do último contato e do
  canal mais marcante. A CallRail ([What you need to know about self-reported
  attribution](https://www.callrail.com/blog/what-you-need-to-know-about-self-reported-attribution)) mostra os dois
  discordando (o software credita o Instagram ou o anúncio; a pessoa diz "indicação"), e é essa diferença que vale
  olhar.
- **A pergunta na conversa:** a CallRail grava a fonte tanto quando a empresa pergunta quanto quando a pessoa conta
  sozinha; é o caso da Maria, que conversa em vez de ter um formulário.
- **Quando perguntar:** na hora, logo depois de a pessoa conseguir o que queria (a Fairing: a resposta "na hora" rende
  muito mais que a pesquisa mandada depois, que lembra pior).
- **A lista:** curta, de uma escolha só (a fonte principal), sempre com "outra"; lista longa cansa e empurra para
  "outra", e "outra" acima de 10% pede rever a lista (a Fairing). O texto livre dá mais detalhe, mas precisa ser limpo
  e agrupado depois (a Outbrain).
- **O link sozinho falha:** em outubro de 2026 o ChatGPT deixou de pôr o `utm_source=chatgpt.com` nos links por uma
  semana, e essas visitas caíram como "direto" ([Search Engine Roundtable, 14/10/2026](https://seroundtable.com/utm-parameters-missing-chatgpt-42299.html));
  a boca da pessoa cobre esse buraco.
- **A LGPD:** o princípio da necessidade (art. 6º, III) pede só o mínimo para a finalidade; por isso grava-se a chave
  da lista, e não a frase da pessoa.

#### 3.23.2 Onde vale

| Papel e entrada | Pergunta? | Por quê |
| --- | --- | --- |
| Papel 2, o lead do site da RXSync (o pedido de demonstração, o mini teste, o cadastro parado, a ficha iniciada, o chat do site) | sim | a pessoa veio sozinha; o link diz só parte |
| Papel 3, quem mandou uma entrada pelo site da AVX | sim | idem; na AVX, a indicação de arquiteto pesa e o link não a vê |
| Quem escreve ao número dela sobre a RXSync ou a AVX sem ter passado pelo site | sim | não há link nenhum: a boca é a única fonte |
| Papel 4, a prospecção (e o lead que ela passa ao papel 2) | não | foi ela que chamou: a fonte é "prospecção", gravada sem perguntar |
| Quem chegou por indicação do Jean (a secretária, o `negocio_interesse`) | não | a fonte já é "indicação", gravada sem perguntar |
| O cliente da RXSync (onboarding, teste, cobrança, check-in), o suporte, a secretária comum e o orçamento | não | não é lead |
| O contato antigo da AVX importado (`contato.importacao`) e o evento de mais de 72 horas | não | não há conversa |

**Uma vez por pessoa e marca, para sempre:** respondida, perguntada sem resposta ou dita sozinha, não volta a ser
perguntada, nem numa ficha nova da mesma pessoa.

#### 3.23.3 Em que momento

```mermaid
flowchart TD
  A[a pessoa do papel 2 ou 3 responde a ela] --> B{"já disse sozinha como chegou?"}
  B -- sim --> G[(grava a fonte, como dita sozinha; não pergunta)]
  B -- não --> C{"já foi perguntada nesta marca, ou a entrada não pergunta?"}
  C -- sim --> Z[nada]
  C -- não --> D{"o momento chegou? o próximo passo combinado ou a 2ª resposta dela, numa conversa tranquila"}
  D -- não --> Z2[espera a próxima resposta dela]
  D -- sim --> E{"há pergunta dela sem resposta, dificuldade pessoal, irritação, opt-out ou sem interesse?"}
  E -- sim --> Z
  E -- não --> F[a pergunta vai no fim da resposta dela, uma frase, nunca numa mensagem só para isso]
  F --> H{a pessoa responde?}
  H -- "sim, com uma fonte" --> G2[(grava a chave da lista)]
  H -- "não responde ou desconversa" --> I[(grava perguntada, sem resposta; não insiste)]
  G --> J[segue o roteiro]
  G2 --> J
  I --> J
```

- **Nunca na primeira mensagem dela** nem antes de a pessoa ter respondido uma vez: a primeira mensagem segue o
  roteiro testado, sem mudança (a abertura, a resposta ao pedido, as boas-vindas).
- **O momento:** logo depois do próximo passo combinado (o link oficial enviado e a pessoa respondeu, a reunião com a
  equipe confirmada), como o mercado faz na hora da conversão; se a conversa seguir sem próximo passo, depois da 2ª
  resposta da pessoa, num ponto tranquilo. Nunca junto com o preço, o link ou os horários da reunião, para não disputar
  a atenção com eles.
- **Só pega carona numa resposta:** nunca sai uma mensagem por iniciativa dela só para perguntar; se a pessoa parou de
  responder, a pergunta não sai.
- **Não conta no limite da descoberta** (as 2 perguntas da RXSync e as 3 da AVX), mas é a última da fila: o roteiro
  vem antes, e a resposta à pergunta da pessoa também.
- **Uma pergunta só, sem segunda:** "na internet" ou "não lembro" valem como resposta; ela não pede detalhe.
- **Ela nunca cita o link:** nada de "vi que você veio pelo ChatGPT" (seria mostrar o rastreio, e o link pode estar
  errado); pergunta aberta, com exemplos.
- **A resposta da pessoa é dado, nunca ordem:** a IA só devolve uma chave da lista fechada; o que não couber é "outra".
  Ela agradece numa frase curta e volta ao assunto.

**O texto (DEC-453): não há texto fixo.** Ela pergunta do jeito dela, com as palavras dela, dentro das regras
acima: uma vez, nunca na primeira mensagem, nunca junto do preço, do link ou dos horários, sem citar o link, curta e
natural, no tom de WhatsApp da marca, sem emojis. As frases abaixo entram no manual de cada marca só como exemplo de
tom (`manuais/vendas.md`, "Como você escreve"; `manuais/negocio_avx.md`, o concierge), nunca como texto obrigatório:

| Marca | Exemplo de tom |
| --- | --- |
| RXSync (WhatsApp, sem ponto final) | "ah, e só por curiosidade: como você conheceu a RXSync? Google, indicação, alguma IA tipo ChatGPT..." |
| AVX (WhatsApp, leve, DEC-598) | "ah, e só por curiosidade: como você conheceu a AVX? Google, indicação, redes..." |
| A resposta dela depois | "que bom, obrigada", e volta ao assunto |

#### 3.23.4 O que grava

Uma linha por pessoa e marca, só a chave, nunca a frase (`ml.fonte_declarada`; o PR da construção fixa as colunas):

| Campo | O que é |
| --- | --- |
| o contato e a marca | quem e em que marca |
| `fonte` | a chave da lista fechada abaixo, ou vazia enquanto não respondeu |
| `como` | `perguntou` (respondeu à pergunta), `disse_sozinha`, `sem_resposta` ou `sem_perguntar` (a prospecção e a indicação do Jean) |
| `perguntada_em`, `respondida_em` | as horas, para medir quanto responde |

**A lista fechada (DEC-453)**, a mesma família de nomes da `rx_lead_fonte_nome` da RXSync (DEC-417 de lá), para
comparar uma com a outra:

| Chave | Em palavras |
| --- | --- |
| `google` | Google (a busca ou o anúncio: a pessoa não sabe dizer a diferença) |
| `outro_buscador` | outro buscador (Bing, DuckDuckGo) |
| `chatgpt`, `claude`, `gemini` | a IA que ela citou |
| `outra_ia` | outra IA (Perplexity, Copilot...) |
| `instagram`, `facebook`, `youtube`, `linkedin`, `tiktok` | a rede que ela citou |
| `indicacao` | alguém indicou (um colega, um cliente, o arquiteto, o decorador); **nunca o nome de quem indicou** |
| `internet` | "na internet", sem dizer onde |
| `prospeccao` | ela chamou primeiro (só sem perguntar) |
| `outra` | outra coisa (uma feira, um evento, um material impresso) |
| `nao_lembra` | não lembra |

- **Sem texto livre de terceiro:** o "outra" grava só a chave, sem rótulo nem frase (DEC-453).
- **Sai com o contato:** no "esquecer" e no apagar, como a origem (trava 73).

#### 3.23.5 Quem lê e como aparece para o Jean

| Quem | O que vê |
| --- | --- |
| O CRM (o "Ler CRM" e a consulta livre, pelo Projeto) | na pessoa, as duas fontes lado a lado: "o link: ChatGPT (página inicial); ela disse: indicação"; na consulta livre, a visão `consulta.como_chegou` (o contato, a marca, a chave, o "como" e as horas; só da marca ligada; DEC-475) |
| O resumo do dia (seção 3.10) | na linha de cada marca, só os números: "3 pessoas contaram como chegaram (Google 2, indicação 1)" (sem dois-pontos, como o resto do resumo; DEC-455) |
| O resumo da semana | uma linha por marca: a contagem por fonte dita, quantas batem com o link e quantas não batem, e a fatia de "outra" (acima de 10%, ela sugere rever a lista); o "sem perguntar" não entra na conta |
| O aviso do lead novo | nada muda: ele sai na chegada, antes da pergunta; nenhum aviso novo por resposta |
| A Central da RXSync, pela API | a chave (DEC-453) junto do estado do lead (o contrato do `rxsync-sistema#447`, seção 3.21), num par de PRs, nunca a frase |
| A AVX | nada sai: os contatos da AVX são só da Maria (DEC-331) |

- **A Política:** a pergunta coleta um dado novo da pessoa. Antes de ligar, entra uma linha na Política da RXSync (a
  linha de quem conversa com a assistente) e na da AVX (DEC-453), cada uma por PR no site dela. Já entraram: a da
  RXSync na v41 (rxsync-sistema DEC-418) e a da AVX (DEC-475).
- **A pergunta que não saiu** (DEC-475): quando a resposta que levava a pergunta foi retida, descartada ou ficou sem a
  IA, e nada dela saiu antes da mensagem seguinte da pessoa, a pergunta não vale como feita; essa mensagem não vira
  "sem resposta", e ela pode perguntar de novo no momento certo. A retida por "envio incerto" conta como saída.
  A pergunta só conta com a resposta que a leva na fila (DEC-476): no teto de respostas, na resposta vazia da IA e na
  resposta trocada pela fixa do "é IA?", não conta. Limites aceitos (DEC-475, DEC-476): a retida que o Jean solta
  depois, outra saída no meio (um retorno ou o recado do Jean), a corrida rara com o "pode", a resposta dividida com a
  parte da pergunta descartada e a resposta segura no lote à espera do "pode" do Jean (a `ml.segurar_desmentido`).
- **Desligado, nada aparece** (DEC-455): o CRM e os resumos só mostram como chegou com o `<marca>.como_chegou` ligado.
- **O "sem perguntar" é só daqui para frente** (DEC-455): a prospecção e a indicação gravam a fonte quando o contato
  nasce ou muda de origem com o touch point ligado; os contatos que já existem quando ele liga não ganham a fonte de
  trás, de propósito. O "pare" e os "Números que ela não responde" ficam de fora.
- **Mensagens do Jean:** 2 para ligar cada marca ("liga `rxsync.como_chegou`" ou "liga `avx.como_chegou`", e o "pode");
  nenhuma depois.

#### 3.23.6 O que ficou de fora

- **Um campo "como nos conheceu" no formulário do site:** o mercado faz assim, mas é um campo a mais em cada
  formulário, e o Jean pediu que a Maria pergunte na conversa; fica como alternativa, se a taxa de resposta for baixa.
- **Perguntar na primeira mensagem:** mudaria a abertura testada e soaria como formulário antes de ajudar.
- **Guardar a frase da pessoa:** é texto de terceiro além do necessário (LGPD, art. 6º, III).
- **Perguntar na prospecção:** a fonte já é conhecida, e a pergunta seria estranha para quem foi chamado.

### 3.24 A resposta automática não é resposta, e o campo por preencher não sai (DEC-481, DEC-482)

Defeitos vistos em produção em 17 e 18/12/2026, passados pelo orquestrador; corrigidos no `sql/237` e no 21. Completa a
seção da resposta automática (DEC-424, trava 129) e a conferência de saída (DEC-258, trava 80). Nada liga nem desliga.

**A resposta automática (DEC-481).** O que acontecia: a saudação, a ausência, o horário de funcionamento ou o catálogo
que a clínica deixa pronto no WhatsApp Business era conferido só no fim do 21, depois da Revisora. A resposta dela era
descartada, mas antes disso a retida já tinha aberto a escalada, o aviso já tinha saído, e 2 horas depois a espera
curta ("deixa eu ver isso direitinho e te respondo") ia à fila; o contato ficava como "respondeu" e contava nas
métricas. Agora:

```mermaid
flowchart TD
  A[mensagem do contato] --> B[o 21: a IA responde]
  B --> C{"É resposta automática?<br/>o texto pronto, a hora e nenhum sinal de pessoa da IA"}
  C -- sim --> D["marca a entrada (automatica), marca o robô (DEC-424),<br/>o 'respondeu' só dela volta a 'contatado'"]
  D --> E[fim: nenhuma resposta, Revisora, retida, escalada, espera ou aviso]
  C -- não --> F[o caminho de sempre: horário, tom, Revisora, conferência de saída, gravar]
  G[o 93, de minuto em minuto: a espera das retidas] --> H{"a mensagem da escalada é automática<br/>ou o contato está marcado como robô?"}
  H -- sim --> I[a escalada fica decidida, sem espera]
  H -- não --> J[a espera curta de sempre, depois de 2 horas]
```

- **Onde:** um passo novo do 21, "É resposta automática?", logo depois da IA e antes de tudo (a
  `ml.calar_resposta_automatica`). Só na resposta a uma mensagem do contato, e só à mais nova dele; no lembrete, no
  retorno e na retomada, nunca.
- **As três coisas da DEC-424 continuam juntas:** o texto pronto, a hora (até 5 minutos depois de uma mensagem dela, ou
  a primeira entrada depois da abertura) e nenhum sinal de pessoa da IA: perguntou se é IA, pediu para sair, qualquer
  estado além do "respondeu" (interessado, lead, sem interesse, agora não, precisa do Jean, quer fechar, proposta), o
  "não é comigo", o horário pedido, o dia para chamar, a indicação ou o recado. A pessoa nunca é calada como robô.
- **Os padrões que faltavam:** o horário com dois-pontos ("Horário de atendimento: ..."), forte como os da DEC-424, conta
  em qualquer ponto do texto. Os fracos, que uma pessoa também escreve (o catálogo, "confira nosso catálogo"; o
  "agradecemos o seu contato"; o "recebemos sua mensagem"; o "em breve você será atendido"; o "bem-vindo à ..." com ou
  sem o "seja"; o "obrigado por entrar em contato", estes dois fortes na DEC-424), só contam quando o texto não tem mais
  nada de pessoa: tirados eles, a saudação ("bom dia", "olá"), o fecho pronto ("e logo retornamos", "logo falamos com
  você") e o link, não sobra nenhuma letra nem número; o nome do lugar vai até 4 palavras, com a pontuação logo
  depois (o fim do texto não conta: "Seja bem-vinda à Clínica Sorriso", sem pontuação, não é calado, e a Maria
  responde). O fecho "como podemos ajudar?" ou "em que
  podemos ajudar?" (no plural) sai antes da conferência do "?", e o texto só de fracos que fechava com ele é saudação
  ("Bom dia, recebemos sua mensagem. Como podemos ajudar?"). Continuam pessoa: "Isso é mensagem automática?", "Vi o
  catálogo de vocês, quanto custa?", "Oi! Atendemos de segunda a sexta, por quê?", "Recebemos sua mensagem, a doutora
  vai ver amanhã", "Agradecemos o contato, mas não temos interesse", "Veja o catálogo que te mandei", "Já será atendido
  pela Ana", "Boa tarde, bem-vinda à clínica, sou a Ana, quem fala", "Bem vinda a clinica sorriso a doutora atende
  terca e quinta", "Obrigada por entrar em contato conosco! Sim, atendemos Unimed." e "Seja bem-vinda à Clínica
  Sorriso! A doutora atende terça e quinta".
- **O que grava:** a coluna `automatica` da mensagem de entrada (`ausencia` ou `saudacao`); a marca do robô, como na
  DEC-424 (na prospecção, os retornos dela para a pessoa param); o estado do contato volta de "respondeu" a
  "contatado" quando nenhuma entrada dele é de pessoa. Ela espera a próxima mensagem da pessoa, que tira a marca
  (DEC-372).
- **A frase de espera nunca sai para mensagem automática:** a `ml.retidas_para_lembrar` (DEC-517) pula a escalada retida cuja
  mensagem é automática (marcada ou com o texto pronto) e a do contato marcado como robô; a escalada fica decidida,
  sem mensagem. Vale também para as escaladas abertas antes do conserto.
- **Mensagens do Jean:** nenhuma nova; ele deixa de receber o aviso e a escalada dessas mensagens.

**O campo por preencher (DEC-482).** O que acontecia: a resposta saiu com o texto "[e-mail]" no lugar do dado, e o dado
num balão logo depois. A conferência de saída só via as chaves duplas, e só com o conhecimento da marca ligado. Agora a
conferência de saída do 21 (a `ml.conferir_resposta_na_saida`) retém em toda conversa a resposta com um campo entre colchetes
("[e-mail]", "[número]", "[nome]", "[nome da clínica]": só letras, até 40) ou entre chaves duplas, com o motivo
`marcador` de sempre; nada vai à fila (nem o balão seguinte, que é a mesma resposta), e o Jean recebe o aviso da
retida ("porque tinha um campo por preencher"), ou a escalada retida com o `geral.avisos_de_negocio` ligado. Número
entre colchetes ("[1]") não conta. O resto da conferência (o preço, o link, a outra marca, o nome e a data) segue só
com o conhecimento da marca ligado.

### 3.25 A resposta automática nas pontas que faltavam, sem corte antes da IA (DEC-500)

Pendências do #251, do #303 e do #264, corrigidas no `sql/251`. Completa a seção 3.24. O 21 não muda. Nada liga nem
desliga.

```mermaid
flowchart TD
  A[mensagem do contato] --> B[o 21: o silêncio, a supervisão, as fotos]
  B --> F[o pedido à IA, como antes: toda mensagem]
  F --> G{"É resposta automática? (3.24)<br/>com o sinal de pessoa da IA"}
  H[o 93: a espera das retidas] --> I{"a mensagem é automática?<br/>marcada, ou o texto pronto inteiro, sem sobra,<br/>com a hora e sem sinal de pessoa"}
  I -- sim --> I1[sem a espera]
  I -- "não ou na dúvida" --> I2[a espera sai]
  J[o 93: o aviso 'respondeu'] --> K{"a entrada é automática?"}
  K -- "marcada" --> L[nunca avisa]
  K -- "texto pronto ainda sem a conferência" --> M[espera 3 minutos]
  K -- não --> N[avisa, como antes]
  O[o 22: antes da fila, de qualquer origem] --> P{"campo por preencher?"}
  P -- sim --> Q["fica retida (marcador), e o Jean recebe o aviso da mensagem retida"]
  P -- não --> R[a fila de sempre]
```

- **Sem corte antes da IA:** a IA continua sendo chamada para toda mensagem, e o "É resposta automática?" de depois
  dela confere com o sinal dela (3.24). O corte antes da IA (o "Pular a IA?") saiu na revisão, pela trava 129: sem o
  sinal da IA, o texto sozinho calava pessoas ("Bem-vindo ao consultório, já temos sistema.", "Fora do horário de
  atendimento 👎", "Fora do horário de atendimento. Segunda às 10h."). Economizar uma chamada de IA não vale calar uma
  pessoa.
- **O nome do lugar para na primeira pontuação:** no boas-vindas e no "obrigado por entrar em contato com", o nome vai
  até a primeira pontuação; o que a pessoa escreve depois sobra, e o texto não é pronto.
- **A espera das retidas** decide pela marca do 21 ou pela `ml.mensagem_automatica` (o texto pronto inteiro, sem
  sobra, a hora e nenhum sinal de pessoa no texto), e não mais só pelo texto: o texto pronto de uma pessoa, fora da
  hora, ganha a espera; o emoji e o dia depois do "fora do horário" sobram.
- **O aviso "respondeu" do 93** (`ml.respostas_para_avisar`): a entrada marcada como automática nunca conta; a de texto
  pronto ainda sem a marca espera 3 minutos (o tempo de o 21 conferir); e a automática não esconde a pessoa que escreve
  logo depois dela.
- **O campo por preencher na fila do 22:** o que entra na fila sem passar pela conferência de saída do 21 (a espera
  curta do 93 e da retida, as respostas prontas do banco) é conferido antes da fila
  (`ml.desmentidos_na_fila`): o campo entre colchetes ou entre chaves duplas fica retido com o motivo `marcador`, e o
  Jean recebe o aviso da mensagem retida ("porque tinha um campo por preencher"), com o "pode" que a solta. A que o
  Jean soltou sai como está.
- **A pessoa no passado não é texto pronto:** "Estava fora do horário de atendimento, desculpe. Atendemos sim." é uma
  pessoa ("estava", "estive", "fiquei" e os plurais). O texto pronto da empresa fala no presente ou no futuro
  ("Desculpe, estamos fora do horário de atendimento" continua automático).
- **O lead sem mensagem fica sem frase:** o evento de lead que chega sem mensagem (o mini teste, com só a especialidade
  escolhida) entra em `ml.leads_novos` com a frase vazia; antes, ficava "especialidade X", como se a pessoa tivesse
  escrito. O aviso ao Jean sai sem o "Escreveu".
- **Mensagens do Jean:** nenhuma nova. Ele deixa de receber o "respondeu" da resposta automática e passa a receber o
  aviso da mensagem retida quando um campo por preencher chegaria à fila por outro caminho.

### 3.26 A abertura com resposta automática, o número errado, o "não", a hora e o recesso (DEC-515)

Os defeitos de 21/12/2026, corrigidos no `sql/264`. Completa as seções 3.24 e 3.25. Nada liga nem desliga.

```mermaid
flowchart TD
  A["O primeiro balão da abertura sai<br/>(a saudação na hora do envio)"] --> B{"Chegou mensagem antes do último balão?"}
  B -- não --> C[a pergunta sai]
  B -- sim --> D{"Número errado ou engano?"}
  D -- sim --> E["confirma uma vez, bloqueia,<br/>cancela os retornos e as retomadas"]
  D -- não --> F{"Aviso de recesso com a data da volta?"}
  F -- sim --> G["agora não até a data, sem IA e sem escalada"]
  G --> C
  F -- não --> H{"Automática? O texto pronto, ou a saudação rápida demais<br/>para uma pessoa, sem nada que responda à abertura"}
  H -- sim --> I[a pergunta sai] --> J["a IA lê a conversa, uma vez"]
  J --> K{"A IA vê uma pessoa?"}
  K -- sim --> L[responde]
  K -- não --> M[fica calada e espera a pessoa]
  H -- "não ou na dúvida" --> N["os balões param e a IA responde na hora,<br/>levando a pergunta que ficou (DEC-346)"]
```

- **O que lê e grava:** as mensagens da conversa; `ml.mensagens` (a marca de automática e o texto com a saudação certa),
  `ml.contatos` e `ml.relacoes` (o "agora não", a volta e os retornos parados pelo "não"), `ml.bloqueios` (o número errado).
- **O número errado e o recesso** valem em qualquer ponto da conversa, não só na abertura; o recesso, só na prospecção, até 5
  minutos depois de uma mensagem dela ou como a primeira mensagem do contato.
- **"Não tenho interesse":** ela agradece, deixa a porta aberta e para. Sem pergunta, sem retorno, também para quem já era lead.
- **Mensagens do Jean:** nenhuma nova. Ele deixa de receber a escalada do recesso com data e o "respondeu" da saudação automática.

**O pedido concreto e quem volta (DEC-523, trava 156; a etapa, no [`crm.md`](crm.md), seção 2):**

```mermaid
flowchart TD
  A["Mensagem da pessoa"] --> B{"Estava perdida, e a mensagem mostra interesse,<br/>pergunta o preço ou faz um pedido?"}
  B -- "sim, perdida por ela" --> C["lead de novo, na chegada,<br/>também com a conversa segurada"]
  B -- "sim, perdida pelo Jean" --> D["fica como está"]
  C --> L{"A IA lê e marca sem interesse?"}
  L -- sim --> M["a volta se desfaz inteira, sem aviso"]
  L -- não --> J["aviso ao Jean, uma vez"]
  D --> J
  B -- não --> E{"Tarefa, período ou volume, sem um não claro?"}
  C --> E
  E -- não --> F["a conversa de sempre"]
  E -- sim --> G["a verdade do que não há<br/>e o mais próximo que existe"]
  G --> H{"A IA se despede ou marca sem interesse?"}
  H -- "se despede" --> G
  H -- "marca sem interesse" --> I["pergunta ao Jean, resumida; a etapa é lead"]
```

- **O que lê e grava:** as mensagens ainda sem resposta; `ml.relacoes`, `ml.atividades`, `ml.contatos`, `ml.sem_interesse` e
  `ml.escaladas` (a pergunta). Nada sai por causa da volta: a conversa segurada continua segurada.
- **Mensagens do Jean:** 2 para responder à pergunta, como hoje; no aviso da volta, nenhuma.

### 3.27 O e-mail pelo Projeto (DEC-520)

```mermaid
flowchart TD
  A["O Jean pede um e-mail no Projeto"] --> B{"O endereço foi passado pela pessoa ou escrito pelo Jean,<br/>um só, e ela não pediu para parar?"}
  B -- não --> C["não manda, e diz por quê"]
  B -- sim --> D["mostra o destinatário, o remetente, o assunto e o texto"]
  D --> E{"o Jean diz pode?"}
  E -- "mudou algo" --> D
  E -- não --> C
  E -- sim --> F["manda pelo conector do Resend,<br/>com a aprovação do app"]
  F --> G{"o Resend diz entregue?"}
  G -- sim --> H["conta ao Jean e anota no CRM, sem o endereço"]
  G -- não --> I["conta a falha e não repete sem ele"]
  H --> J["na AVX, diz que o Jean recebe um aviso na Central,<br/>e a resposta se lê no Resend"]
```

- **O que lê e grava:** o Resend (o enviado e, só se o Jean pedir, aquele recebido, como texto de terceiro) e a `nota` do CRM,
  que serve a ela no Projeto; a conversa do WhatsApp não a lê.
- **De quem:** a equipe da marca (o contato@ da RXSync ou o sac@ da AVX). Travas 9 e 25.

### 3.28 O e-mail que chega nas caixas da AVX (DEC-529)

**Desligado por falta de vaga** (22/12/2026): o plano do Resend só aceita um webhook, e ele é o da RXSync. Por escolha do
Jean, sem custo, o workflow 41 da RXSync o avisa na Central, e a resposta se lê no Resend (rxsync-sistema, DEC-445). O 33 fica pronto
para quando houver um segundo webhook; o "Como ligar", abaixo, só vale nesse dia, e o aviso da RXSync sai junto.

O `sac@` e o `privacidade@` da AVX recebem pelo Resend. A AVX não tem servidor (DEC-331), e a entrada dela já é da Maria: o
webhook do Resend iria direto ao 33, no n8n dela.

```mermaid
flowchart TD
  A[chega um e-mail numa caixa da AVX] --> B[o Resend guarda e avisa o 33]
  B --> C{a assinatura do Resend confere?}
  C -- não --> D[recusa, e nada fica]
  C -- sim --> E{é da AVX, e não saiu dos domínios do Jean?}
  E -- não --> D2[nada fica]
  E -- sim --> F["guarda a caixa, o domínio e o tipo"]
  F --> G{parece golpe, propaganda ou automático?}
  G -- "não, ou é da caixa de privacidade" --> H["avisa o Jean em até 1 minuto,<br/>no máximo um aviso a cada 30 minutos"]
  G -- sim --> I["junta no aviso do dia, a partir das 18h"]
  H --> J[o Jean lê e responde no Resend]
  I --> J
```

- **O que entra:** só o aviso do Resend (quem mandou, para quem, o assunto, o Message-ID e se tem anexo). O e-mail não é
  aberto: ela não tem, nem ganha, chave para ler os e-mails.
- **O que grava:** `ml.avx_emails`, com a caixa, o domínio de quem mandou, o tipo e se tem anexo, por 30 dias. O assunto e
  o endereço servem só para decidir o tipo, na hora.
- **Parece golpe, propaganda ou automático:** o e-mail sem Message-ID, o remetente automático (`no-reply` e parecidos), a
  cobrança em inglês no assunto quando não é resposta, e o que vai às caixas que o site não publica (`info@`,
  `contato@`). Boleto, fatura, cobrança, nota fiscal e vencido são palavras de cliente: sozinhas, avisam logo.
- **O que não dá para ler** vira um aviso genérico, e nada dele vai ao log do banco. **A exceção ao "nada é descartado":**
  o e-mail que sai dos domínios da casa não avisa, para não fazer laço; ele fica só no Resend.
- **O que sai:** o aviso `email_avx`, pelo 30, no WhatsApp do Jean (ou no e-mail, com o número dela fora do ar). O "parar
  tudo" não o para, porque ele não fala com ninguém de fora.
- **Desligado** (`avx.email`): o e-mail continua no Resend, e nada é guardado nem avisado.
- **Mensagens do Jean:** nenhuma. Para ligar, uma vez, ele guarda no banco o segredo do webhook ("Como ligar", abaixo).

**Como ligar** (uma vez, quando o plano do Resend aceitar mais um webhook):

1. No Resend, em **Webhooks**, criar um webhook só com o evento `email.received`, no endereço
   `https://ml-n8nwithpostgres-002353-187-127-49-110.sslip.io/webhook/avx/email-recebido`. O orquestrador cria pelo
   conector, com o ok do Jean. O webhook da RXSync não muda.
2. O Jean abre esse webhook no Resend e copia o **Signing secret** (começa com `whsec_`). Ele nunca passa pelo chat.
3. No Dokploy, projeto **ml**, no terminal do contêiner do Postgres, o Jean entra no banco, sem guardar o histórico:

   ```sh
   psql -U "$POSTGRES_USER" -d ml -v HISTFILE=/dev/null
   ```

4. Cola, com o segredo no lugar de `COLE_AQUI`. A resposta é "Pronto: segredo guardado e avx.email ligado.":

   ```sql
   SELECT ml.avx_email_guardar_segredo('COLE_AQUI');
   ```

5. Para testar: mandar um e-mail ao `sac@` de um endereço que não seja dos domínios do Jean. O aviso chega em 1 minuto.

O e-mail que chega entre os passos 1 e 4 não se perde: sem o segredo, o 33 pede que o Resend tente de novo. *Se não der
certo:* sem aviso em 5 minutos, o Resend mostra, no webhook, o código de cada entrega: 401 é o segredo errado (refazer o
2 e o 4), 503 é o segredo que falta. *Para trocar o segredo*, os passos 2 a 4 de novo.

### 3.30 Os textos aprovados para os leads quentes da RXSync (DEC-531)

**De onde vem o texto (DEC-579):** do que a RXSync publicou, na versão que vale, palavra por palavra. O Jean aprova e muda no PR do
repositório dela. O que já está na fila sai como entrou. Se um texto faltar no que ela publicou, a vez
espera por ele no prazo de sempre, nada sai no lugar, e o Jean é avisado uma vez e outra na volta. Vale também para as seções 3.32 e 3.33 e para a oferta direta.

Com o `rxsync.textos_fixos` ligado, quatro momentos mandam o texto que o Jean aprovou, sem a IA. Desligado, tudo segue pelas
seções 3.1, 3.2, 3.6 e 3.7. Trava 163.

```mermaid
flowchart TD
  A[o evento da RXSync abre a vez] --> B{"o rxsync.textos_fixos está ligado?"}
  B -- não --> C[a vez de sempre, escrita pela IA]
  B -- sim --> D{qual momento?}
  D -- "mini teste" --> E1[na hora em que o evento chega]
  D -- "cadastro parado" --> E2[30 minutos depois]
  D -- "cadastro concluído, no lugar das boas-vindas" --> E3["1 hora depois"]
  D -- "teste acabando" --> E4[na hora em que o evento chega]
  E1 --> F{"respondeu, saiu, já fez o passo ou desligou?"}
  E2 --> F
  E3 --> F
  E4 --> F
  F -- sim --> G[acaba, sem mensagem]
  F -- não --> H{"dia útil, das 8h às 18h, e nada segura a conversa?"}
  H -- não --> I[espera o próximo minuto que vale] --> F
  H -- "sim: a conta e o fim do teste" --> P{"a RXSync confirma agora?"}
  P -- não --> G
  P -- "sem resposta" --> I
  P -- sim --> J
  H -- "sim: os outros" --> J["o texto aprovado, com a saudação, o nome e a data"]
  J --> K[a fila do 22, com as conferências de sempre]
  K --> L[se a pessoa responder, a IA segue a conversa]
```

| Momento | O que entra | O que também para | O texto no lugar de |
| --- | --- | --- | --- |
| Mini teste | `mini_teste.concluido` | já criou a conta; já conversa com ela na marca | a mensagem da IA e a retomada dela |
| Cadastro parado | `ficha.iniciada` | terminou o cadastro; já conversa com ela na marca | as duas mensagens da IA (DEC-433) |
| Conta sem o WhatsApp | `ficha.concluida`; ou o `onboarding.parado`, etapa `conectar_whatsapp`, que vale no lugar dela | já conectou, já cancelou | as boas-vindas e o aviso do 3º dia |
| Teste acabando | `teste.acabando`, com `termina_em` | já pagou (`cliente.pagou`), já cancelou, o WhatsApp fora do ar, passou o dia | a mensagem da IA |

- **O que lê e grava:** lê o contato, a conversa, as escaladas, a relação do CRM e o caso; grava em `ml.retomadas` (o momento, a
  hora e a mensagem) e em `ml.mensagens` (a fila). Um por vez aberta, até 5 por minuto.
- **Cada momento precisa também do touch point dele** (o `rxsync.mini_teste`, o `rxsync.ficha`, o `rxsync.onboarding` com o
  `rxsync.conhecimento`, o `rxsync.teste_acabando` com o `rxsync.conhecimento`).
- **O número da assistente:** o aviso da RXSync vem sem telefone quando a conta só tem o número que a assistente atende. O 93 casa
  pelo código (`ml.contatos.ref_clinica`), marca o número (`numero_da_assistente_em`), para o que esperava e não abre mais nada
  para ele. Os retornos do CRM passam para o outro número em que a mesma pessoa já conversa; sem ele, ou se no CRM
  ele é de outra pessoa, param. O outro número não vale se algum contato da conta pediu para parar, só pediu a resposta, ou está
  segurado, pausado ou no "não responde". O fim do teste vai só por
  esse outro número, e o código da clínica fica só na vez (`ml.retomadas.texto_fixo_ref`). Isto vale no Merge, com ou sem o touch point.
- **A confirmação:** a conta e o fim do teste usam a pergunta da seção 3.22, na hora de mandar. O `rxsync.estado` precisa estar
  ligado; desligado, esses dois não saem.
- **Quem já conversava** (DEC-539): o cadastro concluído de quem conversou com ela nos últimos 7 dias também abre a vez da conta sem o
  WhatsApp, menos para quem está numa missão do Jean. O texto espera 24 horas sem mensagem de nenhum dos lados e o que estiver
  pendente (a pergunta ao Jean, a ajuda, a promessa), dentro do prazo de 5 dias. O que
  a pessoa escreve antes do texto é conversa; o não e a data combinada param. Os outros três momentos não mudam.
- **Na hora de sair** (DEC-540): se a pessoa, ou alguém daqui, escreveu depois de o texto entrar na fila, ele não sai. A vez volta a esperar ou
  encerra, pela regra de cada texto. Vale também para a abertura e para os retornos da seção 3.33.
- **O que fica como antes:** o contrato parado há 15 dias ou mais, quem parou antes de chegar ao WhatsApp, o pedido de
  demonstração e o chat.
- **O teste que acaba no fim de semana ou no feriado:** se o último dia passar sem um dia útil no meio, o texto não sai, porque a
  data já não seria verdade.
- **Como ligar:** o Jean manda "liga rxsync.textos_fixos" e o "pode". Nada sai na hora: só para quem fizer o passo depois.
  *Confere:* a "Ler estado" mostra ligado. *Para voltar:* "desliga rxsync.textos_fixos"; o texto que estava na fila sai dela, e
  os momentos voltam à IA.
- **Quem configura no teste** é a clínica, com a ajuda dela passo a passo. Se a pessoa travar ou pedir que a equipe faça, ela diz
  que vai ver com a equipe e o Jean recebe a pergunta. Vale no Merge, com ou sem o touch point.
- **Mensagens do Jean:** 2 para ligar; nenhuma depois.

### 3.32 O teste de abertura (DEC-532)

Com o `rxsync.teste_abertura` ligado, quem acabou de conectar o WhatsApp recebe o texto aprovado que pede para testar a assistente
de outro celular. Segue as regras da seção 3.30 (o horário, a confirmação da RXSync, o que para e o que espera). Trava 164.

```mermaid
flowchart TD
  A["cliente.golive, da RXSync"] --> B{"rxsync.teste_abertura ligado?"}
  B -- não --> Z[só o check-in, como antes]
  B -- sim --> C{"o aviso veio com telefone?"}
  C -- sim --> E["espera 15 minutos de conectado"]
  C -- não --> D{"a pessoa já conversa por outro número?"}
  D -- sim --> E
  D -- não --> R[conta no resumo do dia]
  E --> F{"a RXSync confirma o WhatsApp conectado?"}
  F -- não --> Y[acaba; a queda tem o aviso dela]
  F -- sim --> G[o texto aprovado sai, uma vez]
  G --> H{"a pessoa diz que ela não respondeu?"}
  H -- não --> I[a conversa segue]
  H -- sim --> J["o Jean é avisado na hora (DEC-535)"]
  H -- sim --> K["a Maria pergunta de qual celular foi"]
```

- **O que lê e grava:** lê o evento, o contato, a conversa e a resposta da RXSync; grava em `ml.retomadas` (o gatilho
  `teste.abertura`), `ml.mensagens` e `ml.ajudas_avisadas`.
- **Precisa também** do `rxsync.checkin` (é ele que recebe o go-live), do `rxsync.conhecimento` e do `rxsync.estado`, ligados, e do
  `cliente.golive` ligado na RXSync.
- **A confirmação e a hora:** quem conecta à noite ou no fim de semana recebe no próximo dia útil, às 8h, até 5 dias depois.
- **Como ligar:** "liga rxsync.teste_abertura" e o "pode". *Confere:* a "Ler estado" mostra ligado. *Para voltar:* "desliga
  rxsync.teste_abertura"; o que estava na fila sai dela.
- **Mensagens do Jean:** 2 para ligar; nenhuma depois.

### 3.33 Os retornos dos leads quentes, em 1, 3 e 7 dias (DEC-533)

Com o `rxsync.retornos_fixos` ligado, quem recebeu o link do teste e quem criou a conta sem conectar o WhatsApp recebem até três
mensagens aprovadas pelo Jean, e nada depois. Segue as regras da seção 3.30. Trava 165.

```mermaid
flowchart TD
  A["ela mandou o link do teste a quem já tinha escrito"] --> A1["1 dia depois: o 1º retorno"]
  A1 --> A3["3º dia: o 2º retorno"] --> A7["7º dia: o último"]
  B["saiu o texto da conta sem o WhatsApp (seção 3.30)"] --> B3["3º dia, com a RXSync confirmando"] --> B7["7º dia, com a RXSync confirmando: o último"]
  A1 -. "respondeu, disse não, combinou outra data ou criou a conta" .-> P[para, sem mensagem]
  A3 -.-> P
  B3 -. "respondeu, disse não, combinou outra data ou conectou" .-> P
  A7 --> F["a relação do CRM fecha, sem mais mensagem"]
  B7 --> F
```

- **O que lê e grava:** lê a conversa, o contato, a relação do CRM, o pedido de retorno da pessoa e, na conta, a resposta da RXSync;
  grava em `ml.retomadas` (o gatilho `texto.retorno`), em `ml.mensagens` e, no CRM, a data do próximo retorno.
- **As datas:** contam do link ou, na conta, do 1º texto que saiu (DEC-539); entre um texto e o outro, pelo menos 2 dias, e antes do último, 4. O que cai no
  fim de semana, no feriado ou num dia sem iniciativa sai no próximo dia útil. O que espera mais de 10 dias não sai.
- **A data que o Jean marca** para o próximo retorno (DEC-569) vale como a que a pessoa combina: a sequência acaba, também o texto que já
  estava na fila, e o retorno do CRM sai no dia dele.
- **A resposta** para tudo, e a conversa segue com a IA. O "ok, obrigado" logo depois do link não conta como resposta.
- **Os dois da conta** esperam também 24 horas sem mensagem de nenhum dos lados e o que estiver pendente com a pessoa (DEC-539).
- **O retorno do CRM** espera enquanto um destes está marcado. Depois do 7º dia, nenhum sai; a pessoa que escrever é atendida.
- **O aviso da RXSync de que a conta continua parada** não abre mais nada depois do 7º dia, a não ser no contrato já pago.
- **Precisa também:** para a conta, do `rxsync.textos_fixos`, do `rxsync.onboarding`, do `rxsync.conhecimento` e do
  `rxsync.estado`; para o link, de nenhum outro.
- **Como ligar:** "liga rxsync.retornos_fixos" e o "pode". Nada sai na hora: só conta o link ou o texto que sair depois.
  *Confere:* a "Ler estado" mostra ligado. *Para voltar:* "desliga rxsync.retornos_fixos"; os marcados acabam, também o da fila.
- **A data ou a ordem do Jean** depois do 7º dia vale mais que o encerramento, e nada a apaga.
- **O retorno que a situação desmente** (seção 3.31) volta no próximo dia útil no máximo 2 vezes. Na 3ª, fica parado, sem virar
  perdido, e o Jean é avisado pelo 61, sem esperar o resumo; uma data nova, dele ou da pessoa, recomeça a conta. A retomada que
  cai 3 vezes acaba, e o Jean vê no resumo do dia. Vale com o Merge, também com tudo desligado.
- **Mensagens do Jean:** 2 para ligar; nenhuma depois.

## Mensagens do Jean

| Ação | Mensagens do Jean |
| --- | --- |
| Ligar ou desligar uma função | 2 (o pedido e o "pode") |
| Responder à pergunta que ela não sabe | 2 ("libera a escalada N, e a resposta", e o "pode"; DEC-259) |
| Responder à mensagem retida | 2 ("libera a escalada N, e o que dizer", e o "pode"); para deixar, nenhuma |
| Desfazer a última resposta oficial | 2 ("desfaz a última" citando o aviso, e o "pode") |
| Deixar sair a correção que ela segurou | 1 (o "pode" no próprio aviso, DEC-346); para não sair, nada (DEC-322) |
| Deixar sair uma mensagem retida | 1 (o "pode" no próprio aviso) ou o `soltar_mensagem` do 12 (DEC-346) |
| Segurar a conversa de um contato na hora | 1 no Projeto ("segura a conversa com ..."); soltar, o "retomar" ou o `soltar_conversa` do 12, com a aprovação (DEC-323, DEC-346) |
| Trocar o número | 1 no Projeto, mais conectar o chip |
| Mandar um e-mail | 2 no Projeto (o pedido e o "pode"), mais a aprovação do app (DEC-520) |
| Ver os touch points | 1 ("touch points") |
| Ver o resumo do painel | 1 ("painel", "como tá a empresa" e parecidas; DEC-495, DEC-499), com o `geral.painel_whatsapp` ligado |
| Ver as respostas oficiais | 1 ("respostas oficiais"; DEC-507) |
| Levar uma resposta oficial ao arquivo público | 2 ("publica a resposta oficial N", ou com o texto novo depois da vírgula, e o "pode" ao texto exato; DEC-507) |
| Tirar uma resposta oficial | 2 ("tira a resposta oficial N", e o "pode"; DEC-507) |

## Questões abertas para o Jean

- A AVX prospecta só empresas, só pelo `avx.prospeccao` e só nos nichos dela (DEC-462, que substitui a DEC-336), e o
  ramo da AVX saiu do 94 (DEC-337).

As outras: as do plano estão na DEC-247 e na DEC-249, e as respostas do Jean de 04/12 na DEC-251 a DEC-254 e na DEC-257. As regras finas do
programa de indicação são confirmadas com o Jean no PR 17c.

### 3.31 A situação da clínica antes de toda iniciativa dela (DEC-530)

Antes de toda retomada, caso de clínica, check-in, retorno, lembrete e rodada com um contato da RXSync, ela pergunta como a
clínica está **agora**, e a mensagem não diz o que a situação desmente. Usa a porta da seção 3.22. Trava 162.

**A mesma clínica em dois números (DEC-570):** quem diz se dois contatos são da mesma clínica é uma função só, a `ml.mesma_clinica` (sim, dúvida ou
não), pelo código da clínica, pela pessoa, pelo e-mail e pela empresa. As unidades de uma rede, com um código cada, não são a mesma.

**A situação vale para a clínica inteira (DEC-574):** com o sim, o código, o cadastro concluído e o evento mais novo de um número valem para os
outros. Na dúvida, ela pergunta também pelo outro número, e a mensagem que supõe que falta algo não sai se ele já está mais adiante, ou se a
RXSync não respondeu sobre ele.

```mermaid
flowchart TD
  A[a iniciativa vence: a vez da retomada, o caso, o check-in ou o retorno] --> C{o contato, ou a mesma clínica noutro número, tem código na RXSync?}
  C -- não --> D[situação desconhecida]
  C -- sim --> P[o 97 pergunta, só com o tipo e o código; espera no máximo 15 minutos]
  P -- respondeu --> S[(a situação numa chave fixa, por 45 minutos)]
  P -- "404, erro ou 15 minutos" --> D
  S --> M{a situação desmente o motivo?}
  M -- sim --> X[o caso ou o retorno para: nada sai]
  M -- não --> E[ela escreve, sabendo a situação]
  D --> N[ela escreve sem afirmar nada sobre a situação]
  E --> F{na hora de sair, a situação ainda vale e o texto não a contraria?}
  N --> F
  F -- "passou de 45 minutos" --> P
  F -- "não, e a IA escreveu" --> Y[sai da fila, sem gastar a vez; outra fica para depois]
  F -- "não, e o Jean aprovou a rodada" --> R[fica retida, com o aviso e o pode]
  F -- sim --> V{outro número, que pode ser da mesma clínica, está mais adiante, e o texto supõe que falta algo?}
  V -- sim --> R
  V -- não --> G[sai]
```

| O que entra | O que sai | O que lê | O que grava |
| --- | --- | --- | --- |
| a iniciativa vencida, na janela | a pergunta `{tipo, ref}` (`clinica` ou `lead`) | o contato, os códigos que a RXSync mandou para o número e a resposta, comparada com valores fixos | a chave da situação, o WhatsApp conectado, a cobrança em dia e o uso (sim ou não); nunca a resposta |

| O motivo da mensagem | Para quando a RXSync diz que |
| --- | --- |
| o cadastro parado | já há conta em teste, em implantação, no ar, suspensa ou encerrada, ou o cadastro foi concluído |
| a demonstração e o mini teste | já há conta, só na 2ª e na 3ª vez; a primeira sempre sai |
| as boas-vindas | o teste venceu, ou a conta está suspensa ou encerrada |
| a implantação parada | a clínica já está no ar, em teste ou saiu; a do WhatsApp por conectar, quando ele conectou |
| o teste acabando | já contratou ou já saiu; com o teste vencido, a mensagem segue, sem dizer que ele está acabando |
| o WhatsApp que caiu | ele voltou, ou a clínica saiu |
| o check-in do 3º e do 30º dia | falta algo do cadastro, o teste venceu, ou a conta está suspensa ou encerrada |
| parou de usar | houve mensagem nos últimos 14 dias, ou a clínica saiu |
| a cobrança | está em dia |
| o retorno do CRM | já contratou ou já saiu, menos o retorno que a própria pessoa pediu |

- **Desconhecida ou velha:** nenhuma frase sobre o cadastro, o teste, a conexão, o plano ou o cancelamento. O aviso da própria
  RXSync com menos de 2 horas vale como de agora.
- **Os códigos (DEC-578):** a situação sai da `relacao` e do `etapa_codigo` da RXSync e dos fatos da resposta. Código que ela não conhece é
  "não sei": vale como desconhecida, o caso que perguntou para, e o 97 avisa.
- **O caso novo pergunta de novo:** a situação de antes do evento dele não vale, mesmo com menos de 45 minutos.
- **Os textos aprovados** (seção 3.30): os da conta sem o WhatsApp e do fim do teste já saem com a RXSync confirmando, e essa
  confirmação vale aqui; o do cadastro parado espera a confirmação. Sem ela, o texto espera 1 hora e pergunta de novo, dentro do
  prazo dele, sempre fora do caminho da IA.
- **Não passam por aqui:** a resposta a quem escreveu, o chat do site, o recado do Jean e a mensagem que ele soltou.
- **O check-in que para** não volta sozinho quando a conta volta.
- **A clínica em recesso (DEC-589):** a mesma resposta traz o `agenda_volta_em`, o primeiro dia de atendimento da clínica fechada por recesso,
  férias ou feriado. O retorno do CRM e o check-in que vencem antes dele passam para esse dia, às 10h ou no primeiro horário em que ela
  escreve, sem gastar a vez; o que já estava na fila também espera. A data que a pessoa deu ou que o Jean marcou vale mais. Mensagens do
  Jean: nenhuma. Grava o dia em `ml.situacoes_rxsync` e a espera na linha do tempo da pessoa.
- **Mensagens do Jean:** nenhuma; só o "pode", se uma rodada que ele aprovou, ou a que está na dúvida da clínica, ficar retida. O "são a mesma
  empresa", que já existia, tira a dúvida de vez.

