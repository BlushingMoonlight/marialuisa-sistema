-- Teste: a reunião pelos horários livres do Jean nas entradas da AVX e da RXSync (sql/166; DEC-384, trava 112). Sem a
-- agenda lida (a ML_AGENDA_ICAL), nada muda: com a retomada desligada, nenhum horário. Com a agenda lida na última hora
-- e a entrada ligada, os dois primeiros livres, em dias diferentes, fora dos ocupados; nada para o cliente, para a
-- entrada desligada nem com a leitura velha. A função não liga nada. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; mp bigint; kp bigint; r2 jsonb; tps text;
BEGIN
  UPDATE ml.touch_points SET ligado = false WHERE nome LIKE 'rxsync.%';
  tps := (SELECT string_agg(nome || ligado::text, ',' ORDER BY nome) FROM ml.touch_points);
  DELETE FROM ml.reuniao_faixas;
  DELETE FROM ml.reuniao_excecoes;
  DELETE FROM ml.agenda_ocupados;
  DELETE FROM ml.reservas;
  r := ml.mudar_agenda_reuniao('{"acao": "faixa", "faixas": [{"dia": 1, "inicio": "09:00", "fim": "12:00"}, {"dia": 2, "inicio": "09:00", "fim": "12:00"}, {"dia": 3, "inicio": "09:00", "fim": "12:00"}, {"dia": 4, "inicio": "09:00", "fim": "12:00"}, {"dia": 5, "inicio": "09:00", "fim": "12:00"}, {"dia": 6, "inicio": "09:00", "fim": "12:00"}, {"dia": 7, "inicio": "09:00", "fim": "12:00"}]}');
  ASSERT (r->>'ok')::boolean, 'a faixa: ' || r::text;
  UPDATE ml.agenda_leitura SET lido_em = NULL WHERE id = 1;
  mp := ml.missao_permanente('rxsync');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (mp, 'pessoa', 'Pessoa Inventada', '5511934560' || '166', repeat('f', 64), 'site', 'teste', 'teste') RETURNING id INTO kp;
  ASSERT (SELECT papel_negocio FROM ml.contatos WHERE id = kp) IN (2, 3), 'o papel do contato da entrada';

  -- 1. Sem a agenda lida, como hoje: a retomada desligada, nenhum horário, mesmo com a entrada ligada.
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.chat');
  ASSERT NOT ml.agenda_do_jean_lida(), 'a agenda sem leitura';
  ASSERT ml.horarios_para_oferecer(kp) = '[]'::jsonb, 'sem a agenda, ofereceu: ' || ml.horarios_para_oferecer(kp)::text;

  -- 2. A agenda lida há 2 horas não vale.
  UPDATE ml.agenda_leitura SET lido_em = now() - interval '2 hours' WHERE id = 1;
  ASSERT ml.horarios_para_oferecer(kp) = '[]'::jsonb, 'a leitura velha ofereceu';

  -- 3. A agenda lida agora: os dois primeiros livres, em dias diferentes, só com o quando e o falado.
  UPDATE ml.agenda_leitura SET lido_em = now() WHERE id = 1;
  r := ml.horarios_para_oferecer(kp);
  ASSERT jsonb_array_length(r) = 2, 'os dois horários: ' || r::text;
  ASSERT left(r->0->>'quando', 10) <> left(r->1->>'quando', 10), 'no mesmo dia: ' || r::text;
  ASSERT (SELECT bool_and((SELECT array_agg(c ORDER BY c) FROM jsonb_object_keys(e) c) = ARRAY['falado', 'quando']) FROM jsonb_array_elements(r) e),
    'foi mais que o horário: ' || r::text;

  -- 4. Um compromisso na agenda no primeiro dia oferecido: aquele dia sai, e nenhum horário cai num ocupado.
  INSERT INTO ml.agenda_ocupados (inicio, fim)
  VALUES (((r->0->>'quando')::date + time '00:00') AT TIME ZONE 'America/Sao_Paulo',
          ((r->0->>'quando')::date + time '23:59') AT TIME ZONE 'America/Sao_Paulo');
  r2 := ml.horarios_para_oferecer(kp);
  ASSERT jsonb_array_length(r2) = 2 AND left(r2->0->>'quando', 10) <> left(r->0->>'quando', 10), 'o ocupado foi oferecido: ' || r2::text;
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(r2) e JOIN ml.agenda_ocupados o
                     ON o.inicio < ((e->>'quando')::timestamp AT TIME ZONE 'America/Sao_Paulo') + interval '30 minutes'
                    AND o.fim > ((e->>'quando')::timestamp AT TIME ZONE 'America/Sao_Paulo')), 'um ocupado: ' || r2::text;
  ASSERT ml.conferir_horario(kp, r2->0->>'quando')->>'resultado' = 'livre', 'o oferecido não confere: ' || r2::text;

  -- 5. A entrada desligada: nada. O cliente: nada.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.chat';
  ASSERT ml.horarios_para_oferecer(kp) = '[]'::jsonb, 'a entrada desligada ofereceu';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.chat';
  UPDATE ml.contatos SET origem = 'cliente' WHERE id = kp;
  ASSERT ml.horarios_para_oferecer(kp) = '[]'::jsonb, 'o cliente recebeu os horários';
  UPDATE ml.contatos SET origem = 'site' WHERE id = kp;

  -- 6. A função não liga nada: os touch points são os que o teste mudou.
  UPDATE ml.touch_points SET ligado = false WHERE nome IN ('rxsync.tudo', 'rxsync.chat');
  ASSERT (SELECT string_agg(nome || ligado::text, ',' ORDER BY nome) FROM ml.touch_points) = tps, 'um touch point mudou';
  RAISE NOTICE 'Os horários da agenda: 6 casos certos.';
END
$t$;
ROLLBACK;
