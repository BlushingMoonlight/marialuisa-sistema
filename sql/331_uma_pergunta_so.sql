-- 331_uma_pergunta_so.sql — "Esta pessoa pediu para não receber mais, ou está na lista de quem ela não responde?" numa função só (DEC-588; travas 1 e 28).
-- Quem usa: as funções abaixo, que faziam a pergunta com as duas buscas escritas dentro delas.
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: não.
-- O que é: a mesma conta, com um nome. A ml.reservar_envio e a ml.motivo_de_descarte, a última porta antes de a mensagem sair, continuam com as
--   duas buscas escritas nelas: se um dia esta função errar, a saída ainda segura.
-- Funções recriadas a partir da última versão, só com essa troca:
--   avisar_abertura_adiada (061), chats_a_fazer (096), como_chegou_sem_perguntar (216), conferir_troca (265), contato_do_recado (141),
--   guardar_para_o_jean (307), ia_pode_escrever (291), jean_escreveu_do_aparelho (133), mesma_pessoa_fora (209), mesma_pessoa_outro_numero
--   (146), outro_numero_da_pessoa (281), pos_venda_decide (302), quantos_sem_receber (055), recuperar_paradas (327), resposta_pronta (266),
--   respostas_para_avisar (267), retomadas_a_fazer (319), retorno_preso (267), retorno_vale (270), retornos_a_fazer (319), revisar_codigo
--   (248), textos_fixos_a_enfileirar (288), vez_do_suporte_respondida (183).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.pediu_silencio(p_hmac text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = p_hmac) OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = p_hmac);
$fn$;
COMMENT ON FUNCTION ml.pediu_silencio(text) IS 'O número pediu para sair (trava 1) ou está na lista de quem ela não responde (trava 28)? A mesma pergunta num lugar só; a saída confere de novo, por conta própria (DEC-588).';

CREATE OR REPLACE FUNCTION ml.avisar_abertura_adiada(p_mensagem bigint)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  m ml.mensagens; mi ml.missoes; v_feitas integer; v_fila integer;
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  SELECT x.* INTO m FROM ml.mensagens x JOIN ml.lotes l ON l.id = x.lote_id
  WHERE x.id = p_mensagem AND x.estado = 'na_fila' AND x.direcao = 'saida' AND x.parte_de IS NULL AND NOT x.retorno
    AND l.tipo IN ('primeiro', 'retomada');
  IF NOT FOUND THEN RETURN 0; END IF;
  SELECT mm.* INTO mi FROM ml.missoes mm JOIN ml.contatos k ON k.missao_id = mm.id WHERE k.id = m.contato_id;
  -- Só a janela da missão que acabou conta: o horário fechado de uma empresa, com a janela aberta, não é adiamento.
  IF NOT FOUND OR mi.papel <> 'prospeccao' OR mi.estado <> 'em_andamento' OR ml.dentro_da_janela(mi.janela, now()) THEN
    RETURN 0;
  END IF;
  IF mi.adiada_avisada_em IS NOT NULL AND (mi.adiada_avisada_em AT TIME ZONE 'America/Sao_Paulo')::date = v_hoje THEN
    RETURN 0;
  END IF;
  -- A mesma conta do limite do dia do ritmo (ml.ritmo_segura): tudo o que saiu hoje por iniciativa dela, os retornos
  -- também.
  SELECT count(*) INTO v_feitas FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id
  WHERE k.missao_id = mi.id AND x.direcao = 'saida' AND x.estado = 'enviada' AND x.parte_de IS NULL
    AND NOT ml.sai_na_hora(x.id) AND (x.enviada_em AT TIME ZONE 'America/Sao_Paulo')::date = v_hoje;
  -- Nenhuma saiu hoje (a janela ainda não abriu, ou o dia não tem janela) ou o limite do dia já foi: não é adiamento.
  IF v_feitas = 0 THEN RETURN 0; END IF;
  IF jsonb_typeof(mi.ritmo_prospeccao) = 'object' AND mi.ritmo_prospeccao ? 'por_dia'
     AND v_feitas >= (mi.ritmo_prospeccao->>'por_dia')::int THEN
    RETURN 0;
  END IF;
  -- O número do aviso é o que ficou para a próxima janela: as aberturas liberadas na fila, até o limite do dia (o resto
  -- sai nos dias seguintes, no mesmo ritmo).
  SELECT count(DISTINCT x.contato_id) INTO v_fila FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id
    JOIN ml.lotes l ON l.id = x.lote_id
  WHERE k.missao_id = mi.id AND x.estado = 'na_fila' AND x.direcao = 'saida' AND x.parte_de IS NULL AND NOT x.retorno
    AND l.tipo IN ('primeiro', 'retomada') AND l.liberado
    AND NOT ml.pediu_silencio(k.numero_hmac);
  IF jsonb_typeof(mi.ritmo_prospeccao) = 'object' AND mi.ritmo_prospeccao ? 'por_dia' THEN
    v_fila := LEAST(v_fila, (mi.ritmo_prospeccao->>'por_dia')::int);
  END IF;
  IF v_fila = 0 THEN RETURN 0; END IF;
  UPDATE ml.missoes SET adiada_avisada_em = now() WHERE id = mi.id;
  RETURN v_fila;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.chats_a_fazer(p_limite integer)
