-- Teste: a falha aberta que não se repete fecha sozinha, e a que continua, não (sql/287, DEC-538, trava 125). Dados inventados.
-- Dentro da transação o now() não anda: as horas são postas à mão, contadas para trás.
BEGIN;
CREATE FUNCTION pg_temp.falha(w text, p_vezes int, p_primeira interval, p_ultima interval, p_no text DEFAULT 'O nó') RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  DELETE FROM ml.falhas;
  PERFORM ml.registrar_falha(w, p_no, 'NodeOperationError');
  UPDATE ml.falhas SET vezes = p_vezes, primeira_em = now() - p_primeira, ultima_em = now() - p_ultima, avisada_em = now() - p_ultima;
END $f$;
CREATE FUNCTION pg_temp.voltou() RETURNS boolean LANGUAGE sql AS $f$ SELECT count(*) = 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou' $f$;
-- O que a rodada de hora em hora fechou, e por qual regra o 30 a conta.
CREATE FUNCTION pg_temp.regra() RETURNS text LANGUAGE plpgsql AS $f$
DECLARE d text[];
BEGIN
  -- Duas consultas, como o 01 e depois o 30.
  d := ARRAY(SELECT v.detalhe FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou');
  RETURN (SELECT string_agg(ml.como_fechou('falha_voltou', x), ',') FROM unnest(d) x);
END $f$;
DO $t$
DECLARE d text; r record;
BEGIN
  DELETE FROM ml.comandos;
  -- 1. A diária (como o 34): um sucesso do caminho dela e 24 horas sem repetir fecham, uma vez.
  PERFORM pg_temp.falha('34 - Avisos - Vigiar as rotinas do GitHub', 1, '24 hours 40 minutes', '24 hours 40 minutes');
  ASSERT NOT pg_temp.voltou(), 'fechou pelo silêncio';
  PERFORM ml.marcar_sucesso(34::smallint, 'a-1', '["Todo dia","O nó"]');
  ASSERT pg_temp.regra() = 'caminho' AND NOT pg_temp.voltou(), 'a diária não fechou uma vez no dia seguinte';
  -- O sucesso antes de 24 horas ainda espera.
  PERFORM pg_temp.falha('34 - Avisos - Vigiar as rotinas do GitHub', 1, '23 hours', '23 hours'); PERFORM ml.marcar_sucesso(34::smallint, 'a-2', '["O nó"]');
  ASSERT NOT pg_temp.voltou(), 'fechou antes de 24 horas';
  -- A que se repete perde os sucessos: continua, com o lembrete dela.
  PERFORM ml.registrar_falha('34 - Avisos - Vigiar as rotinas do GitHub', 'O nó', 'NodeOperationError');
  UPDATE ml.falhas SET ultima_em = now() - interval '25 hours', avisada_em = now() - interval '40 hours';
  ASSERT EXISTS (SELECT 1 FROM ml.falhas WHERE sucessos_seguidos = 0 AND sucesso_workflow_em IS NULL), 'a repetição não apagou os sucessos';
  ASSERT (SELECT array_agg(v.evento) FROM ml.vigiar_falhas_e_comandos() v) = ARRAY['falha_continua'], 'a que continua ficou calada ou fechou';

  -- 2. O workflow que roda bem por outro caminho: só depois de 8 dias.
  PERFORM pg_temp.falha('41 - Parecer - Vigiar prazos', 1, '7 days', '7 days'); PERFORM ml.marcar_sucesso(41::smallint, 'b-1', '["Outro nó"]');
  ASSERT NOT pg_temp.voltou(), 'o outro caminho fechou em 7 dias';
  PERFORM pg_temp.falha('41 - Parecer - Vigiar prazos', 1, '9 days', '9 days');
  ASSERT NOT pg_temp.voltou(), 'fechou em 9 dias sem sucesso nenhum';
  PERFORM ml.marcar_sucesso(30::smallint, 'b-2', '["O nó"]');
  ASSERT NOT pg_temp.voltou(), 'o sucesso de outro workflow contou';
  PERFORM ml.marcar_sucesso(41::smallint, 'b-3', '["Outro nó"]');
  ASSERT pg_temp.regra() = 'outro_caminho', 'não fechou em 9 dias com o workflow rodando bem';
  -- A que falha toda semana (3 vezes, de 7 em 7 dias) não fecha entre uma e outra; parada há mais que o dobro, fecha.
  PERFORM pg_temp.falha('41 - Parecer - Vigiar prazos', 3, '23 days', '9 days'); PERFORM ml.marcar_sucesso(41::smallint, 'b-4', '["Outro nó"]');
  ASSERT NOT pg_temp.voltou(), 'escondeu a que falha toda semana';
  PERFORM pg_temp.falha('41 - Parecer - Vigiar prazos', 3, '29 days', '15 days'); PERFORM ml.marcar_sucesso(41::smallint, 'b-5', '["Outro nó"]');
  ASSERT pg_temp.voltou(), 'a semanal que parou não fechou';

  -- 3. Os sem o sinal (o 08): 48 horas sem repetir; a que falha todo dia não fecha.
  PERFORM pg_temp.falha('08 - Sistema - Pesquisar na internet', 1, '47 hours', '47 hours');
  ASSERT NOT pg_temp.voltou(), 'o 08 fechou antes de 48 horas';
  PERFORM pg_temp.falha('08 - Sistema - Pesquisar na internet', 1, '49 hours', '49 hours');
  ASSERT pg_temp.regra() = 'sem_sinal', 'o 08 não fechou';
  PERFORM pg_temp.falha('08 - Sistema - Pesquisar na internet', 3, '229 hours', '49 hours');
  ASSERT NOT pg_temp.voltou(), 'escondeu a do 08 que se repete a cada 4 dias';
  -- Quem tem o sinal e nunca mais roda fica aberta e calada.
  PERFORM pg_temp.falha('41 - Parecer - Vigiar prazos', 1, '60 days', '60 days');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos()) AND EXISTS (SELECT 1 FROM ml.falhas WHERE resolvida_em IS NULL), 'a que nunca mais roda';

  -- 4. A que pode ter perdido um lead (o 95, "Gravar a ficha") nunca fecha pelo sucesso de outro caminho, nem em um mês.
  PERFORM pg_temp.falha('95 - API - Ficha do site da AVX', 1, '30 days', '30 days', 'Gravar a ficha');
  FOR i IN 1..5 LOOP PERFORM ml.marcar_sucesso(95::smallint, 'c-' || i, '{"rodaram": ["Conferir a ficha", "Responder (robô)"], "fora": ["Parar com alerta (e-mail)"]}'); END LOOP;
  ASSERT (SELECT sucesso_workflow_em IS NOT NULL FROM ml.falhas) AND NOT pg_temp.voltou(), 'o sucesso de outro caminho fechou a que perde lead';
  PERFORM ml.marcar_sucesso(95::smallint, 'c-6', '["Conferir a ficha","Gravar a ficha"]');
  ASSERT pg_temp.regra() = 'caminho', 'o sucesso do caminho dela não fechou';
  -- A mesma idade, num nó técnico do mesmo workflow: fecha, e o aviso sabe que foi por outro caminho.
  PERFORM pg_temp.falha('95 - API - Ficha do site da AVX', 1, '30 days', '30 days', 'Responder (recebido)');
  PERFORM ml.marcar_sucesso(95::smallint, 'c-7', '["Conferir a ficha","Responder (robô)"]');
  ASSERT pg_temp.regra() = 'outro_caminho', 'a técnica não fechou por outro caminho';

  -- 5. A do 21 que vai e volta: 3 sucessos só fecham com 1 hora sem se repetir, e quem já fechou e voltou no mesmo dia espera 24 horas.
  PERFORM pg_temp.falha('21 - Conversas - Responder', 9, '5 hours', '59 minutes', 'Gravar a resposta');
  FOR i IN 1..5 LOOP PERFORM ml.marcar_sucesso(21::smallint, 'd-' || i, '["Gravar a resposta"]'); END LOOP;
  ASSERT NOT pg_temp.voltou(), 'fechou antes de 1 hora';
  UPDATE ml.falhas SET ultima_em = now() - interval '61 minutes';
  ASSERT pg_temp.regra() = 'caminho', 'não fechou com 1 hora e 3 sucessos';
  ASSERT (ml.registrar_falha('21 - Conversas - Responder', 'Gravar a resposta', 'NodeOperationError')->>'nova')::boolean, 'a que voltou não avisou';
  UPDATE ml.falhas SET ultima_em = now() - interval '5 hours' WHERE resolvida_em IS NULL;
  FOR i IN 1..5 LOOP PERFORM ml.marcar_sucesso(21::smallint, 'e-' || i, '["Gravar a resposta"]'); END LOOP;
  ASSERT NOT pg_temp.voltou(), 'abriu e fechou duas vezes no mesmo dia';
  ASSERT NOT (ml.registrar_falha('21 - Conversas - Responder', 'Gravar a resposta', 'NodeOperationError')->>'nova')::boolean, 'a segunda volta do dia virou falha nova';
  UPDATE ml.falhas SET ultima_em = now() - interval '25 hours' WHERE resolvida_em IS NULL; PERFORM ml.marcar_sucesso(21::smallint, 'e-9', '["Gravar a resposta"]');
  ASSERT pg_temp.regra() = 'caminho', 'não fechou no dia seguinte';
  -- A técnica com 3 sucessos fecha na hora, como antes; e só o "voltou" tem regra.
  PERFORM pg_temp.falha('21 - Conversas - Responder', 1, '1 minute', '1 minute', 'Guardar a foto');
  FOR i IN 1..3 LOOP PERFORM ml.marcar_sucesso(21::smallint, 'f-' || i, '["Guardar a foto"]'); END LOOP;
  SELECT v.detalhe INTO d FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou';
  ASSERT ml.como_fechou('falha_voltou', d) = 'caminho' AND ml.como_fechou('falha', d) IS NULL AND ml.como_fechou('falha_voltou', 'outra coisa') IS NULL, 'a regra contada ao 30: ' || COALESCE(d, 'nada');

  -- 6. O 95 e o 98 param no "Parar com alerta (...)", fora do caminho, e a falha pode vir sem nó: um pedido recusado ou de robô
  -- não conta, nem em um mês; a prova conta.
  FOR r IN SELECT * FROM (VALUES
      ('95 - API - Ficha do site da AVX', 'Parar com alerta (gravar)', 'Recusar', ARRAY['Gravar a ficha']),
      ('95 - API - Ficha do site da AVX', 'Parar com alerta (gravar e e-mail)', 'Responder (robô)', ARRAY['Gravar a ficha']),
      ('95 - API - Ficha do site da AVX', 'Parar com alerta (desligado)', 'Recusar', ARRAY['Enviar e-mail ao Jean (desligado)']),
      ('95 - API - Ficha do site da AVX', 'Parar com alerta (desligado)', 'Responder (robô)', ARRAY['Responder (recebido)']),
      ('95 - API - Ficha do site da AVX', '', 'Responder (robô)', ARRAY['Gravar a ficha']),
      ('98 - API - Chat do site da AVX', 'Parar com alerta (banco)', 'Recusar', ARRAY['Registrar a mensagem']),
      ('98 - API - Chat do site da AVX', 'Responder (fora do ar)', 'Recusar', ARRAY['Registrar a mensagem']),
      ('98 - API - Chat do site da AVX', 'Parar com alerta (contato)', 'Registrar a mensagem', ARRAY['Gravar o contato']),
      ('98 - API - Chat do site da AVX', 'Parar com alerta (IA)', 'Gravar a resposta', ARRAY['Perguntar à IA (06)', 'Gravar a resposta']),
      ('98 - API - Chat do site da AVX', '', 'Recusar', ARRAY['Gravar o contato']),
      ('21 - Conversas - Responder', '', 'Guardar a foto', ARRAY['Gravar a resposta'])) v(w, no, outro, prova) LOOP
    PERFORM pg_temp.falha(r.w, 1, '30 days', '30 days', r.no);
    FOR i IN 1..4 LOOP PERFORM ml.marcar_sucesso(left(r.w, 2)::smallint, 'g-' || i, jsonb_build_object('rodaram', jsonb_build_array(r.outro), 'fora', jsonb_build_array(r.no))::text); END LOOP;
    ASSERT (SELECT f.sucessos_seguidos = 0 FROM ml.falhas f) AND NOT pg_temp.voltou(), r.w || ', "' || r.no || '" fechou com "' || r.outro || '"';
    -- Três com a prova, e 1 hora sem se repetir.
    PERFORM pg_temp.falha(r.w, 1, '61 minutes', '61 minutes', r.no);
    FOR i IN 1..3 LOOP PERFORM ml.marcar_sucesso(left(r.w, 2)::smallint, 'h-' || i, jsonb_build_object('rodaram', to_jsonb(r.prova), 'fora', jsonb_build_array(r.no))::text); END LOOP;
    ASSERT pg_temp.regra() = 'caminho', r.w || ', "' || r.no || '" não fechou com "' || r.prova::text || '"';
  END LOOP;
  -- A técnica fora do caminho segue como antes: conta pelo workflow inteiro.
  PERFORM pg_temp.falha('95 - API - Ficha do site da AVX', 1, '1 hour', '1 hour', 'Parar com alerta (e-mail)');
  FOR i IN 1..3 LOOP PERFORM ml.marcar_sucesso(95::smallint, 'i-' || i, '{"rodaram": ["Recusar"], "fora": ["Parar com alerta (e-mail)"]}'); END LOOP;
  ASSERT pg_temp.voltou(), 'a técnica fora do caminho parou de fechar';
  -- Os nós que o conferir_n8n.mjs (SEM_EFEITO_FORA) dispensa da prova são mesmo os sem efeito.
  ASSERT NOT EXISTS (SELECT 1 FROM unnest(ARRAY['Responder (recebido sem e-mail)', 'Parar com alerta (e-mail)', 'Responder (desligado nada saiu)',
      'Responder (recebido sem gravar)', 'Responder (nada saiu)']) n WHERE ml.efeito_da_falha('95 - API - Ficha do site da AVX (x) no nó ' || n) IS NOT NULL), 'dispensado com efeito';
  ASSERT NOT EXISTS (SELECT 1 FROM unnest(ARRAY['Ver se está no ar', 'Responder (estado)']) n
    WHERE ml.efeito_da_falha('98 - API - Chat do site da AVX (x) no nó ' || n) IS NOT NULL), 'dispensado com efeito, no 98';
  ASSERT ml.efeito_da_falha('98 - API - Chat do site da AVX (x) no nó Registrar a mensagem') = 'lead'
    AND ml.efeito_da_falha('98 - API - Chat do site da AVX (x) no nó Perguntar à IA (06)') = 'resposta', 'o 98 perdeu o efeito dos outros nós';
END
$t$;
ROLLBACK;
