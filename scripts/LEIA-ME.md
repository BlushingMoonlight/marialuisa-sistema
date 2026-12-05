# Scripts

Os scripts de apoio, cada um explicando no topo o que faz e como rodar. Para quem mexe no pipeline e para o revisor.
Os de publicação e cópia vêm do `toada-sistema`, com as diferenças da Maria Luísa (DEC-037, DEC-071).

| Script | O que faz | Onde roda |
| --- | --- | --- |
| `verificar.mjs` | Os documentos: links, títulos, DEC e Q, nenhum segredo nem dado de terceiro, nada visual em `docs/fluxo/`, os manuais, os manuais e os conjuntos de teste dos papéis, e o travado (o PR que muda o que está em `travados.json` diz "travado" no título, trava 67) | Action "Verificar", em todo PR |
| `travados.json` | A lista do que está travado (DEC-204, DEC-231): o que só muda por PR com "travado" no título | Lida pelo `verificar.mjs` |
| `conferir_n8n.mjs` | Os arquivos de `n8n/` (nome, "não guardar" no sucesso, no erro e no manual, o 01 como workflow de erro, o marcador dos caminhos, o "Criar o aplicador" igual ao 001, as regras de `regras_n8n.mjs`, todo sub-workflow com `"active": true`, DEC-113) e de `sql/` (nome, cabeçalho, os dois `SET LOCAL`, sem `BEGIN`/`COMMIT` nem `$1`) | Actions "Conferir n8n e SQL", "Publicar no banco e no n8n" e "Cópia diária do n8n" |
| `regras_n8n.mjs` | As regras de perigo ("Available in MCP" só nos 10 a 16, no 19, no 50, no 54 e no 60, a leitura só no 18 e no 17, a SerpAPI e a credencial dela só no 07 e no 08, nenhum Google nem credencial OAuth2, o 18 só com as três leituras (o estado, a conversa e o CRM), a "Buscar empresas" (o 07) e a "Pesquisar na internet" (o 08), as variáveis, os endereços de `hosts_permitidos.json`, a chave geral da Evolution, os nós de código) e quem cita o quê | Usado pelo `conferir_n8n.mjs` e pelo `vigiar_n8n.mjs` |
| `texto_cru.mjs` | Gera o `manuais/projeto.txt`, as instruções do Projeto em texto cru para o Jean colar (`--gravar`; DEC-096) | No PR que muda o `manuais/projeto.md`; o `verificar.mjs` confere |
| `hosts_permitidos.json` | Os endereços que os workflows podem chamar; só muda por PR | Lido pelo `regras_n8n.mjs` |
| `credenciais.json` | As credenciais do n8n dela: o nome, o tipo e o id (nunca o valor), que os workflows citam (DEC-079) | Lido pelo `conferir_n8n.mjs` |
| `../testes/n8n/actions.mjs` | As regras do GitHub Actions econômico em todas as Actions (ADR 0016, DEC-269): limite de tempo em todo job, o push novo cancela a rodada velha do PR (menos a publicação e a cópia), o Verificar sem `paths`, nenhuma rotina mais frequente que de hora em hora e o motivo da frequência no topo | Action "Conferir n8n e SQL" |
| `../testes/n8n/caderno_vendas.mjs` | O caderno de vendas (DEC-270): cada lição com os campos, num manual, no pedido do 21 quando é de conversa e com o caso no conjunto da Maria; o retorno (L-010) e a abertura do roteiro (L-002) conferidos no texto; nenhum dado de terceiro no caderno | Action "Conferir n8n e SQL" |
| `../testes/n8n/comparacao.mjs` | Testa a comparação do git com o n8n (a do "Publicar" e a do vigia) com o 30, o 04 e o 05 de verdade | Action "Conferir n8n e SQL" |
| `../testes/n8n/chamados.mjs` | Testa que todo sub-workflow fica ligado no arquivo, na publicação e no vigia (DEC-113), que o 51 e o 53 saíram e ninguém os chama, que nenhum workflow cita o Google, e que o 21 anota o pedido de horário como recado (DEC-114) | Action "Conferir n8n e SQL" |
| `../testes/n8n/robustez.mjs` | O 30 avisa com o banco fora; o 22 marca antes de mandar e guarda o id e o LID; o 20 casa o LID do mesmo jeito (DEC-120) | Action \"Conferir n8n e SQL\" |
| `../testes/n8n/terceiros.mjs` | O \"pode\" de missão nova com os finais dos números; o nome que veio de fora fora das instruções da IA, no 17 e no 21 (DEC-121) | Action \"Conferir n8n e SQL\" |
| `../testes/n8n/mensagens_seguidas.mjs` | As mensagens seguidas viram uma só, no 17 e no 21 (DEC-122) | Action "Conferir n8n e SQL" |
| `../testes/n8n/sim_e_ajuste.mjs` | O aviso sem "Maria Luísa." e o sim claro, o ajuste e o "não" da ordem que espera o "pode" (DEC-123, DEC-124) | Action "Conferir n8n e SQL" |
| `../testes/n8n/recado_avulso.mjs` | O recado avulso a um número novo pelo WhatsApp do Jean (DEC-125) e o 10 marcando por onde veio o pedido, o Projeto ou o WhatsApp (DEC-169) | Action "Conferir n8n e SQL" |
| `../testes/n8n/pesquisa.mjs` | A pesquisa na internet: o 08 só lê, a ferramenta do 18 e o 17 sem o "pode" (DEC-126) | Action "Conferir n8n e SQL" |
| `../testes/n8n/publicar.mjs` | A publicação dos manuais em toda publicação (DEC-138) | Action "Conferir n8n e SQL" |
| `../testes/n8n/vendas.mjs` | A ficha de passagem da venda e o aviso com o checklist (DEC-128, DEC-137) | Action "Conferir n8n e SQL" |
| `../testes/n8n/tempo.mjs` | A noção de tempo no 21 e no 17 (DEC-139) | Action "Conferir n8n e SQL" |
| `../testes/n8n/quem_volta.mjs` | Quem volta: as conversas anteriores no bloco de terceiro e o aviso "voltou a escrever" (DEC-140) | Action "Conferir n8n e SQL" |
| `../testes/n8n/indicacao.mjs` | Quem chega por indicação na secretária (DEC-141) | Action "Conferir n8n e SQL" |
| `../testes/n8n/esquecer.mjs` | O "esquece o fulano": o "pode" no 17 e o 54 (DEC-142) | Action "Conferir n8n e SQL" |
| `../testes/n8n/tom.mjs` | O acabamento do tom, igual no 21 e no 17 (DEC-143, DEC-149) | Action "Conferir n8n e SQL" |
| `../testes/n8n/operacao.mjs` | A operação: a cópia diária, o 01 com o banco fora, o vigia e as Actions só na `main` (DEC-144) | Action "Conferir n8n e SQL" |
| `../testes/n8n/conversas.mjs` | As conversas: a IA que falha não perde a mensagem, o áudio, a retomada (DEC-145) | Action "Conferir n8n e SQL" |
| `../testes/n8n/ordens.mjs` | As ordens do Jean: a pergunta não confirma, o número com o DDD, o ajuste (DEC-147) | Action "Conferir n8n e SQL" |
| `../testes/n8n/injecao.mjs` | Os textos de terceiro: as marcas, as linhas forjadas, a busca e a pesquisa (DEC-148) | Action "Conferir n8n e SQL" |
| `../testes/n8n/sim_fraco.mjs` | O sim fraco e o joinha: o 17 manda ao banco se o sim é forte, pergunta de novo e anota a mensagem ao Jean; no 20, a reação de joinha só do Jean (DEC-154, DEC-155) | Action "Conferir n8n e SQL" |
| `../testes/n8n/no_ar.mjs` | A conferência de que o n8n está no ar: o banco fora, o n8n sem resposta e o 22 desligado ficam vermelhos; a Action só lê (DEC-172) | Action "Conferir n8n e SQL", em todo PR que mexe em `n8n/` ou nos scripts |
| `../testes/n8n/tempo_de_pessoa.mjs` | O tempo de pessoa no 21: a pergunta parecida com uma dos últimos 15 minutos sai, a resposta ganha o tempo de pessoa (DEC-173) | Action "Conferir n8n e SQL", em todo PR que mexe em `n8n/` ou nos scripts |
| `../testes/n8n/conversa.mjs` | Como uma pessoa conversa no 21: uma pergunta por vez no orçamento, o desconto só com a ordem do briefing, o agradecimento sem repetir e só depois do preço, frase inteira, sem cortar número (DEC-174) | Action "Conferir n8n e SQL", em todo PR que mexe em `n8n/` ou nos scripts |
| `../testes/n8n/registro.mjs` | O registro do preço no 21: os campos só no orçamento, o preço só com "claro" e a `registrar_proposta` depois da resposta (DEC-175) | Action "Conferir n8n e SQL", em todo PR que mexe em `n8n/` ou nos scripts |
| `../testes/n8n/depois_da_missao.mjs` | Quem volta depois da missão: a regra do fim no 21 (uma resposta curta, depois só a cortesia vazia ou o "passo para o Jean"), nada muda sem a marca, e o aviso do 30 (DEC-178) | Action "Conferir n8n e SQL", em todo PR que mexe em `n8n/` ou nos scripts |
| `../testes/n8n/ia_reserva.mjs` | A OpenAI no lugar do Claude depois de 2 erros que não são de crédito, com o aviso uma vez por dia, e o fim do aviso dos 80% no 06 e no 30 (DEC-160, DEC-161) | Action "Conferir n8n e SQL" |
| `../testes/n8n/falhas.mjs` | O 01 de hora em hora: a falha que continua (a cada 6 horas), a que voltou a funcionar e os comandos demais numa hora, e os textos do 30 (DEC-162, DEC-163) | Action "Conferir n8n e SQL" |
| `../testes/n8n/missoes.mjs` | O 17 explica o `sem_manual` (DEC-164); o 41 pergunta "encerro?" da missão parada, e o texto do 30 (DEC-165) | Action "Conferir n8n e SQL" |
| `../testes/n8n/proximas.mjs` | O 17 entende "as próximas", manda o `p_proximas` ao banco, põe a busca no briefing e diz quais posições no "pode" (DEC-167) | Action "Conferir n8n e SQL" |
| `../testes/n8n/fotos.mjs` | O 21 guarda a foto e manda até 3 ao 06, com a regra de responder como quem olhou; o 06 põe até 3 imagens no pedido ao Claude e à OpenAI; o 01 apaga a que sobrou (DEC-168) | Action "Conferir n8n e SQL" |
| `vigiar_n8n.mjs` | Desliga o workflow vivo que cair numa regra de perigo e acusa o que difere do git (o sub-workflow, esperado sempre ligado, DEC-113); fica vermelho com a lista vazia, o workflow que sumiu do n8n e o nome repetido; com a última publicação da `main` sem ficar verde, o diferente do git só avisa (DEC-144) | Action "Vigiar o n8n", de 2 em 2 horas, das 7h às 21h |
| `conferir_no_ar.mjs` | A Action "Conferir se o n8n está no ar", de hora em hora no horário dela (das 7h às 19h de segunda a sexta e das 7h às 12h no sábado, DEC-269): o `/healthz/readiness` do n8n, a lista de workflows pela API e o 20, o 21 e o 22 ligados; fica vermelha se algo falta, e o GitHub manda e-mail ao Jean; só lê (DEC-172) | Action "Conferir se o n8n está no ar", de hora em hora no horário dela |
| `despublicar_n8n.mjs` | Desliga e arquiva no n8n o workflow cujo arquivo saiu da pasta `n8n/` no push (pelo id, ou pelo nome único; nunca o 00, o 01 nem um chamado; DEC-114) | Action "Publicar no banco e no n8n", passo 5 |
| `publicar_n8n.mjs` | Publica os workflows pela API do n8n (`--infra`, `--resto`, `--diferentes`, `--trocar`), mantendo o caminho vivo de cada gatilho; de baixo para cima (quem é chamado liga antes de quem chama), com nova tentativa para o que o n8n recusou ligar (DEC-237; teste em `testes/n8n/publicacao.mjs`) | Action "Publicar no banco e no n8n" |
| `aplicar_sql.mjs` | Manda cada arquivo de `sql/` ao workflow 00, com o resumo (SHA-256); para no primeiro erro | Action "Publicar no banco e no n8n" |
| `publicar_manuais.mjs` | Manda os manuais ao workflow 03, com o commit de origem; na publicação, todos, sempre (`--todos`, DEC-138) | Action "Publicar no banco e no n8n", passo 4 |
| `n8n_00.mjs` | Fala com o 00 e o 03: o `DEPLOY_TOKEN` e a prova do GitHub (OIDC) | Usado pelos dois acima |
| `n8n_api.mjs` | A API do n8n, os nomes que viram códigos, a ordem de publicação, a comparação com o vivo e o marcador dos caminhos | Usado pelos de publicação, cópia e vigia |
| `backup_n8n.mjs` | Copia todos os workflows do n8n para `n8n/`, com o caminho dos gatilhos trocado pelo marcador e os workflows chamados e o de erro de volta pelo nome; não muda o "ligado" de arquivo que já existe e não apaga arquivo (DEC-144) | Action "Cópia diária do n8n" |
| `conferir_publicacao.mjs` | Antes da cópia: para se alguma publicação desde a última cópia não terminou, ou não ficou verde sem uma verde depois; a coberta por uma verde ainda para se o push dela arquivou ou renomeou um workflow, trocou um caminho ou tirou um parâmetro ou uma configuração de um workflow (DEC-250) | Action "Cópia diária do n8n" |
| `testar_banco.sh` | Monta um Postgres de teste igual ao passo 1.1, aplica os `sql/` duas vezes e roda `testes/banco/` | Action "Testar o banco" e no computador |
