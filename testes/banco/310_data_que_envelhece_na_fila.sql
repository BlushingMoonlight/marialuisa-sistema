-- Dados inventados. Teste: a abertura que espera na fila de um dia para o outro, sem pausa, sai com a data do dia em que sai; a do mesmo dia e a
-- sem data não mudam; a que não dá para acertar fica retida com as do mesmo lote, num aviso só, e o "pode" não a solta (sql/310, DEC-563, trava 30).
BEGIN;
-- O relógio do teste, que anda (como o do 307_volta_da_cerca): assim ele roda a qualquer hora e em qualquer dia.
CREATE FUNCTION ml.now() RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT current_setting('t310.agora')::timestamptz $$;
CREATE FUNCTION pg_temp.hora() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  IF TG_TABLE_NAME = 'mensagens' THEN NEW.criada_em := ml.now(); ELSE NEW.criado_em := ml.now(); END IF; RETURN NEW; END $$;
CREATE TRIGGER a_hora BEFORE INSERT ON ml.mensagens FOR EACH ROW EXECUTE FUNCTION pg_temp.hora();
CREATE TRIGGER a_hora BEFORE INSERT ON ml.lotes FOR EACH ROW EXECUTE FUNCTION pg_temp.hora();
CREATE FUNCTION pg_temp.relogio(p text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('t310.agora', p, true) $$;
CREATE TEMP TABLE saidas (contato bigint, mensagem bigint, acao text, texto text, quando timestamptz) ON COMMIT DROP;
-- O 22 de verdade, minuto a minuto (de tantos em tantos), até tal hora: a fila, a conferência antes de mandar (que conta a cota) e o envio.
CREATE FUNCTION pg_temp.fila_ate(p_ate timestamptz, p_passo interval) RETURNS void LANGUAGE plpgsql AS $$
DECLARE f record;
BEGIN
  WHILE ml.now() < p_ate LOOP
    FOR f IN SELECT * FROM (SELECT * FROM ml.reler_quentes() UNION ALL SELECT * FROM ml.desmentidos_na_fila() UNION ALL SELECT * FROM ml.fila_para_enviar(5, ARRAY['', ''])) z LOOP
      IF f.acao = 'enviar' THEN
        IF ml.reservar_envio(f.mensagem_id) THEN
          UPDATE ml.mensagens SET estado = 'enviada', enviada_em = ml.now(), enviando_em = NULL WHERE id = f.mensagem_id;
          INSERT INTO saidas VALUES (f.contato_id, f.mensagem_id, 'enviar', f.texto, ml.now());
        ELSE UPDATE ml.mensagens SET enviando_em = NULL WHERE id = f.mensagem_id AND estado = 'na_fila'; END IF;
      ELSE INSERT INTO saidas VALUES (f.contato_id, f.mensagem_id, f.acao, f.motivo, ml.now()); END IF;
    END LOOP;
    PERFORM pg_temp.relogio((ml.now() + p_passo)::text);
  END LOOP;
END $$;
SELECT pg_temp.relogio('2027-01-11 09:00-03');
CREATE FUNCTION pg_temp.fria(p text, p_n int, p_texto text, p_ritmo jsonb DEFAULT '{"por_dia": 20, "intervalo_min": 1}') RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE r jsonb; m bigint;
BEGIN
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a RXSync","aprovar_antes":false,"janela":{"faixas":[{"dias":[1,2,3,4,5],"inicio":"08:00","fim":"19:00"}]}}',
    (SELECT jsonb_agg(jsonb_build_object('tipo','empresa','nome', p || ' ' || i,'numero','11 96' || lpad((abs(hashtext(p)) % 1000)::text, 3, '0') || '-' || lpad(i::text, 4, '0'),'numero_hmac',encode(sha256(('f310' || p || i)::bytea), 'hex'),'origem','pesquisa','origem_detalhe','teste','base_legal','teste')) FROM generate_series(1, p_n) i));
  m := (r->>'missao_id')::bigint; ASSERT m IS NOT NULL, r::text;
  UPDATE ml.missoes SET papel = 'prospeccao', negocio = 'rxsync', apelido = 'a prospecção ' || p, ritmo_prospeccao = p_ritmo WHERE id = m;
  UPDATE ml.contatos SET marca = 'rxsync', papel_negocio = 4 WHERE missao_id = m;
  PERFORM ml.enfileirar_lote((SELECT id FROM ml.lotes WHERE missao_id = m), p_texto, ARRAY(SELECT id FROM ml.contatos WHERE missao_id = m));
  RETURN m;
