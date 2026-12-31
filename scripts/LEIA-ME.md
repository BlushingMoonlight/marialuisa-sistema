# Scripts

Os scripts de apoio, cada um explicando no topo o que faz e como rodar. Para quem mexe no pipeline e para o revisor.
Os de publicação e cópia seguem o mesmo pipeline dos outros projetos, com as diferenças da Maria Luísa (DEC-037,
DEC-071).

| Script | O que faz | Onde roda |
| --- | --- | --- |
| `verificar.mjs` | Os documentos: links, títulos, DEC e Q, nenhum segredo nem dado de terceiro, nada visual em `docs/fluxo/`, os manuais, os manuais e os conjuntos de teste dos papéis, o travado (o PR que muda o que está em `travados.json` diz "travado" no título, trava 67) e as colunas das visões da consulta livre (`consulta_colunas.json`, trava 122) | Action "Verificar", em todo PR |
| `travados.json` | A lista do que está travado (DEC-204, DEC-231): o que só muda por PR com "travado" no título | Lida pelo `verificar.mjs` |
| `fronteira.mjs`, `fronteira.json`, `fronteira_conhecidas.json` | O contrato da API dela contra o código e contra o da base (dentro da v1 só se acrescenta), e preço, texto, fato ou etapa dos negócios escritos aqui; a lista das conhecidas só diminui (`--gravar`; DEC-572) | Action "Verificar"; o `.mjs` é o mesmo nos três repositórios (ADR 0026) |
| `fronteira_teste.mjs` | Testa o `fronteira.mjs` com um repositório inventado | Action "Verificar" |
| `consulta_colunas.json` | As colunas permitidas em cada visão do esquema `consulta` (a consulta livre, DEC-404, DEC-408, trava 122) e as proibidas; travada: coluna nova só por PR travado | Lida pelo `verificar.mjs` (seção 13) |
| `conferir_n8n.mjs` | Os arquivos de `n8n/` (nome, "não guardar" no sucesso, no erro e no manual, o 01 como workflow de erro, o marcador dos caminhos, o "Criar o aplicador" igual ao 001, as regras de `regras_n8n.mjs`, todo sub-workflow com `"active": true`, DEC-113; cada credencial só no serviço dela, DEC-438) e de `sql/` (nome, cabeçalho, os dois `SET LOCAL`, sem `BEGIN`/`COMMIT` nem `$1`) | Actions "Conferir n8n e SQL", "Publicar no banco e no n8n" e "Cópia diária do n8n" |
| `regras_n8n.mjs` | As regras de perigo (nada "Available in MCP", o 18 só com o login do n8n, os comandos sem porta própria e só chamados pelo 18 e pelo 17, DEC-628; a leitura só no 18 e no 17, a SerpAPI e a credencial dela só no 07 e no 08, nenhum Google nem credencial OAuth2, o 18 só com as três leituras (o estado, a conversa e o CRM), a "Buscar empresas" (o 07), a "Pesquisar na internet" (o 08) e os 16 comandos, as variáveis, os endereços de `hosts_permitidos.json`, a chave geral da Evolution, os nós de código) e quem cita o quê | Usado pelo `conferir_n8n.mjs` e pelo `vigiar_n8n.mjs` |
| `versoes_das_funcoes.mjs` | Acusa a correção perdida quando um `sql/` novo recria uma função a partir de uma versão antiga, e mostra a diferença de cada uma; `--funcao <nome>` mostra a que vale, e `--pasta <pasta>` grava todas (DEC-585) | Em todo PR com `sql/`, na "Conferir n8n e SQL"; antes de recriar uma função |
| `indice.mjs` | Gera o `docs/indice.md`, uma linha por DEC e por trava vigente, para as sessões lerem o índice e buscarem só o trecho (`--gravar`; DEC-328) | No PR que muda uma DEC ou uma trava; o `verificar.mjs` confere |
| `funcoes.mjs` | Gera as tabelas das funções que o Jean liga e desliga, no `docs/fluxo/negocios.md` e no `docs/produto/operar.md`, do `docs/funcoes.json` (`--gravar`; DEC-575); com `--atualizar <arquivo>`, põe antes o estado lido em produção | No PR que cria uma função, e quando o Jean liga ou desliga; o `verificar.mjs` confere |
| `medir_cache.mjs` | Mede o cache de prompt nos pedidos à IA que os ensaios gravaram (`ENSAIO_PEDIDOS`): por quem pede, as chamadas, os acertos e o custo das instruções com o cache sobre o mesmo sem cache; com `--antes` e `--depois`, a tabela de comparação (DEC-330). Sem banco e sem API; os tokens são estimados | No PR que muda o pedido à IA (o 06 ou quem monta o pedido) |
| `texto_cru.mjs` | Gera o `manuais/projeto.txt`, as instruções do Projeto em texto cru para o Jean colar (`--gravar`; DEC-096), com até 16.000 letras, o limite do Projeto (DEC-623); o `projeto_detalhe.md` não tem texto cru: o Projeto o lê pela "Ler o manual" do 18 (DEC-334) | No PR que muda o `manuais/projeto.md`; o `verificar.mjs` confere |
| `hosts_permitidos.json` | Os endereços que os workflows podem chamar; só muda por PR | Lido pelo `regras_n8n.mjs` |
| `credenciais.json` | As credenciais do n8n dela: o nome, o tipo e o id (nunca o valor), que os workflows citam (DEC-079), e o serviço, os tipos de nó e os endereços em que cada uma pode ser usada (DEC-438) | Lido pelo `conferir_n8n.mjs` |
| `vigiar_n8n.mjs` | Desliga o workflow vivo que cair numa regra de perigo e acusa o que difere do git (o sub-workflow, esperado sempre ligado, DEC-113); fica vermelho com a lista vazia, o workflow que sumiu do n8n e o nome repetido; com a última publicação da `main` sem ficar verde, o diferente do git só avisa (DEC-144) | Action "Vigiar o n8n", de hora em hora (DEC-275) |
| `conferir_no_ar.mjs` | A Action "Conferir se o n8n está no ar", de meia em meia hora, das 7h às 21h, todos os dias (DEC-275): o `/healthz/readiness` do n8n, a lista de workflows pela API e o 20, o 21 e o 22 ligados; fica vermelha se algo falta, e o GitHub manda e-mail ao Jean; só lê (DEC-172) | Action "Conferir se o n8n está no ar", de meia em meia hora |
| `testar_conexao.mjs` | Testa por uns 50 segundos se a máquina do GitHub se conecta ao n8n, antes de qualquer trabalho; sem conexão, o job não faz nada, e o seguinte tenta em outra máquina, até 4; só o último fica vermelho (DEC-556; teste em `testes/n8n/conexao.mjs`) | As Actions da publicação, da cópia, do vigia e do "no ar" |
| `antes_da_publicacao.mjs` | O "antes" da publicação: o commit da última publicação verde por push na `main` (de número menor, para o "Re-run jobs" achar o mesmo), não o do push, mais o commit de cada uma que falhou ou foi cancelada no meio; sem a API ou fora do histórico, para vermelha antes de publicar (DEC-278) | Action "Publicar no banco e no n8n", passo "Listar" |
| `conteudo_json.mjs` | Compara JSON pelo conteúdo, não pelo texto: a ordem das chaves e o espaço não contam, a dos itens conta; o mesmo módulo da RXSync (DEC-438) | Usado pelo `backup_n8n.mjs`, `conjuntos_regras.mjs`, `saida_negocio.mjs` e `conferir_n8n.mjs` |
| `saida_negocio.mjs` | Gera o 94 ("API - Avisar a saída", DEC-279) de `saida_destinos.json`: um ramo por negócio, com o host da lista e a credencial pelo nome e pelo id; `--gravar` grava (ou apaga, com a lista vazia) e `--conferir` diz se o arquivo bate e confere a lista `a_ligar` (o negócio pronto, sem o id da credencial, DEC-297). Compara o conteúdo, não o texto: a ordem das chaves, a ordem dos nós e o `id` do workflow (que a cópia diária grava) não contam; o `--gravar` não mexe no arquivo que já bate e mantém o `id` | No computador, no PR que liga um negócio; o teste `testes/n8n/saida_negocio.mjs` na Action "Conferir n8n e SQL" |
| `despublicar_n8n.mjs` | Desliga e arquiva no n8n o workflow cujo arquivo saiu da pasta `n8n/` desde a última publicação verde (pelo id, ou pelo nome único; nunca o 00, o 01 nem um chamado; DEC-114, DEC-278) | Action "Publicar no banco e no n8n", passo 6 |
| `limpar_n8n.mjs`, `limpar_ramos.mjs` | De uso único (31/12/2026): apagam do n8n os 10 workflows arquivados da empresa de agentes (DEC-617) e as 2 credenciais sem uso (DEC-613, DEC-615), pela lista fechada, e do GitHub os ramos já juntados ou de PR fechado; saem num PR depois de rodar | Action "Limpeza única", só à mão e só na `main` |
| `publicar_n8n.mjs` | Publica os workflows pela API do n8n (`--infra`, `--resto`, `--diferentes`, `--trocar`), mantendo o caminho vivo de cada gatilho; de baixo para cima (quem é chamado liga antes de quem chama), com nova tentativa para o que o n8n recusou ligar (DEC-237; teste em `testes/n8n/publicacao.mjs`); o workflow de erro que chama este, direto ou por uma corrente de chamadas (o 01 → 30 → 25), entra depois dele, e o `testes/n8n/ordem_publicacao.mjs` ordena todos os workflows da pasta em todo PR; avisa o id que o n8n deu ao workflow criado e quando grava por cima pelo nome porque o id do arquivo não existe (DEC-402) | Action "Publicar no banco e no n8n" |
| `aplicar_sql.mjs` | Manda ao workflow 00 o 001 e os arquivos de `sql/` que o banco ainda não tem (a lista vem na resposta do 001, DEC-565), com o resumo (SHA-256); para no primeiro erro. O marcado `-- Roda: depois dos workflows` espera o passo 7, com `--depois` (DEC-615) | Action "Publicar no banco e no n8n" |
| `publicar_manuais.mjs` | Manda os manuais ao workflow 03, com o commit de origem; na publicação, todos, sempre (`--todos`, DEC-138) | Action "Publicar no banco e no n8n", passo 5 |
| `n8n_00.mjs` | Fala com o 00 e o 03: o `DEPLOY_TOKEN` e a prova do GitHub (OIDC) | Usado pelos dois acima |
| `n8n_api.mjs` | A API do n8n (com nova tentativa sozinha, com espera, quando a conexão nem abriu; a gravação que caiu no meio só repete quando é segura ou depois de reler o n8n; na Action de publicação, 30 s de conexão e até 8 minutos de novas tentativas; DEC-380, DEC-444, teste em `testes/n8n/publicar_tenta_de_novo.mjs`), os nomes que viram códigos, a ordem de publicação, a comparação com o vivo e o marcador dos caminhos | Usado pelos de publicação, cópia e vigia |
| `backup_n8n.mjs` | Copia todos os workflows do n8n para `n8n/`, com o caminho dos gatilhos trocado pelo marcador e os workflows chamados e o de erro de volta pelo nome; não muda o "ligado" de arquivo que já existe, não apaga arquivo (DEC-144) e só grava o arquivo cujo conteúdo mudou (DEC-438) | Action "Cópia diária do n8n" |
| `conferir_publicacao.mjs` | Antes da cópia: para se alguma publicação desde a última cópia não terminou, ou não ficou verde sem uma verde depois; a coberta por uma verde ainda para se o push dela arquivou ou renomeou um workflow, trocou um caminho ou tirou um parâmetro ou uma configuração de um workflow (DEC-250), menos quando a primeira verde depois dela já conta desde a última verde, que cobre tudo (DEC-278); antes, espera as que estão na fila ou rodando, e com `--entrou` diz se outra entrou durante a cópia, que tem a fila dela; com `--adiada`, se a adiada sai verde ou vermelha (DEC-536) | Action "Cópia diária do n8n" |
| `testar_banco.sh` | Monta um Postgres de teste igual ao passo 1.1, aplica os `sql/` duas vezes e roda `testes/banco/` e a régua (`testes/regua/`); com `SO_REGUA=1`, aplica uma vez e roda só a régua (Action "Régua", DEC-299) | Action "Testar o banco" e no computador |
| `lead_negocio.mjs` | Gera o 96 ("API - Contar o lead", DEC-396, trava 113) da linha da RXSync em `saida_destinos.json`; `--gravar` grava ou apaga, e `--conferir` diz se o arquivo bate | No computador, no PR que muda o destino |
| `sinal_caminho.mjs` | Gera em cada workflow o sinal "rodou bem" pelo caminho, com a lista dos nós que podem rodar antes dele (DEC-412, trava 125); `--listar`, `--gravar` e, sem nada, confere | Usado pelo `conferir_n8n.mjs`; o `--gravar`, no PR que muda os nós |
| `copia_compose.mjs` | Gera o trecho do Compose da cópia do banco (`instalacao/copia.compose.yml`) do `instalacao/copia.sh`; `--gravar` grava, e sem nada confere (DEC-624) | No PR que muda o `copia.sh`; o `testes/n8n/copia_do_banco.mjs` confere |

