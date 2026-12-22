-- Teste: os acertos do check-in e das rodadas (sql/294; DEC-546; trava 169). O do 3º dia que não saiu até o 10º é pulado; o check-in
-- que está na fila não sai se a clínica caiu depois, e volta a esperar; e, em duas sessões de verdade, o 61 e o 93 esperam um ao
-- outro antes de tocar em qualquer linha. Dados inventados.

-- ---------- Duas sessões ----------
-- Esta sessão faz a rodada de um; a outra (o psql de dentro das crases) tenta a do outro e tem de esperar: com meio segundo de limite,
-- ela desiste por esperar a chave. Depois do ROLLBACK daqui, a mesma chamada passa. Nada é gravado em nenhuma das duas.
\set outra 'psql -X -At -U ml_n8n -d ml -h ' :HOST ' -p ' :PORT ' -v ON_ERROR_STOP=1 -c "BEGIN; SET LOCAL lock_timeout = \'500ms\'; SELECT count(*) FROM '
\set fecha '; ROLLBACK;" 2>&1'
\setenv OUTRA :outra
\setenv FECHA :fecha
SET client_min_messages = warning;
BEGIN;
SELECT count(*) AS n FROM ml.retomadas_a_fazer(5) \gset
\set r1 `eval "$OUTRA ml.api_trabalhar_eventos() $FECHA"`
\set r2 `eval "$OUTRA ml.chats_a_fazer(5) $FECHA"`
ROLLBACK;
\set r3 `eval "$OUTRA ml.api_trabalhar_eventos() $FECHA"`
BEGIN;
SELECT ml.api_trabalhar_eventos() AS n \gset
\set r4 `eval "$OUTRA ml.retomadas_a_fazer(5) $FECHA"`
\set r5 `eval "$OUTRA ml.retornos_a_fazer(0) $FECHA"`
ROLLBACK;
\set r6 `eval "$OUTRA ml.retomadas_a_fazer(5) $FECHA"`
SELECT set_config('teste.r', jsonb_build_array(:'r1', :'r2', :'r3', :'r4', :'r5', :'r6')::text, false) AS n \gset
DO $t$
DECLARE r jsonb := current_setting('teste.r')::jsonb; i integer;
BEGIN
  FOREACH i IN ARRAY ARRAY[0, 1, 3, 4] LOOP ASSERT r->>i LIKE '%lock timeout%' AND r->>i LIKE '%vez_de_mexer_nas_vezes%', 'a sessão ' || i + 1 || ' não esperou a chave: ' || (r->>i); END LOOP;
  FOREACH i IN ARRAY ARRAY[2, 5] LOOP ASSERT r->>i NOT LIKE '%ERROR%' AND r->>i LIKE '%ROLLBACK%', 'a chave não soltou: ' || (r->>i); END LOOP;
END
$t$;

-- ---------- O check-in ----------
BEGIN;
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT false';
CREATE FUNCTION ml.now() RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT current_setting('teste.agora')::timestamptz $$;
CREATE FUNCTION pg_temp.em(p timestamptz) RETURNS void LANGUAGE sql AS $f$ SELECT set_config('teste.agora', p::text, true) $f$;
CREATE FUNCTION pg_temp.clinica(p text, p_golive timestamptz, p_passo integer) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE k bigint; v bigint; h text := encode(sha256(convert_to('rod294-' || p, 'UTF8')), 'hex');
BEGIN
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio)
  VALUES (ml.missao_permanente('rxsync'), 'pessoa', 'Ana Inventada', '5511934572' || lpad(ascii(p)::text, 3, '0'), h, 'cliente', 'Inventado', 'Inventada', 'respondeu', 'rxsync', 2) RETURNING id INTO k;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, passo, ultima_vez_em)
  VALUES (k, 'rxsync', 'cliente.golive', p_golive, p_golive + interval '3 days', p_golive + CASE p_passo WHEN 0 THEN interval '3 days' ELSE interval '30 days' END, 'ativa', p_passo, CASE p_passo WHEN 1 THEN p_golive + interval '3 days' END) RETURNING id INTO v;
  RETURN v;
