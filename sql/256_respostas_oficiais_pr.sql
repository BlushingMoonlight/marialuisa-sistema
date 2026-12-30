-- 256_respostas_oficiais_pr.sql — O PR automático das respostas "pra todos" do Jean e o comando para ver e tirar uma
-- (DEC-507; seção 3.4 de docs/fluxo/negocios.md; travas 74, 79 e 87).
-- Quem usa: o workflow 99 (o PR automático, com a credencial "Banco da Maria Luísa") e o workflow 17 (as ordens do Jean
-- pelo WhatsApp: "respostas oficiais", "publica a resposta oficial N" e "tira a resposta oficial N") e o 73 (o aviso ao Jean).
-- Pode rodar de novo: sim. ON CONFLICT DO NOTHING, ADD COLUMN IF NOT EXISTS, a CHECK refeita e CREATE OR REPLACE.
-- Apaga dado: só a resposta que o Jean manda tirar antes de qualquer tentativa de PR (depois do "pode" dele).
--
-- O que é:
--   1. O touch point geral.respostas_oficiais, desligado e NÃO construído (trava 87): o 99 está pronto, mas o token do
--      GitHub (trava 79) ainda não existe; o PR que liga a credencial ao 99 marca o construído, e só então o Jean liga.
--   2. As colunas novas de ml.respostas_oficiais: o motivo de segurar, o "pode" do Jean ao texto exato, o id no arquivo
--      do negócio (R-NNN), o número do PR, o pedido de tirar e o PR de tirar, e as tentativas (no máximo 3 por passo).
--   3. A conferência antes do público: a ml.segurar_resposta_oficial() segura o texto com o Jean, com um repositório
--      "-sistema", com e-mail ou telefone, com o nome do contato da escalada ou com preço, desconto e exceção (num
--      gatilho, na entrada, e de novo no pedido, no "pode" e na hora de abrir).
--   4. O "pode" do texto exato pelo Jean (o 17): a ml.pedir_publicar_resposta_oficial(), que também troca o texto, e a
--      ml.publicar_resposta_oficial().
--   5. A ml.resposta_oficial_a_abrir(): a próxima a levar ao negócio (ou a tirar), uma por vez, com o repositório fixo da
--      marca; nada com o touch point desligado, com o "parar tudo" nem sem o "pode" do Jean ao texto.
--   6. A ml.resposta_oficial_aberta(): o 99 guarda o que aconteceu; o que não bate volta ok falso, e o 99 para com erro.
--   7. A lista e o tirar pelo Jean (o 17): a ml.respostas_oficiais_do_jean(), a ml.pedir_tirar_resposta_oficial() e a
--      ml.tirar_resposta_oficial(), com os tipos novos na CHECK das ordens.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O touch point, desligado e não construído ----------
INSERT INTO ml.touch_points (nome, marca, o_que, ligado, construido, ordem)
VALUES ('geral.respostas_oficiais', NULL, 'o PR automático das respostas "pra todos" do Jean no maria/conhecimento.md do negócio (o workflow 99, DEC-507, trava 79): só abre o PR; o Merge é do orquestrador', false, false, 99)
ON CONFLICT (nome) DO NOTHING;

-- ---------- 2. As colunas novas ----------
ALTER TABLE ml.respostas_oficiais ADD COLUMN IF NOT EXISTS r_id text CHECK (r_id ~ '^R-[0-9]{3,4}$');
ALTER TABLE ml.respostas_oficiais ADD COLUMN IF NOT EXISTS pr_numero integer CHECK (pr_numero > 0);
ALTER TABLE ml.respostas_oficiais ADD COLUMN IF NOT EXISTS tirar text CHECK (tirar IN ('esperando_pr', 'esperando_inclusao', 'pr_aberto', 'sem_entrada', 'nao_achada'));
ALTER TABLE ml.respostas_oficiais ADD COLUMN IF NOT EXISTS pr_tirar_numero integer CHECK (pr_tirar_numero > 0);
ALTER TABLE ml.respostas_oficiais ADD COLUMN IF NOT EXISTS tentativas smallint NOT NULL DEFAULT 0;
ALTER TABLE ml.respostas_oficiais ADD COLUMN IF NOT EXISTS tentada_em timestamptz;
ALTER TABLE ml.respostas_oficiais ADD COLUMN IF NOT EXISTS segurada text CHECK (segurada IN ('jean', 'sistema', 'contato', 'nome', 'sinais', 'preco', 'desconto', 'excecao'));
ALTER TABLE ml.respostas_oficiais ADD COLUMN IF NOT EXISTS aprovada_em timestamptz;
ALTER TABLE ml.respostas_oficiais ADD COLUMN IF NOT EXISTS ramo text CHECK (ramo ~ '^maria/resposta-oficial-[0-9]+-(incluir|tirar)$');
COMMENT ON COLUMN ml.respostas_oficiais.ramo IS 'O ramo público que o 99 foi criar no repositório do negócio e que ainda não tem PR guardado: sem o PR, a lista do Jean avisa que ele pode ter sobrado, para o orquestrador apagar (DEC-507).';
COMMENT ON COLUMN ml.respostas_oficiais.segurada IS 'Por que o texto não pode ir ao repositório público (o tipo, nunca o dado): o Jean reescreve com "publica a resposta oficial N, o texto novo" (DEC-507).';
COMMENT ON COLUMN ml.respostas_oficiais.aprovada_em IS 'Quando o Jean disse "pode" ao texto exato que vai a público; vazio, o 99 não o pega (DEC-507).';
COMMENT ON COLUMN ml.respostas_oficiais.estado IS 'esperando_pr (o 99 ainda não abriu o PR), recusada (preço, desconto ou exceção) ou pr_aberto (o PR existe; a resposta vale para todos só depois do Merge, trava 74).';
COMMENT ON COLUMN ml.respostas_oficiais.r_id IS 'O id da entrada no maria/conhecimento.md do negócio (R-NNN), que o 99 escolheu ao abrir o PR (DEC-507).';
COMMENT ON COLUMN ml.respostas_oficiais.pr_numero IS 'O número do PR que leva a resposta ao arquivo do negócio (DEC-507).';
COMMENT ON COLUMN ml.respostas_oficiais.tirar IS 'O "tira a resposta oficial N" do Jean, depois da primeira tentativa: esperando_pr; esperando_inclusao (o PR que a inclui ainda está aberto); pr_aberto (o PR de tirar existe); sem_entrada (o PR que a incluía foi fechado sem o Merge, ou nunca existiu); nao_achada (o PR entrou, mas a linha de origem dela não está no arquivo: o orquestrador vê) (DEC-507).';
COMMENT ON COLUMN ml.respostas_oficiais.pr_tirar_numero IS 'O número do PR que tira a entrada do arquivo do negócio (DEC-507).';
COMMENT ON COLUMN ml.respostas_oficiais.tentativas IS 'Quantas vezes o 99 pegou este passo sem terminar; no 3, para, e o "publica a resposta oficial N" do Jean tenta de novo (DEC-507).';
COMMENT ON COLUMN ml.respostas_oficiais.tentada_em IS 'Quando o 99 pegou este passo pela última vez: outra rodada só pega de novo depois de 25 minutos (DEC-507).';