END $f$;
-- O que saiu da missão: o dia, o texto e quantas.
CREATE FUNCTION pg_temp.saiu(m bigint) RETURNS text LANGUAGE sql AS $f$
  SELECT COALESCE(string_agg(q.d || ' ' || q.texto || ' x' || q.n, ' | ' ORDER BY q.d, q.o), '(nada)') FROM (SELECT to_char(s.quando AT TIME ZONE 'America/Sao_Paulo', 'DD/MM') AS d, s.texto, count(*) AS n, min(s.mensagem) AS o
    FROM saidas s JOIN ml.contatos k ON k.id = s.contato WHERE k.missao_id = m AND s.acao = 'enviar' GROUP BY 1, 2) q $f$;

DO $t$
DECLARE a bigint; b bigint; k bigint; x bigint; v text; c record;
BEGIN
  PERFORM ml.marcar_numero(true); UPDATE ml.estado_geral SET parado = false; UPDATE ml.missoes SET estado = 'encerrada' WHERE estado <> 'encerrada'; UPDATE ml.ordens_pendentes SET descartada = true WHERE usada_em IS NULL;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('orcamento', 'manual', repeat('a', 40)), ('prospeccao', 'manual', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;

  -- 1. O que continua certo não muda, e o prazo nunca é esticado. Escritos em 21/12/2026, uma segunda.
  FOR c IN SELECT * FROM (VALUES
      ('O curso é dia 28/12, posso mandar o link?', '2026-12-23'::date, 'O curso é dia 28/12, posso mandar o link?'),
      ('O curso é dia 28 de dezembro, às 19h', '2026-12-23', 'O curso é dia 28 de dezembro, às 19h'),
      ('O curso é dia 28 de dezembro, às 19h', '2026-12-29', NULL), ('A condição vale até 23/12', '2026-12-23', 'A condição vale até 23/12'),
      ('A condição vale até 23/12', '2026-12-24', NULL), ('A condição vale até amanhã', '2026-12-22', NULL), ('Vale até o dia 23', '2026-12-28', NULL),
      ('Antes do Natal a agenda enche?', '2026-12-23', 'Antes do Natal a agenda enche?'), ('Antes do Natal a agenda enche?', '2026-12-28', NULL), ('O prazo termina 28/12, quer ver?', '2026-12-28', 'O prazo termina 28/12, quer ver?'), ('O prazo termina 28/12, quer ver?', '2026-12-29', NULL), ('Só até hoje', '2026-12-22', NULL), ('Vale até sexta', '2026-12-22', NULL), ('Falo com dentistas de Natal?', '2027-01-11', 'Falo com dentistas de Natal?'),
      ('Como fica a agenda no fim do ano?', '2026-12-28', 'Como fica a agenda no fim do ano?'), ('Como fica a agenda no fim do ano?', '2027-01-11', NULL), ('Como foi este mês?', '2027-01-04', NULL),
      ('Vocês atendem de segunda a sexta, das 8h às 18h?', '2026-12-23', 'Vocês atendem de segunda a sexta, das 8h às 18h?'), ('Como vocês respondem à noite hoje?', '2026-12-23', 'Como vocês respondem à noite hoje?'),
      ('Podemos falar na quinta?', '2026-12-22', 'Podemos falar na quinta?'), ('Podemos falar na quinta às 10h?', '2026-12-22', NULL), ('Posso ligar hoje às 15h?', '2026-12-22', NULL), ('Falamos ontem', '2026-12-22', NULL), ('Dá para começar ainda em dezembro?', '2026-12-28', 'Dá para começar ainda em dezembro?'), ('Dá para começar ainda em dezembro?', '2027-01-04', NULL), ('Pode ser 22 ou 23/12?', '2026-12-22', NULL), ('Nota 4.9 no Google. Quem responde à noite?', '2026-12-28', 'Nota 4.9 no Google. Quem responde à noite?'),
      ('Podemos falar amanhã, dia 22/12?', '2026-12-22', 'Podemos falar amanhã, dia 23/12?'), ('Podemos falar amanhã?', '2026-12-22', 'Podemos falar amanhã?'), ('Podemos falar dia 22/12?', '2026-12-23', 'Podemos falar dia 24/12?')) q(t, hoje, certo)
  LOOP
    -- O 24/12 é dia sem iniciativa de verdade, e o teste o tira (o testar_banco.sh): a última linha vale com e sem ele.
    v := ml.texto_na_data(c.t, '2026-12-21', c.hoje);
    ASSERT v IS NOT DISTINCT FROM c.certo OR (c.certo LIKE '%24/12?' AND v LIKE '%28/12?'), format('1: "%s" em %s virou "%s"', c.t, c.hoje, v);
  END LOOP;

  -- 2. A campanha de vários dias: 12 aberturas, 5 por dia. A do mesmo dia sai como foi escrita; as dos dias seguintes, com a data de cada dia.
  a := pg_temp.fria('de vários dias', 12, 'Oi, aqui é a Maria, da RXSync. Podemos falar amanhã, dia 12/01?', '{"por_dia": 5, "intervalo_min": 1}'); b := pg_temp.fria('sem data', 7, 'Oi, aqui é a Maria, da RXSync. Quem cuida das mensagens?', '{"por_dia": 5, "intervalo_min": 1}');
  PERFORM pg_temp.fila_ate('2027-01-11 10:00-03', '2 minutes'); PERFORM pg_temp.relogio('2027-01-12 09:00-03'); PERFORM pg_temp.fila_ate('2027-01-12 10:00-03', '2 minutes'); PERFORM pg_temp.relogio('2027-01-15 09:00-03'); PERFORM pg_temp.fila_ate('2027-01-15 10:00-03', '2 minutes');
  v := pg_temp.saiu(a);
  ASSERT v = '11/01 Oi, aqui é a Maria, da RXSync. Podemos falar amanhã, dia 12/01? x5 | 12/01 Oi, aqui é a Maria, da RXSync. Podemos falar amanhã, dia 13/01? x5 | 15/01 Oi, aqui é a Maria, da RXSync. Podemos falar segunda, dia 18/01? x2', '2: ' || v;
  v := pg_temp.saiu(b); ASSERT v = '11/01 Oi, aqui é a Maria, da RXSync. Quem cuida das mensagens? x5 | 12/01 Oi, aqui é a Maria, da RXSync. Quem cuida das mensagens? x2', '2: a sem data mudou: ' || v;
  ASSERT (SELECT bool_and(m.texto_aprovado IS NULL) FROM ml.mensagens m JOIN ml.contatos y ON y.id = m.contato_id WHERE y.missao_id = b) AND NOT EXISTS (SELECT 1 FROM saidas WHERE acao <> 'enviar'), '2: a sem data foi mexida';
  PERFORM ml.encerrar_missao(a, 'encerrar', false, '{}'), ml.encerrar_missao(b, 'encerrar', false, '{}');

  -- 3. O "parar tudo" ligado na segunda e desligado na quarta, e o número fora do ar de quarta a quinta, sem pausar missão: a data é a do dia.
  PERFORM pg_temp.relogio('2027-01-18 09:00-03'); TRUNCATE saidas; PERFORM ml.parar_tudo(true); a := pg_temp.fria('parada', 1, 'Oi, aqui é a Maria, da RXSync. Podemos falar amanhã, dia 19/01?'); PERFORM pg_temp.fila_ate('2027-01-18 09:10-03', '2 minutes'); ASSERT pg_temp.saiu(a) = '(nada)', '3: saiu com o parar tudo';
  PERFORM pg_temp.relogio('2027-01-20 09:00-03'); PERFORM ml.parar_tudo(false); b := pg_temp.fria('número', 1, E'Oi, aqui é a Maria, da RXSync\nPodemos falar amanhã, dia 21/01?'); PERFORM pg_temp.fila_ate('2027-01-20 09:01-03', '2 minutes');
  v := pg_temp.saiu(a); ASSERT v = '20/01 Oi, aqui é a Maria, da RXSync. Podemos falar amanhã, dia 21/01? x1', '3: depois do parar tudo: ' || v;
  -- A de dois balões, já separada e sem ter saído: os dois balões são acertados.
  UPDATE ml.mensagens SET estado = 'na_fila', enviada_em = NULL, tentou_em = NULL, enviando_em = NULL WHERE contato_id IN (SELECT id FROM ml.contatos WHERE missao_id = b); DELETE FROM saidas WHERE contato IN (SELECT id FROM ml.contatos WHERE missao_id = b);
  PERFORM ml.marcar_numero(false); PERFORM pg_temp.fila_ate('2027-01-20 09:10-03', '2 minutes'); PERFORM pg_temp.relogio('2027-01-21 09:00-03'); PERFORM ml.marcar_numero(true); PERFORM pg_temp.fila_ate('2027-01-21 09:20-03', '1 minute');
  v := pg_temp.saiu(b); ASSERT v LIKE '21/01 %da RXSync% x1 | 21/01 Podemos falar amanhã, dia 22/01? x1', '3: depois do número fora: ' || v;
  PERFORM ml.encerrar_missao(a, 'encerrar', false, '{}'), ml.encerrar_missao(b, 'encerrar', false, '{}');

  -- 4. A que não dá para acertar: as 4 que sobraram ficam retidas juntas, com um aviso, e nem o "pode" as solta. A missão segue, e a outra também.
  TRUNCATE saidas; a := pg_temp.fria('com hora', 5, 'Oi, aqui é a Maria, da RXSync. Pode ser amanhã às 10h?', '{"por_dia": 1, "intervalo_min": 1}'); PERFORM pg_temp.fila_ate('2027-01-21 10:00-03', '2 minutes');
  PERFORM pg_temp.relogio('2027-01-22 09:00-03'); b := pg_temp.fria('ao lado', 1, 'Oi, aqui é a Maria, da RXSync. Tudo bem?'); PERFORM pg_temp.fila_ate('2027-01-22 10:00-03', '2 minutes');
  v := pg_temp.saiu(a); ASSERT v = '21/01 Oi, aqui é a Maria, da RXSync. Pode ser amanhã às 10h? x1' AND pg_temp.saiu(b) LIKE '22/01 %', '4: ' || v;
  SELECT string_agg(acao || ' ' || texto, ' | ') INTO v FROM saidas s WHERE acao <> 'enviar';
  ASSERT v LIKE 'retida para com hora 2, porque esperou na fila, e a data do texto passou ou não vale mais, e eu não sei acertar. A mensagem era esta, % Outras 3 do mesmo lote ficaram presas pelo mesmo motivo. Essa não sai assim', '4: ' || COALESCE(v, '(nada)');
  x := (SELECT min(m.id) FROM ml.mensagens m JOIN ml.contatos y ON y.id = m.contato_id WHERE y.missao_id = a AND m.estado = 'retida');
  ASSERT (ml.soltar_mensagem(a, x)->>'motivo') = 'nao_sai_assim' AND NOT EXISTS (SELECT 1 FROM ml.ordens_pendentes WHERE usada_em IS NULL AND NOT descartada) AND (SELECT estado = 'em_andamento' FROM ml.missoes WHERE id = a), '4: o texto velho pode ser solto';

  -- 4b. O caso da revisão, pela fila: o prazo sai igual enquanto não venceu; vencido, fica retido, nunca com outra data.
  PERFORM pg_temp.relogio('2027-01-11 09:00-03'); TRUNCATE saidas; a := pg_temp.fria('do prazo', 4, 'Oi, aqui é a Maria, da RXSync. O prazo termina 12/01, quer ver?', '{"por_dia": 1, "intervalo_min": 1}');
  FOR x IN 11..14 LOOP PERFORM pg_temp.relogio('2027-01-' || x || ' 09:00-03'); PERFORM pg_temp.fila_ate(('2027-01-' || x || ' 09:20-03')::timestamptz, '2 minutes'); END LOOP;
  v := pg_temp.saiu(a); ASSERT v = '11/01 Oi, aqui é a Maria, da RXSync. O prazo termina 12/01, quer ver? x1 | 12/01 Oi, aqui é a Maria, da RXSync. O prazo termina 12/01, quer ver? x1', '4b: ' || v;
  ASSERT (SELECT count(*) = 2 FROM ml.mensagens m JOIN ml.contatos y ON y.id = m.contato_id WHERE y.missao_id = a AND m.estado = 'retida' AND m.motivo = 'data_velha') AND (SELECT count(*) = 1 FROM saidas WHERE acao = 'retida'), '4b: as vencidas não ficaram retidas num aviso só';

  -- 5. O recado do Jean e a resposta a quem escreveu não passam por aqui.
  k := (SELECT min(id) FROM ml.contatos WHERE missao_id = b); INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (b, 'recado', true, ml.now()) RETURNING id INTO x;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado) SELECT k, y.numero_hmac, x, 'saida', 'Te ligo amanhã às 10h', 'texto', 'na_fila' FROM ml.contatos y WHERE y.id = k RETURNING id INTO x;
  UPDATE ml.mensagens SET criada_em = ml.now() - interval '1 day' WHERE id = x; PERFORM ml.separar_abertura(x); ASSERT (SELECT estado = 'na_fila' AND texto = 'Te ligo amanhã às 10h' FROM ml.mensagens WHERE id = x), '5: mexeu no recado do Jean';
END
$t$;
ROLLBACK;
