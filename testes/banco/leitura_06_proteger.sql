-- Teste: o ml_leitura (o 18, a "Proteger") só protege pela ml.proteger_pelo_projeto: não registra, não guarda ordem nem
-- muda nada por outro caminho (DEC-411, DEC-415; trava 116). Roda como o ml_leitura. Dados inventados.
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
END
$t$;