RETURNS TABLE (retomada_id bigint, missao_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; v record;
BEGIN
  -- A dúvida que já não serve sai: a vez parada; a acabada de outro jeito; a de mais de 7 dias; a que passou do prazo
  -- sem nada ter saído (a apresentação descartada conta como nada); a de quem saiu, foi esquecido, apagado, bloqueado
  -- ou está na lista do não.
  UPDATE ml.retomadas r SET detalhe = r.detalhe - 'duvida'
  WHERE r.gatilho = 'chat.iniciado' AND r.detalhe ? 'duvida'
    AND (r.estado = 'parada'
      OR (r.estado = 'fim' AND (r.motivo IS DISTINCT FROM 'tres_contatos' OR r.acabou_em < now() - interval '7 days'))
      OR (r.estado = 'fim' AND now() > r.evento_em + ml.prazo_do_caso(r.gatilho)
          AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = r.contato_id AND m.direcao = 'saida' AND m.chamada_em = r.evento_em
                            AND m.estado IN ('na_fila', 'enviada')))
      OR EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = r.contato_id
                   AND (k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
                        OR ml.pediu_silencio(k.numero_hmac))));
  -- Com o "parar tudo" ou o número fora, nada (travas 12 e 13).
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- A vez cujo 21 falhou volta (DEC-287), com as mesmas conferências da saída (o contato e a missão, o bloqueio, a lista
  -- do não), só a mais nova da pessoa na marca e com nenhuma outra vez do site dela aberta, olhando o número, como a
  -- ml.abrir_retomada, e com a mesma trava dela.
  FOR v IN
    SELECT q.id, q.marca, k.numero_hmac, k.id AS contato FROM ml.retomadas q
      JOIN ml.contatos k ON k.id = q.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE q.gatilho = 'chat.iniciado' AND q.estado = 'fim' AND q.motivo = 'tres_contatos' AND q.detalhe ? 'duvida'
      AND q.chat_tentativas < 2 AND q.acabou_em < now() - interval '10 minutes'
      AND now() <= q.evento_em + ml.prazo_do_caso(q.gatilho)
      AND ml.retomada_ligada(q.marca, q.gatilho)
      AND k.ativo AND k.pausado_em IS NULL AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      AND mi.estado = 'em_andamento'
      AND NOT ml.pediu_silencio(k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida' AND m.chamada_em = q.evento_em)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em >= q.evento_em)
    ORDER BY q.evento_em, q.id
  LOOP
    PERFORM pg_advisory_xact_lock(hashtext('retomada:' || v.marca || ':' || COALESCE(v.numero_hmac, v.contato::text)));
    UPDATE ml.retomadas r SET estado = 'ativa', passo = 0, motivo = NULL, acabou_em = NULL, proximo_em = now(),
                              chat_tentativas = r.chat_tentativas + 1
    WHERE r.id = v.id AND r.estado = 'fim'
      -- Nenhuma outra vez do site da pessoa aberta, nem um chat mais novo, em nenhum contato do número na marca.
      AND NOT EXISTS (SELECT 1 FROM ml.retomadas o JOIN ml.contatos ko ON ko.id = o.contato_id
                      WHERE o.id <> v.id AND o.marca = v.marca
                        AND (ko.id = v.contato OR ko.numero_hmac = v.numero_hmac)
                        AND ((o.estado IN ('esperando', 'ativa')
                              AND o.gatilho IN ('ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido', 'ficha.concluida', 'chat.iniciado'))
                          OR (o.gatilho = 'chat.iniciado' AND (o.evento_em, o.id) > (r.evento_em, r.id))));
  END LOOP;
  RETURN QUERY
  WITH c AS (
    SELECT r.id FROM ml.retomadas r
      JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE r.gatilho = 'chat.iniciado' AND r.estado = 'ativa' AND r.passo = 0 AND r.proximo_em <= now()
      AND now() <= r.evento_em + ml.prazo_do_caso(r.gatilho)
      AND ml.retomada_ligada(r.marca, r.gatilho)
      AND k.ativo AND k.pausado_em IS NULL AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      AND mi.estado = 'em_andamento'
      AND NOT ml.pediu_silencio(k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em >= r.evento_em)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
    ORDER BY r.proximo_em, r.id LIMIT GREATEST(COALESCE(p_limite, 5), 0) FOR UPDATE OF r SKIP LOCKED
  ), u AS (
    UPDATE ml.retomadas r SET passo = 1, ultima_vez_em = now(), estado = 'fim', motivo = 'tres_contatos', acabou_em = now()
    FROM c WHERE r.id = c.id
    RETURNING r.id, r.contato_id
  )
  SELECT u.id, k.missao_id FROM u JOIN ml.contatos k ON k.id = u.contato_id ORDER BY u.id;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.como_chegou_sem_perguntar()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_marca text; v_fonte text;
BEGIN
  IF NEW.esquecido_em IS NOT NULL OR NOT COALESCE(NEW.ativo, false) THEN RETURN NULL; END IF;
  v_marca := CASE WHEN NEW.marca IN ('rxsync', 'avx') THEN NEW.marca
                  WHEN NEW.negocio_interesse IN ('rxsync', 'avx') THEN NEW.negocio_interesse END;
  IF v_marca IS NULL THEN RETURN NULL; END IF;
  v_fonte := CASE WHEN NEW.origem IN ('pesquisa', 'indicacao_empresa') AND NEW.marca IN ('rxsync', 'avx') THEN 'prospeccao'
                  WHEN NEW.origem IN ('indicacao_jean', 'indicacao_terceiro') THEN 'indicacao' END;
  IF v_fonte IS NULL OR NOT ml.touch_point_ligado(v_marca || '.como_chegou') THEN RETURN NULL; END IF;
  IF NEW.numero_hmac IS NOT NULL AND (ml.pediu_silencio(NEW.numero_hmac)) THEN RETURN NULL; END IF;
  INSERT INTO ml.fonte_declarada (contato_id, marca, fonte, como, respondida_em)
  VALUES (NEW.id, v_marca, v_fonte, 'sem_perguntar', now()) ON CONFLICT (contato_id) DO NOTHING;
  RETURN NULL;
END;
$fn$;

CREATE OR REPLACE FUNCTION ml.conferir_troca(p_estado text, p_dono text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  t ml.trocas_de_numero; n integer := 0;
  v_dono text := CASE WHEN p_dono ~ '^[0-9a-f]{64}$' THEN p_dono END;
BEGIN
  PERFORM 1 FROM ml.estado_geral WHERE id FOR UPDATE;
  SELECT * INTO t FROM ml.trocas_de_numero WHERE estado = 'pedida' FOR UPDATE;
  IF NOT FOUND THEN
    IF p_estado = 'open' AND v_dono IS NOT NULL THEN
      UPDATE ml.estado_geral SET dono_hmac = v_dono WHERE id AND dono_hmac IS DISTINCT FROM v_dono;
    END IF;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;
  IF NOT ml.touch_point_ligado('geral.trocar_numero') THEN
    UPDATE ml.trocas_de_numero SET estado = 'falhou', acabou_em = now() WHERE id = t.id;
    RETURN jsonb_build_object('acao', 'falhou', 'troca_id', t.id, 'motivo', 'desligado');
  END IF;
  IF t.pedida_em <= now() - interval '30 minutes' THEN
    UPDATE ml.trocas_de_numero SET estado = 'falhou', acabou_em = now() WHERE id = t.id;
    RETURN jsonb_build_object('acao', 'falhou', 'troca_id', t.id);
  END IF;
  IF p_estado = 'fechado' THEN
    UPDATE ml.trocas_de_numero SET fechado_seguidos = fechado_seguidos + 1,
      desconectou_em = CASE WHEN fechado_seguidos + 1 >= 2 THEN COALESCE(desconectou_em, now()) ELSE desconectou_em END
    WHERE id = t.id RETURNING * INTO t;
    IF t.fechado_seguidos = 2 THEN RETURN jsonb_build_object('acao', 'desconectou', 'troca_id', t.id); END IF;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;
  IF p_estado IS DISTINCT FROM 'open' THEN RETURN jsonb_build_object('acao', 'nada'); END IF;
  -- Conectada: com os dois donos conhecidos, só outro dono é o número novo; sem eles, só depois de desconectar.
  IF (v_dono IS NOT NULL AND t.dono_antigo IS NOT NULL AND v_dono = t.dono_antigo)
     OR ((v_dono IS NULL OR t.dono_antigo IS NULL) AND t.desconectou_em IS NULL) THEN
    UPDATE ml.trocas_de_numero SET fechado_seguidos = 0 WHERE id = t.id AND fechado_seguidos <> 0;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;
  UPDATE ml.estado_geral SET instancia_ativa = 'principal', numero_no_ar = true, numero_conferido_em = now(),
    dono_hmac = COALESCE(v_dono, dono_hmac) WHERE id;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
  SELECT k.id, k.numero_hmac, NULL, 'saida', ml.texto_do_numero_novo(), 'fixa', 'na_fila'
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE k.ativo AND k.tipo <> 'grupo' AND k.pausado_em IS NULL AND k.estado <> 'saiu'
    AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND mi.estado = 'em_andamento'
    -- Na missão da empresa com a cerca pausada, ela só responde: o aviso seria iniciativa dela (DEC-518).
    AND mi.pausada_pela IS NULL
    AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em > now() - interval '7 days')
    AND NOT ml.pediu_silencio(k.numero_hmac);
  GET DIAGNOSTICS n = ROW_COUNT;
  UPDATE ml.trocas_de_numero SET estado = 'feita', acabou_em = now(), avisos = n WHERE id = t.id;
  RETURN jsonb_build_object('acao', 'feita', 'troca_id', t.id, 'avisos', n);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.contato_do_recado(p_contatos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c jsonb; k ml.contatos; k2 ml.contatos; v_nome text; v_ops jsonb;
BEGIN
  IF jsonb_typeof(p_contatos) IS DISTINCT FROM 'array' OR jsonb_array_length(p_contatos) <> 1 THEN RETURN NULL; END IF;
  c := p_contatos->0;
  IF jsonb_typeof(c) IS DISTINCT FROM 'object' OR COALESCE(btrim(c->>'numero'), '') <> '' THEN RETURN NULL; END IF;
  IF COALESCE(c->>'contato_id', '') ~ '^[0-9]{1,18}$' THEN
    SELECT * INTO k FROM ml.contatos WHERE id = (c->>'contato_id')::bigint;
    IF NOT FOUND THEN RETURN ml.recusar_comando('criar_missao', NULL, 'contato_nao_existe'); END IF;
  ELSIF length(btrim(COALESCE(c->>'nome', ''))) >= 3 THEN
    v_nome := ml.simplificar(btrim(c->>'nome'));
    -- O nome igual primeiro; senão, o que contém o nome. Só as pessoas com um contato que ainda vale.
    WITH p AS (
      SELECT p.id, p.nome, (ml.simplificar(p.nome) = v_nome) AS igual FROM ml.pessoas p
      WHERE ml.simplificar(p.nome) LIKE '%' || replace(replace(v_nome, '%', ''), '_', '') || '%'
        AND EXISTS (SELECT 1 FROM ml.contatos x WHERE x.pessoa_id = p.id AND x.esquecido_em IS NULL AND x.apagado_em IS NULL)
    ), q AS (SELECT * FROM p WHERE igual OR NOT EXISTS (SELECT 1 FROM p WHERE igual))
    SELECT jsonb_agg(jsonb_build_object('contato_id', (SELECT x.id FROM ml.contatos x WHERE x.pessoa_id = q.id
                       AND x.esquecido_em IS NULL AND x.apagado_em IS NULL ORDER BY x.ativo DESC, x.id DESC LIMIT 1),
                     'nome', left(q.nome, 80),
                     'marca', (SELECT x.marca FROM ml.contatos x WHERE x.pessoa_id = q.id AND x.esquecido_em IS NULL
                               AND x.apagado_em IS NULL ORDER BY x.ativo DESC, x.id DESC LIMIT 1)) ORDER BY q.id)
    INTO v_ops FROM q;
    IF v_ops IS NULL THEN RETURN ml.recusar_comando('criar_missao', NULL, 'contato_nao_existe'); END IF;
    -- Só o nome igual escolhe sozinho; o que só contém o nome volta como opções, mesmo quando é uma pessoa só, para o
    -- recado nunca ir a quem o Jean não escolheu.
    IF jsonb_array_length(v_ops) > 1 OR NOT EXISTS (SELECT 1 FROM ml.pessoas p0 WHERE p0.id IN
         (SELECT x.pessoa_id FROM ml.contatos x WHERE x.id = (v_ops->0->>'contato_id')::bigint) AND ml.simplificar(p0.nome) = v_nome) THEN
      RETURN ml.recusar_comando('criar_missao', NULL, 'nome_ambiguo')
             || jsonb_build_object('opcoes', (SELECT jsonb_agg(o) FROM (SELECT o FROM jsonb_array_elements(v_ops) o LIMIT 5) z));
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = (v_ops->0->>'contato_id')::bigint;
  ELSE
    RETURN NULL;
  END IF;
  IF k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
     OR ml.pediu_silencio(k.numero_hmac) THEN
    RETURN ml.recusar_comando('criar_missao', k.missao_id, 'contato_nao_pode');
  END IF;
  -- O contato que já não está ativo: o recado vai à conversa ativa do mesmo número, se houver; senão, só à secretária
  -- aberta, que o comando reabre (DEC-114). Só na mesma marca: o recado não muda de papel (trava 82). O resto (a missão encerrada) é recusado.
  IF NOT k.ativo THEN
    SELECT x.* INTO k2 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo
      AND x.marca IS NOT DISTINCT FROM k.marca ORDER BY x.id DESC LIMIT 1;
    IF FOUND THEN
      k := k2;
    ELSIF NOT EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.papel = 'secretaria' AND mi.estado <> 'encerrada') THEN
      RETURN ml.recusar_comando('criar_missao', k.missao_id, 'contato_noutra_conversa');
    END IF;
  END IF;
  RETURN jsonb_build_object('ok', true, 'missao_id', k.missao_id, 'contato_id', k.id,
    'nome', left(COALESCE(ml.nome_no_crm(k.pessoa_id), k.nome, ''), 80));
END
$fn$;

CREATE OR REPLACE FUNCTION ml.guardar_para_o_jean(p_entrada bigint, p_motivo text)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos;
BEGIN
  SELECT c.* INTO k FROM ml.contatos c JOIN ml.mensagens m ON m.contato_id = c.id WHERE m.id = p_entrada AND m.direcao = 'entrada';
  -- Quem saiu, quem pediu para sair e a lista de quem ela não responde não viram aviso; a segurada e a pausada esperam a vez delas.
  IF NOT FOUND OR k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL OR k.segurada_em IS NOT NULL OR (k.pausado_em IS NOT NULL AND p_motivo <> 'espera_jean')
     OR ml.pediu_silencio(k.numero_hmac) THEN RETURN false; END IF;
  UPDATE ml.mensagens SET estado = 'recebida' WHERE contato_id = k.id AND direcao = 'entrada' AND estado = 'sem_resposta_ia' AND id <= p_entrada;
  -- A mesma pergunta só volta ao aviso se o Jean a liberou depois dele.
  INSERT INTO ml.perguntas_ao_jean AS p (mensagem_id, contato_id, motivo) VALUES (p_entrada, k.id, p_motivo)
  ON CONFLICT (mensagem_id) DO UPDATE SET motivo = EXCLUDED.motivo, guardada_em = now(), dito_em = NULL
    WHERE p.dito_em < (SELECT max(x.liberada_em) FROM ml.escaladas x WHERE x.contato_id = p.contato_id);
  RETURN true;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.ia_pode_escrever(p_entrada bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN k.estado = 'saiu' OR k.apagado_em IS NOT NULL OR k.esquecido_em IS NOT NULL
         OR ml.pediu_silencio(k.numero_hmac) THEN 'nao'
    -- O "libera" de agora há pouco, ainda não usado: a IA está escrevendo pela ordem do Jean. Passados 5 minutos, ela falhou, e a
    -- conferência segue, com a orientação dele.
    WHEN k.segurada_em IS NOT NULL OR k.pausado_em IS NOT NULL OR mi.estado = 'pausada'
         OR EXISTS (SELECT 1 FROM ml.escaladas x WHERE x.contato_id = k.id AND x.estado = 'liberada' AND x.liberada_em > now() - interval '5 minutes') THEN 'espera'
    WHEN e.depois_da_missao OR (mi.estado = 'em_andamento' AND k.ativo) THEN 'sim'
    WHEN mi.estado = 'encerrada' OR NOT k.ativo THEN 'nao'
    ELSE 'espera' END
  FROM ml.mensagens e JOIN ml.contatos k ON k.id = e.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id WHERE e.id = p_entrada;
$fn$;

CREATE OR REPLACE FUNCTION ml.jean_escreveu_do_aparelho(p_conversa text, p_lid text, p_evolution_id text, p_texto text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_txt text := left(btrim(COALESCE(p_texto, '')), 20000); v_lote bigint; v_id bigint;
BEGIN
  IF v_txt = '' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'vazia'); END IF;
  IF COALESCE(p_evolution_id, '') !~ '^[A-Za-z0-9_-]{1,100}$' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_id'); END IF;
  IF EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.evolution_id = p_evolution_id) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'ja_guardada');
  END IF;
  SELECT k2.* INTO k FROM ml.contatos k2 JOIN ml.missoes mi ON mi.id = k2.missao_id
  WHERE ((COALESCE(p_conversa, '') ~ '^[0-9a-f]{64}$' AND k2.numero_hmac = p_conversa)
         OR (COALESCE(p_lid, '') ~ '^[0-9a-f]{64}$' AND k2.lid_hmac = p_lid))
    AND k2.apagado_em IS NULL AND k2.esquecido_em IS NULL AND mi.estado <> 'encerrada'
  ORDER BY (mi.estado = 'em_andamento') DESC, k2.id DESC LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_contato'); END IF;
  IF k.estado = 'saiu'
     OR ml.pediu_silencio(k.numero_hmac) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'saiu');
  END IF;
  IF EXISTS (SELECT 1 FROM ml.mensagens m
             WHERE m.numero_hmac = k.numero_hmac AND m.direcao = 'saida'
               -- O mesmo texto que ela mandou, pôs para sair ou criou na última meia hora (a mais nova das três horas).
               AND ((btrim(COALESCE(m.texto, '')) = v_txt AND GREATEST(m.enviada_em, m.enviando_em, m.criada_em) > now() - interval '30 minutes')
                    -- Ou uma dela saindo sem o id da Evolution, também a do envio incerto (que pode ter saído).
                    -- com o mesmo começo (o WhatsApp pode mexer no fim, na formatação).
                    OR (m.enviando_em > now() - interval '10 minutes' AND m.evolution_id IS NULL
                        AND (m.estado IN ('na_fila', 'enviada') OR (m.estado = 'retida' AND m.motivo = 'envio_incerto'))
                        AND left(ml.simplificar(btrim(COALESCE(m.texto, ''))), 30) = left(ml.simplificar(v_txt), 30)))) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'dela');
  END IF;
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (k.missao_id, 'recado', true, now()) RETURNING id INTO v_lote;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, motivo, enviada_em, evolution_id)
  VALUES (k.id, k.numero_hmac, v_lote, 'saida', v_txt, 'texto', 'enviada', 'do_aparelho', now(), p_evolution_id)
  RETURNING id INTO v_id;
  PERFORM ml.tirar_respostas_na_fila(k.id);
  -- O contato que ainda não tinha recebido nada: o Jean escreveu primeiro, e a abertura dela na fila não sai mais.
  IF k.estado = 'a_contatar' THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida'
    WHERE contato_id = k.id AND direcao = 'saida' AND estado = 'na_fila' AND id <> v_id
      AND (enviando_em IS NULL OR enviando_em < now() - interval '5 minutes');
    UPDATE ml.contatos SET estado = 'contatado' WHERE id = k.id AND estado = 'a_contatar';
  END IF;
  RETURN jsonb_build_object('ok', true, 'contato_id', k.id, 'mensagem_id', v_id);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.mesma_pessoa_fora(p_hmac text, p_marca text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.mesma_pessoa_numeros(p_hmac) h
                 WHERE ml.pediu_silencio(h)
                    OR EXISTS (SELECT 1 FROM ml.esquecidos q WHERE q.numero_hmac = h AND q.marca IN ('todas', p_marca))
                    OR EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = h AND x.estado = 'saiu'));
