-- Teste: os leads do site da RXSync em números, na sexta (sql/283; DEC-534). Desligado, nada muda; cada pessoa conta uma vez; a
-- resposta automática e a prospecção não contam; o aviso sem telefone casa pelo código; o passo que a RXSync nunca contou é
-- "não sei"; no resumo da semana ou, com ele desligado, só no do dia da sexta; e nenhum nome. Dados inventados.
BEGIN;
DELETE FROM ml.passos_do_lead; DELETE FROM ml.origens_do_contato; DELETE FROM ml.resumos;
CREATE FUNCTION pg_temp.contato(p_h text, p_nome text, p_em timestamptz, p_evento text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE k bigint; v_mis bigint := ml.missao_permanente('rxsync');
BEGIN
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (v_mis, 'pessoa', p_nome, '5511934' || '573' || lpad(ascii(p_h)::text, 3, '0'), repeat(p_h, 64), 'site', 'teste', 'teste', 'a_contatar', true, 'rxsync', 2) RETURNING id INTO k;
  IF p_evento IS NOT NULL THEN
    INSERT INTO ml.origens_do_contato (contato_id, marca, evento, consentimento, base_legal, em) VALUES (k, 'rxsync', p_evento, true, 'teste', p_em);
  END IF;
  RETURN k;
END
$f$;
CREATE FUNCTION pg_temp.evento(p_n int, p_tipo text, p_ref text, p_h text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  INSERT INTO ml.api_eventos (marca, evento_id, tipo, conteudo_hash, ref_externa, telefone_hmac, corpo, estado)
  VALUES ('rxsync', ('3b7e1c2a-9d1f-4c55-8c1e-' || lpad(p_n::text, 12, '0'))::uuid, p_tipo, repeat('0', 64), p_ref, CASE WHEN p_h IS NOT NULL THEN repeat(p_h, 64) END, '{}', 'a_trabalhar');
  UPDATE ml.api_eventos SET estado = 'trabalhado', ref_externa = NULL, telefone_hmac = NULL, corpo = NULL, trabalhado_em = now() WHERE estado = 'a_trabalhar';
END
$f$;
DO $t$
DECLARE a bigint; b bigint; c bigint; d bigint; f jsonb; sexta date := '2026-12-18'; s18 timestamptz := '2026-12-18 18:00-03'; q18 timestamptz := '2026-12-17 18:00-03'; j jsonb;
BEGIN
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'rxsync.funil'), 'nasce construído e desligado';
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('geral.resumo_dia', 'geral.resumo_semana');
  a := pg_temp.contato('1', 'Ana Inventada', '2026-12-16 10:00-03', 'mini_teste.concluido');
  b := pg_temp.contato('2', 'Bia Inventada', '2026-12-01 10:00-03', 'ficha.iniciada');
  c := pg_temp.contato('3', 'Caio Inventado', '2026-12-15 10:00-03', 'chat.iniciado');
  d := pg_temp.contato('4', 'Davi Inventado', NULL, NULL);
  -- A mesma pessoa em duas entradas conta uma vez, desde a primeira; a velha fica fora dos 30 dias.
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, consentimento, base_legal, em) VALUES (a, 'rxsync', 'ficha.iniciada', true, 'teste', '2026-12-17 10:00-03');
  PERFORM pg_temp.contato('5', 'Eva Inventada', '2026-10-01 10:00-03', 'ficha.iniciada');
  -- A Ana e a Bia responderam; do Caio só chegou um texto automático; o Davi não veio do site.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em, automatica)
  VALUES (a, repeat('1', 64), 'entrada', 'oi', 'recebida', '2026-12-16 11:00-03', NULL), (b, repeat('2', 64), 'entrada', 'oi', 'recebida', '2026-12-02 11:00-03', NULL),
         (c, repeat('3', 64), 'entrada', 'Olá, no momento não podemos atender', 'recebida', '2026-12-15 11:00-03', 'ausencia'), (d, repeat('4', 64), 'entrada', 'oi', 'recebida', '2026-12-16 11:00-03', NULL);
  f := ml.funil_da_rxsync(sexta);
  ASSERT f->'semana' = '{"contato": 2, "respondeu": 1, "conta": 0, "conectou": null, "pagou": null}', 'a semana: ' || f::text;
  ASSERT f->'mes' = '{"contato": 3, "respondeu": 2, "conta": 0, "conectou": null, "pagou": null}', 'os 30 dias: ' || f::text;
  -- A conta, pelo telefone; o go-live, sem telefone, pelo código que a conta guardou; repetido, não soma.
  PERFORM pg_temp.evento(1, 'ficha.concluida', 'CLI-901', '1');
  PERFORM pg_temp.evento(2, 'cliente.golive', 'CLI-901', NULL);
  PERFORM pg_temp.evento(3, 'cliente.golive', 'CLI-901', NULL);
  PERFORM pg_temp.evento(4, 'cliente.golive', 'CLI-999', NULL);
  f := ml.funil_da_rxsync(sexta);
  ASSERT f->'semana' = '{"contato": 2, "respondeu": 1, "conta": 1, "conectou": 1, "pagou": null}', 'os passos: ' || f::text;

  -- O resumo: desligado, nada; ligado, no da semana e não no do dia; com o da semana desligado, no do dia da sexta, e só nela.
  SELECT detalhe::jsonb INTO j FROM ml.resumos_a_mandar(s18) WHERE tipo = 'resumo_semana';
  ASSERT j IS NOT NULL AND NOT j ? 'funil', 'desligado, os números saíram';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.funil';
  DELETE FROM ml.resumos;
  SELECT jsonb_object_agg(tipo, detalhe::jsonb) INTO j FROM ml.resumos_a_mandar(s18);
  ASSERT j->'resumo_semana'->'funil' = f AND NOT j->'resumo_dia' ? 'funil', 'o lugar com os dois ligados: ' || j::text;
  ASSERT j::text NOT LIKE '%Inventad%', 'um nome no resumo';
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'geral.resumo_semana';
  DELETE FROM ml.resumos;
  SELECT jsonb_object_agg(tipo, detalhe::jsonb) INTO j FROM ml.resumos_a_mandar(s18);
  ASSERT j->'resumo_dia'->'funil' = f AND NOT j ? 'resumo_semana', 'o do dia da sexta: ' || j::text;
  DELETE FROM ml.resumos;
  SELECT jsonb_object_agg(tipo, detalhe::jsonb) INTO j FROM ml.resumos_a_mandar(q18);
  ASSERT NOT j->'resumo_dia' ? 'funil', 'saiu numa quinta';
END
$t$;
ROLLBACK;
