-- Teste: as respostas do Jean à Q-161, à Q-162 e à Q-163 na pergunta à RXSync (sql/205, DEC-441, travas 82, 87 e 132).
-- O teste acabando para nas etapas de quem já contratou ou já saiu; o WhatsApp que caiu pergunta e para com o
-- whatsapp_conectado true; o lead e os outros casos não perguntam; o resumo do dia conta os parados. Dados inventados.
BEGIN;
-- A resposta da RXSync em código (DEC-578), pelo apelido de cada caso.
CREATE FUNCTION pg_temp.em_codigo(r jsonb) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT (r - 'etapa') || CASE r->>'etapa'
    WHEN 'Em teste' THEN '{"relacao": "lead", "etapa_codigo": "teste", "teste_fim": "2099-01-01"}' WHEN 'Teste encerrado' THEN '{"relacao": "lead", "etapa_codigo": "teste", "teste_fim": "2020-01-01"}'
    WHEN 'No ar' THEN '{"relacao": "cliente", "etapa_codigo": "em_dia", "no_ar_desde": "2026-01-01"}' WHEN 'Em implantação' THEN '{"relacao": "lead", "etapa_codigo": "fechando"}'
    WHEN 'Aguardando dados' THEN '{"relacao": "lead", "etapa_codigo": "chegou"}' WHEN 'Suspensa' THEN '{"relacao": "cliente", "etapa_codigo": "suspensa"}' WHEN 'Congelada' THEN '{"relacao": "cliente", "etapa_codigo": "congelada"}'
    WHEN 'Cancelada' THEN '{"relacao": "lead", "etapa_codigo": "perdido"}' WHEN 'Dados apagados' THEN '{"relacao": "lead", "etapa_codigo": "perdido"}'
    ELSE '{"relacao": "lead", "etapa_codigo": "codigo_novo"}' END::jsonb || (r - 'etapa') $f$;