-- O repositório do negócio de cada marca (trava 79): só estes dois, fixos aqui e na regra do 99 (scripts/regras_n8n.mjs).
CREATE OR REPLACE FUNCTION ml.repositorio_da_marca(p_marca text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE p_marca WHEN 'rxsync' THEN 'rxsync-sistema' WHEN 'avx' THEN 'avxautomacao' END;
$fn$;
COMMENT ON FUNCTION ml.repositorio_da_marca(text) IS 'O repositório do negócio com o maria/conhecimento.md da marca (DEC-507, trava 79): rxsync-sistema ou avxautomacao; outra marca, nenhum.';
REVOKE ALL ON FUNCTION ml.repositorio_da_marca(text) FROM PUBLIC;

-- ---------- 3. O que nunca vai a público ----------
-- O texto como vai ao arquivo e como o Jean o lê: numa linha, com o acento junto da letra. Nada é tirado dele: o que não
-- apareceria igual ao Jean é segurado (os "sinais", abaixo).
CREATE OR REPLACE FUNCTION ml.texto_publico(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT NULLIF(btrim(regexp_replace(normalize(COALESCE(p_texto, ''), NFC), '[ \t\r\n\v\f\u0085\u00A0\u2028\u2029]+', ' ', 'g')), '');
$fn$;
COMMENT ON FUNCTION ml.texto_publico(text) IS 'A resposta "pra todos" como vai ao arquivo público do negócio e como o Jean a lê antes do "pode": numa linha, sem tirar nada (DEC-507).';
REVOKE ALL ON FUNCTION ml.texto_publico(text) FROM PUBLIC;

-- O motivo de segurar, ou vazio. Os nomes são os do contato da escalada: cada palavra de 3 letras ou mais do nome dele e
-- da pessoa do CRM, menos as genéricas, e o nome inteiro da empresa. O nome de quem não está no cadastro o código não
-- reconhece: por isso o Jean lê o texto exato antes (o "pode").
CREATE OR REPLACE FUNCTION ml.segurar_resposta_oficial(p_texto text, p_escalada bigint)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE t text := ml.sem_acento(normalize(COALESCE(p_texto, ''), NFC)); plano text; v_nomes text[]; v_empresas text[]; x text;
BEGIN
  plano := ' ' || btrim(regexp_replace(t, '[^[:alnum:]]+', ' ', 'g')) || ' ';
  IF plano LIKE '% jean %' THEN RETURN 'jean'; END IF;
  IF t ~ '-\s*sistema\M' THEN RETURN 'sistema'; END IF;
  IF t ~ '\[(e-mail|numero)\]' OR t ~ '@' OR t ~ '\+?[0-9][0-9 ().-]{6,}[0-9]' THEN RETURN 'contato'; END IF;
  -- Só passa o que o Jean vê igual no WhatsApp: a lista do que pode (as letras do português e da Europa ocidental, os
  -- algarismos, a pontuação). Fica de fora todo o resto: o emoji e os símbolos que o 17 tira (®, ™, ↔, ⌚, ‼), os
  -- invisíveis (U+200B, U+202E, U+00AD), os outros alfabetos, a letra de negrito, itálico e riscado do WhatsApp e o
  -- começo de item ou de citação. O testes/n8n/respostas_oficiais.mjs compara esta lista com o "Tirar os sinais" do 17.
  IF ml.texto_publico(p_texto) !~ '^[ !-)+-_a-}\u00A1-\u00A8\u00AA-\u00AC\u00AF-\u017F\u2013\u2014\u2018\u2019\u201C\u201D\u2022\u2026\u20AC]*$'
     OR ml.texto_publico(p_texto) ~ '(^[-•>#]|(^|[^[:alnum:]])_|_([^[:alnum:]]|$)|<!--|-->|\{\{|\}\})' THEN RETURN 'sinais'; END IF;
  SELECT ARRAY[k.nome, p.nome], ARRAY[k.empresa_site, e.nome] INTO v_nomes, v_empresas
  FROM ml.escaladas s JOIN ml.contatos k ON k.id = s.contato_id
  LEFT JOIN ml.pessoas p ON p.id = k.pessoa_id LEFT JOIN ml.empresas e ON e.id = p.empresa_id
  WHERE s.id = p_escalada;
  FOR x IN SELECT DISTINCT w FROM unnest(v_nomes) n, regexp_split_to_table(ml.sem_acento(normalize(n, NFC)), '[^[:alnum:]]+') w
           WHERE length(w) >= 3 AND w <> ALL (ARRAY['dos', 'das', 'del', 'dra', 'doutor', 'doutora', 'clinica', 'clinicas', 'consultorio',
             'loja', 'empresa', 'pessoa', 'cliente', 'contato', 'equipe', 'instituto', 'centro', 'casa', 'studio', 'estudio', 'saude', 'medica',
             'medico', 'medicina', 'odontologia', 'odonto', 'psicologia', 'fisioterapia', 'estetica', 'construtora', 'arquitetura',
             'engenharia', 'para', 'com', 'rxsync', 'avx', 'maria']) LOOP
    IF plano LIKE '% ' || x || ' %' THEN RETURN 'nome'; END IF;
  END LOOP;
  FOR x IN SELECT btrim(regexp_replace(ml.sem_acento(normalize(n, NFC)), '[^[:alnum:]]+', ' ', 'g')) FROM unnest(v_empresas || v_nomes) n WHERE n IS NOT NULL LOOP
    IF length(x) >= 3 AND x NOT IN ('rxsync', 'avx') AND plano LIKE '% ' || x || ' %' THEN RETURN 'nome'; END IF;
  END LOOP;
  -- O preço, o desconto e a exceção: a mesma regra da ml.liberar_contato (trava 74), para o texto que o Jean reescreve.
  IF lower(p_texto) ~ '([0-9]|r\$|\mreais\M|\mreal\M|\mpre[cç]o|\mvalor|\mcust|\mpor m[eê]s|\mmensal|\manual\M|\mmil\M|\mcem\M|\mcento\M|\m(duzent|trezent|quatrocent|quinhent|seiscent|setecent|oitocent|novecent)|\m(vinte|trinta|quarenta|cinquenta|sessenta|setenta|oitenta|noventa)\M|%|\mpor cento)' THEN RETURN 'preco'; END IF;
  IF lower(p_texto) ~ '(\mdesconto|\mabatimento|\mbrinde|\mgratis\M|\mgrátis\M)' THEN RETURN 'desconto'; END IF;
  IF lower(p_texto) ~ '(\mexce[cç][aã]o|\mexcepcional|\msó (pra|para) (você|voce|ele|ela)|\mdessa vez)' THEN RETURN 'excecao'; END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.segurar_resposta_oficial(text, bigint) IS 'Por que o texto não pode ir ao arquivo público do negócio: o Jean, um repositório -sistema, e-mail ou telefone, os sinais que o Jean não veria igual ou que o arquivo não aceita, o nome do contato da escalada, o preço, o desconto ou a exceção; vazio quando passa. Só o tipo, nunca o dado (DEC-507, travas 74 e 79).';
REVOKE ALL ON FUNCTION ml.segurar_resposta_oficial(text, bigint) FROM PUBLIC;

-- Na entrada (a ml.liberar_contato grava a linha): já com o motivo, enquanto o contato ainda está no cadastro.
CREATE OR REPLACE FUNCTION ml.conferir_resposta_oficial()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.estado = 'esperando_pr' THEN NEW.segurada := ml.segurar_resposta_oficial(NEW.texto, NEW.escalada_id); END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.conferir_resposta_oficial() IS 'Gatilho: a resposta "pra todos" nasce com o motivo de segurar, quando há (DEC-507).';
REVOKE ALL ON FUNCTION ml.conferir_resposta_oficial() FROM PUBLIC;
DROP TRIGGER IF EXISTS respostas_oficiais_conferir ON ml.respostas_oficiais;
CREATE TRIGGER respostas_oficiais_conferir BEFORE INSERT ON ml.respostas_oficiais FOR EACH ROW EXECUTE FUNCTION ml.conferir_resposta_oficial();
-- As que já esperavam antes deste arquivo.
UPDATE ml.respostas_oficiais SET segurada = ml.segurar_resposta_oficial(texto, escalada_id)
WHERE estado = 'esperando_pr' AND aprovada_em IS NULL AND segurada IS NULL AND ml.segurar_resposta_oficial(texto, escalada_id) IS NOT NULL;

-- ---------- 4. O "pode" do Jean ao texto exato ----------
-- Os tipos novos do 17: publicar e tirar uma resposta oficial esperam o "pode" (trava 29).
DO $do$
BEGIN
  ALTER TABLE ml.ordens_pendentes DROP CONSTRAINT IF EXISTS ordens_pendentes_comando_check;
  ALTER TABLE ml.ordens_pendentes ADD CONSTRAINT ordens_pendentes_comando_check
    CHECK (comando IN ('criar_missao','aprovar_lote','nao_responder','retomar_missao','encerrar_missao',
                       'desligar_parar_tudo','mudar_janela','esquecer','tirar_material','liberar_contato','mudar_touch_point',
                       'soltar_mensagem','pausar_missao','parar_tudo','mudar_avisos','pedir_parecer','lembrete','atualizar_crm',
                       'tirar_resposta_oficial','publicar_resposta_oficial'));
END
$do$;
COMMENT ON COLUMN ml.ordens_pendentes.comando IS 'O comando pedido (a lista da CHECK; os tipos que rodam direto entram no sql/190, para a 21ª ordem direta da hora, trava 119; o tirar_resposta_oficial e o publicar_resposta_oficial, no sql/256, DEC-507).';

-- "publica a resposta oficial N" (o texto guardado) ou "publica a resposta oficial N, o texto novo" (o Jean reescreve):
-- confere e guarda a ordem com o texto exato, que o Jean lê inteiro antes do "pode". Depois de uma tentativa do 99, o
-- texto não muda mais (o PR pode existir): só tenta de novo.
-- O que vai a público é o último texto mostrado ao Jean e aprovado por ele: todo pedido, também o recusado, descarta a
-- ordem que esperava; e o pedido com outro texto tira a aprovação do anterior, se o 99 ainda não o tentou.
CREATE OR REPLACE FUNCTION ml.pedir_publicar_resposta_oficial(p_id bigint, p_texto text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.respostas_oficiais; v_texto text; v_motivo text; v_novo boolean := NULLIF(btrim(COALESCE(p_texto, '')), '') IS NOT NULL; v_tirou jsonb := '{}';
BEGIN
  PERFORM ml.descartar_pendentes();
  SELECT * INTO r FROM ml.respostas_oficiais WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei', 'id', p_id); END IF;
  IF ml.repositorio_da_marca(r.marca) IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_arquivo', 'id', r.id); END IF;
  IF r.tirar IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_pedida', 'id', r.id); END IF;
  IF r.estado = 'pr_aberto' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_no_pr', 'id', r.id, 'pr', r.pr_numero); END IF;
  IF r.estado = 'recusada' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'recusada', 'id', r.id); END IF;
  IF v_novo AND r.tentada_em IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_tentada', 'id', r.id); END IF;
  IF r.aprovada_em IS NOT NULL AND NOT v_novo AND r.tentativas < 3 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_aprovada', 'id', r.id); END IF;
  IF v_novo AND r.aprovada_em IS NOT NULL THEN
    UPDATE ml.respostas_oficiais SET aprovada_em = NULL WHERE id = r.id;
    v_tirou := '{"tirou_aprovacao": true}';
  END IF;
  v_texto := ml.texto_publico(CASE WHEN v_novo THEN p_texto ELSE r.texto END);
  IF v_texto IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'vazia', 'id', r.id) || v_tirou; END IF;
  IF length(v_texto) > 500 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'longa', 'id', r.id) || v_tirou; END IF;
  -- O texto que ele não trocou leva também o motivo guardado na entrada (o contato pode já ter saído do cadastro).
  v_motivo := COALESCE(ml.segurar_resposta_oficial(v_texto, r.escalada_id), CASE WHEN NOT v_novo THEN r.segurada END);
  IF v_motivo IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'segurada', 'segurada', v_motivo, 'id', r.id) || v_tirou; END IF;
  RETURN ml.criar_ordem_pendente('publicar_resposta_oficial', jsonb_build_object('resposta_id', r.id, 'texto', v_texto))
    || jsonb_build_object('id', r.id, 'marca', r.marca, 'texto', v_texto, 'publicar', true) || v_tirou;
