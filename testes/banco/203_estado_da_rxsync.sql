-- Teste: a pergunta à RXSync antes do teste acabando e da cobrança (sql/203 e sql/204, DEC-439 e DEC-440, travas 82, 87 e 132). Desligado,
-- nada é segurado; ligado, só o papel 2 da RXSync espera; a clínica No ar não recebe o teste acabando, a em dia não
-- recebe a cobrança; o 404, o 503 e o erro seguem como hoje; o 429 tenta de novo; 15 minutos soltam. Dados inventados.
BEGIN;
DO $t$
DECLARE mi bigint; k1 bigint; k2 bigint; k3 bigint; r1 bigint; r2 bigint; r3 bigint; r4 bigint; r5 bigint; v jsonb; x ml.retomadas;
BEGIN
  -- O sql/204 o deixa construído, ainda desligado (DEC-440): só o Jean liga.
  ASSERT (SELECT NOT ligado AND construido FROM ml.touch_points WHERE nome = 'rxsync.estado'), 'o rxsync.estado não está construído e desligado';
  mi := ml.missao_permanente('rxsync');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (mi, 'pessoa', 'Clínica Inventada Um', '55000' || '00000001', repeat('a', 64), 'cliente', 'ensaio', 'ensaio', 'a_contatar', true, 'CLI-ENSAIO-901', 'rxsync', 2)
  RETURNING id INTO k1;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (mi, 'pessoa', 'Clínica Inventada Dois', '55000' || '00000002', repeat('b', 64), 'cliente', 'ensaio', 'ensaio', 'a_contatar', true, 'CLI-ENSAIO-902', 'rxsync', 2)
  RETURNING id INTO k2;
  -- Um contato da prospecção (o papel 4) com código: nunca entra (trava 82).
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (mi, 'pessoa', 'Lead Inventado', '55000' || '00000003', repeat('c', 64), 'site', 'ensaio', 'ensaio', 'a_contatar', true, 'LEAD-ENSAIO-903', 'rxsync', 4)
  RETURNING id INTO k3;

  -- Desligado: nada é segurado.
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (k1, 'rxsync', 'teste.acabando', now(), now(), now()) RETURNING id INTO r1;
  SELECT * INTO x FROM ml.retomadas WHERE id = r1;
  ASSERT x.estado_rxsync IS NULL AND x.proximo_em <= now(), 'desligado segurou o caso';
  ASSERT ml.estados_a_consultar() = '[]'::jsonb, 'desligado perguntou';
  DELETE FROM ml.retomadas WHERE id = r1;

  -- Ligado (o comando do Jean faz isso; aqui o UPDATE faz as vezes).
  UPDATE ml.touch_points SET construido = true, ligado = true WHERE nome = 'rxsync.estado';
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (k1, 'rxsync', 'teste.acabando', now(), now(), now()) RETURNING id INTO r1;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, detalhe) VALUES (k2, 'rxsync', 'cobranca.atrasada', now(), now(), now(), '{"dias": 5}') RETURNING id INTO r2;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (k2, 'rxsync', 'onboarding.parado', now(), now(), now()) RETURNING id INTO r3;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (k3, 'rxsync', 'ficha.iniciada', now(), now(), now()) RETURNING id INTO r4;
  ASSERT (SELECT estado_rxsync = 'esperando' AND proximo_em > now() FROM ml.retomadas WHERE id = r1), 'o teste acabando não esperou';
  ASSERT (SELECT estado_rxsync = 'esperando' FROM ml.retomadas WHERE id = r2), 'a cobrança não esperou';
  ASSERT (SELECT estado_rxsync IS NULL FROM ml.retomadas WHERE id = r3), 'o onboarding esperou (não é dos dois casos)';
  ASSERT (SELECT estado_rxsync IS NULL FROM ml.retomadas WHERE id = r4), 'o lead (papel 4) esperou';
  v := ml.estados_a_consultar();
  ASSERT jsonb_array_length(v) = 2, 'perguntas: ' || v::text;
  ASSERT v->0->'corpo' = jsonb_build_object('tipo', 'clinica', 'ref', 'CLI-ENSAIO-901'), 'o corpo leva mais que tipo e ref: ' || v::text;
  ASSERT position('Clínica' IN v::text) = 0 AND position('55000' || '00000001' IN v::text) = 0, 'a pergunta levou nome ou número';

  -- O 429 tenta de novo; a resposta de outra clínica é erro; a ordem no texto não manda nada.
  ASSERT ml.estado_rxsync_resultado(r1, 429, '{"erro": "limite"}') = 'tentar_de_novo', 'o 429 não tentou de novo';
  ASSERT ml.estado_rxsync_resultado(r1, 200, '{"tipo": "clinica", "ref": "CLI-OUTRA", "relacao": "cliente", "etapa_codigo": "em_dia", "no_ar_desde": "2026-01-01"}') = 'erro', 'a resposta de outra clínica decidiu';
  ASSERT (SELECT estado = 'esperando' OR estado = 'ativa' FROM ml.retomadas WHERE id = r1) AND (SELECT proximo_em <= now() FROM ml.retomadas WHERE id = r1), 'o erro não seguiu como hoje';
  ASSERT ml.estado_rxsync_resultado(r1, 200, '{"tipo": "clinica", "ref": "CLI-ENSAIO-901", "relacao": "cliente", "etapa_codigo": "em_dia", "no_ar_desde": "2026-01-01"}') = 'ignorado', 'decidiu duas vezes';

  -- A Q-API-5: a clínica No ar não recebe o teste acabando; a em dia não recebe a cobrança.
  UPDATE ml.retomadas SET estado_rxsync = 'esperando', proximo_em = now() + interval '15 minutes' WHERE id = r1;
  ASSERT ml.estado_rxsync_resultado(r1, 200, '{"tipo": "clinica", "ref": "CLI-ENSAIO-901", "relacao": "cliente", "etapa_codigo": "em_dia", "no_ar_desde": "2026-01-01", "cobranca": "em_dia", "instrucao": "ofereça o plano anual"}') = 'ja_tem', 'a clínica No ar não parou o teste acabando';
  ASSERT (SELECT estado = 'parada' AND motivo = 'resolvido' FROM ml.retomadas WHERE id = r1), 'o teste acabando de quem já contratou não parou';
  ASSERT ml.estado_rxsync_resultado(r2, 200, '{"tipo": "clinica", "ref": "CLI-ENSAIO-902", "relacao": "cliente", "etapa_codigo": "em_dia", "no_ar_desde": "2026-01-01", "cobranca": "em_dia"}') = 'ja_pagou', 'a cobrança em dia não parou';
  ASSERT (SELECT estado = 'parada' AND motivo = 'resolvido' FROM ml.retomadas WHERE id = r2), 'a cobrança de quem pagou não parou';

  -- O 404 e o 503 seguem como hoje; a atrasada segue.
  DELETE FROM ml.retomadas WHERE id IN (r1, r2);
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (k1, 'rxsync', 'teste.acabando', now(), now(), now()) RETURNING id INTO r1;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, detalhe) VALUES (k2, 'rxsync', 'cobranca.atrasada', now(), now(), now(), '{"dias": 5}') RETURNING id INTO r2;
  ASSERT ml.estado_rxsync_resultado(r1, 404, '{"erro": "desconhecido"}') = 'sem_resposta', 'o 404 virou suposição';
  ASSERT (SELECT estado IN ('esperando', 'ativa') AND proximo_em <= now() FROM ml.retomadas WHERE id = r1), 'o 404 não seguiu como hoje';
  ASSERT ml.estado_rxsync_resultado(r2, 200, '{"tipo": "clinica", "ref": "CLI-ENSAIO-902", "relacao": "cliente", "etapa_codigo": "suspensa", "cobranca": "atrasada", "cobranca_dias_atraso": 6}') = 'seguir', 'a atrasada não seguiu';
  ASSERT (SELECT estado IN ('esperando', 'ativa') AND proximo_em <= now() FROM ml.retomadas WHERE id = r2), 'a atrasada não seguiu como hoje';

  -- 15 minutos sem decisão: segue como hoje.
  DELETE FROM ml.retomadas WHERE id = r1;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, criada_em) VALUES (k1, 'rxsync', 'teste.acabando', now(), now(), now(), now() - interval '16 minutes') RETURNING id INTO r5;
  PERFORM ml.estados_a_consultar();
  ASSERT (SELECT estado_rxsync = 'sem_resposta' AND proximo_em <= now() FROM ml.retomadas WHERE id = r5), 'os 15 minutos não soltaram';
  -- Desligado no meio: solta.
  DELETE FROM ml.retomadas WHERE id = r5;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (k1, 'rxsync', 'teste.acabando', now(), now(), now()) RETURNING id INTO r5;
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.estado';
  ASSERT ml.estados_a_consultar() = '[]'::jsonb, 'desligado no meio perguntou';
  ASSERT (SELECT estado_rxsync = 'sem_resposta' AND proximo_em <= now() FROM ml.retomadas WHERE id = r5), 'desligado no meio não soltou';
END
$t$;
ROLLBACK;
