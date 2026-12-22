-- 256_respostas_oficiais_pr.sql — O PR automático das respostas "pra todos" do Jean e o comando para ver e tirar uma
-- (DEC-507; seção 3.4 de docs/fluxo/negocios.md; travas 74, 79 e 87).
-- Quem usa: o workflow 99 (o PR automático, com a credencial "Banco da Maria Luísa") e o workflow 17 (as ordens do Jean
-- pelo WhatsApp: "respostas oficiais" e "tira a resposta oficial N").
-- Pode rodar de novo: sim. ON CONFLICT DO NOTHING, ADD COLUMN IF NOT EXISTS, a CHECK refeita e CREATE OR REPLACE.
-- Apaga dado: só a resposta que o Jean manda tirar antes de o PR existir (depois do "pode" dele).
--
-- O que é:
--   1. O touch point geral.respostas_oficiais, desligado e NÃO construído (trava 87): o 99 está pronto, mas o token do
--      GitHub (trava 79) ainda não existe; o PR que liga a credencial ao 99 marca o construído, e só então o Jean liga.
--   2. As colunas novas de ml.respostas_oficiais: o id no arquivo do negócio (R-NNN), o número do PR, o pedido de tirar
--      e o PR de tirar, e as tentativas (no máximo 3 por passo, para uma falha não abrir PR atrás de PR).
--   3. A ml.resposta_oficial_a_abrir(): a próxima resposta a levar ao negócio (ou a tirar), uma por vez, com o
--      repositório fixo da marca; nada com o touch point desligado ou com o "parar tudo".
--   4. A ml.resposta_oficial_aberta(): o 99 guarda o PR que abriu (ou que a entrada já não estava no arquivo).
--   5. A lista e o tirar pelo Jean (o 17): a ml.respostas_oficiais_do_jean(), a ml.pedir_tirar_resposta_oficial() (a
--      ordem que espera o "pode", trava 29) e a ml.tirar_resposta_oficial(), com o tipo novo na CHECK das ordens.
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
ALTER TABLE ml.respostas_oficiais ADD COLUMN IF NOT EXISTS tirar text CHECK (tirar IN ('esperando_pr', 'pr_aberto', 'sem_entrada'));
ALTER TABLE ml.respostas_oficiais ADD COLUMN IF NOT EXISTS pr_tirar_numero integer CHECK (pr_tirar_numero > 0);
ALTER TABLE ml.respostas_oficiais ADD COLUMN IF NOT EXISTS tentativas smallint NOT NULL DEFAULT 0;
ALTER TABLE ml.respostas_oficiais ADD COLUMN IF NOT EXISTS tentada_em timestamptz;
COMMENT ON COLUMN ml.respostas_oficiais.estado IS 'esperando_pr (o 99 ainda não abriu o PR), recusada (preço, desconto ou exceção) ou pr_aberto (o PR existe; a resposta vale para todos só depois do Merge, trava 74).';
COMMENT ON COLUMN ml.respostas_oficiais.r_id IS 'O id da entrada no maria/conhecimento.md do negócio (R-NNN), que o 99 escolheu ao abrir o PR (DEC-507).';
COMMENT ON COLUMN ml.respostas_oficiais.pr_numero IS 'O número do PR que leva a resposta ao arquivo do negócio (DEC-507).';
COMMENT ON COLUMN ml.respostas_oficiais.tirar IS 'O "tira a resposta oficial N" do Jean, depois do PR: esperando_pr, pr_aberto (o PR de tirar existe) ou sem_entrada (a entrada não estava no arquivo da main) (DEC-507).';
COMMENT ON COLUMN ml.respostas_oficiais.pr_tirar_numero IS 'O número do PR que tira a entrada do arquivo do negócio (DEC-507).';
COMMENT ON COLUMN ml.respostas_oficiais.tentativas IS 'Quantas vezes o 99 pegou este passo sem terminar; no 3, para e espera o orquestrador (DEC-507).';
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

