-- Dados inventados. Teste: o recado marcado a quem está numa missão encerrada segue a janela padrão e o horário do contato (sql/424, DEC-686, trava 170).
BEGIN;
-- O relógio do teste, que anda (como o do 307): as funções do ml leem a ml.now() antes da pg_catalog.now().
CREATE FUNCTION ml.now() RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT current_setting('t424.agora')::timestamptz $$;
CREATE FUNCTION pg_temp.hora() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  IF TG_TABLE_NAME = 'mensagens' THEN NEW.criada_em := ml.now(); ELSE NEW.criado_em := ml.now(); END IF; RETURN NEW; END $$;
CREATE TRIGGER a_hora BEFORE INSERT ON ml.mensagens FOR EACH ROW EXECUTE FUNCTION pg_temp.hora();
CREATE TRIGGER a_hora BEFORE INSERT ON ml.lotes FOR EACH ROW EXECUTE FUNCTION pg_temp.hora();
CREATE TRIGGER a_hora BEFORE INSERT ON ml.recados_agendados FOR EACH ROW EXECUTE FUNCTION pg_temp.hora();
CREATE FUNCTION pg_temp.relogio(p text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('t424.agora', p, true) $$;
-- O dia sem iniciativa de verdade (o testar_banco.sh o desliga para os outros testes).
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT ml.dia_sem_iniciativa_de_verdade(p_dia) $$;
CREATE TEMP TABLE saidas (contato bigint, acao text, texto text) ON COMMIT DROP;
SELECT pg_temp.relogio('2027-01-04 09:00-03');
-- Um contato de uma prospecção inventada da RXSync, com a abertura que saiu, o que ele respondeu e a missão já encerrada.
CREATE FUNCTION pg_temp.novo(p text, p_fala text DEFAULT 'Oi, pode mandar por e-mail') RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE r jsonb; m bigint; k bigint; l bigint; h text := encode(sha256(('e424' || p)::bytea), 'hex'); v_agora text := current_setting('t424.agora');
BEGIN
  -- A conversa foi 5 dias antes.
  PERFORM pg_temp.relogio((v_agora::timestamptz - interval '5 days')::text);
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a RXSync","aprovar_antes":false}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Empresa ' || p,'numero','11 98767-' || lpad(p, 4, '0'),'numero_hmac',h,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint; UPDATE ml.missoes SET papel = 'prospeccao', negocio = 'rxsync', marca = 'rxsync', papel_negocio = 4 WHERE id = m;
  SELECT id INTO k FROM ml.contatos WHERE missao_id = m; UPDATE ml.contatos SET marca = 'rxsync', papel_negocio = 4 WHERE id = k;
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (m, 'primeiro', true, ml.now()) RETURNING id INTO l;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, enviada_em) VALUES (k, h, l, 'saida', 'Oi, aqui é a Maria', 'texto', 'enviada', ml.now());
  IF p_fala IS NOT NULL THEN
    PERFORM ml.receber_mensagem(h, h, false, p_fala, 'texto', '{}');
    UPDATE ml.contatos SET estado = 'lead' WHERE id = k;
  END IF;
  UPDATE ml.missoes SET estado = 'encerrada', encerrada_em = ml.now() WHERE id = m; UPDATE ml.contatos SET ativo = false WHERE id = k;
  PERFORM pg_temp.relogio(v_agora);
  RETURN k;
