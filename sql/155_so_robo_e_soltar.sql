-- 155: "só um robô respondeu" e o soltar para quem saiu (DEC-370 e DEC-371).
-- O que é:
-- 1. O "só um robô respondeu" (DEC-370): a coluna contatos.so_robo_em, gravada pelo 21 quando a IA diz que a resposta
--    do contato é automática (ausência, menu de atendimento, robô de outra empresa), pela ml.marcar_so_robo; na
--    prospecção, os retornos dela para aquele contato param (nada mais a frio por iniciativa dela; a missão que o Jean
--    criar fica fora, DEC-342). A ml.so_robo_respondeu(contato) é a pergunta que outra regra pode chamar.
-- 2. O soltar para quem saiu (DEC-371, sobre o sql/134): a ml.soltar_mensagem recusa, com o motivo, a mensagem de quem
--    pediu para sair, de quem foi bloqueado e de quem está na lista "não responder"; o 17 diz o motivo em frase de gente.
-- Quem usa: o 21 (ml.marcar_so_robo), o 61 (ml.retornos_a_fazer, ml.retorno_vale), o 12 e o 17 (ml.soltar_mensagem).
-- Pode rodar de novo: sim (ADD COLUMN IF NOT EXISTS, CREATE OR REPLACE).
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. Só um robô respondeu (DEC-370)
-- ---------------------------------------------------------------------------------------------------------------

ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS so_robo_em timestamptz;
COMMENT ON COLUMN ml.contatos.so_robo_em IS 'Quando a IA do 21 viu que a resposta do contato era automática (ausência, menu de atendimento, robô de outra empresa): na prospecção, nada mais a frio por iniciativa dela (DEC-370).';

-- A pergunta: este contato só teve resposta de robô? Para outra regra chamar (a iniciativa dela na prospecção).
CREATE OR REPLACE FUNCTION ml.so_robo_respondeu(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT k.so_robo_em IS NOT NULL FROM ml.contatos k WHERE k.id = p_contato), false);
$fn$;
COMMENT ON FUNCTION ml.so_robo_respondeu(bigint) IS 'O contato só teve resposta automática (o sinal so_robo do 21): na prospecção, nada mais a frio por iniciativa dela (DEC-370).';
REVOKE ALL ON FUNCTION ml.so_robo_respondeu(bigint) FROM PUBLIC;

-- A mesma pergunta pela pessoa (o mesmo número ou a mesma ficha do CRM): um contato dela já só teve resposta de robô.
-- É a que a escolha dos retornos confere, porque a relação do CRM é da pessoa e pode apontar para outro contato dela.
CREATE OR REPLACE FUNCTION ml.so_robo_na_pessoa(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.contatos x
                   ON x.numero_hmac = k.numero_hmac OR (k.pessoa_id IS NOT NULL AND x.pessoa_id = k.pessoa_id)
                 WHERE k.id = p_contato AND x.so_robo_em IS NOT NULL);
$fn$;
COMMENT ON FUNCTION ml.so_robo_na_pessoa(bigint) IS 'Um contato com o mesmo número ou da mesma pessoa do CRM só teve resposta de robô: os retornos dela não saem (DEC-370).';
REVOKE ALL ON FUNCTION ml.so_robo_na_pessoa(bigint) FROM PUBLIC;