-- ---------- 3. A próxima a levar ao negócio ----------
-- Uma por rodada: primeiro o tirar (o Jean pediu para a resposta sair), depois a inclusão, a mais antiga antes. Grava a
-- tentativa (o 99 roda de meia em meia hora; uma rodada que cai não deixa a outra repetir na hora).
CREATE OR REPLACE FUNCTION ml.resposta_oficial_a_abrir()
RETURNS TABLE (id bigint, acao text, repo text, marca text, texto text, r_id text, pr_numero integer, data text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.respostas_oficiais; v_acao text;
BEGIN
  IF NOT COALESCE((SELECT t.ligado AND t.construido FROM ml.touch_points t WHERE t.nome = 'geral.respostas_oficiais'), false) THEN RETURN; END IF;
  IF COALESCE((SELECT g.parado FROM ml.estado_geral g LIMIT 1), false) THEN RETURN; END IF;
  SELECT * INTO r FROM ml.respostas_oficiais x
  WHERE ml.repositorio_da_marca(x.marca) IS NOT NULL AND x.tentativas < 3
    AND (x.tentada_em IS NULL OR x.tentada_em < now() - interval '25 minutes')
    AND ((x.estado = 'pr_aberto' AND x.tirar = 'esperando_pr' AND x.r_id IS NOT NULL) OR x.estado = 'esperando_pr')
  ORDER BY (x.estado = 'pr_aberto') DESC, x.id
  LIMIT 1 FOR UPDATE SKIP LOCKED;
  IF NOT FOUND THEN RETURN; END IF;
  v_acao := CASE WHEN r.estado = 'pr_aberto' THEN 'tirar' ELSE 'incluir' END;
  UPDATE ml.respostas_oficiais x SET tentativas = x.tentativas + 1, tentada_em = now() WHERE x.id = r.id;
  RETURN QUERY SELECT r.id, v_acao, ml.repositorio_da_marca(r.marca), r.marca, r.texto, r.r_id, r.pr_numero,
    to_char(r.criada_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY');
END
$fn$;
COMMENT ON FUNCTION ml.resposta_oficial_a_abrir() IS 'Workflow 99: a próxima resposta "pra todos" a levar ao arquivo do negócio por PR, ou a tirar, uma por vez, com o repositório fixo da marca; nada com o geral.respostas_oficiais desligado ou não construído, nem com o "parar tudo"; até 3 tentativas por passo (DEC-507, travas 79 e 87).';
REVOKE ALL ON FUNCTION ml.resposta_oficial_a_abrir() FROM PUBLIC;

-- ---------- 4. O PR que o 99 abriu ----------
-- p_acao: incluir (com o R-NNN que o 99 escolheu), tirar, ou tirar_sem_entrada (a entrada já não estava na main).
CREATE OR REPLACE FUNCTION ml.resposta_oficial_aberta(p_id bigint, p_acao text, p_pr integer, p_r_id text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer;
BEGIN
  IF p_acao = 'incluir' THEN
    IF p_pr IS NULL OR p_pr <= 0 OR p_r_id !~ '^R-[0-9]{3,4}$' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'invalido'); END IF;
    UPDATE ml.respostas_oficiais SET estado = 'pr_aberto', pr_numero = p_pr, r_id = p_r_id, tentativas = 0, tentada_em = NULL
    WHERE id = p_id AND estado = 'esperando_pr';
  ELSIF p_acao = 'tirar' THEN
    IF p_pr IS NULL OR p_pr <= 0 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'invalido'); END IF;
    UPDATE ml.respostas_oficiais SET tirar = 'pr_aberto', pr_tirar_numero = p_pr, tentativas = 0, tentada_em = NULL
    WHERE id = p_id AND tirar = 'esperando_pr';
  ELSIF p_acao = 'tirar_sem_entrada' THEN
    UPDATE ml.respostas_oficiais SET tirar = 'sem_entrada', tentativas = 0, tentada_em = NULL
    WHERE id = p_id AND tirar = 'esperando_pr';
  ELSE
    RETURN jsonb_build_object('ok', false, 'motivo', 'invalido');
  END IF;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN jsonb_build_object('ok', n = 1, 'id', p_id) || CASE WHEN n = 1 THEN '{}'::jsonb ELSE jsonb_build_object('motivo', 'nao_achei') END;
END
$fn$;
COMMENT ON FUNCTION ml.resposta_oficial_aberta(bigint, text, integer, text) IS 'Workflow 99: guarda o PR que levou a resposta ao arquivo do negócio (com o R-NNN), o PR que a tira, ou que a entrada já não estava na main (DEC-507).';
REVOKE ALL ON FUNCTION ml.resposta_oficial_aberta(bigint, text, integer, text) FROM PUBLIC;

-- ---------- 5. A lista e o tirar, pelo Jean ----------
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
        'r_id', r.r_id, 'pr', r.pr_numero, 'tirar', r.tirar, 'pr_tirar', r.pr_tirar_numero, 'parou', r.tentativas >= 3,
        'texto', left(r.texto, 160), 'data', to_char(r.criada_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM')) ORDER BY r.id DESC)
      FROM (SELECT * FROM ml.respostas_oficiais ORDER BY id DESC LIMIT 10) r), '[]'::jsonb));
