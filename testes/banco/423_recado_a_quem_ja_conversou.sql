-- Dados inventados. Teste: o recado do Jean a quem já conversou com ela numa missão encerrada (sql/423, DEC-685, travas 110 e 170): na hora ou
-- marcado, um contato por vez e só pelo contato_id; a missão não reabre, os retornos não voltam, a resposta segue na conversa antiga; e continua
-- recusado a quem saiu, a quem foi esquecido, na conversa segurada, a quem nunca escreveu, em lote, pelo nome e pelo número solto.
BEGIN;
-- O relógio do teste, que anda (como o do 307): as funções do ml leem a ml.now() antes da pg_catalog.now().
CREATE FUNCTION ml.now() RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT current_setting('t423.agora')::timestamptz $$;
CREATE FUNCTION pg_temp.hora() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  IF TG_TABLE_NAME = 'mensagens' THEN NEW.criada_em := ml.now(); ELSE NEW.criado_em := ml.now(); END IF; RETURN NEW; END $$;
CREATE TRIGGER a_hora BEFORE INSERT ON ml.mensagens FOR EACH ROW EXECUTE FUNCTION pg_temp.hora();
CREATE TRIGGER a_hora BEFORE INSERT ON ml.lotes FOR EACH ROW EXECUTE FUNCTION pg_temp.hora();
CREATE TRIGGER a_hora BEFORE INSERT ON ml.recados_agendados FOR EACH ROW EXECUTE FUNCTION pg_temp.hora();
CREATE FUNCTION pg_temp.relogio(p text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('t423.agora', p, true) $$;
-- O dia sem iniciativa de verdade (o testar_banco.sh o desliga para os outros testes).
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT ml.dia_sem_iniciativa_de_verdade(p_dia) $$;
CREATE TEMP TABLE saidas (contato bigint, acao text, texto text) ON COMMIT DROP;
SELECT pg_temp.relogio('2027-01-04 09:00-03');
-- Um contato de uma prospecção inventada da RXSync, com a abertura que saiu, o que ele respondeu e a missão já encerrada.
CREATE FUNCTION pg_temp.novo(p text, p_fala text DEFAULT 'Oi, pode mandar por e-mail') RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE r jsonb; m bigint; k bigint; l bigint; h text := encode(sha256(('e423' || p)::bytea), 'hex'); v_agora text := current_setting('t423.agora');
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
CREATE FUNCTION pg_temp.fala(k bigint, t text) RETURNS bigint LANGUAGE sql AS $f$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) SELECT k, c.numero_hmac, 'entrada', t, 'texto', 'recebida' FROM ml.contatos c WHERE c.id = k RETURNING id $f$;
CREATE FUNCTION pg_temp.marca(k bigint, q text, t text, p_so boolean DEFAULT false) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT ml.criar_missao_ou_agendar(jsonb_build_object('tipo_lote', 'recado', 'quando', q, 'so_se_nao_responder', p_so), jsonb_build_array(jsonb_build_object('contato_id', k)), t) $f$;
-- Uma rodada do 22 (a consulta de verdade dele), com o envio que a Evolution aceitou.
\set consulta_22 `node -e "process.stdout.write(JSON.parse(require('fs').readFileSync('n8n/22 - Conversas - Enviar.json', 'utf8')).nodes.find(n => n.name === 'Pegar a fila').parameters.query.replace(/;\s*$/, '').replace('\$1', \"''\").replace('\$2', \"''\"))"`
SELECT set_config('t423.q22', :'consulta_22', true) IS NOT NULL AS lida;
CREATE FUNCTION pg_temp.roda(p text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE f record;
BEGIN
  PERFORM pg_temp.relogio(p);
  FOR f IN EXECUTE current_setting('t423.q22') LOOP
    IF f.acao = 'enviar' THEN UPDATE ml.mensagens SET estado = 'enviada', enviada_em = ml.now(), enviando_em = NULL WHERE id = f.mensagem_id; INSERT INTO saidas VALUES (f.contato_id, 'enviar', f.texto);
    ELSIF f.acao <> 'reescrever' THEN INSERT INTO saidas VALUES (f.contato_id, f.acao, f.motivo); END IF;
  END LOOP;
END $f$;
CREATE FUNCTION pg_temp.viu() RETURNS text LANGUAGE plpgsql AS $f$ DECLARE v text; BEGIN SELECT string_agg(acao || ' ' || texto, ' | ') INTO v FROM saidas; TRUNCATE saidas; RETURN COALESCE(v, '(nada)'); END $f$;

CREATE FUNCTION pg_temp.agora(k bigint, t text) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT ml.criar_missao_ou_agendar('{"tipo_lote": "recado"}', jsonb_build_array(jsonb_build_object('contato_id', k)), t) $f$;
-- O que não pode mudar: a missão, o contato ativo e os retornos.
CREATE FUNCTION pg_temp.quieto(k bigint) RETURNS boolean LANGUAGE sql AS $f$
  SELECT mi.estado = 'encerrada' AND NOT c.ativo AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k AND (x.retorno OR x.iniciativa IS NOT NULL))
  FROM ml.contatos c JOIN ml.missoes mi ON mi.id = c.missao_id WHERE c.id = k $f$;