END $f$;
CREATE FUNCTION pg_temp.marca(k bigint, q text, t text, p_so boolean DEFAULT false) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT ml.criar_missao_ou_agendar(jsonb_build_object('tipo_lote', 'recado', 'quando', q, 'so_se_nao_responder', p_so), jsonb_build_array(jsonb_build_object('contato_id', k)), t) $f$;
-- Uma rodada do 22 (a consulta de verdade dele), com o envio que a Evolution aceitou.
\set consulta_22 `node -e "process.stdout.write(JSON.parse(require('fs').readFileSync('n8n/22 - Conversas - Enviar.json', 'utf8')).nodes.find(n => n.name === 'Pegar a fila').parameters.query.replace(/;\s*$/, '').replace('\$1', \"''\").replace('\$2', \"''\"))"`
SELECT set_config('t424.q22', :'consulta_22', true) IS NOT NULL AS lida;
CREATE FUNCTION pg_temp.roda(p text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE f record;
BEGIN
  PERFORM pg_temp.relogio(p);
  FOR f IN EXECUTE current_setting('t424.q22') LOOP
    IF f.acao = 'enviar' THEN UPDATE ml.mensagens SET estado = 'enviada', enviada_em = ml.now(), enviando_em = NULL WHERE id = f.mensagem_id; INSERT INTO saidas VALUES (f.contato_id, 'enviar', f.texto);
    ELSIF f.acao <> 'reescrever' THEN INSERT INTO saidas VALUES (f.contato_id, f.acao, f.motivo); END IF;
  END LOOP;
END $f$;
CREATE FUNCTION pg_temp.viu() RETURNS text LANGUAGE plpgsql AS $f$ DECLARE v text; BEGIN SELECT string_agg(acao || ' ' || texto, ' | ') INTO v FROM saidas; TRUNCATE saidas; RETURN COALESCE(v, '(nada)'); END $f$;


DO $t$
DECLARE k bigint; m bigint; r jsonb; v text; t1 CONSTANT text := 'Aqui é a Maria, da RXSync. A proposta chegou para quem avalia?';
BEGIN
  PERFORM ml.marcar_numero(true); UPDATE ml.missoes SET estado = 'encerrada' WHERE estado <> 'encerrada'; UPDATE ml.estado_geral SET parado = false;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  k := pg_temp.novo('1'); SELECT missao_id INTO m FROM ml.contatos WHERE id = k;
  UPDATE ml.missoes SET janela = '{"inicio": "13:30", "fim": "15:10"}' WHERE id = m;

  -- 1. Com a missão aberta, a janela dela vale.
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  ASSERT ml.agendado_segura(k, '2027-01-05 09:00-03') = 'fora_do_horario' AND ml.agendado_segura(k, '2027-01-05 14:00-03') IS NULL, '1: a janela da missão aberta não valeu';
  UPDATE ml.missoes SET estado = 'encerrada' WHERE id = m;

  -- 2. Encerrada, vale a padrão: nem à noite, nem no domingo.
  FOREACH v IN ARRAY ARRAY['2027-01-05 20:00', '2027-01-05 07:30', '2027-01-09 13:00', '2027-01-10 10:00'] LOOP
    r := pg_temp.marca(k, v, t1); ASSERT r->>'motivo' = 'fora_do_horario', '2: ' || v || ' ' || r::text;
  END LOOP;

  -- 3. O horário do contato continua valendo.
  UPDATE ml.contatos SET horario_atendimento = '{"inicio": "10:00", "fim": "18:00"}' WHERE id = k;
  r := pg_temp.marca(k, '2027-01-05 09:00', t1); ASSERT r->>'motivo' = 'fora_do_horario', '3: ' || r::text;
  UPDATE ml.contatos SET horario_atendimento = NULL WHERE id = k;

  -- 4. Às 9h ele é marcado e sai, uma vez; a janela da missão não muda.
  r := pg_temp.marca(k, '2027-01-05 09:00', t1, true); ASSERT (r->>'ok')::boolean AND r->>'hoje_seguraria' IS NULL, '4: ' || r::text;
  PERFORM pg_temp.roda('2027-01-05 08:59-03'); v := pg_temp.viu(); ASSERT v = '(nada)', '4: saiu antes: ' || v;
  PERFORM pg_temp.roda('2027-01-05 09:00-03'); PERFORM pg_temp.roda('2027-01-05 09:05-03'); v := pg_temp.viu(); ASSERT v = 'enviar ' || t1, '4: ' || v;
  PERFORM pg_temp.roda('2027-01-05 14:00-03'); v := pg_temp.viu(); ASSERT v = '(nada)', '4: saiu de novo: ' || v;
  ASSERT (SELECT estado = 'encerrada' AND janela->>'inicio' = '13:30' FROM ml.missoes WHERE id = m), '4: mexeu na missão';
  RAISE NOTICE 'sql/424: a janela da missão que acabou não segura mais o recado do Jean';
END $t$;
ROLLBACK;