$fn$;

CREATE OR REPLACE FUNCTION ml.mesma_pessoa_outro_numero(p_marca text, p_corpo jsonb, p_tel_hmac text)
RETURNS bigint
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_email text := ml.email_do_evento(p_corpo);
  v_nome  text := ml.nome_para_juntar(p_corpo->'pessoa'->>'nome');
  v_ids   bigint[];
BEGIN
  -- Só o e-mail com o mesmo nome junta (decisão do Jean, 10/12), e o nome precisa de duas palavras ou mais.
  IF v_email IS NULL OR v_nome IS NULL OR v_nome !~ ' ' THEN RETURN NULL; END IF;
  -- Os contatos de uma conversa aberta da marca (como a busca pelo número da ml.api_evento_da_pessoa), com outro número.
  SELECT array_agg(x.id ORDER BY (mi.estado = 'em_andamento') DESC, x.ativo DESC, x.id DESC)
  INTO v_ids
  FROM ml.contatos x JOIN ml.missoes mi ON mi.id = x.missao_id
  WHERE (x.marca = p_marca OR mi.negocio = p_marca OR x.negocio_interesse = p_marca)
    AND x.numero_hmac IS DISTINCT FROM p_tel_hmac AND x.numero IS NOT NULL
    AND x.esquecido_em IS NULL AND x.apagado_em IS NULL AND x.estado <> 'saiu'
    AND (mi.estado = 'em_andamento' OR (NOT mi.permanente AND mi.estado IN ('aguardando', 'pausada', 'parecer_pronto')))
    -- O e-mail sozinho não basta (o e-mail da recepção é de várias pessoas): só o e-mail com o mesmo nome.
    -- Decisão do Jean (10/12): só o e-mail com o mesmo nome junta; o nome com a empresa, sem o e-mail, não junta.
    AND x.email = v_email AND ml.nome_para_juntar(x.nome) = v_nome
    -- O número antigo que pediu para sair, que está na lista do Jean ou que foi esquecido nunca junta (trava 1).
    AND NOT ml.pediu_silencio(x.numero_hmac)
    AND NOT EXISTS (SELECT 1 FROM ml.esquecidos q WHERE q.numero_hmac = x.numero_hmac AND q.marca IN ('todas', p_marca));
  IF v_ids IS NULL THEN RETURN NULL; END IF;
  -- Só quando a pessoa achada é uma só (o mesmo número antigo).
  IF (SELECT count(DISTINCT x.numero_hmac) FROM ml.contatos x WHERE x.id = ANY (v_ids)) > 1 THEN RETURN NULL; END IF;
  RETURN v_ids[1];
END
$fn$;

CREATE OR REPLACE FUNCTION ml.outro_numero_da_pessoa(p_ref text)
RETURNS bigint
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT x.id FROM ml.contatos x JOIN ml.missoes mi ON mi.id = x.missao_id
  WHERE x.marca = 'rxsync' AND x.numero IS NOT NULL AND x.numero_da_assistente_em IS NULL AND x.estado <> 'saiu' AND x.ativo
    AND x.esquecido_em IS NULL AND x.apagado_em IS NULL AND mi.estado = 'em_andamento'
    AND EXISTS (SELECT 1 FROM ml.contatos k WHERE k.marca = 'rxsync' AND p_ref IN (k.ref_clinica, k.ref_externa) AND k.numero_hmac <> x.numero_hmac
                  AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND (k.pessoa_id = x.pessoa_id OR lower(k.email) = lower(x.email)))
    AND NOT EXISTS (SELECT 1 FROM ml.contatos n WHERE n.marca = 'rxsync' AND n.numero_hmac = x.numero_hmac AND n.numero_da_assistente_em IS NOT NULL)
    AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = x.id AND m.direcao = 'entrada' AND m.automatica IS NULL)
    -- Numa prospecção com a frente parada, nada por iniciativa dela sairia por esse número: é como não ter outro.
    AND NOT (mi.da_empresa AND NOT ml.frente_trabalha(mi.frente_id))
    -- O que um contato da conta pediu vale para todos: o "pare", o "não responde", a conversa segurada ou pausada, o esquecido
    -- e quem só pediu a resposta (trava 95), por qualquer número dela.
    AND NOT EXISTS (
      SELECT 1 FROM ml.contatos k
      WHERE (p_ref IN (k.ref_clinica, k.ref_externa) OR k.numero_hmac = x.numero_hmac OR k.pessoa_id = x.pessoa_id OR lower(k.email) = lower(x.email)
             OR k.pessoa_id IN (SELECT y.pessoa_id FROM ml.contatos y WHERE y.marca = 'rxsync' AND p_ref IN (y.ref_clinica, y.ref_externa)))
        AND (k.estado = 'saiu' OR k.segurada_em IS NOT NULL OR k.pausado_em IS NOT NULL OR k.so_responder OR k.esquecido_em IS NOT NULL
             OR ml.pediu_silencio(k.numero_hmac)))
  ORDER BY x.id DESC LIMIT 1;
$fn$;

