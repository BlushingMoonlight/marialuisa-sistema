-- Dados inventados. Teste: o sql/199 (DEC-431; travas 126 e 131).
--   1. A escalada fechada pelo Projeto: o "liberar contato" (o 73) numa escalada que a missão encerrada fechou volta com
--      o motivo "fechada", quando, por quê e se o contato está pausado (desde a DEC-432, fora da pausa), como o 17, e não
--      muda a escalada nem a pausa.
--   2. As duas esperas curtas: a mensagem da outra frente que espera o ritmo da prospecção e a que a fila não leu numa
--      rodada anterior do horário não seguram a vez; a que parou só na cota (também com a marca de outra depois, ou
--      recusada na reserva) e a que está saindo seguram, como antes, e na mesma rodada a que ainda não foi lida também. A ml.ritmo_segura continua com a mesma conta.
--   3. O painel de TV: o gasto da IA inteira (a Maria também, não só a empresa) contra o teto da IA.
BEGIN;
-- O relógio do teste: as funções do ml leem a ml.now() antes da pg_catalog.now().
DO $$ BEGIN PERFORM set_config('t199.agora', '2026-12-16 10:00-03', true); END $$;   -- uma quarta-feira, de manhã
CREATE FUNCTION ml.now() RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT current_setting('t199.agora')::timestamptz $$;
DO $t$
DECLARE
  r jsonb; f1 bigint; f2 bigint; m1 bigint; m2 bigint; l1 bigint; l2 bigint; a1 bigint; b1 bigint; b2 bigint; v_k bigint;
  mm bigint; kk bigint; msg bigint; e1 bigint; antes numeric; h text := encode(sha256(convert_to('t199esc', 'UTF8')), 'hex');
