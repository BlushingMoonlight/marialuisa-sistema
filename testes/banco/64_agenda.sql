-- Teste: a agenda real do Jean nas reuniões da prospecção (DEC-197, trava 56). O horário livre é reservado, com a
-- confirmação num lote que espera o ok do Jean; o ocupado, o reservado para outra pessoa, o de fora da disponibilidade
-- e o de antes da antecedência não, e vem o livre mais perto; o ok confirma e manda a confirmação; a recusa pede outro
-- horário; o pedido novo troca a reserva sem mandar nada; 2 dias úteis sem resposta vencem a reserva e avisam o Jean;
-- a agenda guarda só o começo e o fim; a falha de leitura avisa uma vez. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; k2 bigint; lote bigint; lote2 bigint; lote3 bigint; lote4 bigint; m3 bigint; m4 bigint; x record; b jsonb; n integer;
  h1 text := encode(sha256('i64a'::bytea), 'hex'); h2 text := encode(sha256('i64b'::bytea), 'hex');
  dia date; dom date; q1 text; q2 text; sab text;
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  b := jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Prospecção de teste','publico','clínicas',
         'em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "clínicas"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 1}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Exemplo','numero','47 3456-' || '0971','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Modelo','numero','47 3456-' || '0973','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '1 hour' WHERE contato_id IN (k, k2) AND direcao = 'saida';

  -- Este teste usa uma faixa de segunda a sexta, das 9h às 18h (a faixa do Jean e as exceções são do teste 66).
  DELETE FROM ml.reuniao_faixas;
  INSERT INTO ml.reuniao_faixas (dia, inicio, fim) SELECT d, '09:00', '18:00' FROM generate_series(1, 5) d;

  -- Um dia útil daqui a pelo menos 3 dias, às 10h, e um sábado.
  dia := (now() AT TIME ZONE 'America/Sao_Paulo')::date + 3;
  WHILE extract(isodow FROM dia) > 5 LOOP dia := dia + 1; END LOOP;
  q1 := to_char(dia, 'YYYY-MM-DD') || 'T10:00';
  q2 := to_char(dia, 'YYYY-MM-DD') || 'T14:30';
  dom := (now() AT TIME ZONE 'America/Sao_Paulo')::date + 3;
  WHILE extract(isodow FROM dom) <> 6 LOOP dom := dom + 1; END LOOP;
  sab := to_char(dom, 'YYYY-MM-DD') || 'T10:00';

  -- A agenda guarda só o começo e o fim: nenhuma coluna de título, descrição, lugar ou convidados.
  ASSERT (SELECT array_agg(column_name::text ORDER BY column_name) FROM information_schema.columns
          WHERE table_schema = 'ml' AND table_name = 'agenda_ocupados') = ARRAY['fim', 'inicio'], 'a agenda tem mais que o começo e o fim';
  -- E recusa a leitura que traz qualquer outra chave.
  BEGIN
    PERFORM * FROM ml.gravar_agenda('[{"inicio": "2026-12-10T13:00:00Z", "fim": "2026-12-10T14:00:00Z", "titulo": "x"}]'::jsonb);
    RAISE EXCEPTION 'aceitou o título';
  EXCEPTION WHEN raise_exception THEN
    ASSERT SQLERRM = 'agenda_invalida', 'outro erro: ' || SQLERRM;
  END;

  -- Sem nenhuma leitura ainda: o horário livre na disponibilidade vale, e o aviso diz que não deu para conferir.
  r := ml.conferir_horario(k, q1);
  ASSERT r->>'resultado' = 'livre' AND r->>'falado' LIKE '%, às 10h', 'o livre: ' || r::text;
  r := ml.reservar_horario(k, q1);
  lote := (r->>'lote_id')::bigint;
  ASSERT r->>'aviso' = 'reuniao' AND r->>'detalhe' LIKE 'Clínica Exemplo pediu uma reunião %, às 10h. Reservei esse horário, mas não consegui conferir na sua agenda%(o lote ' || lote || ')',
    'o aviso da reserva: ' || r::text;
  SELECT * INTO x FROM ml.reservas WHERE lote_id = lote;
  ASSERT x.estado = 'esperando' AND NOT x.conferida AND x.fim - x.inicio = interval '30 minutes', 'a reserva: ' || row_to_json(x)::text;
  ASSERT x.vence_em >= now() + interval '2 days' AND x.vence_em <= now() + interval '4 days', 'o vencimento: ' || x.vence_em;
  ASSERT (SELECT NOT liberado AND tipo = 'recado' FROM ml.lotes WHERE id = lote), 'o lote da confirmação saiu liberado';
  UPDATE ml.mensagens SET tentou_em = NULL WHERE estado = 'na_fila';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(10, ARRAY['', '']) f WHERE f.contato_id = k AND f.acao = 'enviar'), 'a confirmação saiu sem o ok';
  -- O mesmo pedido de novo não cria outra reserva.
  ASSERT ml.reservar_horario(k, q1) IS NULL, 'a reserva repetida';

  -- Outra pessoa, o mesmo horário: reservado, com o livre mais perto (meia hora antes ou depois).
  r := ml.conferir_horario(k2, q1);
  ASSERT r->>'resultado' = 'reservado' AND r->>'sugestao' IN (to_char(dia, 'YYYY-MM-DD') || 'T09:30', to_char(dia, 'YYYY-MM-DD') || 'T10:30'), 'o reservado: ' || r::text;
  ASSERT (ml.reservar_horario(k2, q1))->>'detalhe' LIKE '%acabou de ficar ocupado%', 'a corrida';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.reservas WHERE contato_id = k2), 'reservou o horário de outra pessoa';

  -- A agenda lida: o ocupado das 14h às 16h tira as 14h30, e a sugestão fica fora dele.
  PERFORM * FROM ml.gravar_agenda(jsonb_build_array(jsonb_build_object(
    'inicio', to_char(((dia + time '14:00') AT TIME ZONE 'America/Sao_Paulo'), 'YYYY-MM-DD"T"HH24:MI:SSOF'),
    'fim', to_char(((dia + time '16:00') AT TIME ZONE 'America/Sao_Paulo'), 'YYYY-MM-DD"T"HH24:MI:SSOF'))));
  ASSERT (SELECT lido_em IS NOT NULL FROM ml.agenda_leitura), 'a leitura não foi anotada';
  r := ml.conferir_horario(k2, q2);
  ASSERT r->>'resultado' = 'ocupado' AND r->>'sugestao' IN (to_char(dia, 'YYYY-MM-DD') || 'T13:30', to_char(dia, 'YYYY-MM-DD') || 'T16:00'), 'o ocupado: ' || r::text;
  ASSERT r->>'sugestao_falada' IS NOT NULL AND NOT (r ? 'ocupados'), 'a sugestão falada';
  -- Fora da disponibilidade (sábado), antes da antecedência e o formato errado.
  r := ml.conferir_horario(k2, sab);
  ASSERT r->>'resultado' = 'fora' AND extract(isodow FROM (r->>'sugestao')::timestamp) < 6, 'o sábado: ' || r::text;
  ASSERT ml.conferir_horario(k2, to_char(now() AT TIME ZONE 'America/Sao_Paulo' + interval '30 minutes', 'YYYY-MM-DD"T"HH24:MI'))->>'resultado' = 'passado', 'a antecedência';
  ASSERT ml.conferir_horario(k2, 'quinta às 10')->>'resultado' = 'invalido', 'o formato errado';
  ASSERT ml.conferir_horario(k2, to_char(dia, 'YYYY-MM-DD') || 'T18:00')->>'resultado' = 'fora', 'depois do fim da faixa';
  -- A conferida: com a agenda lida há pouco, a reserva nova é conferida.
  r := ml.reservar_horario(k2, to_char(dia, 'YYYY-MM-DD') || 'T11:00');
  lote2 := (r->>'lote_id')::bigint;
  ASSERT r->>'detalhe' NOT LIKE '%não consegui conferir%' AND (SELECT conferida FROM ml.reservas WHERE lote_id = lote2), 'a conferida: ' || r::text;

  -- O pedido novo da mesma pessoa troca a reserva: a antiga sai, a confirmação dela não sai, e nada é mandado.
  r := ml.reservar_horario(k2, to_char(dia, 'YYYY-MM-DD') || 'T11:30');
  ASSERT (SELECT estado FROM ml.reservas WHERE lote_id = lote2) = 'trocada', 'a troca';
  ASSERT (SELECT recusado FROM ml.lotes WHERE id = lote2), 'o lote trocado ficou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k2 AND estado = 'na_fila' AND texto LIKE 'Esse horário não vai dar%'), 'a troca pediu outro horário';
  ASSERT ml.conferir_horario(k, to_char(dia, 'YYYY-MM-DD') || 'T11:00')->>'resultado' = 'livre', 'o horário trocado continuou preso';
  lote2 := (r->>'lote_id')::bigint;

  -- A ficha de um horário que espera o ok não marca a reunião no CRM (trava 32): só o ok do Jean marca.
  PERFORM ml.receber_mensagem(h1, h1, false, 'Pode me contar mais?', 'texto', '{}');
  UPDATE ml.contatos SET estado = 'interessado' WHERE id = k;
  ASSERT EXISTS (SELECT 1 FROM ml.relacoes rl JOIN ml.contatos kk ON kk.pessoa_id = rl.pessoa_id WHERE kk.id = k), 'o contato sem relação no CRM';
  PERFORM ml.gravar_ficha(k, 'lead', 'a dor', '', '', '', 'conversar com o Jean');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.relacoes rl JOIN ml.contatos kk ON kk.pessoa_id = rl.pessoa_id WHERE kk.id = k AND rl.etapa = 'reuniao_marcada'),
    'a ficha marcou a reunião sem o ok';

  -- O ok do Jean (o comando 11): a reserva fica confirmada, a confirmação sai e o CRM marca a reunião.
  r := ml.aprovar_lote(lote, 'aprovar');
  ASSERT EXISTS (SELECT 1 FROM ml.relacoes rl JOIN ml.contatos kk ON kk.pessoa_id = rl.pessoa_id WHERE kk.id = k AND rl.etapa = 'reuniao_marcada'),
    'o ok não marcou a reunião';
  ASSERT (SELECT estado FROM ml.reservas WHERE lote_id = lote) = 'confirmada', 'não confirmou';
  UPDATE ml.mensagens SET tentou_em = NULL WHERE estado = 'na_fila';
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(10, ARRAY['', '']) f WHERE f.contato_id = k AND f.acao = 'enviar'
                   AND f.texto LIKE 'Tudo certo, a conversa com a equipe ficou confirmada para %'), 'a confirmação não saiu';
  -- A reserva confirmada continua tirando o horário dos outros.
  ASSERT ml.conferir_horario(k2, q1)->>'resultado' = 'reservado', 'a confirmada soltou o horário';

  -- A recusa: a reserva sai, e ela pede outro horário à pessoa, na hora.
  r := ml.aprovar_lote(lote2, 'recusar');
  ASSERT (SELECT estado FROM ml.reservas WHERE lote_id = lote2) = 'recusada', 'não recusou';
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens mm JOIN ml.lotes l ON l.id = mm.lote_id
                 WHERE mm.contato_id = k2 AND mm.estado = 'na_fila' AND l.liberado AND l.tipo = 'recado'
                   AND mm.texto = 'Esse horário não vai dar, que outro dia e horário ficam bons pra você?'), 'a recusa não pediu outro horário';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE lote_id = lote2 AND estado = 'na_fila'), 'a confirmação recusada ficou na fila';

  -- 2 dias úteis sem resposta: a reserva vence, a confirmação não sai, nada vai à pessoa, e o Jean é avisado.
  r := ml.reservar_horario(k2, to_char(dia, 'YYYY-MM-DD') || 'T15:00');
  ASSERT r IS NOT NULL AND r->>'detalhe' LIKE '%acabou de ficar ocupado%', 'o ocupado na hora de reservar: ' || COALESCE(r::text, 'nada');
  r := ml.reservar_horario(k2, to_char(dia, 'YYYY-MM-DD') || 'T16:30');
  lote2 := (r->>'lote_id')::bigint;
  UPDATE ml.reservas SET vence_em = now() - interval '1 minute' WHERE lote_id = lote2;
  n := (SELECT count(*) FROM ml.mensagens WHERE contato_id = k2);
  SELECT * INTO x FROM ml.vencer_reservas();
  ASSERT x.aviso = 'reuniao_vencida' AND x.missao_id = m AND x.detalhe LIKE 'Clínica Modelo pediu uma reunião %, às 16h30', 'o aviso do vencimento: ' || row_to_json(x)::text;
  ASSERT (SELECT estado FROM ml.reservas WHERE lote_id = lote2) = 'vencida' AND (SELECT recusado FROM ml.lotes WHERE id = lote2), 'não venceu';
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE contato_id = k2) = n
     AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE lote_id = lote2 AND estado = 'na_fila'), 'o vencimento mandou algo à pessoa';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vencer_reservas()), 'venceu duas vezes';
  -- O lote vencido não pode mais ser aprovado.
  ASSERT (ml.aprovar_lote(lote2, 'aprovar'))->>'motivo' = 'lote_invalido', 'aprovou o vencido';

  -- A falha de leitura: só depois de 6 horas sem leitura boa, uma vez por dia, só com o tipo.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.agenda_falhou('http 404')), 'avisou com a leitura recente';
  UPDATE ml.agenda_leitura SET lido_em = now() - interval '7 hours';
  SELECT * INTO x FROM ml.agenda_falhou('HTTP 404 https://exemplo.invalido/segredo');
  ASSERT x.aviso = 'agenda_sem_ler' AND x.detalhe !~ '[/:.]', 'o aviso da falha: ' || row_to_json(x)::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.agenda_falhou('http 404')), 'avisou duas vezes no dia';

  -- O contato que não está ativo (a missão acabou sem acompanhamento): nada é reservado, e o Jean fica sabendo.
  UPDATE ml.contatos SET ativo = false WHERE id = k2;
  r := ml.reservar_horario(k2, to_char(dia, 'YYYY-MM-DD') || 'T09:00');
  ASSERT r->>'aviso' = 'reuniao' AND r->>'detalhe' LIKE '%não consegui reservar%' AND NOT (r ? 'lote_id'), 'o inativo: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.reservas WHERE contato_id = k2 AND inicio = ml.ler_horario(to_char(dia, 'YYYY-MM-DD') || 'T09:00')), 'reservou para o inativo';
  -- A missão acaba enquanto as reservas esperam o ok: a confirmação e o pedido de outro horário saem do mesmo jeito.
  UPDATE ml.contatos SET ativo = true WHERE id = k2;
  lote3 := (ml.reservar_horario(k2, to_char(dia, 'YYYY-MM-DD') || 'T17:00'))->>'lote_id';
  lote4 := (ml.reservar_horario(k, to_char(dia, 'YYYY-MM-DD') || 'T12:00'))->>'lote_id';
  ASSERT lote3 IS NOT NULL AND lote4 IS NOT NULL, 'as reservas antes do fim';
  UPDATE ml.missoes SET estado = 'encerrada', encerrada_em = now() WHERE id = m;
  UPDATE ml.contatos SET ativo = false WHERE id IN (k, k2);
  PERFORM ml.aprovar_lote(lote3, 'aprovar');
  m3 := (SELECT id FROM ml.mensagens WHERE lote_id = lote3);
  ASSERT (ml.liberar_envio(m3))->>'liberar' = 'true', 'a confirmação não sai depois do fim: ' || (ml.liberar_envio(m3))::text;
  PERFORM ml.aprovar_lote(lote4, 'recusar');
  m4 := (SELECT mm.id FROM ml.mensagens mm JOIN ml.lotes l ON l.id = mm.lote_id
         WHERE mm.contato_id = k AND l.liberado AND mm.texto LIKE 'Esse horário não vai dar%' AND mm.estado = 'na_fila' ORDER BY mm.id DESC LIMIT 1);
  ASSERT m4 IS NOT NULL, 'a recusa não entrou na fila do contato fora da missão';
  ASSERT (ml.liberar_envio(m4))->>'liberar' = 'true', 'a recusa não sai depois do fim: ' || (ml.liberar_envio(m4))::text;
  UPDATE ml.missoes SET estado = 'em_andamento', encerrada_em = NULL WHERE id = m;
  UPDATE ml.contatos SET ativo = true WHERE id = k;
  -- Na missão pausada, nada.
  UPDATE ml.missoes SET estado = 'pausada' WHERE id = m;
  ASSERT ml.conferir_horario(k, q2) IS NULL AND ml.reservar_horario(k, q2) IS NULL, 'a missão pausada';
  -- A frase falada.
  ASSERT ml.horario_falado(('2026-12-03 10:00'::timestamp) AT TIME ZONE 'America/Sao_Paulo') = 'quinta, 3/12, às 10h', 'a frase';
  ASSERT ml.horario_falado(('2026-12-05 14:30'::timestamp) AT TIME ZONE 'America/Sao_Paulo') = 'sábado, 5/12, às 14h30', 'a frase com minutos';
END
$t$;
ROLLBACK;
