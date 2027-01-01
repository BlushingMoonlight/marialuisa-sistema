-- Teste: o check-in no primeiro horário útil (sql/293; DEC-545; trava 169). O relógio é de mentira (a ml.now(), que as funções do
-- esquema acham antes da do Postgres), com o calendário de verdade: o 30º dia no sábado à tarde, no domingo, no feriado e no recesso
-- sai uma vez só, no primeiro horário útil; o que já venceu não volta; e o feriado não segura os outros casos. Dados inventados.
BEGIN;
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT ml.dia_sem_iniciativa_de_verdade(p_dia) $$;
CREATE FUNCTION ml.now() RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT current_setting('teste.agora')::timestamptz $$;
CREATE FUNCTION pg_temp.em(p timestamptz) RETURNS void LANGUAGE sql AS $f$ SELECT set_config('teste.agora', p::text, true) $f$;
-- Uma clínica cujo dia do check-in (o 3º, passo 0, ou o 30º, passo 1) é p_dia; devolve a vez.
CREATE FUNCTION pg_temp.clinica(p text, p_dia timestamptz, p_passo integer DEFAULT 1) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE k bigint; v bigint; h text := encode(sha256(convert_to('chk293-' || p, 'UTF8')), 'hex');
BEGIN
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio)
  VALUES (ml.missao_permanente('rxsync'), 'pessoa', 'Ana Inventada', '5511934572' || lpad(ascii(p)::text, 3, '0'), h, 'cliente', 'Inventado', 'Inventada', 'respondeu', 'rxsync', 2) RETURNING id INTO k;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, passo, ultima_vez_em)
  VALUES (k, 'rxsync', 'cliente.golive', p_dia - CASE p_passo WHEN 0 THEN interval '3 days' ELSE interval '30 days' END, p_dia, p_dia, 'ativa', p_passo, CASE p_passo WHEN 1 THEN p_dia - interval '27 days' END) RETURNING id INTO v;
  RETURN v;
END
$f$;
-- O 61 de meia em meia hora, de p_de a p_ate; devolve as horas em que a vez saiu.
CREATE FUNCTION pg_temp.saidas(p_vez bigint, p_de timestamptz, p_ate timestamptz) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v timestamptz := p_de; s text[] := '{}';
BEGIN
  WHILE v < p_ate LOOP
    PERFORM pg_temp.em(v);
    IF EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(20) f WHERE f.retomada_id = p_vez AND f.acao = 'contato') THEN s := s || to_char(v AT TIME ZONE 'America/Sao_Paulo', 'DD/MM HH24:MI'); END IF;
    UPDATE ml.retomadas SET detalhe = detalhe - 'escrevendo' WHERE detalhe ? 'escrevendo'; -- A IA escreveu: a marca sai, como na ml.gravar_retomada (sql/393).
    v := v + interval '30 minutes';
  END LOOP;
  RETURN array_to_string(s, ', ');
