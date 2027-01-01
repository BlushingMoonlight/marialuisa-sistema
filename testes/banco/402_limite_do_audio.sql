-- Dados inventados. Teste do sql/402 (DEC-663, trava 62): o áudio só vai à transcrição até 5 minutos, até 10 por hora do contato e com a verba livre.
BEGIN;
DO $t$
DECLARE k bigint; k2 bigint; i int;
BEGIN
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (ml.missao_permanente('avx'), 'pessoa', 'Pessoa Inventada', '5548934402001', encode(sha256('audio402a'::bytea), 'hex'), 'site', 'teste', 'teste', 'respondeu', true, 'avx', 3) RETURNING id INTO k;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (ml.missao_permanente('avx'), 'pessoa', 'Pessoa Inventada', '5548934402002', encode(sha256('audio402b'::bytea), 'hex'), 'site', 'teste', 'teste', 'respondeu', true, 'avx', 3) RETURNING id INTO k2;
  UPDATE ml.verba SET teto_dia_reais = 1000000, teto_mes_reais = 1000000 WHERE id;
  ASSERT NOT ml.pode_transcrever(k, 301, 1000) AND NOT ml.pode_transcrever(k, 5, 2000001), 'o longo passou';
  ASSERT (SELECT audios_na_hora = 0 FROM ml.contatos WHERE id = k), 'o recusado contou';
  FOR i IN 1..10 LOOP ASSERT ml.pode_transcrever(k, 300, 2000000), 'barrou o ' || i; END LOOP;
  ASSERT NOT ml.pode_transcrever(k, 5, 1000), 'o 11º passou';
  ASSERT ml.pode_transcrever(k2, 5, 1000), 'um contato gastou o limite do outro';
  UPDATE ml.contatos SET audios_desde = now() - interval '61 minutes' WHERE id = k;
  ASSERT ml.pode_transcrever(k, 5, 1000), 'a hora nova não abriu';
  ASSERT (SELECT audios_na_hora = 1 FROM ml.contatos WHERE id = k), 'a hora nova não voltou a contar do começo';
  ASSERT NOT COALESCE(ml.pode_transcrever(-1, 5, 1000), false), 'o contato que não existe passou';
  UPDATE ml.verba SET teto_dia_reais = 0.01 WHERE id;
  INSERT INTO ml.diario (papel, operacao, resultado, custo_reais) VALUES ('maria', 'transcrever', 'ok', 1);
  ASSERT NOT ml.pode_transcrever(k2, 5, 1000), 'passou com a verba cortada';
END
$t$;
ROLLBACK;
