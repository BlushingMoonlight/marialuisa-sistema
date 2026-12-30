-- Dados inventados. Teste do sql/355 (DEC-617; travas 125 e 167): a falha aberta com o nome velho de um workflow passa ao nome novo, com o alarme e o
-- registro técnico dela, e fecha pelo sucesso do número novo, nunca pelo de outro; a que já fechou fica como estava; e rodar de novo não muda nada.
BEGIN;
\ir textos_publicados.psql
DO $t$
DECLARE e text := 'NodeOperationError'; i int;
BEGIN
  DELETE FROM ml.falhas; DELETE FROM ml.falhas_a_avisar; DELETE FROM ml.alarmes; DELETE FROM ml.registro_tecnico;
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';
  PERFORM ml.registrar_falha('73 - Empresa - Liberar contato', 'Ver ou liberar', e);
  PERFORM ml.registrar_falha('80 - Empresa - Testar o modelo', 'Fechar a troca', e);
  PERFORM ml.registrar_falha('79 - Empresa - Trocar modelo', 'Trocar', e); UPDATE ml.falhas SET resolvida_em = now() WHERE workflow_nome LIKE '79 - %';
  ASSERT (SELECT count(*) = 2 FROM ml.falhas WHERE resolvida_em IS NULL), 'o cenário';
END
$t$;
\i sql/355_numeros_e_nomes_dos_ajustes.sql
CREATE TEMP TABLE antes AS SELECT (SELECT jsonb_agg(to_jsonb(f) ORDER BY f.id) FROM ml.falhas f) AS f, (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM ml.alarmes a) AS a,
  (SELECT jsonb_agg(to_jsonb(t) ORDER BY t.id) FROM ml.registro_tecnico t) AS t;
\i sql/355_numeros_e_nomes_dos_ajustes.sql
DO $t$
DECLARE i int;
BEGIN
  ASSERT (SELECT array_agg(workflow_nome ORDER BY workflow_nome) FROM ml.falhas WHERE resolvida_em IS NULL)
    = ARRAY['26 - Conversas - Liberar contato', '73 - Ajustes - Testar o modelo'], 'os nomes novos';
  ASSERT EXISTS (SELECT 1 FROM ml.falhas WHERE workflow_nome = '79 - Empresa - Trocar modelo' AND resolvida_em IS NOT NULL), 'mexeu na que já fechou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.alarmes WHERE voltou_em IS NULL AND chave ~ '(73|80) - Empresa')
     AND NOT EXISTS (SELECT 1 FROM ml.registro_tecnico WHERE resolvido_em IS NULL AND chave ~ '(73|80) - Empresa'), 'o alarme ou o registro com o nome velho';
  ASSERT (SELECT (f, a, t) FROM antes) IS NOT DISTINCT FROM (SELECT ((SELECT jsonb_agg(to_jsonb(f) ORDER BY f.id) FROM ml.falhas f), (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM ml.alarmes a),
    (SELECT jsonb_agg(to_jsonb(t) ORDER BY t.id) FROM ml.registro_tecnico t))), 'de novo, mudou';
  -- O sucesso do teste do modelo (o 73 de agora) conta para a falha dele, e não para a do "liberar contato".
  FOR i IN 1..3 LOOP PERFORM ml.marcar_sucesso(73::smallint, 'boa' || i, '{"rodaram": ["Fechar a troca", "Ver ou liberar"], "fora": []}'); END LOOP;
  ASSERT (SELECT sucessos_seguidos = 3 FROM ml.falhas WHERE workflow_nome LIKE '73 - %') AND (SELECT sucessos_seguidos = 0 FROM ml.falhas WHERE workflow_nome LIKE '26 - %'), 'o sucesso contou para outro';
  -- O "ligar" pelo WhatsApp continua um ensaio que espera o "pode".
  ASSERT ml.pedir_mudar_touch_point('liga', 'nao.existe')->>'motivo' = 'nome_invalido', 'o pedido do touch point';
END
$t$;
ROLLBACK;
