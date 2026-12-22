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
DO $n$
DECLARE x text;
BEGIN
  FOREACH x IN ARRAY ARRAY['Não conta, é teste nosso', 'teste nosso', 'Isso é teste', 'não conta', 'Esse contato não conta', 'Ela não conta como lead', 'Contato de teste', 'é teste meu', 'Não conta nas contas. Teste nosso'] LOOP
    ASSERT ml.diz_que_nao_conta(x), 'devia tirar: ' || x;
  END LOOP;
  FOREACH x IN ARRAY ARRAY['Não conta os pacientes por dia', 'não conta mais com secretária', 'não conta ninguém no horário de almoço', 'Não conta para o sócio o preço', 'está em teste', 'a clínica está em teste até sexta',
      'gostou do teste', 'quer teste de 7 dias', 'quem decide é o sócio', 'o teste é dele', ''] LOOP
    ASSERT NOT ml.diz_que_nao_conta(x), 'não devia tirar: ' || x;
  END LOOP;
END
$n$;
DO $t$
DECLARE a bigint; b bigint; c bigint; d bigint; e bigint; f jsonb; sexta date := '2026-12-18'; s18 timestamptz := '2026-12-18 18:00-03'; q18 timestamptz := '2026-12-17 18:00-03'; j jsonb;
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

  -- De sexta 17h40 a sexta 17h40: quem chega depois do resumo fica para a semana seguinte, e ninguém some entre as duas.
  UPDATE ml.origens_do_contato SET em = '2026-12-18 17:39-03' WHERE contato_id = c;
  ASSERT (ml.funil_da_rxsync(sexta)->'semana'->>'contato')::int = 2 AND (ml.funil_da_rxsync(sexta + 7)->'semana'->>'contato')::int = 0, 'antes das 17h40';
  UPDATE ml.origens_do_contato SET em = '2026-12-18 17:41-03' WHERE contato_id = c;
  ASSERT (ml.funil_da_rxsync(sexta)->'semana'->>'contato')::int = 1 AND (ml.funil_da_rxsync(sexta + 7)->'semana'->>'contato')::int = 1, 'depois das 17h40';
  UPDATE ml.origens_do_contato SET em = '2026-12-15 10:00-03' WHERE contato_id = c;
  -- A mesma pessoa com dois números e o mesmo e-mail conta uma vez.
  e := pg_temp.contato('6', 'Ana Inventada', '2026-12-17 12:00-03', 'ficha.iniciada');
  ASSERT (ml.funil_da_rxsync(sexta)->'semana'->>'contato')::int = 3, 'dois números sem e-mail';
  UPDATE ml.contatos SET email = 'ana283@exemplo.com' WHERE id IN (a, e);
  ASSERT ml.funil_da_rxsync(sexta) = f, 'o mesmo e-mail contou duas vezes: ' || ml.funil_da_rxsync(sexta)::text;
  -- A conta nova, com outro código: o aviso sem telefone dela casa.
  PERFORM pg_temp.evento(5, 'ficha.concluida', 'CLI-902', '2');
  PERFORM pg_temp.evento(6, 'ficha.concluida', 'CLI-903', '2');
  PERFORM pg_temp.evento(7, 'cliente.golive', 'CLI-903', NULL);
  ASSERT EXISTS (SELECT 1 FROM ml.passos_do_lead WHERE contato_id = b AND passo = 'conectou'), 'o código novo não casou';
  DELETE FROM ml.passos_do_lead WHERE contato_id = b;
  -- O teste nosso: a nota do Jean tira a pessoa inteira, pelos dois números; a dela não tira; "volta a contar" devolve, e dá
  -- para anotar de novo. O "não responde" também fica fora.
  PERFORM ml.anotar_nota((SELECT pessoa_id FROM ml.contatos WHERE id = e), 'ela', 'Não conta, é teste nosso');
  ASSERT ml.funil_da_rxsync(sexta) = f, 'a nota dela tirou alguém';
  DELETE FROM ml.notas_pessoa;
  j := ml.comando_atualizar_crm(jsonb_build_object('acao', 'nota', 'pessoa_id', (SELECT pessoa_id FROM ml.contatos WHERE id = e)::text, 'nota', 'Não conta, é teste nosso'));
  ASSERT (j->>'ok')::boolean AND (ml.funil_da_rxsync(sexta)->'semana'->>'contato')::int = 1, 'o teste nosso contou: ' || j::text;
  PERFORM ml.anotar_nota((SELECT pessoa_id FROM ml.contatos WHERE id = e), 'jean', 'Volta a contar');
  ASSERT ml.funil_da_rxsync(sexta) = f, 'não voltou a contar';
  ASSERT ml.anotar_nota((SELECT pessoa_id FROM ml.contatos WHERE id = e), 'jean', 'Não conta, é teste nosso') IS NULL, 'a nota de novo foi recusada';
  ASSERT (ml.funil_da_rxsync(sexta)->'semana'->>'contato')::int = 1, 'a segunda vez';
  PERFORM ml.anotar_nota((SELECT pessoa_id FROM ml.contatos WHERE id = e), 'jean', 'Volta a contar');
  PERFORM ml.anotar_nota((SELECT pessoa_id FROM ml.contatos WHERE id = e), 'jean', 'Não conta para o sócio o preço');
  ASSERT ml.funil_da_rxsync(sexta) = f, 'uma nota comum tirou a pessoa';
  INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (repeat('3', 64), '0000');
  ASSERT (ml.funil_da_rxsync(sexta)->'semana'->>'contato')::int = 1, 'o não responde contou';
  DELETE FROM ml.nao_responder WHERE numero_hmac = repeat('3', 64);
  f := ml.funil_da_rxsync(sexta);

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
