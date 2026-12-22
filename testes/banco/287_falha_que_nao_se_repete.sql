-- Teste: a falha aberta que não se repete fecha sozinha, e a que continua, não (sql/287, DEC-538, trava 125). Dados inventados.
-- Dentro da transação o now() não anda: as horas são postas à mão, contadas para trás.
BEGIN;
CREATE FUNCTION pg_temp.falha(w text, p_vezes int, p_primeira interval, p_ultima interval) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  DELETE FROM ml.falhas;
  PERFORM ml.registrar_falha(w, 'O nó', 'NodeOperationError');
  UPDATE ml.falhas SET vezes = p_vezes, primeira_em = now() - p_primeira, ultima_em = now() - p_ultima, avisada_em = now() - p_ultima;
END $f$;
CREATE FUNCTION pg_temp.voltou() RETURNS boolean LANGUAGE sql AS $f$ SELECT count(*) = 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou' $f$;
DO $t$
BEGIN
  DELETE FROM ml.comandos;
  -- 1. A diária (como o 85): um sucesso do caminho dela e 24 horas sem repetir fecham, uma vez.
  PERFORM pg_temp.falha('85 - Empresa - Melhorias', 1, '24 hours 40 minutes', '24 hours 40 minutes');
  ASSERT NOT pg_temp.voltou(), 'fechou pelo silêncio';
  PERFORM ml.marcar_sucesso(85::smallint, 'a-1', '["Todo dia","O nó"]');
  ASSERT pg_temp.voltou() AND NOT pg_temp.voltou(), 'a diária não fechou uma vez no dia seguinte';
  -- O sucesso antes de 24 horas ainda espera.
  PERFORM pg_temp.falha('85 - Empresa - Melhorias', 1, '23 hours', '23 hours'); PERFORM ml.marcar_sucesso(85::smallint, 'a-2', '["O nó"]');
  ASSERT NOT pg_temp.voltou(), 'fechou antes de 24 horas';
  -- A que se repete perde os sucessos: continua, com o lembrete dela.
  PERFORM ml.registrar_falha('85 - Empresa - Melhorias', 'O nó', 'NodeOperationError');
  UPDATE ml.falhas SET ultima_em = now() - interval '25 hours', avisada_em = now() - interval '40 hours';
  ASSERT EXISTS (SELECT 1 FROM ml.falhas WHERE sucessos_seguidos = 0 AND sucesso_workflow_em IS NULL), 'a repetição não apagou os sucessos';
  ASSERT (SELECT array_agg(v.evento) FROM ml.vigiar_falhas_e_comandos() v) = ARRAY['falha_continua'], 'a que continua ficou calada ou fechou';

  -- 2. O workflow que roda bem por outro caminho: só depois de 8 dias.
  PERFORM pg_temp.falha('31 - Avisos - Resumo', 1, '7 days', '7 days'); PERFORM ml.marcar_sucesso(31::smallint, 'b-1', '["Outro nó"]');
  ASSERT NOT pg_temp.voltou(), 'o outro caminho fechou em 7 dias';
  PERFORM pg_temp.falha('31 - Avisos - Resumo', 1, '9 days', '9 days');
  ASSERT NOT pg_temp.voltou(), 'fechou em 9 dias sem sucesso nenhum';
  PERFORM ml.marcar_sucesso(30::smallint, 'b-2', '["O nó"]');
  ASSERT NOT pg_temp.voltou(), 'o sucesso de outro workflow contou';
  PERFORM ml.marcar_sucesso(31::smallint, 'b-3', '["Outro nó"]');
  ASSERT pg_temp.voltou(), 'não fechou em 9 dias com o workflow rodando bem';
  -- A que falha toda semana (3 vezes, de 7 em 7 dias) não fecha entre uma e outra; parada há mais que o dobro, fecha.
  PERFORM pg_temp.falha('31 - Avisos - Resumo', 3, '23 days', '9 days'); PERFORM ml.marcar_sucesso(31::smallint, 'b-4', '["Outro nó"]');
  ASSERT NOT pg_temp.voltou(), 'escondeu a que falha toda semana';
  PERFORM pg_temp.falha('31 - Avisos - Resumo', 3, '29 days', '15 days'); PERFORM ml.marcar_sucesso(31::smallint, 'b-5', '["Outro nó"]');
  ASSERT pg_temp.voltou(), 'a semanal que parou não fechou';

  -- 3. Os sem o sinal (o 84): 48 horas sem repetir; a que falha todo dia não fecha.
  PERFORM pg_temp.falha('84 - Empresa - Painel de TV', 1, '47 hours', '47 hours');
  ASSERT NOT pg_temp.voltou(), 'o 84 fechou antes de 48 horas';
  PERFORM pg_temp.falha('84 - Empresa - Painel de TV', 1, '49 hours', '49 hours');
  ASSERT pg_temp.voltou(), 'o 84 não fechou';
  PERFORM pg_temp.falha('84 - Empresa - Painel de TV', 3, '229 hours', '49 hours');
  ASSERT NOT pg_temp.voltou(), 'escondeu a do 84 que se repete a cada 4 dias';
  -- Quem tem o sinal e nunca mais roda fica aberta e calada.
  PERFORM pg_temp.falha('41 - Parecer - Vigiar prazos', 1, '60 days', '60 days');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos()) AND EXISTS (SELECT 1 FROM ml.falhas WHERE resolvida_em IS NULL), 'a que nunca mais roda';
END
$t$;
ROLLBACK;