END
$fn$;
COMMENT ON FUNCTION ml.pedir_publicar_resposta_oficial(bigint, text) IS 'Workflow 17: o "publica a resposta oficial N" (com o texto novo, se o Jean reescreveu) confere o texto e guarda a ordem que espera o "pode", com o texto exato que vai ao arquivo público (trava 29, DEC-507).';
REVOKE ALL ON FUNCTION ml.pedir_publicar_resposta_oficial(bigint, text) FROM PUBLIC;

-- Depois do "pode": grava o texto que o Jean leu e aprovou. O 99 só pega a aprovada.
CREATE OR REPLACE FUNCTION ml.publicar_resposta_oficial(p_id bigint, p_texto text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.respostas_oficiais; v_motivo text;
BEGIN
  SELECT * INTO r FROM ml.respostas_oficiais WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei', 'id', p_id); END IF;
  IF r.tirar IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_pedida', 'id', r.id); END IF;
  IF r.estado <> 'esperando_pr' THEN RETURN jsonb_build_object('ok', false, 'motivo', CASE r.estado WHEN 'recusada' THEN 'recusada' ELSE 'ja_no_pr' END, 'id', r.id, 'pr', r.pr_numero); END IF;
  IF p_texto IS NULL OR p_texto IS DISTINCT FROM ml.texto_publico(p_texto) OR length(p_texto) > 500 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'vazia', 'id', r.id); END IF;
  IF r.tentada_em IS NOT NULL AND p_texto IS DISTINCT FROM r.texto THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_tentada', 'id', r.id); END IF;
  v_motivo := ml.segurar_resposta_oficial(p_texto, r.escalada_id);
  IF v_motivo IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'segurada', 'segurada', v_motivo, 'id', r.id); END IF;
  UPDATE ml.respostas_oficiais SET texto = p_texto, aprovada_em = now(), segurada = NULL, tentativas = 0 WHERE id = r.id;
  RETURN jsonb_build_object('ok', true, 'como', 'publicar', 'id', r.id, 'marca', r.marca,
    'ligado', COALESCE((SELECT x.ligado AND x.construido FROM ml.touch_points x WHERE x.nome = 'geral.respostas_oficiais'), false));