CREATE OR REPLACE FUNCTION ml.pos_venda_decide(p_retomada bigint)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.retomadas; k ml.contatos; s ml.situacoes_rxsync; v_ids bigint[];
BEGIN
  SELECT * INTO r FROM ml.retomadas WHERE id = p_retomada;
  IF NOT FOUND OR r.gatilho NOT IN ('cliente.cancelamento', 'cliente.parou', 'cobranca.atrasada') THEN RETURN 'vai'; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = r.contato_id;
  -- A mesma pessoa em qualquer contato dela na marca.
  SELECT array_agg(x.id) INTO v_ids FROM ml.contatos x WHERE x.id = k.id OR (x.numero_hmac = k.numero_hmac AND x.marca IS NOT DISTINCT FROM k.marca);
  IF ml.pediu_silencio(k.numero_hmac)
     OR EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.estado = 'saiu')
     OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL OR ml.so_responder_na_marca(k.id) THEN RETURN 'saiu'; END IF;
  IF EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = ANY (v_ids) AND m.direcao = 'entrada' AND m.criada_em >= r.evento_em) THEN RETURN 'respondeu'; END IF;
  -- A conversa está com o Jean: segurada, esperando por ele, ou com um recado dele das últimas 24 horas (também o que ele escreveu
  -- do aparelho e o que ainda está saindo).
  IF EXISTS (SELECT 1 FROM ml.contatos x WHERE x.id = ANY (v_ids) AND (x.segurada_em IS NOT NULL OR x.estado IN ('precisa_do_jean', 'quer_fechar')))
     OR EXISTS (SELECT 1 FROM ml.escaladas e WHERE e.contato_id = ANY (v_ids) AND e.estado = 'esperando')
     OR EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id
                WHERE m.contato_id = ANY (v_ids) AND m.direcao = 'saida' AND l.tipo = 'recado' AND NOT l.recusado
                  AND (m.estado = 'na_fila' OR (m.estado = 'enviada' AND m.enviada_em > now() - interval '24 hours'))) THEN RETURN 'com_o_jean'; END IF;
  SELECT * INTO s FROM ml.situacoes_rxsync x WHERE x.contato_id = k.id AND ml.touch_point_ligado('rxsync.estado') AND ml.situacao_vale(x.contato_id, x.consultada_em);
  IF r.gatilho = 'cobranca.atrasada' THEN
    -- No 5º dia depois do e-mail, a RXSync já pode ter suspendido: o texto não vale mais.
    IF (now() AT TIME ZONE 'America/Sao_Paulo')::date >= (r.evento_em AT TIME ZONE 'America/Sao_Paulo')::date + 5 THEN RETURN 'nao_cabe'; END IF;
    -- Só em dia útil, também quando a confirmação da RXSync atrasa ou a mensagem ficou na fila: no sábado e no feriado, espera.
    IF NOT ml.dia_util_da_cobranca((now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN RETURN 'espera'; END IF;
    -- Só com a RXSync dizendo agora, daquela clínica, que o atraso continua: sem o rxsync.estado ou sem a resposta, espera.
    IF s.contato_id IS NULL OR s.em_dia IS NULL OR ml.codigo_na_rxsync(k.id) IS DISTINCT FROM r.detalhe->>'ref' THEN RETURN 'espera'; END IF;
    IF s.em_dia THEN RETURN 'pagou'; END IF;
    IF s.situacao IN ('suspensa', 'cancelou', 'encerrada', 'teste_vencido') THEN RETURN 'nao_cabe'; END IF;
    RETURN 'vai';
  END IF;
  -- A retenção: uma pergunta só em 30 dias, do cancelamento ou da parada.
  IF EXISTS (SELECT 1 FROM ml.retomadas q WHERE q.contato_id = ANY (v_ids) AND q.id <> r.id AND q.gatilho IN ('cliente.cancelamento', 'cliente.parou')
               AND q.passo > 0 AND q.ultima_vez_em > now() - interval '30 days') THEN RETURN 'ja_perguntou'; END IF;
  -- Quem desistiu de cancelar.
  IF r.gatilho = 'cliente.cancelamento' AND s.situacao IS NOT NULL AND s.situacao NOT IN ('cancelou', 'encerrada') THEN RETURN 'nao_cabe'; END IF;
  RETURN 'vai';
END
$fn$;

CREATE OR REPLACE FUNCTION ml.quantos_sem_receber(p_missao bigint)
RETURNS integer
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT count(DISTINCT k.id)::int FROM ml.contatos k
    JOIN ml.mensagens x ON x.contato_id = k.id
    JOIN ml.lotes l ON l.id = x.lote_id
  WHERE k.missao_id = p_missao AND l.tipo IN ('primeiro', 'retomada') AND x.parte_de IS NULL AND x.direcao = 'saida'
    AND (x.estado = 'na_fila' OR (x.estado = 'descartada' AND x.motivo = 'missao_encerrada'))
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = k.id AND y.direcao = 'saida' AND y.estado = 'enviada')
    -- Quem nunca receberia (pediu para sair, está na lista dos que ela não responde) não conta.
    AND NOT ml.pediu_silencio(k.numero_hmac);
$fn$;

CREATE OR REPLACE FUNCTION ml.recuperar_paradas(p_agora timestamptz DEFAULT now())
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r record; n integer := 0;
BEGIN
  FOR r IN
    SELECT m.id FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    -- 15 minutos: mais que a execução mais longa do 21, com a revisão e a Supervisora.
    WHERE m.pendente_desde <= p_agora - interval '15 minutes' AND m.direcao = 'entrada' AND m.estado = 'recebida' AND m.automatica IS NULL
      -- Com quem ela pode falar agora: as mesmas portas da resposta comum.
      AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pausado_em IS NULL AND k.segurada_em IS NULL
      AND ((k.ativo AND mi.estado = 'em_andamento') OR (m.depois_da_missao AND mi.estado <> 'pausada'))
      AND NOT ml.pediu_silencio(k.numero_hmac)
      -- A mais nova da pessoa, sem nada daqui depois: nem resposta, nem recado, nem retorno, nem a que ficou retida.
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'entrada' AND x.id > m.id AND NOT ml.tratada_pela_fixa(x.id))
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida' AND s.id > m.id AND (s.estado <> 'descartada' OR s.enviada_em IS NOT NULL))
      AND ml.jean_ja_respondeu(m.id) IS NULL
      -- A que já está com o Jean (a escalada, a pergunta antiga) espera por ele.
      AND NOT EXISTS (SELECT 1 FROM ml.escaladas x WHERE x.contato_id = k.id AND (x.estado = 'esperando' OR x.mensagem_id >= m.id))
      AND NOT EXISTS (SELECT 1 FROM ml.perguntas_ao_jean p WHERE p.mensagem_id = m.id)
      -- O áudio na transcrição e os balões do recado que ainda saem: a vez vem depois deles.
      AND (k.audio_chegou_em IS NULL OR k.audio_chegou_em < now() - interval '3 minutes') AND NOT ml.baloes_saindo(k.id)
    ORDER BY m.id FOR UPDATE OF m SKIP LOCKED
  LOOP
    IF ml.pergunta_velha(r.id) THEN
      -- Mais de 24 horas: ela não responde sozinha, e o Jean decide, no aviso das perguntas antigas (DEC-557).
      PERFORM ml.guardar_para_o_jean(r.id, 'velha');
      UPDATE ml.mensagens SET pendente_desde = NULL WHERE id = r.id;
    ELSE
      UPDATE ml.mensagens SET estado = 'sem_resposta_ia' WHERE id = r.id;
      n := n + 1;
    END IF;
  END LOOP;
  RETURN n;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.resposta_pronta(p_contato bigint, p_mensagem bigint)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_q text; v_t text; v_nome text; v_orig text;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR k.marca NOT IN ('rxsync', 'avx') OR k.estado = 'saiu' OR k.apagado_em IS NOT NULL OR k.esquecido_em IS NOT NULL
     OR k.segurada_em IS NOT NULL OR ml.pediu_silencio(k.numero_hmac) THEN RETURN NULL; END IF;
  SELECT ml.pergunta_simples(m.texto) INTO v_q FROM ml.mensagens m WHERE m.id = p_mensagem AND m.contato_id = k.id AND m.direcao = 'entrada';
  -- Se a pessoa também perguntou se fala com uma pessoa, um texto pronto que não responde isso esconderia a verdade (DEC-033).
  IF v_q IS NULL OR ml.perguntou_se_e_ia(k.id) THEN RETURN NULL; END IF;
  IF v_q = 'origem' THEN
    v_nome := CASE k.marca WHEN 'rxsync' THEN 'RXSync, rxsync.com.br' ELSE 'AVX, avxautomacao.com.br' END;
    v_orig := ml.origem_que_o_banco_tem(k.id)->>'chave';
    IF v_orig IN ('google', 'indicacao', 'cliente') AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida'
         AND m.estado = 'enviada' AND m.texto ~* '\m(no|pelo) (nosso )?site\M') THEN RETURN NULL; END IF;
    v_t := CASE v_orig
      WHEN 'teste_no_site' THEN 'Foi pelo teste que você fez no site da ' || v_nome
      WHEN 'cadastro_no_site' THEN 'Foi pelo cadastro que você começou no site da ' || v_nome
      WHEN 'chat_do_site' THEN 'Foi pelo chat do site da ' || v_nome
      WHEN 'site' THEN 'Você deixou o contato no site da ' || v_nome
      WHEN 'google' THEN 'Achei o número no Google'
      WHEN 'indicacao' THEN 'Seu contato chegou por indicação'
      WHEN 'cliente' THEN 'É o contato do seu cadastro na ' || split_part(v_nome, ',', 1) END;
  ELSE
    v_t := ml.fatos_da_marca(k.marca)->>v_q;
  END IF;
  IF v_t IS NULL OR EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida' AND m.estado IN ('na_fila', 'enviada')
       AND m.criada_em > now() - interval '24 hours' AND ml.simplificar(m.texto) = ml.simplificar(v_t)) THEN RETURN NULL; END IF;
  IF NOT (ml.conferir_saida(v_t, k.missao_id, '{}')->>'ok')::boolean OR cardinality(COALESCE(ml.conferir_venda(v_t, k.missao_id, k.id), '{}')) > 0
     OR NOT (ml.conferir_resposta_na_saida(k.id, v_t, '')->>'ok')::boolean OR ml.cita_a_outra_marca(v_t, k.marca) THEN RETURN NULL; END IF;
  RETURN v_t;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.respostas_para_avisar()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record; v jsonb := '[]'; v_por jsonb; v_motivo text; g ml.estado_geral; v_teto boolean;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('respostas_para_avisar'));
  -- 1. Quem respondeu depois de pelo menos 1 hora sem escrever (DEC-353), agora com o porquê, quando ela não responde.
  FOR x IN
    SELECT k.id, k.missao_id, k.marca, k.nome, k.numero, min(m.criada_em) AS em
    FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
    WHERE m.direcao = 'entrada' AND m.criada_em > now() - interval '30 minutes'
      -- A resposta automática da empresa não é resposta (DEC-500, trava 129): a marcada pelo 21 nunca conta; a que tem o
      -- texto pronto espera 3 minutos, o tempo de o 21 conferir (o silêncio e a conferência antes da IA).
      AND m.automatica IS NULL
      AND (ml.resposta_automatica(m.texto) IS NULL OR m.criada_em < now() - interval '3 minutes')
      -- A que chegou rápido demais na abertura espera 5 (DEC-515): o 21 só a confere depois do último balão.
      AND (m.criada_em < now() - interval '5 minutes' OR NOT ml.automatica_da_abertura(m.id))
      AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      -- O contato da secretária já avisa pelo recado (DEC-110, DEC-376), e o grupo não é uma pessoa: nenhum dos dois.
      AND k.tipo <> 'grupo'
      AND NOT EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.papel = 'secretaria')
      AND (k.resposta_avisada_em IS NULL OR k.resposta_avisada_em < m.criada_em)
      AND EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida' AND s.estado = 'enviada'
                  AND s.criada_em < m.criada_em)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada' AND e.id <> m.id
                      AND e.automatica IS NULL
                      AND e.criada_em < m.criada_em AND e.criada_em > m.criada_em - interval '1 hour')
      AND NOT ml.pediu_silencio(k.numero_hmac)
    GROUP BY k.id, k.missao_id, k.marca, k.nome, k.numero
    ORDER BY k.id
    LIMIT 20
  LOOP
    v_por := ml.por_que_nao_responde(x.id);
    -- O porquê já foi dito: a mesma mensagem não vira um segundo aviso pela parte 2.
    UPDATE ml.contatos SET resposta_avisada_em = now(),
      sem_resposta_avisada_em = CASE WHEN v_por IS NOT NULL THEN now() ELSE sem_resposta_avisada_em END
    WHERE id = x.id;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'contato_respondeu', 'contato_id', x.id, 'missao_id', x.missao_id,
      'detalhe', (jsonb_strip_nulls(jsonb_build_object(
        'marca', CASE x.marca WHEN 'rxsync' THEN 'RXSync' WHEN 'avx' THEN 'AVX' END,
        'nome', ml.texto_curto(substring(regexp_replace(COALESCE(x.nome, ''), '[^[:alpha:] ''-]', ' ', 'g') from '([[:alpha:]''-]+)'), 40),
        'final', NULLIF(right(regexp_replace(COALESCE(x.numero, ''), '[^0-9]', '', 'g'), 4), ''),
        'contato', x.id)) || COALESCE(v_por, '{}'))::text));
  END LOOP;
  -- 2. A mensagem que ficou sem resposta (DEC-419): a "sem resposta da IA" (a IA que falhou ou a missão pausada) e a do
  -- contato pausado ou da conversa segurada, que ninguém responde, depois de 1 minuto. Uma vez por contato a cada hora.
  -- Fica de fora: a IA parada e o teto de verba (já avisam o Jean, uma vez, e o 05 responde quando voltarem), o áudio
  -- ainda na transcrição (a resposta vem com ele), a mensagem que a resposta fixa atendeu, a que já tem resposta, a que
  -- abriu a escalada que espera ou veio antes dela (o aviso da escalada já saiu), quem saiu, o grupo, a lista do não, os
  -- bloqueados. Na empresa de agentes (DEC-518), só quando há um porquê (a conversa segurada, o contato ou a missão
  -- pausados, o freio), e nunca pela mensagem automática; o erro da IA continua com os alarmes dela.
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  v_teto := COALESCE((SELECT vb.cortada IS NOT NULL FROM ml.verba vb WHERE vb.id), false);
  FOR x IN
    SELECT DISTINCT ON (k.id) k.id, k.missao_id, k.marca, k.nome, k.numero, m.estado AS estado_msg
    FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
    WHERE m.direcao = 'entrada' AND m.criada_em > now() - interval '30 minutes'
      AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.tipo <> 'grupo'
      AND (k.sem_resposta_avisada_em IS NULL OR (k.sem_resposta_avisada_em < m.criada_em AND k.sem_resposta_avisada_em < now() - interval '1 hour'))
      AND NOT ml.tratada_pela_fixa(m.id)
      AND m.id > COALESCE((SELECT max(e.mensagem_id) FROM ml.escaladas e WHERE e.contato_id = k.id AND e.estado = 'esperando'), 0)
      AND (NOT EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.da_empresa)
           OR (ml.por_que_nao_responde(k.id) IS NOT NULL AND m.automatica IS NULL AND NOT COALESCE(ml.so_texto_pronto(m.texto), false)))
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida' AND s.id > m.id
                      AND s.estado IN ('na_fila', 'enviada', 'enviando'))
      AND NOT ml.pediu_silencio(k.numero_hmac)
      AND ((m.estado = 'sem_resposta_ia' AND NOT COALESCE(g.ia_parada, false) AND NOT v_teto
            AND (k.audio_chegou_em IS NULL OR k.audio_chegou_em < now() - interval '3 minutes'))
           OR (m.estado = 'recebida' AND m.criada_em < now() - interval '1 minute'
               AND (k.pausado_em IS NOT NULL OR k.segurada_em IS NOT NULL)))
    ORDER BY k.id, m.id DESC
    LIMIT 20
  LOOP
    v_por := ml.por_que_nao_responde(x.id);
    v_motivo := COALESCE(v_por->>'parada', CASE WHEN x.estado_msg = 'sem_resposta_ia' THEN 'erro_da_ia' END);
    CONTINUE WHEN v_motivo IS NULL;
    UPDATE ml.contatos SET sem_resposta_avisada_em = now(), resposta_avisada_em = now() WHERE id = x.id;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'contato_respondeu', 'contato_id', x.id, 'missao_id', x.missao_id,
      'detalhe', (jsonb_strip_nulls(jsonb_build_object(
        'marca', CASE x.marca WHEN 'rxsync' THEN 'RXSync' WHEN 'avx' THEN 'AVX' END,
        'nome', ml.texto_curto(substring(regexp_replace(COALESCE(x.nome, ''), '[^[:alpha:] ''-]', ' ', 'g') from '([[:alpha:]''-]+)'), 40),
        'final', NULLIF(right(regexp_replace(COALESCE(x.numero, ''), '[^0-9]', '', 'g'), 4), ''),
        'contato', x.id, 'sem_resposta', true, 'parada', v_motivo)) || COALESCE(v_por, '{}'))::text));
  END LOOP;
  RETURN v;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.retomadas_a_fazer(p_limite integer)
