# n8n

Os workflows do n8n da Maria Luísa, um arquivo por workflow (`id`, `name`, `active`, `nodes`, `connections`,
`settings`). Para quem muda um workflow e para o revisor.

- Nome do workflow: `NN - Área - Nome`, e o arquivo com o mesmo nome. Nós em português, começando pelo que fazem.
- As faixas: 00 a 09 Sistema; 10 a 19 Comandos (8 dos 11 comandos do ADR 0009 nos 10 a 16 e no 19, as ordens do
  Jean no 17, a leitura do Projeto no 18); 20 a 29 Conversas; 30 a 39 Avisos; 40 a 49 Parecer; 50 a 59 Secretária (o
  lembrete no 50, o 9º comando do ADR 0009, os lembretes no 52 e o "esquecer alguém" no 54, o 10º; DEC-038, DEC-066,
  DEC-111, DEC-142; o 51 e o 53 não voltam, porque já foram de outros workflows); 60 a 69 CRM (o "atualizar o CRM" no 60, o 11º comando, DEC-185; os
  retornos no 61, DEC-182). Sem Google: a agenda do
  Jean só passa pelo Projeto (DEC-114).
- **Em todo workflow** (o `scripts/conferir_n8n.mjs` cobra): "não guardar execuções" no sucesso, no erro e no manual
  (trava 14), o fuso de Brasília, o 01 como workflow de erro (menos no próprio 01), "Available in MCP" só nos 10 a 16,
  no 19, no 50 e no 54 (trava 15), nenhum Google (trava 40), as credenciais pelo nome e pelo id de `scripts/credenciais.json` (DEC-079), nenhum segredo, número ou texto de conversa no arquivo e as regras de perigo
  de `scripts/regras_n8n.mjs` (as variáveis, os endereços de `scripts/hosts_permitidos.json`, a chave geral da
  Evolution, quem cita o quê).
- **Todo workflow chamado por outro fica sempre ligado** (DEC-113): o arquivo diz `"active": true` (o
  `conferir_n8n.mjs` cobra), a publicação o liga e o vigia o espera ligado; os três usam a mesma lista dos chamados
  (`chamadosDaPasta`, em `scripts/n8n_api.mjs`). O 07 é o modelo.
- **O workflow que sai da pasta** é desligado e arquivado no n8n pela publicação (`scripts/despublicar_n8n.mjs`, o passo
  5 da Action "Publicar no banco e no n8n", DEC-114): só o do arquivo apagado, pelo id (ou, sem id, pelo nome único),
  nunca o 00 nem o 01 nem um que ainda é chamado. O 51 e o 53 saíram assim. O passo só roda no push do Merge: se a
  publicação falhar antes dele, use o "Re-run jobs" daquela execução (que guarda o commit de antes), não o "Run
  workflow".
- **As credenciais pelo nome e pelo id** (DEC-079): cada nó cita a credencial como `{"id": ..., "name": ...}`, os dois
  iguais aos de [`scripts/credenciais.json`](../scripts/credenciais.json). Só o nome deixa o n8n ligar o nó a outra
  credencial do mesmo tipo (o n8n pega a primeira). Credencial nova entra na lista no mesmo PR que a usa; o id se lê
  pelo conector "n8n Maria Luísa" (só leitura). Credencial recriada no n8n ganha id novo: a cópia diária grava o id
  novo, e o `conferir_n8n.mjs` reprova até a lista mudar por PR.
- **A regra fica no banco** (DEC-037): o workflow chama uma função do esquema `ml` e devolve o resultado. A consulta é
  fixa; os valores vão nos parâmetros (`$1`, `$2`... nas "Query Parameters"), nunca dentro do texto por expressão.
- **Referência pelo nome:** o workflow de erro se escreve `"errorWorkflow": "nome:01 - Sistema - Falhas"`, e um
  sub-workflow, `"nome:NN - Área - Nome"`. Na publicação, o nome vira o código do n8n.