END
$fn$;
COMMENT ON FUNCTION ml.publicar_resposta_oficial(bigint, text) IS 'Workflow 17: depois do "pode", grava o texto exato que o Jean leu e aprovou; só então o 99 abre o PR (DEC-507).';
REVOKE ALL ON FUNCTION ml.publicar_resposta_oficial(bigint, text) FROM PUBLIC;

-- O "pode" do texto público vale só para o último texto mostrado: a ml.confirmar_ultima_ordem do sql/100, com o que muda no
-- publicar_resposta_oficial.
CREATE OR REPLACE FUNCTION ml.confirmar_ultima_ordem(p_forte boolean DEFAULT true, p_reacao_a text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE o ml.ordens_pendentes;
BEGIN
  -- A última ordem, qualquer que seja: se foi descartada (por uma mensagem nova do Jean ou uma ordem nova), não há o que
  -- confirmar.
  SELECT * INTO o FROM ml.ordens_pendentes ORDER BY id DESC LIMIT 1 FOR UPDATE;
  IF NOT FOUND OR o.descartada THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nada_esperando'); END IF;
  IF o.usada_em IS NOT NULL THEN
    IF o.usada_em <= now() - interval '30 minutes' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nada_esperando'); END IF;
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'ja_confirmada',
                              'situacao', ml.ordem_repetida(o.comando, o.campos));
  END IF;
  IF o.expira_em < now() THEN
    UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
    RETURN jsonb_build_object('ok', false, 'motivo', 'vencida', 'comando', o.comando);
  END IF;
  -- A mensagem já saiu (ou está para sair) enquanto a ordem esperava (trava 35): não roda de novo.
  IF ml.ordem_repetida(o.comando, o.campos) IS NOT NULL THEN
    UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'repetida', 'situacao', ml.ordem_repetida(o.comando, o.campos));
  END IF;
  -- O texto que vai a público (DEC-507): qualquer sim só vale se o texto mostrado foi a última mensagem dela ao Jean.
  -- Depois de outra mensagem (o áudio que ela não entendeu, uma recusa, um aviso), a ordem cai, e ela mostra de novo.
  IF o.comando = 'publicar_resposta_oficial' AND NOT ml.pode_foi_a_ultima(o.criada_em) THEN
    UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'mostrar_de_novo', 'resposta_id', o.campos->'resposta_id');
  END IF;
  -- O esquecer não tem volta: só o sim forte escrito ("pode", "manda", "sim", "confirmo") o confirma; o sim fraco e o
  -- joinha, digitado ou como reação, nunca, nem logo depois do "Pode?". Ela pede o "pode", e a ordem continua esperando
  -- (DEC-171).
  IF o.comando = 'esquecer' AND (NOT COALESCE(p_forte, true) OR p_reacao_a IS NOT NULL) THEN
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'so_sim_forte');
  END IF;
  -- O sim fraco ("ok", "beleza", "certo", "show", o joinha) só confirma se o "Pode?" desta ordem foi a última mensagem
  -- dela ao Jean; senão ela pergunta de novo, e a ordem continua esperando (DEC-154, DEC-155).
  -- A reação de joinha só vale na própria mensagem do "Pode?" (DEC-155): a outra mensagem, ela pergunta de novo.
  IF (NOT COALESCE(p_forte, true) AND NOT ml.pode_foi_a_ultima(o.criada_em))
     OR (p_reacao_a IS NOT NULL AND NOT EXISTS (SELECT 1 FROM ml.ultima_ao_jean u WHERE u.um = 1 AND u.msg_id = p_reacao_a)) THEN
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'perguntar_de_novo');
  END IF;
  UPDATE ml.ordens_pendentes SET usada_em = now() WHERE id = o.id;
  RETURN jsonb_build_object('ok', true, 'comando', o.comando, 'campos', o.campos);
