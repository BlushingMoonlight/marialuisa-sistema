-- Teste: as colunas da releitura saíram (sql/339, DEC-599), nada no banco as cita, e a fila, a releitura da conversa solta e a gravação de uma mensagem
-- rodam sem elas. Dados inventados.
BEGIN;
DO $t$
DECLARE k bigint; m bigint;
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema IN ('ml', 'consulta') AND column_name IN ('reler', 'reler_desde')), 'a coluna ficou';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace IN ('ml'::regnamespace, 'consulta'::regnamespace) AND prosrc ~ '\mreler(_desde)?\M'), 'uma função ainda cita';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_views WHERE schemaname IN ('ml', 'consulta') AND definition ~ '\mreler(_desde)?\M'), 'uma visão ainda cita';
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (ml.missao_permanente('rxsync'), 'pessoa', 'Pessoa Inventada', '5500900339339', repeat('3', 64), 'site', 'inventado', 'base (teste)', 'contatado', true) RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, repeat('3', 64), 'saida', 'inventado', 'na_fila') RETURNING id INTO m;
  PERFORM * FROM ml.reler_quentes(); PERFORM * FROM ml.fila_para_enviar(5, ARRAY['', '']); PERFORM * FROM ml.conferir_recados_do_jean();
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE id = m), 'a mensagem sumiu';
END
$t$;
ROLLBACK;