- **O que depende de uma chave que ainda não existe** fica pronto e desligado (`"active": false`) até ela existir
  (DEC-073); a credencial existe desde já, com o valor provisório `trocar-depois`, e o arquivo a cita pelo nome e pelo
  id (DEC-078, DEC-079).
- **A ordem da publicação** segue quem chama quem (o 01 chama o 30, então o 30 sobe antes, junto com o 00 e o 01); um
  workflow de erro que ainda não existe é ligado numa segunda passada (DEC-078).

## O caminho dos gatilhos é segredo (DEC-071)

O caminho de cada Webhook (os comandos 10 a 16, 19, 50 e 54, o 20 da Evolution) e do MCP Server Trigger (o 18) fica só no Bitwarden
e no n8n, **nunca no repositório**:

- no git, o campo `path` desses gatilhos guarda o marcador `caminho-guardado-no-bitwarden`;
- a cópia diária troca o caminho vivo pelo marcador antes de conferir e de gravar;
- o "Publicar" mantém o caminho que o gatilho já tem no n8n (lê o workflow vivo pela API e copia o caminho pelo nome
  do nó); num workflow novo, gera um caminho aleatório e longo, e o Jean o copia do n8n para o Bitwarden. O caminho
  nunca aparece no log;
- a comparação com o que está no ar (a do "Publicar" e a do vigia) ignora esse caminho;
- o `conferir_n8n.mjs` reprova, no git, caminho que não seja o marcador, igual ao `webhookId` ou com parâmetro (`:x`);
  todo nó com caminho e `webhookId` conta como gatilho (o Webhook, o MCP Server Trigger, o formulário). Renomear o nó
  de um gatilho faz o "Publicar" gerar um caminho novo para ele: diga isso no PR;
- **ficam fora o 00 e o 03**, que a Action chama pelo caminho fixo (`aplicar-sql` e `publicar-manual`): eles recusam
  tudo sem o token do deploy e a prova do GitHub.

**Para trocar o caminho de um gatilho** (por exemplo, se vazou): um PR acrescenta o nome do workflow numa linha de
[`trocar-caminho.txt`](trocar-caminho.txt). No Merge, o "Publicar" gera um caminho novo só para os nomes acrescentados
naquele push (as linhas antigas não contam de novo); o Jean copia o novo
do n8n para o Bitwarden (e, se for o 18, troca o endereço do conector "n8n Maria Luísa (leitura)" no app).

## Como entra no n8n (DEC-037, DEC-059)

- **Publicar:** no Merge que muda `n8n/`, `sql/` ou `manuais/`, a Action "Publicar no banco e no n8n" publica o que
  falta ou está diferente no n8n: primeiro o 00 e o 01, depois os SQL novos pelo 00, depois o resto, e todos os
  manuais pelo 03, sempre (DEC-138). "Run workflow" com "Publicar TODOS" publica tudo; sem ele, o "Run workflow" não
  arquiva o workflow que saiu nem troca o caminho de um gatilho, e avisa.
- **Entre um Merge e o seguinte, espere a publicação ficar verde** (DEC-144): nos PRs encadeados, o próximo Merge só
  depois de a Action do anterior terminar, senão as duas publicam ao mesmo tempo. O vigia só desliga pelo git depois da
  última publicação verde, e a cópia diária só grava na `main`.
- **Renomear um nó** muda as referências `$('Nome')` e as ligações no mesmo PR; renomear um gatilho Webhook ou trocar
  o caminho dele só sai com o "Publicar TODOS" (o "Run workflow" normal não troca o caminho, e avisa).
- **Copiar:** a Action "Cópia diária do n8n" grava os workflows aqui, num commit `[backup]` do robô `ml-backup` na
  `main`, e roda o `conferir_n8n.mjs`: se ele reprovar, grava mesmo assim e fica vermelha. Antes de editar um workflow,
  peça uma cópia nova criando ou mudando `.github/backup-agora` (a exceção do "nunca na `main`", DEC-059).
- **Vigiar:** a Action "Vigiar o n8n", de hora em hora, desliga o workflow vivo que cair numa regra de perigo e fica
  vermelha quando o n8n difere do git (DEC-054, trava 26).
