-- Dados inventados. Teste: a falha do próprio 01 fecha pelo sucesso dele, sem laço, e a volta é um aviso só (DEC-565, travas 125 e 167).
BEGIN;
\ir textos_publicados.psql
DO $t$
DECLARE w text := '01 - Sistema - Falhas'; e text := 'NodeOperationError'; no text := 'Juntar as falhas em sequência'; p record; i int; n int;
BEGIN
  DELETE FROM ml.falhas; DELETE FROM ml.falhas_a_avisar; DELETE FROM ml.alarmes; DELETE FROM ml.registro_tecnico; DELETE FROM ml.comandos;
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio'; UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  -- A sozinha (a janela de uma publicação) é técnica: só o registro, nada ao Jean.
  PERFORM ml.registrar_falha(w, no, e); ASSERT NOT EXISTS (SELECT 1 FROM ml.falhas_a_avisar) AND (SELECT count(*) = 1 FROM ml.registro_tecnico), 'a sozinha chegou ao Jean';
  -- Como em 22/12/2026: repetida, e a que continua depois de 6 horas; desde a DEC-626, só o registro.
  FOR i IN 1..39 LOOP PERFORM ml.registrar_falha(w, no, e); END LOOP; UPDATE ml.falhas SET primeira_em = now() - interval '7 hours'; PERFORM ml.vigiar_e_por_na_fila();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.falhas_a_avisar) AND (SELECT evento = 'falha_continua' AND detalhe LIKE '%40 vezes%' FROM ml.registro_tecnico WHERE resolvido_em IS NULL), 'a que continua';
  -- Sem laço: a execução que registra a falha termina bem, e não conta para o nó das rodadas; nem o outro caminho.
  FOR i IN 1..5 LOOP PERFORM ml.marcar_sucesso(1::smallint, 'erro' || i, '{"rodaram": ["Receber o erro", "Montar a falha", "Gravar a falha", "Decidir o aviso"], "fora": []}');
    PERFORM ml.marcar_sucesso(1::smallint, 'hora' || i, '{"rodaram": ["De hora em hora", "Ver as falhas e os comandos"], "fora": []}'); END LOOP;
  PERFORM ml.vigiar_e_por_na_fila(); ASSERT (SELECT resolvida_em IS NULL AND sucessos_seguidos = 0 FROM ml.falhas), 'fechou sem a rodada ter voltado';
  -- Três rodadas boas fecham, e o registro também.
  FOR i IN 1..3 LOOP PERFORM ml.marcar_sucesso(1::smallint, 'boa' || i, jsonb_build_object('rodaram', jsonb_build_array('De 20 em 20 segundos', no, 'Algum aviso'), 'fora', '[]'::jsonb)::text); END LOOP;
  PERFORM ml.vigiar_e_por_na_fila(); PERFORM ml.vigiar_e_por_na_fila(); ASSERT (SELECT fechada_por = 'caminho' FROM ml.falhas), 'não fechou';
  SELECT count(*) INTO n FROM ml.falhas_a_avisar; ASSERT n = 0 AND NOT EXISTS (SELECT 1 FROM ml.registro_tecnico WHERE resolvido_em IS NULL), 'a volta: ' || n;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.avisos_da_rodada(now() + interval '3 days')), 'sobrou aviso';
END
$t$;
ROLLBACK;