$fn$;
COMMENT ON FUNCTION ml.respostas_oficiais_do_jean() IS 'Workflow 17: as 10 respostas "pra todos" mais novas, com o negócio, onde estão (esperando o PR, recusada, no PR, o pedido de tirar) e o começo da resposta do Jean; sem a frase da pessoa (DEC-507).';
REVOKE ALL ON FUNCTION ml.respostas_oficiais_do_jean() FROM PUBLIC;

-- A ordem nova do 17: tirar uma resposta oficial espera o "pode" (trava 29).
DO $do$
BEGIN
  ALTER TABLE ml.ordens_pendentes DROP CONSTRAINT IF EXISTS ordens_pendentes_comando_check;
  ALTER TABLE ml.ordens_pendentes ADD CONSTRAINT ordens_pendentes_comando_check
    CHECK (comando IN ('criar_missao','aprovar_lote','nao_responder','retomar_missao','encerrar_missao',
                       'desligar_parar_tudo','mudar_janela','esquecer','tirar_material','liberar_contato','mudar_touch_point',
                       'soltar_mensagem','pausar_missao','parar_tudo','mudar_avisos','pedir_parecer','lembrete','atualizar_crm',
                       'tirar_resposta_oficial'));
END
$do$;
COMMENT ON COLUMN ml.ordens_pendentes.comando IS 'O comando pedido (a lista da CHECK; os tipos que rodam direto entram no sql/190, para a 21ª ordem direta da hora, trava 119; o tirar_resposta_oficial, no sql/256, DEC-507).';

-- "tira a resposta oficial N": confere e guarda a ordem que espera o "pode".
CREATE OR REPLACE FUNCTION ml.pedir_tirar_resposta_oficial(p_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.respostas_oficiais; o jsonb;
BEGIN
  SELECT * INTO r FROM ml.respostas_oficiais WHERE id = p_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei', 'id', p_id); END IF;
  IF r.estado = 'recusada' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'recusada', 'id', r.id); END IF;
  IF r.tirar IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_pedida', 'id', r.id, 'pr_tirar', r.pr_tirar_numero); END IF;
  o := ml.criar_ordem_pendente('tirar_resposta_oficial', jsonb_build_object('resposta_id', r.id));
  RETURN o || jsonb_build_object('id', r.id, 'marca', r.marca, 'estado', r.estado, 'r_id', r.r_id, 'pr', r.pr_numero,
    'texto', left(r.texto, 160));
END
$fn$;
COMMENT ON FUNCTION ml.pedir_tirar_resposta_oficial(bigint) IS 'Workflow 17: o "tira a resposta oficial N" guarda a ordem que espera o "pode" (trava 29, DEC-507).';
REVOKE ALL ON FUNCTION ml.pedir_tirar_resposta_oficial(bigint) FROM PUBLIC;

-- Depois do "pode": antes do PR, a resposta sai do banco (nada foi ao git); com o PR, o 99 abre o PR que a tira.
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
  IF r.tirar IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_pedida', 'id', r.id); END IF;
  IF r.estado = 'esperando_pr' THEN
    DELETE FROM ml.respostas_oficiais WHERE id = r.id;
    RETURN jsonb_build_object('ok', true, 'como', 'apagada', 'id', r.id, 'marca', r.marca);
  END IF;
  UPDATE ml.respostas_oficiais SET tirar = 'esperando_pr', tentativas = 0, tentada_em = NULL WHERE id = r.id;
  RETURN jsonb_build_object('ok', true, 'como', 'pr', 'id', r.id, 'marca', r.marca, 'r_id', r.r_id, 'pr', r.pr_numero,
    'ligado', COALESCE((SELECT t.ligado AND t.construido FROM ml.touch_points t WHERE t.nome = 'geral.respostas_oficiais'), false));
END
$fn$;
COMMENT ON FUNCTION ml.tirar_resposta_oficial(bigint) IS 'Workflow 17: depois do "pode", tira a resposta "pra todos": antes do PR, apaga do banco; com o PR, marca o pedido, e o 99 abre o PR que tira a entrada do arquivo do negócio (DEC-507).';
REVOKE ALL ON FUNCTION ml.tirar_resposta_oficial(bigint) FROM PUBLIC;