-- O 21 grava o sinal. Na prospecção: os retornos dela para a pessoa param (a relação do tipo do contato, que pode
-- apontar para outro contato dela, e as que apontam para ele), e o retorno que estava na fila, em qualquer contato da
-- pessoa, sai dela. O recado do Jean e a missão que ele criar não mudam (DEC-342). Volta se marcou agora.
CREATE OR REPLACE FUNCTION ml.marcar_so_robo(p_contato bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_papel text; v_tipo text;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  IF k.so_robo_em IS NULL THEN UPDATE ml.contatos SET so_robo_em = now() WHERE id = k.id; END IF;
  SELECT mi.papel INTO v_papel FROM ml.missoes mi WHERE mi.id = k.missao_id;
  IF v_papel = 'prospeccao' THEN
    v_tipo := ml.tipo_do_contato(k.id);
    UPDATE ml.relacoes SET retornos_parados = true, retorno_em = NULL
    WHERE NOT retornos_parados
      AND (contato_id = k.id OR (k.pessoa_id IS NOT NULL AND pessoa_id = k.pessoa_id AND tipo = v_tipo));
    UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'so_robo'
    WHERE m.retorno AND m.estado IN ('na_fila', 'retida')
      AND m.contato_id IN (SELECT x.id FROM ml.contatos x
                           WHERE x.id = k.id OR x.numero_hmac = k.numero_hmac
                              OR (k.pessoa_id IS NOT NULL AND x.pessoa_id = k.pessoa_id));
  END IF;
  RETURN k.so_robo_em IS NULL;
END
$fn$;
COMMENT ON FUNCTION ml.marcar_so_robo(bigint) IS 'Workflow 21: grava que só um robô respondeu e, na prospecção, para os retornos dela para a pessoa (pelo contato e pela relação do mesmo tipo) e tira da fila o retorno que estava lá (DEC-370).';
REVOKE ALL ON FUNCTION ml.marcar_so_robo(bigint) FROM PUBLIC;


-- A escolha dos retornos (sobre a do sql/122): não sai retorno para quem só teve resposta de robô (DEC-370).
CREATE OR REPLACE FUNCTION ml.retornos_a_fazer(p_limite integer)
RETURNS TABLE (relacao_id bigint, acao text, contato_id bigint, missao_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; v_hoje integer; v_resta integer;
BEGIN
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'retorno_velho'
  WHERE retorno AND estado = 'na_fila' AND criada_em < now() - interval '20 hours';
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR g.retornos_pausados OR NOT g.numero_no_ar THEN RETURN; END IF;
  v_hoje := (SELECT count(*) FROM ml.mensagens m WHERE m.retorno AND m.parte_de IS NULL AND m.estado IN ('na_fila', 'enviada')
             AND (m.criada_em AT TIME ZONE 'America/Sao_Paulo')::date = (now() AT TIME ZONE 'America/Sao_Paulo')::date);
  v_resta := LEAST(GREATEST(COALESCE(p_limite, 10), 0), GREATEST(10 - v_hoje, 0));
  RETURN QUERY
  WITH c AS (
    SELECT r.id, k.id AS kid, k.missao_id AS mid, r.etapa, r.ultima_resposta_em,
           r.retornos_feitos >= ml.retornos_maximos(r.id) AS acabou,
           ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now()) AS na_janela,
           -- Quem só pediu a resposta (DEC-312, DEC-327): só o retorno que a pessoa pediu, vencido.
           (NOT ml.so_responder_na_marca(k.id)
            OR EXISTS (SELECT 1 FROM ml.retornos_pedidos p WHERE p.id = ml.retorno_pedido_aberto(k.id) AND p.para_em <= now())) AS pode
    FROM ml.relacoes r
    JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.retornos
    JOIN ml.contatos k ON k.id = r.contato_id
    JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE r.aberta AND r.retorno_em <= now() AND NOT r.retornos_parados
      -- Quem espera o Jean (precisa do Jean, quer fechar) não recebe retorno: o silêncio é dele.
      AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pessoa_id = r.pessoa_id
      AND mi.estado <> 'pausada'
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
      -- Só um robô respondeu, neste contato ou em outro da pessoa (DEC-370): nada mais a frio.
      AND NOT ml.so_robo_na_pessoa(k.id)
      -- O número numa outra missão aberta: a conversa é a dela, e o retorno espera.
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id)
      -- Algo dela ainda na fila: o retorno espera.
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
  )
  (SELECT c.id, 'fim'::text, c.kid, c.mid FROM c WHERE c.acabou ORDER BY c.id)
  UNION ALL
  (SELECT c.id, 'retorno'::text, c.kid, c.mid FROM c WHERE NOT c.acabou AND c.na_janela AND c.pode
   ORDER BY ml.ordem_da_etapa(c.etapa) DESC, c.ultima_resposta_em DESC NULLS LAST, c.id
   LIMIT v_resta);
END
$fn$;
COMMENT ON FUNCTION ml.retornos_a_fazer(integer) IS 'Workflow 61: os retornos que podem sair agora (na janela da missão de origem e no horário da empresa, até 10 por dia, os mais quentes primeiro) e os que acabaram; nada com o "parar tudo" ou o "pausa os retornos"; a quem só pediu a resposta, só o retorno que a pessoa pediu, vencido (DEC-182, DEC-185, DEC-192, DEC-228, DEC-327, DEC-370, travas 52 e 107).';
REVOKE ALL ON FUNCTION ml.retornos_a_fazer(integer) FROM PUBLIC;

