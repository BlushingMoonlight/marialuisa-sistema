-- 043_sem_codigos.sql — Nenhum código de confirmação em lugar nenhum.
--
-- Quem usa: o 10 (criar missão), o 11 (aprovar lote), o 12 (encerrar), o 17 (as ordens do Jean) e o 54 (esquecer).
-- Pode rodar de novo: sim. DROP ... IF EXISTS, CREATE OR REPLACE, e o DELETE e o UPDATE só acham o que sobrou.
-- O que é: a resposta do Jean à Q-076 (DEC-170). Saem todos os códigos de confirmação, como se nunca tivessem
--   existido: o do lote (ml.lotes.codigo, ml.novo_codigo_lote, a aprovar_lote pelo código), o das ordens que esperam o
--   "pode" (ml.ordens_pendentes.codigo, a ml.confirmar_ordem antiga) e o do "esquecer" (a ml.esquecer_pelo_codigo, os
--   três códigos errados da DEC-148, a ordem de esquecer à parte pedida pelo Projeto e o aviso esquecer_pedido). Tudo
--   passa a ser confirmado como os outros comandos (DEC-097): pelo WhatsApp, com o "pode" do Jean à ordem que espera;
--   pelo Projeto, com a aprovação do Jean a cada uso do execute_workflow (DEC-057).
--   - ml.aprovar_lote(p_lote bigint, p_decisao text): o lote pelo número (o lotes_esperando da "Ler estado").
--   - ml.criar_missao e ml.encerrar_missao (as do 002) e ml.esquecer_contato (a do 029): o lote nasce sem código.
--   - ml.conferir_esquecer: as conferências do "esquecer" e o que vai ser apagado, sem guardar nada (o "ver" do 54).
--   - ml.pedir_esquecer (a do 030): a ordem de esquecer do WhatsApp, que espera o "pode" como as outras.
--   - ml.esquecer: confere de novo, com o final do número que precisa bater com o contato (contato_nao_confere), e
--     apaga (o "apagar" do 54, pelo Projeto ou pelo 17 depois do "pode"); a ordem usada fica só com "feito".
--   - ml.criar_ordem_pendente, ml.descartar_pendentes e ml.ordem_esperando (as do 029), ml.recusar_ultima_ordem (a do
--     032) e ml.confirmar_ultima_ordem (a do 036): sem código e sem a ordem à parte do Projeto.
-- Apaga dado: sim (precisa do ok do Jean antes do Merge):
--   - o código de cada lote, de todas as missões (a coluna ml.lotes.codigo fica vazia, sem NOT NULL nem UNIQUE);
--   - o código de cada ordem do último dia (a ml.ordens_pendentes.codigo, vazia do mesmo jeito);
--   - as ordens de esquecer pedidas pelo Projeto que ainda estão guardadas (as de origem "projeto", do último dia);
--   - em ml.comandos, as linhas recusadas por código (codigo_errado, codigo_invalido, codigo_vencido, codigo_bloqueado);
--   - em ml.avisos, as linhas do aviso esquecer_pedido (só o evento, o canal e a hora; o texto nunca foi guardado).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- O que sai do banco (DEC-170).
DELETE FROM ml.ordens_pendentes WHERE campos->>'origem' = 'projeto';
DELETE FROM ml.comandos WHERE motivo IN ('codigo_errado', 'codigo_invalido', 'codigo_vencido', 'codigo_bloqueado');
DELETE FROM ml.avisos WHERE evento = 'esquecer_pedido';
DROP FUNCTION IF EXISTS ml.esquecer_pelo_codigo(text);
DROP FUNCTION IF EXISTS ml.confirmar_ordem(text);
DROP FUNCTION IF EXISTS ml.aprovar_lote(text, text);
DROP FUNCTION IF EXISTS ml.novo_codigo_lote();
-- As duas colunas de código ficam vazias e sem uso, sem sair. Em produção, arquivo aplicado não roda de novo, mas todo
-- arquivo precisa poder rodar de novo (o teste do banco aplica tudo duas vezes), e o 002, que não se edita, tem o
-- COMMENT ON COLUMN das duas: sem a coluna, a segunda rodada dele quebraria (como a ml.ia_config.creditos_usd do 037).
-- Nenhuma função as lê nem grava.
ALTER TABLE ml.lotes DROP CONSTRAINT IF EXISTS lotes_codigo_key;
ALTER TABLE ml.lotes DROP CONSTRAINT IF EXISTS lotes_codigo_check;
ALTER TABLE ml.lotes ALTER COLUMN codigo DROP NOT NULL;
UPDATE ml.lotes SET codigo = NULL WHERE codigo IS NOT NULL;
COMMENT ON COLUMN ml.lotes.codigo IS 'Sem uso desde a DEC-170 (nenhum código de confirmação); fica vazia porque o COMMENT ON COLUMN do 002, que pode rodar de novo, ainda a cita.';
ALTER TABLE ml.ordens_pendentes DROP CONSTRAINT IF EXISTS ordens_pendentes_codigo_key;
ALTER TABLE ml.ordens_pendentes DROP CONSTRAINT IF EXISTS ordens_pendentes_codigo_check;
ALTER TABLE ml.ordens_pendentes ALTER COLUMN codigo DROP NOT NULL;
UPDATE ml.ordens_pendentes SET codigo = NULL WHERE codigo IS NOT NULL;
COMMENT ON COLUMN ml.ordens_pendentes.codigo IS 'Sem uso desde a DEC-170 (nenhum código de confirmação); fica vazia porque o COMMENT ON COLUMN do 002, que pode rodar de novo, ainda a cita.';
COMMENT ON TABLE ml.ordens_pendentes IS 'As ordens do Jean pelo WhatsApp que enviam, mudam listas ou apagam: esperam o "pode" dele, em 15 minutos, uma de cada vez (trava 29, DEC-061, DEC-097, DEC-170). Saem em um dia.';
COMMENT ON COLUMN ml.lotes.id IS 'O número do lote: é por ele que o Jean aprova ou recusa (DEC-170).';
-- A ml.criar_missao do 002, com o lote sem código (DEC-170).
CREATE OR REPLACE FUNCTION ml.criar_missao(p_briefing jsonb, p_contatos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_missao   bigint;
  v_origem   ml.missoes;
  v_lote     bigint;
  v_janela   jsonb := CASE WHEN ml.janela_valida(p_briefing->'janela') THEN p_briefing->'janela' END;
  v_aprovar  boolean;
  v_recusas  jsonb := '[]';
  c          jsonb;
  v_num      text;
  v_motivo   text;
  i          int := 0;
BEGIN
  IF jsonb_typeof(p_contatos) IS DISTINCT FROM 'array' OR jsonb_array_length(p_contatos) = 0 THEN
    PERFORM ml.anotar_comando('criar_missao', NULL, false, 'sem_contatos');
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_contatos');
  END IF;

  -- Um lote novo na missão de origem: a retomada ou o recado (DEC-031).
  IF p_briefing ? 'origem' THEN
    SELECT * INTO v_origem FROM ml.missoes WHERE id = (p_briefing->>'origem')::bigint FOR UPDATE;
    IF NOT FOUND OR v_origem.estado = 'encerrada' THEN
      PERFORM ml.anotar_comando('criar_missao', v_origem.id, false, 'origem_invalida');
      RETURN jsonb_build_object('ok', false, 'motivo', 'origem_invalida');
    END IF;
    IF COALESCE(p_briefing->>'tipo_lote', '') NOT IN ('retomada', 'recado') THEN
      PERFORM ml.anotar_comando('criar_missao', v_origem.id, false, 'tipo_lote_invalido');
      RETURN jsonb_build_object('ok', false, 'motivo', 'tipo_lote_invalido');
    END IF;
    FOR c IN SELECT * FROM jsonb_array_elements(p_contatos) LOOP
      IF NOT EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = (c->>'contato_id')::bigint AND k.missao_id = v_origem.id
                     AND k.ativo AND k.estado <> 'saiu') THEN
        v_recusas := v_recusas || jsonb_build_object('posicao', i, 'motivo', 'contato_fora_da_missao');
      END IF;
      i := i + 1;
    END LOOP;
    IF jsonb_array_length(v_recusas) > 0 THEN
      PERFORM ml.anotar_comando('criar_missao', v_origem.id, false, 'contato_recusado');
      RETURN jsonb_build_object('ok', false, 'motivo', 'contato_recusado', 'recusas', v_recusas);
    END IF;
    INSERT INTO ml.lotes (missao_id, tipo, liberado)
    VALUES (v_origem.id, p_briefing->>'tipo_lote', NOT v_origem.aprovar_antes) RETURNING id INTO v_lote;
    IF v_origem.estado = 'parecer_pronto' AND p_briefing->>'tipo_lote' = 'retomada' THEN
      UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = v_origem.id;
    END IF;
    PERFORM ml.anotar_comando('criar_missao', v_origem.id, true, NULL);
    RETURN jsonb_build_object('ok', true, 'missao_id', v_origem.id, 'lote_id', v_lote,
                              'aprovar_antes', v_origem.aprovar_antes);
  END IF;

  -- O briefing fechado (trava 7, DEC-004).
  -- Janela mandada e que não vale: recusa, para não sumir o que o Jean pediu.
  IF jsonb_typeof(p_briefing->'janela') IS NOT NULL AND jsonb_typeof(p_briefing->'janela') <> 'null'
     AND NOT ml.janela_valida(p_briefing->'janela') THEN
    PERFORM ml.anotar_comando('criar_missao', NULL, false, 'janela_invalida');
    RETURN jsonb_build_object('ok', false, 'motivo', 'janela_invalida');
  END IF;
  IF COALESCE(trim(p_briefing->>'objetivo'), '') = '' OR COALESCE(trim(p_briefing->>'publico'), '') = ''
     OR COALESCE(trim(p_briefing->>'em_nome_de'), '') = '' OR jsonb_typeof(p_briefing->'aprovar_antes') <> 'boolean' THEN
    PERFORM ml.anotar_comando('criar_missao', NULL, false, 'briefing_incompleto');
    RETURN jsonb_build_object('ok', false, 'motivo', 'briefing_incompleto');
  END IF;
  v_aprovar := (p_briefing->>'aprovar_antes')::boolean;

  FOR c IN SELECT * FROM jsonb_array_elements(p_contatos) LOOP
    v_motivo := NULL;
    v_num := CASE WHEN c->>'tipo' = 'grupo' THEN c->>'numero' ELSE ml.normalizar_numero(c->>'numero') END;
    IF COALESCE(c->>'tipo', '') NOT IN ('empresa', 'pessoa', 'grupo') THEN v_motivo := 'tipo_invalido';
    ELSIF COALESCE(c->>'numero_hmac', '') !~ '^[0-9a-f]{64}$' OR v_num IS NULL THEN v_motivo := 'numero_invalido';
    ELSIF COALESCE(trim(c->>'origem_detalhe'), '') = '' OR COALESCE(trim(c->>'base_legal'), '') = ''
       OR COALESCE(c->>'origem', '') NOT IN ('pesquisa', 'indicacao_jean', 'convite_pesquisa', 'convite_jean') THEN
      v_motivo := 'sem_origem_ou_base_legal';                                                   -- trava 18
    ELSIF c->>'tipo' = 'grupo' AND c->>'origem' NOT IN ('convite_pesquisa', 'convite_jean') THEN
      v_motivo := 'grupo_sem_convite_valido';                                                   -- trava 21
    ELSIF c->>'tipo' <> 'grupo' AND c->>'origem' IN ('convite_pesquisa', 'convite_jean') THEN
      v_motivo := 'origem_invalida';
    ELSIF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = c->>'numero_hmac') THEN
      v_motivo := 'bloqueado';                                                                  -- trava 1
    ELSIF EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = c->>'numero_hmac') THEN
      v_motivo := 'nao_responder';                                                              -- trava 28
    ELSIF EXISTS (SELECT 1 FROM ml.contatos k WHERE k.numero_hmac = c->>'numero_hmac' AND k.ativo) THEN
      v_motivo := 'ja_em_missao_ativa';                                                         -- DEC-031
    ELSIF c->>'origem' <> 'indicacao_jean'
       AND EXISTS (SELECT 1 FROM ml.numeros_citados x WHERE x.numero_hmac = c->>'numero_hmac') THEN
      v_motivo := 'numero_de_conversa';                                                         -- travas 9 e 24
    ELSIF jsonb_typeof(c->'horario_atendimento') IS NOT NULL AND jsonb_typeof(c->'horario_atendimento') <> 'null'
       AND NOT ml.janela_valida(c->'horario_atendimento') THEN
      v_motivo := 'horario_invalido';
    ELSIF v_janela IS NULL AND NOT ml.janela_valida(c->'horario_atendimento') THEN
      v_motivo := 'sem_horario';                                                                -- trava 2
    END IF;
    IF v_motivo IS NOT NULL THEN
      v_recusas := v_recusas || jsonb_build_object('posicao', i, 'motivo', v_motivo);
    END IF;
    i := i + 1;
  END LOOP;
  IF (SELECT count(DISTINCT e->>'numero_hmac') FROM jsonb_array_elements(p_contatos) e) < jsonb_array_length(p_contatos) THEN
    v_recusas := v_recusas || jsonb_build_object('posicao', -1, 'motivo', 'numero_repetido');
  END IF;
  IF jsonb_array_length(v_recusas) > 0 THEN
    PERFORM ml.anotar_comando('criar_missao', NULL, false, 'contato_recusado');
    RETURN jsonb_build_object('ok', false, 'motivo', 'contato_recusado', 'recusas', v_recusas);
  END IF;

  INSERT INTO ml.missoes (estado, objetivo, publico, faixa, prazo_decisao, prazo_entrega, tom, em_nome_de, aprovar_antes,
                          janela, ritmo, pode_dizer)
  VALUES (CASE WHEN v_aprovar THEN 'aguardando' ELSE 'em_andamento' END, p_briefing->>'objetivo', p_briefing->>'publico',
          p_briefing->>'faixa', (p_briefing->>'prazo_decisao')::date, p_briefing->>'prazo_entrega', p_briefing->>'tom',
          p_briefing->>'em_nome_de', v_aprovar, v_janela, p_briefing->>'ritmo',
          COALESCE(ARRAY(SELECT jsonb_array_elements_text(p_briefing->'pode_dizer')), '{}'))
  RETURNING id INTO v_missao;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, horario_atendimento)
  SELECT v_missao, e->>'tipo', e->>'nome',
         CASE WHEN e->>'tipo' = 'grupo' THEN e->>'numero' ELSE ml.normalizar_numero(e->>'numero') END,
         e->>'numero_hmac', e->>'origem', e->>'origem_detalhe', e->>'base_legal',
         CASE WHEN ml.janela_valida(e->'horario_atendimento') THEN e->'horario_atendimento' END
  FROM jsonb_array_elements(p_contatos) e;
  INSERT INTO ml.avisos_preferencias (missao_id, preferencia) VALUES (v_missao, NULLIF(trim(p_briefing->>'aviso'), ''));
  INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (v_missao, 'primeiro', NOT v_aprovar)
  RETURNING id INTO v_lote;
  PERFORM ml.anotar_comando('criar_missao', v_missao, true, NULL);
  RETURN jsonb_build_object('ok', true, 'missao_id', v_missao, 'lote_id', v_lote,
                            'aprovar_antes', v_aprovar);
