-- Dados inventados. Teste: o recado com dia e hora marcados (sql/314, DEC-568, trava 170): sai na hora, com o texto aprovado; o que não serve é
-- recusado ao marcar e nunca sai na hora; a pessoa que escreve antes, o recado do Jean na mão, o opt-out e a missão encerrada o derrubam, com um
-- aviso só; o que segura espera até 2 horas; um por pessoa; cancelar; a "Ler estado"; e quem foi esquecido.
BEGIN;
-- O relógio do teste, que anda (como o do 307): as funções do ml leem a ml.now() antes da pg_catalog.now().
CREATE FUNCTION ml.now() RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT current_setting('t314.agora')::timestamptz $$;
CREATE FUNCTION pg_temp.hora() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  IF TG_TABLE_NAME = 'mensagens' THEN NEW.criada_em := ml.now(); ELSE NEW.criado_em := ml.now(); END IF; RETURN NEW; END $$;
CREATE TRIGGER a_hora BEFORE INSERT ON ml.mensagens FOR EACH ROW EXECUTE FUNCTION pg_temp.hora();
CREATE TRIGGER a_hora BEFORE INSERT ON ml.lotes FOR EACH ROW EXECUTE FUNCTION pg_temp.hora();
CREATE TRIGGER a_hora BEFORE INSERT ON ml.recados_agendados FOR EACH ROW EXECUTE FUNCTION pg_temp.hora();
CREATE FUNCTION pg_temp.relogio(p text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('t314.agora', p, true) $$;
-- O dia sem iniciativa de verdade (o testar_banco.sh o desliga para os outros testes).
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT ml.dia_sem_iniciativa_de_verdade(p_dia) $$;
CREATE TEMP TABLE saidas (contato bigint, acao text, texto text) ON COMMIT DROP;
SELECT pg_temp.relogio('2027-01-04 09:00-03');
CREATE FUNCTION pg_temp.novo(p text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE r jsonb; m bigint; k bigint; l bigint; h text := encode(sha256(('e314' || p)::bytea), 'hex');
BEGIN
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":false}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Empresa ' || p,'numero','11 98766-' || lpad(p, 4, '0'),'numero_hmac',h,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint; SELECT id INTO k FROM ml.contatos WHERE missao_id = m; UPDATE ml.contatos SET marca = 'avx' WHERE id = k;
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (m, 'primeiro', true, ml.now()) RETURNING id INTO l;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, enviada_em) VALUES (k, h, l, 'saida', 'Oi, aqui é a Maria', 'texto', 'enviada', ml.now());
  RETURN k;
END $f$;
CREATE FUNCTION pg_temp.fala(k bigint, t text) RETURNS bigint LANGUAGE sql AS $f$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) SELECT k, c.numero_hmac, 'entrada', t, 'texto', 'recebida' FROM ml.contatos c WHERE c.id = k RETURNING id $f$;
CREATE FUNCTION pg_temp.marca(k bigint, q text, t text, p_so boolean DEFAULT false) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT ml.criar_missao_ou_agendar(jsonb_build_object('tipo_lote', 'recado', 'quando', q, 'so_se_nao_responder', p_so), jsonb_build_array(jsonb_build_object('contato_id', k)), t) $f$;
-- Uma rodada do 22 (a consulta de verdade dele), com o envio que a Evolution aceitou.
\set consulta_22 `node -e "process.stdout.write(JSON.parse(require('fs').readFileSync('n8n/22 - Conversas - Enviar.json', 'utf8')).nodes.find(n => n.name === 'Pegar a fila').parameters.query.replace(/;\s*$/, '').replace('\$1', \"''\").replace('\$2', \"''\"))"`
SELECT set_config('t314.q22', :'consulta_22', true) IS NOT NULL AS lida;
CREATE FUNCTION pg_temp.roda(p text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE f record;
BEGIN
  PERFORM pg_temp.relogio(p);
  FOR f IN EXECUTE current_setting('t314.q22') LOOP
    IF f.acao = 'enviar' THEN UPDATE ml.mensagens SET estado = 'enviada', enviada_em = ml.now(), enviando_em = NULL WHERE id = f.mensagem_id; INSERT INTO saidas VALUES (f.contato_id, 'enviar', f.texto);
    ELSIF f.acao <> 'reescrever' THEN INSERT INTO saidas VALUES (f.contato_id, f.acao, f.motivo); END IF;
  END LOOP;
END $f$;
CREATE FUNCTION pg_temp.viu() RETURNS text LANGUAGE plpgsql AS $f$ DECLARE v text; BEGIN SELECT string_agg(acao || ' ' || texto, ' | ') INTO v FROM saidas; TRUNCATE saidas; RETURN COALESCE(v, '(nada)'); END $f$;

DO $t$
DECLARE k bigint; k2 bigint; e bigint; r jsonb; v text; c record; n bigint; a bigint; m bigint;
  t1 CONSTANT text := 'Bom dia! A equipe pode te ligar amanhã, dia 06/01, às 10h?';
BEGIN
  PERFORM ml.marcar_numero(true); UPDATE ml.missoes SET estado = 'encerrada' WHERE estado <> 'encerrada'; UPDATE ml.estado_geral SET parado = false;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('orcamento', 'manual', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;

  -- 1. O texto, lido no dia em que sai: marcado na segunda, 04/01, para a terça, 05/01, às 9h30.
  FOR c IN SELECT * FROM (VALUES
      (t1, NULL), ('Podemos falar amanhã?', 'dia_sem_data'), ('Podemos falar amanhã, dia 05/01?', 'data_nao_bate'), ('Podemos falar hoje, dia 05/01?', NULL), ('Podemos falar hoje?', NULL), ('Falei com a equipe hoje.', 'dia_sem_data'),
      ('Podemos falar na quarta, 06/01?', NULL), ('Podemos falar dia 07/01, quinta-feira?', NULL), ('Podemos falar na quinta, dia 06/01?', 'data_nao_bate'), ('Podemos falar na quinta?', 'dia_sem_data'), ('Te mandei a proposta ontem.', 'dia_sem_data'),
      ('Sobre a nossa conversa de 22/12, ficou alguma dúvida?', NULL), ('O prazo é hoje, 04/01.', 'data_nao_bate'), ('O prazo é dia 04/01.', 'data_passada'), ('O prazo é 8 de janeiro.', NULL), ('A gente se fala na semana que vem.', 'dia_sem_data'),
      ('Atendemos de segunda a sexta. Ficou alguma dúvida?', NULL), ('Boa tarde! Tudo bem?', 'saudacao_da_hora'), ('Feliz ano novo! Podemos retomar?', NULL), ('Podemos falar dia 31/02?', 'data_nao_bate'), ('Mando a segunda via do contrato?', NULL), ('Daqui a 2 dias te ligo', 'dia_sem_data')) x(t, certo)
  LOOP v := ml.texto_do_agendado(c.t, '2027-01-05 09:30-03', ml.now()); ASSERT v IS NOT DISTINCT FROM c.certo, format('1: "%s" deu %s', c.t, COALESCE(v, '(serve)')); END LOOP;
  ASSERT ml.texto_do_agendado('Te ligo amanhã', '2027-01-04 15:00-03', ml.now()) IS NULL, '1: no mesmo dia, o "amanhã" é o de sempre';
  ASSERT ml.texto_do_agendado('Feliz Natal!', '2026-12-28 09:00-03', '2026-12-22 10:00-03') = 'data_passada' AND ml.texto_do_agendado('Podemos falar dia 05/01?', '2027-01-04 09:00-03', '2026-12-22 10:00-03') IS NULL, '1: a virada do ano';

  -- 2. Marcado, nada sai antes nem fica na fila, e a conversa segue; na hora, sai uma vez, com o texto aprovado.
  k := pg_temp.novo('1'); r := pg_temp.marca(k, '2027-01-05 09:30', t1); ASSERT (r->>'ok')::boolean AND r->>'quando' = 'terça, 05/01, às 9h30' AND r->>'mensagem_que_sai' = t1, '2: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k AND x.estado = 'na_fila'), '2: foi para a fila';
  PERFORM pg_temp.roda('2027-01-04 14:00-03'); e := pg_temp.fala(k, 'Vocês atendem aqui?'); ASSERT ml.jean_ja_respondeu(e) IS NULL AND (ml.contexto_da_resposta(e, NULL)->>'ok')::boolean, '2: o marcado calou a conversa';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em) SELECT k, numero_hmac, 'saida', 'Atendemos sim', 'texto', 'enviada', ml.now() FROM ml.contatos WHERE id = k;
  PERFORM pg_temp.roda('2027-01-05 09:29:50-03'); ASSERT pg_temp.viu() = '(nada)', '2: saiu antes da hora';
  PERFORM pg_temp.roda('2027-01-05 09:30:10-03'); PERFORM pg_temp.roda('2027-01-05 09:30:30-03'); PERFORM pg_temp.roda('2027-01-05 12:30-03');
  v := pg_temp.viu(); ASSERT v = 'enviar ' || t1, '2: ' || v;
  ASSERT (SELECT x.estado = 'enviado' AND x.texto IS NULL FROM ml.recados_agendados x WHERE x.contato_id = k), '2: o estado';

  -- 3. O que não serve é recusado ao marcar, com a explicação, e nunca sai na hora.
  PERFORM pg_temp.relogio('2027-01-05 13:00-03'); k := pg_temp.novo('2'); SELECT count(*) INTO n FROM ml.mensagens;
  FOR c IN SELECT * FROM (VALUES ('2027-01-05 12:59', 'Oi', 'hora_passada'), ('2027-01-05 13:00', 'Oi', 'hora_passada'), ('amanhã às 9h', 'Oi', 'hora_invalida'), ('2027-02-31 09:00', 'Oi', 'hora_invalida'), ('', 'Oi', 'hora_invalida'), ('2027-01-06 21:00', 'Oi', 'fora_do_horario'),
      ('2027-01-10 10:00', 'Oi', 'fora_do_horario'), ('2027-12-31 10:00', 'Oi', 'longe_demais'), ('2027-01-06 09:00', ' ', 'sem_mensagem'), ('2027-01-06 09:00', 'Te ligo amanhã', 'dia_sem_data'), ('2027-01-06 09:00', 'Oi 😀', 'texto_nao_sai')) x(q, t, certo)
  LOOP r := pg_temp.marca(k, c.q, c.t); ASSERT NOT (r->>'ok')::boolean AND r->>'motivo' = c.certo AND length(r->>'explicacao') > 5, format('3 (%s): %s', c.certo, r); END LOOP;
  PERFORM pg_temp.relogio('2026-12-22 10:00-03'); r := pg_temp.marca(k, '2026-12-24 10:00', 'Oi'); ASSERT r->>'motivo' = 'dia_sem_iniciativa', '3 (24/12): ' || r::text; PERFORM pg_temp.relogio('2027-01-05 13:00-03');
  UPDATE ml.contatos SET horario_atendimento = '{"inicio": "14:00", "fim": "18:00"}' WHERE id = k; r := pg_temp.marca(k, '2027-01-06 09:00', 'Oi'); ASSERT r->>'motivo' = 'fora_do_horario', '3 (o horário do contato): ' || r::text; UPDATE ml.contatos SET horario_atendimento = NULL WHERE id = k;
  r := ml.criar_missao_ou_agendar(jsonb_build_object('tipo_lote', 'recado', 'so_se_nao_responder', true), jsonb_build_array(jsonb_build_object('contato_id', k)), 'Oi'); ASSERT r->>'motivo' = 'hora_invalida', '3 (sem a hora): ' || r::text;
  r := ml.criar_missao_ou_agendar(jsonb_build_object('tipo_lote', 'retomada', 'quando', '2027-01-06 09:00'), jsonb_build_array(jsonb_build_object('contato_id', k)), 'Oi'); ASSERT r->>'motivo' = 'agenda_so_recado', '3 (a rodada): ' || r::text;
  r := ml.criar_missao_ou_agendar('{"tipo_lote": "recado", "quando": "2027-01-06 09:00"}', '[{"tipo": "pessoa", "numero": "11 98765-0000"}]', 'Oi'); ASSERT r->>'motivo' = 'agendado_um_conhecido', '3 (o número novo): ' || r::text;
  ASSERT (SELECT count(*) = n FROM ml.mensagens) AND NOT EXISTS (SELECT 1 FROM ml.recados_agendados x WHERE x.contato_id = k), '3: um recusado saiu ou ficou marcado';
  ASSERT (SELECT x.motivo = 'agendado_um_conhecido' AND x.recusas->0->>'explicacao' LIKE 'o recado marcado vai%' FROM ml.comandos x ORDER BY x.id DESC LIMIT 1), '3: a Ler estado não explica';
  -- Sem hora no pedido, o recado de sempre.
  r := ml.criar_missao_ou_agendar('{"tipo_lote": "recado"}', jsonb_build_array(jsonb_build_object('contato_id', k)), 'Oi, tudo certo?'); ASSERT (r->>'na_fila')::int = 1, '3 (na hora): ' || r::text; PERFORM pg_temp.roda('2027-01-05 13:01-03'); ASSERT pg_temp.viu() = 'enviar Oi, tudo certo?', '3 (na hora)';

  -- 4. "Só se a pessoa não responder": escreveu antes, não sai, com um aviso só; a automática da empresa não conta; sem a opção, sai.
  FOR c IN SELECT * FROM (VALUES (11, true, 'Oi, pode ser', false), (12, true, 'Olá! No momento estamos fora do horário de atendimento. Retornaremos em breve.', true), (13, false, 'Oi, pode ser', true)) x(p, so, t, sai) LOOP
    PERFORM pg_temp.relogio('2027-01-05 14:00-03'); k := pg_temp.novo(c.p::text); r := pg_temp.marca(k, '2027-01-06 09:00', 'Ficou alguma dúvida?', c.so); ASSERT (r->>'ok')::boolean, '4: ' || r::text;
    PERFORM pg_temp.relogio('2027-01-05 14:10-03'); e := pg_temp.fala(k, c.t); PERFORM pg_temp.roda('2027-01-05 14:11-03'); PERFORM pg_temp.roda('2027-01-05 14:12-03'); PERFORM pg_temp.roda('2027-01-06 09:01-03'); PERFORM pg_temp.roda('2027-01-06 09:02-03');
    v := pg_temp.viu(); ASSERT v = CASE WHEN c.sai THEN 'enviar Ficou alguma dúvida?' ELSE 'conferir_resposta recado_agendado Não mandei o recado marcado para Empresa 11, de quarta, 06/01, às 9h, porque a pessoa escreveu antes' END, format('4 (%s): %s', c.p, v);
  END LOOP;

  -- 5. O Jean mandou outro recado na mão antes: o marcado não sai.
  PERFORM pg_temp.relogio('2027-01-06 10:00-03'); k := pg_temp.novo('21'); r := pg_temp.marca(k, '2027-01-07 09:00', 'Ficou alguma dúvida?');
  PERFORM pg_temp.relogio('2027-01-06 11:00-03'); r := ml.criar_missao_ou_agendar('{"tipo_lote": "recado"}', jsonb_build_array(jsonb_build_object('contato_id', k)), 'Consegui o horário'); PERFORM pg_temp.roda('2027-01-06 11:01-03'); PERFORM pg_temp.roda('2027-01-06 11:02-03'); PERFORM pg_temp.roda('2027-01-07 09:01-03');
  v := pg_temp.viu(); ASSERT v LIKE '%enviar Consegui o horário%' AND v LIKE '%você já mandou outro recado a essa pessoa%' AND v NOT LIKE '%dúvida%' AND length(v) - length(replace(v, ' | ', '')) = 3, '5: ' || v;

  -- 6. Um por pessoa, também por outro contato do mesmo número; cancelar libera a vez; e o que acabou não se cancela.
  PERFORM pg_temp.relogio('2027-01-07 10:00-03'); k := pg_temp.novo('31'); r := pg_temp.marca(k, '2027-01-08 09:00', 'Um'); a := (r->>'agendado_id')::bigint;
  r := pg_temp.marca(k, '2027-01-08 11:00', 'Dois'); ASSERT r->>'motivo' = 'ja_tem_agendado' AND (r->>'agendado_id')::bigint = a, '6: ' || r::text;
  r := ml.criar_missao_ou_agendar(jsonb_build_object('tipo_lote', 'recado', 'cancelar_agendado', a), '[]', ''); ASSERT (r->>'ok')::boolean AND (r->>'cancelado')::bigint = a, '6: ' || r::text;
  r := ml.criar_missao_ou_agendar(jsonb_build_object('tipo_lote', 'recado', 'cancelar_agendado', a), '[]', ''); ASSERT r->>'motivo' = 'agendado_ja_acabou', '6: ' || r::text;
  r := ml.criar_missao_ou_agendar('{"tipo_lote": "recado", "cancelar_agendado": "x"}', '[]', ''); ASSERT r->>'motivo' = 'agendado_nao_existe', '6: ' || r::text;
  r := pg_temp.marca(k, '2027-01-08 11:00', E'Dois\nCom duas linhas'); ASSERT (r->>'ok')::boolean, '6: ' || r::text;
  r := ml.ler_estado_do_projeto(NULL)->'recados_agendados'; ASSERT r->0->>'mensagem' = E'Dois\nCom duas linhas' AND r->0->>'quando' = 'sexta, 08/01, às 11h' AND r @> jsonb_build_array(jsonb_build_object('agendado_id', a, 'estado', 'cancelado')), '6 (Ler estado): ' || r::text;
  ASSERT ml.ler_estado_do_projeto('sim') ? 'recados_agendados' AND NOT ml.ler_estado() ? 'recados_agendados', '6: a completa, e o 17 sem o texto';
  PERFORM pg_temp.roda('2027-01-08 09:01-03'); ASSERT pg_temp.viu() = '(nada)', '6: o cancelado saiu';
  PERFORM pg_temp.roda('2027-01-08 11:00:10-03'); PERFORM pg_temp.roda('2027-01-08 11:01-03'); PERFORM pg_temp.roda('2027-01-08 11:02-03'); v := pg_temp.viu(); ASSERT v = 'enviar Dois | enviar Com duas linhas', '6 (balões): ' || v;

  -- 7. O que segura na hora: solto em 1 hora, sai; em mais de 2, não sai, e o Jean sabe por quê. A máquina parada também.
  FOR c IN SELECT * FROM unnest(ARRAY['parado', 'numero', 'segurada', 'pausado', 'missao', 'maquina']) WITH ORDINALITY x(q, i), unnest(ARRAY[true, false]) z(volta) LOOP
    PERFORM pg_temp.relogio('2027-01-11 08:30-03'); k := pg_temp.novo((40 + c.i * 2 + c.volta::int)::text); r := pg_temp.marca(k, '2027-01-11 09:00', 'Ficou alguma dúvida?'); ASSERT (r->>'ok')::boolean, '7: ' || r::text;
    FOR i IN 1..2 LOOP
      UPDATE ml.estado_geral SET parado = (i = 1) WHERE c.q = 'parado'; IF c.q = 'numero' THEN UPDATE ml.estado_geral SET numero_no_ar = (i = 2); END IF;
      UPDATE ml.contatos SET segurada_em = CASE WHEN i = 1 THEN ml.now() END WHERE id = k AND c.q = 'segurada'; UPDATE ml.contatos SET pausado_em = CASE WHEN i = 1 THEN ml.now() END WHERE id = k AND c.q = 'pausado';
      UPDATE ml.missoes SET estado = CASE WHEN i = 1 THEN 'pausada' ELSE 'em_andamento' END WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k) AND c.q = 'missao';
      IF i = 1 AND c.q <> 'maquina' THEN PERFORM pg_temp.roda('2027-01-11 09:01-03'); ASSERT pg_temp.viu() = '(nada)', '7: saiu com ' || c.q; IF NOT c.volta THEN PERFORM pg_temp.roda('2027-01-11 11:01-03'); END IF; END IF;
    END LOOP;
    PERFORM pg_temp.roda(CASE WHEN c.volta THEN '2027-01-11 10:00-03' ELSE '2027-01-11 11:02-03' END); PERFORM pg_temp.roda('2027-01-11 11:03-03'); v := pg_temp.viu();
    ASSERT CASE WHEN c.volta THEN v = 'enviar Ficou alguma dúvida?' ELSE v LIKE 'conferir_resposta recado_agendado Não mandei%às 9h, porque ' || (CASE c.q WHEN 'parado' THEN 'o parar tudo estava ligado' WHEN 'numero' THEN 'o meu número estava fora do ar' WHEN 'segurada' THEN 'a conversa estava segurada'
      WHEN 'pausado' THEN 'a conversa esperava você' WHEN 'missao' THEN 'a missão estava pausada' ELSE 'eu estava fora do ar na hora' END) END, format('7 (%s, volta %s): %s', c.q, c.volta, v);
  END LOOP;

  -- 8. O opt-out, a lista e a missão encerrada derrubam, num aviso só para os três; quem foi esquecido some sem aviso.
  PERFORM pg_temp.relogio('2027-01-12 09:00-03'); k := pg_temp.novo('61'); k2 := pg_temp.novo('62'); m := pg_temp.novo('63'); e := pg_temp.novo('64');
  FOREACH n IN ARRAY ARRAY[k, k2, m, e] LOOP r := pg_temp.marca(n, '2027-01-13 09:00', 'Ficou alguma dúvida?'); ASSERT (r->>'ok')::boolean, '8: ' || r::text; END LOOP;
  PERFORM ml.registrar_saida((SELECT numero_hmac FROM ml.contatos WHERE id = k)); INSERT INTO ml.nao_responder (numero_hmac, final_numero) SELECT numero_hmac, '0062' FROM ml.contatos WHERE id = k2;
  UPDATE ml.missoes SET estado = 'encerrada', encerrada_em = ml.now() WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = m); UPDATE ml.contatos SET esquecido_em = ml.now() WHERE id = e;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.recados_agendados x WHERE x.contato_id = e), '8: o esquecido ficou marcado';
  PERFORM pg_temp.roda('2027-01-12 09:01-03'); PERFORM pg_temp.roda('2027-01-13 09:01-03'); v := pg_temp.viu();
  ASSERT v LIKE 'conferir_resposta recado_agendado %a pessoa pediu para sair. Não mandei%lista dos que eu não respondo. Não mandei%a missão acabou' AND v NOT LIKE '%|%', '8: ' || v;

  -- 9. O envio que a Evolution recusou volta a esperar quando a conversa é segurada, e não sai depois do prazo.
  PERFORM pg_temp.relogio('2027-01-13 10:00-03'); k := pg_temp.novo('71'); r := pg_temp.marca(k, '2027-01-14 09:00', 'Ficou alguma dúvida?'); PERFORM pg_temp.roda('2027-01-14 09:00:10-03'); PERFORM pg_temp.viu();
  UPDATE ml.mensagens SET estado = 'na_fila', enviada_em = NULL WHERE contato_id = k AND texto = 'Ficou alguma dúvida?'; UPDATE ml.recados_agendados SET estado = 'na_fila', texto = 'Ficou alguma dúvida?', acabou_em = NULL WHERE contato_id = k;
  UPDATE ml.contatos SET segurada_em = ml.now() WHERE id = k; PERFORM pg_temp.roda('2027-01-14 09:10-03'); ASSERT pg_temp.viu() = '(nada)' AND (SELECT x.estado = 'esperando' FROM ml.recados_agendados x WHERE x.contato_id = k), '9: não voltou a esperar';
  PERFORM pg_temp.roda('2027-01-14 11:01-03'); PERFORM pg_temp.roda('2027-01-14 11:02-03'); v := pg_temp.viu(); ASSERT v LIKE '%porque a conversa estava segurada' AND v NOT LIKE '%enviar%' AND v NOT LIKE '%|%', '9: ' || v;
  ASSERT NOT has_table_privilege('ml_leitura', 'ml.recados_agendados', 'SELECT') AND NOT has_function_privilege('ml_leitura', 'ml.soltar_agendados()', 'EXECUTE'), '10: a leitura alcança a lista';
END
$t$;
ROLLBACK;