-- A conferência na hora de mandar (sobre a do sql/122), com o mesmo "só um robô respondeu".
CREATE OR REPLACE FUNCTION ml.retorno_vale(p_relacao bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (
    SELECT 1 FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.retornos
      JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id, ml.estado_geral g
    WHERE g.id AND r.id = p_relacao AND r.aberta AND r.retorno_em <= now() AND NOT r.retornos_parados
      AND r.retornos_feitos < ml.retornos_maximos(r.id)
      AND NOT g.parado AND NOT g.retornos_pausados AND g.numero_no_ar
      AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pessoa_id = r.pessoa_id AND mi.estado <> 'pausada'
      AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
      -- Só um robô respondeu, neste contato ou em outro da pessoa (DEC-370): nada mais a frio.
      AND NOT ml.so_robo_na_pessoa(k.id)
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
      AND (SELECT count(*) FROM ml.mensagens m WHERE m.retorno AND m.parte_de IS NULL AND m.estado IN ('na_fila', 'enviada')
           AND (m.criada_em AT TIME ZONE 'America/Sao_Paulo')::date = (now() AT TIME ZONE 'America/Sao_Paulo')::date) < 10
      -- Quem só pediu a resposta (DEC-312, DEC-327): só o retorno que a pessoa pediu, vencido.
      AND (NOT ml.so_responder_na_marca(k.id)
           OR EXISTS (SELECT 1 FROM ml.retornos_pedidos p WHERE p.id = ml.retorno_pedido_aberto(k.id) AND p.para_em <= now())));
$fn$;
COMMENT ON FUNCTION ml.retorno_vale(bigint) IS 'O retorno ainda pode sair agora (as mesmas travas da ml.retornos_a_fazer, trava 52; nenhum no contatado, DEC-228; a quem só pediu a resposta, só o que a pessoa pediu, DEC-327, trava 107).';
REVOKE ALL ON FUNCTION ml.retorno_vale(bigint) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. O soltar para quem saiu (DEC-371, sobre a do sql/134)
-- ---------------------------------------------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION ml.soltar_mensagem(p_missao bigint, p_mensagem bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; v_cab bigint; n integer;
BEGIN
  IF p_mensagem IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei'); END IF;
  SELECT x.* INTO m FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id
  WHERE x.id = p_mensagem AND x.direcao = 'saida' AND (p_missao IS NULL OR k.missao_id = p_missao)
  FOR UPDATE OF x;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei'); END IF;
  v_cab := COALESCE(m.parte_de, m.id);
  -- Quem saiu não recebe, nem com o "pode" (DEC-371): o motivo volta, e o 17 diz em frase de gente. A retida fica.
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = m.numero_hmac) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'contato_bloqueado');
  END IF;
  IF EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = m.numero_hmac) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'contato_nao_responder');
  END IF;
  IF EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = m.contato_id AND (k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL)) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'contato_saiu');
  END IF;
  -- Os limites que ficam: o "sou uma pessoa" (DEC-033) e o emoji (trava 6) não saem nem soltos.
  -- A conversa segurada se solta inteira, com o "soltar_conversa".
  IF EXISTS (SELECT 1 FROM ml.mensagens x WHERE (x.id = v_cab OR x.parte_de = v_cab) AND x.estado = 'retida' AND x.motivo = 'segurada') THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'conversa_segurada');
  END IF;
  IF EXISTS (SELECT 1 FROM ml.mensagens x WHERE (x.id = v_cab OR x.parte_de = v_cab) AND x.estado = 'retida' AND ml.nao_se_solta(x.motivo)) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'nao_sai_assim');
  END IF;
  -- A conversa andou: o contato escreveu depois da retida, e a resposta nova já leu o que ele disse. A velha não sai
  -- (nada em dobro nem fora de ordem, DEC-346); vira substituída.
  IF m.lote_id IS NULL AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada'
                                     AND e.criada_em > (SELECT c.criada_em FROM ml.mensagens c WHERE c.id = v_cab)) THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE (id = v_cab OR parte_de = v_cab) AND estado = 'retida';
    RETURN jsonb_build_object('ok', false, 'motivo', 'conversa_andou');
  END IF;
  UPDATE ml.mensagens SET estado = 'na_fila', motivo = NULL, liberada_pelo_jean = true, tentou_em = NULL, enviando_em = NULL,
                          sai_depois_de = NULL, reler = false
  WHERE (id = v_cab OR parte_de = v_cab) AND estado = 'retida';
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n = 0 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_esta_retida'); END IF;
  RETURN jsonb_build_object('ok', true, 'soltas', n, 'mensagem_id', v_cab, 'contato_id', m.contato_id);
END
$fn$;
COMMENT ON FUNCTION ml.soltar_mensagem(bigint, bigint) IS 'Comando 12 ("soltar_mensagem") e o "pode" do Jean ao aviso da retida: a mensagem retida (e as partes dela) volta à fila e sai como está, sem as conferências de venda e de saída; o "sou uma pessoa", o emoji e a conversa segurada não (DEC-346); nem a de quem saiu, foi bloqueado ou está no "não responder", com o motivo (DEC-371).';
REVOKE ALL ON FUNCTION ml.soltar_mensagem(bigint, bigint) FROM PUBLIC;