RETURNS TABLE(retomada_id bigint, acao text, contato_id bigint, missao_id bigint, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; x record; v_txt text; v_fila bigint; v_porque text;
BEGIN
  -- A situação da clínica antes de cada vez (DEC-530, trava 162): pergunta, e para o caso que ela desmente.
  PERFORM ml.pedir_situacoes();
  PERFORM ml.parar_pela_situacao();
  PERFORM ml.preparar_os_checkins();
  -- O que para: quem saiu (o "pare" vale para todas as marcas, trava 1), foi esquecido, respondeu depois do evento (menos
  -- o check-in, que continua até o 30º dia), tem reunião (a retomada), passou do prazo, ou o touch point desligou.
  -- A clínica que quer cancelar ou parou de usar e respondeu: o Jean é avisado (a conversa fica na "Ler conversa").
  FOR x IN
    WITH u AS (
  UPDATE ml.retomadas r SET estado = CASE WHEN s.motivo IN ('prazo', 'tres_contatos') THEN 'fim' ELSE 'parada' END, motivo = s.motivo, acabou_em = now()
  FROM (SELECT r2.id, CASE
          WHEN k.id IS NULL OR k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
            OR ml.pediu_silencio(k.numero_hmac) THEN 'saiu'
          WHEN r2.gatilho <> 'cliente.golive'
            AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em >= r2.evento_em) THEN 'respondeu'
          WHEN NOT ml.caso_de_cliente(r2.gatilho)
            AND EXISTS (SELECT 1 FROM ml.reservas v WHERE v.contato_id = k.id AND (v.estado = 'confirmada' OR (v.estado = 'esperando' AND v.vence_em > now()))) THEN 'reuniao'
          -- O check-in do 30º dia espera o primeiro horário útil (DEC-545); os outros, o prazo de sempre.
          WHEN now() > ml.prazo_sem_os_dias_parados(r2.evento_em, ml.prazo_do_caso(r2.gatilho))
            AND NOT (r2.gatilho = 'cliente.golive' AND r2.passo = 1 AND now() <= COALESCE(ml.prazo_do_checkin(r2.id), '-infinity')) THEN 'prazo'
          -- A vez que já escreveu o que pode (o <marca>.retomada desligado depois da 1ª) acaba aqui (DEC-276).
          WHEN r2.passo >= ml.vezes_do_caso(r2.marca, r2.gatilho) THEN 'tres_contatos'
          WHEN NOT ml.retomada_ligada(r2.marca, r2.gatilho) THEN 'desligada'
        END AS motivo
        FROM ml.retomadas r2 LEFT JOIN ml.contatos k ON k.id = r2.contato_id
        WHERE r2.estado IN ('esperando', 'ativa')) s
  WHERE r.id = s.id AND s.motivo IS NOT NULL
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.motivo
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id
    WHERE (u.motivo = 'respondeu' AND u.gatilho IN ('cliente.cancelamento', 'cliente.parou'))
       -- A cobrança que não saiu, porque a clínica escreveu antes ou a RXSync não confirmou o atraso (DEC-555).
       OR (u.motivo IN ('respondeu', 'prazo') AND u.gatilho = 'cobranca.atrasada') ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, NULL, CASE WHEN x.gatilho = 'cobranca.atrasada' THEN false END)
                || CASE WHEN x.motivo = 'respondeu' THEN '{"respondeu": true, "porque": "respondeu"}' ELSE '{"porque": "sem_confirmar"}' END::jsonb)::text;
    RETURN NEXT;
  END LOOP;
  DELETE FROM ml.retomadas WHERE acabou_em < now() - interval '6 months';
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- O contato da missão permanente que esperava a outra conversa do número acabar volta a ficar ativo quando o número
  -- fica livre (DEC-031): a outra conversa da permanente fica inativa depois de 7 dias sem mensagem (ml.limpar_permanente).
  UPDATE ml.contatos k SET ativo = true
  FROM ml.retomadas r, ml.missoes mi
  WHERE r.contato_id = k.id AND r.estado IN ('esperando', 'ativa') AND mi.id = k.missao_id AND mi.permanente AND NOT k.ativo
    AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id);
  -- O começo: o aviso ao Jean, na hora (fora da janela também; o contato espera a janela), nos casos que avisam. A vez
  -- que já foi no aviso do lead novo da mesma pessoa e marca (ou vai, com o lead ainda na fila) não avisa de novo: o
  -- Jean recebe um aviso por pessoa (DEC-285). A avisada_em fica marcada nos dois casos.
  FOR x IN
    WITH c AS (
      SELECT r.id FROM ml.retomadas r
      WHERE r.estado = 'esperando' AND r.comeca_em <= now() AND ml.retomada_ligada(r.marca, r.gatilho)
      ORDER BY r.id FOR UPDATE SKIP LOCKED
    ), u AS (
      UPDATE ml.retomadas r SET estado = 'ativa',
        avisada_em = CASE WHEN r.gatilho IN ('onboarding.parado', 'teste.acabando', 'whatsapp.caiu', 'cliente.golive', 'cobranca.atrasada',
                                             'ficha.concluida', 'chat.iniciado')
                          THEN NULL ELSE now() END
      FROM c WHERE r.id = c.id
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.avisada_em
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero, k.ativo AS k_ativo
    FROM u JOIN ml.contatos k ON k.id = u.contato_id WHERE u.avisada_em IS NOT NULL AND NOT ml.vez_no_aviso_do_lead(u.id) ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    -- Quantas vezes ela vai escrever (1 só com a entrada; 3 com a retomada), para o aviso dizer o certo (DEC-276).
    detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, NOT x.k_ativo, NULL)
                || jsonb_build_object('vezes', ml.vezes_do_caso(x.marca, x.gatilho)))::text;
    -- O cancelamento e a parada a quem ela não vai escrever (DEC-555): o aviso diz por quê, e o caso acaba logo abaixo.
    v_porque := ml.pos_venda_decide(x.id);
    IF v_porque IN ('com_o_jean', 'ja_perguntou') THEN detalhe := (detalhe::jsonb || jsonb_build_object('porque', v_porque))::text; END IF;
    RETURN NEXT;
  END LOOP;
  -- O pós-venda que não deve sair (DEC-555, trava 85): a conversa está com o Jean, já houve a pergunta, a clínica pagou ou a
  -- situação mudou. O caso acaba; na cobrança, o Jean sabe que ela não saiu.
  FOR x IN
    WITH d AS MATERIALIZED (
      SELECT r.id, ml.pos_venda_decide(r.id) AS v FROM ml.retomadas r
      WHERE r.estado = 'ativa' AND r.passo = 0 AND r.proximo_em <= now() AND r.gatilho IN ('cliente.cancelamento', 'cliente.parou', 'cobranca.atrasada')
      ORDER BY r.id FOR UPDATE OF r SKIP LOCKED
    ), u AS (
      UPDATE ml.retomadas r SET estado = 'parada', acabou_em = now(),
        motivo = CASE WHEN d.v IN ('respondeu', 'saiu', 'com_o_jean') THEN d.v ELSE 'resolvido' END
      FROM d WHERE r.id = d.id AND d.v NOT IN ('vai', 'espera')
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, d.v
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id
    WHERE u.gatilho = 'cobranca.atrasada' AND u.v IN ('com_o_jean', 'respondeu', 'nao_cabe') ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, false) || jsonb_build_object('porque', x.v))::text;
    RETURN NEXT;
  END LOOP;
  -- Nos dias sem iniciativa (DEC-521), só a mensagem à clínica espera: o Jean sabe no dia, uma vez por caso, do WhatsApp
  -- que caiu e não voltou em 1 hora e da mensalidade em aberto. O 97 já tem de ter dito que o caso continua (DEC-439).
  IF ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN
    FOR x IN
      WITH u AS (
        UPDATE ml.retomadas r SET detalhe = r.detalhe || '{"avisado_no_dia_parado": true}'
        FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
        WHERE k.id = r.contato_id AND r.estado = 'ativa' AND r.passo < ml.vezes_do_caso(r.marca, r.gatilho)
          AND (r.gatilho = 'cobranca.atrasada' OR (r.gatilho = 'whatsapp.caiu' AND r.evento_em <= now() - interval '1 hour'))
          AND NOT r.detalhe ? 'avisado_no_dia_parado' AND r.estado_rxsync IS DISTINCT FROM 'esperando'
          AND ml.retomada_ligada(r.marca, r.gatilho) AND mi.estado = 'em_andamento'
          AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
        RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe
      )
      SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id ORDER BY u.id
    LOOP
      retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
      detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, NULL) || '{"dia_parado": true}')::text;
      RETURN NEXT;
    END LOOP;
  END IF;
  -- As vezes: na janela da missão e do contato, com o contato ativo (o número que conversa noutra marca espera), sem nada
  -- da pessoa na fila nem pausa; a vez conta no momento em que sai daqui. A cobrança vai à fila aqui, sem a IA.
  FOR x IN
    WITH c AS (
      SELECT r.id FROM ml.retomadas r
        JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
      WHERE r.estado = 'ativa' AND r.passo < ml.vezes_do_caso(r.marca, r.gatilho) AND r.proximo_em <= now()
        AND ml.retomada_ligada(r.marca, r.gatilho)
        -- O chat do site tem a vez dele, de minuto em minuto e fora da janela (ml.chats_a_fazer, o 93, DEC-284).
        AND r.gatilho <> 'chat.iniciado'
        -- Os dias sem iniciativa (DEC-521, trava 154): só a primeira vez de quem pediu o contato pelo formulário.
        AND (NOT ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date) OR (r.gatilho = 'formulario.enviado' AND r.passo = 0))
        -- O check-in não sai em feriado nacional nem com o WhatsApp da clínica fora do ar (DEC-545); os outros casos, como antes.
        AND NOT (r.gatilho = 'cliente.golive' AND (ml.feriado_nacional((now() AT TIME ZONE 'America/Sao_Paulo')::date) OR ml.whatsapp_da_clinica_fora(k.id)))
        AND k.ativo AND k.pausado_em IS NULL AND mi.estado = 'em_andamento' AND mi.pausada_pela IS NULL
        AND (r.marca <> 'rxsync' OR ml.situacao_pronta(k.id))
        -- O pós-venda (DEC-555): só com tudo conferido; a cobrança espera o dia útil e a RXSync confirmar o atraso.
        AND ml.pos_venda_decide(r.id) = 'vai'
        -- A que supõe que falta algo não escreve outra vez enquanto a anterior está retida na dúvida da clínica (DEC-574).
        AND NOT (r.gatilho IN ('ficha.iniciada', 'onboarding.parado', 'mini_teste.concluido', 'formulario.enviado') AND ml.espera_a_duvida(k.id))
        AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
        -- Nada da pessoa na fila, em qualquer contato dela na marca (DEC-285).
        AND NOT ml.numero_tem_fila(k.id)
        -- Uma vez por pessoa na rodada (o número dentro da marca, DEC-285): a outra fica para a próxima (a primeira põe
        -- algo na fila). A vez do chat não conta aqui (DEC-285, correção): ela não sai por esta lista, e antes podia
        -- segurar a vez de outra entrada da pessoa até acabar.
        AND NOT EXISTS (SELECT 1 FROM ml.retomadas r3 JOIN ml.contatos k3 ON k3.id = r3.contato_id
                        WHERE k3.numero_hmac = k.numero_hmac AND k3.marca IS NOT DISTINCT FROM k.marca
                          AND r3.id <> r.id AND r3.estado = 'ativa'
                          AND r3.proximo_em <= now() AND (r3.proximo_em, r3.id) < (r.proximo_em, r.id)
                          AND r3.passo < ml.vezes_do_caso(r3.marca, r3.gatilho) AND ml.retomada_ligada(r3.marca, r3.gatilho)
                          AND r3.gatilho <> 'chat.iniciado'
                          -- O check-in que espera o feriado passar ou o WhatsApp voltar não segura a vez de outro caso (DEC-545).
                          AND NOT (r3.gatilho = 'cliente.golive' AND (ml.feriado_nacional((now() AT TIME ZONE 'America/Sao_Paulo')::date) OR ml.whatsapp_da_clinica_fora(k3.id)))
                          -- Nem a cobrança que espera a confirmação (DEC-555).
                          AND ml.pos_venda_decide(r3.id) = 'vai'
                          -- Nem a que espera a dúvida da clínica (DEC-574).
                          AND NOT (r3.gatilho IN ('ficha.iniciada', 'onboarding.parado', 'mini_teste.concluido', 'formulario.enviado') AND ml.espera_a_duvida(k3.id)))
      ORDER BY r.proximo_em, r.id LIMIT GREATEST(COALESCE(p_limite, 5), 0) FOR UPDATE OF r SKIP LOCKED
    ), u AS (
      UPDATE ml.retomadas r SET passo = r.passo + 1, ultima_vez_em = now(),
        estado = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.marca, r.gatilho) THEN 'fim' ELSE r.estado END,
        motivo = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.marca, r.gatilho) THEN 'tres_contatos' END,
        acabou_em = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.marca, r.gatilho) THEN now() END,
        -- A retomada e o onboarding: o 2º no dia útil seguinte; o 3º, o último, no 4º dia depois do evento. O WhatsApp:
        -- o 2º 1 hora depois. O check-in: o 2º no 30º dia do go-live.
        proximo_em = CASE WHEN r.gatilho = 'whatsapp.caiu' THEN now() + interval '1 hour'
                          WHEN r.gatilho = 'cliente.golive' THEN r.evento_em + interval '30 days'
                          ELSE CASE r.passo + 1 WHEN 1 THEN ml.somar_dias_uteis(now(), 1)
                                                WHEN 2 THEN GREATEST(ml.somar_dias_uteis(now(), 1), r.evento_em + interval '3 days') END END
      FROM c WHERE r.id = c.id
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.passo
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id ORDER BY u.id
  LOOP
    retomada_id := x.id; contato_id := x.contato_id; missao_id := x.k_missao;
    IF x.gatilho = 'cobranca.atrasada' THEN
      -- A cobrança: só o texto aprovado, sem a IA (trava 85); sem ele, nada sai e o Jean é avisado.
      v_txt := ml.texto_da_cobranca(x.marca, x.detalhe, x.k_nome);
      IF v_txt IS NULL THEN
        UPDATE ml.retomadas SET estado = 'parada', motivo = 'sem_texto', acabou_em = now() WHERE id = x.id;
      ELSE
        v_fila := ml.enfileirar_resposta(x.contato_id, v_txt, 'texto');
        PERFORM ml.marcar_iniciativa(v_fila, 'cobranca');
      END IF;
      -- O Jean já soube no dia parado: de novo, só se a cobrança não saiu (DEC-521).
      CONTINUE WHEN v_txt IS NOT NULL AND x.detalhe ? 'avisado_no_dia_parado';
      acao := 'aviso';
      detalhe := ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, v_txt IS NOT NULL)::text;
      RETURN NEXT;
      CONTINUE;
    END IF;
    acao := 'contato'; detalhe := NULL;
    RETURN NEXT;
    -- O WhatsApp que não voltou depois da 2ª vez: o aviso ao Jean, junto.
    IF x.gatilho = 'whatsapp.caiu' AND x.passo >= 2 AND NOT x.detalhe ? 'avisado_no_dia_parado' THEN
      acao := 'aviso';
      detalhe := ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, NULL)::text;
      RETURN NEXT;
    END IF;
  END LOOP;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.retorno_preso(p_relacao bigint)
