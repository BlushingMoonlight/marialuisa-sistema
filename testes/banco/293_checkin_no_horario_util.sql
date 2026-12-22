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
    v := v + interval '30 minutes';
  END LOOP;
  RETURN array_to_string(s, ', ');
END
$f$;
DO $t$
DECLARE v bigint; o bigint; x record; s text;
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
END
$t$;
ROLLBACK;
