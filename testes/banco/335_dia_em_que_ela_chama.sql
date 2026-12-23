-- Teste do sql/335 (DEC-590; travas 80 e 154): quem pede para ser chamado num dia em que ela não chama ouve o próximo dia útil, e a
-- conferência da data deixa passar só esse dia, só com o pedido ou um dia citado. Não depende do dia de hoje: aqui, "amanhã" é o dia sem iniciativa.
BEGIN;
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql STABLE AS
  $$ SELECT p_dia = (now() AT TIME ZONE 'America/Sao_Paulo')::date + 1 $$;
DO $t$
DECLARE r jsonb; m bigint; k bigint; e bigint; certo text; errado text; v_dia date; f text;
  c_semana text[] := ARRAY['segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado', 'domingo'];
BEGIN
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'RXSync', true) RETURNING id INTO m;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (m, 'pessoa', 'Ana Inventada Exemplo', '5511934560' || '335', repeat('d', 64), 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO k;
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.conhecimento';
  v_dia := (ml.depois_do_dia_sem_iniciativa(((now() AT TIME ZONE 'America/Sao_Paulo')::date + 1 + time '12:00') AT TIME ZONE 'America/Sao_Paulo') AT TIME ZONE 'America/Sao_Paulo')::date;
  certo := 'Combinado, te chamo na ' || c_semana[extract(isodow FROM v_dia)::int] || ', dia ' || extract(day FROM v_dia)::int || ', às 15h';
  errado := 'Combinado, te chamo na ' || c_semana[extract(isodow FROM v_dia + 1)::int] || ', dia ' || extract(day FROM v_dia + 1)::int || ', às 15h';

  -- Sem o pedido, o dia não vem de lugar nenhum: retido, como antes.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, repeat('d', 64), 'entrada', 'Às 15h eu costumo estar livre', 'recebida');
  ASSERT ml.dias_da_volta(k) IS NULL, 'sem o pedido, um dia de volta: ' || ml.dias_da_volta(k);
  ASSERT ml.conferir_resposta_na_saida(k, certo)->'problemas' ? 'data_fora_do_dado', 'sem o pedido, a data passou';

  -- Com o pedido: o dia certo passa, e qualquer outro continua retido.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, repeat('d', 64), 'entrada', 'Pode me chamar amanhã às 15h?', 'recebida') RETURNING id INTO e;
  r := ml.conferir_resposta_na_saida(k, certo);
  ASSERT (r->>'ok')::boolean, 'o dia certo ficou retido: ' || certo || ' ' || r::text;
  ASSERT ml.conferir_resposta_na_saida(k, errado)->'problemas' ? 'data_fora_do_dado', 'o dia errado passou: ' || errado;
  -- A hora que ninguém disse continua retida: o dia da volta não traz hora.
  ASSERT ml.conferir_resposta_na_saida(k, replace(certo, '15h', '12h'))->'problemas' ? 'data_fora_do_dado', 'a hora inventada passou';

  -- Os outros jeitos de pedir: em cada um, sozinho na última hora, o dia certo passa, também com o dia em que ela não chama; o dia errado e a
  -- hora inventada continuam retidos.
  FOREACH f IN ARRAY ARRAY['me manda mensagem amanhã às 15h', 'hoje não dá, só amanhã às 15h', 'entra em contato amanhã', 'Amanhã a gente se fala',
                           'pode ser amanhã?', 'me dá um toque amanhã', 'só depois do Natal', 'dia 24 eu consigo', 'pode ser 24/12?'] LOOP
    UPDATE ml.mensagens SET texto = f WHERE id = e;
    r := ml.conferir_resposta_na_saida(k, certo);
    ASSERT (r->>'ok')::boolean, 'o dia certo ficou retido depois de "' || f || '": ' || r::text;
    r := ml.conferir_resposta_na_saida(k, replace(certo, 'Combinado, te', 'Amanhã, dia 24, não consigo te chamar, te'));
    ASSERT (r->>'ok')::boolean, 'o dia em que ela não chama ficou retido depois de "' || f || '": ' || r::text;
    ASSERT ml.conferir_resposta_na_saida(k, errado)->'problemas' ? 'data_fora_do_dado', 'o dia errado passou depois de "' || f || '"';
    ASSERT ml.conferir_resposta_na_saida(k, replace(certo, '15h', '12h'))->'problemas' ? 'data_fora_do_dado', 'a hora inventada passou depois de "' || f || '"';
  END LOOP;
  UPDATE ml.mensagens SET texto = 'Pode me chamar amanhã às 15h?' WHERE id = e;

  -- O pedido de mais de 1 hora não abre a data numa resposta de agora.
  UPDATE ml.mensagens SET criada_em = now() - interval '2 hours' WHERE id = e;
  ASSERT ml.conferir_resposta_na_saida(k, certo)->'problemas' ? 'data_fora_do_dado', 'o pedido velho abriu a data';
  UPDATE ml.mensagens SET criada_em = now() WHERE id = e;

  -- Longe dos dias sem iniciativa, nada muda.
  EXECUTE 'CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql STABLE AS $f$ SELECT false $f$';
  ASSERT ml.dias_da_volta(k) IS NULL, 'um dia de volta sem dia parado';
END $t$;
ROLLBACK;
