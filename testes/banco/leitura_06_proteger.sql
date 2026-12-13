-- Teste: o ml_leitura (o 18, a "Proteger") só protege pela ml.proteger_pelo_projeto: não registra, não guarda ordem nem
-- muda nada por outro caminho, nem mexe no aviso ao Jean (DEC-411, DEC-415, DEC-416; trava 116). Roda como o ml_leitura. Dados inventados.
DO $t$
BEGIN
  ASSERT ml.proteger_pelo_projeto('aprovar_lote', '{"lote_id": 1}', 'aprova')->>'motivo' = 'nao_so_protege', 'o ml_leitura aprovou um lote';
  ASSERT ml.proteger_pelo_projeto('retomar_missao', '{"missao_id": 1}', 'retoma')->>'motivo' = 'nao_so_protege', 'o ml_leitura retomou';
  BEGIN PERFORM ml.registrar_ordem_direta('pausar_missao', '{}', 'x', 'projeto'); ASSERT false, 'o ml_leitura registrou uma ordem';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM ml.guardar_ordem('retomar_missao', '{}', 'x'); ASSERT false, 'o ml_leitura guardou uma ordem';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM ml.parar_tudo(false); ASSERT false, 'o ml_leitura desligou o parar tudo';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM ml.mudar_touch_point('{"acao": "ligar", "nome": "geral.resumo_dia"}'); ASSERT false, 'o ml_leitura ligou um touch point';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN UPDATE ml.ordens_diretas SET sem_efeito = true WHERE false; ASSERT false, 'o ml_leitura mudou o registro';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN DELETE FROM ml.perguntas_de_ordem; ASSERT false, 'o ml_leitura tirou a pergunta';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  -- O aviso da "Proteger" (DEC-416): o ml_leitura não lê, não muda e não manda pelo outro caminho.
  BEGIN PERFORM 1 FROM ml.avisos_da_protecao; ASSERT false, 'o ml_leitura leu os avisos';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN DELETE FROM ml.avisos_da_protecao; ASSERT false, 'o ml_leitura tirou um aviso';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM ml.protecoes_da_rodada(); ASSERT false, 'o ml_leitura pegou os avisos';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM ml.protecoes_avisadas('00000000-0000-0000-0000-000000000000'); ASSERT false, 'o ml_leitura marcou os avisos';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM ml.protecoes_devolver('00000000-0000-0000-0000-000000000000'); ASSERT false, 'o ml_leitura devolveu os avisos';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM ml.fazer_protecao('parar_tudo', '{}', 'x'); ASSERT false, 'o ml_leitura protegeu sem o aviso';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM ml.anotar_aviso_da_protecao('parar_tudo', '{}', '{"ok": true}'); ASSERT false, 'o ml_leitura anotou um aviso';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END
$t$;
