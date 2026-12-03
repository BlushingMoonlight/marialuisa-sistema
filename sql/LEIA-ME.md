# SQL

O banco da Maria Luísa: o banco `ml` no Postgres do projeto `ml` do Dokploy, com o esquema `ml` e o `ml_n8n` como dono
(DEC-064). Para quem muda o banco e para o revisor. Arquivos numerados `NNN_assunto.sql`.

- Sempre o próximo número livre. **Um arquivo aplicado nunca é editado:** para corrigir, crie outro.
- Cada arquivo começa com um cabeçalho (o que é, quem usa, se pode rodar de novo) e tem um comentário por coluna; use
  `IF NOT EXISTS` e `CREATE OR REPLACE`.
- Os dois primeiros comandos são `SET LOCAL lock_timeout = '5s';` e `SET LOCAL statement_timeout = '60s';`.
- Sem `BEGIN`/`COMMIT` (o arquivo inteiro já roda numa transação) e sem `$1`, `$2`... fora de uma função com nome nos
  parâmetros. Use `$fn$` no corpo das funções e `SET search_path = ml, pg_catalog, pg_temp` em cada uma.
- **A regra fica no banco** (DEC-037, DEC-040): cada trava que o banco segura é uma função, com o teste dela em
  [`testes/banco/`](../testes/banco/LEIA-ME.md), no mesmo PR.
- Dados de terceiros: nenhum dado de verdade em exemplo, comentário ou teste (trava 20).

## Como um arquivo chega ao banco (DEC-037)

```mermaid
flowchart LR
    M["Merge na main<br/>com sql/ novo"] --> A["Action: Publicar no banco e no n8n"]
    A -->|"o token e a prova do GitHub"| W["Workflow 00<br/>Aplicar SQL (GitHub)"]
    W --> F["ml.aplicar_sql<br/>uma transação, uma vez só"]
    F --> T[("ml.sql_aplicados")]
```

1. No Merge, a Action manda ao 00, em ordem, cada arquivo, com o resumo (SHA-256) do texto.
2. O 00 confere o token (a credencial "Token do deploy (GitHub)") e a prova do GitHub (OIDC) de que o pedido vem da
   Action na `main`; **sem a prova, recusa sempre**, mesmo com o token (DEC-037). Depois chama a `ml.aplicar_sql`: o
   arquivo roda inteiro ou nada e fica anotado.
3. Arquivo já aplicado não roda de novo; se mudou depois de aplicado, a Action avisa (amarelo) e não roda.