END
$f$;
DO $t$
DECLARE v bigint; o bigint; k bigint; x record; s text;
BEGIN
  PERFORM pg_temp.em('2026-12-01 00:00-03');
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.checkin', 'rxsync.conhecimento', 'rxsync.whatsapp_caiu');
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.estado';
  UPDATE ml.missoes SET janela = ml.janela_padrao() WHERE id = ml.missao_permanente('rxsync');
  FOR x IN SELECT * FROM (VALUES
      ('a', '2027-03-10 00:00-03'::timestamptz, '10/03 08:00', 'uma quarta comum'),
      ('b', '2027-03-07 00:00-03', '08/03 08:00', 'o domingo'),
      ('c', '2027-03-06 15:00-03', '08/03 08:00', 'o sábado à tarde'),
      ('d', '2027-03-06 00:00-03', '06/03 08:00', 'o sábado de manhã, dentro da janela'),
      ('e', '2027-03-26 00:00-03', '27/03 08:00', 'a Sexta-feira da Paixão'),
      ('f', '2027-09-07 00:00-03', '08/09 08:00', 'o 7 de setembro, numa terça'),
      ('g', '2027-10-12 18:59-03', '13/10 08:00', 'o fim do dia de 12 de outubro'),
      ('h', '2026-12-24 00:00-03', '28/12 08:00', 'o Natal, com o fim de semana'),
      ('i', '2026-12-31 00:00-03', '04/01 08:00', 'o Ano-Novo, com o fim de semana'),
      ('j', '2027-03-05 19:30-03', '06/03 08:00', 'a sexta à noite')) q(p, dia, espera, qual) LOOP
    PERFORM pg_temp.em(x.dia - interval '1 day'); v := pg_temp.clinica(x.p, x.dia);
    s := pg_temp.saidas(v, (x.dia AT TIME ZONE 'America/Sao_Paulo')::date::timestamp AT TIME ZONE 'America/Sao_Paulo', x.dia + interval '6 days');
    ASSERT s = x.espera, x.qual || ': saiu em "' || s || '", e não em ' || x.espera;
    ASSERT (SELECT estado = 'fim' AND motivo = 'tres_contatos' AND passo = 2 FROM ml.retomadas WHERE id = v), 'não fechou: ' || x.qual;
  END LOOP;
  -- O do 3º dia, no domingo e no feriado.
  PERFORM pg_temp.em('2027-03-01 00:00-03'); v := pg_temp.clinica('k', '2027-03-07 00:00-03', 0); ASSERT pg_temp.saidas(v, '2027-03-07 00:00-03', '2027-03-12 00:00-03') = '08/03 08:00', 'o 3º dia no domingo';
  PERFORM pg_temp.em('2027-09-01 00:00-03'); v := pg_temp.clinica('l', '2027-09-07 00:00-03', 0); ASSERT pg_temp.saidas(v, '2027-09-07 00:00-03', '2027-09-10 00:00-03') = '08/09 08:00', 'o 3º dia no feriado';

  -- O prazo tem fim: com o número fora nos dois dias úteis, acaba, e não sai dias depois.
  PERFORM pg_temp.em('2027-03-06 00:00-03'); v := pg_temp.clinica('m', '2027-03-07 00:00-03'); UPDATE ml.estado_geral SET numero_no_ar = false WHERE id;
  ASSERT pg_temp.saidas(v, '2027-03-07 00:00-03', '2027-03-09 23:59-03') = '' AND (SELECT estado = 'ativa' FROM ml.retomadas WHERE id = v), 'acabou antes do segundo dia útil';
  PERFORM pg_temp.saidas(v, '2027-03-10 00:00-03', '2027-03-10 02:00-03'); UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  ASSERT pg_temp.saidas(v, '2027-03-10 08:00-03', '2027-03-12 00:00-03') = '' AND (SELECT motivo = 'prazo' FROM ml.retomadas WHERE id = v), 'o check-in velho saiu';
  -- O que já tinha vencido antes do Merge continua fechado, mesmo dentro do prazo novo.
  PERFORM pg_temp.em('2027-03-08 07:00-03'); v := pg_temp.clinica('n', '2027-03-07 00:00-03'); UPDATE ml.retomadas SET estado = 'fim', motivo = 'prazo', acabou_em = '2027-03-08 00:30-03' WHERE id = v;
  ASSERT pg_temp.saidas(v, '2027-03-08 07:00-03', '2027-03-10 00:00-03') = '' AND (SELECT motivo = 'prazo' AND passo = 1 FROM ml.retomadas WHERE id = v), 'o vencido voltou';

  -- No feriado, o check-in que espera não segura o aviso da queda da mesma clínica.
  PERFORM pg_temp.em('2027-09-07 07:00-03'); v := pg_temp.clinica('o', '2027-09-07 00:00-03');
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado) SELECT contato_id, 'rxsync', 'whatsapp.caiu', '2027-09-07 07:00-03', '2027-09-07 07:00-03', '2027-09-07 07:00-03', 'ativa' FROM ml.retomadas WHERE id = v RETURNING id INTO o;
  ASSERT pg_temp.saidas(o, '2027-09-07 08:00-03', '2027-09-07 08:30-03') = '07/09 08:00', 'o feriado segurou o aviso da queda';

  -- A queda da clínica: o check-in espera a volta, sai uma vez, e o prazo conta dela. Pelos avisos (caiu e voltou), também depois de o
  -- caso da queda ter acabado sem a volta; e pela situação, com ou sem aviso.
  FOR x IN SELECT * FROM (VALUES ('p', 'avisos'), ('q', 'situação')) q(p, como) LOOP
    PERFORM pg_temp.em('2027-03-08 07:00-03'); v := pg_temp.clinica(x.p, '2027-03-10 00:00-03'); SELECT contato_id INTO k FROM ml.retomadas WHERE id = v;
    IF x.como = 'avisos' THEN
      INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, passo, motivo, acabou_em) VALUES (k, 'rxsync', 'whatsapp.caiu', '2027-03-08 07:00-03', '2027-03-08 07:00-03', NULL, 'fim', 2, 'tres_contatos', '2027-03-08 10:00-03') RETURNING id INTO o;
    ELSE
      UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.estado'; UPDATE ml.contatos SET ref_externa = 'CLI-293-Q', ref_clinica = 'CLI-293-Q' WHERE id = k;
      INSERT INTO ml.situacoes_rxsync (contato_id, pedida_em, consultada_em, situacao, whatsapp) VALUES (k, 'infinity', 'infinity', 'no_ar', false);
    END IF;
    ASSERT pg_temp.saidas(v, '2027-03-10 08:00-03', '2027-03-16 15:00-03') = '' AND (SELECT estado = 'ativa' AND passo = 1 FROM ml.retomadas WHERE id = v), 'com a clínica fora do ar, saiu ou perdeu a vez: ' || x.como;
    IF x.como = 'avisos' THEN UPDATE ml.contatos SET whatsapp_voltou_em = '2027-03-16 15:00-03' WHERE id = k; ELSE UPDATE ml.situacoes_rxsync SET whatsapp = true WHERE contato_id = k; END IF;
    ASSERT pg_temp.saidas(v, '2027-03-16 15:00-03', '2027-03-22 00:00-03') = '16/03 15:00', 'a volta não soltou: ' || x.como;
  END LOOP;
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.estado';
  -- Voltou na sexta à noite: sai no sábado de manhã; e o prazo conta da volta.
  PERFORM pg_temp.em('2027-03-08 07:00-03'); v := pg_temp.clinica('r', '2027-03-08 00:00-03'); UPDATE ml.contatos SET whatsapp_caiu_em = '2027-03-08 07:00-03' WHERE id = (SELECT contato_id FROM ml.retomadas WHERE id = v);
  PERFORM pg_temp.saidas(v, '2027-03-08 08:00-03', '2027-03-12 20:00-03'); UPDATE ml.contatos SET whatsapp_voltou_em = '2027-03-12 20:00-03' WHERE id = (SELECT contato_id FROM ml.retomadas WHERE id = v);
  ASSERT pg_temp.saidas(v, '2027-03-12 20:00-03', '2027-03-17 00:00-03') = '13/03 08:00', 'depois da volta na sexta à noite';
  -- O teto: a que volta só no 45º dia não recebe a pergunta do primeiro mês.
  PERFORM pg_temp.em('2027-03-08 07:00-03'); v := pg_temp.clinica('s', '2027-03-08 00:00-03'); UPDATE ml.contatos SET whatsapp_caiu_em = '2027-03-08 07:00-03' WHERE id = (SELECT contato_id FROM ml.retomadas WHERE id = v);
  ASSERT pg_temp.saidas(v, '2027-03-08 08:00-03', '2027-03-17 23:30-03') = '' AND (SELECT estado = 'ativa' FROM ml.retomadas WHERE id = v), 'acabou antes do teto';
  PERFORM pg_temp.saidas(v, '2027-03-18 00:00-03', '2027-03-18 01:00-03'); UPDATE ml.contatos SET whatsapp_voltou_em = '2027-03-23 08:00-03' WHERE id = (SELECT contato_id FROM ml.retomadas WHERE id = v);
  ASSERT pg_temp.saidas(v, '2027-03-23 08:00-03', '2027-03-25 00:00-03') = '' AND (SELECT motivo = 'prazo' FROM ml.retomadas WHERE id = v), 'passou do 40º dia e saiu';
  -- O aviso da queda da clínica que tem o check-in esperando sai na hora dele.
  PERFORM pg_temp.em('2027-03-10 07:00-03'); v := pg_temp.clinica('t', '2027-03-10 00:00-03');
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado) SELECT contato_id, 'rxsync', 'whatsapp.caiu', '2027-03-10 07:00-03', '2027-03-10 07:00-03', '2027-03-10 07:00-03', 'ativa' FROM ml.retomadas WHERE id = v RETURNING id INTO o;
  ASSERT pg_temp.saidas(o, '2027-03-10 08:00-03', '2027-03-10 08:30-03') = '10/03 08:00', 'o check-in segurou o aviso da queda';
  -- O evento anota a queda e a volta, também sem telefone, pelo código da clínica.
  SELECT contato_id INTO k FROM ml.retomadas WHERE id = v; UPDATE ml.contatos SET ref_clinica = 'CLI-293-T' WHERE id = k; DELETE FROM ml.retomadas WHERE id = o;
  FOREACH s IN ARRAY ARRAY['whatsapp.caiu', 'whatsapp.voltou'] LOOP
    INSERT INTO ml.api_eventos (marca, evento_id, tipo, conteudo_hash, ref_externa, corpo, estado, recebido_em)
    VALUES ('rxsync', gen_random_uuid(), s, encode(sha256(convert_to(s, 'UTF8')), 'hex'), 'CLI-293-T', '{}', 'a_trabalhar', CASE s WHEN 'whatsapp.caiu' THEN timestamptz '2027-03-10 07:00-03' ELSE '2027-03-10 09:00-03' END) RETURNING id INTO o;
    UPDATE ml.api_eventos SET estado = 'trabalhado', motivo = 'registrado', corpo = NULL, ref_externa = NULL WHERE id = o;
    ASSERT ml.whatsapp_da_clinica_fora(k) = (s = 'whatsapp.caiu'), 'o evento não valeu: ' || s;
  END LOOP;

  -- O 3º dia que ficou preso até o 30º é pulado: sai só o do 30º, também quando a hora do go-live cai mais tarde no mesmo dia.
  FOR x IN SELECT * FROM (VALUES ('u', '2027-03-10 00:00-03'::timestamptz, '10/03 08:00'), ('v', '2027-03-10 15:00-03', '10/03 15:00')) q(p, dia, espera) LOOP
    PERFORM pg_temp.em(x.dia - interval '27 days'); v := pg_temp.clinica(x.p, x.dia - interval '27 days', 0);
    UPDATE ml.estado_geral SET numero_no_ar = false WHERE id; PERFORM pg_temp.saidas(v, '2027-03-09 08:00-03', '2027-03-09 20:00-03'); UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
    s := pg_temp.saidas(v, '2027-03-10 00:00-03', '2027-03-15 00:00-03'); ASSERT s = x.espera, 'saíram os dois, ou nenhum: "' || s || '"';
    ASSERT (SELECT passo = 2 AND estado = 'fim' FROM ml.retomadas WHERE id = v), 'o do 30º dia não foi o que saiu';
  END LOOP;
END
$t$;
ROLLBACK;