## Os testes dos nós de código

Ficam em `testes/n8n/` e rodam todos na Action "Conferir n8n e SQL". No computador, `node testes/n8n/<arquivo>`.

| Teste | O que confere |
| --- | --- |
| `abertura_cortada.mjs` | A abertura cortada (DEC-234) |
| `actions.mjs` | As regras do GitHub Actions econômico em todas as Actions (ADR 0016, DEC-269): limite de tempo em todo job, o push novo cancela a rodada velha do PR (menos a publicação e a cópia), o Verificar sem `paths`, nenhuma rotina mais frequente que de hora em hora (menos o "no ar", de meia em meia hora, DEC-275) e o motivo da frequência no topo; numa pilha, o "Testar o banco" e o "Conferir n8n e SQL" rodam só no topo (base na main, fora de rascunho, o `edited` só com a base nova; ADR 0016, item 13) |
| `agenda.mjs` | A leitura da agenda e a conferência do horário (DEC-197) |
| `agenda_em_foto.mjs` | A agenda de papel em foto (DEC-596, trava 172) |
| `agenda_reuniao.mjs` | O comando da agenda de reunião (DEC-202) |
| `ajuda_no_teste.mjs` | A ajuda no teste da RXSync (DEC-535, trava 166) |
| `alarmes.mjs` | Os alarmes por e-mail e WhatsApp (DEC-536, trava 167) |
| `antes_de_ligar.mjs` | Os ajustes antes de ligar (DEC-285) |
| `antes_publicacao.mjs` | O "antes" da publicação com Merges seguidos (DEC-278) |
| `api.mjs` | A API dos negócios e o comando dos touch points (DEC-256) |
| `apresentacao.mjs` | A apresentação e a pergunta simples (DEC-517) |
| `atualizar_crm.mjs` | O atualizar o CRM (DEC-185) |
| `automatica_sem_ia.mjs` | A resposta automática passa pela IA, sem corte antes do 21 (DEC-500, trava 129) |
| `aviso_da_protecao.mjs` | O aviso da Proteger ao Jean (DEC-416, trava 116) |
| `avisos_com_quem_e.mjs` | Os avisos que contam quem é (DEC-435, trava 111) |
| `avisos_de_negocio.mjs` | Os avisos de negócio e o touch point pelo WhatsApp (DEC-259) |
| `avisos_na_hora.mjs` | Na hora ou não sai (DEC-522, DEC-616, trava 155) |
| `biblioteca.mjs` | A biblioteca de material (DEC-199) |
| `cache_prefixo.mjs` | O cache de prompt, com o fixo antes do ponto e o que muda depois (DEC-330) |
| `caderno_vendas.mjs` | O caderno de vendas (DEC-270): cada lição com os campos, num manual, no pedido do 21 quando é de conversa e com o caso no conjunto da Maria; o retorno (L-010) e a abertura do roteiro (L-002) conferidos no texto; nenhum dado de terceiro no caderno |
| `chamados.mjs` | Testa que todo sub-workflow fica ligado no arquivo, na publicação e no vigia (DEC-113), que o 51 e o 53 saíram e ninguém os chama, que nenhum workflow cita o Google, e que o 21 anota o pedido de horário como recado (DEC-114) |
| `chamar_depois.mjs` | O retorno que a pessoa pediu, a quem só pediu a resposta (DEC-327) |
| `chat_rxsync.mjs` | O chat do site do RXSync (o 21 e o 93, DEC-284) |
| `chat_site_com_o_contato.mjs` | A conversa do site com o contato no 21 e o "não me chamem" no 98 (DEC-506, trava 147) |
| `chat_site_contato_falhou.mjs` | O contato do chat do site que não entra abre a falha, e a pessoa recebe a resposta (DEC-538) |
| `chat_site_no_ar.mjs` | Se a conversa do site da AVX está no ar, no 98 (DEC-541, trava 136) |
| `chat_site_so_email.mjs` | Quem deixa só o e-mail no site da AVX (DEC-561) |
| `citacao.mjs` | A citação pela leitura do 17: só da conversa do contato de quem o Jean perguntou, achado pelo nome ou pelo final (DEC-317, trava 99) |
| `clientes_rxsync.mjs` | As clínicas do RXSync (DEC-266) |
| `combinado.mjs` | O combinado pelo Jean no pedido do 21 (o contexto, a regra e o sinal `desdiz`), a "Gravar a resposta" que segura a resposta que desdiz (e a reescrita, como "reescrita"), o juiz e a reescrita do 24 com o combinado, a conferência da fila do 22 antes de mandar e os avisos `correcao` e `conferir_resposta` do 30, com o número do lote (DEC-321, DEC-322) |
| `como_chegou.mjs` | Como a pessoa chegou (DEC-454, trava 135) |
| `comparacao.mjs` | Testa a comparação do git com o n8n (a do "Publicar" e a do vigia) com o 30, o 04 e o 05 de verdade |
| `concierge_avx.mjs` | O concierge da AVX (DEC-267) |
| `conexao.mjs` | A conexão com o n8n e a troca de máquina (DEC-556) |
| `conhecimento.mjs` | O conhecimento nas conversas (DEC-258) |
| `consulta_livre.mjs` | A consulta livre (DEC-404, travas 120 a 124) |
| `conta_apagada.mjs` | Quem apagou a conta no teste continua sendo lead (DEC-610) |
| `conversa.mjs` | Como uma pessoa conversa no 21: uma pergunta por vez no orçamento, o desconto só com a ordem do briefing, o agradecimento sem repetir e só depois do preço, frase inteira, sem cortar número (DEC-174) |
| `conversas.mjs` | As conversas: a IA que falha não perde a mensagem, o áudio, a retomada (DEC-145) |
| `copia.mjs` | A cópia e as publicações que não ficaram verdes (DEC-250) |
| `credenciais.mjs` | Cada credencial da RXSync só no caminho e nos workflows dela (DEC-445) |
| `crm_rxsync.mjs` | O CRM dos leads da RXSync (DEC-580, DEC-581, trava 171) |
| `depois_da_missao.mjs` | Quem volta depois da missão: a regra do fim no 21 (uma resposta curta, depois só a cortesia vazia ou o "passo para o Jean"), nada muda sem a marca, e o aviso do 30 (DEC-178) |
| `diario.mjs` | O diário de bordo e o teto de verba (DEC-217, DEC-225) |
| `email_do_contato.mjs` | O e-mail do contato pelo Jean (DEC-474) |
| `entradas_rxsync.mjs` | As entradas do site do RXSync (DEC-276) |
| `escaladas_esperando.mjs` | O lembrete das escaladas que esperam o Jean e o "›" dos caminhos (DEC-426, DEC-428) |
| `esquecer.mjs` | O "esquece o fulano": o "pode" no 17 e o 54 (DEC-142) |
| `faixas.mjs` | As faixas dos workflows (DEC-255) |
| `falha_depois_do_envio.mjs` | A falha depois do envio (nunca manda de novo nem fica sem registro) |
| `falhas.mjs` | O 01 de hora em hora: a falha que continua (a cada 6 horas), a que voltou a funcionar e os comandos demais numa hora, e os textos do 30 (DEC-162, DEC-163); a falha do próprio 30 direto por e-mail (DEC-402) |
| `email_chave.mjs` | Todo envio pelo Resend com a `Idempotency-Key`: a mesma no mesmo aviso, outra no novo, sem dado da pessoa; acusa o nó que não a tiver (DEC-622) |
| `ficha_avx.mjs` | A ficha do site da AVX direto à Maria (DEC-331) |
| `fotos.mjs` | O 21 guarda a foto e manda até 3 ao 06, com a regra de responder como quem olhou; o 06 põe até 3 imagens no pedido ao Claude e à OpenAI; o 01 apaga a que sobrou (DEC-168) |
| `gravar_resposta.mjs` | O "Gravar a resposta" e a saída da Revisora (DEC-235) |
| `ia_reserva.mjs` | A OpenAI no lugar do Claude depois de 2 erros que não são de crédito, com o aviso uma vez por dia, e o fim do aviso dos 80% no 06 e no 30 (DEC-160, DEC-161); a resposta fora do formato, a segunda tentativa do próprio Claude e o cache de 1 hora (DEC-620, DEC-621) |
| `indicacao.mjs` | Quem chega por indicação na secretária (DEC-141) |
| `injecao.mjs` | Os textos de terceiro: as marcas, as linhas forjadas, a busca e a pesquisa (DEC-148) |
| `janela_padrao.mjs` | A janela padrão (DEC-263) |
| `lead_negocio.mjs` | O lead.atualizado à RXSync (DEC-396) |
| `lead_novo.mjs` | O lead novo (DEC-272) |
| `lembrete_de_indicacao.mjs` | O lembrete de indicação da RXSync (DEC-543, trava 168) |
| `ler_crm.mjs` | A leitura do CRM (DEC-185) |
| `ler_estado.mjs` | A "Ler estado" do Projeto, o resumo e o completo (DEC-487, DEC-489) |
| `ler_o_manual.mjs` | As instruções do Projeto enxutas (DEC-334): a "Ler o manual" do 18 (fixa, pela credencial da leitura, só leitura; reprovada fora do 18); o 17 com o `projeto` e o `projeto_detalhe` juntos, nesta ordem; o `projeto.txt` com até 16.000 letras (DEC-623), cada seção que o `projeto.md` manda ler no detalhe e os limites que protegem alguém no `projeto.md`; os 16 comandos com o nome da ferramenta (DEC-628); o texto que saiu do `projeto.md` no detalhe |
| `memoria.mjs` | A conversa recente com o Jean no 17: a resposta curta, sem texto de terceiro na IA dos comandos, e o "pode" de sempre (DEC-318, trava 100) |
| `mensagens_seguidas.mjs` | As mensagens seguidas viram uma só, no 17 e no 21 (DEC-122) |
| `mesma_pessoa.mjs` | A mesma pessoa com outro número (DEC-450, trava 133) |
| `missoes.mjs` | O 17 explica o `sem_manual` (DEC-164); o 41 pergunta "encerro?" da missão parada, e o texto do 30 (DEC-165) |
| `modelos.mjs` | A tabela de modelos (DEC-205) |
| `no_ar.mjs` | A conferência de que o n8n está no ar: o banco fora, o n8n sem resposta e o 22 desligado ficam vermelhos; a Action só lê (DEC-172) |
| `nome_rotulo.mjs` | O nome que é rótulo e a marca uma vez no aviso (DEC-449) |
| `numero_do_jean.mjs` | O número que o Jean passou é uma indicação na conversa, nunca do Google (DEC-501) |
| `numero_fora.mjs` | O número fora do ar |
| `oferta_direta.mjs` | A oferta direta, só na prospecção fria da RXSync (DEC-516, trava 151) |
| `operacao.mjs` | A operação: a cópia diária, o 01 com o banco fora, o vigia e as Actions só na `main` (DEC-144) |
| `ordem_publicacao.mjs` | A ordem da publicação, com o workflow de erro numa corrente de chamadas |
| `ordens.mjs` | As ordens do Jean: a pergunta não confirma, o número com o DDD, o ajuste (DEC-147) |
| `ordens_diretas.mjs` | As ordens diretas no 17 (DEC-406, DEC-407; travas 116, 117 e 119) |
| `painel_whatsapp.mjs` | O resumo do painel pelo WhatsApp do Jean (o 17, DEC-499) |
| `partes.mjs` | O aviso de quem ficou sem a primeira mensagem (DEC-195) |
| `pedido_concreto.mjs` | O pedido concreto, o preço aprovado e quem volta com interesse |
| `pesquisa.mjs` | A pesquisa na internet: o 08 só lê, a ferramenta do 18 e o 17 sem o "pode" (DEC-126) |
| `promessas.mjs` | A promessa vira pendência, e o pedido por e-mail vai ao Jean (DEC-527, trava 160) |
| `proximas.mjs` | O 17 entende "as próximas", manda o `p_proximas` ao banco, põe a busca no briefing e diz quais posições no "pode" (DEC-167) |
| `publicacao.mjs` | A publicação de baixo para cima (DEC-237) |
| `publicar.mjs` | A publicação dos manuais em toda publicação (DEC-138) |
| `publicar_tenta_de_novo.mjs` | A publicação que tenta de novo quando a conexão não abre (DEC-380) |
| `quem_decide.mjs` | Quem decide, indicado pela empresa (DEC-196) |
| `quem_volta.mjs` | Quem volta: as conversas anteriores no bloco de terceiro e o aviso "voltou a escrever" (DEC-140) |
| `recado_avulso.mjs` | O recado avulso a um número novo pelo WhatsApp do Jean (DEC-125) e o 10 marcando por onde veio o pedido, o Projeto ou o WhatsApp (DEC-169) |
| `recado_marcado.mjs` | O recado com dia e hora marcados (DEC-568, trava 170): os campos no 10, a recusa no 17, a ordem no 22 e o aviso do 30 |
| `registro.mjs` | O registro do preço no 21: os campos só no orçamento, o preço só com "claro" e a `registrar_proposta` depois da resposta (DEC-175) |
| `resposta_do_contato.mjs` | O aviso de que o contato respondeu (DEC-353) |
| `respostas_oficiais.mjs` | O PR automático das respostas oficiais (DEC-507) |
| `retida_duas_vezes.mjs` | A resposta retida duas vezes (DEC-470, trava 142) |
| `retomada.mjs` | A retomada e a reunião por marca (DEC-260) |
| `retornos.mjs` | Os retornos e o acompanhamento do CRM (DEC-182 a DEC-184) |
| `reuniao_oferece.mjs` | A reunião pelos horários livres do Jean (DEC-384) |
| `revisora.mjs` | A Revisora (DEC-215, DEC-233, DEC-236) |
| `robustez.mjs` | O 30 avisa com o banco fora; o 22 marca antes de mandar e guarda o id e o LID; o 20 casa o LID do mesmo jeito (DEC-120) |
| `saida_negocio.mjs` | O pessoa.saiu de volta ao negócio (DEC-279) |
| `segurar.mjs` | A "Segurar a conversa" do 18 (fixa, pela credencial da leitura, só protege; reprovada fora do 18), a espera da resposta ao lead quente no 21 e a releitura no 22, com o "reescrever" de volta ao 21 (DEC-323, DEC-324) |
| `sim_e_ajuste.mjs` | O aviso sem "Maria Luísa." e o sim claro, o ajuste e o "não" da ordem que espera o "pode" (DEC-123, DEC-124) |
| `sim_fraco.mjs` | O sim fraco e o joinha: o 17 manda ao banco se o sim é forte, pergunta de novo e anota a mensagem ao Jean; no 20, a reação de joinha só do Jean (DEC-154, DEC-155) |
| `situacao_da_rxsync.mjs` | A situação da clínica antes de toda iniciativa da RXSync (DEC-530) |
| `soltar_quem_saiu.mjs` | O soltar de uma retida para quem já saiu, com o motivo em frase de gente (DEC-371) |
| `liberar_contato.mjs` | As escaladas e o "liberar contato" (DEC-227, DEC-241) |
| `tempo.mjs` | A noção de tempo no 21 e no 17 (DEC-139) |
| `tempo_de_pessoa.mjs` | O tempo de pessoa no 21: a pergunta parecida com uma dos últimos 15 minutos sai, a resposta ganha o tempo de pessoa (DEC-173) |
| `terceiros.mjs` | O "pode" de missão nova com os finais dos números; o nome que veio de fora fora das instruções da IA, no 17 e no 21 (DEC-121) |
| `texto_fixo.mjs` | O corte do texto fixo que vai à IA, sem perder regra (DEC-576) |
| `tom.mjs` | O acabamento do tom, igual no 21 e no 17 (DEC-143, DEC-149) |
| `troca_do_numero.mjs` | A troca do número (DEC-261) |
| `trocar_modelo.mjs` | A troca de modelo (72, 73, 06 e 30) |
| `valor_vazio.mjs` | O valor vazio nas consultas, com o NULLIF antes do tipo (DEC-498) |
| `vendas.mjs` | A ficha de passagem da venda e o aviso com o checklist (DEC-128, DEC-137) |
| `prova_do_github.mjs` | A prova do GitHub no 91 (DEC-630, trava 174), com um par de chaves de teste: as duas marcas passam; a assinatura, o emissor, o destino, o prazo e o formato errados não; o token não sai do cabeçalho; e o vigia |
| `um_conector.mjs` | O conector único (DEC-628, trava 173): o 18 só com o login; os 16 comandos cada um com a sua ferramenta e só a origem fixa e o pedido; nenhum comando com porta própria; o resultado e a recusa voltam ao Projeto |
| `versoes_das_funcoes.mjs` | A conferência das versões das funções (DEC-585) |