DO $t$
DECLARE mi bigint; k1 bigint; k2 bigint; r bigint; v jsonb; e text; n int;
BEGIN
  mi := ml.missao_permanente('rxsync');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (mi, 'pessoa', 'Clínica Inventada Um', '55000' || '00000011', repeat('d', 64), 'cliente', 'ensaio', 'ensaio', 'a_contatar', true, 'CLI-ENSAIO-911', 'rxsync', 2)
  RETURNING id INTO k1;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (mi, 'pessoa', 'Lead Inventado', '55000' || '00000012', repeat('e', 64), 'site', 'ensaio', 'ensaio', 'a_contatar', true, 'LEAD-ENSAIO-912', 'rxsync', 4)
  RETURNING id INTO k2;

  -- Desligado: o WhatsApp que caiu não é segurado.
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (k1, 'rxsync', 'whatsapp.caiu', now(), now(), now()) RETURNING id INTO r;
  ASSERT (SELECT estado_rxsync IS NULL AND proximo_em <= now() FROM ml.retomadas WHERE id = r), 'desligado segurou o WhatsApp que caiu';
  DELETE FROM ml.retomadas WHERE id = r;

  UPDATE ml.touch_points SET construido = true, ligado = true WHERE nome = 'rxsync.estado';

  -- Q-161: as etapas de quem já contratou (ja_tem) e de quem já saiu (ja_saiu) param o teste acabando; as outras seguem.
  FOREACH e IN ARRAY ARRAY['Aguardando dados', 'Em implantação', 'No ar', 'Cancelada', 'Dados apagados', 'Em teste', 'Suspensa', 'Congelada', 'Teste encerrado'] LOOP
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (k1, 'rxsync', 'teste.acabando', now(), now(), now()) RETURNING id INTO r;
    ASSERT (SELECT estado_rxsync = 'esperando' FROM ml.retomadas WHERE id = r), 'o teste acabando não esperou';
    v := pg_temp.em_codigo(jsonb_build_object('tipo', 'clinica', 'ref', 'CLI-ENSAIO-911', 'etapa', e));
    ASSERT ml.estado_rxsync_resultado(r, 200, v) = CASE WHEN e IN ('Aguardando dados', 'Em implantação', 'No ar', 'Suspensa', 'Congelada') THEN 'ja_tem'  -- a suspensa e a congelada já são clientes (DEC-578)
                                                       WHEN e IN ('Cancelada', 'Dados apagados') THEN 'ja_saiu' ELSE 'seguir' END, 'a etapa ' || e || ' decidiu errado';
    ASSERT (SELECT (estado = 'parada' AND motivo = 'resolvido') = (e NOT IN ('Em teste', 'Teste encerrado')) FROM ml.retomadas WHERE id = r), 'a etapa ' || e || ' parou ou seguiu errado';
    DELETE FROM ml.retomadas WHERE id = r;
  END LOOP;

  -- Q-162: o WhatsApp que caiu espera a pergunta; o true para; o false, o texto "true" e o campo ausente seguem.
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (k1, 'rxsync', 'whatsapp.caiu', now(), now(), now()) RETURNING id INTO r;
  ASSERT (SELECT estado_rxsync = 'esperando' AND proximo_em > now() FROM ml.retomadas WHERE id = r), 'o WhatsApp que caiu não esperou';
  v := ml.estados_a_consultar();
  ASSERT jsonb_array_length(v) = 1 AND v->0->'corpo' = jsonb_build_object('tipo', 'clinica', 'ref', 'CLI-ENSAIO-911'), 'a pergunta do WhatsApp: ' || v::text;
  ASSERT ml.estado_rxsync_resultado(r, 200, '{"tipo": "clinica", "ref": "CLI-ENSAIO-911", "relacao": "cliente", "etapa_codigo": "em_dia", "no_ar_desde": "2026-01-01", "whatsapp_conectado": true, "instrucao": "mande a mensagem"}') = 'ja_voltou', 'o WhatsApp conectado não parou a queda';
  ASSERT (SELECT estado = 'parada' AND motivo = 'resolvido' FROM ml.retomadas WHERE id = r), 'a queda resolvida não parou';
  DELETE FROM ml.retomadas WHERE id = r;
  FOREACH e IN ARRAY ARRAY['{"whatsapp_conectado": false}', '{"whatsapp_conectado": "true"}', '{}'] LOOP
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (k1, 'rxsync', 'whatsapp.caiu', now(), now(), now()) RETURNING id INTO r;
    ASSERT ml.estado_rxsync_resultado(r, 200, '{"tipo": "clinica", "ref": "CLI-ENSAIO-911", "relacao": "cliente", "etapa_codigo": "em_dia", "no_ar_desde": "2026-01-01"}'::jsonb || e::jsonb) = 'seguir', 'o WhatsApp ' || e || ' não seguiu';
    ASSERT (SELECT estado IN ('esperando', 'ativa') AND proximo_em <= now() FROM ml.retomadas WHERE id = r), 'o WhatsApp ' || e || ' não seguiu como hoje';
    DELETE FROM ml.retomadas WHERE id = r;
  END LOOP;
  -- O WhatsApp conectado não para o teste acabando de quem está Em teste, e a etapa não para a queda.
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (k1, 'rxsync', 'teste.acabando', now(), now(), now()) RETURNING id INTO r;
  ASSERT ml.estado_rxsync_resultado(r, 200, '{"tipo": "clinica", "ref": "CLI-ENSAIO-911", "relacao": "lead", "etapa_codigo": "teste", "teste_fim": "2099-01-01", "whatsapp_conectado": true}') = 'seguir', 'o WhatsApp parou o teste acabando';
  DELETE FROM ml.retomadas WHERE id = r;

  -- Nenhum outro caso pergunta: o check-in, o onboarding e o lead (papel 4).
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (k1, 'rxsync', 'cliente.golive', now(), now(), now()) RETURNING id INTO r;
  ASSERT (SELECT estado_rxsync IS NULL FROM ml.retomadas WHERE id = r), 'o check-in perguntou';
  DELETE FROM ml.retomadas WHERE id = r;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (k1, 'rxsync', 'onboarding.parado', now(), now(), now()) RETURNING id INTO r;
  ASSERT (SELECT estado_rxsync IS NULL FROM ml.retomadas WHERE id = r), 'o onboarding perguntou';
  DELETE FROM ml.retomadas WHERE id = r;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (k2, 'rxsync', 'whatsapp.caiu', now(), now(), now()) RETURNING id INTO r;
  ASSERT (SELECT estado_rxsync IS NULL FROM ml.retomadas WHERE id = r), 'o lead (papel 4) perguntou';
  DELETE FROM ml.retomadas WHERE id = r;

  -- Q-163: o resumo do dia conta só os parados de hoje pela resposta da RXSync, por marca, sem nada do caso.
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (k1, 'rxsync', 'teste.acabando', now(), now(), now()) RETURNING id INTO r;
  PERFORM ml.estado_rxsync_resultado(r, 200, '{"tipo": "clinica", "ref": "CLI-ENSAIO-911", "relacao": "lead", "etapa_codigo": "fechando"}');
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (k1, 'rxsync', 'whatsapp.caiu', now(), now(), now()) RETURNING id INTO r;
  PERFORM ml.estado_rxsync_resultado(r, 200, '{"tipo": "clinica", "ref": "CLI-ENSAIO-911", "whatsapp_conectado": true}');
  v := ml.resumo_do_dia((now() AT TIME ZONE 'America/Sao_Paulo')::date);
  SELECT (x->>'parados_pelo_estado')::int INTO n FROM jsonb_array_elements(v->'marcas') x WHERE x->>'marca' = 'rxsync';
  ASSERT n = 2, 'o resumo do dia não contou os parados: ' || v::text;
  ASSERT position('CLI-ENSAIO' IN v::text) = 0 AND position('Clínica' IN v::text) = 0, 'o resumo levou o código ou o nome';
  ASSERT (SELECT (x->>'parados_pelo_estado')::int FROM jsonb_array_elements(v->'marcas') x WHERE x->>'marca' = 'avx') = 0, 'a AVX contou parados';

  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.estado';
END
$t$;
ROLLBACK;