- **A Evolution** é chamada pelo domínio automático do Dokploy, com HTTPS (DEC-080), só nas rotas da instância e com o
  token dela (trava 17).
- **Nós de código:** o n8n dela tem `NODE_FUNCTION_ALLOW_BUILTIN=crypto`: um nó de código pode usar
  `require('crypto')` e nenhum outro módulo, nem chamar a rede (as regras de perigo cobram).

## Os workflows

| Workflow | Disparo | O que faz |
| --- | --- | --- |
| 00 - Sistema - Aplicar SQL (GitHub) | Webhook `POST /aplicar-sql`, só a Action | Confere o token e a prova do GitHub (sem a prova, recusa); aplica o SQL pela `ml.aplicar_sql` |
| 01 - Sistema - Falhas | Erro em qualquer workflow | Grava em `ml.falhas` só o workflow, o nó e o tipo do erro (DEC-039); quando a falha abre, chama o 30 (nunca para falha do próprio 30); com o banco fora, avisa mesmo assim pelo 30 (e-mail), no máximo uma vez por hora (DEC-144); de hora em hora (minuto 47), a `ml.vigiar_falhas_e_comandos`: a falha que continua avisa a cada 6 horas, a que não se repete há 6 horas voltou a funcionar (DEC-162), e mais de 20 comandos numa hora avisam uma vez por hora (DEC-163); e a `ml.apagar_fotos_velhas`, a foto que ficou sem resposta (DEC-168) |
| 02 - Sistema - Limpeza | Todo dia às 3h30 | Chama `ml.limpeza_diaria()`: os 6 meses (o texto, os campos, o parecer, os recados, as fichas), as ordens pendentes de um dia, as buscas de 7 dias, o contato da secretária inativo depois de 7 dias e o fim do "esquecer" que esperava o agradecimento (DEC-110, DEC-137, DEC-142, DEC-145) |
| 03 - Sistema - Publicar manuais (GitHub) | Webhook `POST /publicar-manual`, só a Action | Confere o token e a prova do GitHub; grava a cópia do manual pela `ml.publicar_manual` (trava 11) |
| 04 - Sistema - Vigiar o número | A cada 5 minutos; ligado desde a DEC-080 | Pergunta à Evolution se a instância está conectada; grava pela `ml.conferir_numero` (sem resposta, só cai na segunda vez seguida); quando muda, chama o 30 (trava 12) |
| 05 - Sistema - Voltar à IA | De hora em hora; ligado desde a DEC-084 (a reserva da OpenAI, até a chave do Claude, que entra em 07/12/2026, DEC-117) | Com a reserva ligada ou a IA parada, tenta o Claude e a OpenAI; quando voltam, desliga a reserva ou a parada e chama o 30 (DEC-069) |
| 06 - Sistema - Perguntar à IA | Chamado pelo 21, pelo 17 e pelo 40 | A IA do texto num lugar só: o Claude ou, na reserva, a OpenAI, sem ferramentas, no JSON do esquema; a reserva, a parada, o gasto e os avisos (DEC-069, DEC-085); outro erro do Claude (o de rede também), depois de 2 tentativas, vai à OpenAI só naquela mensagem (o pedido ou a chave recusados vão direto), com o aviso uma vez por dia (`ml.avisar_claude_falhou`, DEC-160); o pedido que a OpenAI recusa abre a falha sem parar a IA; sem o aviso dos 80% (DEC-161); até 3 imagens no pedido (`imagens`), ao Claude e à OpenAI (DEC-168) |
| 07 - Sistema - Buscar empresas | Chamado pelo 18 (a ferramenta "Buscar empresas" do Projeto) e pelo 17 | A busca de empresas no Google Maps pela SerpAPI, até 60, com só os campos fixos; confere na Evolution quem tem WhatsApp; não usa o banco nem grava nada (DEC-108, trava 38) |
| 08 - Sistema - Pesquisar na internet | Chamado pelo 18 (a ferramenta "Pesquisar na internet" do Projeto) e pelo 17 | A pesquisa geral no Google pela SerpAPI (o motor "google"), com a mesma credencial do 07: até 10 resultados, com o título, o trecho e o endereço, e a resposta pronta do Google, tudo marcado como texto de terceiro; não usa o banco nem grava nada (DEC-126, trava 38) |
| 10 - Comandos - Criar missão | Webhook (caminho guardado), pelo `execute_workflow` do Projeto, e o 17 | Normaliza os números no banco e calcula o HMAC; `ml.comando_criar_missao` cria a missão ou o lote e põe a mensagem na fila; com "aprovar antes", chama o 30 com o número do lote (DEC-080, DEC-170); chama o 22 na hora (DEC-097); na prospecção, o papel, o negócio, o apelido, o ritmo e o roteiro do nicho passam ao banco (DEC-104, DEC-105); a busca de onde vieram as empresas (`busca_id`, `busca_ate`) também, para "as próximas" começarem dali (DEC-167); em cada contato, por onde veio o pedido (`via`: o Projeto ou o 17), decidido pelo gatilho que rodou, para o detalhe da origem do recado avulso (DEC-169) |
| 11 - Comandos - Aprovar lote | Webhook, pelo Projeto, e o 17 | `ml.aprovar_lote` com o número do lote e a decisão, sem código nenhum (trava 7, DEC-170) |
| 12 - Comandos - Pausar missão | Webhook, pelo Projeto, e o 17 | `ml.comando_pausar_missao`: pausar, retomar ou encerrar, com o agradecimento na fila (DEC-080); chama o 22 na hora (DEC-097) |
| 13 - Comandos - Parar tudo | Webhook, pelo Projeto, e o 17 | `ml.parar_tudo` (trava 13); outro valor é recusado |
| 14 - Comandos - Pedir parecer | Webhook, pelo Projeto, e o 17 | `ml.pedir_parecer` confere a missão e anota; chama o 40 (DEC-087) |
| 15 - Comandos - Mudar avisos | Webhook, pelo Projeto, e o 17 | `ml.mudar_avisos` (DEC-028) |
| 16 - Comandos - Números que ela não responde | Webhook, pelo Projeto, e o 17 | Normaliza o número e o do Jean, calcula os HMACs; `ml.mudar_nao_responder` (trava 28) |
| 17 - Comandos - Ordens do Jean (WhatsApp) | Chamado pelo 20, só com o número exato do Jean | A data e a hora de Brasília, com o dia da semana e o ano, no pedido e na leitura (DEC-139); quem chegou por indicação aparece como "quem procurou o Jean por indicação" (DEC-141); o "esquece o fulano" espera o "pode" com o que vai ser apagado e vai ao 54 com os campos da ordem, o final do número junto (DEC-142, DEC-170); o "aprovar lote" pelo número de um lote que espera, e o "pode" diz o número e a missão (DEC-170); o acabamento do tom nas respostas que a IA escreve ao Jean (DEC-143); Os pedaços de texto seguidos viram uma ordem só, depois de 9 segundos de silêncio (`ml.guardar_pedaco`, `ml.juntar_pedacos`, DEC-122); a IA (o 06), com o estado de agora sem texto de terceiro, traduz; o 17 decide o que espera o "pode" (a última ordem, 15 minutos; `ml.confirmar_ultima_ordem`; outra mensagem descarta a que esperava; qualquer sim claro confirma, o "sim, mas..." refaz a ordem com o ajuste e o "não" recusa, `ml.ordem_esperando` e `ml.recusar_ultima_ordem`, DEC-124) e o que roda na hora; a mesma mensagem mandada há pouco não sai de novo; roda o 10 a 16, 19, 50, 54 e 60; a pergunta sobre o estado ou sobre o que um contato respondeu é só leitura; responde só no chat do Jean, como uma pessoa e sem os sinais ("Tirar os sinais"), e "Mandei!" só do que saiu (`ml.envios_da_ordem`) (DEC-061, DEC-085, DEC-095, DEC-097 a DEC-099); "pesquisa X em Y" chama o 07 e guarda a lista por 7 dias, e "pega as 30 primeiras e manda" monta a prospecção com o roteiro já aprovado, com o "pode" (DEC-109); "liga a secretária" com o "pode", e os recados vão à IA só com a hora e a urgência (DEC-110); "me lembra" roda o 50 na hora (DEC-111); o recado a um número novo vai pela secretária, com o texto e o final do número no "pode" (DEC-125); "pesquisa na internet X" chama o 08 e conta o que achou, sem comando (DEC-126); a resposta a quem procurou a secretária é o recado, com o "pode" (DEC-114); o sim fraco e o joinha só depois do "Pode?" (`ml.confirmar_ultima_ordem` com o forte ou fraco, e a "Anotar a mensagem ao Jean" depois de cada envio, DEC-154, DEC-155); o `sem_manual` explicado (DEC-164); "manda as próximas 30" de onde a busca parou (DEC-167); o "atualizar o CRM" roda o 60 na hora, sem o "pode" (só anota), e conta o que anotou ou lista as pessoas achadas, com o final, para o Jean dizer qual (DEC-185) |
| 18 - Comandos - Leitura do Projeto | MCP Server Trigger (caminho guardado), no conector "n8n Maria Luísa (leitura)" | As 4 ferramentas: "Ler estado" e "Ler conversa", com a credencial da leitura e as consultas fixas (DEC-066); e a "Buscar empresas", que só chama o 07 (DEC-108); e a "Pesquisar na internet", que só chama o 08 (DEC-126) |
| 19 - Comandos - Mudar janela | Webhook, pelo Projeto, e o 17 (com o "pode") | `ml.mudar_janela`: a janela nova (início antes do fim, dias opcionais) e a fila da missão reavaliada na hora; recusa a missão que não existe, a encerrada e a janela que não vale (DEC-094); chama o 22 na hora (DEC-097) |
| 20 - Conversas - Receber mensagem | Webhook da Evolution (caminho guardado) | Normaliza os números e calcula os HMACs; `ml.receber_e_atender` decide (a lista, o opt-out, o contato, as palavras fixas; com a secretária ligada, quem escreve de fora vira contato dela, DEC-110); transcreve o áudio de contato; confirma o opt-out na hora; chama o 21 e o 30 (DEC-083); quem chega só pelo LID, sem o telefone, é casado com o contato pelo LID guardado no envio e, sem casar, vira um aviso por dia ao Jean (DEC-120); a reação de joinha do Jean vai ao 17 como o sim fraco, e a dos contatos fica fora (DEC-155); quem já conversou com ela numa missão e volta não cai na secretária: uma resposta pela IA, depois a cortesia sem resposta (DEC-178) |
| 21 - Conversas - Responder | Chamado pelo 20, pelo 22, pelo 23, pelo 61 e pelo 05 | O modo "retorno" (o 61): o contexto da `ml.contexto_do_retorno`, a regra do retorno acima do manual e a `ml.gravar_retorno`; quem tem o acompanhamento aberto conversa como na prospecção; o "agora não" com a data no prazo (DEC-182, DEC-184, DEC-186, DEC-189); A noção de tempo: a data e a hora de agora, cada mensagem com o dia, a hora e o tempo da resposta (DEC-139); A resposta à mensagem que acabou de chegar (o modo "nova", do 20) espera o silêncio (de 40 a 63 segundos, DEC-173), e `ml.quem_responde` diz quem responde: a da mensagem mais nova, ou a da foto que veio logo antes de um texto, com a imagem; o 05, o 22 e o 23 não esperam (DEC-122); a IA pelo 06 (o Claude ou, na reserva, a OpenAI), sem ferramentas; resposta num JSON fixo; `ml.gravar_resposta`; avisa a reserva, a parada, quer fechar e precisa do Jean (DEC-069, DEC-083); na prospecção, o roteiro do nicho no contexto e os estados interessado, lead e sem interesse (DEC-104); os sinais da IA, só a favor da segurança (`ml.saida_pela_ia`, `ml.sinais_da_resposta`, DEC-118); a resposta em até três mensagens, separadas por uma linha em branco, no guia de tom (`ml.enfileirar_resposta`, DEC-127); na prospecção, o manual de vendas e o do negócio junto, e a ficha de passagem do lead que aceitou um horário, que vai ao Jean pelo 30 (`ml.gravar_ficha`, DEC-128, DEC-137); na secretária, as conversas anteriores de quem volta, no bloco de terceiro (DEC-140), quem chega por indicação, com a origem e, na AVX e no RXSync, a venda e a ficha (`ml.marcar_indicacao`, DEC-141), o acabamento do tom antes de gravar (o nó "Acabar o tom", DEC-143), e o recado (`ml.gravar_recado`) e o aviso dele pelo 30 (DEC-110), e o pedido de horário como recado, com a sugestão da pessoa (DEC-114); a foto que chega fica no banco só até a resposta (`ml.guardar_foto`), e a execução que responde tira as do contato, até 3, e responde como quem olhou, sem dizer quantas viu (`ml.tirar_fotos_da_vez`, DEC-168); o silêncio de 40 a 63 segundos, a resposta que não saiu substituída, a pergunta repetida tirada e o tempo de pessoa (DEC-173); no orçamento, uma coisa de cada vez, responder antes de perguntar e o desconto nos termos do briefing, e o nó "Conferir a conversa" antes de gravar (DEC-174, trava 45); no orçamento, o preço só com "claro", e depois a `ml.registrar_proposta` (a proposta corrigida, o frete, o que foge do pedido e quem não atende, DEC-175, trava 46); a resposta gravada tira a que esperava na fila do mesmo contato, para a volta da pausa não mandar duas (DEC-176); quem volta depois da missão: a regra do fim no "Montar o pedido", acima das outras, e a `ml.gravar_depois_da_missao` pela `ml.gravar_resposta` (DEC-178) |
| 22 - Conversas - Enviar | A cada minuto e "Enviar agora" (chamado pelo 10, 12 e 19, DEC-097) | `ml.fila_para_enviar` (liberar, tirar os sinais e conferir; a janela só para a iniciativa, DEC-093 e DEC-097); "Uma de cada vez" manda pela Evolution, da mais velha para a mais nova (a que vem depois de uma do mesmo contato que falhou espera, `ml.antes_de_mandar`), com o "digitando..." pelo tempo da `ml.tempo_digitando` (de 4 a 20 segundos); retida avisa; 3 tentativas; a resposta velha volta ao 21 (DEC-083); reserva a mensagem antes de mandar, guarda o id da Evolution e o LID, e o envio sem resposta vira envio incerto, sem sair de novo (DEC-120); a cada minuto, a `ml.ver_se_fiquei_fora`: 15 minutos ou mais sem rodar avisam o Jean (`fora_do_ar`, DEC-172); a resposta escrita antes da volta de uma pausa também volta ao 21 (DEC-176); a resposta a quem voltou depois da missão sai com a missão encerrada (DEC-178) |
| 23 - Conversas - Lembrar | Todo dia às 10h07; ligado desde a DEC-084 | `ml.contatos_para_lembrar`; o 21 decide se vale um lembrete (DEC-031); na prospecção, só com o retorno a frio que o Jean liga, de 3 a 5 dias úteis depois da abertura (DEC-183) |
| 30 - Avisos - Avisar o Jean | Chamado pelos outros, com um evento | Monta o aviso de uma lista fixa, sem "Maria Luísa." no começo (o nome fica no assunto do e-mail, DEC-123); a ficha de passagem com o checklist da reunião (DEC-137); "voltou a escrever", com a missão antiga (DEC-140); a ficha de quem chegou por indicação na secretária, sem reunião marcada (DEC-141); o "esqueci" do "esquecer" pelo Projeto (DEC-142, DEC-170); manda pelo WhatsApp com o número no ar ou pelo e-mail do Resend; anota em `ml.avisos` (DEC-078); leva ao Jean o número do lote que espera aprovação (DEC-080, DEC-170); segue a preferência de aviso da missão nos avisos que não são de trava (`ml.aviso_vai_agora`, DEC-088); chama a missão pelo nome (`ml.nome_da_missao`, DEC-106) e avisa o lead (DEC-104), o teto de respostas (DEC-115) e o recado da secretária, a única parte de texto de terceiro num aviso, marcada (DEC-110), e o lembrete (DEC-111); com o banco fora, avisa sem o nome da missão, pelo e-mail de reserva (DEC-120); "Encerro a missão?" da missão parada (DEC-165); o `fora_do_ar`, com o começo e o fim (DEC-172); "Um contato voltou depois da missão", com algo novo (DEC-178); "Um lead parou de responder", o fim dos retornos de um lead (DEC-182) |
| 31 - Avisos - Resumo | De hora em hora (minuto 5) | `ml.missoes_para_resumo`: nas missões com resumo pedido, na hora escolhida, uma vez por dia, o 30 manda a contagem por estado (DEC-088) |
| 40 - Parecer - Montar parecer | Chamado pelo 14 e pelo 41 | `ml.dados_do_parecer`: a IA (pelo 06) lê só o briefing e a comparação fixa; as citações vão à parte; `ml.gravar_parecer` e o aviso "parecer pronto" (trava 10, DEC-087); a proposta fora do pedido como alternativa e quem não atende à parte (DEC-175) |
| 41 - Parecer - Vigiar prazos | De hora em hora (minuto 35) | `ml.vigiar_prazos`: "sem resposta" no prazo; chama o 40 na missão com o prazo vencido ou todos respondidos, uma vez só, nunca na que já está com o parecer pronto, e no máximo duas tentativas automáticas por lote (DEC-088); só no orçamento (DEC-104); a missão parada há 5 dias faz o Jean receber "encerro?", a cada 5 dias (`ml.missoes_paradas`, DEC-165) |
| 50 - Secretária - Lembrete | Webhook (caminho guardado), pelo `execute_workflow` do Projeto, e o 17, na hora | `ml.comando_lembrete`: o texto (até 300 letras), o dia e a hora em Brasília, até um ano; só avisa o Jean (DEC-111) |
| 54 - Secretária - Esquecer alguém | Webhook (caminho guardado; o caminho novo sai no primeiro Merge), pelo `execute_workflow` do Projeto, e o 17, com a ordem confirmada | O "esquece o fulano" (DEC-142, DEC-170), sem código nenhum: pelo Projeto, o "ver" (`ml.conferir_esquecer`, que devolve ao Projeto o que vai ser apagado, sem guardar nada) e o "apagar" (`ml.esquecer`, que confere de novo, com o final do número, e apaga, com a aprovação do Jean no app; o aviso "esqueci" pelo 30); pelo 17, só o "apagar", com os campos da ordem confirmada com o "pode" (trava 43) |
| 60 - CRM - Atualizar o CRM | Webhook (caminho guardado; o caminho novo sai no primeiro Merge), pelo `execute_workflow` do Projeto, e o 17, na hora | O "atualizar o CRM" (DEC-185), o 11º comando do ADR 0009: só anota (`ml.comando_atualizar_crm`), nunca manda mensagem nem cria pessoa; a etapa do Jean, o próximo passo, a reunião, a nota, parar ou voltar os retornos de uma pessoa, pausar ou voltar todos, a mesma empresa; com nenhuma ou várias pessoas, devolve as achadas (o nome com a marca de texto de terceiro) para ela perguntar qual (trava 53) |
| 52 - Secretária - Lembrar o Jean | A cada minuto | `ml.lembretes_devidos`: cada lembrete na hora vai ao Jean pelo 30 (DEC-111); a marcação não passa por aqui (DEC-114) |
| 61 - CRM - Retornos | De meia em meia hora | O fim dos retornos (`ml.retornos_a_fazer(0)` e `ml.fim_dos_retornos`; do lead em diante, o 30 avisa) e os retornos que podem sair (`ml.retornos_a_fazer(10)`), cada um escrito pelo 21 no modo "retorno" e gravado na fila, marcado, para sair na janela da missão de origem, no horário e no ritmo, até 10 por dia (DEC-182 a DEC-184, DEC-192, trava 52) |