END
$f$;
CREATE FUNCTION pg_temp.sai(p_vez bigint) RETURNS boolean LANGUAGE sql AS $f$ SELECT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(20) f WHERE f.retomada_id = p_vez AND f.acao = 'contato') $f$;
DO $t$
DECLARE v bigint; k bigint; m bigint; p2 bigint; passo_de integer;
BEGIN
  PERFORM pg_temp.em('2027-03-01 08:00-03');
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.checkin', 'rxsync.conhecimento', 'rxsync.whatsapp_caiu', 'rxsync.retomada');
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.estado';
  UPDATE ml.missoes SET janela = ml.janela_padrao() WHERE id = ml.missao_permanente('rxsync');

  -- 1. No 10º dia, o do 3º ainda sai; passou dele, é pulado, e o do 30º continua marcado.
  v := pg_temp.clinica('a', '2027-03-01 10:00-03', 0); PERFORM pg_temp.em('2027-03-11 10:00-03'); ASSERT pg_temp.sai(v), 'o do 3º dia, no 10º, não saiu';
  v := pg_temp.clinica('b', '2027-03-01 10:00-03', 0); PERFORM pg_temp.em('2027-03-11 10:30-03'); ASSERT NOT pg_temp.sai(v), 'o do 3º dia saiu depois do 10º';
  ASSERT (SELECT passo = 1 AND estado = 'ativa' AND proximo_em = '2027-03-31 10:00-03' FROM ml.retomadas WHERE id = v), 'o do 30º dia não ficou marcado';
  PERFORM pg_temp.em('2027-03-31 10:00-03'); ASSERT pg_temp.sai(v), 'o do 30º dia não saiu'; ASSERT (SELECT passo = 2 FROM ml.retomadas WHERE id = v), 'a vez não fechou';

  -- 2. Na fila quando a clínica cai: não sai, também a segunda parte; a vez volta, e sai de novo depois da volta. Os dois check-ins.
  FOREACH passo_de IN ARRAY ARRAY[0, 1] LOOP
    PERFORM pg_temp.em('2027-03-02 00:00-03'); v := pg_temp.clinica(chr(ascii('c') + passo_de), CASE passo_de WHEN 0 THEN timestamptz '2027-02-27 00:00-03' ELSE '2027-01-31 00:00-03' END, passo_de);
    SELECT contato_id INTO k FROM ml.retomadas WHERE id = v; PERFORM pg_temp.em('2027-03-02 09:00-03'); ASSERT pg_temp.sai(v), 'a vez não saiu para a fila';
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, iniciativa, criada_em) SELECT id, numero_hmac, 'saida', 'Tudo certo por aí?', 'na_fila', 'retomada', '2027-03-02 09:01-03' FROM ml.contatos WHERE id = k RETURNING id INTO m;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, iniciativa, criada_em, parte_de) SELECT id, numero_hmac, 'saida', 'Me conta', 'na_fila', 'retomada', '2027-03-02 09:01-03', m FROM ml.contatos WHERE id = k RETURNING id INTO p2;
    ASSERT ml.checkin_ainda_vale(m), 'sem queda, segurou';
    UPDATE ml.contatos SET whatsapp_caiu_em = '2027-03-02 09:02-03' WHERE id = k; PERFORM pg_temp.em('2027-03-02 09:03-03');
    ASSERT NOT ml.reservar_envio(m), 'saiu com a clínica fora do ar';
    ASSERT (SELECT bool_and(estado = 'descartada' AND motivo = 'clinica_fora_do_ar') FROM ml.mensagens WHERE id IN (m, p2)), 'a mensagem ou a parte dela ficou na fila';
    ASSERT (SELECT passo = passo_de AND estado = 'ativa' AND motivo IS NULL AND acabou_em IS NULL AND NOT detalhe ? 'caiu_pelo_texto' FROM ml.retomadas WHERE id = v), 'a vez se gastou';
    PERFORM pg_temp.em('2027-03-03 09:00-03'); ASSERT NOT pg_temp.sai(v), 'não esperou a volta';
    UPDATE ml.contatos SET whatsapp_voltou_em = '2027-03-03 10:00-03' WHERE id = k; PERFORM pg_temp.em('2027-03-03 10:00-03');
    ASSERT pg_temp.sai(v), 'depois da volta, não saiu'; ASSERT NOT pg_temp.sai(v), 'saiu duas vezes';
  END LOOP;
  -- O que não é check-in passa: o aviso da própria queda e a resposta a quem escreveu.
  UPDATE ml.contatos SET whatsapp_caiu_em = '2027-03-03 11:00-03' WHERE id = k; PERFORM pg_temp.em('2027-03-03 11:01-03');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) SELECT id, numero_hmac, 'saida', 'Te ajudo sim', 'na_fila', '2027-03-03 11:01-03' FROM ml.contatos WHERE id = k RETURNING id INTO m;
  ASSERT ml.checkin_ainda_vale(m), 'segurou a resposta';
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, passo, ultima_vez_em) VALUES (k, 'rxsync', 'whatsapp.caiu', '2027-03-03 11:00-03', '2027-03-03 11:00-03', '2027-03-03 12:00-03', 'ativa', 1, '2027-03-03 11:01-03');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, iniciativa, criada_em) SELECT id, numero_hmac, 'saida', 'A conexão caiu', 'na_fila', 'retomada', '2027-03-03 11:02-03' FROM ml.contatos WHERE id = k RETURNING id INTO m;
  ASSERT ml.checkin_ainda_vale(m), 'segurou o aviso da queda';
END
$t$;
ROLLBACK;