END
$fn$;
COMMENT ON FUNCTION ml.confirmar_ultima_ordem(boolean, text) IS 'Workflow 17: o sim confirma a última ordem que espera, em 15 minutos; o sim fraco, só se o "Pode?" foi a última mensagem dela ao Jean, e a reação, só na mensagem do "Pode?"; o esquecer, só o sim forte; o publicar uma resposta oficial, só se o texto mostrado foi a última mensagem, senão a ordem cai; a vencida diz o comando (DEC-097, DEC-124, DEC-154, DEC-155, DEC-170, DEC-171, DEC-294, DEC-507).';
REVOKE ALL ON FUNCTION ml.confirmar_ultima_ordem(boolean, text) FROM PUBLIC;

-- O pedido de mudança em conversa ("sim, mas tira o nome", "tira o nome", ou um "não"): com o texto esperando o "pode", a
-- ordem cai; logo depois do "pode" (a última mensagem dela foi a resposta a ele), a aprovação cai, se o 99 ainda não
-- tentou. Ela pede o texto novo inteiro; a IA não reescreve o que vai a público. Vazio quando a mensagem não é disso.
CREATE OR REPLACE FUNCTION ml.mudar_resposta_oficial()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE o ml.ordens_pendentes; r ml.respostas_oficiais;
BEGIN
  SELECT * INTO o FROM ml.ordens_pendentes ORDER BY id DESC LIMIT 1 FOR UPDATE;
  IF NOT FOUND OR o.comando <> 'publicar_resposta_oficial' OR o.descartada THEN RETURN NULL; END IF;
  IF o.usada_em IS NULL THEN
    IF o.expira_em < now() THEN RETURN NULL; END IF;
    UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
    RETURN jsonb_build_object('ok', false, 'motivo', 'ajuste', 'id', o.campos->'resposta_id');
  END IF;
  IF o.usada_em <= now() - interval '30 minutes'
     OR EXISTS (SELECT 1 FROM ml.ultima_ao_jean u WHERE u.em > o.usada_em + interval '2 minutes')
     OR EXISTS (SELECT 1 FROM ml.avisos a WHERE a.canal = 'whatsapp' AND a.enviado_em > o.usada_em) THEN RETURN NULL; END IF;
  SELECT * INTO r FROM ml.respostas_oficiais WHERE id = (o.campos->>'resposta_id')::bigint FOR UPDATE;
  IF NOT FOUND OR r.tirar IS NOT NULL THEN RETURN NULL; END IF;
  IF r.estado = 'pr_aberto' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_no_pr', 'id', r.id, 'pr', r.pr_numero); END IF;
  IF r.tentada_em IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_tentada', 'id', r.id); END IF;
  IF r.aprovada_em IS NULL THEN RETURN NULL; END IF;
  UPDATE ml.respostas_oficiais SET aprovada_em = NULL WHERE id = r.id;
  RETURN jsonb_build_object('ok', false, 'motivo', 'ajuste', 'id', r.id, 'tirou_aprovacao', true);