END
$fn$;
-- O 11: aprova ou recusa o lote pelo número (o da "Ler estado" e do aviso), com o "pode" do Jean pelo WhatsApp ou a
-- aprovação dele a cada uso pelo Projeto (trava 7, DEC-170).
CREATE OR REPLACE FUNCTION ml.aprovar_lote(p_lote bigint, p_decisao text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_lote ml.lotes;
BEGIN
  SELECT * INTO v_lote FROM ml.lotes WHERE id = p_lote FOR UPDATE;
  IF NOT FOUND OR v_lote.decidido_em IS NOT NULL OR v_lote.liberado OR v_lote.recusado THEN
    PERFORM ml.anotar_comando('aprovar_lote', v_lote.missao_id, false, 'lote_invalido');
    RETURN jsonb_build_object('ok', false, 'motivo', 'lote_invalido');
  END IF;
  IF p_decisao = 'aprovar' THEN
    UPDATE ml.lotes SET liberado = true, decidido_em = now() WHERE id = v_lote.id;
    UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = v_lote.missao_id AND estado = 'aguardando';
  ELSIF p_decisao = 'recusar' THEN
    UPDATE ml.lotes SET recusado = true, decidido_em = now() WHERE id = v_lote.id;
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'lote_recusado' WHERE lote_id = v_lote.id AND estado = 'na_fila';
    IF v_lote.tipo = 'primeiro' THEN
      UPDATE ml.missoes SET estado = 'encerrada', encerrada_em = now() WHERE id = v_lote.missao_id;
      UPDATE ml.contatos SET ativo = false WHERE missao_id = v_lote.missao_id;
    END IF;
  ELSE
    PERFORM ml.anotar_comando('aprovar_lote', v_lote.missao_id, false, 'decisao_invalida');
    RETURN jsonb_build_object('ok', false, 'motivo', 'decisao_invalida');
  END IF;
  PERFORM ml.anotar_comando('aprovar_lote', v_lote.missao_id, true, NULL);
  RETURN jsonb_build_object('ok', true, 'missao_id', v_lote.missao_id, 'lote_id', v_lote.id, 'decisao', p_decisao);
END
$fn$;
COMMENT ON FUNCTION ml.aprovar_lote(bigint, text) IS 'Workflow 11: aprova ou recusa o lote que espera, pelo número; o lote que não espera é recusado (lote_invalido); recusar o primeiro encerra, recusar outro descarta o lote (trava 7, DEC-170).';

-- A ml.encerrar_missao do 002, com o lote do agradecimento sem código (DEC-170).
CREATE OR REPLACE FUNCTION ml.encerrar_missao(p_missao bigint, p_acao text, p_agradecer boolean, p_escolhidos bigint[])
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_m      ml.missoes;
  v_lote   bigint;
BEGIN
  SELECT * INTO v_m FROM ml.missoes WHERE id = p_missao FOR UPDATE;
  IF NOT FOUND OR v_m.estado = 'encerrada' THEN
    PERFORM ml.anotar_comando('pausar_missao', p_missao, false, 'missao_invalida');
    RETURN jsonb_build_object('ok', false, 'motivo', 'missao_invalida');
  END IF;
  IF p_acao = 'pausar' AND v_m.estado IN ('em_andamento', 'aguardando', 'parecer_pronto') THEN
    UPDATE ml.missoes SET estado = 'pausada' WHERE id = p_missao;
  ELSIF p_acao = 'retomar' AND v_m.estado = 'pausada' THEN
    UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = p_missao;
  ELSIF p_acao = 'encerrar' THEN
    UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'missao_encerrada'
    FROM ml.contatos k WHERE m.contato_id = k.id AND k.missao_id = p_missao AND m.estado IN ('na_fila', 'sem_resposta_ia');
    UPDATE ml.missoes SET estado = 'encerrada', encerrada_em = now() WHERE id = p_missao;
    IF COALESCE(p_agradecer, false) THEN
      INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em)
      VALUES (p_missao, 'agradecimento', true, now()) RETURNING id INTO v_lote;
    ELSE
      UPDATE ml.contatos SET ativo = false WHERE missao_id = p_missao;
    END IF;
  ELSE
    PERFORM ml.anotar_comando('pausar_missao', p_missao, false, 'acao_invalida');
    RETURN jsonb_build_object('ok', false, 'motivo', 'acao_invalida');
  END IF;
  PERFORM ml.anotar_comando('pausar_missao', p_missao, true, NULL);
  RETURN jsonb_build_object('ok', true, 'missao_id', p_missao, 'acao', p_acao, 'lote_agradecimento', v_lote,
                            'agradecer_a', (SELECT COALESCE(jsonb_agg(k.id), '[]') FROM ml.contatos k
                                            WHERE k.missao_id = p_missao AND v_lote IS NOT NULL
                                              AND k.estado IN ('respondeu','proposta_recebida','quer_fechar','precisa_do_jean')
                                              AND NOT (k.id = ANY (COALESCE(p_escolhidos, '{}')))));