DO $t$
DECLARE k bigint; k2 bigint; r jsonb; v text; c record; n bigint; h text; d date;
  t1 CONSTANT text := E'Bom dia, aqui é a Maria, da RXSync\nA proposta chegou para quem avalia?\nQualquer dúvida, é só me chamar';
  s1 CONSTANT text := 'enviar Bom dia, aqui é a Maria, da RXSync | enviar A proposta chegou para quem avalia? | enviar Qualquer dúvida, é só me chamar';
BEGIN
  PERFORM ml.marcar_numero(true); UPDATE ml.missoes SET estado = 'encerrada' WHERE estado <> 'encerrada'; UPDATE ml.estado_geral SET parado = false;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;

  -- 1. Marcado: nada sai antes; na hora sai inteiro, uma vez; a missão segue encerrada.
  k := pg_temp.novo('1'); SELECT numero_hmac INTO h FROM ml.contatos WHERE id = k;
  ASSERT EXISTS (SELECT 1 FROM ml.relacoes x WHERE x.contato_id = k AND x.aberta), '1: o cenário precisa da relação aberta';
  r := pg_temp.marca(k, '2027-01-05 09:00', t1, true); ASSERT (r->>'ok')::boolean AND (r->'para'->>'contato_id')::bigint = k AND r->>'hoje_seguraria' IS NULL, '1: ' || r::text;
  ASSERT pg_temp.quieto(k) AND (SELECT depois_da_missao FROM ml.recados_agendados WHERE contato_id = k), '1: marcar mexeu na missão';
  PERFORM pg_temp.roda('2027-01-05 08:59-03'); v := pg_temp.viu(); ASSERT v = '(nada)', '1: saiu antes: ' || v;
  FOR i IN 1..8 LOOP PERFORM pg_temp.roda((timestamptz '2027-01-05 09:00:10-03' + i * interval '40 seconds')::text); END LOOP;
  v := pg_temp.viu(); ASSERT v = s1, '1: ' || v; ASSERT pg_temp.quieto(k) AND (SELECT estado = 'enviado' FROM ml.recados_agendados WHERE contato_id = k), '1: o estado';
  -- O "sim" à pergunta vai à IA, na mesma conversa; depois da resposta dela, a cortesia fica sem resposta.
  PERFORM pg_temp.relogio('2027-01-05 10:00-03'); r := ml.receber_mensagem(h, h, false, 'Sim', 'texto', '{}');
  ASSERT r->>'acao' = 'ia' AND (r->>'contato_id')::bigint = k AND (r->>'depois_da_missao')::boolean, '1 (o sim): ' || r::text;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em, depois_da_missao) VALUES (k, h, 'saida', 'Que bom', 'texto', 'enviada', ml.now(), true);
  PERFORM pg_temp.relogio('2027-01-05 10:40-03'); r := ml.receber_mensagem(h, h, false, 'Obrigada', 'texto', '{}'); ASSERT r->>'acao' = 'nada', '1 (a cortesia): ' || r::text;
  -- Os retornos não voltam nos 20 dias seguintes.
  FOR i IN 1..20 LOOP PERFORM pg_temp.roda((timestamptz '2027-01-05 11:00-03' + i * interval '1 day')::text);
    ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(20) x WHERE x.contato_id = k AND x.acao = 'retorno'), '1: um retorno voltou no dia ' || i; END LOOP;
  ASSERT pg_temp.viu() = '(nada)' AND pg_temp.quieto(k), '1: algo saiu depois';

  -- 2. Escreveu antes: não sai, com um aviso só.
  PERFORM pg_temp.relogio('2027-01-27 09:00-03'); k := pg_temp.novo('2'); SELECT numero_hmac INTO h FROM ml.contatos WHERE id = k;
  r := pg_temp.marca(k, '2027-01-28 09:00', t1, true); ASSERT (r->>'ok')::boolean, '2: ' || r::text;
  PERFORM pg_temp.relogio('2027-01-27 15:00-03'); r := ml.receber_mensagem(h, h, false, 'A proposta chegou, obrigada', 'texto', '{}'); ASSERT (r->>'contato_id')::bigint = k, '2: ' || r::text;
  PERFORM pg_temp.roda('2027-01-27 15:01-03'); PERFORM pg_temp.roda('2027-01-28 09:01-03'); v := pg_temp.viu(); ASSERT v LIKE 'conferir_resposta recado_agendado %a pessoa escreveu antes' AND v NOT LIKE '%|%', '2: ' || v;

  -- 3. Na hora: sai; repetido, não.
  PERFORM pg_temp.relogio('2027-01-28 10:00-03'); k := pg_temp.novo('3'); r := pg_temp.agora(k, t1); ASSERT (r->>'na_fila')::int = 1 AND r->>'lote_id' IS NOT NULL, '3: ' || r::text;
  r := pg_temp.agora(k, t1); ASSERT r->>'motivo' = 'mensagem_ja_na_fila', '3 (repetido): ' || r::text;
  FOR i IN 1..8 LOOP PERFORM pg_temp.roda((timestamptz '2027-01-28 10:00:10-03' + i * interval '40 seconds')::text); END LOOP; v := pg_temp.viu(); ASSERT v = s1 AND pg_temp.quieto(k), '3: ' || v;

  -- 4. Continua recusado, na hora e marcado, com o motivo, sem nada na fila.
  FOR c IN SELECT * FROM (VALUES (41, 'saiu', 'contato_nao_pode'), (42, 'esquecido', 'contato_nao_pode'), (43, 'bloqueado', 'contato_nao_pode'), (44, 'lista', 'contato_nao_pode'), (45, 'segurada', 'conversa_segurada'), (46, 'pausado', 'contato_pausado'),
      (47, 'calado', 'nunca_conversou'), (48, 'automatica', 'nunca_conversou'), (49, 'sem_numero', 'contato_nao_pode'), (50, 'outra_ativa', 'contato_noutra_conversa'), (51, 'outra_segurada', 'conversa_segurada')) x(p, q, certo) LOOP
    PERFORM pg_temp.relogio('2027-01-28 11:00-03');
    k := pg_temp.novo(c.p::text, CASE c.q WHEN 'calado' THEN NULL WHEN 'automatica' THEN 'Olá! No momento estamos fora do horário de atendimento. Retornaremos em breve.' ELSE 'Oi, pode mandar' END); SELECT numero_hmac INTO h FROM ml.contatos WHERE id = k;
    IF c.q = 'saiu' THEN UPDATE ml.contatos SET estado = 'saiu' WHERE id = k; ELSIF c.q = 'esquecido' THEN UPDATE ml.contatos SET esquecido_em = ml.now() WHERE id = k;
    ELSIF c.q = 'bloqueado' THEN PERFORM ml.registrar_saida(h); ELSIF c.q = 'lista' THEN INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (h, '0044');
    ELSIF c.q = 'segurada' THEN UPDATE ml.contatos SET segurada_em = ml.now() WHERE id = k; ELSIF c.q = 'pausado' THEN UPDATE ml.contatos SET pausado_em = ml.now() WHERE id = k;
    ELSIF c.q = 'sem_numero' THEN UPDATE ml.contatos SET numero = NULL WHERE id = k;
    ELSIF c.q LIKE 'outra_%' THEN
      k2 := pg_temp.novo('9' || c.p); UPDATE ml.contatos SET numero_hmac = h, marca = CASE c.q WHEN 'outra_ativa' THEN 'avx' ELSE marca END, ativo = c.q = 'outra_ativa', segurada_em = CASE WHEN c.q = 'outra_segurada' THEN ml.now() END WHERE id = k2;
      UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k2);
    END IF;
    SELECT count(*) INTO n FROM ml.mensagens;
    r := pg_temp.agora(k, t1); ASSERT NOT (r->>'ok')::boolean AND r->>'motivo' = c.certo, format('4 (%s, na hora): %s', c.q, r);
    r := pg_temp.marca(k, '2027-01-29 09:00', t1, true); ASSERT NOT (r->>'ok')::boolean AND r->>'motivo' = c.certo, format('4 (%s, marcado): %s', c.q, r);
    ASSERT (SELECT count(*) = n FROM ml.mensagens) AND NOT EXISTS (SELECT 1 FROM ml.recados_agendados x WHERE x.contato_id = k), '4: nada podia entrar com ' || c.q;
  END LOOP;

  -- 5. Só um contato, só pelo contato_id, só o recado: o nome, dois contatos, a rodada, a indicação, a missão como origem e o número solto.
  k := pg_temp.novo('61'); k2 := pg_temp.novo('62'); SELECT count(*) INTO n FROM ml.mensagens;
  r := ml.criar_missao_ou_agendar('{"tipo_lote": "recado"}', '[{"nome": "Empresa 61"}]', t1); ASSERT r->>'motivo' = 'contato_noutra_conversa', '5 (o nome): ' || r::text;
  r := ml.criar_missao_ou_agendar('{"tipo_lote": "recado"}', jsonb_build_array(jsonb_build_object('contato_id', k), jsonb_build_object('contato_id', k2)), t1); ASSERT NOT (r->>'ok')::boolean, '5 (dois): ' || r::text;
  FOREACH v IN ARRAY ARRAY['retomada', 'recado', 'indicacao'] LOOP
    r := ml.criar_missao_ou_agendar(jsonb_build_object('tipo_lote', v, 'origem', (SELECT missao_id FROM ml.contatos WHERE id = k)), jsonb_build_array(jsonb_build_object('contato_id', k)), t1); ASSERT NOT (r->>'ok')::boolean, format('5 (%s com a origem): %s', v, r);
  END LOOP;
  INSERT INTO ml.numeros_citados (numero_hmac) VALUES (repeat('c', 64)) ON CONFLICT DO NOTHING;
  r := ml.criar_missao_ou_agendar('{"tipo_lote": "recado"}', jsonb_build_array(jsonb_build_object('tipo', 'pessoa', 'numero', '11 98767-7777', 'numero_hmac', repeat('c', 64), 'via', 'projeto')), t1); ASSERT NOT (r->>'ok')::boolean, '5 (o número solto): ' || r::text;
  ASSERT (SELECT count(*) = n FROM ml.mensagens), '5: algo entrou na fila';

  -- 6. Segurada, ou com o opt-out, depois de marcado: não sai. E a missão que acaba depois de marcar derruba, como sempre.
  PERFORM pg_temp.relogio('2027-02-01 09:00-03'); k := pg_temp.novo('71'); r := pg_temp.marca(k, '2027-02-02 09:00', t1); ASSERT (r->>'ok')::boolean, '6: ' || r::text; UPDATE ml.contatos SET segurada_em = ml.now() WHERE id = k;
  k := pg_temp.novo('72'); r := pg_temp.marca(k, '2027-02-02 09:00', t1); ASSERT (r->>'ok')::boolean, '6: ' || r::text; PERFORM ml.registrar_saida((SELECT numero_hmac FROM ml.contatos WHERE id = k));
  k := pg_temp.novo('73'); UPDATE ml.missoes SET estado = 'em_andamento', encerrada_em = NULL WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k); UPDATE ml.contatos SET ativo = true WHERE id = k;
  r := pg_temp.marca(k, '2027-02-02 09:00', t1); ASSERT (r->>'ok')::boolean AND (SELECT NOT depois_da_missao FROM ml.recados_agendados WHERE contato_id = k), '6: ' || r::text; UPDATE ml.missoes SET estado = 'encerrada', encerrada_em = ml.now() WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k);
  PERFORM pg_temp.roda('2027-02-02 09:01-03'); PERFORM pg_temp.roda('2027-02-02 11:01-03'); v := pg_temp.viu();
  ASSERT v NOT LIKE '%enviar%' AND v LIKE '%a pessoa pediu para sair%' AND v LIKE '%a missão acabou%' AND v LIKE '%a conversa estava segurada%', '6: ' || v;
  ASSERT NOT has_function_privilege('ml_leitura', 'ml.recado_depois_da_missao(jsonb, jsonb, text)', 'EXECUTE'), '7: a leitura alcança o recado';
END
$t$;
ROLLBACK;