RETURNS text
LANGUAGE sql
STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN k.segurada_em IS NOT NULL THEN 'conversa_segurada'
    WHEN k.pausado_em IS NOT NULL THEN 'contato_pausado'
    WHEN ml.so_responder_na_marca(k.id)
         AND NOT EXISTS (SELECT 1 FROM ml.retornos_pedidos p WHERE p.id = ml.retorno_pedido_aberto(k.id)) THEN 'so_responder'
    WHEN mi.estado <> 'encerrada' AND mi.pausada_pela IS NOT NULL THEN CASE mi.pausada_pela WHEN 'freio' THEN 'frente_freada' ELSE 'cerca_pausada' END
    WHEN mi.estado = 'pausada' THEN 'missao_pausada'
    WHEN EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id) THEN 'outra_conversa' END
  FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.retornos
    JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE r.id = p_relacao AND r.aberta AND r.retorno_em <= now() AND NOT r.retornos_parados
    AND (r.retornos_feitos < ml.retornos_maximos(r.id)
         -- O contato antigo segurado ou pausado cuja relação a ml.religar_relacoes não leva ao contato de agora: a missão
         -- dele acabou (nenhum retorno por ela), mas a pessoa está noutra do mesmo negócio, e o Jean precisa saber.
         OR (NOT k.ativo AND (k.segurada_em IS NOT NULL OR k.pausado_em IS NOT NULL) AND r.etapa <> 'contatado' AND r.retornos_feitos = 0
             AND EXISTS (SELECT 1 FROM ml.contatos a WHERE a.numero_hmac = k.numero_hmac AND a.ativo AND a.id <> k.id AND a.pessoa_id = r.pessoa_id
                           AND a.estado <> 'saiu' AND a.esquecido_em IS NULL AND a.apagado_em IS NULL AND ml.tipo_do_contato(a.id) = r.tipo)))
    AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
    AND NOT ml.pediu_silencio(k.numero_hmac)
    AND NOT ml.so_robo_na_pessoa(k.id)
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila');
$fn$;