END
$fn$;
-- A ml.esquecer_contato do 029, com o lote do agradecimento sem código e a ordem usada limpa (só "feito"); só pela
-- ml.esquecer (DEC-170).
CREATE OR REPLACE FUNCTION ml.esquecer_contato(p_contato bigint, p_nao_responder boolean, p_agradecer boolean, p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; v jsonb; v_ids bigint[]; v_missoes bigint[]; v_lids text[]; v_lote bigint; v_final text; v_lista boolean := false;
BEGIN
  v := ml.ver_esquecer(p_contato);
  IF NOT (v->>'ok')::boolean THEN RETURN ml.recusar_comando('esquecer', NULL, v->>'motivo'); END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  v_ids := ARRAY(SELECT x.id FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.esquecido_em IS NULL ORDER BY x.id);
  v_missoes := ARRAY(SELECT DISTINCT x.missao_id FROM ml.contatos x WHERE x.id = ANY (v_ids));
  v_lids := ARRAY(SELECT x.lid_hmac FROM ml.contatos x WHERE x.id = ANY (v_ids) AND x.lid_hmac IS NOT NULL);
  v_final := NULLIF(right(regexp_replace(COALESCE(k.numero, ''), '\D', '', 'g'), 4), '');
  -- O parecer que cita a pessoa sai inteiro (o texto pode ter o nome e o que ela disse); o Jean pode pedir outro.
  UPDATE ml.pareceres p SET citacoes = '[]', texto = 'Parecer apagado porque o Jean pediu para esquecer um contato desta missão (DEC-142).'
  WHERE EXISTS (SELECT 1 FROM jsonb_array_elements(p.citacoes) e
                WHERE (e->>'contato_id') ~ '^[0-9]{1,18}$' AND (e->>'contato_id')::bigint = ANY (v_ids));
  -- As conversas, o combinado, os recados, as fichas e o teto, de todas as missões com o mesmo número; as mensagens de
  -- fora do mesmo número (que já não têm texto) e o que ele escreveu num grupo.
  DELETE FROM ml.mensagens WHERE contato_id = ANY (v_ids) OR (contato_id IS NULL AND numero_hmac = k.numero_hmac)
    OR (direcao = 'entrada' AND numero_hmac = k.numero_hmac);
  DELETE FROM ml.campos_extraidos WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.recados WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.fichas_passagem WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.tetos_avisados WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.sem_numero_avisados WHERE lid_hmac = ANY (v_lids);
  -- A ordem de esquecer usada não guarda mais nada da pessoa (o agradecimento, o final do número): só "feito".
  UPDATE ml.ordens_pendentes SET campos = '{"feito": true}'
  WHERE comando = 'esquecer' AND (campos->>'contato_id') ~ '^[0-9]{1,18}$' AND (campos->>'contato_id')::bigint = ANY (v_ids);
  IF p_agradecer THEN
    -- Fica só o contato (o número, sem o resto), fora das conversas, até o agradecimento sair; a limpeza o apaga.
    DELETE FROM ml.contatos WHERE id = ANY (v_ids) AND id <> k.id;
    UPDATE ml.contatos SET ativo = false, apagado_em = now(), esquecido_em = now(), nome = 'esquecido a pedido do Jean',
      horario_atendimento = NULL, negocio_interesse = NULL WHERE id = k.id;
    INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em)
    VALUES (k.missao_id, 'agradecimento', true, now()) RETURNING id INTO v_lote;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
    VALUES (k.id, k.numero_hmac, v_lote, 'saida', p_mensagem, 'texto', 'na_fila');
  ELSE
    DELETE FROM ml.contatos WHERE id = ANY (v_ids);
  END IF;
  -- A missão que ficou sem ninguém (fora a secretária, que não encerra) termina.
  UPDATE ml.missoes mi SET estado = 'encerrada', encerrada_em = now()
  WHERE mi.id = ANY (v_missoes) AND mi.papel <> 'secretaria' AND mi.estado <> 'encerrada'
    AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.missao_id = mi.id AND x.esquecido_em IS NULL);
  IF p_nao_responder AND v_final IS NOT NULL THEN
    INSERT INTO ml.nao_responder (numero_hmac, final_numero, rotulo) VALUES (k.numero_hmac, v_final, 'esquecido a pedido')
    ON CONFLICT (numero_hmac) DO NOTHING;
    v_lista := true;
  END IF;
  PERFORM ml.anotar_comando('esquecer', NULL, true, NULL);
  RETURN jsonb_build_object('ok', true, 'apagados', v - 'ok' - 'nome' - 'contato_id' - 'tipo', 'nao_responder', v_lista, 'agradecer', p_agradecer);
