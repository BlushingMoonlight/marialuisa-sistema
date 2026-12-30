-- Teste: os passos do lead do site da RXSync (sql/283; DEC-534). A conta, o go-live e o pagamento ficam anotados uma vez, também quando o
-- aviso vem sem telefone e casa pelo código; e a nota do Jean tira e devolve quem não conta. Os números da sexta saíram (DEC-616). Dados inventados.
BEGIN;
DELETE FROM ml.passos_do_lead; DELETE FROM ml.origens_do_contato;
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
DECLARE a bigint; b bigint; j jsonb;
BEGIN
  a := pg_temp.contato('1', 'Ana Inventada', '2026-12-16 10:00-03', 'mini_teste.concluido');
  b := pg_temp.contato('2', 'Bia Inventada', '2026-12-01 10:00-03', 'ficha.iniciada');
  -- A conta, pelo telefone; o go-live, sem telefone, pelo código que a conta guardou; repetido, não soma; o código de ninguém, nada.
  PERFORM pg_temp.evento(1, 'ficha.concluida', 'CLI-901', '1');
  PERFORM pg_temp.evento(2, 'cliente.golive', 'CLI-901', NULL);
  PERFORM pg_temp.evento(3, 'cliente.golive', 'CLI-901', NULL);
  PERFORM pg_temp.evento(4, 'cliente.golive', 'CLI-999', NULL);
  ASSERT (SELECT array_agg(passo ORDER BY passo) = '{conectou,conta}' FROM ml.passos_do_lead WHERE contato_id = a) AND (SELECT count(*) = 2 FROM ml.passos_do_lead), 'os passos';
  ASSERT ml.ja_criou_a_conta(a) AND NOT ml.ja_criou_a_conta(b), 'quem já criou a conta';
  -- A conta nova, com outro código: o aviso sem telefone dela casa.
  PERFORM pg_temp.evento(5, 'ficha.concluida', 'CLI-902', '2');
  PERFORM pg_temp.evento(6, 'ficha.concluida', 'CLI-903', '2');
  PERFORM pg_temp.evento(7, 'cliente.golive', 'CLI-903', NULL);
  ASSERT EXISTS (SELECT 1 FROM ml.passos_do_lead WHERE contato_id = b AND passo = 'conectou'), 'o código novo não casou';
  -- O teste nosso: a nota do Jean tira a pessoa; a dela não tira; "volta a contar" devolve, e uma nota comum não tira.
  PERFORM ml.anotar_nota((SELECT pessoa_id FROM ml.contatos WHERE id = a), 'ela', 'Não conta, é teste nosso');
  ASSERT (SELECT nao_conta_em IS NULL FROM ml.contatos WHERE id = a), 'a nota dela tirou alguém';
  DELETE FROM ml.notas_pessoa;
  j := ml.comando_atualizar_crm(jsonb_build_object('acao', 'nota', 'pessoa_id', (SELECT pessoa_id FROM ml.contatos WHERE id = a)::text, 'nota', 'Não conta, é teste nosso'));
  ASSERT (j->>'ok')::boolean AND (SELECT nao_conta_em IS NOT NULL FROM ml.contatos WHERE id = a), 'o teste nosso conta: ' || j::text;
  PERFORM ml.anotar_nota((SELECT pessoa_id FROM ml.contatos WHERE id = a), 'jean', 'Volta a contar');
  ASSERT (SELECT nao_conta_em IS NULL FROM ml.contatos WHERE id = a), 'não voltou a contar';
  PERFORM ml.anotar_nota((SELECT pessoa_id FROM ml.contatos WHERE id = a), 'jean', 'Não conta para o sócio o preço');
  ASSERT (SELECT nao_conta_em IS NULL FROM ml.contatos WHERE id = a), 'uma nota comum tirou a pessoa';
END
$t$;
ROLLBACK;
