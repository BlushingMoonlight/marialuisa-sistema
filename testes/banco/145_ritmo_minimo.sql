-- Teste: a prospecção sai no máximo uma a frio por minuto, e a que está saindo conta por 5 minutos (sql/145, DEC-355,
-- trava 30). Dados inventados.
-- A ml.ritmo_valido recusa o intervalo 0; a ml.ritmo_segura segura 1 minuto também sem o intervalo; a abertura em
-- andamento (enviando_em) segura o intervalo e o limite do dia por 5 minutos, e não 2.
BEGIN;
DO $t$
DECLARE
  m bigint; k bigint; s bigint;
  todo_dia jsonb := '{"dias":[1,2,3,4,5,6,7]}';
BEGIN
  -- 1. A validação: o 0 sai, de 1 a 1440 vale.
  ASSERT NOT ml.ritmo_valido('{"intervalo_min": 0}'), 'o intervalo 0 passou';
  ASSERT ml.ritmo_valido('{"intervalo_min": 1}') AND ml.ritmo_valido('{"intervalo_min": 1440}'), 'o intervalo de 1 a 1440';
  ASSERT NOT ml.ritmo_valido('{"intervalo_min": 1441}') AND NOT ml.ritmo_valido('{"intervalo_min": -1}'), 'o intervalo fora';
  ASSERT ml.ritmo_valido('{"por_dia": 10}'), 'sem o intervalo vale';

  -- 2. A missão sem o intervalo segura 1 minuto.
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, janela, ritmo_prospeccao)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'a RXSync', true, todo_dia, '{"por_dia": 50}') RETURNING id INTO m;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (m, 'empresa', 'Empresa Inventada 146', '5548966146001', encode(sha256('ritmo146'::bytea), 'hex'), 'pesquisa', 'Inventada',
          'Legítimo interesse (art. 7º, IX, da LGPD)', 'a_contatar', true) RETURNING id INTO k;
  ASSERT ml.ritmo_segura(m) IS NULL, 'sem mensagem, segurou';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em, criada_em)
  VALUES (k, encode(sha256('ritmo146'::bytea), 'hex'), 'saida', 'Uma abertura inventada.', 'enviada', now() - interval '30 seconds', now() - interval '31 seconds')
  RETURNING id INTO s;
  ASSERT ml.ritmo_segura(m) = 'intervalo', 'sem o intervalo, saiu outra em menos de 1 minuto';
  UPDATE ml.mensagens SET enviada_em = now() - interval '70 seconds' WHERE id = s;
  ASSERT ml.ritmo_segura(m) IS NULL, 'depois de 1 minuto, segurou';
  -- A missão que guardou o 0 (de antes) também segura 1 minuto.
  UPDATE ml.missoes SET ritmo_prospeccao = '{"por_dia": 50, "intervalo_min": 0}' WHERE id = m;
  UPDATE ml.mensagens SET enviada_em = now() - interval '30 seconds' WHERE id = s;
  ASSERT ml.ritmo_segura(m) = 'intervalo', 'com o 0 guardado, saiu outra em menos de 1 minuto';

  -- 3. A que está saindo conta por 5 minutos.
  UPDATE ml.missoes SET ritmo_prospeccao = '{"por_dia": 50, "intervalo_min": 1}' WHERE id = m;
  UPDATE ml.mensagens SET estado = 'na_fila', enviada_em = NULL, enviando_em = now() - interval '4 minutes' WHERE id = s;
  ASSERT ml.ritmo_segura(m) = 'intervalo', 'a que está saindo há 4 minutos não contou';
  UPDATE ml.missoes SET ritmo_prospeccao = '{"por_dia": 1, "intervalo_min": 1}' WHERE id = m;
  ASSERT ml.ritmo_segura(m) = 'limite_do_dia', 'a que está saindo há 4 minutos não contou no limite do dia';
  UPDATE ml.mensagens SET enviando_em = now() - interval '6 minutes' WHERE id = s;
  ASSERT ml.ritmo_segura(m) IS NULL, 'a que está saindo há 6 minutos ainda segurou';
END
$t$;
ROLLBACK;