END
$fn$;
-- As conferências do "esquecer" (as da ml.pedir_esquecer do 030) e o que vai ser apagado, sem guardar nada: o "ver"
-- do 54, pelo Projeto, e o começo da ml.pedir_esquecer e da ml.esquecer (DEC-170).
CREATE OR REPLACE FUNCTION ml.conferir_esquecer(p_campos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v jsonb; v_id bigint; v_nr boolean; v_ag boolean; v_msg text;
BEGIN
  v_id  := CASE WHEN COALESCE(p_campos->>'contato_id', '') ~ '^[0-9]{1,18}$' THEN (p_campos->>'contato_id')::bigint END;
  v_nr  := COALESCE(p_campos->>'nao_responder', 'false') IN ('true', 'sim');
  v_ag  := COALESCE(p_campos->>'agradecer', 'false') IN ('true', 'sim');
  v_msg := btrim(COALESCE(p_campos->>'mensagem', ''));
  v := ml.ver_esquecer(v_id);
  IF NOT (v->>'ok')::boolean THEN RETURN ml.recusar_comando('esquecer', NULL, v->>'motivo'); END IF;
  -- O agradecimento precisa do texto, que o Jean vê no "pode"; e não vai a quem entra na lista dos que ela não responde.
  IF v_ag AND v_msg = '' THEN RETURN ml.recusar_comando('esquecer', NULL, 'sem_mensagem'); END IF;
  -- O agradecimento cabe inteiro no aviso que o Jean vê (trava 29).
  IF v_ag AND length(v_msg) > 300 THEN RETURN ml.recusar_comando('esquecer', NULL, 'mensagem_longa'); END IF;
  IF v_ag AND v_nr THEN RETURN ml.recusar_comando('esquecer', NULL, 'agradecer_e_nao_responder'); END IF;
  -- Quem pediu para sair não recebe agradecimento (sairia descartado em silêncio, DEC-145).
  IF v_ag AND EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = v_id AND (k.estado = 'saiu'
                      OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac))) THEN
    RETURN ml.recusar_comando('esquecer', NULL, 'agradecer_saiu');
  END IF;
  IF (v_nr OR v_ag) AND v->>'final' IS NULL THEN RETURN ml.recusar_comando('esquecer', NULL, 'sem_numero'); END IF;
  RETURN jsonb_build_object('ok', true, 'contato_id', v_id, 'previa', v, 'nao_responder', v_nr, 'agradecer', v_ag,
                            'mensagem', CASE WHEN v_ag THEN v_msg ELSE '' END);