END
$fn$;
COMMENT ON FUNCTION ml.mudar_resposta_oficial() IS 'Workflow 17: o pedido de mudança ou o "não" do Jean ao texto que vai a público descarta a ordem que espera, ou tira a aprovação que acabou de dar, se o 99 ainda não tentou; ela pede o texto novo, sem a IA (DEC-507).';
REVOKE ALL ON FUNCTION ml.mudar_resposta_oficial() FROM PUBLIC;

-- O que o 73 devolve ao 17 depois do "pra todos", para a Maria dizer ao Jean o próximo passo ou por que segurou. Não é
-- STABLE: lê a linha que a ml.liberar_contato gravou no mesmo comando.
CREATE OR REPLACE FUNCTION ml.resposta_oficial_da_escalada(p_escalada bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  RETURN (SELECT jsonb_build_object('id', r.id, 'segurada', r.segurada) FROM ml.respostas_oficiais r
          WHERE r.escalada_id = p_escalada AND r.estado = 'esperando_pr' AND r.aprovada_em IS NULL AND ml.repositorio_da_marca(r.marca) IS NOT NULL
            AND COALESCE((SELECT t.ligado AND t.construido FROM ml.touch_points t WHERE t.nome = 'geral.respostas_oficiais'), false)
          ORDER BY r.id DESC LIMIT 1);
END
$fn$;
COMMENT ON FUNCTION ml.resposta_oficial_da_escalada(bigint) IS 'Workflow 73: a resposta "pra todos" que acabou de ser guardada, com o motivo de segurar (só o tipo); vazio com o geral.respostas_oficiais desligado (DEC-507).';
REVOKE ALL ON FUNCTION ml.resposta_oficial_da_escalada(bigint) FROM PUBLIC;

-- ---------- 5. A próxima a levar ao negócio ----------
-- Uma por rodada. Primeiro a que nunca foi tentada (o tirar antes, depois a mais antiga); depois a tentada há mais tempo:
-- o tirar que espera um PR aberto não segura a fila. Uma inclusão no meio (tentada e sem o PR guardado) segura as outras
-- da mesma marca, para duas não receberem o mesmo R-NNN; os ids já guardados vão juntos, pelo maior.
CREATE OR REPLACE FUNCTION ml.resposta_oficial_a_abrir()
RETURNS TABLE (id bigint, acao text, repo text, marca text, texto text, data text, maior_r integer)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.respostas_oficiais; v_motivo text;
BEGIN
  IF NOT COALESCE((SELECT t.ligado AND t.construido FROM ml.touch_points t WHERE t.nome = 'geral.respostas_oficiais'), false) THEN RETURN; END IF;
  IF COALESCE((SELECT g.parado FROM ml.estado_geral g LIMIT 1), false) THEN RETURN; END IF;
  LOOP
    SELECT * INTO r FROM ml.respostas_oficiais x
    WHERE ml.repositorio_da_marca(x.marca) IS NOT NULL AND x.tentativas < 3
      AND (x.tentada_em IS NULL OR x.tentada_em < now() - interval '25 minutes')
      AND (x.tirar IN ('esperando_pr', 'esperando_inclusao')
           OR (x.estado = 'esperando_pr' AND x.tirar IS NULL AND x.aprovada_em IS NOT NULL
               AND NOT EXISTS (SELECT 1 FROM ml.respostas_oficiais y WHERE y.marca = x.marca AND y.id <> x.id AND y.estado = 'esperando_pr'
                                 AND y.tirar IS NULL AND y.aprovada_em IS NOT NULL AND y.tentativas < 3
                                 AND (y.tentada_em, y.id) < (COALESCE(x.tentada_em, 'infinity'::timestamptz), x.id))))
    ORDER BY x.tentada_em NULLS FIRST, (x.tirar IS NOT NULL) DESC, x.id
    LIMIT 1 FOR UPDATE SKIP LOCKED;
    IF NOT FOUND THEN RETURN; END IF;
    EXIT WHEN r.tirar IS NOT NULL;
    -- A última conferência antes de sair do banco (o nome do contato pode ter mudado): a que não passa volta ao Jean.
    v_motivo := COALESCE(ml.segurar_resposta_oficial(r.texto, r.escalada_id), CASE WHEN r.texto IS DISTINCT FROM ml.texto_publico(r.texto) THEN 'sinais' END);
    EXIT WHEN v_motivo IS NULL;
    UPDATE ml.respostas_oficiais x SET segurada = v_motivo, aprovada_em = NULL WHERE x.id = r.id;
  END LOOP;
  UPDATE ml.respostas_oficiais x SET tentativas = x.tentativas + 1, tentada_em = now() WHERE x.id = r.id;
  RETURN QUERY SELECT r.id, CASE WHEN r.tirar IS NULL THEN 'incluir' ELSE 'tirar' END, ml.repositorio_da_marca(r.marca), r.marca,
    CASE WHEN r.tirar IS NULL THEN r.texto END, to_char(r.criada_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY'),
    COALESCE((SELECT max(substr(y.r_id, 3)::integer) FROM ml.respostas_oficiais y WHERE y.marca = r.marca), 0);
END
$fn$;
COMMENT ON FUNCTION ml.resposta_oficial_a_abrir() IS 'Workflow 99: a próxima resposta "pra todos" com o "pode" do Jean a levar ao arquivo do negócio por PR, ou a tirar, uma por vez, com o repositório fixo e o maior R-NNN já dado na marca; confere o texto de novo; nada com o geral.respostas_oficiais desligado ou não construído, nem com o "parar tudo"; até 3 tentativas por passo (DEC-507, travas 74, 79 e 87).';
REVOKE ALL ON FUNCTION ml.resposta_oficial_a_abrir() FROM PUBLIC;

-- ---------- 6. O que o 99 fez ----------
-- Antes de criar o ramo, que é público: se a rodada cair antes do PR, a lista do Jean diz que ele pode ter sobrado.
CREATE OR REPLACE FUNCTION ml.resposta_oficial_ramo(p_id bigint, p_acao text)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  UPDATE ml.respostas_oficiais SET ramo = 'maria/resposta-oficial-' || p_id || '-' || p_acao WHERE id = p_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'resposta_oficial_nao_achada'; END IF;
END
$fn$;
COMMENT ON FUNCTION ml.resposta_oficial_ramo(bigint, text) IS 'Workflow 99: anota o ramo público que vai criar; sai quando o PR dele é guardado (DEC-507).';
REVOKE ALL ON FUNCTION ml.resposta_oficial_ramo(bigint, text) FROM PUBLIC;

-- p_acao: incluir ou tirar (com o PR; o R-NNN pode faltar se o orquestrador mudou o título do PR), esperar (o PR que
-- inclui está aberto), sem_entrada (ele foi fechado sem o Merge, ou nunca existiu) ou nao_achada (entrou, mas a linha de
-- origem não está no arquivo).
CREATE OR REPLACE FUNCTION ml.resposta_oficial_aberta(p_id bigint, p_acao text, p_pr integer, p_r_id text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer;
BEGIN
  IF p_acao IS NULL OR p_acao NOT IN ('incluir', 'tirar', 'esperar', 'sem_entrada', 'nao_achada')
     OR (p_acao IN ('incluir', 'tirar', 'esperar') AND COALESCE(p_pr, 0) <= 0) OR (p_r_id IS NOT NULL AND p_r_id !~ '^R-[0-9]{3,4}$') THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'invalido', 'id', p_id);
  END IF;
  IF p_acao = 'incluir' THEN
    UPDATE ml.respostas_oficiais SET estado = 'pr_aberto', pr_numero = p_pr, r_id = p_r_id, tentativas = 0, tentada_em = NULL, ramo = NULL
    WHERE id = p_id AND estado = 'esperando_pr';
  ELSIF p_acao = 'tirar' THEN
    UPDATE ml.respostas_oficiais SET tirar = 'pr_aberto', pr_tirar_numero = p_pr, tentativas = 0, tentada_em = NULL, ramo = NULL
    WHERE id = p_id AND tirar IN ('esperando_pr', 'esperando_inclusao');
  ELSIF p_acao = 'esperar' THEN
    -- Continua na fila, sem contar a tentativa: a hora fica, e ele volta na próxima rodada.
    UPDATE ml.respostas_oficiais SET tirar = 'esperando_inclusao', estado = 'pr_aberto', pr_numero = p_pr, tentativas = 0, ramo = NULL
    WHERE id = p_id AND tirar IN ('esperando_pr', 'esperando_inclusao');
  ELSE
    UPDATE ml.respostas_oficiais SET tirar = p_acao, pr_numero = COALESCE(p_pr, pr_numero), tentativas = 0, tentada_em = NULL
    WHERE id = p_id AND tirar IN ('esperando_pr', 'esperando_inclusao');
  END IF;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN jsonb_build_object('ok', n = 1, 'id', p_id) || CASE WHEN n = 1 THEN '{}'::jsonb ELSE jsonb_build_object('motivo', 'nao_achei') END;
END
$fn$;
COMMENT ON FUNCTION ml.resposta_oficial_aberta(bigint, text, integer, text) IS 'Workflow 99: guarda o PR que inclui, o PR que tira, a espera pelo PR que inclui, ou que não há o que tirar; o que não bate volta ok falso, e o 99 para com erro (DEC-507).';
REVOKE ALL ON FUNCTION ml.resposta_oficial_aberta(bigint, text, integer, text) FROM PUBLIC;

-- ---------- 7. A lista e o tirar, pelo Jean ----------
-- As 10 mais novas, para o "respostas oficiais" do 17: o número, o negócio, onde está e o começo da resposta do Jean.
-- A frase da pessoa (texto de terceiro) não vai.
CREATE OR REPLACE FUNCTION ml.respostas_oficiais_do_jean()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object(
    'ligado', COALESCE((SELECT t.ligado AND t.construido FROM ml.touch_points t WHERE t.nome = 'geral.respostas_oficiais'), false),
    'total', (SELECT count(*) FROM ml.respostas_oficiais),
    'lista', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', r.id, 'marca', r.marca, 'estado', r.estado, 'motivo', r.motivo,
        'segurada', r.segurada, 'aprovada', r.aprovada_em IS NOT NULL, 'com_arquivo', ml.repositorio_da_marca(r.marca) IS NOT NULL,
        'r_id', r.r_id, 'pr', r.pr_numero, 'tirar', r.tirar, 'pr_tirar', r.pr_tirar_numero, 'ramo', r.ramo, 'tentada', r.tentada_em IS NOT NULL, 'parou', r.tentativas >= 3,
        'texto', left(r.texto, 160), 'data', to_char(r.criada_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM')) ORDER BY r.id DESC)
      FROM (SELECT * FROM ml.respostas_oficiais ORDER BY id DESC LIMIT 10) r), '[]'::jsonb));
$fn$;
COMMENT ON FUNCTION ml.respostas_oficiais_do_jean() IS 'Workflow 17: as 10 respostas "pra todos" mais novas, com o negócio, onde estão (segurada, esperando o "pode", esperando o PR, recusada, no PR, o pedido de tirar) e o começo da resposta do Jean; sem a frase da pessoa (DEC-507).';
REVOKE ALL ON FUNCTION ml.respostas_oficiais_do_jean() FROM PUBLIC;

-- "tira a resposta oficial N": confere e guarda a ordem que espera o "pode".
CREATE OR REPLACE FUNCTION ml.pedir_tirar_resposta_oficial(p_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.respostas_oficiais;
BEGIN
  PERFORM ml.descartar_pendentes();
  SELECT * INTO r FROM ml.respostas_oficiais WHERE id = p_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei', 'id', p_id); END IF;
  IF r.estado = 'recusada' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'recusada', 'id', r.id); END IF;
  -- A que parou nas 3 tentativas pode ser pedida de novo.
  IF r.tirar IS NOT NULL AND NOT (r.tirar IN ('esperando_pr', 'esperando_inclusao') AND r.tentativas >= 3) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_pedida', 'id', r.id); END IF;
  RETURN ml.criar_ordem_pendente('tirar_resposta_oficial', jsonb_build_object('resposta_id', r.id))
    || jsonb_build_object('id', r.id, 'marca', r.marca, 'estado', r.estado, 'pr', r.pr_numero, 'tentada', r.tentada_em IS NOT NULL,
         'texto', left(r.texto, 160));
END
$fn$;
COMMENT ON FUNCTION ml.pedir_tirar_resposta_oficial(bigint) IS 'Workflow 17: o "tira a resposta oficial N" guarda a ordem que espera o "pode" (trava 29, DEC-507).';
REVOKE ALL ON FUNCTION ml.pedir_tirar_resposta_oficial(bigint) FROM PUBLIC;

-- Depois do "pode": sem nenhuma tentativa do 99, a resposta sai do banco (nada foi ao git); com tentativa ou PR, a linha
-- fica e vira o pedido, que o 99 resolve pelo estado do PR que a inclui. A hora da última tentativa fica: a rodada que
-- estiver no meio termina antes.
CREATE OR REPLACE FUNCTION ml.tirar_resposta_oficial(p_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.respostas_oficiais;
BEGIN
  SELECT * INTO r FROM ml.respostas_oficiais WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei', 'id', p_id); END IF;
  IF r.estado = 'recusada' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'recusada', 'id', r.id); END IF;
  -- A que parou nas 3 tentativas pode ser pedida de novo.
  IF r.tirar IS NOT NULL AND NOT (r.tirar IN ('esperando_pr', 'esperando_inclusao') AND r.tentativas >= 3) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_pedida', 'id', r.id); END IF;
  IF r.estado = 'esperando_pr' AND r.tentada_em IS NULL THEN
    DELETE FROM ml.respostas_oficiais WHERE id = r.id;
    RETURN jsonb_build_object('ok', true, 'como', 'apagada', 'id', r.id, 'marca', r.marca);
  END IF;
  UPDATE ml.respostas_oficiais SET tirar = 'esperando_pr', tentativas = 0 WHERE id = r.id;
  RETURN jsonb_build_object('ok', true, 'como', 'pr', 'id', r.id, 'marca', r.marca, 'pr', r.pr_numero,
    'ligado', COALESCE((SELECT t.ligado AND t.construido FROM ml.touch_points t WHERE t.nome = 'geral.respostas_oficiais'), false));
END
$fn$;
COMMENT ON FUNCTION ml.tirar_resposta_oficial(bigint) IS 'Workflow 17: depois do "pode", tira a resposta "pra todos": sem tentativa do 99, apaga do banco; com tentativa ou PR, marca o pedido, e o 99 abre o PR que tira a entrada, se ela entrou (DEC-507).';
REVOKE ALL ON FUNCTION ml.tirar_resposta_oficial(bigint) FROM PUBLIC;