**O primeiro arquivo:** o `001_sistema.sql` cria a própria `ml.aplicar_sql`. Enquanto ela não existe, o 00 aceita só o
`001`: primeiro cria só a `ml.sql_aplicados` e a `ml.aplicar_sql`, com o mesmo texto deste arquivo (o nó "Criar o
aplicador"; o `scripts/conferir_n8n.mjs` confere que o texto é igual), e depois manda o 001 por ela.

## Passo zero: o banco, os usuários e o esquema (fora dos `sql/`)

O 00 precisa de um usuário para entrar no banco antes de existir qualquer arquivo. Por isso o banco `ml`, o `ml_n8n`, o
`ml_leitura` e o esquema `ml` são criados à mão, uma vez, pelo Jean, no terminal do contêiner do Postgres do projeto
`ml` ([plano da Fase 2](../docs/fase2/plano.md), passo 1.1). As senhas ficam só nas credenciais do n8n e no Bitwarden.
O `002` dá ao `ml_leitura` só o `EXECUTE` nas duas funções de leitura (DEC-066), e o `054`, na terceira, a `ler_crm` (DEC-185); por isso o passo 1.1 vem antes do
primeiro Merge.

## Os arquivos

| Arquivo | O que cria |
| --- | --- |
| [001_sistema.sql](001_sistema.sql) | `sql_aplicados`, `estado_workflows`, `falhas`, `estado_geral`, `manuais`, `ia_config`, `uso_ia`, `ciclo_ia` e as funções do 00 a 05 e da IA (`aplicar_sql`, `registrar_falha`, `marcar_rodada`, `marcar_numero`, `marcar_reserva`, `marcar_ia_parada`, `publicar_manual`, `ler_manual`, `ciclo_de`, `somar_uso`, `limpeza_diaria`) |
| [002_orcamento.sql](002_orcamento.sql) | As tabelas da missão de orçamento e uma função por trava: `normalizar_numero`, `janela_valida`, `dentro_da_janela`, `criar_missao`, `aprovar_lote`, `encerrar_missao`, `fechar_encerradas`, `parar_tudo`, `mudar_avisos`, `mudar_nao_responder`, `criar_ordem_pendente`, `confirmar_ordem`, `conferir_entrada`, `conferir_saida`, `registrar_ignorado`, `anotar_citados`, `registrar_saida`, `pode_confirmar_saida`, `liberar_envio`, `comparar`, `gravar_parecer`, as duas leituras (`ler_estado`, `ler_conversa`) e a `limpeza_diaria` dos 6 meses |
| [003_avisos.sql](003_avisos.sql) | Nenhuma tabela: `canal_do_aviso` e `registrar_aviso` (o 30), `conferir_numero` (o 04) e `mensagens_sem_resposta_ia` (o 05) |
| [004_comandos.sql](004_comandos.sql) | A coluna `comandos.recusas`; `recusar_comando`, `enfileirar_lote`, `comando_criar_missao` (o 10) e `comando_pausar_missao` (o 12); a `ler_estado` com as recusas (DEC-080) |
| [005_conversas.sql](005_conversas.sql) | As colunas `mensagens.tentativas` e `tentou_em`; `texto_fixo`, `enfileirar_resposta`, `receber_mensagem` (o 20), `contexto_da_resposta`, `gravar_resposta`, `marcar_sem_resposta_ia` (o 21), `fila_para_enviar`, `marcar_enviada`, `falha_no_envio` (o 22), `contatos_para_lembrar` (o 23); a `ler_conversa` com o estado de cada mensagem (DEC-083) |
| [006_ordens_e_reserva.sql](006_ordens_e_reserva.sql) | Nenhuma tabela: liga a reserva até a chave do Claude (DEC-084); `retomar_sem_resposta_ia` (o 05) e `ponto_dos_comandos` e `resultado_do_comando` (o 17, DEC-085) |
| [007_parecer.sql](007_parecer.sql) | Nenhuma tabela: `pedir_parecer` (o 14) e `dados_do_parecer` (o 40: o que a IA lê e, à parte, as citações; DEC-087) |
| [008_prazos_e_resumo.sql](008_prazos_e_resumo.sql) | Nenhuma tabela: `vigiar_prazos` (o 41), `missoes_para_resumo` (o 31) e `aviso_vai_agora` (o 30; DEC-088) |
| [009_janela_e_digitando.sql](009_janela_e_digitando.sql) | A coluna `mensagens.enviando_em`; `e_resposta` e a `liberar_envio` com a janela só para a iniciativa (as respostas presas saem na hora), a `gravar_resposta` com o lembrete só a quem nunca escreveu, a `fila_para_enviar` com uma por contato em cada rodada, `pode_reavaliar`, `tempo_digitando` (o 22), `mudar_janela` (o 19) e a ordem `mudar_janela` em `ordens_pendentes` (DEC-093, DEC-094) |
| [010_ordens_na_hora.sql](010_ordens_na_hora.sql) | Nenhuma tabela: `limpar_sinais`, `sai_na_hora` e a `liberar_envio` com a ordem do Jean na hora, a `fila_para_enviar` da mais velha para a mais nova e com o texto limpo, `mensagem_repetida`, `ordem_repetida`, `descartar_pendentes`, a `criar_ordem_pendente` sem a mensagem repetida, `confirmar_ultima_ordem` (o "pode" sem código), a `comando_criar_missao` com a `mensagem_repetida` e o recado liberado, `envios_da_ordem` (o 17), `antes_de_mandar` (o 22), `descartar_repetidas` e o acerto da missão 1 (DEC-097 a DEC-099) |
| [011_prospeccao.sql](011_prospeccao.sql) | `roteiros` (o roteiro do nicho, com versões) e `sem_interesse`; as colunas `missoes.negocio`, `apelido`, `ritmo_prospeccao`, `roteiro_id` e `contatos.versao`, e os estados `interessado`, `lead` e `sem_interesse`; `nome_da_missao`, `texto_fixo_da_missao`, `tem_saida`, `guardar_roteiro`, `dividir_aberturas`, `numeros_da_prospeccao`, `ritmo_valido`, `ritmo_segura`; e, com a prospecção, a `receber_mensagem`, a `liberar_envio`, a `fila_para_enviar`, a `contexto_da_resposta`, a `gravar_resposta`, a `comando_criar_missao`, a `vigiar_prazos`, a `aviso_vai_agora` e a `ler_estado` (DEC-101 a DEC-106) |
| [012_busca.sql](012_busca.sql) | `buscas` (a pesquisa de empresas pelo WhatsApp, 7 dias); `guardar_busca` e `preparar_prospeccao` (o 17; DEC-109) |
| [013_secretaria.sql](013_secretaria.sql) | `recados` (6 meses) e a origem `procurou_o_jean`; `secretaria_ligada`, `criar_secretaria`, `entrar_na_secretaria`, `receber_e_atender` (o 20) e `gravar_recado` (o 21); os estados, as respostas fixas, o resumo, os 7 dias e os recados na leitura (DEC-110, trava 39) |
| [014_lembretes_e_agenda.sql](014_lembretes_e_agenda.sql) | `lembretes` (30 dias depois de dados), `agenda_config` (as regras da agenda e a agenda "Maria Luísa") e `marcacoes` (6 meses); `comando_lembrete` (o 50), `lembretes_devidos` e `marcacoes_vencidas` (o 52), `agenda_regras` (o 53), `pedir_marcacao` (o 21), `decidir_marcacao` e `marcacao_feita` (o 51); a ordem `confirmar_marcacao` com o "pode"; os lembretes e as marcações na leitura (DEC-111, trava 40). A marcação, o 51 e o 53 saíram com o 015 (DEC-114) |
| [015_agenda_no_projeto.sql](015_agenda_no_projeto.sql) | A agenda só pelo Projeto (DEC-114): saem as funções da marcação e das regras da agenda, e as tabelas `marcacoes` e `agenda_config` só se vazias; a `pedir_marcacao` e a `marcacoes_vencidas` vazias, só para a troca; o recado do Jean na secretária (`comando_criar_missao`); a leitura sem as marcações |
| [016_teto_de_respostas.sql](016_teto_de_respostas.sql) | `tetos_avisados`; `passou_do_teto` e `avisar_teto`: o teto de 20 respostas por contato por hora e 60 por dia, com um aviso por dia (DEC-115, trava 41) |
| [017_palavras_fixas.sql](017_palavras_fixas.sql) | A `conferir_entrada` e a `conferir_saida` com as listas da revisão (a saída, o fechar, o \"é IA\"); `saida_pela_ia` e `sinais_da_resposta`: os sinais da IA, só a favor da segurança (DEC-118) |
| [018_nomes_emojis_e_sinais.sql](018_nomes_emojis_e_sinais.sql) | O Toada na `nomes_fechados`; a `conferir_saida` com mais emojis e a `limpar_sinais` com mais sinais (DEC-119) |
| [019_envio_e_lid.sql](019_envio_e_lid.sql) | `mensagens.evolution_id`, `contatos.lid_hmac` e `sem_numero_avisados`; `reservar_envio`, `marcar_enviada` com o id e o LID, `falha_no_envio` com o envio incerto, `envios_presos`, `numero_pelo_lid` e `avisar_sem_numero` (a reserva pela `tentou_em`, sem estado novo; DEC-120) |
| [020_nome_de_terceiro.sql](020_nome_de_terceiro.sql) | A `ler_estado` marca também o nome do contato que veio de pesquisa como texto de terceiro (DEC-121, trava 23) |
| [021_mensagens_seguidas.sql](021_mensagens_seguidas.sql) | `pedacos_do_jean` (um dia); `guardar_pedaco` e `juntar_pedacos`: os pedaços seguidos do Jean viram uma ordem só; `quem_responde`: qual execução responde ao contato depois do silêncio (DEC-122) |
| [022_sim_e_ajuste.sql](022_sim_e_ajuste.sql) | `ordem_esperando` (o ajuste lê a ordem sem descartá-la) e `recusar_ultima_ordem` (o "não") (DEC-124) |
| [023_recado_avulso.sql](023_recado_avulso.sql) | `preparar_recado_avulso` e a `comando_criar_missao` com o recado a um número novo, pela secretária, com a origem "indicação do Jean" (DEC-125) |
| [024_tom.sql](024_tom.sql) | O guia de tom (DEC-127): `mensagens.parte_de`; `limpar_tom` (só na resposta da IA); a `enfileirar_resposta` em até três mensagens; a `sinais_da_resposta`, a `passou_do_teto` e a `fila_para_enviar` com as partes juntas |
| [025_vendas.sql](025_vendas.sql) | `fichas_passagem` (6 meses) e `gravar_ficha` (DEC-137); `conferir_venda` (trava 42) e a `fila_para_enviar` com ela; a `contexto_da_resposta` com o manual de vendas e o do negócio na prospecção (DEC-128) |
| [026_tempo.sql](026_tempo.sql) | A `contexto_da_resposta` com o momento exato de cada mensagem ("em"), para a noção de tempo (DEC-139) |
| [027_quem_volta.sql](027_quem_volta.sql) | `historico_do_numero`; a `receber_e_atender` com o aviso "voltou a escrever"; a `contexto_da_resposta` com as conversas anteriores na secretária (DEC-140) |
| [028_indicacao.sql](028_indicacao.sql) | A origem "indicação de terceiro" e `contatos.negocio_interesse`; `marcar_indicacao`; a `contexto_da_resposta`, a `gravar_resposta`, a `gravar_ficha`, a `conferir_venda` e a `fila_para_enviar` com a venda na secretária por indicação; a `ler_estado` com a marca do nome (DEC-141) |
| [029_esquecer.sql](029_esquecer.sql) | O "esquecer": `ver_esquecer`, `pedir_esquecer`, `esquecer_contato`, `esquecer_pelo_codigo` (saiu no 043, DEC-170), `terminar_esquecimentos`; a `confirmar_ultima_ordem` com o código e a `limpeza_diaria` que termina o esquecer (DEC-142) |
| [030_conversas.sql](030_conversas.sql) | As conversas sem resposta para sempre, a fixa nos 9 segundos, a resposta velha uma vez por contato, o lembrete, a reserva na hora de mandar, o agradecimento na missão pausada, a reabertura da secretária e a limpeza (DEC-145) |
| [031_palavras.sql](031_palavras.sql) | As palavras fixas só no que é dirigido a ela, a saída com mais jeitos, as conferências de saída e de venda mais amplas, os sinais parecidos, as respostas fixas com o artigo, a fixa com a resposta vazia (DEC-146) |
| [032_ordens.sql](032_ordens.sql) | O "não" do WhatsApp sem a ordem de esquecer do Projeto (DEC-147) |
| [033_terceiros.sql](033_terceiros.sql) | A "Ler estado" com as condições e o parecer marcados e sem o esquecido; o código do esquecer cai depois de três erros (DEC-148) |
| [034_tom.sql](034_tom.sql) | A `limpar_tom` sem as aberturas de molde, com uma exclamação só e as linhas soltas numa frase (DEC-149) |
| [035_tirar_a_agenda.sql](035_tirar_a_agenda.sql) | Saem as três funções vazias da agenda que o 015 deixou para a troca (DEC-114, DEC-150) |
| [036_sim_fraco.sql](036_sim_fraco.sql) | `ultima_ao_jean` (a última mensagem do 17 ao Jean, sem o texto), `anotar_ao_jean`, `pode_foi_a_ultima` e a `confirmar_ultima_ordem` com o sim forte ou fraco (DEC-154, DEC-155) |
| [037_reserva_por_mensagem.sql](037_reserva_por_mensagem.sql) | A OpenAI responde a mensagem que o Claude não conseguiu, com o aviso uma vez por dia (`avisar_claude_falhou`, DEC-160); sai o aviso dos 80%: o valor de `ia_config.creditos_usd` (a coluna fica vazia), a tabela `ciclo_ia` e o `avisar_80` da `somar_uso` (DEC-161) |
| [038_falhas_e_comandos.sql](038_falhas_e_comandos.sql) | `falhas.avisada_em` e a `vigiar_falhas_e_comandos` do 01, de hora em hora: a falha que continua avisa a cada 6 horas, a que não se repete há 6 horas voltou a funcionar (DEC-162), e mais de 20 comandos numa hora avisam uma vez por hora (DEC-163) |
| [039_missoes.sql](039_missoes.sql) | A `comando_criar_missao` recusa a prospecção de um negócio sem manual (`sem_manual`, DEC-164); `missoes.perguntou_encerrar_em`, a `ultimo_movimento` e a `missoes_paradas` do 41: a missão parada há 5 dias faz o Jean receber "encerro?", a cada 5 dias (DEC-165) |
| [040_proximas_da_busca.sql](040_proximas_da_busca.sql) | `buscas.ate_onde`; a `preparar_prospeccao` com o `p_proximas` (as próximas de onde a busca parou, sem travar numa janela sem WhatsApp), a `andar_busca` (só para a frente, até o fim da lista) e a `comando_criar_missao` que avança a busca quando a prospecção abre ou quando todas as empresas são recusadas (DEC-167) |
| [041_fotos_da_vez.sql](041_fotos_da_vez.sql) | `fotos_da_vez` (a foto do contato só até a resposta, até 3); `guardar_foto`, `tirar_fotos_da_vez` e `apagar_fotos_velhas` (DEC-168) |
| [042_recado_avulso_pelo_projeto.sql](042_recado_avulso_pelo_projeto.sql) | A `preparar_recado_avulso` com o detalhe da origem que diz por onde o Jean pediu, pelo Projeto ou pelo WhatsApp dele, e que recusa pelo Projeto o número que apareceu numa conversa (DEC-169) |
| [043_sem_codigos.sql](043_sem_codigos.sql) | Nenhum código de confirmação (DEC-170): saem a `esquecer_pelo_codigo`, a `confirmar_ordem`, a `aprovar_lote` pelo código e a `novo_codigo_lote`; a `aprovar_lote` pelo número do lote; a `conferir_esquecer` (o "ver" do 54, sem guardar nada) e a `esquecer` (o "apagar", que confere o final do número, `contato_nao_confere`); a `esquecer_contato` deixa a ordem de esquecer usada só com "feito"; as ordens sem código e sem a ordem à parte do Projeto; as colunas `lotes.codigo` e `ordens_pendentes.codigo` ficam vazias e sem uso. **Apaga dado:** os códigos, as ordens de esquecer do Projeto, os `comandos` recusados por código e os `avisos` `esquecer_pedido` |
| [044_esquecer_sim_forte.sql](044_esquecer_sim_forte.sql) | A `confirmar_ultima_ordem` só confirma o esquecer com o sim forte escrito; o sim fraco e o joinha devolvem `so_sim_forte`, e a ordem continua esperando (DEC-171) |
| [045_fiquei_fora.sql](045_fiquei_fora.sql) | A `ver_se_fiquei_fora`: o 22 anota a rodada e, se a anterior foi há 15 minutos ou mais, avisa o Jean de que ela ficou fora do ar, com o começo e o fim (DEC-172) |
| [046_tempo_de_pessoa.sql](046_tempo_de_pessoa.sql) | `mensagens.sai_depois_de`; a `silencio_segundos` (de 40 a 55 segundos sem mensagem nova, de 55 a 63 com áudio), a `tirar_respostas_na_fila` (a resposta que não saiu dá lugar à nova), a `dar_um_tempo` (o tempo de pessoa, variado) e a `fila_para_enviar` do 030 que espera esse tempo (DEC-173) |
| [047_registro_do_preco.sql](047_registro_do_preco.sql) | O preço só entra certo (DEC-175): `campos_extraidos` ganha `cobre`, `frete`, `fora_do_pedido` e `nao_atende`; o estado `nao_atende`; a `registrar_proposta` (a proposta corrigida sai do registro, quem não atende fica inativo com o motivo, sem preço não há proposta recebida); a `comparar` do 002 com o menor preço só dentro do pedido e quem não atende à parte; a `ler_estado` do 033 com os campos novos; a `vigiar_prazos` do 011, com quem não atende como resposta final; a `missoes_para_resumo` do 013, com quem não atende à parte |
| [048_fila_depois_da_pausa.sql](048_fila_depois_da_pausa.sql) | `missoes.retomada_em` e o gatilho `anotar_retomada` (a hora da volta da pausa ou do parecer); a `fila_para_enviar` do 046, em que a resposta da IA escrita antes da volta é velha: volta ao 21, ou só sai da fila se já há uma nova; a parte de uma resposta cuja primeira já saiu sai inteira (DEC-176) |
| [049_abertura_sem_saida.sql](049_abertura_sem_saida.sql) | A `comando_criar_missao` do 040 sem a conferência da saída na abertura e na rodada nova da prospecção; a `ml.tem_saida` sai (DEC-177, trava 31) |
| [050_depois_da_missao.sql](050_depois_da_missao.sql) | Quem volta depois da missão não cai na secretária: `mensagens.depois_da_missao`, a `contato_depois_da_missao`, a `so_cortesia`, a `ja_respondeu_depois`, a `receber_depois_da_missao` e a `gravar_depois_da_missao`; a `receber_mensagem` do 016, a `contexto_da_resposta`, a `gravar_resposta`, a `liberar_envio`, a `reservar_envio` e a `retomar_sem_resposta_ia` do 030 e a `sinais_da_resposta` do 031 com esse caminho (DEC-178, trava 47) |
| [051_crm_base.sql](051_crm_base.sql) | A base do CRM: `tipos_crm`, `empresas`, `pessoas`, `relacoes`, `atividades` e `contatos.pessoa_id`; os gatilhos (a pessoa na entrada do contato, a última conversa, a etapa pela conversa, a cotação, o "pare" e o tipo do negócio novo); a `comando_criar_missao` do 049 sem quem conversou nos 6 meses e sem a mesma empresa; a `esquecer_contato` do 043 e a `limpeza_diaria` do 030 com o CRM; o que já existia entra (DEC-180 a DEC-191, travas 48 a 51) |
| [052_crm_retornos.sql](052_crm_retornos.sql) | O acompanhamento e os retornos: as colunas em `relacoes` (aberta, fim, a contagem e as datas dos retornos, o "agora não" com data), `mensagens.retorno`, `missoes.retornos` e `retorno_a_frio`, `estado_geral.retornos_pausados` e o estado `agora_nao`; a `retornos_a_fazer`, a `contexto_do_retorno`, a `gravar_retorno` e a `fim_dos_retornos` (o 61, com o 21 no modo retorno); a `gravar_acompanhamento`; as cópias da `crm_conversa` e da `mover_etapa_pela_conversa` do 051, da `contato_depois_da_missao`, da `contexto_da_resposta`, da `gravar_resposta` e da `liberar_envio` do 050, da `e_resposta` do 009, da `gravar_ficha` do 028, da `contatos_para_lembrar` do 011, da `comando_criar_missao` do 051 e da `fila_para_enviar` do 048 (DEC-182 a DEC-184, DEC-186, DEC-189, DEC-192, travas 47 e 52) |
| [053_crm_jean_conta.sql](053_crm_jean_conta.sql) | O "atualizar o CRM" (o 60): a `comando_atualizar_crm` (a etapa do Jean, o próximo passo, a reunião, a nota, parar ou voltar os retornos, pausar ou voltar todos, a mesma empresa; acha a pessoa pelo nome, o final e o negócio, e nunca cria pessoa), as notas (`notas_pessoa`, até 5, sem dado sensível, `nota_sensivel`) e as colunas `relacoes.proximo_passo`, `proximo_passo_em` e `reuniao_em` (DEC-185, trava 53) |
| [054_crm_leitura.sql](054_crm_leitura.sql) | A leitura do CRM e as perguntas dela: a `temperatura` (quente, morna, fria), a `ler_crm` (o resumo por tipo e o retrato de uma pessoa, só leitura, com o `EXECUTE` para o `ml_leitura`, a "Ler CRM" do 18 e o 17), a `resumo_do_tipo`, a tabela `perguntas_crm` e a `perguntas_do_dia` (o 62: só em dia útil, até 3, cada uma uma vez), com o gatilho que dá a pergunta como respondida quando o Jean conta (DEC-185, DEC-187, DEC-189, DEC-190, trava 54) |