END
$fn$;
COMMENT ON FUNCTION ml.conferir_esquecer(jsonb) IS 'Workflows 17 e 54: confere o pedido de esquecer uma pessoa e devolve o que vai ser apagado, sem guardar nada (DEC-142, DEC-170).';

-- A ml.pedir_esquecer do 030, sem código: a ordem de esquecer do WhatsApp espera o "pode" como as outras (DEC-170).
CREATE OR REPLACE FUNCTION ml.pedir_esquecer(p_campos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; o jsonb;
BEGIN
  r := ml.conferir_esquecer(p_campos);
  IF NOT (r->>'ok')::boolean THEN RETURN r; END IF;
  o := ml.criar_ordem_pendente('esquecer', jsonb_build_object('contato_id', r->'contato_id', 'final', COALESCE(r->'previa'->>'final', ''),
                                                              'nao_responder', r->'nao_responder', 'agradecer', r->'agradecer',
                                                              'mensagem', r->'mensagem'));
  IF NOT (o->>'ok')::boolean THEN RETURN o; END IF;
  RETURN r - 'contato_id';
END
$fn$;
COMMENT ON FUNCTION ml.pedir_esquecer(jsonb) IS 'Workflow 17: o pedido de esquecer uma pessoa; mostra o que vai apagar e guarda a ordem, que espera o "pode" do Jean (trava 29, DEC-142, DEC-170).';

-- O "esquecer" em si: confere de novo e apaga. Pelo Projeto, com a aprovação do Jean a cada uso; pelo 17, depois do
-- "pode" dele à ordem que mostrou o que ia ser apagado (trava 43, DEC-170).
CREATE OR REPLACE FUNCTION ml.esquecer(p_campos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb;
BEGIN
  r := ml.conferir_esquecer(p_campos);
  IF NOT (r->>'ok')::boolean THEN RETURN r; END IF;
  -- O final do número vem junto com o contato e precisa bater: a aprovação mostra quem vai ser apagado, e um contato
  -- trocado (um número interno errado, ou de um texto de terceiro) é recusado.
  IF regexp_replace(COALESCE(p_campos->>'final', ''), '\D', '', 'g') IS DISTINCT FROM COALESCE(r->'previa'->>'final', '') THEN
    RETURN ml.recusar_comando('esquecer', NULL, 'contato_nao_confere');
  END IF;
  RETURN ml.esquecer_contato((r->>'contato_id')::bigint, (r->>'nao_responder')::boolean, (r->>'agradecer')::boolean, r->>'mensagem');
END
$fn$;
COMMENT ON FUNCTION ml.esquecer(jsonb) IS 'Workflow 54: o "esquecer" confirmado como os outros comandos (pelo "pode" do Jean ou pela aprovação dele a cada uso); confere de novo, com o final do número que precisa bater com o contato, e apaga (trava 43, DEC-142, DEC-170).';

-- A ml.criar_ordem_pendente, a ml.descartar_pendentes e a ml.ordem_esperando do 029, sem código e sem a ordem à parte
-- do Projeto (DEC-170).
CREATE OR REPLACE FUNCTION ml.criar_ordem_pendente(p_comando text, p_campos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c text;
BEGIN
  UPDATE ml.ordens_pendentes SET descartada = true WHERE usada_em IS NULL AND NOT descartada;
  -- A mesma mensagem aos mesmos contatos, nos últimos 30 minutos: não volta a esperar o "pode" (DEC-099, trava 35).
  c := ml.ordem_repetida(p_comando, p_campos);
  IF c IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'repetida', 'situacao', c); END IF;
  INSERT INTO ml.ordens_pendentes (comando, campos, expira_em)
  VALUES (p_comando, COALESCE(p_campos, '{}'), now() + interval '15 minutes');
  RETURN jsonb_build_object('ok', true);
END
$fn$;
COMMENT ON FUNCTION ml.criar_ordem_pendente(text, jsonb) IS 'Workflow 17: a ordem que espera o "pode", por 15 minutos, uma de cada vez; a que repete uma mensagem dos últimos 30 minutos é recusada (repetida, com a situação) (trava 29, trava 35, DEC-097, DEC-099, DEC-170).';

CREATE OR REPLACE FUNCTION ml.descartar_pendentes()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer;
BEGIN
  UPDATE ml.ordens_pendentes SET descartada = true WHERE usada_em IS NULL AND NOT descartada;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.descartar_pendentes() IS 'Workflow 17: descarta a ordem que esperava o "pode" quando o Jean manda outra mensagem (DEC-097, DEC-170).';

CREATE OR REPLACE FUNCTION ml.ordem_esperando()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN o.id IS NOT NULL AND o.usada_em IS NULL AND NOT o.descartada AND o.expira_em >= now()
              THEN jsonb_build_object('comando', o.comando, 'campos', o.campos) END
  FROM (SELECT NULL::bigint AS x) z
  LEFT JOIN LATERAL (SELECT * FROM ml.ordens_pendentes ORDER BY id DESC LIMIT 1) o ON true;
$fn$;
COMMENT ON FUNCTION ml.ordem_esperando() IS 'Workflow 17: a ordem que espera o "pode" agora, para o ajuste do Jean ("sim, mas..."), sem descartá-la (DEC-124, DEC-170).';

-- A ml.recusar_ultima_ordem do 032, sem a ordem à parte do Projeto (DEC-170).
CREATE OR REPLACE FUNCTION ml.recusar_ultima_ordem()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE o ml.ordens_pendentes;
BEGIN
  SELECT * INTO o FROM ml.ordens_pendentes ORDER BY id DESC LIMIT 1 FOR UPDATE;
  -- A última já rodou há pouco: o "não" chegou tarde, e ela diz como parar (pausar a missão ou o "parar tudo").
  IF FOUND AND o.usada_em IS NOT NULL AND o.usada_em > now() - interval '30 minutes' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'ja_confirmada', 'comando', o.comando);
  END IF;
  IF NOT FOUND OR o.usada_em IS NOT NULL OR o.descartada OR o.expira_em < now() THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'nada_esperando');
  END IF;
  UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
  RETURN jsonb_build_object('ok', true, 'comando', o.comando);