BEGIN
  -- ---------- 2. As duas esperas curtas ----------
  PERFORM ml.marcar_numero(true);
  UPDATE ml.estado_geral SET parado = false;
  INSERT INTO ml.testes_li (nicho, negocio, termo) VALUES ('nicho_teste', 'rxsync', 'nicho de teste') ON CONFLICT (nicho) DO NOTHING;
  INSERT INTO ml.frentes (negocio, nicho, cidade) VALUES ('rxsync', 'nicho_teste', 'Cidade Exemplo') RETURNING id INTO f1;
  INSERT INTO ml.frentes (negocio, nicho, cidade) VALUES ('rxsync', 'nicho_teste', 'Vila Inventada') RETURNING id INTO f2;
  UPDATE ml.cerca SET estado = 'ligada' WHERE id;
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel_negocio, da_empresa, frente_id)
  VALUES ('em_andamento', 'Teste', 'nicho', 'RXSync', false, 'rxsync', 4, true, f1) RETURNING id INTO m1;
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel_negocio, da_empresa, frente_id, papel)
  VALUES ('em_andamento', 'Teste', 'nicho', 'RXSync', false, 'rxsync', 4, true, f2, 'prospeccao') RETURNING id INTO m2;
  INSERT INTO ml.lotes (missao_id, codigo, tipo, liberado) VALUES (m1, 'TST199A', 'primeiro', true) RETURNING id INTO l1;
  INSERT INTO ml.lotes (missao_id, codigo, tipo, liberado) VALUES (m2, 'TST199B', 'primeiro', true) RETURNING id INTO l2;
  -- A frente 1 já usou 1 abordagem na manhã; a frente 2, nenhuma: a frente 2 é a da vez.
  INSERT INTO ml.mensagens (lote_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (l1, encode(sha256('t199a1'::bytea), 'hex'), 'saida', NULL, 'na_fila', '2026-12-16 09:00-03') RETURNING id INTO a1;
  INSERT INTO ml.abordagens (mensagem_id, dia, horario) VALUES (a1, date '2026-12-16', 'manha');
  INSERT INTO ml.mensagens (lote_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (l1, encode(sha256('t199a2'::bytea), 'hex'), 'saida', NULL, 'na_fila', '2026-12-16 09:00-03') RETURNING id INTO b1;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (m2, 'empresa', 'Clínica Exemplo', '5500000' || '19900', encode(sha256('t199b'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', 'a_contatar', true)
  RETURNING id INTO v_k;
  INSERT INTO ml.mensagens (lote_id, contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (l2, v_k, encode(sha256('t199b'::bytea), 'hex'), 'saida', 'Abertura inventada.', 'na_fila', '2026-12-16 09:00-03') RETURNING id INTO b2;
  ASSERT ml.horario_de_abordagem(ml.now()) = 'manha', 'o relógio do teste não está na manhã';
  -- Sem espera nenhuma, a frente 2 segura a vez (DEC-423).
  ASSERT NOT ml.vez_da_frente(b1), 'a frente 2, a da vez, não segurou a vez';

  -- O ritmo da prospecção segura a frente 2 (o limite do dia já saiu): ela não segura mais a vez (DEC-431).
  UPDATE ml.missoes SET ritmo_prospeccao = '{"por_dia": 1}' WHERE id = m2;
  INSERT INTO ml.mensagens (lote_id, contato_id, numero_hmac, direcao, texto, estado, enviada_em, criada_em)
  VALUES (l2, v_k, encode(sha256('t199b'::bytea), 'hex'), 'saida', 'Outra abertura inventada.', 'enviada', ml.now() - interval '30 minutes', '2026-12-16 09:00-03');
  ASSERT ml.ritmo_agora(m2) = 'limite_do_dia', 'a conta do ritmo: ' || COALESCE(ml.ritmo_agora(m2), 'nada');
  ASSERT ml.ritmo_segura(m2) = 'limite_do_dia', 'a ml.ritmo_segura mudou de conta';
  ASSERT ml.vez_da_frente(b1), 'a frente que espera o ritmo segurou a vez';
  -- O intervalo (a fila não marca a tentativa): também não segura.
  UPDATE ml.missoes SET ritmo_prospeccao = '{"intervalo_min": 60}' WHERE id = m2;
  ASSERT ml.ritmo_agora(m2) = 'intervalo', 'o intervalo do ritmo: ' || COALESCE(ml.ritmo_agora(m2), 'nada');
  ASSERT ml.vez_da_frente(b1), 'a frente que espera o intervalo segurou a vez';
  -- Sem o ritmo segurando, volta a segurar.
  UPDATE ml.missoes SET ritmo_prospeccao = NULL WHERE id = m2;
  ASSERT NOT ml.vez_da_frente(b1), 'sem o ritmo, a frente 2 não voltou a segurar a vez';

  -- A rodada anterior (às 09h58) marcou a espera da cota da frente 1 e não leu a da frente 2: ela não segura mais.
  UPDATE ml.mensagens SET tentou_em = '2026-12-16 09:58-03', cota_esperou_em = '2026-12-16 09:58-03' WHERE id = b1;
  ASSERT ml.vez_da_frente(b1), 'a mensagem que a rodada anterior não leu segurou a vez';
  -- Na mesma rodada (o mesmo instante), a que ainda não foi lida segura a vez, como antes.
  UPDATE ml.mensagens SET tentou_em = ml.now(), cota_esperou_em = ml.now() WHERE id = b1;
  ASSERT NOT ml.vez_da_frente(b1), 'na mesma rodada, a que ainda não foi lida perdeu a vez';
  -- A rodada anterior de outro horário (ontem) não conta.
  UPDATE ml.mensagens SET tentou_em = '2026-12-15 17:00-03', cota_esperou_em = '2026-12-15 17:00-03' WHERE id = b1;
  ASSERT NOT ml.vez_da_frente(b1), 'a rodada de outro horário tirou a vez';
  -- A que a rodada anterior leu e parou só na cota segura a vez (DEC-429).
  UPDATE ml.mensagens SET tentou_em = '2026-12-16 09:58-03', cota_esperou_em = '2026-12-16 09:58-03' WHERE id IN (b1, b2);
  ASSERT NOT ml.vez_da_frente(b1), 'a que parou só na cota perdeu a vez';
  -- A que parou só na cota às 09h58 continua segurando depois de outra marca às 09h59 (a fila só a relê em 5 minutos).
  UPDATE ml.mensagens SET tentou_em = '2026-12-16 09:58-03', cota_esperou_em = '2026-12-16 09:58-03' WHERE id = b2;
  UPDATE ml.mensagens SET tentou_em = '2026-12-16 09:59-03', cota_esperou_em = '2026-12-16 09:59-03' WHERE id = b1;
  ASSERT NOT ml.vez_da_frente(b1), 'a que parou só na cota perdeu a vez com a marca de outra';
  -- A recusada na reserva (a marca dela mesma depois da tentativa) segura.
  UPDATE ml.mensagens SET tentou_em = '2026-12-16 09:58-03', cota_esperou_em = '2026-12-16 09:59-03' WHERE id = b2;
  ASSERT NOT ml.vez_da_frente(b1), 'a recusada na reserva tirou a vez de si mesma';
  -- A que está saindo segura, também com a marca de outra depois e com o ritmo contando a missão dela como intervalo.
  UPDATE ml.mensagens SET tentou_em = ml.now() - interval '10 seconds', enviando_em = ml.now() - interval '10 seconds', cota_esperou_em = NULL WHERE id = b2;
  UPDATE ml.mensagens SET tentou_em = ml.now() - interval '5 seconds', cota_esperou_em = ml.now() - interval '5 seconds' WHERE id = b1;
  UPDATE ml.missoes SET ritmo_prospeccao = '{"por_dia": 5}' WHERE id = m2;
  ASSERT ml.ritmo_agora(m2) = 'intervalo', 'o ritmo não contou a que está saindo: ' || COALESCE(ml.ritmo_agora(m2), 'nada');
  ASSERT NOT ml.vez_da_frente(b1), 'a que está saindo perdeu a vez';
  UPDATE ml.missoes SET ritmo_prospeccao = NULL WHERE id = m2;
  UPDATE ml.mensagens SET enviando_em = NULL WHERE id = b2;
  -- O limite continua: com a manhã cheia, nada mais conta.
  INSERT INTO ml.abordagens (mensagem_id, dia, horario)
  SELECT -g, date '2026-12-16', 'manha' FROM generate_series(1, 4) g;
  UPDATE ml.mensagens SET tentou_em = NULL, cota_esperou_em = NULL WHERE id IN (b1, b2);
  UPDATE ml.missoes SET ritmo_prospeccao = '{"por_dia": 1}' WHERE id = m2;
  ASSERT NOT ml.contar_abordagem(b1), 'passou de 5 no horário';

  -- ---------- 1. A escalada fechada pelo Projeto ----------
  PERFORM set_config('t199.agora', '2026-12-16 14:30-03', true);
  r := ml.criar_missao(jsonb_build_object('objetivo','o','publico','p','em_nome_de','o Jean','aprovar_antes',true,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb),
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Fulana Fechada Exemplo','numero','11 3456-73' || '99','numero_hmac',h,
                                             'origem','indicacao_jean','origem_detalhe','s','base_legal','b')));
  ASSERT (r->>'ok')::boolean, 'a missão: ' || r::text;
  mm := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = mm;
  SELECT id INTO kk FROM ml.contatos WHERE numero_hmac = h;
  UPDATE ml.contatos SET estado = 'contatado', ativo = true WHERE id = kk;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado)
  VALUES (kk, h, 'entrada', 'texto inventado', 'recebida') RETURNING id INTO msg;
  e1 := (ml.escalar_contato(kk, msg, 'escalar', 'hostil', 'Frase inventada.')->>'escalada_id')::bigint;
  ASSERT e1 IS NOT NULL, 'não escalou';
  PERFORM ml.encerrar_missao(mm, 'encerrar', false, NULL);
  ASSERT (SELECT estado = 'fechada' FROM ml.escaladas WHERE id = e1), 'a escalada não fechou com a missão';
  r := ml.liberar_contato(e1, 'Diga que eu ligo amanhã.');
  ASSERT NOT (r->>'ok')::boolean AND r->>'motivo' = 'fechada', 'o 73 não devolveu fechada: ' || r::text;
  ASSERT r->>'fechada_por' = 'missao_encerrada' AND r->>'quando' = 'hoje' AND r->>'hora' = '14h30'
         AND (r->>'escalada_id')::bigint = e1 AND NOT (r->>'pausado')::boolean, 'o 73 sem quando, por quê ou a pausa: ' || r::text;
  -- A mesma conta do 17.
  ASSERT (r - 'ok' - 'motivo') = (ml.pedir_liberar_contato(e1, '') - 'ok' - 'motivo'), 'o 73 e o 17 contam diferente';
  ASSERT (SELECT estado = 'fechada' FROM ml.escaladas WHERE id = e1), 'o "liberar" mudou a escalada fechada';
  ASSERT (SELECT pausado_em IS NULL FROM ml.contatos WHERE id = kk), 'o "liberar" pausou de novo';

  -- ---------- 3. O gasto da IA no painel de TV ----------
  -- A IA da Maria (fora da empresa) aparece no gasto (antes, só a da empresa contava, e sem ela ficava R$ 0).
  antes := COALESCE((ml.verba_conta()->>'gasto_dia')::numeric, 0);
  INSERT INTO ml.diario (em, papel, operacao, resultado, custo_reais) VALUES (ml.now(), 'maria', 'chat', 'ok', 7.5);
  r := ml.painel_numeros()->'verba';
  ASSERT (r->>'gasto_hoje')::int = floor(antes + 7.5)::int, 'o gasto da IA da Maria não entrou no painel: ' || r::text;
  ASSERT (r->>'gasto_mes')::int = floor((ml.verba_conta()->>'gasto_mes')::numeric)::int, 'o gasto do mês do painel e o do teto diferem';
  ASSERT (r->>'verba_mes')::int = (SELECT floor(teto_mes_reais)::int FROM ml.verba WHERE id)
         AND (r->>'teto_dia')::int = (SELECT floor(COALESCE(teto_dia_reais, 0))::int FROM ml.verba WHERE id), 'o painel não mostra o teto da IA: ' || r::text;
  ASSERT (r->'por_dia'->>15)::int >= 7, 'o gasto de hoje não entrou no dia: ' || r::text;
END
$t$;
ROLLBACK;