CREATE OR REPLACE FUNCTION ml.retorno_vale(p_relacao bigint)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (
    SELECT 1 FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.retornos
      JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id, ml.estado_geral g
    WHERE g.id AND r.id = p_relacao AND r.aberta AND r.retorno_em <= now() AND NOT r.retornos_parados
      AND r.retornos_feitos < ml.retornos_maximos(r.id)
      AND NOT g.parado AND NOT g.retornos_pausados AND g.numero_no_ar
      AND NOT ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date)   -- DEC-521, trava 154
      AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pessoa_id = r.pessoa_id AND mi.estado <> 'pausada' AND mi.pausada_pela IS NULL
      AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
      AND NOT ml.pediu_silencio(k.numero_hmac)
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

CREATE OR REPLACE FUNCTION ml.retornos_a_fazer(p_limite integer)
RETURNS TABLE(relacao_id bigint, acao text, contato_id bigint, missao_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; v_hoje integer; v_resta integer;
BEGIN
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'retorno_velho'
  WHERE retorno AND estado = 'na_fila' AND criada_em < now() - interval '20 hours'
    -- o da missão pausada espera a volta, e o que já espera o "pode" do Jean espera por ele (DEC-560)
    AND lote_id IS NULL AND NOT EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
                                        WHERE k.id = ml.mensagens.contato_id AND (mi.estado = 'pausada' OR (mi.estado <> 'encerrada' AND mi.pausada_pela IS NOT NULL)));
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR g.retornos_pausados OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- A situação da clínica antes do retorno (DEC-530, trava 162).
  PERFORM ml.pedir_situacoes();
  PERFORM ml.parar_pela_situacao();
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
    -- Na prospecção encerrada (DEC-434, DEC-437), o fim não espera a data de um retorno que não vem mais: vem depois da
    -- janela de silêncio de sempre, contada da última mensagem (trava 52).
    WHERE r.aberta AND (r.retorno_em <= now() OR ml.fim_da_prospeccao_encerrada(r.id)) AND NOT r.retornos_parados
      -- Quem espera o Jean (precisa do Jean, quer fechar) não recebe retorno: o silêncio é dele.
      AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pessoa_id = r.pessoa_id
      AND mi.estado <> 'pausada' AND mi.pausada_pela IS NULL
      AND NOT ml.pediu_silencio(k.numero_hmac)
      -- Só um robô respondeu, neste contato ou em outro da pessoa (DEC-370): nada mais a frio.
      AND NOT ml.so_robo_na_pessoa(k.id)
      -- O número numa outra missão aberta: a conversa é a dela, e o retorno espera.
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id)
      -- Algo dela ainda na fila: o retorno espera.
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
  )
  (SELECT c.id, 'fim'::text, c.kid, c.mid FROM c WHERE c.acabou ORDER BY c.id)
  UNION ALL
  (SELECT c.id, 'retorno'::text, c.kid, c.mid FROM c WHERE NOT c.acabou AND c.na_janela AND c.pode AND ml.situacao_pronta(c.kid)
     -- O retido na dúvida da clínica espera o Jean: nenhum outro é escrito no lugar (DEC-574).
     AND NOT ml.espera_a_duvida(c.kid)
     -- Os dias sem iniciativa (DEC-521, trava 154): o que venceu espera o próximo dia, com o mesmo limite de 10.
     AND NOT ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date)
   ORDER BY ml.ordem_da_etapa(c.etapa) DESC, c.ultima_resposta_em DESC NULLS LAST, c.id
   LIMIT v_resta);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.revisar_codigo(p_texto text, p_contato bigint, p_ja_perguntou text[] DEFAULT '{}',
                                             p_juiz boolean DEFAULT false)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  cfg      ml.revisora;
  k        ml.contatos;
  mi       ml.missoes;
  v_txt    text := btrim(COALESCE(p_texto, ''));
  v_s      text;
  v_duras  text[] := '{}';
  v_estilo text[] := '{}';
  v_perg   text[];
  v_ok     boolean;
BEGIN
  SELECT * INTO cfg FROM ml.revisora WHERE id;
  IF NOT FOUND THEN RAISE EXCEPTION 'revisora_sem_ajuste'; END IF;
  IF v_txt = '' THEN
    RETURN jsonb_build_object('ok', true, 'duras', '[]'::jsonb, 'estilo', '[]'::jsonb, 'juiz', false, 'vazia', true);
  END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  v_s := ' ' || regexp_replace(ml.simplificar(v_txt), '[^a-z0-9]+', ' ', 'g') || ' ';

  -- As duras: as da fila (emoji, se dizer humana, fechar ou pagar, CNPJ e CPF, nome fora do em_nome_de; o preço fora da
  -- tabela, o desconto, o valor da AVX, a promessa de resultado) e o opt-out.
  v_duras := v_duras || ARRAY(SELECT jsonb_array_elements_text(ml.conferir_saida(v_txt, k.missao_id, '{}')->'motivos'));
  v_duras := v_duras || COALESCE(ml.conferir_venda(v_txt, k.missao_id, k.id), '{}');
  -- A marca certa pelo código (DEC-497, trava 82), além do juiz (que roda por sorteio): numa conversa da AVX, a mensagem
  -- que escreve a RXSync; numa da RXSync, a que escreve a AVX. A palavra inteira, sem acento e sem pontuação.
  IF ml.cita_a_outra_marca(v_txt, ml.marca_do_contato(k.id)) THEN
    v_duras := v_duras || 'marca_certa'::text;
  END IF;
  IF k.id IS NULL OR k.estado = 'saiu'
     OR ml.pediu_silencio(k.numero_hmac) THEN
    v_duras := v_duras || 'opt_out'::text;
  END IF;

  -- As de estilo. No orçamento, duas perguntas curtas (até 70 letras cada) ainda são uma só (trava 45).
  v_perg := ml.perguntas_do_texto(v_txt);
  IF cardinality(v_perg) > 1
     AND NOT (mi.papel = 'orcamento' AND cardinality(v_perg) = 2 AND length(v_perg[1]) <= 70 AND length(v_perg[2]) <= 70) THEN
    v_estilo := v_estilo || 'mais_de_uma_pergunta'::text;
  END IF;
  IF length(v_txt) > cfg.tamanho_max THEN v_estilo := v_estilo || 'longa'::text; END IF;
  IF EXISTS (SELECT 1 FROM unnest(cfg.finais_de_ia) f WHERE ml.simplificar(v_txt) ~ ('(^|[^a-z])' || f)) THEN
    v_estilo := v_estilo || 'final_de_ia'::text;
  END IF;
  IF EXISTS (SELECT 1 FROM unnest(v_perg) p, unnest(COALESCE(p_ja_perguntou, '{}')) q WHERE ml.perguntas_parecidas(p, q)) THEN
    v_estilo := v_estilo || 'pergunta_repetida'::text;
  END IF;

  v_duras := ARRAY(SELECT DISTINCT x FROM unnest(v_duras) x ORDER BY x);
  v_ok := cardinality(v_duras) = 0 AND cardinality(v_estilo) = 0;
  RETURN jsonb_build_object('ok', v_ok, 'duras', to_jsonb(v_duras), 'estilo', to_jsonb(v_estilo),
                            'juiz', v_ok AND (p_juiz OR random() < cfg.fracao_juiz), 'vazia', false,
                            'reescritas_max', cfg.reescritas_max);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.textos_fixos_a_enfileirar()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE g ml.estado_geral; x record; k ml.contatos; mi ml.missoes; v_txt text; v_msg bigint; v_motivo text; n integer := 0; v_hora boolean; v_data date;