END
$fn$;
COMMENT ON FUNCTION ml.recusar_ultima_ordem() IS 'Workflow 17: o "não", "deixa" ou "cancela" do Jean descarta a ordem que espera o "pode"; a que já rodou há pouco diz ja_confirmada (DEC-124, DEC-170).';

-- A ml.confirmar_ultima_ordem do 036, sem código e sem a ordem à parte do Projeto (DEC-170).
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
    RETURN jsonb_build_object('ok', false, 'motivo', 'vencida');
  END IF;
  -- A mensagem já saiu (ou está para sair) enquanto a ordem esperava (trava 35): não roda de novo.
  IF ml.ordem_repetida(o.comando, o.campos) IS NOT NULL THEN
    UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'repetida', 'situacao', ml.ordem_repetida(o.comando, o.campos));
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
COMMENT ON FUNCTION ml.confirmar_ultima_ordem(boolean, text) IS 'Workflow 17: o sim confirma a última ordem que espera, em 15 minutos; o sim fraco, só se o "Pode?" foi a última mensagem dela ao Jean, e a reação, só na mensagem do "Pode?" (DEC-097, DEC-124, DEC-154, DEC-155, DEC-170).';

COMMENT ON FUNCTION ml.criar_missao(jsonb, jsonb) IS 'Workflow 10: cria a missão (ou o lote da retomada e do recado) com todas as recusas das travas 1, 2, 7, 9, 18, 21, 24 e 28; o lote nasce sem código (DEC-170).';
COMMENT ON FUNCTION ml.encerrar_missao(bigint, text, boolean, bigint[]) IS 'Workflow 12: pausar, retomar ou encerrar; ao encerrar, cria o lote do agradecimento a quem respondeu, menos os escolhidos.';
COMMENT ON FUNCTION ml.esquecer_contato(bigint, boolean, boolean, text) IS 'O "esquecer" (DEC-142): apaga as conversas e os dados da pessoa em todas as missões com o mesmo número, menos as travas (o bloqueio, a lista do não, os números vistos); só pela ml.esquecer (DEC-170).';

REVOKE ALL ON FUNCTION ml.criar_missao(jsonb, jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.aprovar_lote(bigint, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.encerrar_missao(bigint, text, boolean, bigint[]) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.esquecer_contato(bigint, boolean, boolean, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.conferir_esquecer(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.pedir_esquecer(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.esquecer(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.criar_ordem_pendente(text, jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.descartar_pendentes() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.ordem_esperando() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.recusar_ultima_ordem() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.confirmar_ultima_ordem(boolean, text) FROM PUBLIC;