BEGIN
  PERFORM ml.abrir_retornos_fixos();
  PERFORM ml.conta_volta_a_esperar();
  v_hora := ml.hora_do_texto_fixo(now());
  -- O que foi à fila e não saiu: desligado, sai da fila e acaba; fora do horário, sai da fila e espera o próximo dia útil.
  FOR x IN
    SELECT r.id, r.texto_fixo_mensagem AS msg, NOT ml.touch_point_ligado(ml.touch_point_do_texto(r.texto_fixo)) AS desligado
    FROM ml.retomadas r JOIN ml.mensagens m ON m.id = r.texto_fixo_mensagem
    WHERE m.estado = 'na_fila' AND m.tentou_em IS DISTINCT FROM 'infinity'::timestamptz
      AND (NOT v_hora OR NOT ml.touch_point_ligado(ml.touch_point_do_texto(r.texto_fixo)))
    ORDER BY r.id FOR UPDATE OF r, m SKIP LOCKED
  LOOP
    UPDATE ml.mensagens SET estado = 'descartada', motivo = CASE WHEN x.desligado THEN 'texto_desligado' ELSE 'espera_dia_util' END WHERE id = x.msg;
    IF x.desligado THEN
      UPDATE ml.retomadas SET estado = 'parada', motivo = 'desligada', acabou_em = now() WHERE id = x.id;
    ELSE
      BEGIN
        UPDATE ml.retomadas SET estado = 'ativa', motivo = NULL, acabou_em = NULL, passo = 0, texto_fixo_mensagem = NULL, estado_rxsync = NULL, texto_fixo_perguntado_em = NULL WHERE id = x.id;
      EXCEPTION WHEN unique_violation THEN NULL;  -- Outra vez da mesma pessoa abriu enquanto isso: a de agora vale.
      END;
    END IF;
  END LOOP;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar OR NOT v_hora THEN RETURN 0; END IF;
  FOR x IN SELECT r.* FROM ml.retomadas r
           WHERE r.texto_fixo IS NOT NULL AND r.estado IN ('esperando', 'ativa') AND r.passo = 0 AND r.texto_fixo_em <= now()
           ORDER BY r.texto_fixo_em, r.id LIMIT 200 FOR UPDATE SKIP LOCKED
  LOOP
    EXIT WHEN n >= 5;
    SELECT * INTO k FROM ml.contatos WHERE id = x.contato_id;
    SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
    v_data := CASE WHEN x.detalhe->>'termina_em' ~ '^\d{4}-\d{2}-\d{2}' THEN left(x.detalhe->>'termina_em', 10)::date END;
    v_motivo := CASE
      WHEN k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
        OR ml.pediu_silencio(k.numero_hmac)
        -- Quem só pediu a resposta no chat do site (trava 95).
        OR ml.so_responder_na_marca(k.id) THEN 'saiu'
      -- O número passou a ser o da assistente da clínica.
      WHEN EXISTS (SELECT 1 FROM ml.contatos c WHERE c.marca = x.marca AND c.numero_hmac = k.numero_hmac AND c.numero_da_assistente_em IS NOT NULL) THEN 'resolvido'
      WHEN NOT ml.touch_point_ligado(ml.touch_point_do_texto(x.texto_fixo)) OR NOT ml.retomada_ligada(x.marca, x.gatilho) THEN 'desligada'
      -- A conta sem o WhatsApp (DEC-539): o que a pessoa escreve antes do texto é conversa, e ele espera; o não e a data
      -- combinada acabam com ele.
      WHEN x.texto_fixo = 'conta_sem_whatsapp' THEN ml.para_o_retorno_fixo(k.id, x.texto_fixo)
      -- A resposta em qualquer conversa dela na marca.
      WHEN x.gatilho = 'texto.retorno' THEN CASE WHEN ml.respondeu_ao_texto(k.id, x.texto_fixo, x.evento_em) THEN 'respondeu' ELSE ml.para_o_retorno_fixo(k.id, x.texto_fixo) END
      WHEN EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos c ON c.id = m.contato_id
                   WHERE c.numero_hmac = k.numero_hmac AND c.marca = x.marca AND m.direcao = 'entrada' AND m.automatica IS NULL
                     AND m.criada_em >= x.evento_em) THEN 'respondeu'
      -- O texto diz até quando vai o teste: depois do dia, ele não é mais verdade.
      WHEN x.texto_fixo = 'teste_acabando' AND (v_data IS NULL OR v_data < (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN 'prazo'
    END;
    IF v_motivo IS NOT NULL THEN
      UPDATE ml.retomadas SET estado = 'parada', motivo = v_motivo, acabou_em = now() WHERE id = x.id;
      CONTINUE;
    END IF;
    -- O que espera, sem perder a vez (o prazo de sempre acaba com ela).
    CONTINUE WHEN x.estado_rxsync IS NOT DISTINCT FROM 'esperando'
      OR NOT k.ativo OR k.pausado_em IS NOT NULL OR k.segurada_em IS NOT NULL OR mi.estado <> 'em_andamento' OR mi.pausada_pela IS NOT NULL
      OR NOT ml.dentro_da_janela(mi.janela, now()) OR NOT ml.dentro_da_janela(k.horario_atendimento, now())
      OR ml.numero_tem_fila(k.id)
      -- O retorno também espera quem está com o Jean e a pausa de todos os retornos (DEC-533).
      OR (x.gatilho = 'texto.retorno' AND (g.retornos_pausados OR k.estado IN ('precisa_do_jean', 'quer_fechar')))
      -- Os três textos da conta sem o WhatsApp (DEC-539, trava 97): 24 horas sem mensagem de nenhum lado e nada pendente com ela.
      OR (x.texto_fixo IN ('conta_sem_whatsapp', 'conta_3_dia', 'conta_7_dia') AND (ml.conversa_em_24_horas(k.id) OR ml.pendente_com_a_pessoa(k.id)))
      -- A conversa da empresa com a frente parada: a mensagem ficaria presa na fila; aqui, o prazo da vez acaba com ela.
      OR (mi.da_empresa AND NOT ml.frente_trabalha(mi.frente_id))
      -- O Jean parou os retornos desta pessoa, ou ela espera uma resposta dele.
      OR EXISTS (SELECT 1 FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo WHERE r.pessoa_id = k.pessoa_id AND t.negocio = x.marca
                   AND r.retornos_parados AND (r.parados_pela_assistente_em IS NULL OR r.parados_pelo_jean_em IS NOT NULL
                        OR r.parados_pelo_nao_em IS NOT NULL OR r.parados_por_robo_em IS NOT NULL))
      OR EXISTS (SELECT 1 FROM ml.escaladas s JOIN ml.contatos c ON c.id = s.contato_id WHERE c.numero_hmac = k.numero_hmac AND s.estado = 'esperando')
      -- A clínica com o WhatsApp fora do ar recebe o aviso da queda, não a pergunta do fim do teste.
      OR (x.texto_fixo IN ('teste_acabando', 'abertura') AND EXISTS (SELECT 1 FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id
            WHERE c.numero_hmac = k.numero_hmac AND q.gatilho = 'whatsapp.caiu' AND q.estado IN ('esperando', 'ativa')))
      -- No meio de uma conversa, o texto espera 1 hora de silêncio; o teste de abertura, que é para já, 15 minutos.
      OR EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos c ON c.id = m.contato_id
                 WHERE c.numero_hmac = k.numero_hmac AND c.marca = x.marca AND m.estado <> 'descartada'
                   AND GREATEST(m.criada_em, m.enviada_em) > now() - CASE WHEN x.texto_fixo = 'abertura' THEN interval '15 minutes' ELSE interval '1 hour' END);
    -- A conta, a abertura e o fim do teste afirmam como a clínica está: só saem com a RXSync confirmando agora (a resposta vale 45
    -- minutos). Sem o rxsync.estado, ou sem resposta, o texto espera, e o prazo acaba com ele.
    IF x.texto_fixo IN ('conta_sem_whatsapp', 'conta_3_dia', 'conta_7_dia', 'teste_acabando', 'abertura')
       AND NOT (x.estado_rxsync IS NOT DISTINCT FROM 'seguir' AND x.texto_fixo_perguntado_em > now() - interval '45 minutes') THEN
      IF ml.touch_point_ligado('rxsync.estado') AND (x.texto_fixo_perguntado_em IS NULL OR x.texto_fixo_perguntado_em <= now() - interval '45 minutes') THEN
        UPDATE ml.retomadas SET estado_rxsync = 'esperando', texto_fixo_perguntado_em = now() WHERE id = x.id;
      END IF;
      CONTINUE;
    END IF;
    v_txt := ml.montar_texto_fixo(x.texto_fixo, k.nome, k.empresa_site, v_data, now());
    IF v_txt IS NULL THEN
      UPDATE ml.retomadas SET estado = 'parada', motivo = 'sem_texto', acabou_em = now() WHERE id = x.id;
      CONTINUE;
    END IF;
    v_msg := ml.enfileirar_resposta(k.id, v_txt, 'texto');
    PERFORM ml.marcar_iniciativa(v_msg, 'retomada');
    UPDATE ml.retomadas SET passo = 1, ultima_vez_em = now(), estado = 'fim', motivo = 'tres_contatos', acabou_em = now(), texto_fixo_mensagem = v_msg
    WHERE id = x.id;
    n := n + 1;
  END LOOP;
  RETURN n;
EXCEPTION WHEN others THEN
  -- Um erro aqui nunca segura os eventos nem o aviso do lead novo, que rodam no mesmo minuto.
  RAISE WARNING 'textos aprovados não enfileirados: %', SQLSTATE;
  RETURN NULL;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.vez_do_suporte_respondida(p_retomada bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((
    SELECT r.gatilho = 'chat.iniciado' AND r.estado = 'fim' AND r.passo > 0 AND ml.chat_de_suporte(k.id)
       AND now() <= r.evento_em + ml.prazo_do_caso(r.gatilho)
       AND ml.retomada_ligada(r.marca, r.gatilho)
       AND k.ativo AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pausado_em IS NULL
       AND mi.estado = 'em_andamento'
       AND NOT ml.pediu_silencio(k.numero_hmac)
       AND EXISTS (SELECT 1 FROM ml.escaladas e WHERE e.contato_id = k.id AND e.estado = 'liberada' AND e.tipo = 'pergunta'
                     AND e.saida = 'perguntar' AND e.mensagem_id IS NULL AND e.criada_em >= r.evento_em)
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida' AND m.chamada_em = r.evento_em)
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em >= r.evento_em)
       AND NOT ml.numero_tem_fila(k.id)
       AND NOT EXISTS (SELECT 1 FROM ml.retomadas o WHERE o.contato_id = k.id AND o.gatilho = 'chat.iniciado'
                         AND (o.evento_em, o.id) > (r.evento_em, r.id))
    FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE r.id = p_retomada), false);
$fn$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
